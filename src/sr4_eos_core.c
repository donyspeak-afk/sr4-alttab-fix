/*
 * sr4_eos_core.c - EOS platform core: platform/init/getters/notify plumbing,
 * deferred callback queue, Auth/Connect async state, identity string helpers,
 * ByteArray_ToString, logging callback, EOS_Platform_Tick ordering.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include <stdio.h>

#include "sr4_eos_internal.h"
#include "sr4_log.h"

/* ------------------------------------------------------------------ helpers */

uint32_t sr4_eos_now_ms(void) {
    return (uint32_t)GetTickCount();
}

void sr4_eos_u64dec(uint64_t v, char *out, size_t cap) {
    char tmp[24];
    int n = 0, i;
    size_t k;
    if (cap == 0) return;
    if (v == 0) tmp[n++] = '0';
    while (v && n < (int)sizeof(tmp)) {
        tmp[n++] = (char)('0' + (int)(v % 10));
        v /= 10;
    }
    if ((size_t)n + 1 > cap) n = (int)cap - 1;
    for (i = 0; i < n; i++) out[i] = tmp[n - 1 - i];
    out[n] = 0;
    k = (size_t)n;
    (void)k;
}

static int parse_u64_dec(const char *s, uint64_t *out) {
    uint64_t v = 0;
    int digits = 0;
    if (!s || !s[0]) return 0;
    while (*s) {
        if (*s < '0' || *s > '9') return 0;
        if (v > 0x1999999999999998ULL) return 0;
        v = v * 10 + (uint64_t)(*s - '0');
        s++;
        digits++;
        if (digits > 20) return 0;
    }
    if (digits == 0) return 0;
    *out = v;
    return 1;
}

/* ------------------------------------------------------------------ callback queue */

#define SR4_CB_RING 512
#define SR4_CB_INFO_MAX 112

typedef struct Sr4CbEnt {
    Sr4CbFn fn;
    int size;
    unsigned char info[SR4_CB_INFO_MAX];
} Sr4CbEnt;

static SRWLOCK g_cb_lock = SRWLOCK_INIT;
static Sr4CbEnt g_cb_ring[SR4_CB_RING];
static int g_cb_head = 0;
static int g_cb_cnt = 0;
static int g_cb_closed = 0;
static int g_cb_drain_cap = 0;

int sr4_cb_push(Sr4CbFn fn, const void *info, int size) {
    int ok = 0;
    if (!fn) return 0;
    if (size < 0) size = 0;
    if (size > SR4_CB_INFO_MAX) size = SR4_CB_INFO_MAX;
    if (!info) size = 0;
    AcquireSRWLockExclusive(&g_cb_lock);
    if (!g_cb_closed && g_cb_cnt < SR4_CB_RING) {
        int pos = (g_cb_head + g_cb_cnt) % SR4_CB_RING;
        g_cb_ring[pos].fn = fn;
        g_cb_ring[pos].size = size;
        if (size > 0) memcpy(g_cb_ring[pos].info, info, (size_t)size);
        /* The ring slot is reused; zero the tail so a handler never reads bytes
         * from an unrelated earlier callback beyond the pushed struct size. */
        if (size < SR4_CB_INFO_MAX) {
            memset(g_cb_ring[pos].info + size, 0x00, (size_t)(SR4_CB_INFO_MAX - size));
        }
        g_cb_cnt++;
        ok = 1;
    }
    ReleaseSRWLockExclusive(&g_cb_lock);
    return ok;
}

void sr4_cb_clear(void) {
    AcquireSRWLockExclusive(&g_cb_lock);
    g_cb_head = 0;
    g_cb_cnt = 0;
    g_cb_closed = 1;
    ReleaseSRWLockExclusive(&g_cb_lock);
}

#ifdef SR4_SELFTEST
int sr4_cb_test_head_size(void) {
    int sz = -1;
    AcquireSRWLockExclusive(&g_cb_lock);
    if (g_cb_cnt > 0) sz = g_cb_ring[g_cb_head].size;
    ReleaseSRWLockExclusive(&g_cb_lock);
    return sz;
}
#endif

static void sr4_cb_open(void) {
    AcquireSRWLockExclusive(&g_cb_lock);
    g_cb_head = 0;
    g_cb_cnt = 0;
    g_cb_closed = 0;
    ReleaseSRWLockExclusive(&g_cb_lock);
}

