/*
 * sr4_eos_sessions.c - EOS Sessions / SessionModification / SessionSearch /
 * SessionDetails implemented on top of the Steam-native layer (sr4_steam.c).
 *
 * Completion delegates are always queued through sr4_cb_push() and delivered
 * later from EOS_Platform_Tick.  Session details are immutable decoded
 * snapshots of Steam lobby data; their handles live in a static ring.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include <stdio.h>
#include <stdlib.h>

#include "sr4_eos_internal.h"
#include "sr4_log.h"

/* ------------------------------------------------------------------ arena strings */

static char *dup_str(const char *s) {
    size_t n;
    char *p;
    if (!s) s = "";
    n = strlen(s) + 1;
    p = (char *)malloc(n);
    if (p) memcpy(p, s, n);
    return p;
}

static char *dup_dec(uint64_t v) {
    char buf[24];
    sr4_eos_u64dec(v, buf, sizeof(buf));
    return dup_str(buf);
}

/* ------------------------------------------------------------------ attribute scratch */

#define SR4_EOS_ATTR_MAX 32

typedef struct Sr4EAttr { /* mirrors the game-visible EOS attribute data record */
    char key[48];
    int type;            /* 1 = int/bool, 3 = string (EOS values) */
    long long ival;
    char sval[208];
} Sr4EAttr;

static int eattr_from_data(Sr4EAttr *out, const void *attr_data) {
    const char *key = (const char *)(uintptr_t)sr4_rd64(attr_data, 8);
    int type = (int)sr4_rd32(attr_data, 0x18);
    uint64_t val = sr4_rd64(attr_data, 0x10);
    if (!key || !key[0]) return 0;
    memset(out, 0, sizeof(*out));
    strncpy(out->key, key, sizeof(out->key) - 1);
    if (type == 3) {
        const char *s = (const char *)(uintptr_t)val;
        out->type = 3;
        if (s) strncpy(out->sval, s, sizeof(out->sval) - 1);
    } else {
        out->type = 1;
        out->ival = (long long)val;
    }
    return 1;
}

static int eattrs_add(Sr4EAttr *list, int *count, int cap, const void *attr_data) {
    Sr4EAttr a;
    int i;
    if (!eattr_from_data(&a, attr_data)) return 0;
    for (i = 0; i < *count; i++) {
        if (strcmp(list[i].key, a.key) == 0) { list[i] = a; return 1; }
    }
    if (*count >= cap) return 0;
    list[(*count)++] = a;
    return 1;
}

static int eattrs_to_steam(const Sr4EAttr *list, int count, Sr4Attr *out, int cap) {
    int i, n = 0;
    for (i = 0; i < count && n < cap; i++) {
        Sr4Attr *sa = &out[n];
        memset(sa, 0, sizeof(*sa));
        strncpy(sa->key, list[i].key, sizeof(sa->key) - 1);
        if (list[i].type == 3) {
            size_t len = strlen(list[i].sval);
            if (len > SR4_ATTR_DATA_MAX) len = SR4_ATTR_DATA_MAX;
            sa->type = SR4_ATTR_STRING;
            sa->len = (int)len;
            memcpy(sa->data, list[i].sval, len);
        } else {
            sa->type = SR4_ATTR_INT;
            sa->ival = list[i].ival;
        }
        n++;
    }
    return n;
}

/* ------------------------------------------------------------------ modifications */

#define SR4_MOD_MAX 24

typedef struct Sr4Mod {
    int used;
    int is_update;
    char session_name[64];
    char bucket[128];
    uint32_t max_players;
    int presence;
    void *local_user;
    int permission;
    int jip;
    int nattrs;
    Sr4EAttr attrs[SR4_EOS_ATTR_MAX];
} Sr4Mod;

static Sr4Mod g_mods[SR4_MOD_MAX];
static Sr4Mod g_host_seed;
static Sr4Mod g_submit_mod;

static int ptr_in_pool(const void *p, const void *base, size_t count, size_t elem) {
    uintptr_t b = (uintptr_t)base, q = (uintptr_t)p;
    if (!p || q < b) return 0;
    if ((q - b) % elem != 0) return 0;
    return (q - b) / elem < count;
}

static Sr4Mod *mod_from_handle(const void *h) {
    Sr4Mod *m;
    if (!ptr_in_pool(h, g_mods, SR4_MOD_MAX, sizeof(Sr4Mod))) return NULL;
    m = (Sr4Mod *)(uintptr_t)h;
    return m->used ? m : NULL;
}

