/*
 * sr4_ui.c - runtime Lua UI layer for the combined Steam/EOS online fix.
 *
 * What this file does (all in memory, build-locked to sr_hv.exe 10919019):
 *
 * 1. Detours luaL_loadbuffer (RVA 0xD04110) with a 5-byte rel32 jmp (14-byte
 *    absolute jmp fallback if the DLL is ever mapped >2 GiB away). The detour
 *    re-implements the original 36-byte wrapper (lua_load 0xD02200 + LoadS
 *    reader 0xD03240) and, when the chunkname basename matches one of the
 *    eleven embedded interface scripts (case-insensitive, optional ".lua"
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
 *   sr4fix_trl(en, uk)            -> string: custom UI text for the live
 *                                    language (uk/official/auto->engine; en
 *                                    fallback)
 *   sr4fix_cfg_set(key, value)    -> boolean (update + save sr4fix.ini;
 *                                    mode also applies live or is refused)
 *   sr4fix_lang_live_ok()         -> boolean: last [ui] language live engine
 *                                    switch succeeded (0 = restart required
 *                                    for native menus; value still saved)
 *   sr4fix_loc_epoch()            -> number: increments after each successful
 *                                    post-load refresh (deferred UI relayout)
 *   sr4fix_label(name[, suffix])  -> VINT compact-wide blob string: widens
 *                                    UTF-8 / decodes existing 0x81 blobs,
 *                                    repairs UTF-8-bytes-widened mojibake,
 *                                    optionally appends an ASCII suffix (e.g.
 *                                    " (Steam)"), then re-encodes. Used for
 *                                    friend-row labels so Cyrillic names
 *                                    render as real UTF-16 instead of the
 *                                    game's "C"-locale 1:1 widening.
 *   sr4fix_coop_info(text)        -> no results: sets the persistent bottom
 *                                    info/help line (plain UTF-8, DirectWrite
 *                                    overlay drawn every Present on top of the
 *                                    frame; "" hides it). Used by the compact
 *                                    pause CO-OP screen for the row description.
 *   sr4fix_search_begin(x,y,w,placeholder) -> no results: show the inline
 *                                    Unicode friend-search box on the overlay
 *                                    (design-space geometry as strings or
 *                                    numbers), clear the query and capture
 *                                    typing through Raw Input.
 *   sr4fix_search_show(x,y,w,placeholder)  -> keep the current query, update
 *                                    geometry/placeholder (list redraws).
 *   sr4fix_search_end()                   -> hide box and clear the query.
 *   sr4fix_search_revision()              -> increasing number on query edits.
 *   sr4fix_search_has_query()             -> boolean (non-empty query).
 *   sr4fix_search_query()                 -> UTF-8 query (status/debug).
 *   sr4fix_search_match(name)             -> boolean case-insensitive Unicode
 *                                    substring match of the query in name.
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
#include <stdlib.h>

#include "sr4_ui.h"
#include "sr4_ui_lua_data.h"
#include "sr4_ui_i18n.h"
#include "sr4_online.h"
#include "sr4_iat.h"
#include "sr4_config.h"
#include "sr4_loc.h"
#include "sr4_unicode.h"
#include "sr4_uk_text.h"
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
#define SR4_UI_RVA_EOS_PLATFORM    0x6710A10u /* g_EOSPlatform (EOS_HPlatform) */
#define SR4_UI_RVA_EPIC_ACCOUNT    0x63CB6B8u /* local EOS_EpicAccountId (passthrough auth) */

#define SR4_UI_APPID               206420u    /* Saints Row IV Steam AppID */
#define SR4_UI_EOS_PRODUCT_ID      "e23e8f23ec064c6d8b1640167606fac5" /* SR4 EOS product id */
#define SR4_LUA_GLOBALSINDEX       (-10002)
#define SR4_LUA_TFUNCTION          6
#define SR4_UI_SCRIPT_MAX          16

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
    { "pause_options_menu",        sr4_lua_pause_options_menu_lua,        &sr4_lua_pause_options_menu_lua_len },
    { "pause_options_difficulty",  sr4_lua_pause_options_difficulty_lua,  &sr4_lua_pause_options_difficulty_lua_len },
    { "dialog",                    sr4_lua_dialog_lua,                    &sr4_lua_dialog_lua_len },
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

/* Live backend read: a mid-session [online] mode switch updates g_sr4_backend
 * (sr4_display_fix.c live_mode_switch), so every branch below must read it
 * instead of a value latched at install time. */
static int ui_steam_mode_live(void) {
    return InterlockedCompareExchange(&g_sr4_backend, 0, 0) == SR4_BACKEND_STEAM ? 1 : 0;
}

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

/* ============================================================ EOS-direct friends (Epic passthrough)
 *
 * In EOS passthrough mode the game keeps calling legacy Steam friend paths
 * for its native invite/join responder (the native pool ends up holding the
 * local Steam friends, not Epic friends).  Instead of relying on that, the
 * bridge below talks to the real EOSSDK-Win64-Shipping.dll loaded by the game
 * (Epic backend only; in STEAM shim mode there is no real EOS module and
 * sr4fix_epic_available() reports false, so Lua falls back to its native
 * path).  Verified layouts/signatures are documented in
 * D:\sr4-re\reports\eos_shim_spec.md and IMPL_NOTES.md. */

typedef struct Sr4EosOptsFriends {
    int32_t ApiVersion; int32_t _pad;
    void *LocalUserId;
} Sr4EosOptsFriends;

typedef struct Sr4EosOptsFriendIndex {
    int32_t ApiVersion; int32_t _pad;
    void *LocalUserId;
    int32_t Index; int32_t _pad2;
} Sr4EosOptsFriendIndex;

typedef struct Sr4EosOptsTarget {
    int32_t ApiVersion; int32_t _pad;
    void *LocalUserId;
    void *TargetUserId;
} Sr4EosOptsTarget;

typedef struct Sr4EosOptsExtMapping {
    int32_t ApiVersion; int32_t _pad;
    void *LocalUserId;
    int32_t AccountIdType; int32_t _pad2;
    const char *AccountId;
} Sr4EosOptsExtMapping;

typedef struct Sr4EosOptsQueryExtMappings {
    int32_t ApiVersion; int32_t _pad;
    void *LocalUserId;
    int32_t AccountIdType; int32_t _pad2;
    const char *const *AccountIds;
    uint32_t Count; uint32_t _pad3;
} Sr4EosOptsQueryExtMappings;

typedef struct Sr4EosOptsSendInvite {
    int32_t ApiVersion; int32_t _pad;
    const char *SessionName;
    void *LocalUserId;
    void *TargetUserId;
} Sr4EosOptsSendInvite;

typedef void (__cdecl *fn_eos_simple_cb)(const void *info);
typedef int32_t (__cdecl *fn_eos_query_friends)(void *h, const Sr4EosOptsFriends *opts, void *cd, fn_eos_simple_cb cb);
typedef int32_t (__cdecl *fn_eos_get_friends_count)(void *h, const Sr4EosOptsFriends *opts);
typedef void *(__cdecl *fn_eos_get_friend_at_index)(void *h, const Sr4EosOptsFriendIndex *opts);
typedef int32_t (__cdecl *fn_eos_get_friend_status)(void *h, const Sr4EosOptsTarget *opts);
typedef int32_t (__cdecl *fn_eos_query_user_info)(void *h, const Sr4EosOptsTarget *opts, void *cd, fn_eos_simple_cb cb);
typedef int32_t (__cdecl *fn_eos_copy_user_info)(void *h, const Sr4EosOptsTarget *opts, void **out_info);
typedef void (__cdecl *fn_eos_info_release)(void *info);
typedef int32_t (__cdecl *fn_eos_has_presence)(void *h, const Sr4EosOptsTarget *opts);
typedef int32_t (__cdecl *fn_eos_copy_presence)(void *h, const Sr4EosOptsTarget *opts, void **out_info);
typedef void *(__cdecl *fn_eos_get_ext_mapping)(void *h, const Sr4EosOptsExtMapping *opts);
typedef int32_t (__cdecl *fn_eos_query_ext_mappings)(void *h, const Sr4EosOptsQueryExtMappings *opts, void *cd, fn_eos_simple_cb cb);
typedef int32_t (__cdecl *fn_eos_send_invite)(void *h, const Sr4EosOptsSendInvite *opts, void *cd, fn_eos_simple_cb cb);
typedef int32_t (__cdecl *fn_eos_id_to_string)(void *id, char *out, int32_t *len);
typedef int32_t (__cdecl *fn_eos_id_is_valid)(void *id);
typedef void *(__cdecl *fn_eos_id_from_string)(const char *s);
typedef void *(__cdecl *fn_eos_get_iface)(void *platform);

