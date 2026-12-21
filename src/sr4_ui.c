/*
 * sr4_ui.c - runtime Lua UI layer for the combined Steam/EOS online fix.
 *
 * What this file does (all in memory, build-locked to sr_hv.exe 10919019):
 *
 * 1. Detours luaL_loadbuffer (RVA 0xD04110) with a 5-byte rel32 jmp (14-byte
 *    absolute jmp fallback if the DLL is ever mapped >2 GiB away). The detour
 *    re-implements the original 36-byte wrapper (lua_load 0xD02200 + LoadS
 *    reader 0xD03240) and, when the chunkname basename matches one of the
 *    eight embedded interface scripts (case-insensitive, optional ".lua"
 *    suffix, path prefixes ignored), feeds Lua the patched source from
 *    sr4_ui_lua_data.c while preserving the original chunkname pointer. The
 *    chunkname is what _PrepareForDynamicGlobals()/_DynamicGlobalsLoadComplete()
 *    key on, so globals still land in the real per-script dynamic table.
 *
 * 2. Registers the native sr4fix_* bridge functions in the chunk's Lua state
 *    (raw into the globals table via lua_rawset 0xD028A0 - lua_setfield would
 *    trigger the engine's __newindex metatable and put the closures into a
 *    dynamic table that gets unloaded with the screen). Patching is done on
 *    every load so the bridge survives Lua-state recreation and screen
 *    reloads.
 *
 * 3. In STEAM mode, patches the one immediate of game_is_pc_epicstore
 *    (RVA 0x4F0830, byte at +0xF: mov edx,1 -> mov edx,0) so the function
 *    pushes boolean false and returns 1 result. PASSTHROUGH mode leaves the
 *    function untouched (real EOS / Epic UI paths stay active).
 *
 * Bridge API (see tools/lua_ui/patch_lua.py HELPER_BLOCK for the Lua side):
 *   sr4fix_is_steam_mode()        -> boolean (final backend == STEAM shim)
 *   sr4fix_steam_available()      -> boolean (Steam client API initialized)
 *   sr4fix_steam_friend_count()   -> number  (immediate friends, 0 if n/a)
 *   sr4fix_steam_friend(i)        -> name, tag_decimal, online, playing,
 *                                    joinable, has_connect   (0 results when
 *                                    i is out of range / Steam unavailable)
 *   sr4fix_steam_invite(tag)      -> boolean (InviteUserToGame with
 *                                    "-connect-lobby=0<local PUID>")
 *   sr4fix_steam_can_join(tag)    -> boolean (friend's rich presence still
 *                                    yields a joinable PUID)
 *   sr4fix_steam_join(tag)        -> boolean (reads the friend's "connect"
 *                                    rich presence and issues the native
 *                                    pending-join 0x999AE0(0, hostPuid, flag),
 *                                    mirroring the game's own Steam 337
 *                                    GameRichPresenceJoinRequested handler)
 *   sr4fix_open_steam_overlay()   -> boolean (Steam friends overlay)
 *   sr4fix_open_epic_overlay()    -> boolean (EOS_UI_ShowFriends, EOS mode only)
 *   sr4fix_cfg_get(key)           -> string value or nothing (known ini key)
 *   sr4fix_cfg_set(key, value)    -> boolean (update + save sr4fix.ini)
 *   sr4fix_label(name[, suffix])  -> VINT compact-wide blob string: widens
 *                                    UTF-8 / decodes existing 0x81 blobs,
 *                                    repairs UTF-8-bytes-widened mojibake,
 *                                    optionally appends an ASCII suffix (e.g.
 *                                    " (Steam)"), then re-encodes. Used for
 *                                    friend-row labels so Cyrillic names
 *                                    render as real UTF-16 instead of the
 *                                    game's "C"-locale 1:1 widening.
 *
 * The tag is returned as a decimal *string*: SteamID64 values exceed 2^53 and
 * would lose precision as a Lua double.
 *
 * EOS ProductUserId parsing/conversion goes through the main exe's EOS IAT
 * slots (cached at install time): in STEAM mode those slots are our shim
 * wrappers, in PASSTHROUGH mode they are the real EOSSDK exports - the same
 * call signatures work for both. The local PUID is read from the game's
 * g_local_puid global (RVA 0x63CB6C0), which both backends populate on login.
 *
 * The Lua C API addresses below were verified byte-for-byte against the
 * build-locked sr_hv.exe (see D:\sr4-re\work\compile_check\NOTES_lua_inject.md
 * and IMPL_NOTES.md); nothing here is patched on disk.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <string.h>
#include <stdio.h>

#include "sr4_ui.h"
#include "sr4_ui_lua_data.h"
#include "sr4_online.h"
#include "sr4_iat.h"
#include "sr4_config.h"
#include "sr4_log.h"

#pragma warning(push)
#pragma warning(disable: 4201 4115) /* nameless struct/union + callback typedef in steam_abi.h */
#include "steam_abi.h"
#pragma warning(pop)

/* ------------------------------------------------------------ RVAs (build 10919019) */

#define SR4_UI_RVA_LOADBUFFER      0xD04110u  /* luaL_loadbuffer */
#define SR4_UI_RVA_LUALOAD         0xD02200u  /* lua_load */
#define SR4_UI_RVA_LOADS_READER    0xD03240u  /* LoadS reader used by luaL_loadbuffer */
#define SR4_UI_RVA_GETTOP          0xD01FF0u  /* lua_gettop */
#define SR4_UI_RVA_SETTOP          0xD02D10u  /* lua_settop */
#define SR4_UI_RVA_PUSHBOOLEAN     0xD02450u  /* lua_pushboolean */
#define SR4_UI_RVA_PUSHCCLOSURE    0xD02470u  /* lua_pushcclosure */
#define SR4_UI_RVA_PUSHINTEGER     0xD02590u  /* lua_pushinteger (64-bit arg -> double) */
#define SR4_UI_RVA_PUSHSTRING      0xD02680u  /* lua_pushstring */
#define SR4_UI_RVA_TOLSTRING       0xD02EF0u  /* lua_tolstring */
#define SR4_UI_RVA_TYPE            0xD030A0u  /* lua_type */
#define SR4_UI_RVA_RAWGET          0xD02820u  /* lua_rawget (verification only) */
#define SR4_UI_RVA_RAWSET          0xD028A0u  /* lua_rawset (bridge registration) */
#define SR4_UI_RVA_EPICSTORE       0x4F0830u  /* game_is_pc_epicstore Lua C function */
#define SR4_UI_RVA_PENDING_JOIN    0x999AE0u  /* pending-join / synthetic snapshot helper */
#define SR4_UI_RVA_LOCAL_PUID      0x63CB6C0u /* g_local_puid (EOS_ProductUserId) */
#define SR4_UI_RVA_EOS_UI_HANDLE   0x67E5F88u /* g_EOS_HUI (EOS_HUI, passthrough init) */
#define SR4_UI_RVA_EPIC_ACCOUNT    0x63CB6B8u /* local EOS_EpicAccountId (passthrough auth) */

#define SR4_UI_APPID               206420u    /* Saints Row IV Steam AppID */
#define SR4_LUA_GLOBALSINDEX       (-10002)
#define SR4_LUA_TFUNCTION          6
#define SR4_UI_SCRIPT_MAX          8

/* ------------------------------------------------------------ Lua API types */

typedef int (__cdecl *sr4_lua_cfn)(void *L);
typedef int (*fn_lua_load)(void *L, void *reader, void *ud, const char *chunkname);
typedef int (*fn_lua_gettop)(void *L);
typedef void (*fn_lua_settop)(void *L, int idx);
typedef void (*fn_lua_pushboolean)(void *L, int b);
typedef void (*fn_lua_pushcclosure)(void *L, sr4_lua_cfn fn, int n);
typedef void (*fn_lua_pushinteger)(void *L, ptrdiff_t n);
typedef void (*fn_lua_pushstring)(void *L, const char *s);
typedef const char *(*fn_lua_tolstring)(void *L, int idx, size_t *len);
typedef int (*fn_lua_type)(void *L, int idx);
typedef void (*fn_lua_rawget)(void *L, int idx);
typedef void (*fn_lua_rawset)(void *L, int idx);

