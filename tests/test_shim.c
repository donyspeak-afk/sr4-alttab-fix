/*
 * test_shim.c - offline unit test for the EOS-shim layer (no game, no Steam).
 *
 * Links sr4_eos_ident.c, sr4_eos_core.c, sr4_eos_sessions.c, sr4_eos_social.c,
 * sr4_eos_p2p.c, sr4_eos_shim.c, sr4_steam.c and sr4_log.c into a console exe
 * and drives the sh_* handlers directly.
 *
 * Verifies:
 *   1. Identity codec: opaque intern/round-trip, >32/empty rejection, SteamID64
 *      encode/decode, tag separation (PUID vs EPIC), tamper -> opaque.
 *   2. Callback queue: FIFO order, payload copy, non-recursive drain (callbacks
 *      queued inside a callback run on the next drain), clear/closed behaviour.
 *   3. Pending async Auth/Connect: timeout -> rc 14, SR4_SEV_READY -> rc 0,
 *      ClientData preserved, delegate invoked only from drain.
 *   4. ByteArray_ToString: sizing on short buffer, lowercase hex output.
 *   5. P2P: inbound packet queue (channel filter, FIFO by channel, ENOTFOUND
 *      with *out=0 when empty, oversized drop), SendPacket option parsing,
 *      request/closed notifications (callback struct layouts), known-peer set.
 *   6. Presence: modification SetData/SetPresence completion callback.
 *   7. DesktopCrossplayStatus reports rc 0 + status 0 (cross-play dialog skipped).
 *   8. Session modification / update callback queuing, invalid-handle errors.
 *   9. Social: QueryFriends completion, self CopyUserInfo fallback, opaque name.
 *  10. Auth/Connect with Steam READY: logged-in account, token struct, pending
 *      completions layouts (Auth_Login/Connect_Login/CreateUser), external
 *      account mapping (sync + async array), ClientData preserved.
 *  11. Presence: CopyPresence SDK 1.15 layout + joinable record, DeleteData
 *      clears records; Friends_* zero snapshot + GetStatus.
 *  12. Session search: create/set parameter/count/copy errors/release, async Find.
 *  13. Closed queue: push after clear is rejected (runs last; closes the queue).
 *  14. Callback ABI layouts (Auth_Logout / Connect_UnlinkAccount 0x18 with
 *      LocalUserId@0x10, DeletePersistentAuth 0x10, LinkAccount 0x18) and
 *      callback-ring tail zeroing.
 *  15. Shutdown / Release / Platform_Create lifecycle: full module teardown,
 *      Steam teardown latch + re-arm, no zombie READY completion, queue re-open.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <string.h>

#include "../src/sr4_eos_internal.h"
#include "../src/sr4_eos_handlers.h"
#include "../src/sr4_log.h"

/* ---- tiny test framework ---- */
static int g_fail = 0, g_ok = 0;
#define CHECK(cond, msg) do { \
    if (!(cond)) { printf("FAIL: %s (line %d)\n", msg, __LINE__); g_fail++; } \
    else { printf("ok: %s\n", msg); g_ok++; } \
} while (0)

static void put32(void *b, size_t off, uint32_t v) { memcpy((unsigned char *)b + off, &v, 4); }
static void put64(void *b, size_t off, uint64_t v) { memcpy((unsigned char *)b + off, &v, 8); }
static uint32_t get32(const void *b, size_t off) { uint32_t v; memcpy(&v, (const unsigned char *)b + off, 4); return v; }
static uint64_t get64(const void *b, size_t off) { uint64_t v; memcpy(&v, (const unsigned char *)b + off, 8); return v; }

/* ---- callback recorder ---- */
#define MAX_EV 16
static int g_ev_n = 0;
static int g_ev_rc[MAX_EV];
static uint64_t g_ev_cd[MAX_EV];
static unsigned char g_ev_info[MAX_EV][0x38];
static int g_ev_push_again = 0;

static void rec_cb(void *info) {
    const unsigned char *p = (const unsigned char *)info;
    if (g_ev_n < MAX_EV) {
        memcpy(g_ev_info[g_ev_n], p, 0x38);
        g_ev_rc[g_ev_n] = (int)get32(p, 0);
        g_ev_cd[g_ev_n] = get64(p, 8);
        g_ev_n++;
    }
    if (g_ev_push_again) {
        unsigned char b[0x10];
        g_ev_push_again = 0;
        memset(b, 0, sizeof(b));
        put32(b, 0, 0);
        put64(b, 8, 0xC0FFEEULL);
        sr4_cb_push(rec_cb, b, 0x10);
    }
}

static void rec_reset(void) { g_ev_n = 0; memset(g_ev_rc, 0, sizeof(g_ev_rc)); memset(g_ev_cd, 0, sizeof(g_ev_cd)); }

