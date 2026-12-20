/*
 * sr4_eos_p2p.c - EOS P2P handlers on top of the SteamNetworkingSockets transport
 * (sr4_steam.c).
 *
 * Verified ABI facts (sr4_hv.exe build 10919019):
 *   EOS_P2P_SocketId: 0x28 bytes, {int32 ApiVersion@0; char SocketName[33]@4}.
 *   SendPacket opts:  {Api=2@0, LocalUserId@8, RemoteUserId@0x10, SocketName*@0x18,
 *                      Channel u8@0x20, DataLength u32@0x24, Data*@0x28,
 *                      bAllowDelayedDelivery i32@0x30, Reliability i32@0x34}.
 *   ReceivePacket opts: {Api=2@0, LocalUserId@8, MaxDataSizeBytes u32@0x10,
 *                        RequestedChannel u8@0x14}; outs: a3 OutPeerId, a4 OutSocketId,
 *                        a5 OutChannel, a6 OutData, a7 OutBytesWritten.
 *   Request notification info:  {rc@0, ClientData@8, RemoteUserId@0x10, SocketName*@0x18}.
 *   Closed notification info:   {rc@0, ClientData@8, LocalUserId@0x10, RemoteUserId@0x18, SocketId*@0x20}.
 *   GetNextReceivedPacketSize opts {Api=2@0, LocalUserId@8, RequestedChannel@0x10};
 *   returns 0 with *out = length, or non-zero with *out = 0 when empty.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include <stdlib.h>

#include "sr4_eos_internal.h"
#include "sr4_log.h"

/* ------------------------------------------------------------------ game-visible structs */

typedef struct Sr4P2PSockId {
    int32_t api;            /* +0x00 */
    char name[33];          /* +0x04 */
    unsigned char pad[3];   /* +0x25..0x27 */
} Sr4P2PSockId;             /* 0x28 bytes */

typedef struct Sr4P2PPkt {
    uint64_t remote;        /* sender SteamID64 */
    uint16_t len;
    uint8_t channel;
    uint8_t pad;
    uint8_t *data;
} Sr4P2PPkt;

#define SR4_P2P_Q_MAX         4096
#define SR4_P2P_Q_BYTES_MAX   (1024 * 1024)
#define SR4_P2P_PEER_MAX      16
#define SR4_P2P_PEER_PKTS     256
#define SR4_P2P_PEER_BYTES    (256 * 1024)
#define SR4_P2P_PKT_MAX_LEN   0x400

typedef struct Sr4PeerCnt {
    uint64_t remote;
    int pkts;
    int bytes;
} Sr4PeerCnt;

static SRWLOCK g_p2p_lock = SRWLOCK_INIT;
static Sr4P2PPkt g_q[SR4_P2P_Q_MAX];
static int g_q_cnt = 0;
static int g_q_bytes = 0;
static Sr4PeerCnt g_peer_cnt[SR4_P2P_PEER_MAX];

#define SR4_P2P_KNOWN_MAX 32
static uint64_t g_known[SR4_P2P_KNOWN_MAX];

static int g_req_reg = 0, g_cls_reg = 0;
static void *g_req_cd = NULL, *g_req_cb = NULL;
static void *g_cls_cd = NULL, *g_cls_cb = NULL;

#define SR4_P2P_SOCK_RING 16
static Sr4P2PSockId g_sock_ring[SR4_P2P_SOCK_RING];
static int g_sock_next = 0;
/* Constant "CHAT" socket handed out in close notifications (never mutated). */
static Sr4P2PSockId g_sock_chat = { 1, "CHAT", { 0, 0, 0 } };

/* ------------------------------------------------------------------ lock-held helpers */

static Sr4PeerCnt *peer_cnt_find_locked(uint64_t remote, int create) {
    int i, free_i = -1;
    for (i = 0; i < SR4_P2P_PEER_MAX; i++) {
        if (g_peer_cnt[i].remote == remote && remote != 0) return &g_peer_cnt[i];
        if (free_i < 0 && g_peer_cnt[i].pkts == 0) free_i = i;
    }
    if (!create || free_i < 0) return NULL;
    memset(&g_peer_cnt[free_i], 0, sizeof(g_peer_cnt[free_i]));
    g_peer_cnt[free_i].remote = remote;
    return &g_peer_cnt[free_i];
}