typedef struct Sr4LuaLoadS {
    const char *s;
    size_t size;
} Sr4LuaLoadS;

/* ------------------------------------------------------------ EOS ProductUserId via main-exe IAT */

typedef void *(*fn_puid_fromstring)(const char *s);
typedef int32_t (*fn_puid_tostring)(void *puid, char *out, int32_t *len);
typedef int32_t (*fn_puid_isvalid)(void *puid);

/* ------------------------------------------------------------ pending join helper */

typedef void (__fastcall *fn_pending_join)(void *epic_id, void *puid, unsigned char flag);

/* ------------------------------------------------------------ embedded scripts */

typedef struct Sr4UiScript {
    const char *cname;          /* file name without ".lua" (matching + logs) */
    const unsigned char *data;  /* generated patched Lua source (UTF-8, ASCII) */
    const size_t *len;
} Sr4UiScript;

static const Sr4UiScript g_ui_scripts[] = {
    { "main_menu_common",          sr4_lua_main_menu_common_lua,          &sr4_lua_main_menu_common_lua_len },
    { "pause_menu_common",         sr4_lua_pause_menu_common_lua,         &sr4_lua_pause_menu_common_lua_len },
    { "main_menu_coop_top",        sr4_lua_main_menu_coop_top_lua,        &sr4_lua_main_menu_coop_top_lua_len },
    { "main_menu_coop",            sr4_lua_main_menu_coop_lua,            &sr4_lua_main_menu_coop_lua_len },
    { "pause_invite_friends",      sr4_lua_pause_invite_friends_lua,      &sr4_lua_pause_invite_friends_lua_len },
    { "pause_co_op_menu",          sr4_lua_pause_co_op_menu_lua,          &sr4_lua_pause_co_op_menu_lua_len },
    { "pause_options_display_cal", sr4_lua_pause_options_display_cal_lua, &sr4_lua_pause_options_display_cal_lua_len },
    { "game_lobby",                sr4_lua_game_lobby_lua,                &sr4_lua_game_lobby_lua_len },
};
#define SR4_UI_SCRIPT_COUNT ((int)(sizeof(g_ui_scripts) / sizeof(g_ui_scripts[0])))

/* ------------------------------------------------------------ original code bytes */

/* luaL_loadbuffer, 36 bytes at RVA 0xD04110:
 *   sub rsp,0x38; mov [rsp+0x20],rdx; lea rdx,[reader]; mov [rsp+0x28],r8;
 *   lea r8,[rsp+0x20]; call lua_load; add rsp,0x38; ret */
static const unsigned char k_loadbuffer_bytes[36] = {
    0x48, 0x83, 0xec, 0x38, 0x48, 0x89, 0x54, 0x24, 0x20, 0x48, 0x8d, 0x15,
    0x20, 0xf1, 0xff, 0xff, 0x4c, 0x89, 0x44, 0x24, 0x28, 0x4c, 0x8d, 0x44,
    0x24, 0x20, 0xe8, 0xd1, 0xe0, 0xff, 0xff, 0x48, 0x83, 0xc4, 0x38, 0xc3
};

/* game_is_pc_epicstore, 38 code bytes at RVA 0x4F0830 (followed by 0xCC pad):
 *   push rbx; sub rsp,0x20; mov rbx,rcx; call lua_gettop; mov edx,1;
 *   mov rcx,rbx; call lua_pushboolean; mov eax,1; add rsp,0x20; pop rbx; ret
 * The 0x01 at offset 0xF is the boolean pushed to Lua (strict false -> 0x00). */
static const unsigned char k_epicstore_bytes[38] = {
    0x40, 0x53, 0x48, 0x83, 0xec, 0x20, 0x48, 0x8b, 0xd9, 0xe8, 0xb2, 0x17,
    0x81, 0x00, 0xba, 0x01, 0x00, 0x00, 0x00, 0x48, 0x8b, 0xcb, 0xe8, 0x05,
    0x1c, 0x81, 0x00, 0xb8, 0x01, 0x00, 0x00, 0x00, 0x48, 0x83, 0xc4, 0x20,
    0x5b, 0xc3
};

/* ------------------------------------------------------------ state */

typedef struct Sr4UiState {
    int installed;
    int steam_mode;        /* 1 = STEAM shim backend, 0 = EOS passthrough */
    int hook_kind;         /* 0 none, 5 = rel32 jmp, 14 = abs jmp */
    unsigned char *base;   /* main module base (sr_hv.exe) */
    fn_lua_load lua_load;
    void *lua_reader;
    fn_lua_gettop gettop;
    fn_lua_settop settop;
    fn_lua_pushboolean pushboolean;
    fn_lua_pushcclosure pushcclosure;
    fn_lua_pushinteger pushinteger;
    fn_lua_pushstring pushstring;
    fn_lua_tolstring tolstring;
    fn_lua_type type;
    fn_lua_rawget rawget;
    fn_lua_rawset rawset;
    fn_puid_fromstring puid_from_string;
    fn_puid_tostring puid_to_string;
    fn_puid_isvalid puid_is_valid;
} Sr4UiState;

static Sr4UiState g_ui;
static volatile LONG g_patch_loaded_mask = 0;

#ifdef SR4_SELFTEST
/* Offline test overrides (see sr4_ui.h / tests/test_ui.c). */
static void *(*g_test_from_string)(const char *) = NULL;
static int (*g_test_is_valid)(void *) = NULL;
#endif

/* ============================================================ small helpers */

static int ui_parse_u64_dec(const char *s, size_t len, uint64_t *out) {
    uint64_t v = 0;
    size_t i;
    if (!s || !out || len == 0 || len > 20) return 0;
    for (i = 0; i < len; i++) {
        unsigned int d;
        char c = s[i];
        if (c < '0' || c > '9') return 0;
        d = (unsigned int)(c - '0');
        if (v > (UINT64_MAX - (uint64_t)d) / 10ULL) return 0;
        v = v * 10ULL + (uint64_t)d;
    }
    *out = v;
    return 1;
}

/* SteamID64 shape accepted by the shim identity codec (universe 1..10,
 * account type 1..4, non-zero account id). */
static int ui_steamid_valid(uint64_t id) {
    unsigned int universe = (unsigned int)((id >> 56) & 0xFFu);
    unsigned int type = (unsigned int)((id >> 52) & 0xFu);
    uint32_t acct = (uint32_t)(id & 0xFFFFFFFFu);
    if (universe < 1 || universe > 10) return 0;
    if (type < 1 || type > 4) return 0;
    if (acct == 0) return 0;
    return 1;
}

static int ui_ci_equal_n(const char *a, const char *b, size_t n) {
    /* compares n chars of a (case-insensitive) against NUL-terminated b */
    size_t i;
    for (i = 0; i < n; i++) {
        unsigned char ca = (unsigned char)a[i];
        unsigned char cb = (unsigned char)b[i];
        if (cb == 0) return 0;
        if (ca >= 'A' && ca <= 'Z') ca = (unsigned char)(ca - 'A' + 'a');
        if (cb >= 'A' && cb <= 'Z') cb = (unsigned char)(cb - 'A' + 'a');
        if (ca != cb) return 0;
    }
    return b[n] == 0;
}

static void ui_log_id(const char *what, uint64_t id, const char *result) {
    sr4_log(SR4_LOG_INFO, "ui: %s %08x:%08x -> %s", what,
            (unsigned)(id >> 32), (unsigned)(id & 0xFFFFFFFFu), result);
}

/* ============================================================ EOS ProductUserId glue */

static void *ui_eos_puid_from_string(const char *s) {
    if (!s || !s[0]) return NULL;
#ifdef SR4_SELFTEST
    if (g_test_from_string) return g_test_from_string(s);
#endif
    if (!g_ui.puid_from_string) return NULL;
    return g_ui.puid_from_string(s);
}

