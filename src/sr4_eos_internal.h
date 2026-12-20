/*
 * sr4_eos_internal.h - shared internals of the EOS-API emulation layer.
 *
 * Modules:
 *   sr4_eos_ident.c    interned EpicAccountId / ProductUserId identity codec
 *   sr4_eos_core.c     92-entry dispatch helpers, platform, callback queue,
 *                      auth/connect, id strings, ByteArray, logging, tick
 *   sr4_eos_sessions.c Sessions / SessionModification / SessionSearch / Details
 *   sr4_eos_social.c   Presence / Friends / UserInfo / UI / Achievements
 *   sr4_eos_p2p.c      P2P transport glue, packet queue, notifications
 *
 * Threading: every EOS entry point may be called from any thread.  Shared
 * state is protected by SRWLOCKs; delegates are only ever invoked from
 * EOS_Platform_Tick on the game thread.
 */
#ifndef SR4_EOS_INTERNAL_H
#define SR4_EOS_INTERNAL_H

#include <stdint.h>
#include <string.h>
#include <stddef.h>

#include "sr4_eos_shim.h"
#include "sr4_steam.h"

/* EOS_EResult values we use.  Never use 3 as a generic error. */
#define SR4_EOS_OK        0
#define SR4_EOS_ENOTFOUND 9
#define SR4_EOS_EINVAL    14

#define SR4_EOS_PRODUCT_ID "e23e8f23ec064c6d8b1640167606fac5"

/* ---- identity (sr4_eos_ident.c) ---- */
#define SR4_ID_PUID 1
#define SR4_ID_EPIC 2

void *sr4_ident_intern(const char *s, size_t len, int kind); /* NULL if invalid */
void *sr4_ident_from_steamid(uint64_t steamid, int kind);
int sr4_ident_steamid_valid(uint64_t id);
int sr4_ident_is_valid(const void *h, int kind);
const char *sr4_ident_str(const void *h);   /* NULL if invalid */
uint64_t sr4_ident_steamid(const void *h);  /* 0 if invalid or opaque */
void sr4_ident_local_ids(void **epic_out, void **puid_out); /* NULLs if Steam not ready */
void *sr4_ident_local_epic(void);
void *sr4_ident_local_puid(void);

/* ---- callback queue (sr4_eos_core.c) ---- */
typedef void (*Sr4CbFn)(void *info);
int sr4_cb_push(Sr4CbFn fn, const void *info, int size);
void sr4_cb_drain(void);
void sr4_cb_clear(void);

/* ---- shared helpers (sr4_eos_core.c) ---- */
uint32_t sr4_eos_now_ms(void);
void sr4_eos_u64dec(uint64_t v, char *out, size_t cap);

/* ---- pending async auth/connect/friends ops (sr4_eos_core.c) ---- */
enum {
    SR4_P_AUTH_LOGIN = 1,
    SR4_P_AUTH_LINK,
    SR4_P_CONNECT_LOGIN,
    SR4_P_CONNECT_CREATE,
    SR4_P_CONNECT_LINK,
    SR4_P_FRIENDS_QUERY
};
int sr4_pending_add(int kind, void *client_data, void *cb);
#ifdef SR4_SELFTEST
int sr4_cb_test_head_size(void);
#endif

/* ---- module hooks ---- */
void sr4_eos_core_service(uint32_t now);
void sr4_eos_social_service(uint32_t now);
int sr4_eos_p2p_known(uint64_t steamid);

void sr4_eos_sessions_on_steam_event(const Sr4SteamEvent *ev);
void sr4_eos_social_on_steam_event(const Sr4SteamEvent *ev);
void sr4_eos_p2p_on_steam_event(const Sr4SteamEvent *ev);
void sr4_eos_sessions_teardown(void);
void sr4_eos_social_teardown(void);
void sr4_eos_p2p_teardown(void);
#ifdef SR4_SELFTEST
int sr4_eos_sessions_test_used_details(void);
int sr4_eos_sessions_test_notify_registered(void);
#endif

/* ---- generic option readers ---- */
static __inline uint32_t sr4_rd32(const void *base, size_t off) {
    uint32_t v = 0;
    if (!base) return 0;
    memcpy(&v, (const unsigned char *)base + off, 4);
    return v;
}
static __inline uint64_t sr4_rd64(const void *base, size_t off) {
    uint64_t v = 0;
    if (!base) return 0;
    memcpy(&v, (const unsigned char *)base + off, 8);
    return v;
}
static __inline void sr4_wr32(void *base, size_t off, uint32_t v) {
    if (base) memcpy((unsigned char *)base + off, &v, 4);
}
static __inline void sr4_wr64(void *base, size_t off, uint64_t v) {
    if (base) memcpy((unsigned char *)base + off, &v, 8);
}

#endif /* SR4_EOS_INTERNAL_H */