static Sr4Mod *mod_alloc(void) {
    int i;
    for (i = 0; i < SR4_MOD_MAX; i++) {
        if (!g_mods[i].used) {
            memset(&g_mods[i], 0, sizeof(g_mods[i]));
            g_mods[i].used = 1;
            return &g_mods[i];
        }
    }
    /* recycle the first slot as a last resort */
    memset(&g_mods[0], 0, sizeof(g_mods[0]));
    g_mods[0].used = 1;
    return &g_mods[0];
}

/* ------------------------------------------------------------------ searches */

#define SR4_SEARCH_MAX 12
#define SR4_SEARCH_PARAMS_MAX 8

typedef struct Sr4SearchObj {
    int used;
    int max_results;
    int nparams;
    Sr4EAttr params[SR4_SEARCH_PARAMS_MAX];
} Sr4SearchObj;

static Sr4SearchObj g_searches[SR4_SEARCH_MAX];

static Sr4SearchObj *search_from_handle(const void *h) {
    Sr4SearchObj *s;
    if (!ptr_in_pool(h, g_searches, SR4_SEARCH_MAX, sizeof(Sr4SearchObj))) return NULL;
    s = (Sr4SearchObj *)(uintptr_t)h;
    return s->used ? s : NULL;
}

static Sr4SearchObj *search_alloc(void) {
    int i;
    for (i = 0; i < SR4_SEARCH_MAX; i++) {
        if (!g_searches[i].used) {
            memset(&g_searches[i], 0, sizeof(g_searches[i]));
            g_searches[i].used = 1;
            return &g_searches[i];
        }
    }
    return NULL;
}

/* ------------------------------------------------------------------ details ring */

#define SR4_DET_CAP       128
#define SR4_DET_ATTR_MAX  24
#define SR4_DET_KEY_MAX   48
#define SR4_DET_VAL_MAX   208

typedef struct Sr4DetAttrBuf {
    uint32_t api;          /* +0x00 */
    uint32_t pad;          /* +0x04 */
    const char *key;       /* +0x08 -> keybuf */
    union {
        long long i;
        const char *s;
    } value;               /* +0x10 */
    int32_t type;          /* +0x18 */
    int32_t pad2;          /* +0x1c */
    char keybuf[SR4_DET_KEY_MAX];
    char valbuf[SR4_DET_VAL_MAX];
} Sr4DetAttrBuf;

typedef struct Sr4DetAttrHandle {
    void *pad0;
    void *data;            /* -> Sr4DetAttrBuf */
} Sr4DetAttrHandle;

typedef struct Sr4DetInfo {
    const char *p0;        /* +0x00 */
    const char *sid;       /* +0x08 */
    void *p10;             /* +0x10 */
    void *p18;             /* +0x18 */
    void *extra;           /* +0x20 -> extra_buf */
} Sr4DetInfo;

typedef struct Sr4Details {
    int used;
    uint64_t lobby;
    int nattrs;
    Sr4DetAttrBuf recs[SR4_DET_ATTR_MAX];
    Sr4DetAttrHandle handles[SR4_DET_ATTR_MAX];
    Sr4DetInfo info;
    unsigned char extra_buf[0x20];
    char sid_str[24];
    char host_puid[40];
} Sr4Details;

static Sr4Details g_dets[SR4_DET_CAP];
static int g_det_next = 0;

static Sr4Details *det_from_handle(const void *h) {
    Sr4Details *d;
    if (!ptr_in_pool(h, g_dets, SR4_DET_CAP, sizeof(Sr4Details))) return NULL;
    d = (Sr4Details *)(uintptr_t)h;
    return d->used ? d : NULL;
}

static Sr4DetAttrBuf *det_find_attr(Sr4Details *d, const char *key) {
    int i;
    for (i = 0; i < d->nattrs; i++) {
        if (strcmp(d->recs[i].keybuf, key) == 0) return &d->recs[i];
    }
    return NULL;
}

static void det_set_attr(Sr4Details *d, const char *key, int type, long long ival, const char *sval) {
    Sr4DetAttrBuf *r = det_find_attr(d, key);
    int i;
    if (!r) {
        if (d->nattrs >= SR4_DET_ATTR_MAX) return;
        i = d->nattrs++;
        r = &d->recs[i];
        memset(r, 0, sizeof(*r));
        r->api = 1;
        strncpy(r->keybuf, key, sizeof(r->keybuf) - 1);
        r->key = r->keybuf;
        d->handles[i].pad0 = NULL;
        d->handles[i].data = r;
    }
    r->type = type;
    if (type == 3) {
        strncpy(r->valbuf, sval ? sval : "", sizeof(r->valbuf) - 1);
        r->valbuf[sizeof(r->valbuf) - 1] = 0;
        r->value.s = r->valbuf;
    } else {
        r->value.i = ival;
    }
}