static int ui_eos_puid_is_valid(void *h) {
    if (!h) return 0;
#ifdef SR4_SELFTEST
    if (g_test_is_valid) return g_test_is_valid(h);
#endif
    if (!g_ui.puid_is_valid) return 0;
    return g_ui.puid_is_valid(h) ? 1 : 0;
}

/* Converts an EOS ProductUserId handle to its string via the main-exe IAT slot
 * (works for both the shim wrappers and the real EOSSDK exports). */
static int ui_eos_puid_to_string(void *puid, char *buf, int cap) {
    int32_t len;
    if (!buf || cap <= 0) return 0;
    buf[0] = 0;
    if (!puid || !g_ui.puid_to_string) return 0;
    len = (int32_t)cap;
    if (g_ui.puid_to_string(puid, buf, &len) != 0) {
        buf[0] = 0;
        return 0;
    }
    buf[cap - 1] = 0;
    return buf[0] ? 1 : 0;
}

/* "-connect-lobby=<flag><PUID>" -> PUID handle (+ flag = (char=='1')), exactly
 * the layout parsed by the game's Steam 337 handler 0x9A4C50. Returns 1 when
 * the string is a joinable connect string for a valid ProductUserId. */
static int ui_parse_connect(const char *rp, void **puid_out, int *flag_out) {
    size_t total, plen;
    const char *p;
    void *h;
    if (!rp) return 0;
    total = strlen(rp);
    if (total < 16) return 0;
    if (strncmp(rp, "-connect-lobby=", 15) != 0) return 0;
    p = rp + 16;
    plen = total - 16;
    if (plen == 0 || plen > 32) return 0;
    h = ui_eos_puid_from_string(p);
    if (!h || !ui_eos_puid_is_valid(h)) return 0;
    if (puid_out) *puid_out = h;
    if (flag_out) *flag_out = (rp[15] == '1') ? 1 : 0;
    return 1;
}

/* ============================================================ Steam flat exports (bridge queries) */

typedef struct Sr4UiSteam {
    LONG state;                 /* 0 = unresolved, 1 = exports ok, 2 = resolve failed */
    HMODULE mod;
    PFN_SteamAPI_IsSteamRunning IsSteamRunning;
    PFN_SteamAPI_GetHSteamPipe GetHSteamPipe;
    PFN_SteamAPI_GetHSteamUser GetHSteamUser;
    PFN_SteamAPI_SteamFriends_v017 SteamFriends_v017;
    PFN_SteamAPI_SteamUser_v021 SteamUser_v021;
    PFN_SteamAPI_ISteamFriends_GetFriendCount fr_GetFriendCount;
    PFN_SteamAPI_ISteamFriends_GetFriendByIndex fr_GetFriendByIndex;
    PFN_SteamAPI_ISteamFriends_GetFriendPersonaName fr_GetFriendPersonaName;
    PFN_SteamAPI_ISteamFriends_GetFriendPersonaState fr_GetFriendPersonaState;
    PFN_SteamAPI_ISteamFriends_GetFriendGamePlayed fr_GetFriendGamePlayed;
    PFN_SteamAPI_ISteamFriends_GetFriendRichPresence fr_GetFriendRichPresence;
    PFN_SteamAPI_ISteamFriends_InviteUserToGame fr_InviteUserToGame;
    PFN_SteamAPI_ISteamFriends_ActivateGameOverlay fr_ActivateGameOverlay; /* optional */
    PFN_SteamAPI_ISteamUser_BLoggedOn us_BLoggedOn;
    PFN_SteamAPI_ISteamUser_GetSteamID us_GetSteamID;
    PFN_SteamAPI_SteamUtils_v010 SteamUtils_v010;          /* optional: AppID query */
    PFN_SteamAPI_ISteamUtils_GetAppID ut_GetAppID;
} Sr4UiSteam;

static Sr4UiSteam g_ui_steam;
static SRWLOCK g_ui_steam_lock = SRWLOCK_INIT;

#define SR4_UI_STEAM_LOAD(field, type, name) \
    do { \
        s->field = (type)(void *)GetProcAddress(s->mod, name); \
        if (!s->field) { \
            sr4_log(SR4_LOG_DEBUG, "ui: steam_api64.dll missing export %s", name); \
            ok = 0; \
        } \
    } while (0)

static int ui_steam_resolve_exports(Sr4UiSteam *s) {
    int ok = 1;
    SR4_UI_STEAM_LOAD(IsSteamRunning, PFN_SteamAPI_IsSteamRunning, "SteamAPI_IsSteamRunning");
    SR4_UI_STEAM_LOAD(GetHSteamPipe, PFN_SteamAPI_GetHSteamPipe, "SteamAPI_GetHSteamPipe");
    SR4_UI_STEAM_LOAD(GetHSteamUser, PFN_SteamAPI_GetHSteamUser, "SteamAPI_GetHSteamUser");
    SR4_UI_STEAM_LOAD(SteamFriends_v017, PFN_SteamAPI_SteamFriends_v017, "SteamAPI_SteamFriends_v017");
    SR4_UI_STEAM_LOAD(SteamUser_v021, PFN_SteamAPI_SteamUser_v021, "SteamAPI_SteamUser_v021");
    SR4_UI_STEAM_LOAD(fr_GetFriendCount, PFN_SteamAPI_ISteamFriends_GetFriendCount, "SteamAPI_ISteamFriends_GetFriendCount");
    SR4_UI_STEAM_LOAD(fr_GetFriendByIndex, PFN_SteamAPI_ISteamFriends_GetFriendByIndex, "SteamAPI_ISteamFriends_GetFriendByIndex");
    SR4_UI_STEAM_LOAD(fr_GetFriendPersonaName, PFN_SteamAPI_ISteamFriends_GetFriendPersonaName, "SteamAPI_ISteamFriends_GetFriendPersonaName");
    SR4_UI_STEAM_LOAD(fr_GetFriendPersonaState, PFN_SteamAPI_ISteamFriends_GetFriendPersonaState, "SteamAPI_ISteamFriends_GetFriendPersonaState");
    SR4_UI_STEAM_LOAD(fr_GetFriendGamePlayed, PFN_SteamAPI_ISteamFriends_GetFriendGamePlayed, "SteamAPI_ISteamFriends_GetFriendGamePlayed");
    SR4_UI_STEAM_LOAD(fr_GetFriendRichPresence, PFN_SteamAPI_ISteamFriends_GetFriendRichPresence, "SteamAPI_ISteamFriends_GetFriendRichPresence");
    SR4_UI_STEAM_LOAD(fr_InviteUserToGame, PFN_SteamAPI_ISteamFriends_InviteUserToGame, "SteamAPI_ISteamFriends_InviteUserToGame");
    SR4_UI_STEAM_LOAD(us_BLoggedOn, PFN_SteamAPI_ISteamUser_BLoggedOn, "SteamAPI_ISteamUser_BLoggedOn");
    SR4_UI_STEAM_LOAD(us_GetSteamID, PFN_SteamAPI_ISteamUser_GetSteamID, "SteamAPI_ISteamUser_GetSteamID");
    /* Optional (does not fail resolution): used only for the played-game AppID filter. */
    s->SteamUtils_v010 = (PFN_SteamAPI_SteamUtils_v010)(void *)GetProcAddress(s->mod, "SteamAPI_SteamUtils_v010");
    s->ut_GetAppID = (PFN_SteamAPI_ISteamUtils_GetAppID)(void *)GetProcAddress(s->mod, "SteamAPI_ISteamUtils_GetAppID");
    /* Optional: friend-list overlay (invite screens); failure is not fatal. */
    s->fr_ActivateGameOverlay = (PFN_SteamAPI_ISteamFriends_ActivateGameOverlay)(void *)GetProcAddress(s->mod, "SteamAPI_ISteamFriends_ActivateGameOverlay");
    return ok;
}
#undef SR4_UI_STEAM_LOAD