#define UI_EOS_NAME_CACHE   128
#define UI_EOS_NAME_LEN     128
#define UI_EOS_MAPPING_MAX  100

typedef struct UiEosNameEntry {
    char id[40];
    char name[UI_EOS_NAME_LEN];
    ULONGLONG info_tick;   /* last QueryUserInfo request (ms) */
} UiEosNameEntry;

typedef struct Sr4UiEos {
    LONG state;            /* 0 = unresolved, 1 = exports ok, 2 = resolve failed */
    HMODULE mod;
    fn_eos_get_iface GetFriendsIface;
    fn_eos_get_iface GetUserInfoIface;
    fn_eos_get_iface GetPresenceIface;
    fn_eos_get_iface GetConnectIface;
    fn_eos_get_iface GetSessionsIface;
    fn_eos_query_friends QueryFriends;
    fn_eos_get_friends_count GetFriendsCount;
    fn_eos_get_friend_at_index GetFriendAtIndex;
    fn_eos_get_friend_status GetStatus;
    fn_eos_query_user_info QueryUserInfo;
    fn_eos_copy_user_info CopyUserInfo;
    fn_eos_info_release UserInfoRelease;
    fn_eos_has_presence HasPresence;
    fn_eos_copy_presence CopyPresence;
    fn_eos_info_release PresenceInfoRelease;
    fn_eos_get_ext_mapping GetExternalAccountMapping;
    fn_eos_query_ext_mappings QueryExternalAccountMappings;
    fn_eos_send_invite SendInvite;
    fn_eos_id_to_string EpicIdToString;
    fn_eos_id_is_valid EpicIdIsValid;
    fn_eos_id_from_string EpicIdFromString;
    int friends_updated;   /* QueryFriends callback fired; defer follow-up queries */
    int friends_queried;   /* at least one QueryFriends callback succeeded */
    int names_pending;     /* display names still missing for some EOS friends */
    ULONGLONG last_query;
    ULONGLONG last_followup;
    ULONGLONG last_mapping_query;
    ULONGLONG names_wait_start;
    int name_count;
    UiEosNameEntry names[UI_EOS_NAME_CACHE];
} Sr4UiEos;

typedef struct Sr4UiEosCtx {
    void *platform;
    void *account;   /* local EOS_EpicAccountId */
    void *puid;      /* local EOS_ProductUserId */
    void *friends;
    void *userinfo;
    void *presence;
    void *connect;
    void *sessions;
} Sr4UiEosCtx;

static Sr4UiEos g_ui_eos;
static SRWLOCK g_ui_eos_lock = SRWLOCK_INIT;

static int32_t ui_read_i32(const unsigned char *p) {
    int32_t v = 0;
    memcpy(&v, p, sizeof(v));
    return v;
}

static const char *ui_read_strptr(const unsigned char *p) {
    const char *v = NULL;
    memcpy(&v, p, sizeof(v));
    return v;
}

#define SR4_UI_EOS_LOAD(field, type, name) \
    do { \
        s->field = (type)(void *)GetProcAddress(s->mod, name); \
        if (!s->field) { \
            sr4_log(SR4_LOG_DEBUG, "ui: EOSSDK missing export %s", name); \
            ok = 0; \
        } \
    } while (0)

static int ui_eos_resolve_exports(Sr4UiEos *s) {
    int ok = 1;
    memset(s, 0, sizeof(*s));
    s->mod = GetModuleHandleA("EOSSDK-Win64-Shipping.dll");
    if (!s->mod) return 0;
    SR4_UI_EOS_LOAD(GetFriendsIface, fn_eos_get_iface, "EOS_Platform_GetFriendsInterface");
    SR4_UI_EOS_LOAD(GetUserInfoIface, fn_eos_get_iface, "EOS_Platform_GetUserInfoInterface");
    SR4_UI_EOS_LOAD(GetPresenceIface, fn_eos_get_iface, "EOS_Platform_GetPresenceInterface");
    SR4_UI_EOS_LOAD(GetConnectIface, fn_eos_get_iface, "EOS_Platform_GetConnectInterface");
    SR4_UI_EOS_LOAD(GetSessionsIface, fn_eos_get_iface, "EOS_Platform_GetSessionsInterface");
    SR4_UI_EOS_LOAD(QueryFriends, fn_eos_query_friends, "EOS_Friends_QueryFriends");
    SR4_UI_EOS_LOAD(GetFriendsCount, fn_eos_get_friends_count, "EOS_Friends_GetFriendsCount");
    SR4_UI_EOS_LOAD(GetFriendAtIndex, fn_eos_get_friend_at_index, "EOS_Friends_GetFriendAtIndex");
    SR4_UI_EOS_LOAD(GetStatus, fn_eos_get_friend_status, "EOS_Friends_GetStatus");
    SR4_UI_EOS_LOAD(QueryUserInfo, fn_eos_query_user_info, "EOS_UserInfo_QueryUserInfo");
    SR4_UI_EOS_LOAD(CopyUserInfo, fn_eos_copy_user_info, "EOS_UserInfo_CopyUserInfo");
    SR4_UI_EOS_LOAD(UserInfoRelease, fn_eos_info_release, "EOS_UserInfo_Release");
    SR4_UI_EOS_LOAD(HasPresence, fn_eos_has_presence, "EOS_Presence_HasPresence");
    SR4_UI_EOS_LOAD(CopyPresence, fn_eos_copy_presence, "EOS_Presence_CopyPresence");
    SR4_UI_EOS_LOAD(PresenceInfoRelease, fn_eos_info_release, "EOS_Presence_Info_Release");
    SR4_UI_EOS_LOAD(GetExternalAccountMapping, fn_eos_get_ext_mapping, "EOS_Connect_GetExternalAccountMapping");
    SR4_UI_EOS_LOAD(QueryExternalAccountMappings, fn_eos_query_ext_mappings, "EOS_Connect_QueryExternalAccountMappings");
    SR4_UI_EOS_LOAD(SendInvite, fn_eos_send_invite, "EOS_Sessions_SendInvite");
    SR4_UI_EOS_LOAD(EpicIdToString, fn_eos_id_to_string, "EOS_EpicAccountId_ToString");
    SR4_UI_EOS_LOAD(EpicIdIsValid, fn_eos_id_is_valid, "EOS_EpicAccountId_IsValid");
    SR4_UI_EOS_LOAD(EpicIdFromString, fn_eos_id_from_string, "EOS_EpicAccountId_FromString");
    return ok;
}
#undef SR4_UI_EOS_LOAD

static Sr4UiEos *ui_eos_exports(void) {
    Sr4UiEos *s = &g_ui_eos;
    int ok;
    AcquireSRWLockExclusive(&g_ui_eos_lock);
    if (s->state == 0) {
        s->state = ui_eos_resolve_exports(s) ? 1 : 2;
        if (s->state == 2) {
            sr4_log(SR4_LOG_DEBUG, "ui: EOSSDK-Win64-Shipping.dll export resolution failed; Epic friend bridge disabled");
        }
    }
    ok = (s->state == 1);
    ReleaseSRWLockExclusive(&g_ui_eos_lock);
    return ok ? s : NULL;
}