static void peer_cnt_clear_locked(uint64_t remote) {
    int i;
    for (i = 0; i < SR4_P2P_PEER_MAX; i++) {
        if (g_peer_cnt[i].remote == remote && remote != 0) {
            memset(&g_peer_cnt[i], 0, sizeof(g_peer_cnt[i]));
            return;
        }
    }
}

static int q_find_locked(int requested_channel) {
    int i;
    for (i = 0; i < g_q_cnt; i++) {
        if (requested_channel == 0 || (int)g_q[i].channel == requested_channel) return i;
    }
    return -1;
}

/* Removes queue slot idx.  If out != NULL the slot (including ownership of its
 * payload buffer) is moved into *out and the caller must free(out->data);
 * otherwise the payload is freed here. */
static void q_unlink_locked(int idx, Sr4P2PPkt *out) {
    Sr4P2PPkt *p;
    Sr4PeerCnt *pc;
    if (idx < 0 || idx >= g_q_cnt) return;
    p = &g_q[idx];
    g_q_bytes -= (int)p->len;
    if (g_q_bytes < 0) g_q_bytes = 0;
    pc = peer_cnt_find_locked(p->remote, 0);
    if (pc) {
        pc->pkts--;
        pc->bytes -= (int)p->len;
        if (pc->pkts <= 0) memset(pc, 0, sizeof(*pc));
    }
    if (out) *out = *p;
    else free(p->data);
    if (idx + 1 < g_q_cnt) {
        memmove(&g_q[idx], &g_q[idx + 1], sizeof(Sr4P2PPkt) * (size_t)(g_q_cnt - idx - 1));
    }
    g_q_cnt--;
    memset(&g_q[g_q_cnt], 0, sizeof(g_q[g_q_cnt]));
}

static void q_remove_locked(int idx) {
    q_unlink_locked(idx, NULL);
}

static void q_purge_peer_locked(uint64_t remote) {
    int i;
    if (remote == 0) {
        while (g_q_cnt > 0) q_remove_locked(g_q_cnt - 1);
        memset(g_peer_cnt, 0, sizeof(g_peer_cnt));
        g_q_bytes = 0;
        return;
    }
    for (i = g_q_cnt - 1; i >= 0; i--) {
        if (g_q[i].remote == remote) q_remove_locked(i);
    }
    peer_cnt_clear_locked(remote);
}

static void known_add_locked(uint64_t sid) {
    int i, free_i = -1;
    if (!sid) return;
    for (i = 0; i < SR4_P2P_KNOWN_MAX; i++) {
        if (g_known[i] == sid) return;
        if (free_i < 0 && g_known[i] == 0) free_i = i;
    }
    if (free_i < 0) free_i = (int)((sid >> 4) % SR4_P2P_KNOWN_MAX);
    g_known[free_i] = sid;
}

static void known_remove_locked(uint64_t sid) {
    int i;
    if (!sid) return;
    for (i = 0; i < SR4_P2P_KNOWN_MAX; i++) {
        if (g_known[i] == sid) g_known[i] = 0;
    }
}

int sr4_eos_p2p_known(uint64_t steamid) {
    int i, ok = 0;
    if (!steamid) return 0;
    AcquireSRWLockExclusive(&g_p2p_lock);
    for (i = 0; i < SR4_P2P_KNOWN_MAX; i++) {
        if (g_known[i] == steamid) { ok = 1; break; }
    }
    ReleaseSRWLockExclusive(&g_p2p_lock);
    return ok;
}

/* ------------------------------------------------------------------ steam sinks */

void sr4_eos_steam_packet(uint64_t remote_steamid, int channel, const void *data, int len) {
    uint8_t *copy = NULL;
    Sr4PeerCnt *pc;
    if (!remote_steamid) return;
    if (len < 0 || len > SR4_P2P_PKT_MAX_LEN) return;
    if (len > 0 && !data) return;
    copy = (uint8_t *)malloc(len > 0 ? (size_t)len : 1);
    if (!copy) return;
    if (len > 0) memcpy(copy, data, (size_t)len);
    AcquireSRWLockExclusive(&g_p2p_lock);
    pc = peer_cnt_find_locked(remote_steamid, 1);
    if (g_q_cnt >= SR4_P2P_Q_MAX || g_q_bytes + len > SR4_P2P_Q_BYTES_MAX || !pc ||
        pc->pkts >= SR4_P2P_PEER_PKTS || pc->bytes + len > SR4_P2P_PEER_BYTES) {
        ReleaseSRWLockExclusive(&g_p2p_lock);
        free(copy);
        sr4_log(SR4_LOG_DEBUG, "eos p2p: inbound queue limit reached, packet dropped (len %d)", len);
        return;
    }
    memset(&g_q[g_q_cnt], 0, sizeof(g_q[g_q_cnt]));
    g_q[g_q_cnt].remote = remote_steamid;
    g_q[g_q_cnt].len = (uint16_t)len;
    g_q[g_q_cnt].channel = (uint8_t)(channel & 0xFF);
    g_q[g_q_cnt].data = copy;
    g_q_cnt++;
    g_q_bytes += len;
    pc->pkts++;
    pc->bytes += len;
    ReleaseSRWLockExclusive(&g_p2p_lock);
}