static Sr4UiSteam *ui_steam_exports(void) {
    Sr4UiSteam *s = &g_ui_steam;
    int ok;
    AcquireSRWLockExclusive(&g_ui_steam_lock);
    if (s->state == 0) {
        HMODULE mod = GetModuleHandleA("steam_api64.dll");
        if (mod) {
            memset(s, 0, sizeof(*s));
            s->mod = mod;
            s->state = ui_steam_resolve_exports(s) ? 1 : 2;
            if (s->state == 2) sr4_log(SR4_LOG_DEBUG, "ui: steam_api64.dll export resolution failed; Steam friend list helpers disabled");
        }
    }
    ok = (s->state == 1);
    ReleaseSRWLockExclusive(&g_ui_steam_lock);
    return ok ? s : NULL;
}

/* Returns 1 when Steam is initialized, logged on and usable for friend
 * queries. Fetches the current interface pointers each call so a late
 * SteamAPI_Init is picked up automatically. */
static int ui_steam_ctx(Sr4UiSteam *s, ISteamFriends **fr_out, ISteamUser **us_out) {
    ISteamFriends *fr;
    ISteamUser *us;
    if (!s) return 0;
    if (!s->IsSteamRunning()) return 0;
    if (s->GetHSteamPipe() == 0 || s->GetHSteamUser() == 0) return 0;
    fr = s->SteamFriends_v017();
    us = s->SteamUser_v021();
    if (!fr || !us) return 0;
    if (!s->us_BLoggedOn(us)) return 0;
    if (!ui_steamid_valid((uint64_t)s->us_GetSteamID(us))) return 0;
    if (fr_out) *fr_out = fr;
    if (us_out) *us_out = us;
    return 1;
}

/* ============================================================ bridge functions */

static int ui_push_bool(void *L, int v) {
    g_ui.pushboolean(L, v ? 1 : 0);
    return 1;
}

static int ui_arg_u64(void *L, uint64_t *out) {
    size_t len = 0;
    const char *s = g_ui.tolstring(L, 1, &len);
    if (!s) return 0;
    return ui_parse_u64_dec(s, len, out);
}

static int __cdecl ui_lua_sr4fix_is_steam_mode(void *L) {
    return ui_push_bool(L, g_ui.steam_mode);
}

static int __cdecl ui_lua_sr4fix_steam_available(void *L) {
    Sr4UiSteam *s = ui_steam_exports();
    return ui_push_bool(L, (s && ui_steam_ctx(s, NULL, NULL)) ? 1 : 0);
}

static int __cdecl ui_lua_sr4fix_steam_friend_count(void *L) {
    Sr4UiSteam *s = ui_steam_exports();
    ISteamFriends *fr = NULL;
    int n = 0;
    if (s && ui_steam_ctx(s, &fr, NULL)) {
        n = s->fr_GetFriendCount(fr, k_EFriendFlagImmediate);
        if (n < 0) n = 0;
        if (n > 100000) n = 100000;
    }
    g_ui.pushinteger(L, (ptrdiff_t)n);
    return 1;
}

/* Current Steam AppID from ISteamUtils::GetAppID(), falling back to the Saints
 * Row IV retail AppID when the optional exports/interface are unavailable. */
static uint32_t ui_steam_appid(Sr4UiSteam *s) {
    uint32_t appid = 0;
    if (s && s->SteamUtils_v010 && s->ut_GetAppID) {
        ISteamUtils *ut = s->SteamUtils_v010();
        if (ut) appid = s->ut_GetAppID(ut);
    }
    return appid ? appid : SR4_UI_APPID;
}

static int __cdecl ui_lua_sr4fix_steam_friend(void *L) {
    Sr4UiSteam *s = ui_steam_exports();
    ISteamFriends *fr = NULL;
    uint64_t idx64 = 0, fid;
    size_t arglen = 0;
    const char *args;
    int n, state, online, playing, joinable = 0, has_connect = 0;
    const char *nm;
    const char *rp;
    char namebuf[192];
    char tagbuf[32];
    char connect[256];
    FriendGameInfo_t gi;

    args = g_ui.tolstring(L, 1, &arglen);
    if (!args || !ui_parse_u64_dec(args, arglen, &idx64)) return 0;
    if (idx64 < 1 || idx64 > 100000) return 0;
    if (!s || !ui_steam_ctx(s, &fr, NULL)) return 0;

    n = s->fr_GetFriendCount(fr, k_EFriendFlagImmediate);
    if (n <= 0 || idx64 > (uint64_t)n) return 0;
    fid = (uint64_t)s->fr_GetFriendByIndex(fr, (int)(idx64 - 1), k_EFriendFlagImmediate);
    if (!ui_steamid_valid(fid)) return 0;

    nm = s->fr_GetFriendPersonaName(fr, (CSteamID)fid);
    namebuf[0] = 0;
    if (nm && nm[0]) {
        strncpy(namebuf, nm, sizeof(namebuf) - 1);
        namebuf[sizeof(namebuf) - 1] = 0;
    }
    snprintf(tagbuf, sizeof(tagbuf), "%llu", (unsigned long long)fid);
    if (namebuf[0] == 0) {
        strncpy(namebuf, tagbuf, sizeof(namebuf) - 1);
        namebuf[sizeof(namebuf) - 1] = 0;
    }
    state = (int)s->fr_GetFriendPersonaState(fr, (CSteamID)fid);
    online = (state != (int)k_EPersonaStateOffline) ? 1 : 0;
    memset(&gi, 0, sizeof(gi));
    playing = 0;
    if (s->fr_GetFriendGamePlayed(fr, (CSteamID)fid, &gi) && gi.m_gameID != 0 &&
        ((uint32_t)gi.m_gameID & 0xFFFFFFu) == ui_steam_appid(s)) {
        playing = 1;
    }
    connect[0] = 0;
    rp = s->fr_GetFriendRichPresence(fr, (CSteamID)fid, "connect");
    if (rp && rp[0]) {
        strncpy(connect, rp, sizeof(connect) - 1);
        connect[sizeof(connect) - 1] = 0;
        has_connect = 1;
        joinable = ui_parse_connect(connect, NULL, NULL);
    }

    g_ui.pushstring(L, namebuf);
    g_ui.pushstring(L, tagbuf);
    g_ui.pushboolean(L, online);
    g_ui.pushboolean(L, playing);
    g_ui.pushboolean(L, joinable);
    g_ui.pushboolean(L, has_connect);
    return 6;
}

static int __cdecl ui_lua_sr4fix_steam_invite(void *L) {
    Sr4UiSteam *s;
    ISteamFriends *fr = NULL;
    uint64_t fid = 0;
    void *local;
    char puid[64];
    char connect[64];
    int ok = 0;

    if (!ui_arg_u64(L, &fid) || !ui_steamid_valid(fid)) {
        ui_log_id("Steam invite", fid, "FAILED (bad friend id)");
        return ui_push_bool(L, 0);
    }
    s = ui_steam_exports();
    if (!s || !ui_steam_ctx(s, &fr, NULL) || !g_ui.base) {
        ui_log_id("Steam invite", fid, "FAILED (Steam unavailable)");
        return ui_push_bool(L, 0);
    }
    local = *(void * volatile *)(g_ui.base + SR4_UI_RVA_LOCAL_PUID);
    if (!ui_eos_puid_to_string(local, puid, (int)sizeof(puid))) {
        ui_log_id("Steam invite", fid, "FAILED (local PUID unavailable)");
        return ui_push_bool(L, 0);
    }
    snprintf(connect, sizeof(connect), "-connect-lobby=0%s", puid);
    ok = s->fr_InviteUserToGame(fr, (CSteamID)fid, connect) ? 1 : 0;
    ui_log_id("Steam invite", fid, ok ? "sent" : "FAILED (InviteUserToGame returned false)");
    return ui_push_bool(L, ok);
}

