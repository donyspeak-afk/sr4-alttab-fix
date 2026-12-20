/*
 * sr4_steam.h - Steamworks layer of the Steam-native EOS shim.
 *
 * This module owns every direct call into steam_api64.dll (resolved lazily by
 * exact export name).  All Steam API calls and all Steam callbacks run on the
 * game thread: EOS entry points may run on any thread and only enqueue work
 * (see sr4_steam_op_* / sr4_steam_p2p_*); sr4_steam_tick() and
 * sr4_steam_poll() are called from EOS_Platform_Tick on the game thread.
 *
 * Results flow back to the EOS layer through the sinks declared at the bottom
 * (implemented in sr4_eos_core.c / sr4_eos_p2p.c), always on the game thread.
 */
#ifndef SR4_STEAM_H
#define SR4_STEAM_H

#include <stdint.h>

/* steam state (sr4_steam_state) */
#define SR4_STEAM_UNINIT 0
#define SR4_STEAM_WAIT   1
#define SR4_STEAM_READY  2
#define SR4_STEAM_FAILED 3

/* EOS session attribute types (EOS_ESessionAttributeType) */
#define SR4_ATTR_BOOL   0
#define SR4_ATTR_INT    1
#define SR4_ATTR_DOUBLE 2
#define SR4_ATTR_STRING 3
#define SR4_ATTR_HEX    4

#define SR4_ATTR_MAX          16
#define SR4_ATTR_KEY_MAX      48
#define SR4_ATTR_DATA_MAX     192   /* string bytes or binary bytes per attribute */
#define SR4_ATTR_ENC_MAX      512   /* encoded wire value max ("s:..." / "x:...") */

typedef struct Sr4Attr {
    char key[SR4_ATTR_KEY_MAX];
    int type;
    int len;                         /* bytes used in data */
    long long ival;
    double dval;
    int bval;
    unsigned char data[SR4_ATTR_DATA_MAX];
} Sr4Attr;

/* Raw lobby key/value pair (wire-encoded value, e.g. "s:CAMPAIGN"). */
#define SR4_SNAP_MEMBERS_MAX 16
#define SR4_SNAP_DATA_MAX    24
#define SR4_SNAP_KEY_MAX     48
#define SR4_SNAP_VAL_MAX     420

typedef struct Sr4Kv {
    char key[SR4_SNAP_KEY_MAX];
    char val[SR4_SNAP_VAL_MAX];
} Sr4Kv;

typedef struct Sr4LobbySnap {
    uint64_t lobby;
    uint64_t owner;
    int member_count;
    uint64_t members[SR4_SNAP_MEMBERS_MAX];
    int kv_count;
    Sr4Kv kv[SR4_SNAP_DATA_MAX];
} Sr4LobbySnap;

#define SR4_MAX_SEARCH_RESULTS 50
#define SR4_MAX_FRIENDS        256

typedef struct Sr4Friend {
    uint64_t steamid;
    char name[128];
    int state;
    int in_game;
    uint64_t game_lobby;
    int joinable;
} Sr4Friend;

/* Events from the Steam layer to the EOS layer (sr4_eos_steam_event). */
enum {
    SR4_SEV_NONE = 0,
    SR4_SEV_READY,          /* u0 = local SteamID64, i0 = appid */
    SR4_SEV_NOT_READY,      /* HSteamPipe dropped after READY */
    SR4_SEV_CREATE_DONE,    /* code 1 ok / 0 fail, u0 = lobby, token */
    SR4_SEV_UPDATE_DONE,    /* code 1 ok / 0 fail, u0 = lobby, token */
    SR4_SEV_JOIN_DONE,      /* code = EChatRoomEnterResponse (1..6; 0=no enter), i0 = 0 ok / 1 timeout / 2 session lost / 3 busy, u0 = lobby, token */
    SR4_SEV_LEAVE_DONE,     /* token */
    SR4_SEV_SEARCH_DONE,    /* code 1 ok / 0 fail, token */
    SR4_SEV_LOBBY_DATA,     /* u0 = lobby, u1 = member, code = success */
    SR4_SEV_MEMBER,         /* u0 = lobby, u1 = user, u2 = maker, bits */
    SR4_SEV_LOBBY_LOST,     /* u0 = lobby, i0 = 1 local left / 2 host left / 3 kicked / 4 pipe lost */
    SR4_SEV_INVITE_DONE,    /* code 1 ok / 0 fail, token */
    SR4_SEV_USERINFO,       /* u0 = steamid, token, code 1 name cached */
    SR4_SEV_P2P_REQUEST,    /* u0 = remote steamid, s0 = socket name */
    SR4_SEV_P2P_CONNECTED,  /* u0 = remote steamid */
    SR4_SEV_P2P_CLOSED      /* u0 = remote steamid, i0 = end reason, i1 = conn state (4/5), s0 = debug */
};

