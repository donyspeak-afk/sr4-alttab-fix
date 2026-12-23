/*
 * sr4_steam.c - Steamworks layer of the Steam-native EOS shim.
 *
 * All Steam API calls happen on the game thread inside sr4_steam_tick() /
 * sr4_steam_poll() (called from EOS_Platform_Tick) or sr4_steam_teardown()
 * (called from EOS_Platform_Release).  EOS entry points on other threads only
 * enqueue work items under a lock.  Steam broadcast callbacks are delivered by
 * the game's own SteamAPI_RunCallbacks(); our handlers only copy the callback
 * payload into a locked ring buffer, and the work happens on the next tick.
 *
 * See D:\sr4-re\reports\steamworks_shim_spec.md and
 * D:\sr4-re\work\compile_check\SHIM_CHEATSHEET.md.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>

#include "sr4_steam_imports.h"
#include "sr4_steam.h"
#include "sr4_log.h"

/* ------------------------------------------------------------------ helpers */

static uint64_t now_ms(void) {
    return (uint64_t)GetTickCount64();
}

static void u64str(uint64_t v, char *out, int cap) {
    char tmp[24];
    int n = 0, i;
    if (cap <= 0) return;
    if (v == 0) { tmp[n++] = '0'; }
    while (v && n < (int)sizeof(tmp)) { tmp[n++] = (char)('0' + (int)(v % 10)); v /= 10; }
    if (n + 1 > cap) n = cap - 1;
    for (i = 0; i < n; i++) out[i] = tmp[n - 1 - i];
    out[n] = 0;
}