static int __cdecl ui_lua_sr4fix_steam_can_join(void *L) {
    Sr4UiSteam *s;
    ISteamFriends *fr = NULL;
    uint64_t fid = 0;
    const char *rp;
    char connect[256];
    int ok = 0;

    if (!ui_arg_u64(L, &fid) || !ui_steamid_valid(fid)) return ui_push_bool(L, 0);
    s = ui_steam_exports();
    if (!s || !ui_steam_ctx(s, &fr, NULL)) return ui_push_bool(L, 0);
    rp = s->fr_GetFriendRichPresence(fr, (CSteamID)fid, "connect");
    if (rp && rp[0]) {
        strncpy(connect, rp, sizeof(connect) - 1);
        connect[sizeof(connect) - 1] = 0;
        ok = ui_parse_connect(connect, NULL, NULL);
    }
    return ui_push_bool(L, ok);
}

static int __cdecl ui_lua_sr4fix_steam_join(void *L) {
    Sr4UiSteam *s;
    ISteamFriends *fr = NULL;
    uint64_t fid = 0;
    const char *rp;
    char connect[256];
    void *puid = NULL;
    int flag = 0, ok = 0;

    if (!ui_arg_u64(L, &fid) || !ui_steamid_valid(fid)) {
        ui_log_id("Steam join", fid, "FAILED (bad friend id)");
        return ui_push_bool(L, 0);
    }
    s = ui_steam_exports();
    if (!s || !ui_steam_ctx(s, &fr, NULL) || !g_ui.base) {
        ui_log_id("Steam join", fid, "FAILED (Steam unavailable)");
        return ui_push_bool(L, 0);
    }
    connect[0] = 0;
    rp = s->fr_GetFriendRichPresence(fr, (CSteamID)fid, "connect");
    if (rp && rp[0]) {
        strncpy(connect, rp, sizeof(connect) - 1);
        connect[sizeof(connect) - 1] = 0;
    }
    if (ui_parse_connect(connect, &puid, &flag) && puid) {
        fn_pending_join join_fn = (fn_pending_join)(g_ui.base + SR4_UI_RVA_PENDING_JOIN);
        join_fn(NULL, puid, (unsigned char)flag);
        ok = 1;
    }
    if (ok) {
        sr4_log(SR4_LOG_INFO, "ui: Steam join requested for friend %08x:%08x (flag=%d)",
                (unsigned)(fid >> 32), (unsigned)(fid & 0xFFFFFFFFu), flag);
    } else {
        ui_log_id("Steam join", fid, "FAILED (no joinable connect string)");
    }
    return ui_push_bool(L, ok);
}

/* ============================================================ overlays */

static int __cdecl ui_lua_sr4fix_open_steam_overlay(void *L) {
    Sr4UiSteam *s = ui_steam_exports();
    ISteamFriends *fr = NULL;
    if (s && s->fr_ActivateGameOverlay && ui_steam_ctx(s, &fr, NULL)) {
        s->fr_ActivateGameOverlay(fr, "friends");
        sr4_log(SR4_LOG_INFO, "ui: Steam overlay friends dialog requested");
        return ui_push_bool(L, 1);
    }
    sr4_log(SR4_LOG_INFO, "ui: Steam overlay request skipped (Steam unavailable)");
    return ui_push_bool(L, 0);
}

typedef struct Sr4EosShowFriendsOptions {
    int32_t ApiVersion;
    int32_t _pad;
    void *LocalUserId;
} Sr4EosShowFriendsOptions;

typedef void (__cdecl *fn_eos_show_friends_cb)(const void *callback_info);
typedef void (__cdecl *fn_eos_ui_show_friends)(void *handle, const Sr4EosShowFriendsOptions *options,
                                               void *client_data, fn_eos_show_friends_cb cb);

static void __cdecl ui_eos_show_friends_done(const void *callback_info) {
    int32_t rc = callback_info ? *(const int32_t *)callback_info : -1;
    sr4_log(SR4_LOG_INFO, "ui: EOS_UI_ShowFriends completed (result=%d)", (int)rc);
}

static int __cdecl ui_lua_sr4fix_open_epic_overlay(void *L) {
    HMODULE eos;
    fn_eos_ui_show_friends fn;
    Sr4EosShowFriendsOptions opts;
    void *hui, *account;

    if (g_ui.steam_mode) {
        sr4_log(SR4_LOG_DEBUG, "ui: Epic overlay request ignored (STEAM mode)");
        return ui_push_bool(L, 0);
    }
    if (!g_ui.base) return ui_push_bool(L, 0);
    hui = *(void * volatile *)(g_ui.base + SR4_UI_RVA_EOS_UI_HANDLE);
    account = *(void * volatile *)(g_ui.base + SR4_UI_RVA_EPIC_ACCOUNT);
    if (!hui || !account) {
        sr4_log(SR4_LOG_INFO, "ui: Epic overlay request skipped (EOS UI handle/account not ready)");
        return ui_push_bool(L, 0);
    }
    eos = GetModuleHandleA("EOSSDK-Win64-Shipping.dll");
    fn = eos ? (fn_eos_ui_show_friends)(void *)GetProcAddress(eos, "EOS_UI_ShowFriends") : NULL;
    if (!fn) {
        sr4_log(SR4_LOG_INFO, "ui: Epic overlay request skipped (EOS_UI_ShowFriends not found)");
        return ui_push_bool(L, 0);
    }
    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = account;
    fn(hui, &opts, NULL, ui_eos_show_friends_done);
    sr4_log(SR4_LOG_INFO, "ui: EOS_UI_ShowFriends requested (Epic overlay)");
    return ui_push_bool(L, 1);
}

/* ============================================================ config bridge */

static int __cdecl ui_lua_sr4fix_cfg_get(void *L) {
    size_t klen = 0;
    const char *key = g_ui.tolstring(L, 1, &klen);
    char val[64];
    if (!key || klen == 0 || klen >= 32 || strlen(key) != klen) return 0;
    if (!sr4_config_get(key, val, (int)sizeof(val))) return 0;
    g_ui.pushstring(L, val);
    return 1;
}

static int __cdecl ui_lua_sr4fix_cfg_set(void *L) {
    size_t klen = 0, vlen = 0;
    const char *key = g_ui.tolstring(L, 1, &klen);
    const char *val = g_ui.tolstring(L, 2, &vlen);
    int ok = 0;
    if (key && val && klen > 0 && klen < 32 && vlen > 0 && vlen < 32 &&
        strlen(key) == klen && strlen(val) == vlen) {
        ok = sr4_config_set(key, val);
    }
    return ui_push_bool(L, ok);
}

/* ============================================================ VINT label encoding */

#define UI_LABEL_MAX_WCHARS 300
#define UI_LABEL_OUT_CAP    1024

/* Decodes the game's compact-wide VINT blob (0x81 + {flag,lo,hi}* + 0x80 0x00)
 * into UTF-16 code units. Returns 1 on a well-formed blob. */
static int ui_label_decode_blob(const unsigned char *in, size_t len, uint16_t *wide, int cap, int *out_n) {
    size_t i = 1;
    int n = 0;
    if (len < 3 || in[0] != 0x81) return 0;
    while (i < len) {
        unsigned int flag, lo, hi;
        if (in[i] == 0x80) {
            *out_n = n;
            return 1;
        }
        if (i + 2 >= len) return 0;
        flag = in[i];
        lo = (flag & 2u) ? 0u : (unsigned int)in[i + 1];
        hi = (flag & 4u) ? 0u : (unsigned int)in[i + 2];
        if (n >= cap) return 0;
        wide[n++] = (uint16_t)(lo | (hi << 8));
        i += 3;
    }
    return 0;
}