typedef struct Sr4SteamEvent {
    int type;
    int code;
    int i0;
    int i1;
    uint32_t bits;
    uint64_t u0;
    uint64_t u1;
    uint64_t u2;
    void *token;
    char s0[64];
} Sr4SteamEvent;

/* ---- game-thread service (called from EOS_Platform_Tick / Platform_Release) ---- */
void sr4_steam_tick(void);
void sr4_steam_poll(void);
void sr4_steam_teardown(void);
void sr4_steam_on_platform_create(void);
#ifdef SR4_SELFTEST
int sr4_steam_test_teardown_latched(void);
#endif

/* ---- thread-safe status getters ---- */
int sr4_steam_state(void);
int sr4_steam_ready(void);
uint64_t sr4_steam_local_id(void);
#ifdef SR4_SELFTEST
/* Test-only: mark the Steam layer READY with a synthetic local id (no Steam calls). */
void sr4_steam_test_set_local(uint64_t id);
#endif
uint32_t sr4_steam_appid(void);
uint32_t sr4_steam_server_time(void);

/* ---- lobby / search / invite operations: enqueue a work item (any thread).
 * Returns 1 if queued, 0 if the queue is full or arguments are invalid.
 * Completion is reported asynchronously via SR4_SEV_* events. ---- */
int sr4_steam_op_create(void *token, int max_members, int join_in_progress,
                        const Sr4Attr *attrs, int nattrs, const char *host_puid);
int sr4_steam_op_update(void *token, int max_members, int join_in_progress,
                        const Sr4Attr *attrs, int nattrs);
int sr4_steam_op_leave(void *token, uint64_t lobby_id);
int sr4_steam_op_join_id(void *token, uint64_t lobby_id, const char *host_puid);
int sr4_steam_op_join_host(void *token, const char *host_puid);
int sr4_steam_op_search(void *token, int max_results, const Sr4Attr *params, int nparams,
                        int slots_available);
int sr4_steam_op_invite(void *token, uint64_t target_steamid, const char *connect_string);
int sr4_steam_op_userinfo(void *token, uint64_t steamid);
void sr4_steam_friends_dirty(void);
int sr4_steam_op_friend_presence(uint64_t steamid);

/* ---- thread-safe cached accessors ---- */
int sr4_steam_search_count(void);
int sr4_steam_search_get(int index, Sr4LobbySnap *out);
int sr4_steam_active_snapshot(Sr4LobbySnap *out);
uint64_t sr4_steam_active_lobby(void);
int sr4_steam_active_is_host(void);
int sr4_steam_known_snapshot(uint64_t lobby, Sr4LobbySnap *out);
int sr4_steam_known_data(uint64_t lobby, const char *key, char *out, int cap);
int sr4_steam_nat_type(void);

int sr4_steam_friend_count(void);
int sr4_steam_friend_get(int index, Sr4Friend *out);
int sr4_steam_friend_get_by_id(uint64_t steamid, Sr4Friend *out);
int sr4_steam_self_info(char *name, int cap, int *state);
int sr4_steam_self_country(char *out, int cap);
int sr4_steam_self_language(char *out, int cap);
int sr4_steam_name_lookup(uint64_t steamid, char *out, int cap);

/* ---- P2P (thread-safe: enqueue). Returns 1 on accept, 0 on reject.
 * reliability_mode: 0 = unreliable no-delay, 1 = reliable, 2 = unreliable (delayed allowed). ---- */
int sr4_steam_p2p_send(uint64_t remote_steamid, const void *data, int len, int reliability_mode);
int sr4_steam_p2p_accept(uint64_t remote_steamid);
int sr4_steam_p2p_close(uint64_t remote_steamid); /* 0 = all peers */

/* ---- sinks implemented by the EOS layer; invoked on the game thread ---- */
void sr4_eos_steam_event(const Sr4SteamEvent *ev);
void sr4_eos_steam_packet(uint64_t remote_steamid, int channel, const void *data, int len);

#endif /* SR4_STEAM_H */