static const uint64_t SID_A = 76561198000000001ULL;
static const uint64_t SID_B = 76561198000000002ULL;
static const uint64_t SID_C = 76561198000000003ULL; /* never a friend or P2P peer */

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("== test_shim start ==\n");
    sr4_log_open();
    printf("== log opened ==\n");

    /* ================= 1. identity codec ================= */
    {
        const char *str32 = "0123456789abcdef0123456789abcdef";
        const char *str33 = "0123456789abcdef0123456789abcdefX";
        char buf[64];
        uint32_t sz;
        uint64_t h_ok;

        CHECK(sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)"friend-123", 0,0,0,0,0,0,0) != 0, "opaque PUID <=32 accepted");
        h_ok = sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)str32, 0,0,0,0,0,0,0);
        CHECK(h_ok != 0 && sr4_ident_is_valid((void *)(uintptr_t)h_ok, SR4_ID_PUID), "32-char opaque PUID accepted");
        CHECK(sr4_ident_steamid((void *)(uintptr_t)h_ok) == 0, "opaque PUID has no steamid");
        CHECK(sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)str33, 0,0,0,0,0,0,0) == 0, "33-char PUID rejected");
        CHECK(sh_EOS_ProductUserId_FromString(0, 0,0,0,0,0,0,0) == 0, "NULL PUID string rejected");
        CHECK(sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)"", 0,0,0,0,0,0,0) == 0, "empty PUID string rejected");

        /* ToString round-trip + sizing */
        sz = 4;
        CHECK(sh_EOS_ProductUserId_ToString(h_ok, (sr4_u64)(uintptr_t)buf, (sr4_u64)(uintptr_t)&sz, 0,0,0,0,0) == 14, "ToString small buffer -> 14");
        CHECK(sz == (uint32_t)strlen(str32) + 1, "ToString reports needed size");
        sz = sizeof(buf);
        CHECK(sh_EOS_ProductUserId_ToString(h_ok, (sr4_u64)(uintptr_t)buf, (sr4_u64)(uintptr_t)&sz, 0,0,0,0,0) == 0, "ToString succeeds");
        CHECK(strcmp(buf, str32) == 0 && sz == 33, "ToString round-trip exact");

        /* SteamID64-derived PUID */
        {
            uint64_t sid = 76561198000000001ULL;
            void *puid = sr4_ident_from_steamid(sid, SR4_ID_PUID);
            void *epic = sr4_ident_from_steamid(sid, SR4_ID_EPIC);
            const char *ps, *es;
            char tampered[33];
            uint64_t h2;
            CHECK(puid != NULL && epic != NULL && puid != epic, "PUID/EPIC handles distinct");
            ps = sr4_ident_str(puid);
            es = sr4_ident_str(epic);
            CHECK(ps && es && strlen(ps) == 32 && strlen(es) == 32, "encoded IDs are 32 chars");
            CHECK(ps && strcmp(ps, es) != 0, "PUID and EPIC strings differ for same steamid");
            CHECK(sr4_ident_steamid(puid) == sid && sr4_ident_steamid(epic) == sid, "decode yields original steamid");
            CHECK(sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)ps, 0,0,0,0,0,0,0) == (sr4_u64)(uintptr_t)puid, "FromString(PUID) returns interned handle");
            CHECK(sh_EOS_EpicAccountId_FromString((sr4_u64)(uintptr_t)es, 0,0,0,0,0,0,0) == (sr4_u64)(uintptr_t)epic, "EpicAccountId_FromString round-trip");
            CHECK(sr4_ident_is_valid(puid, SR4_ID_PUID) && !sr4_ident_is_valid(puid, SR4_ID_EPIC), "kind check rejected across kinds");
            /* cross-kind parse -> opaque (tag mismatch) */
            h2 = sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)es, 0,0,0,0,0,0,0);
            CHECK(h2 != 0 && (void *)(uintptr_t)h2 != puid && sr4_ident_steamid((void *)(uintptr_t)h2) == 0, "EPIC string parsed as PUID is opaque");
            /* tamper one hex digit -> opaque */
            memcpy(tampered, ps, 33);
            tampered[0] = (tampered[0] == '0') ? '1' : '0';
            h2 = sh_EOS_ProductUserId_FromString((sr4_u64)(uintptr_t)tampered, 0,0,0,0,0,0,0);
            CHECK(h2 != 0 && (void *)(uintptr_t)h2 != puid && sr4_ident_steamid((void *)(uintptr_t)h2) == 0, "tampered ID falls back to opaque");
            CHECK(sr4_ident_is_valid(NULL, 0) == 0, "NULL handle invalid");
            CHECK(sr4_ident_is_valid((void *)(uintptr_t)0x1234, 0) == 0, "bogus pointer invalid");
        }
        /* steamid validation rules */
        CHECK(sr4_ident_steamid_valid(SID_A), "SID_A valid");
        CHECK(!sr4_ident_steamid_valid(0), "steamid 0 invalid");
        CHECK(!sr4_ident_steamid_valid(0x0110000100000000ULL), "accountid 0 invalid");
        CHECK(!sr4_ident_steamid_valid(0x0010000100000001ULL), "universe 0 invalid");
        CHECK(!sr4_ident_steamid_valid(0x0B10000100000001ULL), "universe 11 invalid");
        CHECK(!sr4_ident_steamid_valid(0x0100000100000001ULL), "type 0 invalid");
        CHECK(!sr4_ident_steamid_valid(0x0150000100000001ULL), "type 5 invalid");
    }

    /* ================= platform create + crossplay status ================= */
    {
        uint32_t status = 0;
        CHECK(sh_EOS_Platform_Create(0,0,0,0,0,0,0,0) != 0, "Platform_Create returns handle");
        status = 0xFFFFFFFFu;
        CHECK(sh_EOS_Platform_GetDesktopCrossplayStatus(0, 0, (sr4_u64)(uintptr_t)&status, 0,0,0,0,0) == 0 && status == 0, "DesktopCrossplayStatus rc 0 + status 0 (dialog skipped)");
    }

    /* ================= 2. callback queue ================= */
    {
        unsigned char b[0x18];
        rec_reset();
        memset(b, 0, sizeof(b));
        put32(b, 0, 0); put64(b, 8, 0xAAAAULL);
        CHECK(sr4_cb_push(rec_cb, b, 0x10) == 1, "cb_push A");
        put64(b, 8, 0xBBBBULL);
        CHECK(sr4_cb_push(rec_cb, b, 0x10) == 1, "cb_push B");
        CHECK(g_ev_n == 0, "queue does not invoke inline");
        g_ev_push_again = 1;
        sr4_cb_drain();
        CHECK(g_ev_n == 2, "drain invoked A and B only");
        CHECK(get64(g_ev_info[0], 8) == 0xAAAAULL && get64(g_ev_info[1], 8) == 0xBBBBULL, "FIFO order + payload copied");
        rec_reset();
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && get64(g_ev_info[0], 8) == 0xC0FFEEULL, "callback queued inside callback runs next drain");
        rec_reset();
        sr4_cb_drain();
        CHECK(g_ev_n == 0, "queue empty after drains");
    }

    /* ================= 3. pending Auth/Connect ================= */
    {
        uint32_t now = GetTickCount();
        rec_reset();
        CHECK(sh_EOS_Auth_Login(0, 0, 0x1234, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "Auth_Login accepted");
        sr4_eos_core_service(now);
        CHECK(g_ev_n == 0, "no completion while waiting");
        sr4_eos_core_service(now + 11000);
        CHECK(g_ev_n == 0, "completion only queued during service");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 14 && g_ev_cd[0] == 0x1234ULL, "Auth_Login timeout -> rc 14, ClientData kept");
        CHECK(get32(g_ev_info[0], 0x30) == 0, "Auth_Login info AccountId@0x30 null when not ready");

        rec_reset();
        CHECK(sh_EOS_Connect_Login(0, 0, 0x5678, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "Connect_Login accepted");
        {
            Sr4SteamEvent ev;
            memset(&ev, 0, sizeof(ev));
            ev.type = SR4_SEV_READY;
            ev.u0 = SID_A;
            sr4_eos_steam_event(&ev);
        }
        CHECK(g_ev_n == 0, "READY event queues completion, not inline");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x5678ULL, "Connect_Login completes rc 0 on READY event");
        CHECK(get64(g_ev_info[0], 0x18) == 0, "Connect_Login ContinuanceToken@0x18 null on success");

        rec_reset();
        CHECK(sh_EOS_Connect_CreateUser(0, 0, 0x9999, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "Connect_CreateUser accepted");
        sr4_eos_core_service(GetTickCount() + 11000);
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 14 && g_ev_cd[0] == 0x9999ULL, "Connect_CreateUser timeout -> rc 14");
    }

    /* ================= 4. ByteArray_ToString ================= */
    {
        unsigned char bytes[2] = { 0xAB, 0x01 };
        char out[8];
        uint32_t sz = 2;
        CHECK(sh_EOS_ByteArray_ToString((sr4_u64)(uintptr_t)bytes, 2, (sr4_u64)(uintptr_t)out, (sr4_u64)(uintptr_t)&sz, 0,0,0,0) == 14, "ByteArray small buffer -> 14");
        CHECK(sz == 5, "ByteArray reports needed size 5");
        sz = sizeof(out);
        CHECK(sh_EOS_ByteArray_ToString((sr4_u64)(uintptr_t)bytes, 2, (sr4_u64)(uintptr_t)out, (sr4_u64)(uintptr_t)&sz, 0,0,0,0) == 0, "ByteArray succeeds");
        CHECK(strcmp(out, "ab01") == 0 && sz == 5, "ByteArray lowercase hex + NUL");
    }

    /* ================= 5. P2P queue / notifications ================= */
    {
        void *puid = sr4_ident_from_steamid(SID_A, SR4_ID_PUID);
        void *epuid = sr4_ident_from_steamid(SID_A, SR4_ID_EPIC);
        unsigned char opts[0x40];
        uint32_t out = 0;
        unsigned char sockbuf[0x28];
        void *peer = NULL;
        unsigned char ch = 0, data[32];
        uint32_t written = 0;
        Sr4SteamEvent ev;

        CHECK(sh_EOS_P2P_GetNextReceivedPacketSize(0, 0, (sr4_u64)(uintptr_t)&out, 0,0,0,0,0) == 9 && out == 0, "empty queue -> rc 9, size 0");

        sr4_eos_steam_packet(SID_A, 3, "hello", 5);
        sr4_eos_steam_packet(SID_A, 5, "world", 5);
        sr4_eos_steam_packet(SID_A, 0, "x", 0x401); /* oversized: dropped */

        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 2);
        put32(opts, 0x10, 5);    /* RequestedChannel=5 */
        out = 0;
        CHECK(sh_EOS_P2P_GetNextReceivedPacketSize(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&out, 0,0,0,0,0) == 0 && out == 5, "channel 5 packet has size 5");

        /* ReceivePacket opts: MaxDataSizeBytes@0x10, RequestedChannel@0x14 */
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 2);
        put32(opts, 0x10, sizeof(data));
        put32(opts, 0x14, 5);
        memset(sockbuf, 0xAA, sizeof(sockbuf));
        memset(data, 0, sizeof(data));
        CHECK(sh_EOS_P2P_ReceivePacket(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&peer,
            (sr4_u64)(uintptr_t)sockbuf, (sr4_u64)(uintptr_t)&ch, (sr4_u64)(uintptr_t)data,
            (sr4_u64)(uintptr_t)&written, 0) == 0, "ReceivePacket channel 5 ok");
        CHECK(written == 5 && memcmp(data, "world", 5) == 0, "ReceivePacket payload world");
        CHECK(ch == 5, "ReceivePacket OutChannel=5");
        CHECK(peer == puid && sr4_ident_steamid(peer) == SID_A, "ReceivePacket OutPeerId is sender PUID");
        CHECK(get32(sockbuf, 0) == 1 && strcmp((const char *)sockbuf + 4, "CHAT") == 0, "ReceivePacket OutSocketId Api=1 CHAT@+4");

        memset(opts, 0, sizeof(opts));
        put32(opts, 0x10, sizeof(data));
        put32(opts, 0x14, 0); /* any channel -> skips channel 3? ch3 was queued before ch5 but ch5 already consumed; next is ch3 */
        written = 0; ch = 0; peer = NULL;
        CHECK(sh_EOS_P2P_ReceivePacket(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&peer,
            (sr4_u64)(uintptr_t)sockbuf, (sr4_u64)(uintptr_t)&ch, (sr4_u64)(uintptr_t)data,
            (sr4_u64)(uintptr_t)&written, 0) == 0, "ReceivePacket channel 3 ok");
        CHECK(written == 5 && memcmp(data, "hello", 5) == 0 && ch == 3, "ReceivePacket payload hello ch3");
        CHECK(sh_EOS_P2P_GetNextReceivedPacketSize(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&out, 0,0,0,0,0) == 9 && out == 0, "queue drained -> rc 9");

        /* Request notification */
        rec_reset();
        CHECK(sh_EOS_P2P_AddNotifyPeerConnectionRequest(0, 0, 0x2222, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) != 0, "AddNotifyPeerConnectionRequest returns id");
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_P2P_REQUEST;
        ev.u0 = SID_B;
        strcpy(ev.s0, "CHAT");
        sr4_eos_steam_event(&ev);
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x2222ULL, "P2P request cb fired");
        CHECK(get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)sr4_ident_from_steamid(SID_B, SR4_ID_PUID), "P2P request RemoteUserId@0x10");
        { void *sp = (void *)(uintptr_t)get64(g_ev_info[0], 0x18);
          CHECK(sp && get32(sp, 0) == 1 && strcmp((const char *)sp + 4, "CHAT") == 0, "P2P request SocketName*@0x18 valid"); }

        /* Closed notification + known peer cleanup */
        rec_reset();
        CHECK(sh_EOS_P2P_AddNotifyPeerConnectionClosed(0, 0, 0x3333, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) != 0, "AddNotifyPeerConnectionClosed returns id");
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_P2P_CONNECTED;
        ev.u0 = SID_A;
        sr4_eos_steam_event(&ev);
        CHECK(sr4_eos_p2p_known(SID_A) == 1, "P2P connected marks peer known");
        sr4_eos_steam_packet(SID_A, 0, "queued", 6);
        memset(&ev, 0, sizeof(ev));
        ev.type = SR4_SEV_P2P_CLOSED;
        ev.u0 = SID_A;
        ev.i0 = 1; ev.i1 = 4;
        sr4_eos_steam_event(&ev);
        CHECK(sr4_eos_p2p_known(SID_A) == 0, "P2P closed clears known peer");
        CHECK(sh_EOS_P2P_GetNextReceivedPacketSize(0, 0, (sr4_u64)(uintptr_t)&out, 0,0,0,0,0) == 9 && out == 0, "P2P closed purges peer queue");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x3333ULL, "P2P closed cb fired");
        CHECK(get64(g_ev_info[0], 0x18) == (uint64_t)(uintptr_t)sr4_ident_from_steamid(SID_A, SR4_ID_PUID), "P2P closed RemoteUserId@0x18");
        { void *sp = (void *)(uintptr_t)get64(g_ev_info[0], 0x20);
          CHECK(sp && get32(sp, 0) == 1 && strcmp((const char *)sp + 4, "CHAT") == 0, "P2P closed SocketId*@0x20 CHAT"); }

        /* SendPacket option parsing */
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 2);
        put64(opts, 8, (uint64_t)(uintptr_t)puid);
        put64(opts, 0x10, (uint64_t)(uintptr_t)sr4_ident_from_steamid(SID_B, SR4_ID_PUID));
        put64(opts, 0x18, (uint64_t)(uintptr_t)sockbuf);
        put32(opts, 0x20, 0);
        put32(opts, 0x24, 4);
        put64(opts, 0x28, (uint64_t)(uintptr_t)"ping");
        strcpy((char *)sockbuf + 4, "CHAT");
        put32(sockbuf, 0, 1);
        CHECK(sh_EOS_P2P_SendPacket(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == 0, "SendPacket valid returns 0");
        put64(opts, 0x10, (uint64_t)(uintptr_t)epuid); /* EpicId is not a PUID */
        CHECK(sh_EOS_P2P_SendPacket(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == 14, "SendPacket rejects non-PUID remote");
    }

    /* ================= 6. presence ================= */
    {
        unsigned char opts[0x30];
        void *mod = NULL;
        unsigned char dataopts[0x18], setrec[0x18], setpres[0x20];
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        CHECK(sh_EOS_Presence_CreatePresenceModification(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&mod, 0,0,0,0,0) == 0 && mod != NULL, "CreatePresenceModification ok");
        memset(setrec, 0, sizeof(setrec));
        put32(setrec, 0, 1);
        put64(setrec, 8, (uint64_t)(uintptr_t)"joinable");
        put64(setrec, 0x10, (uint64_t)(uintptr_t)"1");
        memset(dataopts, 0, sizeof(dataopts));
        put32(dataopts, 0, 1);
        put32(dataopts, 4, 1);
        put64(dataopts, 8, (uint64_t)(uintptr_t)&setrec); /* single 0x18 record */
        CHECK(sh_EOS_PresenceModification_SetData((sr4_u64)(uintptr_t)mod, (sr4_u64)(uintptr_t)dataopts, 0,0,0,0,0,0) == 0, "PresenceModification_SetData joinable=1");
        rec_reset();
        memset(setpres, 0, sizeof(setpres));
        put32(setpres, 0, 1);
        put64(setpres, 8, 0);
        put64(setpres, 0x10, (uint64_t)(uintptr_t)mod);
        CHECK(sh_EOS_Presence_SetPresence(0, (sr4_u64)(uintptr_t)setpres, 0xBEEF, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "SetPresence accepted");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0xBEEFULL, "SetPresence cb rc 0 + ClientData");
        CHECK(sh_EOS_PresenceModification_Release((sr4_u64)(uintptr_t)mod, 0,0,0,0,0,0,0) == 0, "PresenceModification_Release ok");
        CHECK(sh_EOS_PresenceModification_SetData((sr4_u64)(uintptr_t)mod, (sr4_u64)(uintptr_t)dataopts, 0,0,0,0,0,0) == 14, "Released modification rejected");
    }

    /* ================= 7. sessions / unknown UI event ================= */
    {
        unsigned char opts[0x10];
        void *det = (void *)(uintptr_t)0x1;
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put64(opts, 8, 0x12345678ULL);
        CHECK(sh_EOS_Sessions_CopySessionHandleByUiEventId(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&det, 0,0,0,0,0) == 9 && det == NULL, "unknown UiEventId -> ENOTFOUND, out NULL");
    }

    /* ================= 8. sessions: modification / update / errors ================= */
    {
        void *puid = sr4_ident_from_steamid(SID_A, SR4_ID_PUID);
        unsigned char opts[0x40], aopts[0x10], attr[0x20];
        void *mod = NULL, *det = (void *)(uintptr_t)0x1;
        unsigned char upopts[0x20];

        /* CreateSessionModification: Api@0, SessionName@8, Bucket@0x10,
         * MaxPlayers@0x18, bPresenceEnabled@0x1c, LocalUserId@0x20 */
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put64(opts, 8, (uint64_t)(uintptr_t)"LocalEpicSession");
        put64(opts, 0x10, (uint64_t)(uintptr_t)"bucket");
        put32(opts, 0x18, 4);
        put32(opts, 0x1c, 1);
        put64(opts, 0x20, (uint64_t)(uintptr_t)puid);
        CHECK(sh_EOS_Sessions_CreateSessionModification(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&mod, 0,0,0,0,0) == 0 && mod != NULL, "CreateSessionModification rc 0 + handle");
        CHECK(sh_EOS_Sessions_CreateSessionModification(0, (sr4_u64)(uintptr_t)opts, 0, 0,0,0,0,0) == 14, "CreateSessionModification NULL out -> 14");

        /* AddAttribute: opts{Api, Attribute*} + record{key@8,value@0x10,type@0x18} */
        memset(attr, 0, sizeof(attr));
        put64(attr, 8, (uint64_t)(uintptr_t)"GAME_MODE");
        put64(attr, 0x10, (uint64_t)(uintptr_t)"CAMPAIGN");
        put32(attr, 0x18, 3);
        memset(aopts, 0, sizeof(aopts));
        put32(aopts, 0, 1);
        put64(aopts, 8, (uint64_t)(uintptr_t)attr);
        CHECK(sh_EOS_SessionModification_AddAttribute((sr4_u64)(uintptr_t)mod, (sr4_u64)(uintptr_t)aopts, 0,0,0,0,0,0) == 0, "SessionModification_AddAttribute rc 0");
        CHECK(sh_EOS_SessionModification_AddAttribute(0, (sr4_u64)(uintptr_t)aopts, 0,0,0,0,0,0) == 14, "AddAttribute bad handle -> 14");

        /* UpdateSession with NULL mod handle: callback must be queued, not inline */
        rec_reset();
        memset(upopts, 0, sizeof(upopts));
        put32(upopts, 0, 1);
        /* UpdateSession options (SDK 1.x): Api@0, SessionModificationHandle@8 */
        put64(upopts, 8, 0);
        put64(upopts, 0x10, 0);
        CHECK(sh_EOS_Sessions_UpdateSession(0, (sr4_u64)(uintptr_t)upopts, 0xABCD, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "UpdateSession bad mod accepted (async)");
        CHECK(g_ev_n == 0, "UpdateSession completion queued, not inline");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 14 && g_ev_cd[0] == 0xABCDULL, "UpdateSession bad mod -> rc 14 + ClientData");
        CHECK(strcmp((const char *)(uintptr_t)get64(g_ev_info[0], 0x10), "LocalEpicSession") == 0, "UpdateSession cb session name@0x10");
        rec_reset();
        CHECK(sh_EOS_Sessions_UpdateSession(0, 0, 0x1, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "UpdateSession NULL opts accepted");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 14, "UpdateSession NULL opts -> rc 14");

        /* JoinSession with bad details handle -> queued rc 14 */
        rec_reset();
        memset(upopts, 0, sizeof(upopts));
        put32(upopts, 0, 1);
        put64(upopts, 0x10, 0);
        CHECK(sh_EOS_Sessions_JoinSession(0, (sr4_u64)(uintptr_t)upopts, 0x77, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "JoinSession bad details accepted (async)");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 14 && g_ev_cd[0] == 0x77ULL, "JoinSession bad details -> rc 14");

        /* SessionDetails invalid handle / empty details */
        CHECK(sh_EOS_SessionDetails_CopyInfo(0, 0, (sr4_u64)(uintptr_t)&det, 0,0,0,0,0) == 14 && det == NULL, "CopyInfo invalid handle -> 14, out NULL");
        CHECK(sh_EOS_SessionDetails_GetSessionAttributeCount(0, 0, 0,0,0,0,0,0) == 0, "GetSessionAttributeCount invalid handle -> 0");
        CHECK(sh_EOS_Sessions_CopySessionHandleByUiEventId(0, (sr4_u64)(uintptr_t)upopts, (sr4_u64)(uintptr_t)&det, 0,0,0,0,0) == 9, "CopySessionHandleByUiEventId unknown -> 9");
        CHECK(sh_EOS_SessionModification_Release((sr4_u64)(uintptr_t)mod, 0,0,0,0,0,0,0) == 0, "SessionModification_Release rc 0");
        CHECK(sh_EOS_SessionModification_AddAttribute((sr4_u64)(uintptr_t)mod, (sr4_u64)(uintptr_t)aopts, 0,0,0,0,0,0) == 14, "released SessionModification rejected");
    }

    /* ================= 9. social: friends / userinfo ================= */
    {
        unsigned char qopts[0x10], uopts[0x20];
        void *local_epic;
        sr4_steam_test_set_local(SID_A); /* READY with SID_A as local user */
        local_epic = sr4_ident_local_epic();
        void *opaque_epic = (void *)(uintptr_t)sh_EOS_EpicAccountId_FromString((sr4_u64)(uintptr_t)"opaque-epic-1", 0,0,0,0,0,0,0);
        void *ui = NULL;
        const char *name;

        rec_reset();
        memset(qopts, 0, sizeof(qopts));
        put32(qopts, 0, 1);
        put64(qopts, 8, 0);
        CHECK(sh_EOS_Friends_QueryFriends(0, (sr4_u64)(uintptr_t)qopts, 0x2468, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "QueryFriends accepted");
        CHECK(g_ev_n == 0, "QueryFriends completion queued");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x2468ULL, "QueryFriends rc 0 + ClientData");
        CHECK(local_epic != NULL && get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)local_epic, "QueryFriends LocalUserId@0x10 = local EpicId");

        /* Self CopyUserInfo always succeeds; without Steam callbacks the fallback name is "Player". */
        CHECK(local_epic != NULL, "local EpicId known after READY event");
        memset(uopts, 0, sizeof(uopts));
        put32(uopts, 0, 3);
        put64(uopts, 8, (uint64_t)(uintptr_t)local_epic);
        put64(uopts, 0x10, (uint64_t)(uintptr_t)local_epic);
        CHECK(sh_EOS_UserInfo_CopyUserInfo(0, (sr4_u64)(uintptr_t)uopts, (sr4_u64)(uintptr_t)&ui, 0,0,0,0,0) == 0 && ui != NULL, "CopyUserInfo self rc 0");
        name = ui ? (const char *)(uintptr_t)get64(ui, 0x18) : NULL;
        CHECK(name && strcmp(name, "Player") == 0, "CopyUserInfo self fallback name Player");

        /* Non-self opaque EpicId succeeds through generic display name. */
        ui = NULL;
        put64(uopts, 8, (uint64_t)(uintptr_t)local_epic);
        put64(uopts, 0x10, (uint64_t)(uintptr_t)opaque_epic);
        CHECK(sh_EOS_UserInfo_CopyUserInfo(0, (sr4_u64)(uintptr_t)uopts, (sr4_u64)(uintptr_t)&ui, 0,0,0,0,0) == 0 && ui != NULL, "CopyUserInfo opaque target rc 0");
        name = ui ? (const char *)(uintptr_t)get64(ui, 0x18) : NULL;
        CHECK(name && strcmp(name, "Player") == 0, "CopyUserInfo opaque target name Player");

        /* Unknown SteamID-derived user has no cached name -> 14. */
        ui = NULL;
        put64(uopts, 0x10, (uint64_t)(uintptr_t)sr4_ident_from_steamid(SID_B, SR4_ID_EPIC));
        CHECK(sh_EOS_UserInfo_CopyUserInfo(0, (sr4_u64)(uintptr_t)uopts, (sr4_u64)(uintptr_t)&ui, 0,0,0,0,0) == 14 && ui == NULL, "CopyUserInfo unknown friend -> 14");
    }

    /* ================= 10. auth / connect basics (Steam READY with SID_A) ================= */
    {
        void *lu = sr4_ident_local_epic();
        void *lp = sr4_ident_local_puid();
        unsigned char opts[0x40];
        void *tok = (void *)(uintptr_t)1;
        char sidstr[32];
        const char *ids[2];
        uint64_t npuid = (uint64_t)(uintptr_t)sr4_ident_from_steamid(SID_A, SR4_ID_PUID);
        uint64_t arrp;

        snprintf(sidstr, sizeof(sidstr), "%llu", (unsigned long long)SID_A);
        CHECK(sh_EOS_Auth_GetLoggedInAccountsCount(0, 0,0,0,0,0,0,0) == 1, "Auth logged-in count 1 when READY");
        CHECK(sh_EOS_Auth_GetLoggedInAccountByIndex(0, 0, 0,0,0,0,0,0) == (sr4_u64)(uintptr_t)lu, "Auth account[0] = local EpicId");
        CHECK(sh_EOS_Auth_GetLoggedInAccountByIndex(0, 1, 0,0,0,0,0,0) == 0, "Auth account[1] = 0");

        /* CopyUserAuthToken: opts{Api=1, LocalUserId@8}; out ptr in a4. Never log the token. */
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put64(opts, 8, (uint64_t)(uintptr_t)lu);
        CHECK(sh_EOS_Auth_CopyUserAuthToken(0, (sr4_u64)(uintptr_t)opts, 0, (sr4_u64)(uintptr_t)&tok, 0,0,0,0) == 0 && tok != NULL, "CopyUserAuthToken rc 0 + token");
        CHECK(tok && get64(tok, 0x20) != 0 && strncmp((const char *)(uintptr_t)get64(tok, 0x20), "steam-ticket-", 13) == 0, "Token.Token @+0x20 is steam-ticket string");
        tok = (void *)(uintptr_t)1;
        put64(opts, 8, 0);
        CHECK(sh_EOS_Auth_CopyUserAuthToken(0, (sr4_u64)(uintptr_t)opts, 0, (sr4_u64)(uintptr_t)&tok, 0,0,0,0) == 14 && tok == NULL, "CopyUserAuthToken invalid local -> 14, out NULL");

        /* Auth_Login: pending until core service, then completion {rc, cd, LocalUserId@0x10, ContinuanceToken@0x20, AccountId@0x30} */
        rec_reset();
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 2);
        CHECK(sh_EOS_Auth_Login(0, (sr4_u64)(uintptr_t)opts, 0x55, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0 && g_ev_n == 0, "Auth_Login accepted, not inline");
        sr4_eos_core_service((uint32_t)GetTickCount());
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x55ULL, "Auth_Login completed rc 0 by core service");
        CHECK(get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)lu && get64(g_ev_info[0], 0x30) == (uint64_t)(uintptr_t)lu, "Auth_Login LocalUserId@0x10 + AccountId@0x30 = local EpicId");

        /* Connect_Login completion: PUID@0x10, ContinuanceToken@0x18 = 0 */
        rec_reset();
        CHECK(sh_EOS_Connect_Login(0, (sr4_u64)(uintptr_t)opts, 0x66, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0 && g_ev_n == 0, "Connect_Login accepted, not inline");
        sr4_eos_core_service((uint32_t)GetTickCount());
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x66ULL, "Connect_Login completed rc 0");
        CHECK(get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)lp && get64(g_ev_info[0], 0x18) == 0, "Connect_Login PUID@0x10 = local PUID, token@0x18 = 0");

        /* Connect_CreateUser completion: PUID@0x10 (size 0x18) */
        rec_reset();
        CHECK(sh_EOS_Connect_CreateUser(0, (sr4_u64)(uintptr_t)opts, 0x67, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "Connect_CreateUser accepted");
        sr4_eos_core_service((uint32_t)GetTickCount());
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x67ULL && get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)lp, "Connect_CreateUser cb rc 0 + PUID@0x10");

        /* Sync external account mapping: type 1 decimal SteamID64 -> derived PUID */
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put64(opts, 8, (uint64_t)(uintptr_t)lp);
        put32(opts, 0x10, 1);
        put64(opts, 0x18, (uint64_t)(uintptr_t)sidstr);
        CHECK(sh_EOS_Connect_GetExternalAccountMapping(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == npuid, "GetExternalAccountMapping type 1 -> derived PUID");
        put64(opts, 0x18, (uint64_t)(uintptr_t)"not-a-steamid");
        CHECK(sh_EOS_Connect_GetExternalAccountMapping(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == 0, "GetExternalAccountMapping bad string -> 0");
        put32(opts, 0x10, 0);
        put64(opts, 0x18, (uint64_t)(uintptr_t)sr4_ident_str(sr4_ident_from_steamid(SID_A, SR4_ID_EPIC)));
        CHECK(sh_EOS_Connect_GetExternalAccountMapping(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == npuid, "GetExternalAccountMapping type 0 derived EpicId -> PUID");

        /* Async QueryExternalAccountMappings: results array ptr @0x10, count @0x18, queued */
        rec_reset();
        ids[0] = sidstr;
        ids[1] = "garbage";
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put64(opts, 8, (uint64_t)(uintptr_t)lp);
        put32(opts, 0x10, 1);
        put64(opts, 0x18, (uint64_t)(uintptr_t)ids);
        put32(opts, 0x20, 2);
        CHECK(sh_EOS_Connect_QueryExternalAccountMappings(0, (sr4_u64)(uintptr_t)opts, 0x88, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0 && g_ev_n == 0, "QueryExternalAccountMappings accepted, queued");
        sr4_cb_drain();
        arrp = get64(g_ev_info[0], 0x10);
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x88ULL, "QueryExternalAccountMappings cb rc 0");
        CHECK(get32(g_ev_info[0], 0x18) == 2 && arrp != 0 && get64((const void *)(uintptr_t)arrp, 0) == npuid && get64((const void *)(uintptr_t)arrp, 8) == 0, "QueryExternalAccountMappings array: [derived PUID, NULL]");
    }

    /* ================= 11. presence / friends empty snapshot ================= */
    {
        void *lu = sr4_ident_local_epic();
        void *other = sr4_ident_from_steamid(SID_C, SR4_ID_EPIC);
        unsigned char opts[0x28], qopts[0x10];
        void *info = NULL;
        const unsigned char *rec;

        memset(qopts, 0, sizeof(qopts));
        put32(qopts, 0, 1);
        put64(qopts, 8, (uint64_t)(uintptr_t)lu);
        CHECK(sh_EOS_Friends_GetFriendsCount(0, (sr4_u64)(uintptr_t)qopts, 0,0,0,0,0,0) == 0, "Friends_GetFriendsCount empty snapshot = 0");
        put64(qopts, 0x10, 0);
        CHECK(sh_EOS_Friends_GetFriendAtIndex(0, (sr4_u64)(uintptr_t)qopts, 0,0,0,0,0,0) == 0, "Friends_GetFriendAtIndex(0) with no friends = 0");
        put64(qopts, 0x10, 0);
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put64(opts, 8, (uint64_t)(uintptr_t)lu);
        put64(opts, 0x10, (uint64_t)(uintptr_t)other);
        CHECK(sh_EOS_Friends_GetStatus(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == 0, "Friends_GetStatus non-friend = 0");

        /* Self presence: joinable=1 was applied in section 6 */
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 3);
        put64(opts, 8, (uint64_t)(uintptr_t)lu);
        put64(opts, 0x10, (uint64_t)(uintptr_t)lu);
        CHECK(sh_EOS_Presence_HasPresence(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == 1, "HasPresence self = 1");
        CHECK(sh_EOS_Presence_CopyPresence(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&info, 0,0,0,0,0) == 0 && info != NULL, "CopyPresence self rc 0 + info");
        if (info) {
            CHECK(get32(info, 4) != 0, "Presence Status@4 nonzero");
            CHECK(get64(info, 8) == (uint64_t)(uintptr_t)lu, "Presence UserId@8 = target EpicId");
            CHECK(get64(info, 0x10) != 0 && strcmp((const char *)(uintptr_t)get64(info, 0x10), SR4_EOS_PRODUCT_ID) == 0, "Presence ProductId@0x10 = SR4 product id");
            CHECK(get32(info, 0x30) == 1 && get64(info, 0x38) != 0, "Presence RecordsCount@0x30 = 1 + records ptr@0x38");
            rec = (const unsigned char *)(uintptr_t)get64(info, 0x38);
            CHECK(rec && get64(rec, 8) != 0 && strcmp((const char *)(uintptr_t)get64(rec, 8), "joinable") == 0 &&
                  get64(rec, 0x10) != 0 && strcmp((const char *)(uintptr_t)get64(rec, 0x10), "1") == 0, "Presence record {key@8=joinable, value@0x10=1}");
        }
        put64(opts, 0x10, (uint64_t)(uintptr_t)other);
        CHECK(sh_EOS_Presence_HasPresence(0, (sr4_u64)(uintptr_t)opts, 0,0,0,0,0,0) == 0, "HasPresence non-friend = 0");
        info = (void *)(uintptr_t)1;
        CHECK(sh_EOS_Presence_CopyPresence(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&info, 0,0,0,0,0) == 14 && info == NULL, "CopyPresence non-friend -> 14, out NULL");

        /* Clear self joinable via DeleteData (record stride 0x10: key@8) */
        {
            unsigned char delrec[0x10], dopts[0x10], setpres[0x18];
            void *mod = NULL;
            memset(opts, 0, sizeof(opts));
            put32(opts, 0, 1);
            put64(opts, 8, (uint64_t)(uintptr_t)lu);
            CHECK(sh_EOS_Presence_CreatePresenceModification(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&mod, 0,0,0,0,0) == 0 && mod != NULL, "CreatePresenceModification rc 0");
            memset(delrec, 0, sizeof(delrec));
            put32(delrec, 0, 1);
            put64(delrec, 8, (uint64_t)(uintptr_t)"joinable");
            memset(dopts, 0, sizeof(dopts));
            put32(dopts, 0, 1);
            put32(dopts, 4, 1);
            put64(dopts, 8, (uint64_t)(uintptr_t)delrec);
            CHECK(sh_EOS_PresenceModification_DeleteData((sr4_u64)(uintptr_t)mod, (sr4_u64)(uintptr_t)dopts, 0,0,0,0,0,0) == 0, "DeleteData joinable rc 0");
            rec_reset();
            memset(setpres, 0, sizeof(setpres));
            put32(setpres, 0, 1);
            put64(setpres, 8, (uint64_t)(uintptr_t)lu);
            put64(setpres, 0x10, (uint64_t)(uintptr_t)mod);
            CHECK(sh_EOS_Presence_SetPresence(0, (sr4_u64)(uintptr_t)setpres, 0x99, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "SetPresence (clear joinable) accepted");
            sr4_cb_drain();
            CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)lu, "SetPresence cb rc 0 + LocalUserId@0x10");
            put64(opts, 0x10, (uint64_t)(uintptr_t)lu);
            info = NULL;
            CHECK(sh_EOS_Presence_CopyPresence(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&info, 0,0,0,0,0) == 0 && info && get32(info, 0x30) == 0 && get64(info, 0x38) == 0, "Presence after DeleteData: 0 records, NULL records ptr");
            CHECK(sh_EOS_PresenceModification_DeleteData(0, (sr4_u64)(uintptr_t)dopts, 0,0,0,0,0,0) == 14, "DeleteData invalid modification -> 14");
        }
    }

    /* ================= 12. session search basics ================= */
    {
        unsigned char opts[0x18], popts[0x18], aopts[0x10], attr[0x20];
        void *search = NULL, *det = (void *)(uintptr_t)1;
        uint32_t cnt = 0xFFFFFFFFu;
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put32(opts, 8, 0x14);
        CHECK(sh_EOS_Sessions_CreateSessionSearch(0, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&search, 0,0,0,0,0) == 0 && search != NULL, "CreateSessionSearch rc 0 + handle");
        CHECK(sh_EOS_Sessions_CreateSessionSearch(0, (sr4_u64)(uintptr_t)opts, 0, 0,0,0,0,0) == 14, "CreateSessionSearch NULL out -> 14");
        memset(attr, 0, sizeof(attr));
        put64(attr, 8, (uint64_t)(uintptr_t)"GAME_MODE");
        put64(attr, 0x10, (uint64_t)(uintptr_t)"CAMPAIGN");
        put32(attr, 0x18, 3);
        memset(aopts, 0, sizeof(aopts));
        put32(aopts, 0, 1);
        put64(aopts, 8, (uint64_t)(uintptr_t)attr);
        memset(popts, 0, sizeof(popts));
        put32(popts, 0, 1);
        put64(popts, 8, (uint64_t)(uintptr_t)attr);
        put32(popts, 0x10, 0);
        CHECK(sh_EOS_SessionSearch_SetParameter((sr4_u64)(uintptr_t)search, (sr4_u64)(uintptr_t)popts, 0,0,0,0,0,0) == 0, "SessionSearch_SetParameter rc 0");
        CHECK(sh_EOS_SessionSearch_SetParameter(0, (sr4_u64)(uintptr_t)popts, 0,0,0,0,0,0) == 14, "SetParameter invalid search -> 14");
        CHECK(sh_EOS_SessionSearch_GetSearchResultCount((sr4_u64)(uintptr_t)search, 0, (sr4_u64)(uintptr_t)&cnt, 0,0,0,0,0) == 0 && cnt == 0, "GetSearchResultCount empty = 0");
        memset(opts, 0, sizeof(opts));
        put32(opts, 0, 1);
        put32(opts, 4, 0);
        CHECK(sh_EOS_SessionSearch_CopySearchResultByIndex((sr4_u64)(uintptr_t)search, (sr4_u64)(uintptr_t)opts, (sr4_u64)(uintptr_t)&det, 0,0,0,0,0) == 14 && det == NULL, "CopySearchResultByIndex(0) empty -> 14, out NULL");
        /* Find with valid search: queued op (no Steam tick here), completion is NOT queued inline */
        rec_reset();
        CHECK(sh_EOS_SessionSearch_Find((sr4_u64)(uintptr_t)search, 0, 0xAA, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0 && g_ev_n == 0, "SessionSearch_Find accepted, completion async");
        CHECK(sh_EOS_SessionSearch_Release((sr4_u64)(uintptr_t)search, 0,0,0,0,0,0,0) == 0, "SessionSearch_Release rc 0");
        CHECK(sh_EOS_SessionSearch_GetSearchResultCount((sr4_u64)(uintptr_t)search, 0, (sr4_u64)(uintptr_t)&cnt, 0,0,0,0,0) == 14, "released search rejected -> 14");
    }

    /* ================= 14. callback layouts + ring tail zeroing ================= */
    {
        unsigned char seed[0x38], opts[0x10];
        void *epic = NULL, *puid = NULL;
        int i;

        /* ring tail: fill all 512 slots with a 0x38-byte pattern, drain, then push a
           short 0x10 callback into the same slot and check the tail is zeroed. */
        memset(seed, 0xAB, sizeof(seed));
        put32(seed, 0, 0); put64(seed, 8, 0x1111ULL);
        {
            int seed_ok = 1;
            for (i = 0; i < 512; i++) if (sr4_cb_push(rec_cb, seed, 0x38) != 1) seed_ok = 0;
            CHECK(seed_ok, "seed all 512 callback ring slots");
        }
        sr4_cb_drain();
        rec_reset();
        memset(seed, 0, 0x10); put32(seed, 0, 0); put64(seed, 8, 0x2222ULL);
        CHECK(sr4_cb_push(rec_cb, seed, 0x10) == 1 && sr4_cb_test_head_size() == 0x10, "short push size 0x10");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && get64(g_ev_info[0], 0x10) == 0 && get64(g_ev_info[0], 0x18) == 0 &&
              get32(g_ev_info[0], 0x30) == 0, "sr4_cb_push zeroes bytes [size..112): no stale tail");

        sr4_ident_local_ids(&epic, &puid);
        CHECK(epic != NULL && puid != NULL, "local ids available (READY hook from section 10)");
        memset(opts, 0, sizeof(opts));

        /* Auth_Logout: 0x18 bytes, ClientData@8, LocalUserId@0x10 = local EpicAccountId */
        rec_reset();
        CHECK(sh_EOS_Auth_Logout(0, (sr4_u64)(uintptr_t)opts, 0x77, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "Auth_Logout accepted");
        CHECK(sr4_cb_test_head_size() == 0x18, "Auth_Logout pushes 0x18 bytes");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x77ULL &&
              get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)epic, "Auth_Logout LocalUserId@0x10 = local EpicId");

        /* Connect_UnlinkAccount: 0x18 bytes, ClientData@8, LocalUserId@0x10 = local PUID */
        rec_reset();
        CHECK(sh_EOS_Connect_UnlinkAccount(0, (sr4_u64)(uintptr_t)opts, 0x88, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "UnlinkAccount accepted");
        CHECK(sr4_cb_test_head_size() == 0x18, "UnlinkAccount pushes 0x18 bytes");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x88ULL &&
              get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)puid, "UnlinkAccount LocalUserId@0x10 = local PUID");

        /* Auth_DeletePersistentAuth stays 0x10, tail zeroed */
        rec_reset();
        CHECK(sh_EOS_Auth_DeletePersistentAuth(0, (sr4_u64)(uintptr_t)opts, 0x99, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0, "DeletePersistentAuth accepted");
        CHECK(sr4_cb_test_head_size() == 0x10, "DeletePersistentAuth pushes 0x10 bytes");
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0x99ULL &&
              get64(g_ev_info[0], 0x10) == 0 && get64(g_ev_info[0], 0x18) == 0, "DeletePersistentAuth 0x10 layout, tail zero");

        /* Connect_LinkAccount stays 0x18 via pending completion (PUID@0x10) */
        rec_reset();
        CHECK(sh_EOS_Connect_LinkAccount(0, (sr4_u64)(uintptr_t)opts, 0xAA, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0 &&
              g_ev_n == 0, "LinkAccount queued");
        sr4_eos_core_service((uint32_t)GetTickCount());
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0xAAULL &&
              get64(g_ev_info[0], 0x10) == (uint64_t)(uintptr_t)puid, "LinkAccount 0x18 layout, PUID@0x10");
    }

    /* ================= 15. Shutdown / Release / Platform_Create lifecycle ================= */
    {
        unsigned char opts[0x18], nopts[0x10];
        void *det_out = NULL;

        memset(opts, 0, sizeof(opts)); put32(opts, 0, 2);
        memset(nopts, 0, sizeof(nopts)); put32(nopts, 0, 1); put64(nopts, 8, 0x55AAULL);

        /* Arm session state on the current (READY, faked) instance */
        CHECK(sr4_steam_state() == SR4_STEAM_READY && sr4_steam_test_teardown_latched() == 0, "pre-Shutdown: READY, not latched");
        CHECK(sh_EOS_Sessions_AddNotifySessionInviteReceived(0, (sr4_u64)(uintptr_t)nopts, 0x11, 0x22, 0,0,0,0) != 0, "register invite-received notification");
        CHECK(sr4_eos_sessions_test_notify_registered() == 1, "sessions notification registered");

        /* (a) Shutdown without Release must tear down every module and drop Steam READY */
        sh_EOS_Shutdown(0,0,0,0,0,0,0,0);
        CHECK(sr4_steam_test_teardown_latched() == 1, "Shutdown latches steam teardown");
        CHECK(sr4_steam_state() == SR4_STEAM_UNINIT && sr4_steam_local_id() == 0, "Shutdown drops stale READY + local id");
        CHECK(sr4_eos_sessions_test_notify_registered() == 0, "Shutdown clears sessions notifications");
        CHECK(sr4_eos_sessions_test_used_details() == 0, "Shutdown clears cached details handles");
        CHECK(sh_EOS_Sessions_CopySessionHandleByUiEventId(0, (sr4_u64)(uintptr_t)nopts, (sr4_u64)(uintptr_t)&det_out, 0,0,0,0,0) == 9 && det_out == NULL,
              "UiEventId lookup empty after Shutdown");

        /* (b) Platform_Create after Shutdown re-arms the Steam layer; no zombie rc-0 completion */
        CHECK(sh_EOS_Platform_Create(0,0,0,0,0,0,0,0) != 0, "Platform_Create after Shutdown");
        CHECK(sr4_steam_test_teardown_latched() == 0, "Platform_Create clears the teardown latch");
        CHECK(sr4_eos_sessions_test_notify_registered() == 0, "re-created platform has no stale notification registration");
        rec_reset();
        CHECK(sh_EOS_Auth_Login(0, (sr4_u64)(uintptr_t)opts, 0xAB, (sr4_u64)(uintptr_t)rec_cb, 0,0,0,0) == 0 && g_ev_n == 0, "Auth_Login queued after re-create");
        sr4_eos_core_service((uint32_t)GetTickCount());
        sr4_cb_drain();
        CHECK(g_ev_n == 0, "no rc-0 completion against torn-down Steam state (zombie READY)");

        /* (c) A new Steam READY on the new platform completes the pending op */
        sr4_steam_test_set_local(SID_A);
        sr4_eos_core_service((uint32_t)GetTickCount());
        sr4_cb_drain();
        CHECK(g_ev_n == 1 && g_ev_rc[0] == 0 && g_ev_cd[0] == 0xABULL, "new platform READY completes pending op rc 0");

        /* (d) Release -> Create round trip behaves identically */
        sh_EOS_Platform_Release(0,0,0,0,0,0,0,0);
        CHECK(sr4_steam_test_teardown_latched() == 1 && sr4_steam_state() == SR4_STEAM_UNINIT, "Release tears down + unlatches state");
        CHECK(sh_EOS_Platform_Create(0,0,0,0,0,0,0,0) != 0 && sr4_steam_test_teardown_latched() == 0, "Platform_Create after Release re-arms");
        /* the re-created platform re-opened the callback queue (section 13 closes it afterwards) */
        CHECK(sr4_cb_push(rec_cb, nopts, 0x10) == 1, "callback queue open on re-created platform");
        sr4_cb_drain();
    }

    /* ================= 13. closed queue ================= */
    {
        unsigned char b[0x10];
        memset(b, 0, sizeof(b));
        sr4_cb_clear();
        CHECK(sr4_cb_push(rec_cb, b, 0x10) == 0, "push after clear is rejected");
        rec_reset();
        sr4_cb_drain();
        CHECK(g_ev_n == 0, "no callback after clear");
    }

    sr4_log_close();
    printf("RESULT: %s (%d ok, %d failed)\n", g_fail ? "FAILURES" : "ALL OK", g_ok, g_fail);
    return g_fail ? 1 : 0;
}