static int ui_utf8_next(const unsigned char *s, int n, int *used, uint32_t *cp) {
    unsigned int c;
    if (n <= 0) return 0;
    c = s[0];
    if (c < 0x80) { *used = 1; *cp = c; return 1; }
    if (c >= 0xC2 && c <= 0xDF) {
        if (n < 2 || (s[1] & 0xC0) != 0x80) return 0;
        *used = 2;
        *cp = ((c & 0x1Fu) << 6) | (uint32_t)(s[1] & 0x3Fu);
        return 1;
    }
    if (c >= 0xE0 && c <= 0xEF) {
        if (n < 3 || (s[1] & 0xC0) != 0x80 || (s[2] & 0xC0) != 0x80) return 0;
        *cp = ((c & 0x0Fu) << 12) | ((uint32_t)(s[1] & 0x3Fu) << 6) | (uint32_t)(s[2] & 0x3Fu);
        if (*cp < 0x800u || (*cp >= 0xD800u && *cp <= 0xDFFFu)) return 0;
        *used = 3;
        return 1;
    }
    if (c >= 0xF0 && c <= 0xF4) {
        if (n < 4 || (s[1] & 0xC0) != 0x80 || (s[2] & 0xC0) != 0x80 || (s[3] & 0xC0) != 0x80) return 0;
        *cp = ((c & 0x07u) << 18) | ((uint32_t)(s[1] & 0x3Fu) << 12) |
              ((uint32_t)(s[2] & 0x3Fu) << 6) | (uint32_t)(s[3] & 0x3Fu);
        if (*cp < 0x10000u || *cp > 0x10FFFFu) return 0;
        *used = 4;
        return 1;
    }
    return 0;
}

/* If all units are <= 0xFF and their bytes form valid UTF-8 with at least one
 * multibyte sequence, decode the UTF-8 into proper UTF-16. This repairs names
 * that were widened 1:1 by the game's "C"-locale %hs/mbstowcs conversions (and
 * raw UTF-8 bytes widened 1:1 by the renderer fallback). */
static int ui_label_unmojibake(uint16_t *wide, int *n, int cap) {
    uint16_t tmp[UI_LABEL_MAX_WCHARS];
    unsigned char bytes[UI_LABEL_MAX_WCHARS];
    int i, m = 0, pos = 0, saw_multibyte = 0;
    if (*n <= 0 || *n > cap || *n > UI_LABEL_MAX_WCHARS) return 0;
    for (i = 0; i < *n; i++) {
        if (wide[i] > 0xFFu) return 0;
        bytes[i] = (unsigned char)wide[i];
    }
    while (pos < *n) {
        uint32_t cp = 0;
        int used = 0;
        if (!ui_utf8_next(bytes + pos, *n - pos, &used, &cp)) return 0;
        if (used > 1) saw_multibyte = 1;
        if (cp <= 0xFFFFu) {
            if (m >= cap) return 0;
            tmp[m++] = (uint16_t)cp;
        } else {
            if (m + 2 > cap) return 0;
            cp -= 0x10000u;
            tmp[m++] = (uint16_t)(0xD800u + (cp >> 10));
            tmp[m++] = (uint16_t)(0xDC00u + (cp & 0x3FFu));
        }
        pos += used;
    }
    if (!saw_multibyte) return 0;
    for (i = 0; i < m; i++) wide[i] = tmp[i];
    *n = m;
    return 1;
}

/* Encodes UTF-16 units into the compact-wide VINT blob. Returns total bytes
 * written including the 0x80 0x00 terminator (out is NUL-terminated at the
 * end and contains no interior NUL bytes), or 0 on bad arguments. */
static int ui_label_encode_blob(const uint16_t *wide, int n, char *out, int cap) {
    int i;
    size_t o = 0;
    if (!out || cap < 4) return 0;
    out[o++] = (char)-127; /* 0x81: compact-wide marker */
    for (i = 0; i < n; i++) {
        unsigned int lo = wide[i] & 0xFFu;
        unsigned int hi = (wide[i] >> 8) & 0xFFu;
        unsigned int flag = 1u;
        if (lo == 0) { flag |= 2u; lo = 0xFFu; }
        if (hi == 0) { flag |= 4u; hi = 0xFFu; }
        if (o + 5 > (size_t)cap) break;
        out[o++] = (char)flag;
        out[o++] = (char)lo;
        out[o++] = (char)hi;
    }
    if (o + 2 > (size_t)cap) return 0;
    out[o++] = (char)-128; /* 0x80: terminator high byte */
    out[o++] = 0;
    return (int)o;
}

/* Normalizes an input name into a displayable VINT wide blob:
 *   - valid 0x81 blob input is decoded to UTF-16 first
 *   - anything else is widened byte-for-byte (Latin-1 style), which turns both
 *     raw UTF-8 and already-mojibaked wide text into a valid UTF-8 byte string
 *     that ui_label_unmojibake() repairs (up to two passes)
 *   - optional ASCII suffix (e.g. " (Steam)") is appended before encoding. */
static int ui_label_build(const char *in, size_t in_len, const char *suffix, char *out, int cap) {
    uint16_t wide[UI_LABEL_MAX_WCHARS];
    int n = 0, i, pass;
    if (in && in_len > 0) {
        int blob_n = 0;
        if (ui_label_decode_blob((const unsigned char *)in, in_len, wide, UI_LABEL_MAX_WCHARS, &blob_n)) {
            n = blob_n;
        } else {
            for (i = 0; i < (int)in_len && n < UI_LABEL_MAX_WCHARS; i++)
                wide[n++] = (uint16_t)(unsigned char)in[i];
        }
    }
    for (pass = 0; pass < 2; pass++) {
        if (!ui_label_unmojibake(wide, &n, UI_LABEL_MAX_WCHARS)) break;
    }
    if (suffix && suffix[0]) {
        size_t sl = strlen(suffix);
        size_t k;
        for (k = 0; k < sl && n < UI_LABEL_MAX_WCHARS; k++)
            wide[n++] = (uint16_t)(unsigned char)suffix[k];
    }
    return ui_label_encode_blob(wide, n, out, cap);
}

static int __cdecl ui_lua_sr4fix_label(void *L) {
    size_t len = 0, slen = 0;
    const char *s = g_ui.tolstring(L, 1, &len);
    const char *suffix = g_ui.tolstring(L, 2, &slen);
    char out[UI_LABEL_OUT_CAP];
    int total;
    (void)slen;
    if (!s) { s = ""; len = 0; }
    if (suffix && strchr(suffix, '\0') != suffix + slen) suffix = NULL;
    total = ui_label_build(s, len, suffix, out, (int)sizeof(out));
    if (total <= 0) {
        g_ui.pushstring(L, "");
        return 1;
    }
    g_ui.pushstring(L, out);
    return 1;
}

static const struct {
    const char *name;
    sr4_lua_cfn fn;
} g_bridge_fns[] = {
    { "sr4fix_is_steam_mode",      ui_lua_sr4fix_is_steam_mode },
    { "sr4fix_steam_available",    ui_lua_sr4fix_steam_available },
    { "sr4fix_steam_friend_count", ui_lua_sr4fix_steam_friend_count },
    { "sr4fix_steam_friend",       ui_lua_sr4fix_steam_friend },
    { "sr4fix_steam_invite",       ui_lua_sr4fix_steam_invite },
    { "sr4fix_steam_can_join",     ui_lua_sr4fix_steam_can_join },
    { "sr4fix_steam_join",         ui_lua_sr4fix_steam_join },
    { "sr4fix_open_steam_overlay", ui_lua_sr4fix_open_steam_overlay },
    { "sr4fix_open_epic_overlay",  ui_lua_sr4fix_open_epic_overlay },
    { "sr4fix_cfg_get",            ui_lua_sr4fix_cfg_get },
    { "sr4fix_cfg_set",            ui_lua_sr4fix_cfg_set },
    { "sr4fix_label",              ui_lua_sr4fix_label },
};
#define SR4_BRIDGE_FN_COUNT ((int)(sizeof(g_bridge_fns) / sizeof(g_bridge_fns[0])))

/* Registers the bridge functions raw into the globals table of L. Called on
 * every patched-script load so recreated/reused lua_State pointers always get
 * a fresh set; all rawsets are idempotent. */