static int parse_ll(const char *s, long long *out) {
    char *end = NULL;
    long long v;
    if (!s || !s[0]) return 0;
    v = strtoll(s, &end, 10);
    if (end == s) return 0;
    *out = v;
    return 1;
}

/* Build a details snapshot from a Steam lobby snapshot. */
static Sr4Details *details_from_snapshot(const Sr4LobbySnap *snap) {
    Sr4Details *d;
    int i;
    char hp[40];
    const char *host = NULL;

    d = &g_dets[g_det_next % SR4_DET_CAP];
    g_det_next++;
    memset(d, 0, sizeof(*d));
    d->used = 1;
    d->lobby = snap->lobby;
    hp[0] = 0;

    for (i = 0; i < snap->kv_count; i++) {
        const char *k = snap->kv[i].key;
        const char *v = snap->kv[i].val;
        if (strcmp(k, "S4SHIM_HOST") == 0) {
            if (strncmp(v, "s:", 2) == 0 && v[2]) {
                strncpy(hp, v + 2, sizeof(hp) - 1);
                hp[sizeof(hp) - 1] = 0;
            }
            continue;
        }
        if (strcmp(k, "S4SHIM_VER") == 0) continue;
        if (v[0] && v[1] == ':') {
            if (v[0] == 's') {
                det_set_attr(d, k, 3, 0, v + 2);
            } else if (v[0] == 'i' || v[0] == 'b') {
                long long iv = 0;
                if (v[0] == 'b') iv = (v[2] == '1') ? 1 : 0;
                else (void)parse_ll(v + 2, &iv);
                det_set_attr(d, k, 1, iv, NULL);
            } else {
                det_set_attr(d, k, 3, 0, v + 2);
            }
        } else {
            det_set_attr(d, k, 3, 0, v);
        }
    }
    if (hp[0]) {
        strncpy(d->host_puid, hp, sizeof(d->host_puid) - 1);
        host = d->host_puid;
    } else {
        Sr4DetAttrBuf *pid = det_find_attr(d, "PID");
        if (pid && pid->type == 3 && pid->valbuf[0]) {
            strncpy(d->host_puid, pid->valbuf, sizeof(d->host_puid) - 1);
            host = d->host_puid;
        }
    }
    if (host && host[0]) {
        det_set_attr(d, "STEAM_CAN_JOIN", 3, 0, host);
        if (!det_find_attr(d, "PID")) det_set_attr(d, "PID", 3, 0, host);
    } else {
        Sr4DetAttrBuf *scj = det_find_attr(d, "STEAM_CAN_JOIN");
        if (!scj || scj->type != 3) det_set_attr(d, "STEAM_CAN_JOIN", 3, 0, "");
    }
    {
        Sr4DetAttrBuf *gm = det_find_attr(d, "GAME_MODE");
        if (!gm || gm->type != 3 || !gm->valbuf[0]) det_set_attr(d, "GAME_MODE", 3, 0, "CAMPAIGN");
    }

    sr4_eos_u64dec(snap->lobby, d->sid_str, sizeof(d->sid_str));
    d->info.p0 = d->sid_str;
    d->info.sid = d->sid_str;
    d->info.p10 = NULL;
    d->info.p18 = NULL;
    d->info.extra = d->extra_buf;
    d->extra_buf[0x14] = 0x10;                 /* bit4 flag -> parser sets joinable bit */
    sr4_wr32(d->extra_buf, 0x18, 1);           /* dword +0x18 != 0 */
    return d;
}

/* ------------------------------------------------------------------ pending session ops */

#define SR4_SP_MAX 32

enum { SP_NONE = 0, SP_CREATE, SP_UPDATE, SP_JOIN, SP_LEAVE, SP_SEARCH, SP_INVITE };

typedef struct Sr4SessPend {
    int used;
    int kind;
    void *cd;
    void *cb;
    char session_name[64];
} Sr4SessPend;

static Sr4SessPend g_sp[SR4_SP_MAX];

static Sr4SessPend *sp_from_token(const void *tok) {
    Sr4SessPend *p;
    if (!ptr_in_pool(tok, g_sp, SR4_SP_MAX, sizeof(Sr4SessPend))) return NULL;
    p = (Sr4SessPend *)(uintptr_t)tok;
    return p->used ? p : NULL;
}