static int ui_eos_ctx(Sr4UiEos *s, Sr4UiEosCtx *ctx) {
    void *platform, *account, *puid;
    static LONG warned;
    if (!s || !ctx || !g_ui.base || ui_steam_mode_live()) return 0;
    platform = *(void * volatile *)(g_ui.base + SR4_UI_RVA_EOS_PLATFORM);
    account = *(void * volatile *)(g_ui.base + SR4_UI_RVA_EPIC_ACCOUNT);
    puid = *(void * volatile *)(g_ui.base + SR4_UI_RVA_LOCAL_PUID);
    if (!platform || !account || !puid) {
        if (InterlockedCompareExchange(&warned, 1, 0) == 0) {
            sr4_log(SR4_LOG_DEBUG, "ui: EOS bridge context not ready (platform=%08x account=%08x puid=%08x)",
                    (unsigned)((uintptr_t)platform & 0xFFFFFFFFu),
                    (unsigned)((uintptr_t)account & 0xFFFFFFFFu),
                    (unsigned)((uintptr_t)puid & 0xFFFFFFFFu));
        }
        return 0;
    }
    if (!s->EpicIdIsValid(account)) return 0;
    if (!ui_eos_puid_is_valid(puid)) return 0;
    memset(ctx, 0, sizeof(*ctx));
    ctx->platform = platform;
    ctx->account = account;
    ctx->puid = puid;
    ctx->friends = s->GetFriendsIface(platform);
    ctx->userinfo = s->GetUserInfoIface(platform);
    ctx->presence = s->GetPresenceIface(platform);
    ctx->connect = s->GetConnectIface(platform);
    ctx->sessions = s->GetSessionsIface(platform);
    if (!ctx->friends || !ctx->userinfo || !ctx->presence || !ctx->connect || !ctx->sessions) return 0;
    return 1;
}

static int ui_eos_id_to_cstr(Sr4UiEos *s, void *id, char *buf, int cap) {
    int32_t len;
    if (!s || !id || !buf || cap <= 0) return 0;
    buf[0] = 0;
    len = (int32_t)cap;
    if (s->EpicIdToString(id, buf, &len) != 0) {
        buf[0] = 0;
        return 0;
    }
    buf[cap - 1] = 0;
    return buf[0] ? 1 : 0;
}

static UiEosNameEntry *ui_eos_cache_find(Sr4UiEos *s, const char *id) {
    int i;
    if (!s || !id) return NULL;
    for (i = 0; i < s->name_count; i++) {
        if (strcmp(s->names[i].id, id) == 0) return &s->names[i];
    }
    return NULL;
}

static UiEosNameEntry *ui_eos_cache_add(Sr4UiEos *s, const char *id) {
    UiEosNameEntry *e = ui_eos_cache_find(s, id);
    if (e) return e;
    if (s->name_count >= UI_EOS_NAME_CACHE || strlen(id) >= sizeof(s->names[0].id)) return NULL;
    e = &s->names[s->name_count++];
    memset(e, 0, sizeof(*e));
    strncpy(e->id, id, sizeof(e->id) - 1);
    return e;
}

static void __cdecl ui_eos_friends_query_done(const void *info) {
    int32_t rc = info ? ui_read_i32((const unsigned char *)info) : -1;
    if (rc == 0) {
        g_ui_eos.friends_updated = 1;
        g_ui_eos.friends_queried = 1;
    }
    sr4_log(SR4_LOG_DEBUG, "ui: EOS_Friends_QueryFriends completed (result=%d)", (int)rc);
}

static void __cdecl ui_eos_user_info_done(const void *info) {
    int32_t rc = info ? ui_read_i32((const unsigned char *)info) : -1;
    if (rc != 0) {
        sr4_log(SR4_LOG_DEBUG, "ui: EOS_UserInfo_QueryUserInfo completed with error (result=%d)", (int)rc);
    }
}

static void __cdecl ui_eos_ext_mappings_done(const void *info) {
    int32_t rc = info ? ui_read_i32((const unsigned char *)info) : -1;
    sr4_log(SR4_LOG_DEBUG, "ui: EOS_Connect_QueryExternalAccountMappings completed (result=%d)", (int)rc);
}

static void __cdecl ui_eos_send_invite_done(const void *info) {
    int32_t rc = info ? ui_read_i32((const unsigned char *)info) : -1;
    sr4_log(SR4_LOG_INFO, "ui: EOS_Sessions_SendInvite completed (result=%d)", (int)rc);
}

static void ui_eos_request_query(Sr4UiEos *s, Sr4UiEosCtx *ctx, int force) {
    ULONGLONG now = GetTickCount64();
    Sr4EosOptsFriends opts;
    int32_t rc;
    if (!force && g_ui_eos.last_query != 0 && now - g_ui_eos.last_query < 4000) return;
    g_ui_eos.last_query = now;
    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = ctx->account;
    rc = s->QueryFriends(ctx->friends, &opts, NULL, ui_eos_friends_query_done);
    sr4_log(SR4_LOG_DEBUG, "ui: EOS_Friends_QueryFriends requested (rc=%d)", (int)rc);
}

static void ui_eos_request_user_info(Sr4UiEos *s, Sr4UiEosCtx *ctx, void *target, const char *id) {
    UiEosNameEntry *e;
    ULONGLONG now = GetTickCount64();
    Sr4EosOptsTarget opts;
    if (!target || !id || !id[0]) return;
    e = ui_eos_cache_add(s, id);
    if (e && e->info_tick != 0 && now - e->info_tick < 15000) return;
    if (e) e->info_tick = now ? now : 1;
    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = ctx->account;
    opts.TargetUserId = target;
    (void)s->QueryUserInfo(ctx->userinfo, &opts, NULL, ui_eos_user_info_done);
}

/* Fills out with the display name. Returns 1 when a real name was found (and
 * refreshes the cache); returns 0 and queues QueryUserInfo on a cache miss. */
static int ui_eos_get_display_name(Sr4UiEos *s, Sr4UiEosCtx *ctx, void *target, const char *id,
                                   char *out, int cap) {
    void *info = NULL;
    Sr4EosOptsTarget opts;
    UiEosNameEntry *e;
    const char *dn;
    out[0] = 0;
    opts.ApiVersion = 3;
    opts._pad = 0;
    opts.LocalUserId = ctx->account;
    opts.TargetUserId = target;
    if (s->CopyUserInfo(ctx->userinfo, &opts, &info) == 0 && info) {
        dn = ui_read_strptr((const unsigned char *)info + 0x18);
        if (dn && dn[0]) {
            strncpy(out, dn, (size_t)cap - 1);
            out[cap - 1] = 0;
        }
        s->UserInfoRelease(info);
    }
    if (out[0]) {
        e = ui_eos_cache_add(s, id);
        if (e) {
            strncpy(e->name, out, sizeof(e->name) - 1);
            e->name[sizeof(e->name) - 1] = 0;
        }
        return 1;
    }
    e = ui_eos_cache_find(s, id);
    if (e && e->name[0]) {
        strncpy(out, e->name, (size_t)cap - 1);
        out[cap - 1] = 0;
        return 1;
    }
    ui_eos_request_user_info(s, ctx, target, id);
    return 0;
}

/* Reads presence for one Epic friend. online = presence Status != 0;
 * playing = presence belongs to SR4 (ProductId match); joinable = SR4
 * presence carries the "joinable" record with a non-zero value. */
static void ui_eos_get_presence(Sr4UiEos *s, Sr4UiEosCtx *ctx, void *target,
                                int *online, int *playing, int *joinable) {
    Sr4EosOptsTarget opts;
    int32_t has;
    void *info = NULL;
    *online = 0;
    *playing = 0;
    *joinable = 0;
    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = ctx->account;
    opts.TargetUserId = target;
    has = s->HasPresence(ctx->presence, &opts);
    if (!has) return;
    opts.ApiVersion = 3;
    if (s->CopyPresence(ctx->presence, &opts, &info) != 0 || !info) return;
    if (ui_read_i32((const unsigned char *)info + 4) != 0) {
        const char *pid = ui_read_strptr((const unsigned char *)info + 0x10);
        *online = 1;
        if (pid && strcmp(pid, SR4_UI_EOS_PRODUCT_ID) == 0) {
            int32_t count = ui_read_i32((const unsigned char *)info + 0x30);
            const char *records = ui_read_strptr((const unsigned char *)info + 0x38);
            int i;
            *playing = 1;
            if (records && count > 0 && count <= 128) {
                for (i = 0; i < count; i++) {
                    const unsigned char *rec = (const unsigned char *)records + (size_t)i * 0x18u;
                    const char *key = ui_read_strptr(rec + 8);
                    const char *val = ui_read_strptr(rec + 0x10);
                    if (key && _stricmp(key, "joinable") == 0) {
                        if (val && val[0] && strcmp(val, "0") != 0) *joinable = 1;
                        break;
                    }
                }
            }
        }
    }
    s->PresenceInfoRelease(info);
}