static void ui_register_bridge(void *L) {
    int i, before, ok = 1;
    if (!L) return;
    before = g_ui.gettop(L);
    for (i = 0; i < SR4_BRIDGE_FN_COUNT; i++) {
        g_ui.pushstring(L, g_bridge_fns[i].name);
        g_ui.pushcclosure(L, g_bridge_fns[i].fn, 0);
        g_ui.rawset(L, SR4_LUA_GLOBALSINDEX);
    }
    if (g_ui.gettop(L) != before) { g_ui.settop(L, before); ok = 0; }
    for (i = 0; i < SR4_BRIDGE_FN_COUNT; i++) {
        g_ui.pushstring(L, g_bridge_fns[i].name);
        g_ui.rawget(L, SR4_LUA_GLOBALSINDEX);
        if (g_ui.type(L, -1) != SR4_LUA_TFUNCTION) ok = 0;
        g_ui.settop(L, -2);
    }
    if (g_ui.gettop(L) != before) g_ui.settop(L, before);
    if (!ok) {
        sr4_log(SR4_LOG_DEBUG, "ui: WARNING bridge registration incomplete in Lua state %08x",
                (unsigned)((uintptr_t)L & 0xFFFFFFFFu));
    }
}

/* ============================================================ script matching + detour */

/* Returns the index into g_ui_scripts for a chunkname (basename, optional
 * ".lua", case-insensitive, '/' or '\' path prefixes ignored) or -1. */
static int ui_match_script(const char *chunkname, const unsigned char **data, size_t *len) {
    const char *base;
    size_t blen, nlen;
    int i;
    if (!chunkname) return -1;
    base = chunkname;
    for (i = 0; chunkname[i]; i++) {
        if (chunkname[i] == '/' || chunkname[i] == '\\') base = chunkname + i + 1;
    }
    blen = strlen(base);
    for (i = 0; i < SR4_UI_SCRIPT_COUNT; i++) {
        int match = 0;
        nlen = strlen(g_ui_scripts[i].cname);
        if (blen == nlen) {
            match = ui_ci_equal_n(base, g_ui_scripts[i].cname, nlen);
        } else if (blen == nlen + 4) {
            match = ui_ci_equal_n(base, g_ui_scripts[i].cname, nlen) &&
                    ui_ci_equal_n(base + nlen, ".lua", 4);
        }
        if (match) {
            if (data) *data = g_ui_scripts[i].data;
            if (len) *len = *g_ui_scripts[i].len;
            return i;
        }
    }
    return -1;
}

static void ui_log_patch_use(int idx, const char *chunkname, size_t old_sz, size_t new_sz) {
    LONG bit = (LONG)(1u << (unsigned)idx);
    LONG prev = InterlockedOr(&g_patch_loaded_mask, bit);
    if (!(prev & bit)) {
        sr4_log(SR4_LOG_INFO, "ui: patched Lua source active: %s (%s, %u -> %u bytes)",
                g_ui_scripts[idx].cname, chunkname, (unsigned)old_sz, (unsigned)new_sz);
    } else {
        sr4_log(SR4_LOG_DEBUG, "ui: substituted '%s' (%u -> %u bytes)",
                chunkname, (unsigned)old_sz, (unsigned)new_sz);
    }
}

/* Replacement for luaL_loadbuffer(L, buff, sz, name). Same result codes as
 * Lua 5.1 (0 = compiled, non-zero = error status). Never lets a C++ exception
 * escape (plain C code, only Lua C API calls). */
static int __cdecl ui_lua_loadbuffer_hook(void *L, const char *buff, size_t sz, const char *name) {
    Sr4LuaLoadS ld;
    const unsigned char *repl = NULL;
    size_t repl_len = 0;
    int idx = -1;

    if (L && name) {
        idx = ui_match_script(name, &repl, &repl_len);
        if (idx >= 0 && repl && repl_len > 0 && repl_len <= 0x7FFFFFFFu) {
            ui_register_bridge(L);
            ui_log_patch_use(idx, name, sz, repl_len);
            buff = (const char *)repl;
            sz = repl_len;
        } else if (sr4_log_verbose()) {
            sr4_log(SR4_LOG_DEBUG, "ui: load '%s' (%u bytes) passed through", name, (unsigned)sz);
        }
    }
    if (!g_ui.lua_load || !g_ui.lua_reader) return 3; /* LUA_ERRSYNTAX; unreachable once installed */
    ld.s = buff;
    ld.size = sz;
    return g_ui.lua_load(L, g_ui.lua_reader, &ld, name);
}

/* ============================================================ install */

static int ui_check_image_bytes(unsigned char *base, unsigned int rva, const unsigned char *expect, size_t len) {
    const IMAGE_DOS_HEADER *dos;
    const IMAGE_NT_HEADERS64 *nt;
    if (!base) return 0;
    dos = (const IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
    if (dos->e_lfanew <= 0 || dos->e_lfanew > 0x1000) return 0;
    nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE) return 0;
    if (nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return 0;
    if ((unsigned long long)rva + (unsigned long long)len > (unsigned long long)nt->OptionalHeader.SizeOfImage) return 0;
    return memcmp(base + rva, expect, len) == 0;
}

static void ui_resolve_eos_id_api(void) {
    void **slot = NULL;
    void *fn = NULL;
    unsigned int rva = 0;
    g_ui.puid_from_string = NULL;
    g_ui.puid_to_string = NULL;
    g_ui.puid_is_valid = NULL;
    if (sr4_iat_find_main_import(L"EOSSDK-Win64-Shipping.dll", "EOS_ProductUserId_FromString", &slot, &fn, &rva))
        g_ui.puid_from_string = (fn_puid_fromstring)fn;
    slot = NULL; fn = NULL; rva = 0;
    if (sr4_iat_find_main_import(L"EOSSDK-Win64-Shipping.dll", "EOS_ProductUserId_ToString", &slot, &fn, &rva))
        g_ui.puid_to_string = (fn_puid_tostring)fn;
    slot = NULL; fn = NULL; rva = 0;
    if (sr4_iat_find_main_import(L"EOSSDK-Win64-Shipping.dll", "EOS_ProductUserId_IsValid", &slot, &fn, &rva))
        g_ui.puid_is_valid = (fn_puid_isvalid)fn;
    if (!g_ui.puid_from_string || !g_ui.puid_to_string || !g_ui.puid_is_valid) {
        sr4_log(SR4_LOG_DEBUG, "ui: EOS ProductUserId imports incomplete (from=%d to=%d valid=%d)",
                g_ui.puid_from_string != NULL, g_ui.puid_to_string != NULL, g_ui.puid_is_valid != NULL);
    }
}

static int ui_patch_epicstore(unsigned char *base) {
    unsigned char *site = base + SR4_UI_RVA_EPICSTORE;
    DWORD old_prot = 0, tmp_prot = 0;
    if (!ui_check_image_bytes(base, SR4_UI_RVA_EPICSTORE, k_epicstore_bytes, sizeof(k_epicstore_bytes))) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patch skipped (unexpected bytes at rva 0x%x)",
                (unsigned)SR4_UI_RVA_EPICSTORE);
        return 0;
    }
    if (!VirtualProtect(site + 0xF, 1, PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patch FAILED (VirtualProtect err %lu)",
                (unsigned long)GetLastError());
        return 0;
    }
    *(volatile unsigned char *)(site + 0xF) = 0x00;
    FlushInstructionCache(GetCurrentProcess(), site + 0xF, 1);
    VirtualProtect(site + 0xF, 1, old_prot, &tmp_prot);
    if (site[0xF] != 0x00) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patch FAILED (write verification)");
        return 0;
    }
    sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patched to false (STEAM mode; byte at rva 0x%x)",
            (unsigned)(SR4_UI_RVA_EPICSTORE + 0xFu));
    return 1;
}

int sr4_ui_installed(void) {
    return g_ui.installed ? 1 : 0;
}