static Sr4SessPend *sp_alloc(int kind, uint64_t cd, uint64_t cb, const char *session_name) {
    int i;
    for (i = 0; i < SR4_SP_MAX; i++) {
        if (!g_sp[i].used) {
            memset(&g_sp[i], 0, sizeof(g_sp[i]));
            g_sp[i].used = 1;
            g_sp[i].kind = kind;
            g_sp[i].cd = (void *)(uintptr_t)cd;
            g_sp[i].cb = (void *)(uintptr_t)cb;
            if (session_name) {
                strncpy(g_sp[i].session_name, session_name, sizeof(g_sp[i].session_name) - 1);
            }
            return &g_sp[i];
        }
    }
    return NULL;
}

static void sp_free(Sr4SessPend *p) {
    if (p) memset(p, 0, sizeof(*p));
}

/* ------------------------------------------------------------------ notifications state */

static int g_ntf_inv_recv_reg = 0, g_ntf_inv_acc_reg = 0, g_ntf_join_acc_reg = 0;
static void *g_ntf_inv_recv_cd = NULL, *g_ntf_inv_acc_cd = NULL, *g_ntf_join_acc_cd = NULL;
static void *g_ntf_inv_recv_cb = NULL, *g_ntf_inv_acc_cb = NULL, *g_ntf_join_acc_cb = NULL;

#define SR4_UI_EVENTS_MAX 16
static struct {
    uint64_t id;
    Sr4Details *det;
} g_ui_events[SR4_UI_EVENTS_MAX];
static int g_ui_events_next = 0;
static uint64_t g_ui_event_seq = 0x55490000ULL;

/* ------------------------------------------------------------------ completion helpers */

static void push_update_cb(void *cb, void *cd, int rc, const char *session_name, const char *session_id) {
    unsigned char info[0x20];
    if (!cb) return;
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, (uint32_t)rc);
    sr4_wr64(info, 8, (uint64_t)(uintptr_t)cd);
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)dup_str(session_name ? session_name : "LocalEpicSession"));
    sr4_wr64(info, 0x18, (uint64_t)(uintptr_t)(rc == 0 && session_id ? dup_str(session_id) : NULL));
    sr4_cb_push((Sr4CbFn)cb, info, 0x20);
}

static void push_simple_cb(void *cb, void *cd, int rc) {
    unsigned char info[0x10];
    if (!cb) return;
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, (uint32_t)rc);
    sr4_wr64(info, 8, (uint64_t)(uintptr_t)cd);
    sr4_cb_push((Sr4CbFn)cb, info, 0x10);
}

/* ------------------------------------------------------------------ steam events */

