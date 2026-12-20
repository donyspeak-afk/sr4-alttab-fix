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

static DWORD (WINAPI *g_orig_pid)(void) = NULL;
static int g_wrap_calls = 0;

static DWORD WINAPI my_GetCurrentProcessId(void) {
    g_wrap_calls++;
    return g_orig_pid ? g_orig_pid() : 0xDEADBEEF;
}

static int g_fail = 0;
#define CHECK(cond, msg) do { if (!(cond)) { printf("FAIL: %s (line %d)\n", msg, __LINE__); g_fail++; } else { printf("ok: %s\n", msg); } } while (0)

static void write_ini(const char *text) {
    wchar_t exe[MAX_PATH], path[MAX_PATH + 32];
    DWORD n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    HANDLE h;
    DWORD wr = 0;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    exe[n] = 0;
    wsprintfW(path, L"%ssr4fix.ini", exe);
    h = CreateFileW(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        WriteFile(h, text, (DWORD)strlen(text), &wr, NULL);
        CloseHandle(h);
    }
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
    sr4_config_load();
    CHECK(!g_sr4_cfg.loaded && g_sr4_cfg.online_mode == SR4_ONLINE_AUTO && g_sr4_cfg.stability == 1 && g_sr4_cfg.loading == 0 && g_sr4_cfg.diagnostics == 0 && g_sr4_cfg.verbose == 0, "defaults without ini");
    write_ini("; test config\r\n[online]\r\nmode = steam ; inline comment\r\n[patches]\r\nstability = 0\r\nloading = on\r\ndiagnostics = 1\r\n[log]\r\nverbose = true\r\n");
    sr4_config_load();
    CHECK(g_sr4_cfg.loaded, "ini loaded");
    CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_STEAM, "mode=steam parsed");
    CHECK(g_sr4_cfg.stability == 0 && g_sr4_cfg.loading == 1 && g_sr4_cfg.diagnostics == 1 && g_sr4_cfg.verbose == 1, "patches/log parsed");
    write_ini("[online]\nmode=eos\n");
    sr4_config_load();
    CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_EOS && g_sr4_cfg.stability == 1 && g_sr4_cfg.loading == 0, "mode=eos parsed; defaults restored");
    write_ini("[online]\nmode=steam-native\n");
    sr4_config_load();
    CHECK(g_sr4_cfg.online_mode == SR4_ONLINE_STEAM, "mode=steam-native alias");

    /* ---- 3. online selection ---- */
    /* config currently forces steam */
    g_sr4_backend = SR4_BACKEND_NONE;
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "config steam overrides everything");
    CHECK(strcmp(sr4_online_backend_name(SR4_BACKEND_STEAM), "steam-shim") == 0, "backend name");

    /* auto with no markers -> steam */
    write_ini("");
    sr4_config_load();
    g_sr4_backend = SR4_BACKEND_NONE;
    SetEnvironmentVariableA("SteamClientLaunch", NULL);
    SetEnvironmentVariableA("SteamGameId", NULL);
    SetEnvironmentVariableA("SteamAppId", NULL);
    SetEnvironmentVariableA("SteamClientDll", NULL);
    SetEnvironmentVariableA("SteamClientDll64", NULL);
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "auto no markers -> steam");
    CHECK(sr4_online_select_backend() == SR4_BACKEND_STEAM, "idempotent");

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

    sr4_log_close();
    remove("sr4fix.ini");
    printf(g_fail ? "RESULT: %d FAILURES\n" : "RESULT: ALL OK\n", g_fail);
    return g_fail ? 1 : 0;
}