void sr4_cb_drain(void) {
    int n, i;
    if (g_cb_drain_cap) return; /* never drain recursively */
    AcquireSRWLockExclusive(&g_cb_lock);
    n = g_cb_cnt;
    ReleaseSRWLockExclusive(&g_cb_lock);
    if (n <= 0) return;
    g_cb_drain_cap = 1;
    for (i = 0; i < n; i++) {
        Sr4CbEnt ent;
        int have = 0;
        memset(&ent, 0, sizeof(ent));
        AcquireSRWLockExclusive(&g_cb_lock);
        if (g_cb_cnt > 0 && !g_cb_closed) {
            ent = g_cb_ring[g_cb_head];
            g_cb_head = (g_cb_head + 1) % SR4_CB_RING;
            g_cb_cnt--;
            have = 1;
        }
        ReleaseSRWLockExclusive(&g_cb_lock);
        if (!have) break;
        if (ent.fn) ent.fn(ent.info);
    }
    g_cb_drain_cap = 0;
}

/* ------------------------------------------------------------------ platform state */

static int g_inited = 0;
static int g_platform_created = 0;
static volatile LONG g_released = 1;
static uint64_t g_platform_token = 0x504C4154ULL; /* "PLAT" */
static uint64_t g_if_auth = 0x48415554ULL;        /* "HAUT" */
static uint64_t g_if_connect = 0x48434F4EULL;     /* "HCON" */
static uint64_t g_if_ui = 0x48554930ULL;          /* "HUI0" */
static uint64_t g_if_friends = 0x48465249ULL;     /* "HFRI" */
static uint64_t g_if_presence = 0x48505245ULL;    /* "HPRE" */
static uint64_t g_if_userinfo = 0x48555352ULL;    /* "HUSR" */
static uint64_t g_if_p2p = 0x48503250ULL;         /* "HP2P" */
static uint64_t g_if_ach = 0x48414348ULL;         /* "HACH" */
static uint64_t g_if_sessions = 0x48534553ULL;    /* "HSES" */

static void (*g_log_cb)(const void *msg) = NULL;
static int g_auth_exp_registered = 0;
static void *g_auth_exp_cd = NULL;
static void *g_auth_exp_cb = NULL;

static void core_reset_auth_exp(void) {
    g_auth_exp_registered = 0;
    g_auth_exp_cd = NULL;
    g_auth_exp_cb = NULL;
}

/* ------------------------------------------------------------------ pending async ops */

#define SR4_PEND_MAX 48
#define SR4_PEND_TIMEOUT_MS 10000

typedef struct Sr4Pend {
    int used;
    int kind;
    uint32_t t0;
    void *cd;
    void *cb;
} Sr4Pend;

static Sr4Pend g_pend[SR4_PEND_MAX];
static SRWLOCK g_pend_lock = SRWLOCK_INIT;

int sr4_pending_add(int kind, void *client_data, void *cb) {
    int i, ok = 0;
    if (!cb) return 1;
    AcquireSRWLockExclusive(&g_pend_lock);
    for (i = 0; i < SR4_PEND_MAX; i++) {
        if (!g_pend[i].used) {
            g_pend[i].used = 1;
            g_pend[i].kind = kind;
            g_pend[i].t0 = sr4_eos_now_ms();
            g_pend[i].cd = client_data;
            g_pend[i].cb = cb;
            ok = 1;
            break;
        }
    }
    ReleaseSRWLockExclusive(&g_pend_lock);
    if (!ok) sr4_log(SR4_LOG_INFO, "eos: pending op queue full (kind %d)", kind);
    return ok;
}

static void pend_complete_one(const Sr4Pend *p, int rc) {
    unsigned char info[0x40];
    void *epic = NULL, *puid = NULL;
    sr4_log_diag("eos: pending op kind=%d completed rc=%d", p->kind, rc);
    memset(info, 0, sizeof(info));
    if (rc == 0) sr4_ident_local_ids(&epic, &puid);
    sr4_wr32(info, 0, (uint32_t)rc);
    sr4_wr64(info, 8, (uint64_t)(uintptr_t)p->cd);
    switch (p->kind) {
    case SR4_P_AUTH_LOGIN:
        sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)epic);
        sr4_wr64(info, 0x30, (uint64_t)(uintptr_t)epic);
        sr4_cb_push((Sr4CbFn)p->cb, info, 0x38);
        break;
    case SR4_P_AUTH_LINK:
    case SR4_P_FRIENDS_QUERY:
        sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)epic);
        sr4_cb_push((Sr4CbFn)p->cb, info, 0x18);
        break;
    case SR4_P_CONNECT_LOGIN:
        sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)puid);
        sr4_cb_push((Sr4CbFn)p->cb, info, 0x20);
        break;
    case SR4_P_CONNECT_CREATE:
    case SR4_P_CONNECT_LINK:
        sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)puid);
        sr4_cb_push((Sr4CbFn)p->cb, info, 0x18);
        break;
    default:
        break;
    }
}