void sr4_eos_sessions_on_steam_event(const Sr4SteamEvent *ev) {
    Sr4SessPend *p;
    switch (ev->type) {
    case SR4_SEV_CREATE_DONE:
        p = sp_from_token(ev->token);
        if (!p || p->kind != SP_CREATE) break;
        if (ev->code) {
            char sid[24];
            g_host_seed = g_submit_mod;
            sr4_eos_u64dec(ev->u0, sid, sizeof(sid));
            push_update_cb(p->cb, p->cd, 0, p->session_name, sid);
            sr4_log(SR4_LOG_INFO, "eos sessions: host session created");
        } else {
            push_update_cb(p->cb, p->cd, SR4_EOS_EINVAL, p->session_name, NULL);
            sr4_log(SR4_LOG_INFO, "eos sessions: host session create failed");
        }
        sp_free(p);
        break;
    case SR4_SEV_UPDATE_DONE:
        p = sp_from_token(ev->token);
        if (!p || p->kind != SP_UPDATE) break;
        if (ev->code) {
            char sid[24];
            g_host_seed = g_submit_mod;
            sr4_eos_u64dec(ev->u0, sid, sizeof(sid));
            push_update_cb(p->cb, p->cd, 0, p->session_name, sid);
        } else {
            push_update_cb(p->cb, p->cd, SR4_EOS_EINVAL, p->session_name, NULL);
        }
        sp_free(p);
        break;
    case SR4_SEV_JOIN_DONE:
        p = sp_from_token(ev->token);
        if (p && p->kind == SP_JOIN) {
            int rc = (ev->code == 1 && ev->i0 == 0) ? 0 : SR4_EOS_EINVAL;
            push_simple_cb(p->cb, p->cd, rc);
            sr4_log(SR4_LOG_INFO, "eos sessions: join %s", rc == 0 ? "succeeded" : "failed");
            sp_free(p);
        } else if (!ev->token && ev->code == 1 && ev->i0 == 0) {
            /* Steam overlay lobby invite accepted (GameLobbyJoinRequested_t,
             * callback 333): the Steam layer already joined the lobby.  Drive
             * the game's own pending-join ingress (0x999AE0(0, hostPuid, 1))
             * through the SessionInviteAccepted notification: handler
             * 0x99B630 reads the host PUID at [cb+0x18] and tail-jumps it;
             * the next 0x99C4E0 tick builds g_session_info with the host PUID
             * and flag 0x67B0348=1 (same state as accepting an invite in the
             * game's dialog).  Do NOT also fire JoinSessionAccepted: 0x99B770
             * would overwrite g_session_info with flag 0. */
            Sr4LobbySnap snap;
            if (sr4_steam_active_snapshot(&snap)) {
                Sr4Details *det = details_from_snapshot(&snap);
                void *host_puid = det->host_puid[0]
                    ? sr4_ident_intern(det->host_puid, strlen(det->host_puid), SR4_ID_PUID)
                    : NULL;
                if (host_puid && g_ntf_inv_acc_cb) {
                    unsigned char info[0x20];
                    void *local_epic = sr4_ident_local_epic();
                    memset(info, 0, sizeof(info));
                    sr4_wr64(info, 8, (uint64_t)(uintptr_t)g_ntf_inv_acc_cd);
                    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)local_epic);
                    sr4_wr64(info, 0x18, (uint64_t)(uintptr_t)host_puid);
                    sr4_cb_push((Sr4CbFn)g_ntf_inv_acc_cb, info, 0x20);
                    sr4_log(SR4_LOG_INFO, "eos sessions: Steam lobby invite accepted -> SessionInviteAccepted(host PUID)");
                } else {
                    sr4_log(SR4_LOG_INFO, "eos sessions: Steam lobby invite accepted but host PUID/notify unavailable");
                }
            } else {
                sr4_log(SR4_LOG_INFO, "eos sessions: Steam lobby invite accepted but no active lobby snapshot");
            }
        }
        break;
    case SR4_SEV_LEAVE_DONE:
        p = sp_from_token(ev->token);
        if (!p || p->kind != SP_LEAVE) break;
        if (ev->code) memset(&g_host_seed, 0, sizeof(g_host_seed));
        push_simple_cb(p->cb, p->cd, ev->code ? 0 : SR4_EOS_EINVAL);
        sp_free(p);
        break;
    case SR4_SEV_SEARCH_DONE:
        p = sp_from_token(ev->token);
        if (!p || p->kind != SP_SEARCH) break;
        push_simple_cb(p->cb, p->cd, ev->code ? 0 : SR4_EOS_EINVAL);
        sp_free(p);
        break;
    case SR4_SEV_INVITE_DONE:
        p = sp_from_token(ev->token);
        if (!p || p->kind != SP_INVITE) break;
        push_simple_cb(p->cb, p->cd, ev->code ? 0 : SR4_EOS_EINVAL);
        sp_free(p);
        break;
    case SR4_SEV_LOBBY_LOST:
        sr4_log(SR4_LOG_INFO, "eos sessions: lobby lost (reason %d)", ev->i0);
        break;
    default:
        break;
    }
}

void sr4_eos_sessions_teardown(void) {
    memset(g_sp, 0, sizeof(g_sp));
    memset(g_mods, 0, sizeof(g_mods));
    memset(g_searches, 0, sizeof(g_searches));
    memset(g_ui_events, 0, sizeof(g_ui_events));
    memset(&g_host_seed, 0, sizeof(g_host_seed));
    memset(&g_submit_mod, 0, sizeof(g_submit_mod));
    memset(g_dets, 0, sizeof(g_dets));
    g_det_next = 0;
    g_ntf_inv_recv_reg = 0;
    g_ntf_inv_acc_reg = 0;
    g_ntf_join_acc_reg = 0;
    g_ntf_inv_recv_cd = g_ntf_inv_acc_cd = g_ntf_join_acc_cd = NULL;
    g_ntf_inv_recv_cb = g_ntf_inv_acc_cb = g_ntf_join_acc_cb = NULL;
    g_ui_events_next = 0;
    g_ui_event_seq = 0x55490000ULL;
}

#ifdef SR4_SELFTEST
int sr4_eos_sessions_test_used_details(void) {
    int i, n = 0;
    for (i = 0; i < SR4_DET_CAP; i++) if (g_dets[i].used) n++;
    return n;
}
int sr4_eos_sessions_test_notify_registered(void) {
    return (g_ntf_inv_recv_reg || g_ntf_inv_acc_reg || g_ntf_join_acc_reg);
}
#endif