static uint64_t mix64(uint64_t z) {
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

#define SR4_TAG_PUID 0x50554944ULL

static int hex_nib(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int parse_hex64(const char *s, uint64_t *out) {
    uint64_t v = 0;
    int i;
    for (i = 0; i < 16; i++) {
        int d = hex_nib(s[i]);
        if (d < 0) return 0;
        v = (v << 4) | (uint64_t)d;
    }
    *out = v;
    return 1;
}

static int steamid64_valid(uint64_t id) {
    uint64_t universe = (id >> 56) & 0xFF;
    uint64_t type = (id >> 52) & 0xF;
    uint64_t acct = id & 0xFFFFFFFFULL;
    if (acct == 0) return 0;
    if (universe < 1 || universe > 10) return 0;
    if (type < 1 || type > 10) return 0;  /* Individual..AnonUser; lobbies are Chat(8) */
    return 1;
}

/* 32-hex PUID (high64 = mix64(steamid ^ tag), low64 = steamid) -> SteamID64. */
static uint64_t steamid_from_puid(const char *s) {
    uint64_t hi = 0, lo = 0;
    size_t len;
    if (!s) return 0;
    len = strlen(s);
    if (len == 2 && s[0] == 's' && s[1] == ':') { s += 2; len -= 2; }
    if (len != 32) return 0;
    if (!parse_hex64(s, &hi) || !parse_hex64(s + 16, &lo)) return 0;
    if (hi != mix64(lo ^ SR4_TAG_PUID)) return 0;
    if (!steamid64_valid(lo)) return 0;
    return lo;
}

static void strip_s_prefix(char *dst, int cap, const char *src) {
    if (!src) src = "";
    if (src[0] == 's' && src[1] == ':') src += 2;
    if (cap > 0) {
        strncpy(dst, src, (size_t)cap - 1);
        dst[cap - 1] = 0;
    }
}

/* ------------------------------------------------------------------ API table */

typedef struct Sr4SteamApi {
#define X(field, name, type) type field;
    SR4_STEAM_FN_LIST(X)
#undef X
} Sr4SteamApi;

static Sr4SteamApi g_api;
static int g_api_resolved = 0;

static ISteamMatchmaking *g_mm;
static ISteamNetworkingSockets *g_ns;
static ISteamNetworkingUtils *g_nu;
static ISteamFriends *g_fr;
static ISteamUser *g_us;
static ISteamUtils *g_ut;
static ISteamApps *g_ap;
static int g_ifaces_ok = 0;

static volatile LONG g_state = SR4_STEAM_UNINIT;
static int g_teardown = 0;
static int g_callbacks_registered = 0;
static uint64_t g_wait_start_ms = 0;
static uint64_t g_login_wait_start_ms = 0;
static int g_wait_login = 0;
static uint64_t g_local_id = 0;
static uint32_t g_appid = 0;
static uint32_t g_server_time = 0;
static char g_persona[128];
static char g_country[16];
static char g_language[32];
static HSteamListenSocket g_listen_sock = 0;
static HSteamNetPollGroup g_poll_group = 0;

static int resolve_api(HMODULE mod) {
    int missing = 0;
#define X(field, name, type) \
    g_api.field = (type)(void *)GetProcAddress(mod, name); \
    if (!g_api.field) { sr4_log(SR4_LOG_INFO, "steam shim: missing export %s", name); missing++; }
    SR4_STEAM_FN_LIST(X)
#undef X
    if (missing) {
        sr4_log(SR4_LOG_INFO, "steam shim: %d required exports missing", missing);
        return 0;
    }
    g_api_resolved = 1;
    return 1;
}

/* ------------------------------------------------------------------ callback ring */

enum {
    EV_LOBBY_ENTER = 1,
    EV_LOBBY_DATA,
    EV_LOBBY_CHAT,
    EV_MATCH_LIST,
    EV_LOBBY_KICKED,
    EV_LOBBY_CREATED,
    EV_CONN_STATUS,
    EV_RELAY_STATUS,
    EV_PERSONA_STATE,
    EV_JOIN_REQUESTED,
    EV_RICH_PRESENCE
};

#define SR4_EV_RING 128
#define SR4_EV_DATA_MAX 712

typedef struct Sr4EvRaw {
    int type;
    int size;
    unsigned char data[SR4_EV_DATA_MAX];
} Sr4EvRaw;

static SRWLOCK g_cb_lock = SRWLOCK_INIT;
static Sr4EvRaw g_ev_ring[SR4_EV_RING];
static int g_ev_head = 0;
static int g_ev_cnt = 0;

static void push_raw(int type, const void *p, int sz) {
    if (!p || sz <= 0) return;
    if (sz > SR4_EV_DATA_MAX) sz = SR4_EV_DATA_MAX;
    AcquireSRWLockExclusive(&g_cb_lock);
    if (g_ev_cnt < SR4_EV_RING) {
        int pos = (g_ev_head + g_ev_cnt) % SR4_EV_RING;
        g_ev_ring[pos].type = type;
        g_ev_ring[pos].size = sz;
        memcpy(g_ev_ring[pos].data, p, (size_t)sz);
        g_ev_cnt++;
    }
    ReleaseSRWLockExclusive(&g_cb_lock);
}

static int pop_raw(Sr4EvRaw *out) {
    int ok = 0;
    AcquireSRWLockExclusive(&g_cb_lock);
    if (g_ev_cnt > 0) {
        *out = g_ev_ring[g_ev_head];
        g_ev_head = (g_ev_head + 1) % SR4_EV_RING;
        g_ev_cnt--;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_cb_lock);
    return ok;
}

static void discard_ring(void) {
    AcquireSRWLockExclusive(&g_cb_lock);
    g_ev_head = 0;
    g_ev_cnt = 0;
    ReleaseSRWLockExclusive(&g_cb_lock);
}

#define DEF_CB(cbid, sz, fn) \
    static void fn(ShimCallbackBase *self, void *pvParam) { \
        (void)self; \
        push_raw(cbid, pvParam, sz); \
    } \
    static int cb_size_##fn(ShimCallbackBase *self) { (void)self; return sz; } \
    static void *vtbl_##fn[3] = { 0, (void *)&fn, (void *)&cb_size_##fn }; \
    static ShimCallbackBase g_cb_##fn = { vtbl_##fn, 0, 0 };

/* cbid is our internal EV_* event tag (NOT the Steam k_iCallback id); register_callbacks()
 * passes the k_iCallback_* id to SteamAPI_RegisterCallback separately. */
DEF_CB(EV_LOBBY_ENTER, 24, on_cb_lobby_enter)
DEF_CB(EV_LOBBY_DATA, 24, on_cb_lobby_data)
DEF_CB(EV_LOBBY_CHAT, 32, on_cb_lobby_chat)
DEF_CB(EV_MATCH_LIST, 4, on_cb_match_list)
DEF_CB(EV_LOBBY_KICKED, 24, on_cb_kicked)
DEF_CB(EV_LOBBY_CREATED, 16, on_cb_created)
DEF_CB(EV_CONN_STATUS, 712, on_cb_conn_status)
DEF_CB(EV_RELAY_STATUS, 272, on_cb_relay_status)
DEF_CB(EV_PERSONA_STATE, 16, on_cb_persona_state)
DEF_CB(EV_JOIN_REQUESTED, 16, on_cb_join_requested)
DEF_CB(EV_RICH_PRESENCE, 12, on_cb_rich_presence)

static void register_callbacks(void) {
    g_api.RegisterCallback(&g_cb_on_cb_lobby_enter, k_iCallback_LobbyEnter_t);
    g_api.RegisterCallback(&g_cb_on_cb_lobby_data, k_iCallback_LobbyDataUpdate_t);
    g_api.RegisterCallback(&g_cb_on_cb_lobby_chat, k_iCallback_LobbyChatUpdate_t);
    g_api.RegisterCallback(&g_cb_on_cb_match_list, k_iCallback_LobbyMatchList_t);
    g_api.RegisterCallback(&g_cb_on_cb_kicked, k_iCallback_LobbyKicked_t);
    g_api.RegisterCallback(&g_cb_on_cb_created, k_iCallback_LobbyCreated_t);
    g_api.RegisterCallback(&g_cb_on_cb_conn_status, k_iCallback_SteamNetConnectionStatusChangedCallback_t);
    g_api.RegisterCallback(&g_cb_on_cb_relay_status, k_iCallback_SteamRelayNetworkStatus_t);
    g_api.RegisterCallback(&g_cb_on_cb_persona_state, k_iCallback_PersonaStateChange_t);
    g_api.RegisterCallback(&g_cb_on_cb_join_requested, k_iCallback_GameLobbyJoinRequested_t);
    g_api.RegisterCallback(&g_cb_on_cb_rich_presence, k_iCallback_FriendRichPresenceUpdate_t);
}

/* Symmetric unregistration, used by teardown only while the Steam pipe is still
 * valid (after SteamAPI_Shutdown the callbacks died with the client). */
static void unregister_callbacks(void) {
    g_api.UnregisterCallback(&g_cb_on_cb_lobby_enter);
    g_api.UnregisterCallback(&g_cb_on_cb_lobby_data);
    g_api.UnregisterCallback(&g_cb_on_cb_lobby_chat);
    g_api.UnregisterCallback(&g_cb_on_cb_match_list);
    g_api.UnregisterCallback(&g_cb_on_cb_kicked);
    g_api.UnregisterCallback(&g_cb_on_cb_created);
    g_api.UnregisterCallback(&g_cb_on_cb_conn_status);
    g_api.UnregisterCallback(&g_cb_on_cb_relay_status);
    g_api.UnregisterCallback(&g_cb_on_cb_persona_state);
    g_api.UnregisterCallback(&g_cb_on_cb_join_requested);
    g_api.UnregisterCallback(&g_cb_on_cb_rich_presence);
}

/* ------------------------------------------------------------------ cached data */

static SRWLOCK g_data_lock = SRWLOCK_INIT;
static int g_active_valid = 0;
static int g_active_is_host = 0;
static uint64_t g_active_lobby = 0;
static uint64_t g_active_host_id = 0;
static Sr4LobbySnap g_active_snap;
static int g_search_count = 0;
static Sr4LobbySnap g_search_results[SR4_MAX_SEARCH_RESULTS];
static Sr4Friend g_friends[SR4_MAX_FRIENDS];
static int g_friend_count = 0;
static volatile LONG g_friends_dirty = 1;
static int g_nat_type = 2;

#define SR4_NAME_CACHE_MAX 96
typedef struct Sr4NameEnt {
    uint64_t id;
    char name[128];
} Sr4NameEnt;
static Sr4NameEnt g_names[SR4_NAME_CACHE_MAX];

/* tick-only scratch buffers (never touched from other threads) */
static Sr4LobbySnap g_scratch_snap;
static Sr4Kv g_host_kv[SR4_SNAP_DATA_MAX];
static int g_host_kv_n = 0;
static Sr4Kv g_scratch_kv[SR4_SNAP_DATA_MAX];
static int g_host_limit = 0;
static int g_active_joinable = 0;
static char g_pc_host_puid[64];
static Sr4Friend g_friends_tmp[SR4_MAX_FRIENDS];

static uint64_t g_create_backoff_ms = 0;

static int attr_in_game(const Sr4Attr *attrs, int n) {
    int i;
    for (i = 0; i < n; i++) {
        if (strcmp(attrs[i].key, "IN_GAME") == 0) {
            if (attrs[i].type == SR4_ATTR_INT) return (int)attrs[i].ival;
            if (attrs[i].type == SR4_ATTR_BOOL) return attrs[i].bval ? 1 : 0;
            return 1;
        }
    }
    return 1;
}

static int encode_value(const Sr4Attr *a, char *out, int cap) {
    int i, n;
    if (cap < 8) return -1;
    switch (a->type) {
    case SR4_ATTR_BOOL:
        n = snprintf(out, (size_t)cap, "b:%d", a->bval ? 1 : 0);
        return (n > 0 && n < cap) ? n : -1;
    case SR4_ATTR_INT:
        n = snprintf(out, (size_t)cap, "i:%lld", a->ival);
        return (n > 0 && n < cap) ? n : -1;
    case SR4_ATTR_DOUBLE:
        n = snprintf(out, (size_t)cap, "d:%.17g", a->dval);
        return (n > 0 && n < cap) ? n : -1;
    case SR4_ATTR_STRING:
        if (2 + a->len + 1 > cap) return -1;
        out[0] = 's'; out[1] = ':';
        memcpy(out + 2, a->data, (size_t)a->len);
        out[2 + a->len] = 0;
        return 2 + a->len;
    case SR4_ATTR_HEX: {
        static const char hx[] = "0123456789abcdef";
        if (a->len < 0 || a->len > SR4_ATTR_DATA_MAX) return -1;
        if (2 + 2 * a->len + 1 > cap) return -1;
        out[0] = 'x'; out[1] = ':';
        for (i = 0; i < a->len; i++) {
            out[2 + i * 2] = hx[(a->data[i] >> 4) & 0xF];
            out[3 + i * 2] = hx[a->data[i] & 0xF];
        }
        out[2 + 2 * a->len] = 0;
        return 2 + 2 * a->len;
    }
    default:
        return -1;
    }
}

/* Encode typed attrs + reserved S4SHIM_* keys into wire kv pairs. */
static int encode_attrs(const Sr4Attr *attrs, int nattrs, const char *host_puid, Sr4Kv *out, int *out_n) {
    int i, cnt = 0;
    if (nattrs < 0) nattrs = 0;
    if (nattrs > SR4_ATTR_MAX) nattrs = SR4_ATTR_MAX;
    for (i = 0; i < nattrs && cnt < SR4_SNAP_DATA_MAX; i++) {
        int j, dup = 0, len;
        const Sr4Attr *a = &attrs[i];
        if (!a->key[0]) continue;
        if (strcmp(a->key, "S4SHIM_HOST") == 0 || strcmp(a->key, "S4SHIM_VER") == 0) continue;
        for (j = 0; j < cnt; j++) {
            if (strcmp(out[j].key, a->key) == 0) { dup = 1; break; }
        }
        if (cnt >= SR4_SNAP_DATA_MAX) return -1;
        if (dup) {
            j = j; /* replace existing */
            {
                int k;
                for (k = 0; k < cnt; k++) if (strcmp(out[k].key, a->key) == 0) break;
                strncpy(out[k].key, a->key, SR4_SNAP_KEY_MAX - 1);
                out[k].key[SR4_SNAP_KEY_MAX - 1] = 0;
                len = encode_value(a, out[k].val, SR4_SNAP_VAL_MAX);
                if (len < 0) return -1;
            }
            continue;
        }
        strncpy(out[cnt].key, a->key, SR4_SNAP_KEY_MAX - 1);
        out[cnt].key[SR4_SNAP_KEY_MAX - 1] = 0;
        len = encode_value(a, out[cnt].val, SR4_SNAP_VAL_MAX);
        if (len < 0) return -1;
        cnt++;
    }
    if (cnt + 2 > SR4_SNAP_DATA_MAX) return -1;
    strcpy(out[cnt].key, "S4SHIM_HOST");
    snprintf(out[cnt].val, SR4_SNAP_VAL_MAX, "s:%s", host_puid ? host_puid : "");
    cnt++;
    strcpy(out[cnt].key, "S4SHIM_VER");
    strcpy(out[cnt].val, "s:1");
    cnt++;
    *out_n = cnt;
    return 0;
}

static const char *kv_find(const Sr4Kv *kv, int n, const char *key) {
    int i;
    for (i = 0; i < n; i++) {
        if (strcmp(kv[i].key, key) == 0) return kv[i].val;
    }
    return NULL;
}

static const char *snap_find(const Sr4LobbySnap *s, const char *key) {
    return kv_find(s->kv, s->kv_count, key);
}

static int snap_copy_val(const Sr4LobbySnap *s, const char *key, char *out, int cap) {
    const char *v = snap_find(s, key);
    if (!v) return 0;
    if (cap > 0) {
        strncpy(out, v, (size_t)cap - 1);
        out[cap - 1] = 0;
    }
    return 1;
}

/* Build a lobby snapshot from Steam (tick / game thread only). */
static void build_snapshot(uint64_t lobby, Sr4LobbySnap *out, int overlay_host) {
    int i, n, dc;
    memset(out, 0, sizeof(*out));
    out->lobby = lobby;
    if (!g_api.mm_GetLobbyOwner) return;
    out->owner = g_api.mm_GetLobbyOwner(g_mm, lobby);
    n = g_api.mm_GetNumLobbyMembers(g_mm, lobby);
    if (n < 0) n = 0;
    if (n > SR4_SNAP_MEMBERS_MAX) n = SR4_SNAP_MEMBERS_MAX;
    for (i = 0; i < n; i++) {
        out->members[i] = g_api.mm_GetLobbyMemberByIndex(g_mm, lobby, i);
    }
    out->member_count = n;
    dc = g_api.mm_GetLobbyDataCount(g_mm, lobby);
    if (dc < 0) dc = 0;
    if (dc > SR4_SNAP_DATA_MAX) dc = SR4_SNAP_DATA_MAX;
    for (i = 0; i < dc; i++) {
        char key[SR4_SNAP_KEY_MAX];
        char val[SR4_SNAP_VAL_MAX];
        key[0] = 0; val[0] = 0;
        if (g_api.mm_GetLobbyDataByIndex(g_mm, lobby, i, key, (int)sizeof(key), val, (int)sizeof(val))) {
            key[SR4_SNAP_KEY_MAX - 1] = 0;
            val[SR4_SNAP_VAL_MAX - 1] = 0;
            strcpy(out->kv[out->kv_count].key, key);
            strcpy(out->kv[out->kv_count].val, val);
            out->kv_count++;
        }
    }
    if (overlay_host && g_host_kv_n > 0) {
        int j;
        for (j = 0; j < g_host_kv_n; j++) {
            int k, found = -1;
            for (k = 0; k < out->kv_count; k++) {
                if (strcmp(out->kv[k].key, g_host_kv[j].key) == 0) { found = k; break; }
            }
            if (found >= 0) {
                strcpy(out->kv[found].val, g_host_kv[j].val);
            } else if (out->kv_count < SR4_SNAP_DATA_MAX) {
                strcpy(out->kv[out->kv_count].key, g_host_kv[j].key);
                strcpy(out->kv[out->kv_count].val, g_host_kv[j].val);
                out->kv_count++;
            }
        }
    }
}

static void clear_active(void) {
    AcquireSRWLockExclusive(&g_data_lock);
    g_active_valid = 0;
    g_active_is_host = 0;
    g_active_lobby = 0;
    g_active_host_id = 0;
    ReleaseSRWLockExclusive(&g_data_lock);
    g_host_kv_n = 0;
    g_host_limit = 0;
    g_active_joinable = 0;
    g_pc_host_puid[0] = 0;
}

static void refresh_active(void) {
    if (!g_active_valid) return;
    build_snapshot(g_active_lobby, &g_scratch_snap, g_active_is_host);
    AcquireSRWLockExclusive(&g_data_lock);
    g_active_snap = g_scratch_snap;
    ReleaseSRWLockExclusive(&g_data_lock);
}

/* ------------------------------------------------------------------ emit to EOS layer */

static void emit_ev(const Sr4SteamEvent *ev) {
    sr4_eos_steam_event(ev);
}

static void emit_simple(int type, int code, int i0, void *token, uint64_t u0) {
    Sr4SteamEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.type = type;
    ev.code = code;
    ev.i0 = i0;
    ev.token = token;
    ev.u0 = u0;
    emit_ev(&ev);
}

/* ------------------------------------------------------------------ work queue */

enum {
    OP_CREATE = 1,
    OP_UPDATE,
    OP_LEAVE,
    OP_JOIN_ID,
    OP_JOIN_HOST,
    OP_SEARCH,
    OP_INVITE,
    OP_USERINFO,
    OP_FRIEND_PRESENCE
};

typedef struct Sr4Op {
    int kind;
    void *token;
    int i0, i1, i2;
    uint64_t u0;
    char s0[96];
    int nattrs;
    Sr4Attr attrs[SR4_ATTR_MAX];
} Sr4Op;

#define SR4_OPQ_CAP 16
static SRWLOCK g_opq_lock = SRWLOCK_INIT;
static Sr4Op g_opq[SR4_OPQ_CAP];
static int g_opq_head = 0;
static int g_opq_cnt = 0;
static Sr4Op g_tick_op;

static int opq_push(const Sr4Op *op) {
    int ok = 0;
    AcquireSRWLockExclusive(&g_opq_lock);
    if (g_opq_cnt < SR4_OPQ_CAP) {
        int pos = (g_opq_head + g_opq_cnt) % SR4_OPQ_CAP;
        g_opq[pos] = *op;
        g_opq_cnt++;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_opq_lock);
    return ok;
}

static int opq_pop(Sr4Op *out) {
    int ok = 0;
    AcquireSRWLockExclusive(&g_opq_lock);
    if (g_opq_cnt > 0) {
        *out = g_opq[g_opq_head];
        g_opq_head = (g_opq_head + 1) % SR4_OPQ_CAP;
        g_opq_cnt--;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_opq_lock);
    return ok;
}

static void opq_clear(void) {
    AcquireSRWLockExclusive(&g_opq_lock);
    g_opq_head = 0;
    g_opq_cnt = 0;
    ReleaseSRWLockExclusive(&g_opq_lock);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
}

static int make_op(int kind, void *token) {
    Sr4Op *op = &g_tick_op;
    memset(op, 0, sizeof(*op));
    op->kind = kind;
    op->token = token;
    return 1;
}

int sr4_steam_op_create(void *token, int max_members, int join_in_progress,
                        const Sr4Attr *attrs, int nattrs, const char *host_puid) {
    int r;
    if (!make_op(OP_CREATE, token)) return 0;
    g_tick_op.i0 = max_members;
    g_tick_op.i1 = join_in_progress;
    if (nattrs < 0) nattrs = 0;
    if (nattrs > SR4_ATTR_MAX) nattrs = SR4_ATTR_MAX;
    if (attrs && nattrs) memcpy(g_tick_op.attrs, attrs, sizeof(Sr4Attr) * (size_t)nattrs);
    g_tick_op.nattrs = nattrs;
    strncpy(g_tick_op.s0, host_puid ? host_puid : "", sizeof(g_tick_op.s0) - 1);
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_update(void *token, int max_members, int join_in_progress,
                        const Sr4Attr *attrs, int nattrs) {
    int r;
    make_op(OP_UPDATE, token);
    g_tick_op.i0 = max_members;
    g_tick_op.i1 = join_in_progress;
    if (nattrs < 0) nattrs = 0;
    if (nattrs > SR4_ATTR_MAX) nattrs = SR4_ATTR_MAX;
    if (attrs && nattrs) memcpy(g_tick_op.attrs, attrs, sizeof(Sr4Attr) * (size_t)nattrs);
    g_tick_op.nattrs = nattrs;
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_leave(void *token, uint64_t lobby_id) {
    int r;
    make_op(OP_LEAVE, token);
    g_tick_op.u0 = lobby_id;
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_join_id(void *token, uint64_t lobby_id, const char *host_puid) {
    int r;
    make_op(OP_JOIN_ID, token);
    g_tick_op.u0 = lobby_id;
    strncpy(g_tick_op.s0, host_puid ? host_puid : "", sizeof(g_tick_op.s0) - 1);
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_join_host(void *token, const char *host_puid) {
    int r;
    make_op(OP_JOIN_HOST, token);
    strncpy(g_tick_op.s0, host_puid ? host_puid : "", sizeof(g_tick_op.s0) - 1);
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_search(void *token, int max_results, const Sr4Attr *params, int nparams,
                        int slots_available) {
    int r;
    make_op(OP_SEARCH, token);
    g_tick_op.i0 = max_results;
    g_tick_op.i1 = nparams;
    g_tick_op.i2 = slots_available;
    if (nparams < 0) nparams = 0;
    if (nparams > SR4_ATTR_MAX) nparams = SR4_ATTR_MAX;
    if (params && nparams) memcpy(g_tick_op.attrs, params, sizeof(Sr4Attr) * (size_t)nparams);
    g_tick_op.nattrs = nparams;
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_invite(void *token, uint64_t target_steamid, const char *connect_string) {
    int r;
    make_op(OP_INVITE, token);
    g_tick_op.u0 = target_steamid;
    strncpy(g_tick_op.s0, connect_string ? connect_string : "", sizeof(g_tick_op.s0) - 1);
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_userinfo(void *token, uint64_t steamid) {
    int r;
    make_op(OP_USERINFO, token);
    g_tick_op.u0 = steamid;
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

int sr4_steam_op_friend_presence(uint64_t steamid) {
    int r;
    make_op(OP_FRIEND_PRESENCE, NULL);
    g_tick_op.u0 = steamid;
    r = opq_push(&g_tick_op);
    memset(&g_tick_op, 0, sizeof(g_tick_op));
    return r;
}

void sr4_steam_friends_dirty(void) {
    InterlockedExchange(&g_friends_dirty, 1);
}

/* ------------------------------------------------------------------ pending ops */

/* Create (waiting for LobbyCreated_t 513) */
static struct {
    int active;
    void *token;
    int max_members;
    int jip;
    char host_puid[64];
    int nattrs;
    Sr4Attr attrs[SR4_ATTR_MAX];
    uint64_t deadline_ms;
} g_pc;

/* Join (direct or by host PUID search) */
enum { PJ_WAIT_ENTER = 1, PJ_HOST_ISSUE, PJ_HOST_WAIT_510 };

static struct {
    int active;
    int phase;
    void *token;
    uint64_t lobby;
    uint64_t host_id;
    char host_puid[64];
    uint64_t deadline_ms;
    uint64_t step_deadline_ms;
    uint64_t not_before_ms;
    int retry_ms;
    int attempts;
} g_pj;

/* Search */
enum { PS_WAIT_ISSUE = 1, PS_WAIT_510, PS_PREFETCH };

static struct {
    int active;
    int phase;
    void *token;
    int max_results;
    int nparams;
    int slots;
    Sr4Attr params[SR4_ATTR_MAX];
    int count;
    uint64_t ids[SR4_MAX_SEARCH_RESULTS];
    unsigned char st[SR4_MAX_SEARCH_RESULTS]; /* 1 = waiting for data, 2 = ready */
    int waiting;
    uint64_t deadline_ms;
    uint64_t prefetch_deadline_ms;
    uint64_t not_before_ms;
    int attempt;
} g_ps;

enum { LIST_NONE = 0, LIST_SEARCH, LIST_JOINHOST };
static int g_list_owner = 0;
static uint64_t g_next_list_ms = 0; /* >=1 s gap between RequestLobbyList calls */

/* ------------------------------------------------------------------ P2P state */

#define SR4_PEER_MAX 16
#define SR4_FRAME_MAX_LEN 0x400
#define SR4_PEER_Q_MAX_FRAMES 256
#define SR4_PEER_Q_MAX_BYTES (128 * 1024)
#define SR4_PEER_Q_MAX_AGE_MS 10000ULL

enum {
    PEER_IDLE = 0,
    PEER_CONNECTING,
    PEER_INCOMING,
    PEER_ACCEPTING,
    PEER_CONNECTED
};

typedef struct Sr4Frame {
    struct Sr4Frame *next;
    int len;
    int rel;               /* 0 = unreliable no-delay, 1 = reliable, 2 = unreliable delayed */
    uint64_t enq_ms;
    unsigned char data[SR4_FRAME_MAX_LEN];
} Sr4Frame;

typedef struct Sr4Peer {
    int state;
    uint64_t remote;
    HSteamNetConnection conn;
    uint64_t deadline_ms;
    uint64_t backoff_until_ms;
    int connected_emitted;
    Sr4Frame *q_head;
    Sr4Frame *q_tail;
    int q_frames;
    int q_bytes;
} Sr4Peer;

static Sr4Peer g_peers[SR4_PEER_MAX];

enum { PW_SEND = 1, PW_ACCEPT, PW_CLOSE };

typedef struct Sr4P2pWork {
    int kind;
    uint64_t remote;
    int len;
    int rel;               /* 0 = unreliable no-delay, 1 = reliable, 2 = unreliable delayed */
    unsigned char data[SR4_FRAME_MAX_LEN];
} Sr4P2pWork;

#define SR4_P2PWQ_CAP 128
static SRWLOCK g_p2pwq_lock = SRWLOCK_INIT;
static Sr4P2pWork g_p2pwq[SR4_P2PWQ_CAP];
static int g_p2pwq_head = 0;
static int g_p2pwq_cnt = 0;
static Sr4P2pWork g_p2p_cur;

static int p2pwq_push(const Sr4P2pWork *w) {
    int ok = 0;
    AcquireSRWLockExclusive(&g_p2pwq_lock);
    if (g_p2pwq_cnt < SR4_P2PWQ_CAP) {
        int pos = (g_p2pwq_head + g_p2pwq_cnt) % SR4_P2PWQ_CAP;
        g_p2pwq[pos] = *w;
        g_p2pwq_cnt++;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_p2pwq_lock);
    return ok;
}

static int p2pwq_pop(Sr4P2pWork *out) {
    int ok = 0;
    AcquireSRWLockExclusive(&g_p2pwq_lock);
    if (g_p2pwq_cnt > 0) {
        *out = g_p2pwq[g_p2pwq_head];
        g_p2pwq_head = (g_p2pwq_head + 1) % SR4_P2PWQ_CAP;
        g_p2pwq_cnt--;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_p2pwq_lock);
    return ok;
}

static void p2pwq_clear(void) {
    AcquireSRWLockExclusive(&g_p2pwq_lock);
    g_p2pwq_head = 0;
    g_p2pwq_cnt = 0;
    ReleaseSRWLockExclusive(&g_p2pwq_lock);
}

int sr4_steam_p2p_send(uint64_t remote_steamid, const void *data, int len, int reliability_mode) {
    Sr4P2pWork w;
    if (!steamid64_valid(remote_steamid)) return 0;
    if (len < 0 || len > SR4_FRAME_MAX_LEN) return 0;
    if (len > 0 && !data) return 0;
    memset(&w, 0, sizeof(w));
    w.kind = PW_SEND;
    w.remote = remote_steamid;
    w.len = len;
    if (reliability_mode == 1) w.rel = 1;
    else if (reliability_mode == 2) w.rel = 2;
    else w.rel = 0;
    if (len > 0) memcpy(w.data, data, (size_t)len);
    sr4_log_diag("steam p2p: send queued len=%d rel=%d remote=%x:%x", len, w.rel,
                 (unsigned)(remote_steamid >> 32), (unsigned)remote_steamid);
    return p2pwq_push(&w);
}

int sr4_steam_p2p_accept(uint64_t remote_steamid) {
    Sr4P2pWork w;
    if (!steamid64_valid(remote_steamid)) return 0;
    memset(&w, 0, sizeof(w));
    w.kind = PW_ACCEPT;
    w.remote = remote_steamid;
    return p2pwq_push(&w);
}

int sr4_steam_p2p_close(uint64_t remote_steamid) {
    Sr4P2pWork w;
    memset(&w, 0, sizeof(w));
    w.kind = PW_CLOSE;
    w.remote = remote_steamid;
    return p2pwq_push(&w);
}

static int peer_find_conn(HSteamNetConnection conn) {
    int i;
    if (conn == 0) return -1;
    for (i = 0; i < SR4_PEER_MAX; i++) {
        if (g_peers[i].state != PEER_IDLE && g_peers[i].conn == conn) return i;
    }
    return -1;
}

static int peer_find_remote(uint64_t remote, int live_only) {
    int i;
    if (remote == 0) return -1;
    for (i = 0; i < SR4_PEER_MAX; i++) {
        if (g_peers[i].remote == remote && (!live_only || g_peers[i].state != PEER_IDLE)) return i;
    }
    return -1;
}

static int peer_alloc(void) {
    int i;
    for (i = 0; i < SR4_PEER_MAX; i++) {
        if (g_peers[i].state == PEER_IDLE) return i;
    }
    return -1;
}

static void peer_free_q(Sr4Peer *p) {
    Sr4Frame *f = p->q_head;
    while (f) {
        Sr4Frame *n = f->next;
        free(f);
        f = n;
    }
    p->q_head = p->q_tail = NULL;
    p->q_frames = 0;
    p->q_bytes = 0;
}

static void peer_free(int idx) {
    Sr4Peer *p = &g_peers[idx];
    peer_free_q(p);
    memset(p, 0, sizeof(*p));
    p->state = PEER_IDLE;
}

static void peer_prune_old(Sr4Peer *p, uint64_t now) {
    while (p->q_head && now - p->q_head->enq_ms > SR4_PEER_Q_MAX_AGE_MS) {
        Sr4Frame *f = p->q_head;
        p->q_head = f->next;
        if (!p->q_head) p->q_tail = NULL;
        p->q_frames--;
        p->q_bytes -= f->len + 4;
        if (p->q_bytes < 0) p->q_bytes = 0;
        free(f);
    }
}

static int peer_queue_frame(Sr4Peer *p, const unsigned char *data, int len, int rel, uint64_t now) {
    Sr4Frame *f;
    peer_prune_old(p, now);
    if (len < 0 || len > SR4_FRAME_MAX_LEN) return 0;
    if (rel != 1) rel = (rel == 2) ? 2 : 0;
    if (p->q_frames >= SR4_PEER_Q_MAX_FRAMES || p->q_bytes + len + 4 > SR4_PEER_Q_MAX_BYTES) {
        /* Drop the oldest non-reliable frame to make room, if any. */
        Sr4Frame *prev = NULL, *cur = p->q_head;
        while (cur && cur->rel == 1) { prev = cur; cur = cur->next; }
        if (cur) {
            if (prev) prev->next = cur->next; else p->q_head = cur->next;
            if (p->q_tail == cur) p->q_tail = prev;
            p->q_frames--;
            p->q_bytes -= cur->len + 4;
            free(cur);
        } else {
            return 0;
        }
    }
    f = (Sr4Frame *)malloc(sizeof(Sr4Frame));
    if (!f) return 0;
    f->next = NULL;
    f->len = len;
    f->rel = rel;
    f->enq_ms = now;
    if (len > 0) memcpy(f->data, data, (size_t)len);
    if (p->q_tail) p->q_tail->next = f; else p->q_head = f;
    p->q_tail = f;
    p->q_frames++;
    p->q_bytes += len + 4;
    return 1;
}

static void emit_p2p_closed(uint64_t remote, int reason, int state, const char *debug) {
    Sr4SteamEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.type = SR4_SEV_P2P_CLOSED;
    ev.u0 = remote;
    ev.i0 = reason;
    ev.i1 = state;
    if (debug) strncpy(ev.s0, debug, sizeof(ev.s0) - 1);
    emit_ev(&ev);
}

static void emit_p2p_event(int type, uint64_t remote) {
    Sr4SteamEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.type = type;
    ev.u0 = remote;
    emit_ev(&ev);
}

/* Send queued frames of a connected peer (tick / game thread). */
static void peer_flush(int idx) {
    Sr4Peer *p = &g_peers[idx];
    if (p->state != PEER_CONNECTED || p->conn == 0) return;
    while (p->q_head) {
        Sr4Frame *f = p->q_head;
        unsigned char buf[4 + SR4_FRAME_MAX_LEN];
        int flags = (f->rel == 1) ? k_nSteamNetworkingSend_Reliable
                  : (f->rel == 2) ? k_nSteamNetworkingSend_Unreliable
                                  : k_nSteamNetworkingSend_UnreliableNoDelay;
        int64_t msgNum = 0;
        EResult r;
        buf[0] = 0xE5;
        buf[1] = 0; /* channel */
        buf[2] = (unsigned char)(f->len & 0xFF);
        buf[3] = (unsigned char)((f->len >> 8) & 0xFF);
        if (f->len > 0) memcpy(buf + 4, f->data, (size_t)f->len);
        r = g_api.ns_SendMessageToConnection(g_ns, p->conn, buf, (uint32)(4 + f->len), flags, &msgNum);
        if ((unsigned)r == (unsigned)k_EResultOK) {
            p->q_head = f->next;
            if (!p->q_head) p->q_tail = NULL;
            p->q_frames--;
            p->q_bytes -= f->len + 4;
            if (p->q_bytes < 0) p->q_bytes = 0;
            free(f);
        } else if ((unsigned)r == (unsigned)k_EResultLimitExceeded || (unsigned)r == (unsigned)k_EResultIgnored) {
            p->backoff_until_ms = now_ms() + 50;
            break;
        } else if ((unsigned)r == (unsigned)k_EResultNoConnection) {
            uint64_t remote = p->remote;
            g_api.ns_CloseConnection(g_ns, p->conn, 0, "", false);
            peer_free(idx);
            emit_p2p_closed(remote, 0, k_ESteamNetworkingConnectionState_ProblemDetectedLocally, "no connection");
            return;
        } else {
            p->backoff_until_ms = now_ms() + 50;
            break;
        }
    }
}

static void p2p_handle_work(uint64_t now) {
    int n;
    for (n = 0; n < 64; n++) {
        if (!p2pwq_pop(&g_p2p_cur)) break;
        if (g_p2p_cur.kind == PW_SEND) {
            int idx = peer_find_remote(g_p2p_cur.remote, 1);
            if (idx < 0) {
                idx = peer_alloc();
                if (idx < 0) {
                    sr4_log(SR4_LOG_DEBUG, "steam p2p: peer table full, dropping send");
                    continue;
                }
                memset(&g_peers[idx], 0, sizeof(g_peers[idx]));
                g_peers[idx].state = PEER_IDLE;
                g_peers[idx].remote = g_p2p_cur.remote;
            }
            if (g_peers[idx].state == PEER_IDLE) {
                SteamNetworkingIdentity ident;
                SteamNetworkingConfigValue_t opt;
                HSteamNetConnection h;
                memset(&ident, 0, sizeof(ident));
                ident.m_eType = k_ESteamNetworkingIdentityType_SteamID;
                ident.m_cbSize = 8;
                ident.m_steamID64 = g_p2p_cur.remote;
                opt.m_eValue = k_ESteamNetworkingConfig_SymmetricConnect;
                opt.m_eDataType = k_ESteamNetworkingConfigDataType_Int32;
                memset(&opt.m_val, 0, sizeof(opt.m_val));
                opt.m_val.m_int32 = 1;
                h = g_api.ns_ConnectP2P(g_ns, &ident, 1, 1, &opt);
                if (h == 0) {
                    sr4_log(SR4_LOG_DEBUG, "steam p2p: ConnectP2P failed");
                    peer_free(idx);
                    continue;
                }
                g_peers[idx].state = PEER_CONNECTING;
                g_peers[idx].conn = h;
                g_peers[idx].deadline_ms = now + 15000;
                g_peers[idx].connected_emitted = 0;
                g_api.ns_SetConnectionUserData(g_ns, h, (int64)idx + 1);
                if (g_poll_group) g_api.ns_SetConnectionPollGroup(g_ns, h, g_poll_group);
            }
            if (!peer_queue_frame(&g_peers[idx], g_p2p_cur.data, g_p2p_cur.len, g_p2p_cur.rel, now)) {
                sr4_log(SR4_LOG_DEBUG, "steam p2p: outbound queue full, frame dropped");
            }
            if (g_peers[idx].state == PEER_CONNECTED && now >= g_peers[idx].backoff_until_ms) {
                peer_flush(idx);
            }
        } else if (g_p2p_cur.kind == PW_ACCEPT) {
            int idx = peer_find_remote(g_p2p_cur.remote, 1);
            if (idx >= 0 && g_peers[idx].state == PEER_INCOMING) {
                EResult r = g_api.ns_AcceptConnection(g_ns, g_peers[idx].conn);
                unsigned ur = (unsigned)r;
                g_peers[idx].state = PEER_ACCEPTING;
                g_peers[idx].deadline_ms = now + 10000;
                if (ur != (unsigned)k_EResultOK && ur != (unsigned)k_EResultDuplicateRequest) {
                    sr4_log(SR4_LOG_DEBUG, "steam p2p: AcceptConnection failed (%u)", ur);
                    g_api.ns_CloseConnection(g_ns, g_peers[idx].conn, 0, "accept failed", false);
                    peer_free(idx);
                }
            }
        } else if (g_p2p_cur.kind == PW_CLOSE) {
            int i;
            if (g_p2p_cur.remote == 0) {
                for (i = 0; i < SR4_PEER_MAX; i++) {
                    if (g_peers[i].state != PEER_IDLE) {
                        if (g_peers[i].conn) g_api.ns_CloseConnection(g_ns, g_peers[i].conn, 0, "", false);
                        peer_free(i);
                    }
                }
            } else {
                int idx = peer_find_remote(g_p2p_cur.remote, 1);
                if (idx >= 0) {
                    if (g_peers[idx].conn) g_api.ns_CloseConnection(g_ns, g_peers[idx].conn, 0, "", false);
                    peer_free(idx);
                }
            }
        }
    }
    /* Deadlines and flush for connected peers. */
    {
        int i;
        for (i = 0; i < SR4_PEER_MAX; i++) {
            Sr4Peer *p = &g_peers[i];
            if (p->state == PEER_IDLE) continue;
            if (p->state == PEER_INCOMING && now > p->deadline_ms) {
                g_api.ns_CloseConnection(g_ns, p->conn, 0, "accept timeout", false);
                peer_free(i);
                continue;
            }
            if ((p->state == PEER_CONNECTING || p->state == PEER_ACCEPTING) && p->deadline_ms && now > p->deadline_ms) {
                g_api.ns_CloseConnection(g_ns, p->conn, 0, "connect timeout", false);
                peer_free(i);
                continue;
            }
            if (p->state == PEER_CONNECTED) {
                peer_prune_old(p, now);
                if (now >= p->backoff_until_ms) peer_flush(i);
            }
        }
    }
}

/* ------------------------------------------------------------------ friends / names */

static void cache_name_locked(uint64_t id, const char *name) {
    int i, free_i = -1;
    if (!id) return;
    for (i = 0; i < SR4_NAME_CACHE_MAX; i++) {
        if (g_names[i].id == id) {
            strncpy(g_names[i].name, name, sizeof(g_names[i].name) - 1);
            g_names[i].name[sizeof(g_names[i].name) - 1] = 0;
            return;
        }
        if (free_i < 0 && g_names[i].id == 0) free_i = i;
    }
    if (free_i < 0) free_i = (int)((id >> 4) % SR4_NAME_CACHE_MAX);
    g_names[free_i].id = id;
    strncpy(g_names[free_i].name, name, sizeof(g_names[free_i].name) - 1);
    g_names[free_i].name[sizeof(g_names[free_i].name) - 1] = 0;
}

static void rebuild_friends(void) {
    int n, i, out = 0;
    n = g_api.fr_GetFriendCount(g_fr, k_EFriendFlagImmediate);
    if (n < 0) n = 0;
    if (n > SR4_MAX_FRIENDS) n = SR4_MAX_FRIENDS;
    for (i = 0; i < n; i++) {
        uint64_t fid = g_api.fr_GetFriendByIndex(g_fr, i, k_EFriendFlagImmediate);
        Sr4Friend *f = &g_friends_tmp[out];
        const char *nm;
        const char *rp;
        FriendGameInfo_t gi;
        if (!steamid64_valid(fid)) continue;
        memset(f, 0, sizeof(*f));
        f->steamid = fid;
        nm = g_api.fr_GetFriendPersonaName(g_fr, fid);
        if (nm && nm[0]) {
            strncpy(f->name, nm, sizeof(f->name) - 1);
        } else {
            nm = g_api.fr_GetPlayerNickname(g_fr, fid);
            if (nm && nm[0]) strncpy(f->name, nm, sizeof(f->name) - 1);
        }
        f->state = (int)g_api.fr_GetFriendPersonaState(g_fr, fid);
        memset(&gi, 0, sizeof(gi));
        if (g_api.fr_GetFriendGamePlayed(g_fr, fid, &gi) && ((uint32_t)(gi.m_gameID & 0xFFFFFFULL) == g_appid) && gi.m_gameID != 0) {
            f->in_game = 1;
            f->game_lobby = gi.m_steamIDLobby;
        }
        rp = g_api.fr_GetFriendRichPresence(g_fr, fid, "connect");
        if (rp && strncmp(rp, "-connect-lobby=", 15) == 0) f->joinable = 1;
        out++;
    }
    AcquireSRWLockExclusive(&g_data_lock);
    g_friend_count = out;
    if (out > 0) memcpy(g_friends, g_friends_tmp, sizeof(Sr4Friend) * (size_t)out);
    ReleaseSRWLockExclusive(&g_data_lock);
}

/* ------------------------------------------------------------------ NAT */

static void update_nat(void) {
    SteamRelayNetworkStatus_t st;
    int avail = 0, nat = 2;
    memset(&st, 0, sizeof(st));
    (void)g_api.nu_GetRelayNetworkStatus(g_nu, &st);
    avail = st.m_eAvail;
    if (avail == (int)k_ESteamNetworkingAvailability_Current) {
        int i, relayed = 0;
        for (i = 0; i < SR4_PEER_MAX; i++) {
            if (g_peers[i].state == PEER_CONNECTED && g_peers[i].conn) {
                SteamNetConnectionInfo_t ci;
                memset(&ci, 0, sizeof(ci));
                if (g_api.ns_GetConnectionInfo(g_ns, g_peers[i].conn, &ci) && (ci.m_nFlags & k_nSteamNetConnectionInfoFlags_Relayed)) {
                    relayed = 1;
                    break;
                }
            }
        }
        nat = relayed ? 2 : 1;
    } else if (avail == (int)k_ESteamNetworkingAvailability_Failed || avail == (int)k_ESteamNetworkingAvailability_CannotTry) {
        nat = 3;
    } else {
        nat = 2;
    }
    AcquireSRWLockExclusive(&g_data_lock);
    g_nat_type = nat;
    ReleaseSRWLockExclusive(&g_data_lock);
}

/* ------------------------------------------------------------------ lobby events */

static void handle_created(const LobbyCreated_t *lc) {
    Sr4SteamEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.type = SR4_SEV_CREATE_DONE;
    ev.token = g_pc.token;
    if (lc->m_eResult == k_EResultOK && steamid64_valid(lc->m_ulSteamIDLobby)) {
        uint64_t lobby = lc->m_ulSteamIDLobby;
        int n = 0, ok = 1, i;
        int limit = g_pc.max_members;
        int joinable;
        if (limit < 1) limit = 1;
        if (limit > 250) limit = 250;
        joinable = (g_pc.jip || attr_in_game(g_pc.attrs, g_pc.nattrs) != 1) ? 1 : 0;
        if (encode_attrs(g_pc.attrs, g_pc.nattrs, g_pc.host_puid, g_host_kv, &n) < 0) ok = 0;
        if (ok) {
            for (i = 0; i < n; i++) {
                if (!g_api.mm_SetLobbyData(g_mm, lobby, g_host_kv[i].key, g_host_kv[i].val)) { ok = 0; break; }
            }
        }
        if (ok && !g_api.mm_SetLobbyMemberLimit(g_mm, lobby, limit)) ok = 0;
        if (ok && !g_api.mm_SetLobbyJoinable(g_mm, lobby, joinable ? true : false)) ok = 0;
        if (ok) {
            g_host_kv_n = n;
            g_host_limit = limit;
            g_active_joinable = joinable;
            strncpy(g_pc_host_puid, g_pc.host_puid, sizeof(g_pc_host_puid) - 1);
            g_pc_host_puid[sizeof(g_pc_host_puid) - 1] = 0;
            AcquireSRWLockExclusive(&g_data_lock);
            g_active_valid = 1;
            g_active_is_host = 1;
            g_active_lobby = lobby;
            g_active_host_id = g_local_id;
            ReleaseSRWLockExclusive(&g_data_lock);
            refresh_active();
            ev.code = 1;
            ev.u0 = lobby;
            sr4_log(SR4_LOG_INFO, "steam lobby: created %x:%x (limit %d, joinable %d)",
                    (unsigned)(lobby >> 32), (unsigned)lobby, limit, joinable);
        } else {
            g_api.mm_LeaveLobby(g_mm, lobby);
            ev.code = 0;
            sr4_log(SR4_LOG_INFO, "steam lobby: create data setup failed, left lobby");
        }
    } else {
        ev.code = 0;
        if (lc->m_eResult == k_EResultRateLimitExceeded) g_create_backoff_ms = now_ms() + 2000;
        sr4_log(SR4_LOG_INFO, "steam lobby: CreateLobby failed (eresult %u lobby=%x:%x)", (unsigned)lc->m_eResult,
                (unsigned)(lc->m_ulSteamIDLobby >> 32), (unsigned)lc->m_ulSteamIDLobby);
    }
    g_pc.active = 0;
    emit_ev(&ev);
}

static void finalize_join(uint64_t lobby, int resp) {
    Sr4SteamEvent ev;
    memset(&ev, 0, sizeof(ev));
    ev.type = SR4_SEV_JOIN_DONE;
    ev.token = g_pj.token;
    ev.u0 = lobby;
    if (resp == k_EChatRoomEnterResponseSuccess) {
        uint64_t owner, hid;
        char hp[64];
        int lost = 0;
        build_snapshot(lobby, &g_scratch_snap, 0);
        owner = g_scratch_snap.owner;
        hid = g_pj.host_id;
        if (snap_copy_val(&g_scratch_snap, "S4SHIM_HOST", hp, (int)sizeof(hp))) {
            char stripped[64];
            strip_s_prefix(stripped, (int)sizeof(stripped), hp);
            if (stripped[0]) {
                if (hid == 0) hid = steamid_from_puid(stripped);
                strncpy(g_pj.host_puid, stripped, sizeof(g_pj.host_puid) - 1);
                g_pj.host_puid[sizeof(g_pj.host_puid) - 1] = 0;
            }
        }
        if (hid == 0) hid = steamid_from_puid(g_pj.host_puid);
        if (owner == g_local_id) lost = 1;
        else if (hid != 0 && owner != hid) lost = 2;
        if (lost) {
            g_api.mm_LeaveLobby(g_mm, lobby);
            ev.code = k_EChatRoomEnterResponseDoesntExist;
            ev.i0 = 2;
            sr4_log(SR4_LOG_INFO, "steam lobby: joined lobby owner mismatch (owner self or not host), session lost");
        } else {
            AcquireSRWLockExclusive(&g_data_lock);
            g_active_valid = 1;
            g_active_is_host = 0;
            g_active_lobby = lobby;
            g_active_host_id = hid ? hid : owner;
            g_active_snap = g_scratch_snap;
            ReleaseSRWLockExclusive(&g_data_lock);
            g_host_kv_n = 0;
            g_host_limit = 0;
            ev.code = k_EChatRoomEnterResponseSuccess;
            ev.i0 = 0;
            sr4_log(SR4_LOG_INFO, "steam lobby: joined lobby");
        }
    } else {
        ev.code = resp;
        ev.i0 = 0;
        sr4_log(SR4_LOG_INFO, "steam lobby: JoinLobby failed (enter response %d)", resp);
    }
    memset(&g_pj, 0, sizeof(g_pj));
    emit_ev(&ev);
}

static int joinhost_enter_delay(void) {
    uint64_t now = now_ms();
    int delay = g_pj.retry_ms;
    if (delay <= 0) delay = 500;
    if (now + (uint64_t)delay >= g_pj.deadline_ms) return 0;
    g_pj.not_before_ms = now + (uint64_t)delay;
    g_pj.retry_ms = delay * 2;
    if (g_pj.retry_ms > 4000) g_pj.retry_ms = 4000;
    g_pj.phase = PJ_HOST_ISSUE;
    g_pj.attempts++;
    return 1;
}

static void search_finalize(void) {
    Sr4SteamEvent ev;
    int i, out = 0;
    AcquireSRWLockExclusive(&g_data_lock);
    g_search_count = 0;
    ReleaseSRWLockExclusive(&g_data_lock);
    for (i = 0; i < g_ps.count && out < g_ps.max_results && out < SR4_MAX_SEARCH_RESULTS; i++) {
        const char *ver;
        build_snapshot(g_ps.ids[i], &g_scratch_snap, 0);
        ver = snap_find(&g_scratch_snap, "S4SHIM_VER");
        if (!ver || strncmp(ver, "s:", 2) != 0 || ver[2] == 0) continue;
        AcquireSRWLockExclusive(&g_data_lock);
        if (out < SR4_MAX_SEARCH_RESULTS) {
            g_search_results[out] = g_scratch_snap;
            out++;
            g_search_count = out;
        }
        ReleaseSRWLockExclusive(&g_data_lock);
    }
    memset(&ev, 0, sizeof(ev));
    ev.type = SR4_SEV_SEARCH_DONE;
    ev.code = 1;
    ev.token = g_ps.token;
    ev.i0 = out;
    g_ps.active = 0;
    sr4_log(SR4_LOG_INFO, "steam lobby: search finished with %d shim lobbies", out);
    emit_ev(&ev);
}

static void search_on_matchlist(uint32_t matching) {
    int cnt, i;
    g_list_owner = LIST_NONE;
    cnt = (int)matching;
    if (cnt < 0) cnt = 0;
    if (cnt > g_ps.max_results) cnt = g_ps.max_results;
    if (cnt > SR4_MAX_SEARCH_RESULTS) cnt = SR4_MAX_SEARCH_RESULTS;
    g_ps.count = 0;
    g_ps.waiting = 0;
    for (i = 0; i < cnt; i++) {
        uint64_t lobby = g_api.mm_GetLobbyByIndex(g_mm, i);
        int idx;
        if (!steamid64_valid(lobby)) continue;
        idx = g_ps.count;
        g_ps.ids[idx] = lobby;
        if (g_api.mm_GetLobbyDataCount(g_mm, lobby) <= 0) {
            g_ps.st[idx] = 1;
            g_api.mm_RequestLobbyData(g_mm, lobby);
            g_ps.waiting++;
        } else {
            g_ps.st[idx] = 2;
        }
        g_ps.count++;
    }
    g_ps.prefetch_deadline_ms = now_ms() + 3000;
    if (g_ps.waiting == 0) search_finalize();
    else g_ps.phase = PS_PREFETCH;
}

static void joinhost_on_matchlist(uint32_t matching) {
    g_list_owner = LIST_NONE;
    if (matching >= 1) {
        uint64_t lobby = g_api.mm_GetLobbyByIndex(g_mm, 0);
        if (steamid64_valid(lobby) && g_api.mm_JoinLobby(g_mm, lobby) != 0) {
            g_pj.lobby = lobby;
            g_pj.phase = PJ_WAIT_ENTER;
            g_pj.step_deadline_ms = now_ms() + 10000;
            return;
        }
    }
    if (!joinhost_enter_delay()) {
        emit_simple(SR4_SEV_JOIN_DONE, 0, 1, g_pj.token, g_pj.lobby);
        memset(&g_pj, 0, sizeof(g_pj));
    }
}

static void handle_data_update(const LobbyDataUpdate_t *du) {
    if (g_pc.active) return; /* ignore 505 for new lobby during CREATE */
    if (g_ps.active && g_ps.phase == PS_PREFETCH && du->m_bSuccess && du->m_ulSteamIDLobby == du->m_ulSteamIDMember) {
        int i;
        for (i = 0; i < g_ps.count; i++) {
            if (g_ps.ids[i] == du->m_ulSteamIDLobby && g_ps.st[i] == 1) {
                g_ps.st[i] = 2;
                if (g_ps.waiting > 0) g_ps.waiting--;
                break;
            }
        }
        if (g_ps.waiting == 0) search_finalize();
        return;
    }
    if (g_active_valid && du->m_ulSteamIDLobby == g_active_lobby) {
        if (du->m_bSuccess) refresh_active();
        if (!g_active_is_host || du->m_bSuccess) {
            Sr4SteamEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.type = SR4_SEV_LOBBY_DATA;
            ev.u0 = du->m_ulSteamIDLobby;
            ev.u1 = du->m_ulSteamIDMember;
            ev.code = du->m_bSuccess ? 1 : 0;
            emit_ev(&ev);
        }
    }
}

static void handle_chat_update(const LobbyChatUpdate_t *cu) {
    uint64_t now_lobby = cu->m_ulSteamIDLobby;
    if (!g_active_valid || now_lobby != g_active_lobby) return;
    if (cu->m_ulSteamIDUserChanged == g_local_id &&
        (cu->m_rgfChatMemberStateChange & (k_EChatMemberStateChangeLeft | k_EChatMemberStateChangeDisconnected |
                                           k_EChatMemberStateChangeKicked | k_EChatMemberStateChangeBanned))) {
        uint64_t lobby = g_active_lobby;
        clear_active();
        emit_simple(SR4_SEV_LOBBY_LOST, 0, 1, NULL, lobby);
        return;
    }
    {
        uint64_t owner = g_api.mm_GetLobbyOwner(g_mm, g_active_lobby);
        uint64_t recorded = g_active_host_id;
        int host_left = 0;
        if (!g_active_is_host) {
            if (owner == 0) host_left = 1;
            else if (owner == g_local_id) host_left = 1;
            else if (recorded != 0 && owner != recorded) host_left = 1;
        }
        if (host_left) {
            uint64_t lobby = g_active_lobby;
            g_api.mm_LeaveLobby(g_mm, g_active_lobby);
            clear_active();
            emit_simple(SR4_SEV_LOBBY_LOST, 0, 2, NULL, lobby);
            return;
        }
    }
    refresh_active();
    {
        Sr4SteamEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_MEMBER;
        ev.u0 = cu->m_ulSteamIDLobby;
        ev.u1 = cu->m_ulSteamIDUserChanged;
        ev.u2 = cu->m_ulSteamIDMakingChange;
        ev.bits = cu->m_rgfChatMemberStateChange;
        emit_ev(&ev);
    }
}

static void handle_kicked(const LobbyKicked_t *lk) {
    if (g_active_valid && lk->m_ulSteamIDLobby == g_active_lobby) {
        uint64_t lobby = g_active_lobby;
        int disc = lk->m_bKickedDueToDisconnect ? 1 : 0;
        clear_active();
        if (!disc) g_api.mm_LeaveLobby(g_mm, lobby);
        emit_simple(SR4_SEV_LOBBY_LOST, 0, 3, NULL, lobby);
    }
}

static void handle_conn_status(const SteamNetConnectionStatusChangedCallback_t *cs) {
    uint64_t now = now_ms();
    HSteamNetConnection h = cs->m_hConn;
    const SteamNetConnectionInfo_t *info = &cs->m_info;
    int state = info->m_eState;
    int hls = (int)info->m_hListenSocket;
    uint64_t remote = 0;
    int idx;
    if (info->m_identityRemote.m_eType == k_ESteamNetworkingIdentityType_SteamID) {
        remote = info->m_identityRemote.m_steamID64;
    }
    idx = peer_find_conn(h);
    if (state == k_ESteamNetworkingConnectionState_Connected) {
        if (idx >= 0) {
            Sr4Peer *p = &g_peers[idx];
            if (p->state != PEER_CONNECTED) {
                p->state = PEER_CONNECTED;
                p->deadline_ms = 0;
                if (!p->connected_emitted) {
                    p->connected_emitted = 1;
                    emit_p2p_event(SR4_SEV_P2P_CONNECTED, p->remote);
                }
                peer_flush(idx);
            }
        } else if (steamid64_valid(remote) && remote != g_local_id) {
            int other = peer_find_remote(remote, 1);
            if (other >= 0 && g_peers[other].state != PEER_CONNECTED) {
                /* Symmetric connect completed through a second connection handle:
                 * adopt it into the existing peer slot instead of duplicating. */
                HSteamNetConnection old = g_peers[other].conn;
                g_peers[other].conn = h;
                if (old && old != h) g_api.ns_CloseConnection(g_ns, old, 0, "symmetric merge", false);
                if (g_poll_group) g_api.ns_SetConnectionPollGroup(g_ns, h, g_poll_group);
                g_api.ns_SetConnectionUserData(g_ns, h, (int64)other + 1);
                g_peers[other].state = PEER_CONNECTED;
                g_peers[other].deadline_ms = 0;
                if (!g_peers[other].connected_emitted) {
                    g_peers[other].connected_emitted = 1;
                    emit_p2p_event(SR4_SEV_P2P_CONNECTED, g_peers[other].remote);
                }
                peer_flush(other);
            } else {
                idx = peer_alloc();
                if (idx < 0) {
                    g_api.ns_CloseConnection(g_ns, h, 0, "peer table full", false);
                    return;
                }
                memset(&g_peers[idx], 0, sizeof(g_peers[idx]));
                g_peers[idx].state = PEER_CONNECTED;
                g_peers[idx].remote = remote;
                g_peers[idx].conn = h;
                g_peers[idx].connected_emitted = 1;
                g_api.ns_SetConnectionUserData(g_ns, h, (int64)idx + 1);
                if (g_poll_group) g_api.ns_SetConnectionPollGroup(g_ns, h, g_poll_group);
                emit_p2p_event(SR4_SEV_P2P_CONNECTED, remote);
            }
        }
    } else if (state == k_ESteamNetworkingConnectionState_Connecting) {
        if (hls != 0 && hls == (int)g_listen_sock) {
            if (!steamid64_valid(remote) || remote == g_local_id) {
                g_api.ns_CloseConnection(g_ns, h, 0, "bad identity", false);
                return;
            }
            if (idx >= 0) {
                /* Symmetric connect turned our outbound connection into an inbound one. */
                unsigned ur = (unsigned)g_api.ns_AcceptConnection(g_ns, h);
                if (ur != (unsigned)k_EResultOK && ur != (unsigned)k_EResultDuplicateRequest &&
                    ur != (unsigned)k_EResultInvalidState) {
                    g_api.ns_CloseConnection(g_ns, h, 0, "accept failed", false);
                    peer_free(idx);
                } else {
                    if (g_poll_group) g_api.ns_SetConnectionPollGroup(g_ns, h, g_poll_group);
                    if (g_peers[idx].state == PEER_INCOMING) g_peers[idx].state = PEER_ACCEPTING;
                }
            } else {
                int other = peer_find_remote(remote, 1);
                if (other >= 0 && g_peers[other].state == PEER_CONNECTING) {
                    /* Our outbound ConnectP2P and the peer's outbound attempt met.
                     * Accept the inbound handle and retarget the slot to it. */
                    HSteamNetConnection old = g_peers[other].conn;
                    unsigned ur = (unsigned)g_api.ns_AcceptConnection(g_ns, h);
                    if (ur == (unsigned)k_EResultOK || ur == (unsigned)k_EResultDuplicateRequest ||
                        ur == (unsigned)k_EResultInvalidState) {
                        g_peers[other].conn = h;
                        if (old && old != h) g_api.ns_CloseConnection(g_ns, old, 0, "symmetric merge", false);
                        g_api.ns_SetConnectionUserData(g_ns, h, (int64)other + 1);
                        if (g_poll_group) g_api.ns_SetConnectionPollGroup(g_ns, h, g_poll_group);
                    } else {
                        sr4_log(SR4_LOG_DEBUG, "steam p2p: symmetric accept failed (%u)", ur);
                        g_api.ns_CloseConnection(g_ns, h, 0, "accept failed", false);
                    }
                    return;
                }
                if (other >= 0) {
                    g_api.ns_CloseConnection(g_ns, h, 0, "duplicate", false);
                    return;
                }
                idx = peer_alloc();
                if (idx < 0) {
                    g_api.ns_CloseConnection(g_ns, h, 0, "peer table full", false);
                    return;
                }
                memset(&g_peers[idx], 0, sizeof(g_peers[idx]));
                g_peers[idx].state = PEER_INCOMING;
                g_peers[idx].remote = remote;
                g_peers[idx].conn = h;
                g_peers[idx].deadline_ms = now + 1500;
                g_api.ns_SetConnectionUserData(g_ns, h, (int64)idx + 1);
                if (g_poll_group) g_api.ns_SetConnectionPollGroup(g_ns, h, g_poll_group);
                {
                    Sr4SteamEvent ev;
                    memset(&ev, 0, sizeof(ev));
                    ev.type = SR4_SEV_P2P_REQUEST;
                    ev.u0 = remote;
                    strcpy(ev.s0, "CHAT");
                    emit_ev(&ev);
                }
            }
        }
    } else if (state == k_ESteamNetworkingConnectionState_ClosedByPeer ||
               state == k_ESteamNetworkingConnectionState_ProblemDetectedLocally) {
        if (idx >= 0) {
            Sr4Peer *p = &g_peers[idx];
            uint64_t r = p->remote;
            int was_connected = (p->state == PEER_CONNECTED);
            if (was_connected) {
                emit_p2p_closed(r, info->m_eEndReason, state, info->m_szEndDebug);
            }
            g_api.ns_CloseConnection(g_ns, h, 0, "", false);
            peer_free(idx);
        }
    } else if (state == k_ESteamNetworkingConnectionState_None) {
        if (idx >= 0) peer_free(idx);
    }
    /* FindingRoute (2): stay in current state. */
}

static void handle_raw_event(const Sr4EvRaw *raw) {
    switch (raw->type) {
    case EV_LOBBY_ENTER: {
        if (raw->size >= (int)sizeof(LobbyEnter_t)) {
            LobbyEnter_t le;
            memcpy(&le, raw->data, sizeof(le));
            if (g_pj.active && g_pj.phase == PJ_WAIT_ENTER && le.m_ulSteamIDLobby == g_pj.lobby) {
                finalize_join(le.m_ulSteamIDLobby, (int)le.m_EChatRoomEnterResponse);
            }
        }
        break;
    }
    case EV_LOBBY_DATA:
        if (raw->size >= (int)sizeof(LobbyDataUpdate_t)) {
            LobbyDataUpdate_t du;
            memcpy(&du, raw->data, sizeof(du));
            handle_data_update(&du);
        }
        break;
    case EV_LOBBY_CHAT:
        if (raw->size >= (int)sizeof(LobbyChatUpdate_t)) {
            LobbyChatUpdate_t cu;
            memcpy(&cu, raw->data, sizeof(cu));
            handle_chat_update(&cu);
        }
        break;
    case EV_MATCH_LIST:
        if (raw->size >= (int)sizeof(LobbyMatchList_t)) {
            LobbyMatchList_t ml;
            memcpy(&ml, raw->data, sizeof(ml));
            if (g_list_owner == LIST_SEARCH && g_ps.active && g_ps.phase == PS_WAIT_510) {
                search_on_matchlist(ml.m_nLobbiesMatching);
            } else if (g_list_owner == LIST_JOINHOST && g_pj.active && g_pj.phase == PJ_HOST_WAIT_510) {
                joinhost_on_matchlist(ml.m_nLobbiesMatching);
            }
        }
        break;
    case EV_LOBBY_KICKED:
        if (raw->size >= (int)sizeof(LobbyKicked_t)) {
            LobbyKicked_t lk;
            memcpy(&lk, raw->data, sizeof(lk));
            handle_kicked(&lk);
        }
        break;
    case EV_LOBBY_CREATED:
        if (raw->size >= (int)sizeof(LobbyCreated_t)) {
            LobbyCreated_t lc;
            memcpy(&lc, raw->data, sizeof(lc));
            if (g_pc.active) handle_created(&lc);
        }
        break;
    case EV_CONN_STATUS:
        if (raw->size >= (int)sizeof(SteamNetConnectionStatusChangedCallback_t)) {
            static SteamNetConnectionStatusChangedCallback_t cs;
            memcpy(&cs, raw->data, sizeof(cs));
            handle_conn_status(&cs);
        }
        break;
    case EV_RELAY_STATUS:
        /* NAT type is recomputed every tick from GetRelayNetworkStatus. */
        break;
    case EV_PERSONA_STATE:
        sr4_steam_friends_dirty();
        break;
    case EV_JOIN_REQUESTED:
        if (raw->size >= (int)sizeof(GameLobbyJoinRequested_t)) {
            GameLobbyJoinRequested_t jr;
            memcpy(&jr, raw->data, sizeof(jr));
            if (!g_pj.active && !g_pc.active && !g_active_valid && steamid64_valid(jr.m_steamIDLobby)) {
                if (g_api.mm_JoinLobby(g_mm, jr.m_steamIDLobby) != 0) {
                    memset(&g_pj, 0, sizeof(g_pj));
                    g_pj.active = 1;
                    g_pj.phase = PJ_WAIT_ENTER;
                    g_pj.token = NULL;
                    g_pj.lobby = jr.m_steamIDLobby;
                    g_pj.step_deadline_ms = now_ms() + 15000;
                }
            }
        }
        break;
    case EV_RICH_PRESENCE:
        if (raw->size >= (int)sizeof(FriendRichPresenceUpdate_t)) {
            FriendRichPresenceUpdate_t rp;
            memcpy(&rp, raw->data, sizeof(rp));
            if (rp.m_nAppID == 0 || rp.m_nAppID == g_appid) {
                const char *v = g_api.fr_GetFriendRichPresence(g_fr, rp.m_steamIDFriend, "connect");
                if (!v || !v[0]) g_api.fr_RequestFriendRichPresence(g_fr, rp.m_steamIDFriend);
                sr4_steam_friends_dirty();
            }
        }
        break;
    default:
        break;
    }
}

/* ------------------------------------------------------------------ op processing */

static void op_fail_event(int kind, void *token) {
    switch (kind) {
    case OP_CREATE: emit_simple(SR4_SEV_CREATE_DONE, 0, 0, token, 0); break;
    case OP_UPDATE: emit_simple(SR4_SEV_UPDATE_DONE, 0, 0, token, 0); break;
    case OP_LEAVE: emit_simple(SR4_SEV_LEAVE_DONE, 0, 0, token, 0); break;
    case OP_JOIN_ID:
    case OP_JOIN_HOST: emit_simple(SR4_SEV_JOIN_DONE, 0, 1, token, 0); break;
    case OP_SEARCH: emit_simple(SR4_SEV_SEARCH_DONE, 0, 0, token, 0); break;
    case OP_INVITE: emit_simple(SR4_SEV_INVITE_DONE, 0, 0, token, 0); break;
    case OP_USERINFO: emit_simple(SR4_SEV_USERINFO, 0, 0, token, 0); break;
    default: break;
    }
}

static void handle_update_op(const Sr4Op *op) {
    Sr4SteamEvent ev;
    int ok = 1, i, j, newn = 0, limit, joinable;
    uint64_t lobby;
    memset(&ev, 0, sizeof(ev));
    ev.type = SR4_SEV_UPDATE_DONE;
    ev.token = op->token;
    if (!g_active_valid || !g_active_is_host || g_pc.active) {
        emit_ev(&ev);
        return;
    }
    lobby = g_active_lobby;
    ev.u0 = lobby;
    if (encode_attrs(op->attrs, op->nattrs, g_pc_host_puid, g_scratch_kv, &newn) < 0) {
        emit_ev(&ev);
        return;
    }
    for (i = 0; i < newn && ok; i++) {
        const char *old = kv_find(g_host_kv, g_host_kv_n, g_scratch_kv[i].key);
        if (!old || strcmp(old, g_scratch_kv[i].val) != 0) {
            if (!g_api.mm_SetLobbyData(g_mm, lobby, g_scratch_kv[i].key, g_scratch_kv[i].val)) ok = 0;
        }
    }
    for (j = 0; j < g_host_kv_n && ok; j++) {
        if (!kv_find(g_scratch_kv, newn, g_host_kv[j].key)) {
            if (!g_api.mm_DeleteLobbyData(g_mm, lobby, g_host_kv[j].key)) ok = 0;
        }
    }
    limit = op->i0;
    if (limit < 1) limit = 1;
    if (limit > 250) limit = 250;
    if (ok && limit < g_host_limit) {
        if (!g_api.mm_SetLobbyMemberLimit(g_mm, lobby, limit)) ok = 0;
        else g_host_limit = limit;
    }
    joinable = (op->i1 || attr_in_game(op->attrs, op->nattrs) != 1) ? 1 : 0;
    if (ok && joinable != g_active_joinable) {
        if (!g_api.mm_SetLobbyJoinable(g_mm, lobby, joinable ? true : false)) ok = 0;
        else g_active_joinable = joinable;
    }
    if (ok) {
        g_host_kv_n = newn;
        memcpy(g_host_kv, g_scratch_kv, sizeof(Sr4Kv) * (size_t)newn);
        refresh_active();
        ev.code = 1;
    }
    emit_ev(&ev);
}

static void process_op(const Sr4Op *op) {
    Sr4SteamEvent ev;
    switch (op->kind) {
    case OP_CREATE: {
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_CREATE_DONE;
        ev.token = op->token;
        if (g_pc.active || g_active_valid || g_active_is_host) {
            sr4_log(SR4_LOG_INFO, "steam lobby: create skipped (pc=%d active=%d host=%d)", g_pc.active, g_active_valid, g_active_is_host);
            emit_ev(&ev);
            break;
        }
        if (now_ms() < g_create_backoff_ms) {
            sr4_log(SR4_LOG_INFO, "steam lobby: create deferred (rate-limit backoff)");
            emit_ev(&ev);
            break;
        }
        memset(&g_pc, 0, sizeof(g_pc));
        g_pc.active = 1;
        g_pc.token = op->token;
        g_pc.max_members = op->i0;
        g_pc.jip = op->i1;
        g_pc.nattrs = op->nattrs;
        if (op->nattrs > 0) memcpy(g_pc.attrs, op->attrs, sizeof(Sr4Attr) * (size_t)op->nattrs);
        strip_s_prefix(g_pc.host_puid, (int)sizeof(g_pc.host_puid), op->s0);
        g_pc.deadline_ms = now_ms() + 15000;
        {
            int limit = g_pc.max_members;
            SteamAPICall_t call;
            if (limit < 1) limit = 1;
            if (limit > 250) limit = 250;
            call = g_api.mm_CreateLobby(g_mm, k_ELobbyTypePublic, limit);
            if (call == 0) {
                sr4_log(SR4_LOG_INFO, "steam lobby: CreateLobby returned no call handle (limit %d)", limit);
                g_pc.active = 0;
                emit_ev(&ev);
            } else {
                sr4_log(SR4_LOG_INFO, "steam lobby: CreateLobby requested (limit %d, call %x:%x)", limit,
                        (unsigned)(call >> 32), (unsigned)call);
            }
        }
        break;
    }
    case OP_UPDATE:
        handle_update_op(op);
        break;
    case OP_LEAVE: {
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_LEAVE_DONE;
        ev.token = op->token;
        if (g_active_valid && (op->u0 == 0 || op->u0 == g_active_lobby)) {
            uint64_t lobby = g_active_lobby;
            g_api.mm_LeaveLobby(g_mm, lobby);
            clear_active();
        }
        ev.code = 1;
        emit_ev(&ev);
        break;
    }
    case OP_JOIN_ID: {
        uint64_t lobby = op->u0;
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_JOIN_DONE;
        ev.token = op->token;
        ev.u0 = lobby;
        if (g_pj.active || g_active_valid || !steamid64_valid(lobby)) { ev.i0 = 3; emit_ev(&ev); break; }
        memset(&g_pj, 0, sizeof(g_pj));
        g_pj.active = 1;
        g_pj.phase = PJ_WAIT_ENTER;
        g_pj.token = op->token;
        g_pj.lobby = lobby;
        strip_s_prefix(g_pj.host_puid, (int)sizeof(g_pj.host_puid), op->s0);
        g_pj.host_id = steamid_from_puid(g_pj.host_puid);
        g_pj.step_deadline_ms = now_ms() + 15000;
        if (g_api.mm_JoinLobby(g_mm, lobby) == 0) {
            memset(&g_pj, 0, sizeof(g_pj));
            ev.code = k_EChatRoomEnterResponseError;
            ev.i0 = 0;
            emit_ev(&ev);
        }
        break;
    }
    case OP_JOIN_HOST: {
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_JOIN_DONE;
        ev.token = op->token;
        if (g_pj.active || g_active_valid) { ev.i0 = 3; emit_ev(&ev); break; }
        memset(&g_pj, 0, sizeof(g_pj));
        g_pj.active = 1;
        g_pj.phase = PJ_HOST_ISSUE;
        g_pj.token = op->token;
        strip_s_prefix(g_pj.host_puid, (int)sizeof(g_pj.host_puid), op->s0);
        g_pj.host_id = steamid_from_puid(g_pj.host_puid);
        g_pj.deadline_ms = now_ms() + 10000;
        g_pj.not_before_ms = now_ms();
        g_pj.retry_ms = 500;
        break;
    }
    case OP_SEARCH: {
        int n;
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_SEARCH_DONE;
        ev.token = op->token;
        if (g_ps.active) { emit_ev(&ev); break; }
        memset(&g_ps, 0, sizeof(g_ps));
        g_ps.active = 1;
        g_ps.phase = PS_WAIT_ISSUE;
        g_ps.token = op->token;
        g_ps.max_results = op->i0;
        if (g_ps.max_results < 1) g_ps.max_results = 1;
        if (g_ps.max_results > SR4_MAX_SEARCH_RESULTS) g_ps.max_results = SR4_MAX_SEARCH_RESULTS;
        g_ps.slots = op->i2;
        n = op->nattrs;
        if (n < 0) n = 0;
        if (n > SR4_ATTR_MAX) n = SR4_ATTR_MAX;
        if (n > 0) memcpy(g_ps.params, op->attrs, sizeof(Sr4Attr) * (size_t)n);
        g_ps.nparams = n;
        g_ps.not_before_ms = now_ms();
        break;
    }
    case OP_INVITE: {
        int ok = 0;
        if (steamid64_valid(op->u0) && op->s0[0]) {
            ok = g_api.fr_InviteUserToGame(g_fr, op->u0, op->s0) ? 1 : 0;
        }
        emit_simple(SR4_SEV_INVITE_DONE, ok, 0, op->token, op->u0);
        break;
    }
    case OP_USERINFO: {
        char nm[128];
        int have = 0;
        nm[0] = 0;
        if (op->u0 == g_local_id) {
            const char *pn = g_api.fr_GetPersonaName(g_fr);
            const char *nn = g_api.fr_GetPlayerNickname(g_fr, op->u0);
            if (nn && nn[0]) { strncpy(nm, nn, sizeof(nm) - 1); have = 1; }
            else if (pn && pn[0]) { strncpy(nm, pn, sizeof(nm) - 1); have = 1; }
        } else if (steamid64_valid(op->u0)) {
            const char *pn = g_api.fr_GetFriendPersonaName(g_fr, op->u0);
            if (pn && pn[0]) { strncpy(nm, pn, sizeof(nm) - 1); have = 1; }
            else {
                int k;
                for (k = 0; k < g_friend_count; k++) {
                    if (g_friends[k].steamid == op->u0 && g_friends[k].name[0]) {
                        strncpy(nm, g_friends[k].name, sizeof(nm) - 1);
                        have = 1;
                        break;
                    }
                }
            }
        }
        nm[sizeof(nm) - 1] = 0;
        AcquireSRWLockExclusive(&g_data_lock);
        cache_name_locked(op->u0, nm);
        ReleaseSRWLockExclusive(&g_data_lock);
        emit_simple(SR4_SEV_USERINFO, have ? 1 : 1, 0, op->token, op->u0);
        break;
    }
    case OP_FRIEND_PRESENCE:
        if (steamid64_valid(op->u0)) g_api.fr_RequestFriendRichPresence(g_fr, op->u0);
        break;
    default:
        break;
    }
}

static void op_service_not_ready(const Sr4Op *op) {
    if (op->kind == OP_FRIEND_PRESENCE) return;
    op_fail_event(op->kind, op->token);
}

/* Issue a RequestLobbyList for the pending search / join-host op. */
static void service_pending(uint64_t now) {
    /* create timeout */
    if (g_pc.active && g_pc.deadline_ms && now > g_pc.deadline_ms) {
        emit_simple(SR4_SEV_CREATE_DONE, 0, 0, g_pc.token, 0);
        g_pc.active = 0;
    }
    /* Pending search issue */
    if (g_ps.active && g_ps.phase == PS_WAIT_ISSUE && g_list_owner == LIST_NONE &&
        now >= g_ps.not_before_ms && now >= g_next_list_ms) {
        int i;
        uint64_t h;
        g_api.mm_AddRequestLobbyListResultCountFilter(g_mm, g_ps.max_results < 50 ? g_ps.max_results : 50);
        g_api.mm_AddRequestLobbyListDistanceFilter(g_mm, k_ELobbyDistanceFilterWorldwide);
        for (i = 0; i < g_ps.nparams; i++) {
            char enc[SR4_ATTR_ENC_MAX];
            if (g_ps.params[i].key[0] && encode_value(&g_ps.params[i], enc, (int)sizeof(enc)) > 0) {
                g_api.mm_AddRequestLobbyListStringFilter(g_mm, g_ps.params[i].key, enc, k_ELobbyComparisonEqual);
            }
        }
        if (g_ps.slots > 0) g_api.mm_AddRequestLobbyListFilterSlotsAvailable(g_mm, 1);
        h = g_api.mm_RequestLobbyList(g_mm);
        g_next_list_ms = now + 1000;
        if (h == 0) {
            g_ps.attempt++;
            if (g_ps.attempt >= 3) {
                emit_simple(SR4_SEV_SEARCH_DONE, 0, 0, g_ps.token, 0);
                g_ps.active = 0;
            } else {
                g_ps.not_before_ms = now + (g_ps.attempt == 1 ? 2000 : 4000);
            }
        } else {
            g_list_owner = LIST_SEARCH;
            g_ps.phase = PS_WAIT_510;
            g_ps.deadline_ms = now + 10000;
        }
    }
    if (g_ps.active && g_ps.phase == PS_WAIT_510 && now > g_ps.deadline_ms) {
        emit_simple(SR4_SEV_SEARCH_DONE, 0, 0, g_ps.token, 0);
        g_ps.active = 0;
        g_list_owner = LIST_NONE;
    }
    if (g_ps.active && g_ps.phase == PS_PREFETCH && now > g_ps.prefetch_deadline_ms) {
        search_finalize();
    }
    /* Join by host PUID */
    if (g_pj.active && g_pj.phase == PJ_HOST_ISSUE && g_list_owner == LIST_NONE &&
        now >= g_pj.not_before_ms && now >= g_next_list_ms) {
        char val[96];
        uint64_t h;
        snprintf(val, sizeof(val), "s:%s", g_pj.host_puid);
        g_api.mm_AddRequestLobbyListStringFilter(g_mm, "S4SHIM_HOST", val, k_ELobbyComparisonEqual);
        g_api.mm_AddRequestLobbyListDistanceFilter(g_mm, k_ELobbyDistanceFilterWorldwide);
        g_api.mm_AddRequestLobbyListResultCountFilter(g_mm, 1);
        h = g_api.mm_RequestLobbyList(g_mm);
        g_next_list_ms = now + 1000;
        if (h == 0) {
            if (!joinhost_enter_delay()) {
                emit_simple(SR4_SEV_JOIN_DONE, 0, 1, g_pj.token, g_pj.lobby);
                memset(&g_pj, 0, sizeof(g_pj));
            }
        } else {
            g_list_owner = LIST_JOINHOST;
            g_pj.phase = PJ_HOST_WAIT_510;
            g_pj.step_deadline_ms = now + 3000;
        }
    }
    if (g_pj.active && g_pj.phase == PJ_HOST_WAIT_510 && now > g_pj.step_deadline_ms) {
        g_list_owner = LIST_NONE;
        if (!joinhost_enter_delay()) {
            emit_simple(SR4_SEV_JOIN_DONE, 0, 1, g_pj.token, g_pj.lobby);
            memset(&g_pj, 0, sizeof(g_pj));
        }
    }
    if (g_pj.active && g_pj.phase == PJ_WAIT_ENTER && g_pj.step_deadline_ms && now > g_pj.step_deadline_ms) {
        uint64_t lobby = g_pj.lobby;
        void *tok = g_pj.token;
        if (steamid64_valid(lobby) && now >= g_next_list_ms) {
            /* If we already entered, a 506 would have handled it; cancel the join. */
            g_api.mm_LeaveLobby(g_mm, lobby);
        }
        memset(&g_pj, 0, sizeof(g_pj));
        emit_simple(SR4_SEV_JOIN_DONE, 0, 1, tok, lobby);
    }
    if (g_pj.active && g_pj.phase != PJ_WAIT_ENTER && g_pj.phase != PJ_HOST_WAIT_510 &&
        g_pj.deadline_ms && now > g_pj.deadline_ms) {
        emit_simple(SR4_SEV_JOIN_DONE, 0, 1, g_pj.token, g_pj.lobby);
        memset(&g_pj, 0, sizeof(g_pj));
    }
}

/* ------------------------------------------------------------------ readiness */

static void set_state(int st) {
    int prev = (int)InterlockedExchange(&g_state, st);
    if (prev != st) sr4_log_diag("steam shim: state %d -> %d", prev, st);
}

int sr4_steam_state(void) {
    return (int)InterlockedCompareExchange(&g_state, 0, 0);
}

int sr4_steam_ready(void) {
    return sr4_steam_state() == SR4_STEAM_READY;
}

static void fail_all_pending(void) {
    /* emit failure for pending ops and clear them */
    if (g_pc.active) { emit_simple(SR4_SEV_CREATE_DONE, 0, 0, g_pc.token, 0); g_pc.active = 0; }
    if (g_pj.active) { emit_simple(SR4_SEV_JOIN_DONE, 0, 1, g_pj.token, g_pj.lobby); memset(&g_pj, 0, sizeof(g_pj)); }
    if (g_ps.active) { emit_simple(SR4_SEV_SEARCH_DONE, 0, 0, g_ps.token, 0); g_ps.active = 0; }
    g_list_owner = LIST_NONE;
    if (g_active_valid) {
        uint64_t lobby = g_active_lobby;
        clear_active();
        emit_simple(SR4_SEV_LOBBY_LOST, 0, 4, NULL, lobby);
    }
}

static void handle_pipe_lost(void) {
    int i;
    sr4_log(SR4_LOG_INFO, "steam shim: HSteamPipe dropped, abandoning session state");
    set_state(SR4_STEAM_WAIT);
    g_wait_start_ms = now_ms();
    g_wait_login = 0;
    g_ifaces_ok = 0;
    g_callbacks_registered = 0;
    g_listen_sock = 0;
    g_poll_group = 0;
    fail_all_pending();
    for (i = 0; i < SR4_PEER_MAX; i++) {
        if (g_peers[i].state != PEER_IDLE) {
            if (g_peers[i].state == PEER_CONNECTED) {
                emit_p2p_closed(g_peers[i].remote, 0, k_ESteamNetworkingConnectionState_ProblemDetectedLocally, "pipe lost");
            }
            peer_free(i);
        }
    }
    p2pwq_clear();
    AcquireSRWLockExclusive(&g_data_lock);
    g_search_count = 0;
    g_friend_count = 0;
    ReleaseSRWLockExclusive(&g_data_lock);
    discard_ring();
    emit_simple(SR4_SEV_NOT_READY, 0, 0, NULL, 0);
}

static int become_ready(uint64_t id) {
    SteamNetworkingConfigValue_t opt;
    const char *s;
    opt.m_eValue = k_ESteamNetworkingConfig_SymmetricConnect;
    opt.m_eDataType = k_ESteamNetworkingConfigDataType_Int32;
    memset(&opt.m_val, 0, sizeof(opt.m_val));
    opt.m_val.m_int32 = 1;
    g_listen_sock = g_api.ns_CreateListenSocketP2P(g_ns, 1, 1, &opt);
    g_poll_group = g_api.ns_CreatePollGroup(g_ns);
    if (!g_listen_sock) sr4_log(SR4_LOG_INFO, "steam shim: CreateListenSocketP2P failed (inbound P2P unavailable)");
    if (!g_poll_group) sr4_log(SR4_LOG_INFO, "steam shim: CreatePollGroup failed");
    g_api.nu_InitRelayNetworkAccess(g_nu);
    g_local_id = id;
    g_appid = g_api.ut_GetAppID(g_ut);
    if (g_appid == 0) g_appid = STEAM_APPID_SR4;
    g_server_time = g_api.ut_GetServerRealTime(g_ut);
    g_persona[0] = 0;
    g_country[0] = 0;
    g_language[0] = 0;
    s = g_api.fr_GetPersonaName(g_fr);
    if (s) { strncpy(g_persona, s, sizeof(g_persona) - 1); g_persona[sizeof(g_persona) - 1] = 0; }
    s = g_api.ut_GetIPCountry(g_ut);
    if (s) { strncpy(g_country, s, sizeof(g_country) - 1); g_country[sizeof(g_country) - 1] = 0; }
    s = g_api.ap_GetCurrentGameLanguage(g_ap);
    if (s) { strncpy(g_language, s, sizeof(g_language) - 1); g_language[sizeof(g_language) - 1] = 0; }
    AcquireSRWLockExclusive(&g_data_lock);
    cache_name_locked(id, g_persona);
    ReleaseSRWLockExclusive(&g_data_lock);
    if (!g_callbacks_registered) {
        register_callbacks();
        g_callbacks_registered = 1;
    }
    g_wait_login = 0;
    set_state(SR4_STEAM_READY);
    sr4_log(SR4_LOG_INFO, "steam shim: ready (appid %u, local %s, running=%d)", g_appid,
            steamid64_valid(id) ? "set" : "bad", g_api.IsSteamRunning() ? 1 : 0);
    {
        Sr4SteamEvent ev;
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_READY;
        ev.u0 = id;
        ev.i0 = (int)g_appid;
        emit_ev(&ev);
    }
    return 1;
}

static void steam_update_state(void) {
    int st = sr4_steam_state();
    uint64_t now = now_ms();
    if (st == SR4_STEAM_FAILED) return;
    if (st == SR4_STEAM_READY) {
        if (g_api.GetHSteamPipe() == 0 || g_api.GetHSteamUser() == 0) handle_pipe_lost();
        return;
    }
    if (st == SR4_STEAM_UNINIT) {
        HMODULE mod = GetModuleHandleA("steam_api64.dll");
        if (!mod) return;
        if (!resolve_api(mod)) {
            set_state(SR4_STEAM_FAILED);
            sr4_log(SR4_LOG_INFO, "steam shim: export resolution failed, staying offline");
            return;
        }
        g_wait_start_ms = now;
        set_state(SR4_STEAM_WAIT);
        st = SR4_STEAM_WAIT;
    }
    if (st == SR4_STEAM_WAIT) {
        HSteamPipe pipe;
        HSteamUser user;
        if (!g_api_resolved) return;
        pipe = g_api.GetHSteamPipe();
        user = g_api.GetHSteamUser();
        if (pipe == 0 || user == 0) {
            if (g_wait_start_ms && now - g_wait_start_ms > 20000) {
                set_state(SR4_STEAM_FAILED);
                sr4_log(SR4_LOG_INFO, "steam shim: SteamAPI pipe still not initialised after 20 s, giving up");
            }
            return;
        }
        if (!g_ifaces_ok) {
            g_mm = g_api.SteamMatchmaking_v009();
            g_ns = g_api.SteamNetworkingSockets_v012();
            g_nu = g_api.SteamNetworkingUtils_v004();
            g_fr = g_api.SteamFriends_v017();
            g_us = g_api.SteamUser_v021();
            g_ut = g_api.SteamUtils_v010();
            g_ap = g_api.SteamApps_v008();
            if (!g_mm || !g_ns || !g_nu || !g_fr || !g_us || !g_ut || !g_ap) {
                set_state(SR4_STEAM_FAILED);
                sr4_log(SR4_LOG_INFO, "steam shim: interface accessor returned NULL, giving up");
                return;
            }
            g_ifaces_ok = 1;
            g_login_wait_start_ms = now;
            g_wait_login = 1;
        }
        {
            bool logged = g_api.us_BLoggedOn(g_us) ? true : false;
            uint64_t id = g_api.us_GetSteamID(g_us);
            if (!logged || !steamid64_valid(id)) {
                if (g_wait_login && now - g_login_wait_start_ms > 10000) {
                    set_state(SR4_STEAM_FAILED);
                    sr4_log(SR4_LOG_INFO, "steam shim: Steam user not logged on after 10 s, giving up");
                }
                return;
            }
            (void)become_ready(id);
        }
    }
}

/* ------------------------------------------------------------------ tick / poll */

void sr4_steam_tick(void) {
    int st;
    int n;
    if (g_teardown) return;
    {
        static void (*run_cb)(void);
        if (!run_cb) {
            HMODULE hm = GetModuleHandleA("steam_api64.dll");
            if (hm) run_cb = (void (*)(void))(void *)GetProcAddress(hm, "SteamAPI_RunCallbacks");
        }
        if (run_cb) run_cb();
    }
    steam_update_state();
    st = sr4_steam_state();
    if (st != SR4_STEAM_READY) {
        if (st == SR4_STEAM_FAILED) {
            while (opq_pop(&g_tick_op)) op_service_not_ready(&g_tick_op);
            if (g_pc.active || g_pj.active || g_ps.active) fail_all_pending();
        }
        discard_ring();
        return;
    }
    {
        Sr4EvRaw raw;
        int budget = SR4_EV_RING;
        while (budget-- > 0 && pop_raw(&raw)) {
            sr4_log_diag("steam shim: raw event type=%d size=%d", raw.type, raw.size);
            handle_raw_event(&raw);
            if (sr4_steam_state() != SR4_STEAM_READY) return;
        }
    }
    for (n = 0; n < 32; n++) {
        if (!opq_pop(&g_tick_op)) break;
        process_op(&g_tick_op);
    }
    service_pending(now_ms());
    p2p_handle_work(now_ms());
    update_nat();
    if (InterlockedExchange(&g_friends_dirty, 0)) rebuild_friends();
    /* A queued op may have arrived while we processed events (e.g. accept). */
    for (n = 0; n < 16; n++) {
        if (!opq_pop(&g_tick_op)) break;
        process_op(&g_tick_op);
    }
}

void sr4_steam_poll(void) {
    SteamNetworkingMessage_t *msgs[32];
    int batch, i;
    if (g_teardown || sr4_steam_state() != SR4_STEAM_READY || !g_ns || !g_poll_group) return;
    for (batch = 0; batch < 4; batch++) {
        int n = g_api.ns_ReceiveMessagesOnPollGroup(g_ns, g_poll_group, msgs, 32);
        if (n <= 0) break;
        for (i = 0; i < n; i++) {
            SteamNetworkingMessage_t *m = msgs[i];
            const unsigned char *d;
            int sz;
            uint64_t remote = 0;
            if (!m) continue;
            d = (const unsigned char *)m->m_pData;
            sz = m->m_cbSize;
            if (m->m_identityPeer.m_eType == k_ESteamNetworkingIdentityType_SteamID) {
                remote = m->m_identityPeer.m_steamID64;
            }
            if (remote == 0) {
                int idx = peer_find_conn(m->m_conn);
                if (idx >= 0) remote = g_peers[idx].remote;
            }
            if (remote != 0 && d && sz >= 4 && sz <= 4 + SR4_FRAME_MAX_LEN && d[0] == 0xE5) {
                int channel = d[1];
                int plen = d[2] | (d[3] << 8);
                if (plen == sz - 4) {
                    sr4_log_diag("steam p2p: recv len=%d ch=%d remote=%x:%x", plen, channel,
                                 (unsigned)(remote >> 32), (unsigned)remote);
                    sr4_eos_steam_packet(remote, channel, d + 4, plen);
                } else {
                    sr4_log(SR4_LOG_DEBUG, "steam p2p: frame length mismatch (%d vs %d)", plen, sz - 4);
                    sr4_log_diag("steam p2p: malformed frame len=%d vs %d", plen, sz - 4);
                }
            } else {
                sr4_log(SR4_LOG_DEBUG, "steam p2p: dropped malformed message (%d bytes)", sz);
                sr4_log_diag("steam p2p: dropped malformed message (%d bytes)", sz);
            }
            if (m->m_pfnRelease) m->m_pfnRelease(m);
            else if (g_api.SteamNetworkingMessage_t_Release) g_api.SteamNetworkingMessage_t_Release(m);
        }
        if (n < 32) break;
    }
}

void sr4_steam_teardown(void) {
    int i;
    int pipe_ok = 0;
    if (g_teardown) return;
    if (g_api_resolved && g_api.GetHSteamPipe && sr4_steam_state() == SR4_STEAM_READY) {
        pipe_ok = (g_api.GetHSteamPipe() != 0);
    }
    if (pipe_ok && g_ns) {
        for (i = 0; i < SR4_PEER_MAX; i++) {
            if (g_peers[i].state != PEER_IDLE) {
                if (g_peers[i].conn) g_api.ns_CloseConnection(g_ns, g_peers[i].conn, 0, "", false);
                peer_free(i);
            }
        }
        if (g_poll_group) g_api.ns_DestroyPollGroup(g_ns, g_poll_group);
        if (g_listen_sock) g_api.ns_CloseListenSocket(g_ns, g_listen_sock);
        if (g_callbacks_registered && g_api.UnregisterCallback) unregister_callbacks();
    } else {
        for (i = 0; i < SR4_PEER_MAX; i++) peer_free(i);
    }
    g_listen_sock = 0;
    g_poll_group = 0;
    p2pwq_clear();
    clear_active();                              /* active flags + host kv/limit/joinable/pc_host_puid */
    AcquireSRWLockExclusive(&g_data_lock);
    g_search_count = 0;
    g_friend_count = 0;
    InterlockedExchange(&g_friends_dirty, 1);
    ReleaseSRWLockExclusive(&g_data_lock);
    discard_ring();
    opq_clear();
    memset(&g_pc, 0, sizeof(g_pc));
    memset(&g_pj, 0, sizeof(g_pj));
    memset(&g_ps, 0, sizeof(g_ps));
    g_list_owner = LIST_NONE;
    g_next_list_ms = 0;
    g_create_backoff_ms = 0;
    g_nat_type = 2;
    g_wait_start_ms = 0;
    g_login_wait_start_ms = 0;
    g_wait_login = 0;
    g_local_id = 0;
    g_appid = 0;
    g_server_time = 0;
    g_persona[0] = 0;
    g_country[0] = 0;
    g_language[0] = 0;
    memset(g_names, 0, sizeof(g_names));
    g_callbacks_registered = 0;
    g_ifaces_ok = 0;
    g_mm = NULL; g_ns = NULL; g_nu = NULL; g_fr = NULL;
    g_us = NULL; g_ut = NULL; g_ap = NULL;
    set_state(SR4_STEAM_UNINIT);
    g_teardown = 1;
}

/* Called from EOS_Platform_Create: a platform created after a previous
 * EOS_Shutdown / Platform_Release must be able to bring the Steam layer up again. */
void sr4_steam_on_platform_create(void) {
    if (g_teardown) {
        g_teardown = 0;
        set_state(SR4_STEAM_UNINIT);
    }
}

#ifdef SR4_SELFTEST
int sr4_steam_test_teardown_latched(void) { return g_teardown; }
#endif

/* ------------------------------------------------------------------ status getters */

uint64_t sr4_steam_local_id(void) {
    return sr4_steam_state() == SR4_STEAM_READY ? g_local_id : 0;
}

#ifdef SR4_SELFTEST
void sr4_steam_test_set_local(uint64_t id) {
    g_local_id = id;
    g_appid = STEAM_APPID_SR4;
    set_state(id ? SR4_STEAM_READY : SR4_STEAM_UNINIT);
}
#endif

uint32_t sr4_steam_appid(void) {
    return sr4_steam_state() == SR4_STEAM_READY ? g_appid : 0;
}

uint32_t sr4_steam_server_time(void) {
    return sr4_steam_state() == SR4_STEAM_READY ? g_server_time : 0;
}

int sr4_steam_search_count(void) {
    int n;
    AcquireSRWLockExclusive(&g_data_lock);
    n = g_search_count;
    ReleaseSRWLockExclusive(&g_data_lock);
    return n;
}

int sr4_steam_search_get(int index, Sr4LobbySnap *out) {
    int ok = 0;
    if (!out) return 0;
    AcquireSRWLockExclusive(&g_data_lock);
    if (index >= 0 && index < g_search_count) {
        *out = g_search_results[index];
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_active_snapshot(Sr4LobbySnap *out) {
    int ok = 0;
    if (!out) return 0;
    AcquireSRWLockExclusive(&g_data_lock);
    if (g_active_valid) {
        *out = g_active_snap;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

uint64_t sr4_steam_active_lobby(void) {
    uint64_t v;
    AcquireSRWLockExclusive(&g_data_lock);
    v = g_active_valid ? g_active_lobby : 0;
    ReleaseSRWLockExclusive(&g_data_lock);
    return v;
}

int sr4_steam_active_is_host(void) {
    int v;
    AcquireSRWLockExclusive(&g_data_lock);
    v = (g_active_valid && g_active_is_host) ? 1 : 0;
    ReleaseSRWLockExclusive(&g_data_lock);
    return v;
}

int sr4_steam_known_snapshot(uint64_t lobby, Sr4LobbySnap *out) {
    int ok = 0;
    if (!out || lobby == 0) return 0;
    AcquireSRWLockExclusive(&g_data_lock);
    if (g_active_valid && g_active_lobby == lobby) {
        *out = g_active_snap;
        ok = 1;
    } else {
        int i;
        for (i = 0; i < g_search_count; i++) {
            if (g_search_results[i].lobby == lobby) {
                *out = g_search_results[i];
                ok = 1;
                break;
            }
        }
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_known_data(uint64_t lobby, const char *key, char *out, int cap) {
    int ok = 0;
    if (!key) return 0;
    AcquireSRWLockExclusive(&g_data_lock);
    if (g_active_valid && g_active_lobby == lobby) {
        ok = snap_copy_val(&g_active_snap, key, out, cap);
    } else {
        int i;
        for (i = 0; i < g_search_count; i++) {
            if (g_search_results[i].lobby == lobby) {
                ok = snap_copy_val(&g_search_results[i], key, out, cap);
                break;
            }
        }
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_nat_type(void) {
    int v;
    AcquireSRWLockExclusive(&g_data_lock);
    v = g_nat_type;
    ReleaseSRWLockExclusive(&g_data_lock);
    return v;
}

int sr4_steam_friend_count(void) {
    int n;
    AcquireSRWLockExclusive(&g_data_lock);
    n = g_friend_count;
    ReleaseSRWLockExclusive(&g_data_lock);
    return n;
}

int sr4_steam_friend_get(int index, Sr4Friend *out) {
    int ok = 0;
    if (!out) return 0;
    AcquireSRWLockExclusive(&g_data_lock);
    if (index >= 0 && index < g_friend_count) {
        *out = g_friends[index];
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_friend_get_by_id(uint64_t steamid, Sr4Friend *out) {
    int ok = 0, i;
    if (!out || steamid == 0) return 0;
    AcquireSRWLockExclusive(&g_data_lock);
    for (i = 0; i < g_friend_count; i++) {
        if (g_friends[i].steamid == steamid) {
            *out = g_friends[i];
            ok = 1;
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_self_info(char *name, int cap, int *state) {
    int ok = 0;
    if (sr4_steam_state() != SR4_STEAM_READY) {
        if (name && cap > 0) name[0] = 0;
        if (state) *state = 0;
        return 0;
    }
    AcquireSRWLockExclusive(&g_data_lock);
    if (name && cap > 0) {
        strncpy(name, g_persona, (size_t)cap - 1);
        name[cap - 1] = 0;
    }
    if (state) *state = 1;
    ok = g_persona[0] ? 1 : 0;
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_self_country(char *out, int cap) {
    int ok;
    AcquireSRWLockExclusive(&g_data_lock);
    ok = g_country[0] ? 1 : 0;
    if (out && cap > 0) {
        strncpy(out, g_country, (size_t)cap - 1);
        out[cap - 1] = 0;
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_self_language(char *out, int cap) {
    int ok;
    AcquireSRWLockExclusive(&g_data_lock);
    ok = g_language[0] ? 1 : 0;
    if (out && cap > 0) {
        strncpy(out, g_language, (size_t)cap - 1);
        out[cap - 1] = 0;
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}

int sr4_steam_name_lookup(uint64_t steamid, char *out, int cap) {
    int ok = 0, i;
    if (!out || cap <= 0) return 0;
    out[0] = 0;
    AcquireSRWLockExclusive(&g_data_lock);
    if (steamid == g_local_id && g_persona[0]) {
        strncpy(out, g_persona, (size_t)cap - 1);
        out[cap - 1] = 0;
        ok = 1;
    }
    if (!ok) {
        for (i = 0; i < SR4_NAME_CACHE_MAX; i++) {
            if (g_names[i].id == steamid && g_names[i].name[0]) {
                strncpy(out, g_names[i].name, (size_t)cap - 1);
                out[cap - 1] = 0;
                ok = 1;
                break;
            }
        }
    }
    if (!ok) {
        for (i = 0; i < g_friend_count; i++) {
            if (g_friends[i].steamid == steamid && g_friends[i].name[0]) {
                strncpy(out, g_friends[i].name, (size_t)cap - 1);
                out[cap - 1] = 0;
                ok = 1;
                break;
            }
        }
    }
    ReleaseSRWLockExclusive(&g_data_lock);
    return ok;
}