/* Queries PUID mappings for the current EOS friends (async, throttled) so a
 * later invite/join can resolve the friend's ProductUserId synchronously. */
static void ui_eos_request_mappings(Sr4UiEos *s, Sr4UiEosCtx *ctx, int force) {
    static char ids[UI_EOS_MAPPING_MAX][40];
    static const char *ptrs[UI_EOS_MAPPING_MAX];
    ULONGLONG now = GetTickCount64();
    Sr4EosOptsFriends fopts;
    Sr4EosOptsQueryExtMappings qopts;
    int32_t count, i, n = 0;
    if (!ctx->connect || g_ui.base == NULL) return;
    if (!force && g_ui_eos.last_mapping_query != 0 && now - g_ui_eos.last_mapping_query < 10000) return;
    g_ui_eos.last_mapping_query = now ? now : 1;
    fopts.ApiVersion = 1;
    fopts._pad = 0;
    fopts.LocalUserId = ctx->account;
    count = s->GetFriendsCount(ctx->friends, &fopts);
    if (count <= 0) return;
    if (count > UI_EOS_MAPPING_MAX) count = UI_EOS_MAPPING_MAX;
    for (i = 0; i < count; i++) {
        Sr4EosOptsFriendIndex fopts2;
        void *target;
        fopts2.ApiVersion = 1;
        fopts2._pad = 0;
        fopts2.LocalUserId = ctx->account;
        fopts2.Index = i;
        fopts2._pad2 = 0;
        target = s->GetFriendAtIndex(ctx->friends, &fopts2);
        if (!target || !s->EpicIdIsValid(target)) continue;
        if (!ui_eos_id_to_cstr(s, target, ids[n], (int)sizeof(ids[n]))) continue;
        ptrs[n] = ids[n];
        n++;
    }
    if (n <= 0) return;
    qopts.ApiVersion = 1;
    qopts._pad = 0;
    qopts.LocalUserId = ctx->puid;
    qopts.AccountIdType = 0; /* Epic account id -> ProductUserId */
    qopts._pad2 = 0;
    qopts.AccountIds = ptrs;
    qopts.Count = (uint32_t)n;
    qopts._pad3 = 0;
    (void)s->QueryExternalAccountMappings(ctx->connect, &qopts, NULL, ui_eos_ext_mappings_done);
    sr4_log(SR4_LOG_DEBUG, "ui: EOS external account mapping query requested for %d friends", (int)n);
}

static void ui_eos_followups(Sr4UiEos *s, Sr4UiEosCtx *ctx) {
    Sr4EosOptsFriends fopts;
    int32_t count, i;
    int pending = 0;
    fopts.ApiVersion = 1;
    fopts._pad = 0;
    fopts.LocalUserId = ctx->account;
    count = s->GetFriendsCount(ctx->friends, &fopts);
    if (count > UI_EOS_NAME_CACHE) count = UI_EOS_NAME_CACHE;
    for (i = 0; i < count; i++) {
        Sr4EosOptsFriendIndex fopts2;
        char id[40];
        char name[UI_EOS_NAME_LEN];
        void *target;
        fopts2.ApiVersion = 1;
        fopts2._pad = 0;
        fopts2.LocalUserId = ctx->account;
        fopts2.Index = i;
        fopts2._pad2 = 0;
        target = s->GetFriendAtIndex(ctx->friends, &fopts2);
        if (!target || !s->EpicIdIsValid(target)) continue;
        if (!ui_eos_id_to_cstr(s, target, id, (int)sizeof(id))) continue;
        if (!ui_eos_get_display_name(s, ctx, target, id, name, (int)sizeof(name))) pending++;
    }
    if (pending > 0) {
        if (g_ui_eos.names_pending == 0 || g_ui_eos.names_wait_start == 0)
            g_ui_eos.names_wait_start = GetTickCount64();
    } else {
        g_ui_eos.names_wait_start = 0;
    }
    g_ui_eos.names_pending = pending;
    ui_eos_request_mappings(s, ctx, 0);
}

/* 1 = friends list queried and display names settled (or waited long enough),
 * 0 = first QueryFriends still in flight / names still loading. */
static int ui_eos_ready_state(ULONGLONG now) {
    if (!g_ui_eos.friends_queried) return 0;
    if (g_ui_eos.names_pending > 0) {
        if (g_ui_eos.names_wait_start == 0 || now - g_ui_eos.names_wait_start < 4000) return 0;
    }
    return 1;
}

/* Resolves an EpicAccountId string to the mapped ProductUserId handle.
 * Returns NULL when the mapping is not cached yet (and queues a query). */
static void *ui_eos_lookup_puid(Sr4UiEos *s, Sr4UiEosCtx *ctx, const char *epic_id) {
    Sr4EosOptsExtMapping opts;
    void *puid;
    if (!ctx->connect) return NULL;
    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = ctx->puid;
    opts.AccountIdType = 0; /* Epic account id */
    opts._pad2 = 0;
    opts.AccountId = epic_id;
    puid = s->GetExternalAccountMapping(ctx->connect, &opts);
    if (puid && ui_eos_puid_is_valid(puid)) return puid;
    return NULL;
}