/* ------------------------------------------------------------------ Sessions handlers */

sr4_u64 sh_EOS_Sessions_CreateSessionModification(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Mod **out = (Sr4Mod **)(uintptr_t)a3;
    Sr4Mod *m;
    const char *s;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    m = mod_alloc();
    m->is_update = 0;
    s = (const char *)(uintptr_t)sr4_rd64(opts, 8);
    if (s) strncpy(m->session_name, s, sizeof(m->session_name) - 1);
    s = (const char *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (s) strncpy(m->bucket, s, sizeof(m->bucket) - 1);
    m->max_players = sr4_rd32(opts, 0x18);
    m->presence = (int)(sr4_rd32(opts, 0x1c) & 0xFF);
    m->local_user = (void *)(uintptr_t)sr4_rd64(opts, 0x20);
    m->permission = 0;
    m->jip = 0;
    m->nattrs = 0;
    *out = m;
    return SR4_EOS_OK; /* never 3, never 0x138B */
}

sr4_u64 sh_EOS_Sessions_UpdateSessionModification(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Mod **out = (Sr4Mod **)(uintptr_t)a3;
    Sr4Mod *m;
    const char *s;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    m = mod_alloc();
    *m = g_host_seed;
    m->used = 1;
    m->is_update = 1;
    s = (const char *)(uintptr_t)sr4_rd64(opts, 8);
    if (s && s[0]) {
        memset(m->session_name, 0, sizeof(m->session_name));
        strncpy(m->session_name, s, sizeof(m->session_name) - 1);
    }
    if (!m->session_name[0]) strcpy(m->session_name, "LocalEpicSession");
    *out = m;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionModification_SetPermissionLevel(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                      sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Mod *m = mod_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!m || !opts) return SR4_EOS_EINVAL;
    m->permission = (int)sr4_rd32(opts, 4);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionModification_SetJoinInProgressAllowed(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                            sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Mod *m = mod_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!m || !opts) return SR4_EOS_EINVAL;
    m->jip = (sr4_rd32(opts, 4) & 0xFF) ? 1 : 0;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionModification_AddAttribute(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Mod *m = mod_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    const void *attr;
    (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!m || !opts) return SR4_EOS_EINVAL;
    attr = (const void *)(uintptr_t)sr4_rd64(opts, 8);
    if (!attr) return SR4_EOS_EINVAL;
    (void)eattrs_add(m->attrs, &m->nattrs, SR4_EOS_ATTR_MAX, attr);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionModification_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                           sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Mod *m = mod_from_handle((const void *)(uintptr_t)a1);
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (m) m->used = 0;
    return 0;
}

sr4_u64 sh_EOS_Sessions_UpdateSession(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                      sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Mod *m;
    Sr4SessPend *p;
    Sr4Attr attrs[SR4_EOS_ATTR_MAX];
    int n, ok;
    const char *sname = "LocalEpicSession";
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) { push_update_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL, sname, NULL); return SR4_EOS_OK; }
    /* EOS_Sessions_UpdateSessionOptions (SDK 1.x): ApiVersion@0, SessionModificationHandle@8.
     * The session name lives in the modification (Create/UpdateSessionModification), not
     * in this options struct. Reading the handle at +0x10 broke host-session setup in
     * Steam-shim mode (handle=0 -> EINVAL -> game rolled back and set syslink flag). */
    m = mod_from_handle((const void *)(uintptr_t)sr4_rd64(opts, 8));
    if (m && m->session_name[0]) sname = m->session_name;
    if (!m) {
        push_update_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL, sname, NULL);
        return SR4_EOS_OK;
    }
    p = sp_alloc(m->is_update ? SP_UPDATE : SP_CREATE, a3, a4, sname);
    if (!p) {
        push_update_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL, sname, NULL);
        return SR4_EOS_OK;
    }
    n = eattrs_to_steam(m->attrs, m->nattrs, attrs, SR4_EOS_ATTR_MAX);
    g_submit_mod = *m;
    if (m->is_update) {
        ok = sr4_steam_op_update(p, (int)m->max_players, m->jip, attrs, n);
    } else {
        void *lp = sr4_ident_local_puid();
        const char *puid_s = lp ? sr4_ident_str(lp) : "";
        ok = sr4_steam_op_create(p, (int)m->max_players, m->jip, attrs, n, puid_s ? puid_s : "");
    }
    if (!ok) {
        push_update_cb(p->cb, p->cd, SR4_EOS_EINVAL, p->session_name, NULL);
        sp_free(p);
    }
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Sessions_DestroySession(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4SessPend *p;
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    p = sp_alloc(SP_LEAVE, a3, a4, NULL);
    if (!p) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    if (!sr4_steam_op_leave(p, 0)) {
        push_simple_cb(p->cb, p->cd, SR4_EOS_EINVAL);
        sp_free(p);
    }
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Sessions_JoinSession(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Details *det;
    Sr4SessPend *p;
    char host_puid[40];
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    host_puid[0] = 0;
    if (!opts) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    det = det_from_handle((const void *)(uintptr_t)sr4_rd64(opts, 0x10));
    if (!det || !det->lobby) {
        push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL);
        return SR4_EOS_OK;
    }
    if (det->host_puid[0]) strncpy(host_puid, det->host_puid, sizeof(host_puid) - 1);
    p = sp_alloc(SP_JOIN, a3, a4, "LocalEpicSession");
    if (!p) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    if (!sr4_steam_op_join_id(p, det->lobby, host_puid)) {
        push_simple_cb(p->cb, p->cd, SR4_EOS_EINVAL);
        sp_free(p);
    }
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Sessions_RegisterPlayers(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                        sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_OK);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Sessions_UnregisterPlayers(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                          sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_OK);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Sessions_SendInvite(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                   sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4SessPend *p;
    void *target;
    uint64_t sid;
    const char *puid_s = NULL;
    char cs[64];
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    target = (void *)(uintptr_t)sr4_rd64(opts, 0x18);
    sid = sr4_ident_steamid(target);
    {
        void *lu = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
        if (sr4_ident_is_valid(lu, SR4_ID_PUID)) puid_s = sr4_ident_str(lu);
        else {
            void *lp = sr4_ident_local_puid();
            puid_s = lp ? sr4_ident_str(lp) : NULL;
        }
    }
    if (!sid || !puid_s) {
        push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL);
        return SR4_EOS_OK;
    }
    snprintf(cs, sizeof(cs), "-connect-lobby=0%s", puid_s);
    p = sp_alloc(SP_INVITE, a3, a4, NULL);
    if (!p) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    if (!sr4_steam_op_invite(p, sid, cs)) {
        push_simple_cb(p->cb, p->cd, SR4_EOS_EINVAL);
        sp_free(p);
    }
    return SR4_EOS_OK;
}