static void pend_complete_all(int rc) {
    int i;
    for (i = 0; i < SR4_PEND_MAX; i++) {
        Sr4Pend p;
        int have = 0;
        AcquireSRWLockExclusive(&g_pend_lock);
        if (g_pend[i].used) {
            p = g_pend[i];
            g_pend[i].used = 0;
            have = 1;
        }
        ReleaseSRWLockExclusive(&g_pend_lock);
        if (have) pend_complete_one(&p, rc);
    }
}

static void pend_clear(void) {
    AcquireSRWLockExclusive(&g_pend_lock);
    memset(g_pend, 0, sizeof(g_pend));
    ReleaseSRWLockExclusive(&g_pend_lock);
}

void sr4_eos_core_service(uint32_t now) {
    int i;
    int steam_st = sr4_steam_state();
    int local_ready = (steam_st == SR4_STEAM_READY) && sr4_steam_local_id() != 0;
    for (i = 0; i < SR4_PEND_MAX; i++) {
        Sr4Pend p;
        int have = 0, rc = 0;
        AcquireSRWLockExclusive(&g_pend_lock);
        if (g_pend[i].used) {
            int done = 0;
            if (local_ready) { done = 1; rc = 0; }
            else if (steam_st == SR4_STEAM_FAILED) { done = 1; rc = SR4_EOS_EINVAL; }
            else if ((uint32_t)(now - g_pend[i].t0) >= SR4_PEND_TIMEOUT_MS) { done = 1; rc = SR4_EOS_EINVAL; sr4_log_diag("eos: pending op kind=%d timed out", g_pend[i].kind); }
            if (done) {
                p = g_pend[i];
                g_pend[i].used = 0;
                have = 1;
            }
        }
        ReleaseSRWLockExclusive(&g_pend_lock);
        if (have) pend_complete_one(&p, rc);
    }
}

/* ------------------------------------------------------------------ steam event sink */

void sr4_eos_steam_event(const Sr4SteamEvent *ev) {
    if (!ev) return;
    if (InterlockedCompareExchange(&g_released, 0, 0)) return;
    switch (ev->type) {
    case SR4_SEV_READY:
        pend_complete_all(0);
        break;
    case SR4_SEV_NOT_READY:
        pend_complete_all(SR4_EOS_EINVAL);
        break;
    default:
        break;
    }
    sr4_eos_sessions_on_steam_event(ev);
    sr4_eos_social_on_steam_event(ev);
    sr4_eos_p2p_on_steam_event(ev);
}

/* ------------------------------------------------------------------ core handlers */

sr4_u64 sh_EOS_Initialize(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                          sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    g_inited = 1;
    sr4_log(SR4_LOG_DEBUG, "eos: Initialize");
    sr4_log_diag("eos: Initialize (diag)");
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Shutdown(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                        sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    sr4_log(SR4_LOG_DEBUG, "eos: Shutdown");
    sr4_log_diag("eos: Shutdown (diag)");
    g_platform_created = 0;
    g_inited = 0;
    InterlockedExchange(&g_released, 1);
    sr4_cb_clear();
    pend_clear();
    core_reset_auth_exp();
    sr4_eos_sessions_teardown();
    sr4_eos_social_teardown();
    sr4_eos_p2p_teardown();
    sr4_steam_teardown();
    return 0;
}

sr4_u64 sh_EOS_Platform_Create(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                               sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    g_platform_created = 1;
    InterlockedExchange(&g_released, 0);
    sr4_cb_open();
    pend_clear();
    core_reset_auth_exp();
    sr4_steam_on_platform_create();   /* clear the one-way g_teardown latch */
    sr4_log(SR4_LOG_DEBUG, "eos: Platform_Create");
    sr4_log_diag("eos: Platform_Create (diag)");
    return (sr4_u64)(uintptr_t)&g_platform_token;
}

sr4_u64 sh_EOS_Platform_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    sr4_log(SR4_LOG_DEBUG, "eos: Platform_Release");
    sr4_log_diag("eos: Platform_Release (diag)");
    g_platform_created = 0;
    g_inited = 0;
    InterlockedExchange(&g_released, 1);
    sr4_cb_clear();
    pend_clear();
    core_reset_auth_exp();
    sr4_eos_sessions_teardown();
    sr4_eos_social_teardown();
    sr4_eos_p2p_teardown();
    sr4_steam_teardown();
    return 0;
}