static int ui_eos_valid_epic_id_arg(const char *s, size_t len) {
    size_t i;
    if (!s || len == 0 || len > 39 || strlen(s) != len) return 0;
    for (i = 0; i < len; i++) {
        unsigned char c = (unsigned char)s[i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F'))) return 0;
    }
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
    return ui_push_bool(L, ui_steam_mode_live());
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

/* ============================================================ EOS-direct Lua bridge */

static int ui_eos_parse_epic_id_arg(void *L, int arg, char *out, int cap) {
    size_t len = 0;
    const char *s = g_ui.tolstring(L, arg, &len);
    if (!s || len == 0 || len >= (size_t)cap) return 0;
    if (!ui_eos_valid_epic_id_arg(s, len)) return 0;
    memcpy(out, s, len);
    out[len] = 0;
    return 1;
}

static int ui_eos_count_friends(Sr4UiEos *s, Sr4UiEosCtx *ctx) {
    Sr4EosOptsFriends opts;
    int32_t count, i;
    int n = 0;
    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = ctx->account;
    count = s->GetFriendsCount(ctx->friends, &opts);
    if (count <= 0) return 0;
    if (count > 512) count = 512;
    for (i = 0; i < count; i++) {
        Sr4EosOptsFriendIndex idx;
        Sr4EosOptsTarget st;
        void *target;
        idx.ApiVersion = 1;
        idx._pad = 0;
        idx.LocalUserId = ctx->account;
        idx.Index = i;
        idx._pad2 = 0;
        target = s->GetFriendAtIndex(ctx->friends, &idx);
        if (!target || !s->EpicIdIsValid(target)) continue;
        st.ApiVersion = 1;
        st._pad = 0;
        st.LocalUserId = ctx->account;
        st.TargetUserId = target;
        if (s->GetStatus(ctx->friends, &st) == 3) n++; /* EOS_FS_Friends */
    }
    return n;
}

static int __cdecl ui_lua_sr4fix_epic_available(void *L) {
    Sr4UiEos *s = ui_eos_exports();
    Sr4UiEosCtx ctx;
    return ui_push_bool(L, (s && ui_eos_ctx(s, &ctx)) ? 1 : 0);
}

/* Live EOS backend availability for the in-game settings (mode=eos option):
 * real EOS passthrough, loaded EOSSDK, or EOSSDK-Win64-Shipping.dll present
 * next to the exe (Steam-shim mode can switch to mode=eos on the next launch). */
static int __cdecl ui_lua_sr4fix_eos_available(void *L) {
    return ui_push_bool(L, sr4_online_eos_available());
}

/* Kicks a throttled EOS friends query, runs name/mapping follow-ups when data
 * changes (or every 0.5 s), and reports: 0 = unavailable, 1 = ready,
 * 2 = first query / display names still pending. */
static int __cdecl ui_lua_sr4fix_epic_refresh(void *L) {
    Sr4UiEos *s = ui_eos_exports();
    Sr4UiEosCtx ctx;
    ULONGLONG now;
    int status;
    if (!s || !ui_eos_ctx(s, &ctx)) {
        g_ui.pushinteger(L, 0);
        return 1;
    }
    now = GetTickCount64();
    ui_eos_request_query(s, &ctx, 0);
    if (g_ui_eos.friends_updated || g_ui_eos.last_followup == 0 || now - g_ui_eos.last_followup >= 500) {
        g_ui_eos.friends_updated = 0;
        g_ui_eos.last_followup = now ? now : 1;
        ui_eos_followups(s, &ctx);
    }
    status = ui_eos_ready_state(now) ? 1 : 2;
    g_ui.pushinteger(L, (ptrdiff_t)status);
    return 1;
}

static int __cdecl ui_lua_sr4fix_epic_friend_count(void *L) {
    Sr4UiEos *s = ui_eos_exports();
    Sr4UiEosCtx ctx;
    int n = 0;
    if (s && ui_eos_ctx(s, &ctx)) n = ui_eos_count_friends(s, &ctx);
    g_ui.pushinteger(L, (ptrdiff_t)n);
    return 1;
}

static int __cdecl ui_lua_sr4fix_epic_friend(void *L) {
    Sr4UiEos *s = ui_eos_exports();
    Sr4UiEosCtx ctx;
    size_t arglen = 0;
    const char *args;
    uint64_t idx64 = 0;
    Sr4EosOptsFriends opts;
    int32_t count, i, seen = 0;
    void *target = NULL;
    char id[40];
    char name[UI_EOS_NAME_LEN];
    int online = 0, playing = 0, joinable = 0;

    args = g_ui.tolstring(L, 1, &arglen);
    if (!args || !ui_parse_u64_dec(args, arglen, &idx64)) return 0;
    if (idx64 < 1 || idx64 > 512) return 0;
    if (!s || !ui_eos_ctx(s, &ctx)) return 0;

    opts.ApiVersion = 1;
    opts._pad = 0;
    opts.LocalUserId = ctx.account;
    count = s->GetFriendsCount(ctx.friends, &opts);
    if (count > 512) count = 512;
    for (i = 0; i < count; i++) {
        Sr4EosOptsFriendIndex idx;
        Sr4EosOptsTarget st;
        void *cand;
        idx.ApiVersion = 1;
        idx._pad = 0;
        idx.LocalUserId = ctx.account;
        idx.Index = i;
        idx._pad2 = 0;
        cand = s->GetFriendAtIndex(ctx.friends, &idx);
        if (!cand || !s->EpicIdIsValid(cand)) continue;
        st.ApiVersion = 1;
        st._pad = 0;
        st.LocalUserId = ctx.account;
        st.TargetUserId = cand;
        if (s->GetStatus(ctx.friends, &st) != 3) continue;
        seen++;
        if ((uint64_t)seen == idx64) {
            target = cand;
            break;
        }
    }
    if (!target) return 0;
    if (!ui_eos_id_to_cstr(s, target, id, (int)sizeof(id))) return 0;

    name[0] = 0;
    if (!ui_eos_get_display_name(s, &ctx, target, id, name, (int)sizeof(name)) || name[0] == 0) {
        strncpy(name, id, sizeof(name) - 1);
        name[sizeof(name) - 1] = 0;
    }
    ui_eos_get_presence(s, &ctx, target, &online, &playing, &joinable);

    g_ui.pushstring(L, name);
    g_ui.pushstring(L, id);
    g_ui.pushboolean(L, online);
    g_ui.pushboolean(L, playing);
    g_ui.pushboolean(L, joinable);
    return 5;
}

static int __cdecl ui_lua_sr4fix_epic_can_join(void *L) {
    char id[40];
    Sr4UiEos *s;
    Sr4UiEosCtx ctx;
    void *target;
    int online = 0, playing = 0, joinable = 0;
    if (!ui_eos_parse_epic_id_arg(L, 1, id, (int)sizeof(id))) return ui_push_bool(L, 0);
    s = ui_eos_exports();
    if (!s || !ui_eos_ctx(s, &ctx)) return ui_push_bool(L, 0);
    target = s->EpicIdFromString(id);
    if (!target || !s->EpicIdIsValid(target)) return ui_push_bool(L, 0);
    ui_eos_get_presence(s, &ctx, target, &online, &playing, &joinable);
    return ui_push_bool(L, joinable);
}

static int __cdecl ui_lua_sr4fix_epic_invite(void *L) {
    char id[40];
    Sr4UiEos *s;
    Sr4UiEosCtx ctx;
    void *puid;
    Sr4EosOptsSendInvite opts;
    int32_t rc;

    if (!ui_eos_parse_epic_id_arg(L, 1, id, (int)sizeof(id))) {
        sr4_log(SR4_LOG_INFO, "ui: Epic invite FAILED (bad Epic account id)");
        return ui_push_bool(L, 0);
    }
    s = ui_eos_exports();
    if (!s || !ui_eos_ctx(s, &ctx)) {
        sr4_log(SR4_LOG_INFO, "ui: Epic invite FAILED (EOS unavailable)");
        return ui_push_bool(L, 0);
    }
    puid = ui_eos_lookup_puid(s, &ctx, id);
    if (!puid) {
        ui_eos_request_mappings(s, &ctx, 0);
        sr4_log(SR4_LOG_INFO, "ui: Epic invite %s FAILED (ProductUserId mapping not ready; retry shortly)", id);
        return ui_push_bool(L, 0);
    }
    memset(&opts, 0, sizeof(opts));
    opts.ApiVersion = 1;
    opts.SessionName = "LocalEpicSession";
    opts.LocalUserId = ctx.puid;
    opts.TargetUserId = puid;
    rc = s->SendInvite(ctx.sessions, &opts, NULL, ui_eos_send_invite_done);
    sr4_log(SR4_LOG_INFO, "ui: Epic invite %s -> %s (rc=%d)", id, rc == 0 ? "sent" : "FAILED", (int)rc);
    return ui_push_bool(L, rc == 0);
}

static int __cdecl ui_lua_sr4fix_epic_join(void *L) {
    char id[40];
    Sr4UiEos *s;
    Sr4UiEosCtx ctx;
    void *target, *puid;
    int online = 0, playing = 0, joinable = 0;
    fn_pending_join join_fn;

    if (!ui_eos_parse_epic_id_arg(L, 1, id, (int)sizeof(id))) {
        sr4_log(SR4_LOG_INFO, "ui: Epic join FAILED (bad Epic account id)");
        return ui_push_bool(L, 0);
    }
    s = ui_eos_exports();
    if (!s || !ui_eos_ctx(s, &ctx) || !g_ui.base) {
        sr4_log(SR4_LOG_INFO, "ui: Epic join FAILED (EOS unavailable)");
        return ui_push_bool(L, 0);
    }
    target = s->EpicIdFromString(id);
    if (!target || !s->EpicIdIsValid(target)) {
        sr4_log(SR4_LOG_INFO, "ui: Epic join %s FAILED (invalid Epic account id)", id);
        return ui_push_bool(L, 0);
    }
    ui_eos_get_presence(s, &ctx, target, &online, &playing, &joinable);
    if (!joinable) {
        sr4_log(SR4_LOG_INFO, "ui: Epic join %s FAILED (friend is not hosting a joinable co-op game)", id);
        return ui_push_bool(L, 0);
    }
    puid = ui_eos_lookup_puid(s, &ctx, id);
    if (!puid) {
        ui_eos_request_mappings(s, &ctx, 0);
        sr4_log(SR4_LOG_INFO, "ui: Epic join %s FAILED (ProductUserId mapping not ready; retry shortly)", id);
        return ui_push_bool(L, 0);
    }
    join_fn = (fn_pending_join)(g_ui.base + SR4_UI_RVA_PENDING_JOIN);
    join_fn(target, puid, 0);
    sr4_log(SR4_LOG_INFO, "ui: Epic join requested for %s (joinable=1)", id);
    return ui_push_bool(L, 1);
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

    if (ui_steam_mode_live()) {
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

/* Effective language code for custom UI strings (sr4fix_trl): live cfg
 * [ui] language when set (us/fr/de/it/es/pl/ru/jp/uk); "auto" follows the
 * language the engine loaded (g_lang_index). */
static const char *ui_effective_lang(void) {
    const char *code = sr4_config_language_name(g_sr4_cfg.ui_language);
    if (code && strcmp(code, "auto") != 0) return code;
    switch (sr4_loc_engine_lang_index()) {
        case 1:  return "es";
        case 2:  return "it";
        case 3:  return "jp";
        case 4:  return "de";
        case 5:  return "fr";
        case 10: return "pl";
        case 12: return "ru";
        default: return "us";
    }
}

/* sr4fix_trl(en, uk) -> string: localized custom-UI text for the effective
 * language (uk -> uk, official languages -> generated UI_I18N translation,
 * us/unknown -> en). Falls back to en on any lookup miss. */
static int __cdecl ui_lua_sr4fix_trl(void *L) {
    size_t len = 0, ulen = 0;
    const char *en = NULL, *uk = NULL, *out;
    if (!g_ui.pushstring) return 0;
    if (g_ui.tolstring) {
        en = g_ui.tolstring(L, 1, &len);
        uk = g_ui.tolstring(L, 2, &ulen);
    }
    out = sr4_ui_i18n_lookup(en ? en : "", uk, ui_effective_lang());
    if (!out || !out[0]) out = en ? en : "";
    g_ui.pushstring(L, out);
    return 1;
}

static int __cdecl ui_lua_sr4fix_cfg_get(void *L) {
    size_t klen = 0;
    const char *key = g_ui.tolstring(L, 1, &klen);
    char val[64];
    if (!key || klen == 0 || klen >= 32 || strlen(key) != klen) return 0;
    if (!sr4_config_get(key, val, (int)sizeof(val))) return 0;
    g_ui.pushstring(L, val);
    return 1;
}

/* sr4fix_lang_count()/code(i)/name(i): selectable language entries for the
 * regular Settings SR4 FIX submenu (1-based; "auto", official languages, uk). */
static int __cdecl ui_lua_sr4fix_lang_count(void *L) {
    if (!g_ui.pushinteger) return 0;
    g_ui.pushinteger(L, (ptrdiff_t)sr4_lang_option_count());
    return 1;
}

static int __cdecl ui_lua_sr4fix_lang_code(void *L) {
    size_t len = 0;
    const char *s = g_ui.tolstring ? g_ui.tolstring(L, 1, &len) : NULL;
    uint64_t idx = 0;
    const char *v;
    if (!s || !g_ui.pushstring) return 0;
    if (!ui_parse_u64_dec(s, len, &idx) || idx > 1000) return 0;
    v = sr4_lang_option_code((int)idx);
    if (!v) return 0;
    g_ui.pushstring(L, v);
    return 1;
}

static int __cdecl ui_lua_sr4fix_lang_name(void *L) {
    size_t len = 0;
    const char *s = g_ui.tolstring ? g_ui.tolstring(L, 1, &len) : NULL;
    uint64_t idx = 0;
    const char *v;
    if (!s || !g_ui.pushstring) return 0;
    if (!ui_parse_u64_dec(s, len, &idx) || idx > 1000) return 0;
    v = sr4_lang_option_name((int)idx);
    if (!v) return 0;
    g_ui.pushstring(L, v);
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

static int __cdecl ui_lua_sr4fix_mode_switch_status(void *L) {
    if (!g_ui.pushinteger) return 0;
    g_ui.pushinteger(L, (ptrdiff_t)sr4_config_last_mode_apply());
    return 1;
}

/* sr4fix_lang_live_ok() -> boolean: result of the live engine language switch
 * attempted by the last [ui] language change (sr4_config_set). 0 means the
 * value was saved for the next launch and a restart is required for native
 * menus. */
static int __cdecl ui_lua_sr4fix_lang_live_ok(void *L) {
    return ui_push_bool(L, sr4_loc_last_switch_ok());
}

/* sr4fix_loc_epoch() -> number: bumped by sr4_loc after every successful
 * post-load text refresh (live language switch / rollback). Lua screens
 * compare it with the shared last-seen value and schedule one deferred
 * next-tick relayout so VDO widgets re-measure with the new fonts. */
static int __cdecl ui_lua_sr4fix_loc_epoch(void *L) {
    if (!g_ui.pushinteger) return 0;
    g_ui.pushinteger(L, (ptrdiff_t)sr4_loc_ui_epoch());
    return 1;
}

/* ============================================================ VINT label encoding */

#define UI_LABEL_MAX_WCHARS 300   /* output cap in UTF-16 units */
#define UI_LABEL_WORK_MAX    2048  /* raw-byte / pre-sanitize work buffer */
#define UI_LABEL_OUT_CAP     1024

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
    uint16_t tmp[UI_LABEL_WORK_MAX];
    unsigned char bytes[UI_LABEL_WORK_MAX];
    int i, m = 0, pos = 0, saw_multibyte = 0;
    if (*n <= 0 || *n > cap || *n > UI_LABEL_WORK_MAX) return 0;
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

/* ------------------------------------------------ Unicode pass-through
 * 1.1.2: nicknames are no longer folded into the shipped VF3 bitmap font
 * repertoire. Every printable Unicode code point (BMP and valid supplementary
 * surrogate pairs) is passed through untouched. sr4_unicode.cpp hooks the
 * engine VINT text draw callback and renders any run containing code points
 * >= U+0080 with a Direct2D/DirectWrite overlay using Windows system font
 * fallback (Latin/Cyrillic/Greek/CJK/hieroglyphs/symbols/...).
 * Only code points that would break rendering are handled here:
 *   - emoji (optional per spec) become a visible '?'
 *   - zero-width formatting, bidi controls, variation selectors, BOM, soft
 *     hyphen and C0/C1 controls are dropped
 *   - unpaired surrogates become '?'
 */

/* Emoji_Presentation BMP code points (folded to '?'; supplementary emoji are
 * covered by the U+1F000..U+1FAFF range check). */
static int ui_label_is_bmp_emoji(uint32_t cp) {
    if (cp >= 0x231Au && cp <= 0x231Bu) return 1;
    if (cp >= 0x23E9u && cp <= 0x23ECu) return 1;
    if (cp == 0x23F0u || cp == 0x23F3u) return 1;
    if (cp >= 0x25FDu && cp <= 0x25FEu) return 1;
    if (cp >= 0x2614u && cp <= 0x2615u) return 1;
    if (cp >= 0x2648u && cp <= 0x2653u) return 1;
    if (cp == 0x267Fu || cp == 0x2693u || cp == 0x26A1u) return 1;
    if (cp >= 0x26AAu && cp <= 0x26ABu) return 1;
    if (cp >= 0x26BDu && cp <= 0x26BEu) return 1;
    if (cp >= 0x26C4u && cp <= 0x26C5u) return 1;
    if (cp == 0x26CEu || cp == 0x26D4u || cp == 0x26EAu) return 1;
    if (cp >= 0x26F2u && cp <= 0x26F3u) return 1;
    if (cp == 0x26F5u || cp == 0x26FAu || cp == 0x26FDu) return 1;
    if (cp == 0x2705u || (cp >= 0x270Au && cp <= 0x270Bu)) return 1;
    if (cp == 0x2728u || cp == 0x274Cu || cp == 0x274Eu) return 1;
    if (cp >= 0x2753u && cp <= 0x2755u) return 1;
    if (cp == 0x2757u) return 1;
    if (cp >= 0x2795u && cp <= 0x2797u) return 1;
    if (cp == 0x27B0u || cp == 0x27BFu) return 1;
    if (cp >= 0x2B1Bu && cp <= 0x2B1Cu) return 1;
    if (cp == 0x2B50u || cp == 0x2B55u) return 1;
    return 0;
}

/* Format/control code points that are invisible and dropped from labels. */
static int ui_label_is_dropped_cp(uint32_t cp) {
    if (cp < 0x20u || (cp >= 0x7Fu && cp <= 0x9Fu)) return 1; /* C0/C1 + DEL */
    if (cp == 0xADu || cp == 0xFEFFu) return 1;                /* soft hyphen, BOM */
    if (cp >= 0x200Bu && cp <= 0x200Fu) return 1;              /* ZWSP/ZWNJ/ZWJ/LRM/RLM */
    if (cp >= 0x202Au && cp <= 0x202Eu) return 1;              /* bidi embeddings/overrides */
    if (cp >= 0x2060u && cp <= 0x2064u) return 1;              /* word joiner/invisible ops */
    if (cp >= 0x2066u && cp <= 0x2069u) return 1;              /* bidi isolates */
    if (cp == 0x20E3u) return 1;                               /* combining keycap */
    if (cp >= 0xFE00u && cp <= 0xFE0Fu) return 1;              /* variation selectors */
    if (cp >= 0xE0000u && cp <= 0xE007Fu) return 1;            /* tag characters */
    if (cp >= 0xE0100u && cp <= 0xE01EFu) return 1;            /* variation selectors suppl. */
    if (cp >= 0x1F3FBu && cp <= 0x1F3FFu) return 1;            /* emoji skin-tone modifiers */
    if (cp >= 0xFDD0u && cp <= 0xFDEFu) return 1;              /* noncharacters */
    if ((cp & 0xFFFEu) == 0xFFFEu && cp <= 0x10FFFFu) return 1;
    return 0;
}

/* Rewrites wide[0..*n) in place: drops invisible format characters, folds
 * emoji and invalid code units to '?', and passes every other code point
 * (including valid supplementary surrogate pairs) through unchanged. */
static void ui_label_sanitize(uint16_t *wide, int *n) {
    uint16_t tmp[UI_LABEL_MAX_WCHARS];
    int i = 0, m = 0, count = *n;
    while (i < count && m < UI_LABEL_MAX_WCHARS) {
        uint32_t cp = wide[i];
        int used = 1;
        if (cp >= 0xD800u && cp <= 0xDBFFu) {
            if (i + 1 < count && wide[i + 1] >= 0xDC00u && wide[i + 1] <= 0xDFFFu) {
                cp = 0x10000u + ((cp - 0xD800u) << 10) + (uint32_t)(wide[i + 1] - 0xDC00u);
                used = 2;
            } else {
                tmp[m++] = '?'; /* unpaired high surrogate */
                i++;
                continue;
            }
        } else if (cp >= 0xDC00u && cp <= 0xDFFFu) {
            tmp[m++] = '?'; /* unpaired low surrogate */
            i++;
            continue;
        }
        i += used;
        if (ui_label_is_dropped_cp(cp)) continue;
        if (ui_label_is_bmp_emoji(cp) || (cp >= 0x1F000u && cp <= 0x1FAFFu)) {
            tmp[m++] = '?';
            continue;
        }
        if (used == 2) {
            if (m + 2 > UI_LABEL_MAX_WCHARS) break;
            tmp[m++] = wide[i - 2];
            tmp[m++] = wide[i - 1];
        } else {
            tmp[m++] = (uint16_t)cp;
        }
    }
    for (i = 0; i < m; i++) wide[i] = tmp[i];
    *n = m;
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

/* True when a decoded VINT blob already carries UK glyph-code units (as
 * produced in [ui] language=uk): every unit is in the closed UK glyph-code
 * set and at least one is a glyph-only code (so legacy raw-Unicode blobs with
 * latin/© chars are still normalized/encoded via the raw path). Such blobs
 * skip unmoojibake/sanitize (which would drop C1 codes 0x80..0x85) and are
 * re-emitted as-is. */
static int ui_uk_label_encoded(const uint16_t *wide, int n) {
    int i, has_glyph_only = 0;
    if (n <= 0) return 0;
    for (i = 0; i < n; i++) {
        unsigned int c = wide[i];
        if (!sr4_uk_is_glyph_code(c)) return 0;
        if ((c >= 0x80u && c < 0xA0u) || c == 0xCFu || c == 0xEFu ||
            (c >= 0x124u && c <= 0x170u))
            has_glyph_only = 1;
    }
    return has_glyph_only;
}

/* Normalizes an input name into a displayable VINT wide blob:
 *   - valid 0x81 blob input is decoded to UTF-16 first
 *   - anything else is widened byte-for-byte (Latin-1 style), which turns both
 *     raw UTF-8 and already-mojibaked wide text into a valid UTF-8 byte string
 *     that ui_label_unmojibake() repairs (up to two passes)
 *   - optional ASCII suffix (e.g. " (Steam)") is appended before encoding
 *   - in [ui] language=uk the normalized text is encoded all-or-nothing into
 *     UK glyph-code units (sr4_uk_text.h) so the engine's patched VF3 fonts
 *     draw it natively; labels with any unmappable character (CJK, emoji,
 *     Latin Extended, ...) keep raw UTF-16 for the DirectWrite overlay. */
static int ui_label_build(const char *in, size_t in_len, const char *suffix, char *out, int cap) {
    uint16_t wide[UI_LABEL_WORK_MAX];
    uint16_t enc[UI_LABEL_MAX_WCHARS * 2];
    int n = 0, i, pass;
    int uk = (g_sr4_cfg.ui_language == SR4_LANG_UK);
    int already_encoded = 0;
    if (in && in_len > 0) {
        int blob_n = 0;
        if (ui_label_decode_blob((const unsigned char *)in, in_len, wide, UI_LABEL_WORK_MAX, &blob_n)) {
            n = blob_n;
            if (uk) already_encoded = ui_uk_label_encoded(wide, n);
        } else {
            for (i = 0; i < (int)in_len && n < UI_LABEL_WORK_MAX; i++)
                wide[n++] = (uint16_t)(unsigned char)in[i];
        }
    }
    if (!already_encoded) {
        for (pass = 0; pass < 2; pass++) {
            if (!ui_label_unmojibake(wide, &n, UI_LABEL_WORK_MAX)) break;
        }
        ui_label_sanitize(wide, &n);
    }
    if (suffix && suffix[0]) {
        size_t sl = strlen(suffix);
        size_t k;
        for (k = 0; k < sl && n < UI_LABEL_MAX_WCHARS; k++)
            wide[n++] = (uint16_t)(unsigned char)suffix[k];
    }
    if (uk) {
        int enc_n = 0;
        int max_enc;
        if (already_encoded) return ui_label_encode_blob(wide, n, out, cap);
        max_enc = (cap - 3) / 3; /* 1 marker + 3 bytes/unit + 2 terminator */
        if (max_enc > (int)(sizeof(enc) / sizeof(enc[0])))
            max_enc = (int)(sizeof(enc) / sizeof(enc[0]));
        if (max_enc > 0 && sr4_uk_encode_raw_units(wide, n, enc, max_enc, &enc_n)) {
            return ui_label_encode_blob(enc, enc_n, out, cap);
        }
        /* Unrepresentable natively: keep raw UTF-16 (overlay path). */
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

static int __cdecl ui_lua_sr4fix_coop_info(void *L) {
    size_t len = 0;
    const char *s = g_ui.tolstring(L, 1, &len);
    (void)len;
    sr4_unicode_set_info_utf8(s ? s : "");
    return 0;
}

/* Optional numeric argument passed as a Lua string/number; returns 0 when
 * absent/nil/non-numeric. */
static int ui_arg_float(void *L, int idx, float *out) {
    size_t len = 0;
    const char *s = g_ui.tolstring(L, idx, &len);
    char buf[40];
    if (!s || len == 0 || len >= sizeof(buf) || strlen(s) != len) return 0;
    memcpy(buf, s, len);
    buf[len] = 0;
    *out = (float)atof(buf);
    return 1;
}

static int __cdecl ui_lua_sr4fix_search_begin(void *L) {
    size_t plen = 0;
    float x = -1.0f, y = -1.0f, w = -1.0f;
    const char *ph;
    (void)ui_arg_float(L, 1, &x);
    (void)ui_arg_float(L, 2, &y);
    (void)ui_arg_float(L, 3, &w);
    ph = g_ui.tolstring(L, 4, &plen);
    sr4_unicode_search_begin(x, y, w, ph ? ph : "");
    return 0;
}

static int __cdecl ui_lua_sr4fix_search_show(void *L) {
    size_t plen = 0;
    float x = -1.0f, y = -1.0f, w = -1.0f;
    const char *ph;
    (void)ui_arg_float(L, 1, &x);
    (void)ui_arg_float(L, 2, &y);
    (void)ui_arg_float(L, 3, &w);
    ph = g_ui.tolstring(L, 4, &plen);
    sr4_unicode_search_show(x, y, w, ph ? ph : "");
    return 0;
}

static int __cdecl ui_lua_sr4fix_search_end(void *L) {
    (void)L;
    sr4_unicode_search_end();
    return 0;
}

static int __cdecl ui_lua_sr4fix_search_revision(void *L) {
    g_ui.pushinteger(L, (ptrdiff_t)sr4_unicode_search_revision());
    return 1;
}

static int __cdecl ui_lua_sr4fix_search_has_query(void *L) {
    return ui_push_bool(L, sr4_unicode_search_has_query());
}

static int __cdecl ui_lua_sr4fix_search_query(void *L) {
    char buf[256];
    sr4_unicode_search_query_utf8(buf, (int)sizeof(buf));
    g_ui.pushstring(L, buf);
    return 1;
}

static int __cdecl ui_lua_sr4fix_search_match(void *L) {
    size_t len = 0;
    const char *name = g_ui.tolstring(L, 1, &len);
    int ok = 0;
    if (name && len > 0 && strlen(name) == len) {
        ok = sr4_unicode_search_match_utf8(name);
    }
    return ui_push_bool(L, ok);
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
    { "sr4fix_epic_available",     ui_lua_sr4fix_epic_available },
    { "sr4fix_eos_available",      ui_lua_sr4fix_eos_available },
    { "sr4fix_epic_refresh",       ui_lua_sr4fix_epic_refresh },
    { "sr4fix_epic_friend_count",  ui_lua_sr4fix_epic_friend_count },
    { "sr4fix_epic_friend",        ui_lua_sr4fix_epic_friend },
    { "sr4fix_epic_invite",        ui_lua_sr4fix_epic_invite },
    { "sr4fix_epic_can_join",      ui_lua_sr4fix_epic_can_join },
    { "sr4fix_epic_join",          ui_lua_sr4fix_epic_join },
    { "sr4fix_open_steam_overlay", ui_lua_sr4fix_open_steam_overlay },
    { "sr4fix_open_epic_overlay",  ui_lua_sr4fix_open_epic_overlay },
    { "sr4fix_cfg_get",            ui_lua_sr4fix_cfg_get },
    { "sr4fix_cfg_set",            ui_lua_sr4fix_cfg_set },
    { "sr4fix_mode_switch_status", ui_lua_sr4fix_mode_switch_status },
    { "sr4fix_lang_live_ok",       ui_lua_sr4fix_lang_live_ok },
    { "sr4fix_loc_epoch",          ui_lua_sr4fix_loc_epoch },
    { "sr4fix_trl",                ui_lua_sr4fix_trl },
    { "sr4fix_lang_count",         ui_lua_sr4fix_lang_count },
    { "sr4fix_lang_code",          ui_lua_sr4fix_lang_code },
    { "sr4fix_lang_name",          ui_lua_sr4fix_lang_name },
    { "sr4fix_label",              ui_lua_sr4fix_label },
    { "sr4fix_coop_info",          ui_lua_sr4fix_coop_info },
    { "sr4fix_search_begin",       ui_lua_sr4fix_search_begin },
    { "sr4fix_search_show",        ui_lua_sr4fix_search_show },
    { "sr4fix_search_end",         ui_lua_sr4fix_search_end },
    { "sr4fix_search_revision",    ui_lua_sr4fix_search_revision },
    { "sr4fix_search_has_query",   ui_lua_sr4fix_search_has_query },
    { "sr4fix_search_query",       ui_lua_sr4fix_search_query },
    { "sr4fix_search_match",       ui_lua_sr4fix_search_match },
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

    /* Install the full-Unicode text overlay on the first script load of the
     * process (outside DllMain; retries if the engine text slot is not yet
     * initialised). No-op once active or failed. */
    if (!sr4_unicode_installed()) (void)sr4_unicode_install();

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

/* game_is_pc_epicstore immediate switch, memory-only. eos_value=0 makes the
 * Lua C function push false (STEAM shim branches), 1 restores the original
 * true (EOS passthrough). Validates the full 38-byte function shape except
 * for the one mutable immediate at offset 0xF. */
static int ui_set_epicstore(unsigned char *base, int eos_value) {
    unsigned char *site = base + SR4_UI_RVA_EPICSTORE;
    DWORD old_prot = 0, tmp_prot = 0;
    unsigned char want = eos_value ? 0x01 : 0x00;
    int i, shape_ok = 1;
    for (i = 0; i < (int)sizeof(k_epicstore_bytes); i++) {
        if (i == 0xF) continue;
        if (site[i] != k_epicstore_bytes[i]) { shape_ok = 0; break; }
    }
    if (!shape_ok || (site[0xF] != 0x01 && site[0xF] != 0x00)) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patch skipped (unexpected bytes at rva 0x%x)",
                (unsigned)SR4_UI_RVA_EPICSTORE);
        return 0;
    }
    if (site[0xF] == want) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore already %s (%s mode; byte at rva 0x%x)",
                eos_value ? "true" : "false",
                eos_value ? "EOS passthrough" : "STEAM",
                (unsigned)(SR4_UI_RVA_EPICSTORE + 0xFu));
        return 1;
    }
    if (!VirtualProtect(site + 0xF, 1, PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patch FAILED (VirtualProtect err %lu)",
                (unsigned long)GetLastError());
        return 0;
    }
    *(volatile unsigned char *)(site + 0xF) = want;
    FlushInstructionCache(GetCurrentProcess(), site + 0xF, 1);
    VirtualProtect(site + 0xF, 1, old_prot, &tmp_prot);
    if (site[0xF] != want) {
        sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patch FAILED (write verification)");
        return 0;
    }
    sr4_log(SR4_LOG_INFO, "ui: game_is_pc_epicstore patched to %s (%s mode; byte at rva 0x%x)",
            eos_value ? "true" : "false",
            eos_value ? "EOS passthrough" : "STEAM",
            (unsigned)(SR4_UI_RVA_EPICSTORE + 0xFu));
    return 1;
}

/* r136: live backend update after a runtime online mode switch. Re-resolves
 * the cached EOS ProductUserId function pointers from the main module's EOS
 * IAT slots (our shim wrappers in STEAM mode, real EOSSDK exports in EOS
 * passthrough) and flips the game_is_pc_epicstore immediate to match. */
int sr4_ui_apply_backend(int steam_mode) {
    int ok;
    if (!g_ui.installed || !g_ui.base) return 0;
    ui_resolve_eos_id_api();
    ok = ui_set_epicstore(g_ui.base, steam_mode ? 0 : 1);
    if (!steam_mode) {
        /* EOS bridge export cache: retry resolution if it previously failed. */
        AcquireSRWLockExclusive(&g_ui_eos_lock);
        if (g_ui_eos.state == 2) g_ui_eos.state = 0;
        ReleaseSRWLockExclusive(&g_ui_eos_lock);
    }
    /* Steam export cache holds the steam_api64.dll module handle and resolved
     * function table; reset it so the next call re-resolves for the new
     * backend (a lazy-loaded Steam DLL is picked up after EOS -> Steam). */
    AcquireSRWLockExclusive(&g_ui_steam_lock);
    memset(&g_ui_steam, 0, sizeof(g_ui_steam));
    ReleaseSRWLockExclusive(&g_ui_steam_lock);
    sr4_log(SR4_LOG_INFO, "ui: live backend update to %s (%s; EOS id api refreshed=%d)",
            steam_mode ? "STEAM" : "EOS passthrough",
            steam_mode ? "game_is_pc_epicstore=false" : "game_is_pc_epicstore=true",
            (g_ui.puid_from_string && g_ui.puid_to_string && g_ui.puid_is_valid) ? 1 : 0);
    return ok;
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

    steam_mode = ui_steam_mode_live();

    /* Wire every API pointer before the detour can be entered from any thread. */
    memset(&g_ui, 0, sizeof(g_ui));
    g_ui.base = base;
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
        (void)ui_set_epicstore(base, 0);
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

const char *sr4_ui_test_trl(const char *en, const char *uk) {
    return sr4_ui_i18n_lookup(en, uk, ui_effective_lang());
}
#endif /* SR4_SELFTEST */