/* ------------------------------------------------------------------ notifications */

sr4_u64 sh_EOS_Sessions_AddNotifySessionInviteReceived(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    g_ntf_inv_recv_cd = (void *)(uintptr_t)a3;
    g_ntf_inv_recv_cb = (void *)(uintptr_t)a4;
    g_ntf_inv_recv_reg = 1;
    return (sr4_u64)(uintptr_t)&g_ntf_inv_recv_reg;
}

sr4_u64 sh_EOS_Sessions_AddNotifySessionInviteAccepted(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    g_ntf_inv_acc_cd = (void *)(uintptr_t)a3;
    g_ntf_inv_acc_cb = (void *)(uintptr_t)a4;
    g_ntf_inv_acc_reg = 1;
    return (sr4_u64)(uintptr_t)&g_ntf_inv_acc_reg;
}

sr4_u64 sh_EOS_Sessions_AddNotifyJoinSessionAccepted(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    g_ntf_join_acc_cd = (void *)(uintptr_t)a3;
    g_ntf_join_acc_cb = (void *)(uintptr_t)a4;
    g_ntf_join_acc_reg = 1;
    return (sr4_u64)(uintptr_t)&g_ntf_join_acc_reg;
}

sr4_u64 sh_EOS_Sessions_CopySessionHandleByUiEventId(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Details **out = (Sr4Details **)(uintptr_t)a3;
    uint64_t uid;
    int i;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    uid = sr4_rd64(opts, 8);
    for (i = 0; i < SR4_UI_EVENTS_MAX; i++) {
        if (g_ui_events[i].id == uid && g_ui_events[i].det) {
            *out = g_ui_events[i].det;
            return SR4_EOS_OK;
        }
    }
    return SR4_EOS_ENOTFOUND;
}

/* ------------------------------------------------------------------ search */