static Sr4P2PSockId *sock_slot_locked(const char *name) {
    Sr4P2PSockId *s = &g_sock_ring[g_sock_next % SR4_P2P_SOCK_RING];
    g_sock_next++;
    memset(s, 0, sizeof(*s));
    s->api = 1;
    strncpy(s->name, (name && name[0]) ? name : "CHAT", sizeof(s->name) - 1);
    return s;
}

void sr4_eos_p2p_on_steam_event(const Sr4SteamEvent *ev) {
    if (!ev) return;
    if (ev->type == SR4_SEV_P2P_REQUEST) {
        uint64_t remote = ev->u0;
        void *cb, *cd;
        void *puid;
        if (!remote) return;
        AcquireSRWLockExclusive(&g_p2p_lock);
        known_add_locked(remote);
        cb = g_req_cb;
        cd = g_req_cd;
        if (cb) {
            Sr4P2PSockId *sock = sock_slot_locked(ev->s0);
            unsigned char info[0x20];
            puid = sr4_ident_from_steamid(remote, SR4_ID_PUID);
            memset(info, 0, sizeof(info));
            sr4_wr32(info, 0, SR4_EOS_OK);
            sr4_wr64(info, 8, (uint64_t)(uintptr_t)cd);
            sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)puid);
            sr4_wr64(info, 0x18, (uint64_t)(uintptr_t)sock);
            ReleaseSRWLockExclusive(&g_p2p_lock);
            if (!sr4_cb_push((Sr4CbFn)cb, info, 0x20)) {
                (void)sr4_steam_p2p_accept(remote);
            }
        } else {
            ReleaseSRWLockExclusive(&g_p2p_lock);
            /* Nobody to ask: accept right away so the 1500 ms deadline is not hit. */
            (void)sr4_steam_p2p_accept(remote);
        }
    } else if (ev->type == SR4_SEV_P2P_CONNECTED) {
        if (ev->u0) {
            AcquireSRWLockExclusive(&g_p2p_lock);
            known_add_locked(ev->u0);
            ReleaseSRWLockExclusive(&g_p2p_lock);
        }
    } else if (ev->type == SR4_SEV_P2P_CLOSED) {
        uint64_t remote = ev->u0;
        void *cb, *cd;
        void *puid = NULL, *lpuid = NULL;
        unsigned char info[0x28];
        AcquireSRWLockExclusive(&g_p2p_lock);
        known_remove_locked(remote);
        q_purge_peer_locked(remote);
        cb = g_cls_cb;
        cd = g_cls_cd;
        if (cb) {
            puid = sr4_ident_from_steamid(remote, SR4_ID_PUID);
            lpuid = sr4_ident_local_puid();
            memset(info, 0, sizeof(info));
            sr4_wr32(info, 0, SR4_EOS_OK);
            sr4_wr64(info, 8, (uint64_t)(uintptr_t)cd);
            sr4_wr64(info, 0x10, (uint64_t)(uintptr_t)lpuid);
            sr4_wr64(info, 0x18, (uint64_t)(uintptr_t)puid);
            sr4_wr64(info, 0x20, (uint64_t)(uintptr_t)&g_sock_chat);
            ReleaseSRWLockExclusive(&g_p2p_lock);
            sr4_cb_push((Sr4CbFn)cb, info, 0x28);
        } else {
            ReleaseSRWLockExclusive(&g_p2p_lock);
        }
    }
}

/* ------------------------------------------------------------------ notifications */