sr4_u64 sh_EOS_Platform_Tick(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    uint32_t now;
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!g_platform_created || InterlockedCompareExchange(&g_released, 0, 0)) return 0;
    sr4_steam_tick();      /* readiness, callbacks, work queue, emits events from callbacks */
    sr4_steam_poll();      /* drain P2P receive queue -> sr4_eos_steam_packet */
    now = sr4_eos_now_ms();
    sr4_eos_core_service(now);
    sr4_eos_social_service(now);
    sr4_cb_drain();
    return 0;
}

sr4_u64 sh_EOS_Platform_GetAuthInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                         sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_auth : 0;
}

sr4_u64 sh_EOS_Platform_GetConnectInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                            sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_connect : 0;
}

sr4_u64 sh_EOS_Platform_GetUIInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                       sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_ui : 0;
}

sr4_u64 sh_EOS_Platform_GetFriendsInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                            sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_friends : 0;
}

sr4_u64 sh_EOS_Platform_GetPresenceInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_presence : 0;
}

sr4_u64 sh_EOS_Platform_GetUserInfoInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_userinfo : 0;
}

sr4_u64 sh_EOS_Platform_GetP2PInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                        sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_p2p : 0;
}

sr4_u64 sh_EOS_Platform_GetAchievementsInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                 sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_ach : 0;
}

sr4_u64 sh_EOS_Platform_GetSessionsInterface(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return g_platform_created ? (sr4_u64)(uintptr_t)&g_if_sessions : 0;
}