sr4_u64 sh_EOS_Sessions_CreateSessionSearch(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                            sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4SearchObj **out = (Sr4SearchObj **)(uintptr_t)a3;
    Sr4SearchObj *s;
    uint32_t maxr;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!opts || !out) return SR4_EOS_EINVAL;
    s = search_alloc();
    if (!s) return SR4_EOS_EINVAL;
    maxr = sr4_rd32(opts, 8);
    if (maxr < 1) maxr = 1;
    if (maxr > SR4_MAX_SEARCH_RESULTS) maxr = SR4_MAX_SEARCH_RESULTS;
    s->max_results = (int)maxr;
    s->nparams = 0;
    *out = s;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionSearch_SetParameter(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                          sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4SearchObj *s = search_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    const void *attr;
    (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!s || !opts) return SR4_EOS_EINVAL;
    attr = (const void *)(uintptr_t)sr4_rd64(opts, 8);
    if (!attr) return SR4_EOS_EINVAL;
    (void)eattrs_add(s->params, &s->nparams, SR4_SEARCH_PARAMS_MAX, attr);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionSearch_Find(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4SearchObj *s = search_from_handle((const void *)(uintptr_t)a1);
    Sr4SessPend *p;
    Sr4Attr params[SR4_SEARCH_PARAMS_MAX];
    int n;
    (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!s) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    p = sp_alloc(SP_SEARCH, a3, a4, NULL);
    if (!p) { push_simple_cb((void *)(uintptr_t)a4, (void *)(uintptr_t)a3, SR4_EOS_EINVAL); return SR4_EOS_OK; }
    n = eattrs_to_steam(s->params, s->nparams, params, SR4_SEARCH_PARAMS_MAX);
    if (!sr4_steam_op_search(p, s->max_results, params, n, 0)) {
        push_simple_cb(p->cb, p->cd, SR4_EOS_EINVAL);
        sp_free(p);
    }
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionSearch_GetSearchResultCount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4SearchObj *s = search_from_handle((const void *)(uintptr_t)a1);
    uint32_t *out = (uint32_t *)(uintptr_t)a3;
    int n;
    (void)a2; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!s || !out) return SR4_EOS_EINVAL;
    n = sr4_steam_search_count();
    if (n > s->max_results) n = s->max_results;
    if (n < 0) n = 0;
    *out = (uint32_t)n;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionSearch_CopySearchResultByIndex(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4SearchObj *s = search_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4Details **out = (Sr4Details **)(uintptr_t)a3;
    uint32_t index;
    int count;
    Sr4LobbySnap snap;
    (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!s || !opts || !out) return SR4_EOS_EINVAL;
    index = sr4_rd32(opts, 4);
    count = sr4_steam_search_count();
    if (count > s->max_results) count = s->max_results;
    if ((int)index < 0 || (int)index >= count) return SR4_EOS_EINVAL;
    if (!sr4_steam_search_get((int)index, &snap)) return SR4_EOS_EINVAL;
    *out = details_from_snapshot(&snap);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionSearch_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4SearchObj *s = search_from_handle((const void *)(uintptr_t)a1);
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (s) s->used = 0;
    return 0;
}

/* ------------------------------------------------------------------ details */

sr4_u64 sh_EOS_SessionDetails_CopyInfo(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Details *d = det_from_handle((const void *)(uintptr_t)a1);
    Sr4DetInfo **out = (Sr4DetInfo **)(uintptr_t)a3;
    (void)a2; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!d || !out) return SR4_EOS_EINVAL;
    *out = &d->info;
    return SR4_EOS_OK;
}

/* Returns the attribute count in EAX (the game passes only (handle, opts); the
 * caller does `mov r12d, eax` and loops `ebp < r12d`).  a3 is not written. */
sr4_u64 sh_EOS_SessionDetails_GetSessionAttributeCount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Details *d = det_from_handle((const void *)(uintptr_t)a1);
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!d) return 0;
    return (sr4_u64)(uint32_t)d->nattrs;
}

sr4_u64 sh_EOS_SessionDetails_CopySessionAttributeByIndex(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                          sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    Sr4Details *d = det_from_handle((const void *)(uintptr_t)a1);
    const void *opts = (const void *)(uintptr_t)a2;
    Sr4DetAttrHandle **out = (Sr4DetAttrHandle **)(uintptr_t)a3;
    uint32_t index;
    (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!d || !opts || !out) return SR4_EOS_EINVAL;
    index = sr4_rd32(opts, 4);
    if ((int)index < 0 || (int)index >= d->nattrs) return SR4_EOS_EINVAL;
    *out = &d->handles[index];
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_SessionDetails_Info_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                           sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return 0;
}

sr4_u64 sh_EOS_SessionDetails_Attribute_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return 0;
}