sr4_u64 sh_EOS_P2P_AddNotifyPeerConnectionRequest(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                  sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    AcquireSRWLockExclusive(&g_p2p_lock);
    g_req_cd = (void *)(uintptr_t)a3;
    g_req_cb = (void *)(uintptr_t)a4;
    g_req_reg = 1;
    ReleaseSRWLockExclusive(&g_p2p_lock);
    return (sr4_u64)(uintptr_t)&g_req_reg;
}

sr4_u64 sh_EOS_P2P_AddNotifyPeerConnectionClosed(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                                 sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    (void)a1; (void)a2; (void)a5; (void)a6; (void)a7; (void)a8;
    AcquireSRWLockExclusive(&g_p2p_lock);
    g_cls_cd = (void *)(uintptr_t)a3;
    g_cls_cb = (void *)(uintptr_t)a4;
    g_cls_reg = 1;
    ReleaseSRWLockExclusive(&g_p2p_lock);
    return (sr4_u64)(uintptr_t)&g_cls_reg;
}

/* ------------------------------------------------------------------ connection control */

sr4_u64 sh_EOS_P2P_AcceptConnection(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *remote;
    uint64_t sid;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return SR4_EOS_EINVAL;
    remote = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (!sr4_ident_is_valid(remote, SR4_ID_PUID)) return SR4_EOS_EINVAL;
    sid = sr4_ident_steamid(remote);
    if (!sid) return SR4_EOS_EINVAL;
    return sr4_steam_p2p_accept(sid) ? SR4_EOS_OK : SR4_EOS_EINVAL;
}

sr4_u64 sh_EOS_P2P_CloseConnections(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                    sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *remote;
    uint64_t sid = 0;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return SR4_EOS_EINVAL;
    remote = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    if (remote) {
        if (!sr4_ident_is_valid(remote, SR4_ID_PUID)) return SR4_EOS_EINVAL;
        sid = sr4_ident_steamid(remote);
        if (!sid) return SR4_EOS_EINVAL;
    }
    AcquireSRWLockExclusive(&g_p2p_lock);
    q_purge_peer_locked(sid);
    known_remove_locked(sid);
    ReleaseSRWLockExclusive(&g_p2p_lock);
    return sr4_steam_p2p_close(sid) ? SR4_EOS_OK : SR4_EOS_EINVAL;
}

sr4_u64 sh_EOS_P2P_GetNATType(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                              sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    uint32_t *out = (uint32_t *)(uintptr_t)a3;
    int nat;
    (void)a1; (void)a2; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!out) return SR4_EOS_EINVAL;
    nat = sr4_steam_nat_type();
    if (nat < 1 || nat > 3) nat = 2;
    *out = (uint32_t)nat; /* 1 Open, 2 Moderate, 3 Strict (wrapper remaps 2->1, 3->2) */
    return SR4_EOS_OK;
}

/* ------------------------------------------------------------------ send / receive */

sr4_u64 sh_EOS_P2P_SendPacket(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                              sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void *local, *remote, *sock;
    uint64_t sid;
    uint32_t len, delayed, reliability, chan;
    const void *data;
    int mode;
    (void)a1; (void)a3; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!opts) return SR4_EOS_EINVAL;
    local = (void *)(uintptr_t)sr4_rd64(opts, 8);
    remote = (void *)(uintptr_t)sr4_rd64(opts, 0x10);
    sock = (void *)(uintptr_t)sr4_rd64(opts, 0x18);
    chan = sr4_rd32(opts, 0x20);
    len = sr4_rd32(opts, 0x24);
    data = (const void *)(uintptr_t)sr4_rd64(opts, 0x28);
    delayed = sr4_rd32(opts, 0x30);
    reliability = sr4_rd32(opts, 0x34);
    (void)chan;
    if (!sr4_ident_is_valid(local, SR4_ID_PUID)) return SR4_EOS_EINVAL;
    if (!sr4_ident_is_valid(remote, SR4_ID_PUID)) return SR4_EOS_EINVAL;
    if (!sock) return SR4_EOS_EINVAL;
    {
        const char *sn = (const char *)sock + 4; /* EOS_P2P_SocketId.SocketName */
        if (!sn[0]) return SR4_EOS_EINVAL;
    }
    if (len > SR4_P2P_PKT_MAX_LEN) return SR4_EOS_EINVAL;
    if (len > 0 && !data) return SR4_EOS_EINVAL;
    sid = sr4_ident_steamid(remote);
    if (!sid) return SR4_EOS_EINVAL;
    /* EOS_EPacketReliability: 0 UnreliableUnordered, 1 ReliableUnordered,
     * 2 ReliableOrdered.  Steam lane: 1 = reliable, 0 = unreliable no-delay,
     * 2 = unreliable (delayed delivery allowed). */
    if (reliability == 1 || reliability == 2) mode = 1;
    else mode = delayed ? 2 : 0;
    return sr4_steam_p2p_send(sid, data, (int)len, mode) ? SR4_EOS_OK : SR4_EOS_EINVAL;
}