int sr4_ui_install(void) {
    unsigned char *base;
    int steam_mode, i;

    if (g_ui.installed) return 1;
    base = (unsigned char *)GetModuleHandleW(NULL);
    if (!base) {
        sr4_log(SR4_LOG_INFO, "ui: FAILED (no main module); UI left unmodified");
        return 0;
    }
    if (!ui_check_image_bytes(base, SR4_UI_RVA_LOADBUFFER, k_loadbuffer_bytes, sizeof(k_loadbuffer_bytes))) {
        sr4_log(SR4_LOG_INFO, "ui: FAILED (luaL_loadbuffer bytes mismatch at rva 0x%x); UI left unmodified",
                (unsigned)SR4_UI_RVA_LOADBUFFER);
        return 0;
    }
    for (i = 0; i < SR4_UI_SCRIPT_COUNT; i++) {
        if (!g_ui_scripts[i].data || !g_ui_scripts[i].len || *g_ui_scripts[i].len == 0) {
            sr4_log(SR4_LOG_INFO, "ui: FAILED (embedded script %s missing); UI left unmodified",
                    g_ui_scripts[i].cname);
            return 0;
        }
    }

    steam_mode = (InterlockedCompareExchange(&g_sr4_backend, 0, 0) == SR4_BACKEND_STEAM) ? 1 : 0;

    /* Wire every API pointer before the detour can be entered from any thread. */
    memset(&g_ui, 0, sizeof(g_ui));
    g_ui.base = base;
    g_ui.steam_mode = steam_mode;
    g_ui.lua_load = (fn_lua_load)(void *)(base + SR4_UI_RVA_LUALOAD);
    g_ui.lua_reader = (void *)(base + SR4_UI_RVA_LOADS_READER);
    g_ui.gettop = (fn_lua_gettop)(void *)(base + SR4_UI_RVA_GETTOP);
    g_ui.settop = (fn_lua_settop)(void *)(base + SR4_UI_RVA_SETTOP);
    g_ui.pushboolean = (fn_lua_pushboolean)(void *)(base + SR4_UI_RVA_PUSHBOOLEAN);
    g_ui.pushcclosure = (fn_lua_pushcclosure)(void *)(base + SR4_UI_RVA_PUSHCCLOSURE);
    g_ui.pushinteger = (fn_lua_pushinteger)(void *)(base + SR4_UI_RVA_PUSHINTEGER);
    g_ui.pushstring = (fn_lua_pushstring)(void *)(base + SR4_UI_RVA_PUSHSTRING);
    g_ui.tolstring = (fn_lua_tolstring)(void *)(base + SR4_UI_RVA_TOLSTRING);
    g_ui.type = (fn_lua_type)(void *)(base + SR4_UI_RVA_TYPE);
    g_ui.rawget = (fn_lua_rawget)(void *)(base + SR4_UI_RVA_RAWGET);
    g_ui.rawset = (fn_lua_rawset)(void *)(base + SR4_UI_RVA_RAWSET);
    ui_resolve_eos_id_api();
    InterlockedExchange(&g_patch_loaded_mask, 0);
    g_ui.installed = 1;

    /* luaL_loadbuffer detour */
    {
        unsigned char *site = base + SR4_UI_RVA_LOADBUFFER;
        unsigned char code[14];
        size_t patch_len;
        intptr_t hook_addr = (intptr_t)(void *)&ui_lua_loadbuffer_hook;
        int64_t delta = (int64_t)hook_addr - (int64_t)(intptr_t)(site + 5);
        DWORD old_prot = 0, tmp_prot = 0;

        if (delta >= (int64_t)INT32_MIN && delta <= (int64_t)INT32_MAX) {
            int32_t rel = (int32_t)delta;
            code[0] = 0xE9;
            memcpy(code + 1, &rel, 4);
            patch_len = 5;
        } else {
            uint64_t abs_addr = (uint64_t)(uintptr_t)hook_addr;
            code[0] = 0xFF;
            code[1] = 0x25;
            code[2] = 0; code[3] = 0; code[4] = 0; code[5] = 0;
            memcpy(code + 6, &abs_addr, 8);
            patch_len = 14;
        }
        if (!VirtualProtect(site, patch_len, PAGE_EXECUTE_READWRITE, &old_prot)) {
            sr4_log(SR4_LOG_INFO, "ui: FAILED (VirtualProtect at rva 0x%x, err %lu); UI left unmodified",
                    (unsigned)SR4_UI_RVA_LOADBUFFER, (unsigned long)GetLastError());
            g_ui.installed = 0;
            return 0;
        }
        memcpy(site, code, patch_len);
        FlushInstructionCache(GetCurrentProcess(), site, patch_len);
        VirtualProtect(site, patch_len, old_prot, &tmp_prot);
        if (memcmp(site, code, patch_len) != 0) {
            DWORD p = 0;
            if (VirtualProtect(site, patch_len, PAGE_EXECUTE_READWRITE, &p)) {
                memcpy(site, k_loadbuffer_bytes, patch_len);
                FlushInstructionCache(GetCurrentProcess(), site, patch_len);
                VirtualProtect(site, patch_len, old_prot, &p);
            }
            sr4_log(SR4_LOG_INFO, "ui: FAILED (detour write verification failed at rva 0x%x); UI left unmodified",
                    (unsigned)SR4_UI_RVA_LOADBUFFER);
            g_ui.installed = 0;
            return 0;
        }
        g_ui.hook_kind = (patch_len == 5) ? 5 : 14;
    }

    sr4_log(SR4_LOG_INFO, "ui: luaL_loadbuffer detour active at rva 0x%x (%s), %d embedded Lua scripts",
            (unsigned)SR4_UI_RVA_LOADBUFFER,
            g_ui.hook_kind == 5 ? "5-byte rel32 jmp" : "14-byte abs jmp",
            SR4_UI_SCRIPT_COUNT);

    if (steam_mode) {
        (void)ui_patch_epicstore(base);
    } else {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore left unchanged (EOS passthrough mode)");
    }
    sr4_log(SR4_LOG_INFO, "ui: sr4fix_* bridge ready (%d functions, registered raw into globals per patched-script load)",
            SR4_BRIDGE_FN_COUNT);
    return 1;
}

/* ============================================================ offline test hooks */

#ifdef SR4_SELFTEST
void sr4_ui_test_set_puid_funcs(void *(*from_string)(const char *), int (*is_valid)(void *)) {
    g_test_from_string = from_string;
    g_test_is_valid = is_valid;
}

int sr4_ui_test_match(const char *chunkname) {
    return ui_match_script(chunkname, NULL, NULL);
}

int sr4_ui_test_parse_tag(const char *s, unsigned long long *out) {
    uint64_t v = 0;
    if (!s || !out) return 0;
    if (!ui_parse_u64_dec(s, strlen(s), &v)) return 0;
    *out = (unsigned long long)v;
    return 1;
}

int sr4_ui_test_parse_connect(const char *rp, unsigned long long *puid_out, int *flag_out) {
    void *h = NULL;
    int flag = 0;
    if (!ui_parse_connect(rp, &h, &flag)) return 0;
    if (puid_out) *puid_out = (unsigned long long)(uintptr_t)h;
    if (flag_out) *flag_out = flag;
    return 1;
}

int sr4_ui_test_gameid_matches(uint64_t gameid, uint32_t appid) {
    return (gameid != 0 && ((uint32_t)gameid & 0xFFFFFFu) == appid) ? 1 : 0;
}

int sr4_ui_test_label(const char *in, int in_len, const char *suffix, unsigned char *out, int cap) {
    int total;
    if (!out || cap <= 0) return 0;
    if (in_len < 0) in_len = in ? (int)strlen(in) : 0;
    total = ui_label_build(in, (size_t)in_len, suffix, (char *)out, cap);
    return total > 0 ? total - 1 : 0; /* C string length (excludes NUL) */
}
#endif /* SR4_SELFTEST */
