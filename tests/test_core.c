/*
 * test_core.c - offline unit test for the SR4 loader helper modules
 * (sr4_log, sr4_config, sr4_online, sr4_iat). Build as an exe; no game needed.
 *
 * Verifies:
 *   1. IAT hooking of a KERNEL32 import of this test exe: slot is redirected to
 *      our wrapper, calls reach the wrapper, passthrough via orig works, and
 *      sr4_iat_uninstall restores the original pointer.
 *   2. sr4_config_load parses sr4fix.ini next to the exe (all sections/keys,
 *      comments, booleans, unknown values).
 *   3. sr4_online_select_backend obeys mode=auto/steam/eos and env markers.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include "../src/sr4_log.h"
#include "../src/sr4_config.h"
#include "../src/sr4_online.h"
#include "../src/sr4_iat.h"
#include "../src/sr4_loc.h"
#include "../src/sr4_loc_data.h"
#include "../src/sr4_sub_data.h"
#include "../src/sr4_uk_text.h"

/* sr4_loc.c asks the C++ Unicode overlay to drop cached width measurements
 * after an engine font/text table reload. test_core links sr4_loc.c without
 * the overlay, so provide the hook as a no-op; the real implementation and its
 * cache reset are covered by test_ui (which links sr4_unicode.cpp). */
void sr4_unicode_reset_metrics(void) {}

static DWORD (WINAPI *g_orig_pid)(void) = NULL;
static int g_wrap_calls = 0;

static DWORD WINAPI my_GetCurrentProcessId(void) {
    g_wrap_calls++;
    return g_orig_pid ? g_orig_pid() : 0xDEADBEEF;
}

/* Fake live online-mode switch callback for the config tests (r136). */
static int g_switch_result = SR4_ONLINE_APPLY_OK;
static int g_switch_calls = 0;
static int g_switch_last = -1;
static int fake_mode_switch(int mode) {
    g_switch_calls++;
    g_switch_last = mode;
    return g_switch_result;
}

static int g_fail = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s (line %d)\n", msg, __LINE__); g_fail++; } else { printf("ok: %s\n", msg); } } while (0)

/* The generated UK blob stores native-engine VF3 glyph codes (sr4_uk_text.h),
 * not raw Unicode. uk_text_matches encodes the expected raw UTF-16 text with
 * the strict encoder and compares unit-by-unit against the stored string. */
static int uk_text_matches(const wchar_t *glyph, const wchar_t *raw) {
    int i;
    if (!glyph || !raw) return 0;
    for (i = 0; raw[i]; i++) {
        uint16_t units[2];
        uint32_t cp = (uint32_t)(unsigned short)raw[i];
        int k, u;
        if (cp >= 0xD800u && cp <= 0xDFFFu) return 0; /* fixtures are BMP */
        k = sr4_uk_encode_raw_cp(cp, units);
        if (k < 0) return 0;
        for (u = 0; u < k; u++) {
            if ((uint16_t)*glyph != units[u]) return 0;
            glyph++;
        }
    }
    return *glyph == 0;
}

static void ini_full_path(wchar_t *path) {
    wchar_t exe[MAX_PATH];
    DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    exe[n] = 0;
    wsprintfW(path, L"%ssr4fix.ini", exe);
}

static void delete_ini(void) {
    wchar_t path[MAX_PATH + 32];
    ini_full_path(path);
    DeleteFileW(path);
}

static void write_ini(const char *text) {
    wchar_t path[MAX_PATH + 32];
    HANDLE h;
    DWORD wr = 0;
    ini_full_path(path);
    h = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        WriteFile(h, text, (DWORD)strlen(text), &wr, NULL);
        CloseHandle(h);
    }
}

static int read_ini(char *buf, int cap) {
    wchar_t path[MAX_PATH + 32];
    HANDLE h;
    DWORD got = 0;
    ini_full_path(path);
    buf[0] = 0;
    h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    if (!ReadFile(h, buf, (DWORD)(cap - 1), &got, NULL)) got = 0;
    CloseHandle(h);
    buf[got] = 0;
    return 1;
}

static int touch_near_exe(const wchar_t *name) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 64];
    DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 0;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    exe[n] = 0;
    wsprintfW(path, L"%s%s", exe, name);
    {
        HANDLE h = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        if (h == INVALID_HANDLE_VALUE) return 0;
        CloseHandle(h);
    }
    return 1;
}

static void remove_near_exe(const wchar_t *name) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 64];
    DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    exe[n] = 0;
    wsprintfW(path, L"%s%s", exe, name);
    DeleteFileW(path);
}