sr4_u64 sh_EOS_Platform_GetDesktopCrossplayStatus(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    /* Game timer 0x99A390 (cross-play invite dialog): skip the dialog when
     * rc==0 && *OutStatus==0; any other combination opens it.  In Steam shim
     * mode there is no real EOS invite stream; invites arrive via the Steam
     * overlay path (SessionInviteAccepted), so report "no dialog". */
    (void)a1; (void)a2; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (a3) sr4_wr32((void *)(uintptr_t)a3, 0, 0);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Logging_SetCallback(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                   sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    g_log_cb = (void (*)(const void *))(uintptr_t)a1;
    return 0;
}

sr4_u64 sh_EOS_Logging_SetLogLevel(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                   sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return 0;
}

sr4_u64 sh_EOS_ByteArray_ToString(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    static const char hx[] = "0123456789abcdef";
    const unsigned char *bytes = (const unsigned char *)(uintptr_t)a1;
    uint32_t len = (uint32_t)a2;
    char *out = (char *)(uintptr_t)a3;
    uint32_t *psize = (uint32_t *)(uintptr_t)a4;
    uint32_t cap, i;
    uint64_t needed;
    (void)a5; (void)a6; (void)a7; (void)a8;
    if (!psize) return SR4_EOS_EINVAL;
    if (len > 0x100000u) return SR4_EOS_EINVAL;
    needed = (uint64_t)len * 2 + 1;
    cap = *psize;
    if (!out || !bytes) { *psize = (uint32_t)needed; return SR4_EOS_EINVAL; }
    if (needed > (uint64_t)cap) { *psize = (uint32_t)needed; return SR4_EOS_EINVAL; }
    for (i = 0; i < len; i++) {
        out[i * 2] = hx[(bytes[i] >> 4) & 0xF];
        out[i * 2 + 1] = hx[bytes[i] & 0xF];
    }
    out[len * 2] = 0;
    *psize = (uint32_t)needed;
    return SR4_EOS_OK;
}

/* ------------------------------------------------------------------ Auth */

static sr4_u64 push_cb_a4(sr4_u64 cb, const void *info, int size) {
    if (cb) sr4_cb_push((Sr4CbFn)(uintptr_t)cb, info, size);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Auth_CopyUserAuthToken(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                      sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    static struct {
        unsigned char pad[0x20];
        const char *token;
        char buf[64];
    } g_tok;
    const void *opts = (const void *)(uintptr_t)a2;
    void **out = (void **)(uintptr_t)a4;
    void *lu;
    uint64_t local;
    (void)a1; (void)a3; (void)a5; (void)a6; (void)a7; (void)a8;
    if (out) *out = NULL;
    if (!out || !opts) return SR4_EOS_EINVAL;
    lu = (void *)(uintptr_t)sr4_rd64(opts, 8);
    if (!sr4_ident_is_valid(lu, SR4_ID_EPIC)) return SR4_EOS_EINVAL;
    local = sr4_steam_local_id();
    if (!local) return SR4_EOS_EINVAL;
    {
        char dec[24];
        sr4_eos_u64dec(local, dec, sizeof(dec));
        snprintf(g_tok.buf, sizeof(g_tok.buf), "steam-ticket-%s", dec);
    }
    g_tok.token = g_tok.buf;
    *out = &g_tok;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Auth_Token_Release(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return 0;
}

sr4_u64 sh_EOS_Auth_GetLoggedInAccountsCount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return sr4_steam_local_id() ? 1 : 0;
}

sr4_u64 sh_EOS_Auth_GetLoggedInAccountByIndex(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                              sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if ((int)a2 != 0) return 0;
    return (sr4_u64)(uintptr_t)sr4_ident_local_epic();
}

sr4_u64 sh_EOS_Auth_Login(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                          sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    if (a4) sr4_pending_add(SR4_P_AUTH_LOGIN, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Auth_LinkAccount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    if (a4) sr4_pending_add(SR4_P_AUTH_LINK, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Auth_Logout(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                           sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    unsigned char info[0x18];
    void *epic = NULL;
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    memset(info, 0, sizeof(info));
    sr4_ident_local_ids(&epic, NULL);   /* EOS_Auth_LogoutCallbackInfo.LocalUserId @0x10 */
    sr4_wr64(info, 8, a3);
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)epic);
    return push_cb_a4(a4, info, 0x18);
}

sr4_u64 sh_EOS_Auth_DeletePersistentAuth(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                         sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    unsigned char info[0x10];
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    memset(info, 0, sizeof(info));
    sr4_wr64(info, 8, a3);
    return push_cb_a4(a4, info, 0x10);
}

/* ------------------------------------------------------------------ Connect */

sr4_u64 sh_EOS_Connect_AddNotifyAuthExpiration(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                               sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    g_auth_exp_cd = (void *)(uintptr_t)a3;
    g_auth_exp_cb = (void *)(uintptr_t)a4;
    g_auth_exp_registered = 1;
    return (sr4_u64)(uintptr_t)&g_auth_exp_registered;
}

sr4_u64 sh_EOS_Connect_Login(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    if (a4) sr4_pending_add(SR4_P_CONNECT_LOGIN, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Connect_CreateUser(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    if (a4) sr4_pending_add(SR4_P_CONNECT_CREATE, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Connect_LinkAccount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                   sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    if (a4) sr4_pending_add(SR4_P_CONNECT_LINK, (void *)(uintptr_t)a3, (void *)(uintptr_t)a4);
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_Connect_UnlinkAccount(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    unsigned char info[0x18];
    void *puid = NULL;
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    memset(info, 0, sizeof(info));
    sr4_ident_local_ids(NULL, &puid);   /* EOS_Connect_UnlinkAccountCallbackInfo.LocalUserId @0x10 */
    sr4_wr64(info, 8, a3);
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)puid);
    return push_cb_a4(a4, info, 0x18);
}

static void *map_external_account(int type, const char *s) {
    if (!s || !s[0]) return NULL;
    if (type == 1) {
        uint64_t id = 0;
        if (parse_u64_dec(s, &id) && sr4_ident_steamid_valid(id)) {
            return sr4_ident_from_steamid(id, SR4_ID_PUID);
        }
        return NULL;
    }
    if (type == 0) {
        size_t len = strlen(s);
        void *ep, *pu;
        uint64_t sid;
        if (len == 0 || len > 32) return NULL;
        ep = sr4_ident_intern(s, len, SR4_ID_EPIC);
        sid = sr4_ident_steamid(ep);
        if (sid) return sr4_ident_from_steamid(sid, SR4_ID_PUID);
        pu = sr4_ident_intern(s, len, SR4_ID_PUID);
        if (sr4_ident_steamid(pu)) return pu;
        return NULL;
    }
    return NULL;
}

sr4_u64 sh_EOS_Connect_GetExternalAccountMapping(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                 sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    int type;
    const char *s;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return 0;
    type = (int)sr4_rd32(opts, 0x10);
    s = (const char *)(uintptr_t)sr4_rd64(opts, 0x18);
    return (sr4_u64)(uintptr_t)map_external_account(type, s);
}

sr4_u64 sh_EOS_Connect_QueryExternalAccountMappings(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    static void *g_qres[4][128];
    static SRWLOCK qres_lock = SRWLOCK_INIT;
    static int qres_idx = 0;
    const void *opts = (const void *)(uintptr_t)a2;
    int type;
    const char *const *ids;
    uint32_t count, i;
    void **arr = NULL;
    unsigned char info[0x20];
    (void)a1; (void)a5; (void)a6; (void)a7; (void)a8;
    type = (int)sr4_rd32(opts, 0x10);
    ids = (const char *const *)(uintptr_t)sr4_rd64(opts, 0x18);
    count = sr4_rd32(opts, 0x20);
    if (count > 128) count = 128; /* preserve count up to the buffer; larger counts are clipped */
    AcquireSRWLockExclusive(&qres_lock);
    arr = g_qres[qres_idx & 3];
    qres_idx++;
    memset(arr, 0, sizeof(g_qres[0]));
    for (i = 0; i < count; i++) {
        const char *s = (ids && ids[i]) ? ids[i] : NULL;
        arr[i] = map_external_account(type, s);
    }
    ReleaseSRWLockExclusive(&qres_lock);
    memset(info, 0, sizeof(info));
    sr4_wr32(info, 0, SR4_EOS_OK);
    sr4_wr64(info, 8, a3);
    sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)arr);
    sr4_wr32(info, 0x18, count);
    return push_cb_a4(a4, info, 0x20);
}

/* ------------------------------------------------------------------ id strings */

static sr4_u64 ident_tostring(sr4_u64 h, int kind, sr4_u64 buf, sr4_u64 psize) {
    char *out = (char *)(uintptr_t)buf;
    uint32_t *size = (uint32_t *)(uintptr_t)psize;
    const char *s;
    size_t len;
    if (!size) return SR4_EOS_EINVAL;
    if (!sr4_ident_is_valid((const void *)(uintptr_t)h, kind)) {
        *size = 0;
        return SR4_EOS_EINVAL;
    }
    s = sr4_ident_str((const void *)(uintptr_t)h);
    if (!s) return SR4_EOS_EINVAL;
    len = strlen(s) + 1;
    if (!out || (size_t)*size < len) {
        *size = (uint32_t)len;
        return SR4_EOS_EINVAL;
    }
    memcpy(out, s, len);
    *size = (uint32_t)len;
    return SR4_EOS_OK;
}

sr4_u64 sh_EOS_ProductUserId_FromString(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                        sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const char *s = (const char *)(uintptr_t)a1;
    size_t len;
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!s) return 0;
    len = strlen(s);
    if (len == 0 || len > 32) return 0;
    return (sr4_u64)(uintptr_t)sr4_ident_intern(s, len, SR4_ID_PUID);
}

sr4_u64 sh_EOS_ProductUserId_ToString(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                      sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return ident_tostring(a1, SR4_ID_PUID, a2, a3);
}

sr4_u64 sh_EOS_ProductUserId_IsValid(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return (sr4_u64)sr4_ident_is_valid((const void *)(uintptr_t)a1, SR4_ID_PUID);
}

sr4_u64 sh_EOS_EpicAccountId_FromString(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                        sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const char *s = (const char *)(uintptr_t)a1;
    size_t len;
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!s) return 0;
    len = strlen(s);
    if (len == 0 || len > 32) return 0;
    return (sr4_u64)(uintptr_t)sr4_ident_intern(s, len, SR4_ID_EPIC);
}

sr4_u64 sh_EOS_EpicAccountId_ToString(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                      sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return ident_tostring(a1, SR4_ID_EPIC, a2, a3);
}

sr4_u64 sh_EOS_EpicAccountId_IsValid(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                     sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a2; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    return (sr4_u64)sr4_ident_is_valid((const void *)(uintptr_t)a1, SR4_ID_EPIC);
}

/* Keep the optional logging callback referenced (no log messages are emitted
 * into the game's level-500 logger by the shim). */
void sr4_eos_core_touch(void);
void sr4_eos_core_touch(void) {
    (void)g_inited; (void)g_platform_token; (void)g_log_cb;
    (void)g_auth_exp_cd; (void)g_auth_exp_cb;
}