sr4_u64 sh_EOS_P2P_GetNextReceivedPacketSize(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                             sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    uint32_t *out = (uint32_t *)(uintptr_t)a3;
    int requested = 0, idx;
    (void)a1; (void)a4; (void)a5; (void)a6; (void)a7; (void)a8;
    if (!out) return SR4_EOS_EINVAL;
    if (opts) requested = (int)(sr4_rd32(opts, 0x10) & 0xFF);
    AcquireSRWLockExclusive(&g_p2p_lock);
    idx = q_find_locked(requested);
    if (idx >= 0) {
        *out = (uint32_t)g_q[idx].len;
        ReleaseSRWLockExclusive(&g_p2p_lock);
        return SR4_EOS_OK;
    }
    ReleaseSRWLockExclusive(&g_p2p_lock);
    *out = 0;
    return SR4_EOS_ENOTFOUND;
}

sr4_u64 sh_EOS_P2P_ReceivePacket(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4,
                                 sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) {
    const void *opts = (const void *)(uintptr_t)a2;
    void **out_peer = (void **)(uintptr_t)a3;
    Sr4P2PSockId *out_sock = (Sr4P2PSockId *)(uintptr_t)a4;
    uint8_t *out_channel = (uint8_t *)(uintptr_t)a5;
    void *out_data = (void *)(uintptr_t)a6;
    uint32_t *out_written = (uint32_t *)(uintptr_t)a7;
    uint32_t maxsize = 0, written;
    int requested = 0, idx;
    Sr4P2PPkt pkt;
    (void)a1; (void)a8;
    if (out_peer) *out_peer = NULL;
    if (out_channel) *out_channel = 0;
    if (out_written) *out_written = 0;
    if (opts) {
        maxsize = sr4_rd32(opts, 0x10);
        requested = (int)(sr4_rd32(opts, 0x14) & 0xFF);
    }
    AcquireSRWLockExclusive(&g_p2p_lock);
    idx = q_find_locked(requested);
    if (idx < 0) {
        ReleaseSRWLockExclusive(&g_p2p_lock);
        if (out_written) *out_written = 0;
        return SR4_EOS_ENOTFOUND;
    }
    memset(&pkt, 0, sizeof(pkt));
    q_unlink_locked(idx, &pkt);
    ReleaseSRWLockExclusive(&g_p2p_lock);
    if (!pkt.data) { if (out_written) *out_written = 0; return SR4_EOS_ENOTFOUND; }

    if (out_peer) *out_peer = sr4_ident_from_steamid(pkt.remote, SR4_ID_PUID);
    if (out_sock) {
        memset(out_sock, 0, sizeof(*out_sock));
        out_sock->api = 1;
        strncpy(out_sock->name, "CHAT", sizeof(out_sock->name) - 1);
    }
    if (out_channel) *out_channel = pkt.channel;
    written = (uint32_t)pkt.len;
    if (maxsize > 0 && written > maxsize) written = maxsize;
    if (maxsize > (uint32_t)SR4_P2P_PKT_MAX_LEN) written = (uint32_t)pkt.len;
    if (written > 0 && out_data) memcpy(out_data, pkt.data, (size_t)written);
    else if (!out_data) written = 0;
    if (out_written) *out_written = written;
    free(pkt.data);
    return SR4_EOS_OK;
}

/* ------------------------------------------------------------------ teardown */

void sr4_eos_p2p_teardown(void) {
    AcquireSRWLockExclusive(&g_p2p_lock);
    while (g_q_cnt > 0) q_remove_locked(g_q_cnt - 1);
    g_q_bytes = 0;
    memset(g_peer_cnt, 0, sizeof(g_peer_cnt));
    memset(g_known, 0, sizeof(g_known));
    g_req_cd = g_req_cb = NULL;
    g_cls_cd = g_cls_cb = NULL;
    g_req_reg = 0;
    g_cls_reg = 0;
    g_sock_next = 0;
    ReleaseSRWLockExclusive(&g_p2p_lock);
}