int main(void) {
    Sr4IatEntry e;
    void **slot = NULL, *val = NULL, *orig_slot_val;
    unsigned int rva = 0;
    DWORD pid0, pid2;

    sr4_log_open();

    /* ---- 1. IAT hook ---- */
    ZeroMemory(&e, sizeof(e));
    e.name = "GetCurrentProcessId";
    e.replacement = (void *)&my_GetCurrentProcessId;
    CHECK(sr4_iat_find_main_import(L"KERNEL32.dll", "GetCurrentProcessId", &slot, &val, &rva), "find GetCurrentProcessId import slot");
    orig_slot_val = val;
    CHECK(sr4_iat_install(L"KERNEL32.dll", &e, 1) == 1, "install 1 IAT hook");
    CHECK(e.hooked && e.slot == slot && e.orig == orig_slot_val, "entry filled (hooked/slot/orig)");
    CHECK(rva != 0 && e.iat_rva == rva, "iat_rva recorded");
    g_orig_pid = (DWORD (WINAPI *)(void))e.orig;
    pid0 = GetCurrentProcessId();
    CHECK(g_wrap_calls == 1, "call reached the wrapper");
    CHECK(pid0 == GetCurrentProcessId(), "wrapper passthrough returns real pid");
    CHECK(g_wrap_calls == 2, "second call also wrapped");
    sr4_iat_uninstall(&e, 1);
    CHECK(!e.hooked, "uninstall clears hooked");
    CHECK(sr4_iat_read_slot(slot) == orig_slot_val, "slot restored");
    pid2 = GetCurrentProcessId();
    CHECK(g_wrap_calls == 2 && pid2 == pid0, "after uninstall calls bypass wrapper");
    CHECK(sr4_iat_install(L"KERNEL32.dll", &e, 1) == 1, "re-install works");
    sr4_iat_uninstall(&e, 1);

    /* ---- 2. config ---- */
    {
        char buf[1024], val[32];
        delete_ini();
        sr4_config_load();
        CHECK(g_sr4_cfg.created == 1 && g_sr4_cfg.loaded == 1, "missing ini auto-created");
        CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_AUTO && g_sr4_cfg.stability == 1 && g_sr4_cfg.loading == 0 &&
              g_sr4_cfg.loading_async == 0 && g_sr4_cfg.diagnostics == 0 && g_sr4_cfg.verbose == 0,
              "auto-created ini uses defaults");
        CHECK(read_ini(buf, (int)sizeof(buf)) && strstr(buf, "[online]") && strstr(buf, "mode=auto") &&
              strstr(buf, "stability=1"), "created ini file has default template");
        CHECK(strstr(buf, "skip_boot takes effect on the next launch; the other switches apply live."),
              "template notes skip_boot next-launch + live switches");
        CHECK(strstr(buf, "pause menu -> CO-OP (online mode, patches, diagnostics, verbose log)."),
              "template points to the pause CO-OP screen for live co-op settings");
        sr4_config_load();
        CHECK(g_sr4_cfg.created == 0 && g_sr4_cfg.loaded == 1, "existing ini is not re-created");
        CHECK(sr4_config_get("mode", val, (int)sizeof(val)) && strcmp(val, "auto") == 0, "cfg_get mode=auto");
        CHECK(sr4_config_get("stability", val, (int)sizeof(val)) && strcmp(val, "1") == 0, "cfg_get stability=1");
        CHECK(!sr4_config_get("bogus", val, (int)sizeof(val)), "cfg_get unknown key fails");
        CHECK(sr4_config_set("stability", "0") == 1 && g_sr4_cfg.stability == 0, "cfg_set stability=0");
        CHECK(sr4_config_set("mode", "eos") == 1 && g_sr4_cfg.online_mode == SR4_ONLINE_EOS, "cfg_set mode=eos");
        CHECK(sr4_config_set("loading", "on") == 1 && g_sr4_cfg.loading == 1, "cfg_set loading=on");
        CHECK(sr4_config_set("loading_async", "1") == 1 && g_sr4_cfg.loading_async == 1, "cfg_set loading_async=1");
        CHECK(sr4_config_set("verbose", "1") == 1 && g_sr4_cfg.verbose == 1, "cfg_set verbose=1");
        CHECK(sr4_config_set("mode", "bogus") == 0 && g_sr4_cfg.online_mode == SR4_ONLINE_EOS, "cfg_set rejects bad mode");
        CHECK(sr4_config_set("bogus", "1") == 0, "cfg_set rejects unknown key");
        sr4_config_set("verbose", "0");
        sr4_config_load();
        CHECK(g_sr4_cfg.created == 0 && g_sr4_cfg.loaded == 1 && g_sr4_cfg.online_mode == SR4_ONLINE_EOS &&
              g_sr4_cfg.stability == 0 && g_sr4_cfg.loading == 1 && g_sr4_cfg.loading_async == 1 &&
              g_sr4_cfg.verbose == 0, "cfg_set values persisted to ini");
    }
    write_ini("; test config\r\n[online]\r\nmode = steam ; inline comment\r\ncustom = keepme\r\n[patches]\r\nstability = 0\r\nloading = on\r\ndiagnostics = 1\r\n[log]\r\nverbose = true\r\n");
    sr4_config_load();
    CHECK(g_sr4_cfg.loaded && g_sr4_cfg.created == 0, "ini loaded");
    CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_STEAM, "mode=steam parsed");
    CHECK(g_sr4_cfg.stability == 0 && g_sr4_cfg.loading == 1 && g_sr4_cfg.diagnostics == 1 && g_sr4_cfg.verbose == 1, "patches/log parsed");
    {
        char buf[1024];
        CHECK(sr4_config_set("diagnostics", "0") == 1, "in-place save succeeds");
        CHECK(read_ini(buf, (int)sizeof(buf)) && strstr(buf, "; test config") && strstr(buf, "custom = keepme"), "save preserves comments/unknown keys");
        CHECK(strstr(buf, "[patches]") && strstr(buf, "loading_async=0"), "save appends missing keys");
        sr4_config_load();
        CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_STEAM && g_sr4_cfg.stability == 0 && g_sr4_cfg.loading == 1 &&
              g_sr4_cfg.loading_async == 0 && g_sr4_cfg.diagnostics == 0 && g_sr4_cfg.verbose == 1,
              "saved config reloads with updated value and preserved others");
    }
    write_ini("[online]\nmode=eos\n");
    sr4_config_load();
    CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_EOS && g_sr4_cfg.stability == 1 && g_sr4_cfg.loading == 0, "mode=eos parsed; defaults restored");
    write_ini("[online]\nmode=steam-native\n");
    sr4_config_load();
    CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_STEAM, "mode=steam-native alias");

    /* ---- 2b. r136 live switches + live online mode switch semantics ---- */
    {
        char buf[1024];
        delete_ini();
        sr4_config_load();
        sr4_log_set_diag(0);
        sr4_log_set_verbose(0);
        CHECK(sr4_log_diag_enabled() == 0, "diagnostics off after load");
        CHECK(sr4_config_set("diagnostics", "1") == 1 && g_sr4_cfg.diagnostics == 1 && sr4_log_diag_enabled() == 1,
              "diagnostics=1 applies live");
        CHECK(sr4_config_set("diagnostics", "0") == 1 && g_sr4_cfg.diagnostics == 0 && sr4_log_diag_enabled() == 0,
              "diagnostics=0 applies live");
        CHECK(sr4_config_set("verbose", "1") == 1 && sr4_log_verbose() == 1, "verbose=1 applies live");
        CHECK(sr4_config_set("verbose", "0") == 1 && sr4_log_verbose() == 0, "verbose=0 applies live");
        /* No live layer registered: mode is saved for next launch, status NA. */
        CHECK(sr4_config_set("mode", "eos") == 1 && g_sr4_cfg.online_mode == SR4_ONLINE_EOS &&
              sr4_config_last_mode_apply() == SR4_ONLINE_APPLY_NA, "mode without live layer saved, status NA");
        /* Registered live switch callback: OK calls it, saves and returns 1. */
        sr4_online_set_mode_switch(fake_mode_switch);
        g_switch_result = SR4_ONLINE_APPLY_OK;
        g_switch_calls = 0;
        g_switch_last = -1;
        CHECK(sr4_config_set("mode", "steam") == 1 && g_sr4_cfg.online_mode == SR4_ONLINE_STEAM &&
              g_switch_calls == 1 && g_switch_last == SR4_ONLINE_STEAM &&
              sr4_config_last_mode_apply() == SR4_ONLINE_APPLY_OK,
              "mode switch OK calls live callback, saves, status OK");
        CHECK(read_ini(buf, (int)sizeof(buf)) && strstr(buf, "mode=steam"), "mode switch OK persisted");
        /* Same mode again: no callback, status NA, saved. */
        g_switch_calls = 0;
        CHECK(sr4_config_set("mode", "steam") == 1 && g_switch_calls == 0 &&
              sr4_config_last_mode_apply() == SR4_ONLINE_APPLY_NA, "unchanged mode skips live callback");
        /* BLOCKED: previous mode kept in memory and on disk, returns 0. */
        g_switch_result = SR4_ONLINE_APPLY_BLOCKED;
        g_switch_calls = 0;
        CHECK(sr4_config_set("mode", "eos") == 0 && g_sr4_cfg.online_mode == SR4_ONLINE_STEAM &&
              g_switch_calls == 1 && sr4_config_last_mode_apply() == SR4_ONLINE_APPLY_BLOCKED,
              "mode switch BLOCKED reverts mode and returns 0");
        CHECK(read_ini(buf, (int)sizeof(buf)) && strstr(buf, "mode=steam") && !strstr(buf, "mode=eos"),
              "mode switch BLOCKED does not save new mode");
        /* FAILED: previous mode kept in memory and on disk, status FAILED. */
        g_switch_result = SR4_ONLINE_APPLY_FAILED;
        g_switch_calls = 0;
        CHECK(sr4_config_set("mode", "eos") == 0 && g_sr4_cfg.online_mode == SR4_ONLINE_STEAM &&
              g_switch_calls == 1 && sr4_config_last_mode_apply() == SR4_ONLINE_APPLY_FAILED,
              "mode switch FAILED reverts mode and reports FAILED");
        CHECK(read_ini(buf, (int)sizeof(buf)) && strstr(buf, "mode=steam") && !strstr(buf, "mode=eos"),
              "mode switch FAILED does not save new mode");
        /* Non-mode keys still save/apply while the live callback is registered. */
        CHECK(sr4_config_set("stability", "0") == 1 && g_sr4_cfg.stability == 0,
              "non-mode key unaffected by live mode callback");
        /* Unregister: mode falls back to save-only with NA status. */
        sr4_online_set_mode_switch(NULL);
        g_switch_result = SR4_ONLINE_APPLY_OK;
        g_switch_calls = 0;
        CHECK(sr4_config_set("mode", "eos") == 1 && g_sr4_cfg.online_mode == SR4_ONLINE_EOS &&
              g_switch_calls == 0 && sr4_config_last_mode_apply() == SR4_ONLINE_APPLY_NA,
              "unregistered live callback -> save-only NA");
        CHECK(sr4_config_set("mode", "steam") == 1 && g_sr4_cfg.online_mode == SR4_ONLINE_STEAM,
              "mode restored to steam for later online selection tests");
        sr4_log_set_diag(0);
        sr4_log_set_verbose(0);
    }

    /* ---- 3. online selection ---- */
    remove_near_exe(L"steam_api64.dll");
    remove_near_exe(L"EOSSDK-Win64-Shipping.dll");
    /* config currently forces steam (even without steam_api64.dll present) */
    g_sr4_backend = SR4_BACKEND_NONE;
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "config steam overrides everything");
    CHECK(strcmp(sr4_online_backend_name(SR4_BACKEND_STEAM), "steam-shim") == 0, "backend name");
    CHECK(sr4_online_has_steam_api() == 0, "no steam_api64.dll next to test exe");
    CHECK(sr4_online_eos_available() == 0, "eos unavailable in steam shim without EOSSDK dll");
    CHECK(touch_near_exe(L"EOSSDK-Win64-Shipping.dll") == 1, "create dummy EOSSDK dll");
    CHECK(sr4_online_eos_available() == 1, "eos offered when EOSSDK dll ships next to exe");
    remove_near_exe(L"EOSSDK-Win64-Shipping.dll");

    /* auto without steam_api64.dll falls back to real EOS/Epic paths */
    write_ini("");
    sr4_config_load();
    g_sr4_backend = SR4_BACKEND_NONE;
    SetEnvironmentVariableA("SteamClientLaunch", NULL);
    SetEnvironmentVariableA("SteamGameId", NULL);
    SetEnvironmentVariableA("SteamAppId", NULL);
    SetEnvironmentVariableA("SteamClientDll", NULL);
    SetEnvironmentVariableA("SteamClientDll64", NULL);
    CHECK(sr4_online_select_backend() == SR4_BACKEND_PASSTHROUGH, "auto no steam_api64.dll -> EOS passthrough");
    CHECK(sr4_online_eos_available() == 1, "passthrough backend reports EOS available");
    g_sr4_backend = SR4_BACKEND_NONE;
    SetEnvironmentVariableA("SteamClientLaunch", "1");
    CHECK(sr4_online_select_backend() == SR4_BACKEND_PASSTHROUGH, "auto Steam env without steam_api64.dll -> EOS");
    SetEnvironmentVariableA("SteamClientLaunch", NULL);

    /* with steam_api64.dll next to the exe, auto defaults to the Steam shim */
    CHECK(touch_near_exe(L"steam_api64.dll") == 1, "create dummy steam_api64.dll");
    g_sr4_backend = SR4_BACKEND_NONE;
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "auto no markers + steam_api64.dll -> steam");
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "idempotent");
    CHECK(sr4_online_steam_live() == 0, "steam not live until the DLL is loaded");

    /* auto with Steam env -> steam */
    g_sr4_backend = SR4_BACKEND_NONE;
    SetEnvironmentVariableA("SteamClientLaunch", "1");
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "auto SteamClientLaunch=1 -> steam");
    SetEnvironmentVariableA("SteamClientLaunch", NULL);

    /* auto with SteamGameId=206420 -> steam */
    g_sr4_backend = SR4_BACKEND_NONE;
    SetEnvironmentVariableA("SteamGameId", "206420");
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "auto SteamGameId=206420 -> steam");
    SetEnvironmentVariableA("SteamGameId", NULL);
    remove_near_exe(L"steam_api64.dll");

    /* ---- 4. Ukrainian localization tables + live [ui] language ---- */
    {
        int i;
        int sorted = 1;
        int all_text = 1;
        int all_lookup = 1;
        int all_in_blob = 1;
        int chunks_ok = 1;
        int raw_ok = 1;
        unsigned int prev = 0;
        const wchar_t *uk;
        const wchar_t *cap;
        wchar_t overlong[600];
        int rev_ok = 1;
        unsigned int prev_rh = 0, prev_re = 0;
        for (i = 0; i < g_sr4_loc_hash_count; i++) {
            const Sr4LocHashEntry *e = &g_sr4_loc_hash[i];
            const wchar_t *txt;
            if (i > 0 && e->hash <= prev) sorted = 0;
            prev = e->hash;
            if (e->offset >= g_sr4_loc_blob_units) all_in_blob = 0;
            txt = sr4_loc_blob_ptr(e->offset);
            if (!txt || txt[0] == 0) all_text = 0;
            if (sr4_loc_lookup_uk(e->hash) != txt) all_lookup = 0;
        }
        for (i = 0; i < SR4_LOC_BLOB_CHUNK_COUNT; i++) {
            if (i > 0 && g_sr4_loc_blob_chunk_base[i] <= g_sr4_loc_blob_chunk_base[i - 1])
                chunks_ok = 0;
            if (!g_sr4_loc_blob_chunks[i] || g_sr4_loc_blob_chunks[i][0] == 0)
                chunks_ok = 0;
        }
        CHECK(g_sr4_loc_hash_count == 28466,
              "28466 Ukrainian tag translations generated (all PC-loadable non-blank US strings)");
        CHECK(g_sr4_loc_blob_units > 800000u && g_sr4_loc_blob_units < 4000000u,
              "chunked UTF-16 blob populated");
        CHECK(g_sr4_loc_text_count > 20, "raw UI translation table generated");
        for (i = 0; i < g_sr4_loc_text_count; i++) {
            if (g_sr4_loc_text[i].en == NULL || g_sr4_loc_text[i].en[0] == 0 ||
                g_sr4_loc_text[i].uk == NULL || g_sr4_loc_text[i].uk[0] == 0) raw_ok = 0;
        }
        CHECK(raw_ok, "every raw UI translation entry non-empty");
        CHECK(sorted, "tag hashes strictly ascending (binary search precondition)");
        CHECK(all_in_blob, "every tag offset inside the blob (UTF-16 units)");
        CHECK(all_text, "every tag translation resolves to a non-empty wide string");
        CHECK(all_lookup, "sr4_loc_lookup_uk resolves every index hash to its blob string");
        CHECK(chunks_ok, "blob chunks non-empty with strictly ascending unit bases");
        CHECK(sr4_loc_lookup_uk(0x0001e50au) != NULL &&
              uk_text_matches(sr4_loc_lookup_uk(0x0001e50au),
                              L"\u0411\u0423\u0412 \u0412\u0418\u041A\u0420\u0410\u0414\u0415\u041D\u0418\u0419"),
              "first hash 0001e50a -> dlc2 BUV VYKRADENYI");
        CHECK(sr4_loc_lookup_uk(0x0001e50au) != NULL &&
              sr4_loc_lookup_uk(0x0001e50au)[0] == 0x126 &&
              sr4_loc_lookup_uk(0x0001e50au)[1] == 0x138 &&
              sr4_loc_lookup_uk(0x0001e50au)[2] == 0x127,
              "first row is stored as VF3 glyph codes (БУВ = 0x126 0x138 0x127)");
        CHECK(wcscmp(sr4_loc_blob_ptr(0),
                     L"\u0411\u0423\u0412 \u0412\u0418\u041A\u0420\u0410\u0414\u0415\u041D\u0418\u0419") != 0 &&
              uk_text_matches(sr4_loc_blob_ptr(0),
                              L"\u0411\u0423\u0412 \u0412\u0418\u041A\u0420\u0410\u0414\u0415\u041D\u0418\u0419"),
              "blob offset 0 -> first string (dlc2 row) in glyph codes, not raw Unicode");
        uk = sr4_loc_lookup_uk(0x438825d7u);
        CHECK(uk_text_matches(uk, L"\u041D\u0410\u0417\u0410\u0414"),
              "sr4_loc_lookup_uk(CRC MENU_BACK=438825d7) -> НАЗАД");
        uk = sr4_loc_lookup_uk(0xf6159dcfu);
        CHECK(uk_text_matches(uk,
              L"\u0411\u0423\u0414\u042C [format][color:location]\u041A\u0420\u0423\u0422\u0418\u041C[/format]"),
              "conflict f6159dcf (new_sr35) -> БУДЬ [format][color:location]КРУТИМ[/format]");
        CHECK(sr4_loc_lookup_uk(0x0a4a8d18u) != NULL, "conflict 0a4a8d18 (hud/new_sr35) resolved");
        uk = sr4_loc_lookup_uk(0x00a9202au);
        CHECK(uk_text_matches(uk,
              L"\u041B\u043E\u0433\u0456\u0447\u043D\u043E. \u0422\u043E \u0449\u043E \u0431\u0443\u0434\u0435 \u0437\u0456 \u043C\u043D\u043E\u044E?"),
              "subtitle base 00a9202a -> Ukrainian caption (і encoded as 'i' slot)");
        uk = sr4_loc_lookup_uk(0x000dcfa6u);
        CHECK(uk_text_matches(uk, L"\u0414\u044F\u043A\u0443\u0454\u043C\u043E \u0437\u0430 \u0433\u0440\u0443."),
              "voice base 000dcfa6 -> Ukrainian dialogue (є = 0x81)");
        uk = sr4_loc_lookup_uk(0x3893e529u);
        CHECK(uk_text_matches(uk, L"\u041C\u0435\u043D\u0456 \u0446\u0435 \u043F\u043E\u0442\u0440\u0456\u0431\u043D\u043E!"),
              "voice_script 3893e529 -> Ukrainian script line");
        uk = sr4_loc_lookup_uk(0x012f8a2du);
        CHECK(uk_text_matches(uk, L"\u0417\u0410\u041C\u041E\u0420\u041E\u0416\u0415\u041D\u041D\u042F"),
              "new_sr35 012f8a2d -> ЗАМОРОЖЕННЯ");
        CHECK(sr4_loc_lookup_uk(0xffff7c8au) != NULL && sr4_loc_lookup_uk(0xffff7c8au)[0] == 0x13C,
              "last hash ffff7c8a -> Ukrainian voice line starting Ч (glyph code 0x13C)");
        CHECK(sr4_loc_lookup_uk(0xDEADBEEFu) == NULL, "unknown tag hash -> NULL");
        CHECK(sr4_loc_lookup_uk(0xFFFFFFFFu) == NULL, "0xFFFFFFFF tag hash -> NULL");
        CHECK(wcscmp(sr4_loc_blob_ptr(g_sr4_loc_blob_units), L"") == 0 &&
              wcscmp(sr4_loc_blob_ptr(0xFFFFFFFFu), L"") == 0,
              "sr4_loc_blob_ptr out-of-range offset -> empty string");
        CHECK(strcmp(sr4_loc_lookup_uk_text("AUTO"), "\xD0\x90\xD0\x92\xD0\xA2\xD0\x9E") == 0,
              "raw text lookup AUTO -> АВТО (UTF-8)");
        CHECK(sr4_loc_lookup_uk_text("no such string") == NULL, "unknown raw text -> NULL");
        CHECK(sr4_loc_lookup_uk_text(NULL) == NULL, "NULL raw text -> NULL");

        /* r135 reverse caption map: HUD subtitle funnel exact EN -> UK map. */
        for (i = 0; i < g_sr4_loc_rev_count; i++) {
            const Sr4LocRevEntry *re = &g_sr4_loc_rev[i];
            const wchar_t *en = sr4_loc_rev_en_ptr(re->en_offset);
            const wchar_t *ukv = sr4_loc_blob_ptr(re->uk_offset);
            if (!en || en[0] == 0 || !ukv || ukv[0] == 0) rev_ok = 0;
            if (i > 0 && (re->hash < prev_rh ||
                          (re->hash == prev_rh && re->en_offset <= prev_re))) rev_ok = 0;
            prev_rh = re->hash;
            prev_re = re->en_offset;
        }
        CHECK(g_sr4_loc_rev_count == 10980, "10980 reverse caption EN keys generated");
        CHECK(g_sr4_loc_rev_max_wchars == 543u, "reverse caption max EN key length 543 units");
        CHECK(g_sr4_loc_rev_en_units > 500000u && g_sr4_loc_rev_en_units < 600000u,
              "reverse caption EN blob populated (UTF-16 units)");
        CHECK(rev_ok, "reverse caption entries sorted by (hash, en_offset), non-empty EN/UK");
        CHECK(wcscmp(sr4_loc_rev_en_ptr(g_sr4_loc_rev_en_units), L"") == 0 &&
              wcscmp(sr4_loc_rev_en_ptr(0xFFFFFFFFu), L"") == 0,
              "sr4_loc_rev_en_ptr out-of-range offset -> empty string");
        cap = sr4_loc_lookup_caption_uk(L"All right, Shaundi, we're hitting one of these deals you mentioned first.");
        CHECK(cap != NULL && uk_text_matches(cap,
              L"\u0413\u0430\u0440\u0430\u0437\u0434, \u0428\u0430\u0443\u043D\u0434\u0456, \u0441\u043F\u0435\u0440\u0448\u0443 \u043C\u0438 \u0432\u0434\u0430\u0440\u0438\u043C\u043E \u043F\u043E \u043E\u0434\u043D\u0456\u0439 \u0456\u0437 \u0442\u0438\u0445 \u0443\u0433\u043E\u0434, \u043F\u0440\u043E \u044F\u043A\u0456 \u0442\u0438 \u043A\u0430\u0437\u0430\u043B\u0430."),
              "ship line caption EN -> UK glyph text with renamed Шаунді");
        cap = sr4_loc_lookup_caption_uk(L"Shaundi, those are bombs.");
        CHECK(cap != NULL && uk_text_matches(cap,
              L"\u0428\u0430\u0443\u043D\u0434\u0456, \u0446\u0435 \u0436 \u0431\u043E\u043C\u0431\u0438."),
              "caption 'Shaundi, those are bombs.' -> 'Шаунді, це ж бомби.'");
        cap = sr4_loc_lookup_caption_uk(L"Nevermind.");
        CHECK(cap != NULL && cap == sr4_loc_lookup_uk(0x4bb1494au),
              "multi-variant EN ('Nevermind.') selects majority UK variant");
        CHECK(sr4_loc_lookup_caption_uk(L"DELETE") == NULL,
              "identity mapping (voice DELETE) skipped -> NULL");
        CHECK(sr4_loc_lookup_caption_uk(L"") == NULL, "empty caption text -> NULL");
        CHECK(sr4_loc_lookup_caption_uk(NULL) == NULL, "NULL caption text -> NULL");
        cap = sr4_loc_lookup_uk(0xf008ac27u);
        CHECK(cap != NULL && sr4_loc_lookup_caption_uk(cap) == NULL,
              "already glyph-coded UK caption passes through (lookup NULL)");
        for (i = 0; i < 599; i++) overlong[i] = L'a';
        overlong[599] = 0;
        CHECK(sr4_loc_lookup_caption_uk(overlong) == NULL,
              "overlong caption key (599 > 543 units) -> NULL");
        CHECK(sr4_loc_caption_hook_active() == 0,
              "caption funnel detour not active in offline test build");

        g_sr4_cfg.ui_language = SR4_LANG_AUTO;
        CHECK(sr4_config_set("language", "uk") == 1 && g_sr4_cfg.ui_language == SR4_LANG_UK,
              "cfg live-set language=uk flips the hook flag");
        write_ini("");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == SR4_LANG_AUTO, "default language=auto");
        write_ini("[ui]\nlanguage=uk\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == SR4_LANG_UK, "language=uk parsed");
        CHECK(sr4_config_set("language", "auto") == 1 && g_sr4_cfg.ui_language == SR4_LANG_AUTO,
              "cfg live-set language=auto clears the hook flag");
        CHECK(strcmp(sr4_config_language_name(SR4_LANG_UK), "uk") == 0, "language name uk");

        /* 10-entry language list (auto + 8 engine-supported official + uk) and
         * the engine language index pre-seed mapping. */
        CHECK(sr4_lang_option_count() == 10, "10 language options");
        CHECK(strcmp(sr4_lang_option_code(1), "auto") == 0, "option 1 auto");
        CHECK(strcmp(sr4_lang_option_code(2), "us") == 0, "option 2 us");
        CHECK(strcmp(sr4_lang_option_code(3), "fr") == 0, "option 3 fr");
        CHECK(strcmp(sr4_lang_option_code(4), "de") == 0, "option 4 de");
        CHECK(strcmp(sr4_lang_option_code(5), "it") == 0, "option 5 it");
        CHECK(strcmp(sr4_lang_option_code(6), "es") == 0, "option 6 es");
        CHECK(strcmp(sr4_lang_option_code(7), "pl") == 0, "option 7 pl");
        CHECK(strcmp(sr4_lang_option_code(8), "ru") == 0, "option 8 ru");
        CHECK(strcmp(sr4_lang_option_code(9), "jp") == 0, "option 9 jp");
        CHECK(strcmp(sr4_lang_option_code(10), "uk") == 0, "option 10 uk");
        CHECK(sr4_lang_engine_index(SR4_LANG_AUTO) == -1, "engine index auto untouched");
        CHECK(sr4_lang_engine_index(1) == 0, "engine index us=0");
        CHECK(sr4_lang_engine_index(2) == 5, "engine index fr=5");
        CHECK(sr4_lang_engine_index(3) == 4, "engine index de=4");
        CHECK(sr4_lang_engine_index(4) == 2, "engine index it=2");
        CHECK(sr4_lang_engine_index(5) == 1, "engine index es=1");
        CHECK(sr4_lang_engine_index(6) == 10, "engine index pl=10");
        CHECK(sr4_lang_engine_index(7) == 12, "engine index ru=12");
        CHECK(sr4_lang_engine_index(8) == 3, "engine index jp=3");
        CHECK(sr4_lang_engine_index(SR4_LANG_UK) == 0,
              "engine index uk=0 (US base + native uk font path)");
        write_ini("[ui]\nlanguage=en\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == 1, "alias en -> us");
        write_ini("[ui]\nlanguage=ja\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == 8, "alias ja -> jp");
        write_ini("[ui]\nlanguage=ua\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == SR4_LANG_UK, "alias ua -> uk");
        write_ini("[ui]\nlanguage=nl\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == SR4_LANG_AUTO, "legacy nl falls back to auto");
        write_ini("[ui]\nlanguage=cs\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == SR4_LANG_AUTO, "legacy cs falls back to auto");
        write_ini("[ui]\nlanguage=ru\n");
        sr4_config_load();
        CHECK(g_sr4_cfg.ui_language == 7, "language=ru parsed");
        g_sr4_cfg.ui_language = SR4_LANG_AUTO;

        /* r131: engine language index <-> code mapping + offline live switch API. */
        CHECK(sr4_loc_lang_index_for_code("US") == 0, "code US -> index 0");
        CHECK(sr4_loc_lang_index_for_code("ES") == 1, "code ES -> index 1");
        CHECK(sr4_loc_lang_index_for_code("IT") == 2, "code IT -> index 2");
        CHECK(sr4_loc_lang_index_for_code("JP") == 3, "code JP -> index 3");
        CHECK(sr4_loc_lang_index_for_code("DE") == 4, "code DE -> index 4");
        CHECK(sr4_loc_lang_index_for_code("FR") == 5, "code FR -> index 5");
        CHECK(sr4_loc_lang_index_for_code("PL") == 10, "code PL -> index 10");
        CHECK(sr4_loc_lang_index_for_code("RU") == 12, "code RU -> index 12");
        CHECK(sr4_loc_lang_index_for_code("fr") == 5, "code mapping is case-insensitive (fr)");
        CHECK(sr4_loc_lang_index_for_code("us") == 0, "code mapping is case-insensitive (us)");
        CHECK(sr4_loc_lang_index_for_code("NL") == -1, "NL is not whitelisted");
        CHECK(sr4_loc_lang_index_for_code("CZ") == -1, "CZ is not whitelisted");
        CHECK(sr4_loc_lang_index_for_code("UK") == -1, "UK is not an engine code");
        CHECK(sr4_loc_lang_index_for_code("USA") == -1, "3-letter code rejected");
        CHECK(sr4_loc_lang_index_for_code("") == -1, "empty code rejected");
        CHECK(sr4_loc_lang_index_for_code(NULL) == -1, "NULL code rejected");
        CHECK(strcmp(sr4_loc_lang_code_for_index(0), "US") == 0, "index 0 -> code US");
        CHECK(strcmp(sr4_loc_lang_code_for_index(1), "ES") == 0, "index 1 -> code ES");
        CHECK(strcmp(sr4_loc_lang_code_for_index(2), "IT") == 0, "index 2 -> code IT");
        CHECK(strcmp(sr4_loc_lang_code_for_index(3), "JP") == 0, "index 3 -> code JP");
        CHECK(strcmp(sr4_loc_lang_code_for_index(4), "DE") == 0, "index 4 -> code DE");
        CHECK(strcmp(sr4_loc_lang_code_for_index(5), "FR") == 0, "index 5 -> code FR");
        CHECK(strcmp(sr4_loc_lang_code_for_index(10), "PL") == 0, "index 10 -> code PL");
        CHECK(strcmp(sr4_loc_lang_code_for_index(12), "RU") == 0, "index 12 -> code RU");
        CHECK(sr4_loc_lang_code_for_index(6) == NULL, "index 6 (NL) not whitelisted");
        CHECK(sr4_loc_lang_code_for_index(9) == NULL, "index 9 (CZ) not whitelisted");
        CHECK(sr4_loc_lang_code_for_index(-1) == NULL, "index -1 has no code");

        /* Offline (no game module attached): the live switch API fails closed. */
        CHECK(sr4_loc_switch_available() == 0, "live switch unavailable offline");
        CHECK(sr4_loc_switch_engine_language("FR", 5) == 0, "offline switch returns 0");
        CHECK(sr4_loc_last_switch_ok() == 0, "last switch ok = 0 offline");
        CHECK(strcmp(sr4_loc_last_switch_code(), "FR") == 0, "last switch code FR recorded");
        CHECK(sr4_loc_last_switch_index() == 5, "last switch index 5 recorded");
        CHECK(sr4_loc_switch_engine_language("fr", 5) == 0 && strcmp(sr4_loc_last_switch_code(), "FR") == 0,
              "lowercase target recorded uppercase");
        CHECK(sr4_loc_switch_engine_language("FR", 4) == 0, "code/index mismatch refused");
        CHECK(sr4_loc_switch_engine_language("NL", 6) == 0, "non-whitelisted target refused");
        CHECK(sr4_loc_switch_engine_language(NULL, 5) == 0, "NULL target refused");
        CHECK(sr4_loc_switch_engine_language("FR", 5) == 0 && sr4_loc_last_switch_ok() == 0,
              "last switch ok follows failed attempt");
        CHECK(sr4_loc_resolve_auto_index() == 0, "auto resolver offline falls back to US (0)");

        /* Live language config change offline: INI save still succeeds even
         * though the engine switch fails -> restart-required path. */
        CHECK(sr4_config_set("language", "fr") == 1 && g_sr4_cfg.ui_language == 2,
              "offline cfg set language=fr still saves");
        CHECK(sr4_loc_last_switch_ok() == 0 && strcmp(sr4_loc_last_switch_code(), "FR") == 0 &&
              sr4_loc_last_switch_index() == 5,
              "offline cfg set language=fr attempted live switch FR/5 and failed");
        CHECK(sr4_config_set("language", "uk") == 1 && g_sr4_cfg.ui_language == SR4_LANG_UK,
              "offline cfg set language=uk still saves");
        CHECK(sr4_loc_last_switch_ok() == 0 && strcmp(sr4_loc_last_switch_code(), "US") == 0 &&
              sr4_loc_last_switch_index() == 0,
              "uk maps to engine code US/index 0 on live switch attempt");
        CHECK(sr4_config_set("language", "auto") == 1 && g_sr4_cfg.ui_language == SR4_LANG_AUTO,
              "offline cfg set language=auto still saves");
        CHECK(sr4_loc_last_switch_ok() == 0 && strcmp(sr4_loc_last_switch_code(), "US") == 0 &&
              sr4_loc_last_switch_index() == 0,
              "auto resolves to fallback US/0 offline");
        CHECK(sr4_config_set("language", "bogus") == 0, "invalid language value still refused");
        g_sr4_cfg.ui_language = SR4_LANG_AUTO;

        /* Baked English subtitle/caption table. */
        {
            int i, sorted = 1, all_ok = 1, found = 0;
            unsigned int prev = 0;
            const char *tags[] = { "Story_00_In_01_Narrator", "MENU_BACK" };
            CHECK(g_sr4_sub_hash_count == 17573, "17573 English subtitle/caption entries");
            for (i = 0; i < g_sr4_sub_hash_count; i++) {
                if (i > 0 && g_sr4_sub_hash[i].hash <= prev) sorted = 0;
                if (g_sr4_sub_hash[i].text == NULL) all_ok = 0; /* source tables contain one intentionally empty line */
                prev = g_sr4_sub_hash[i].hash;
            }
            CHECK(sorted, "subtitle hashes strictly ascending");
            CHECK(all_ok, "subtitle texts non-NULL");
            for (i = 0; i < 2; i++) {
                unsigned int crc = 0;
                const char *p;
                for (p = tags[i]; *p; p++) {
                    unsigned char ch = (unsigned char)*p;
                    int b;
                    if (ch >= 'A' && ch <= 'Z') ch = (unsigned char)(ch - 'A' + 'a');
                    crc ^= ch;
                    for (b = 0; b < 8; b++) crc = (crc >> 1) ^ ((crc & 1) ? 0xEDB88320u : 0u);
                }
                if (sr4_loc_lookup_sub(crc) != NULL) found++;
            }
            CHECK(found == 1, "cutscene subtitle tag found; non-subtitle tag not in table");
            CHECK(sr4_loc_lookup_sub(0xDEADBEEFu) == NULL, "unknown hash not in subtitle table");
        }
    }

    sr4_log_close();
    delete_ini();
    printf(g_fail ? "RESULT: %d FAILURES\n" : "RESULT: ALL OK\n", g_fail);
    return g_fail ? 1 : 0;
}
