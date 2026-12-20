/*
 * test_ui.c - offline unit test for the Lua UI layer (sr4_ui.c).
 *
 * No game, no Lua runtime, no Steam: exercises the pure helpers exposed
 * under SR4_SELFTEST (chunkname matching, decimal SteamID parsing, connect
 * string parsing, CGameID AppID mask) and verifies that sr4_ui_install() fails safely (returns 0,
 * leaves nothing installed) when the main module is not the build-locked
 * sr_hv.exe.
 */
#include <windows.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "sr4_ui.h"
#include "sr4_online.h"
#include "sr4_log.h"

/* sr4_online.c is not linked here; sr4_ui.c reads the final backend. */
volatile LONG g_sr4_backend = SR4_BACKEND_NONE;

static int g_ok = 0, g_fail = 0;

static void check_impl(int cond, const char *expr, int line) {
    if (cond) {
        g_ok++;
    } else {
        g_fail++;
        printf("FAIL line %d: %s\n", line, expr);
    }
}
#define CHECK(cond) check_impl((cond) ? 1 : 0, #cond, __LINE__)

/* ---- mock EOS_ProductUserId_FromString / IsValid -------------------------- */
/* Accepts exactly 32 hex characters; handle value is derived from first char. */
static void *mock_from_string(const char *s) {
    size_t i, n;
    if (!s) return NULL;
    n = strlen(s);
    if (n != 32) return NULL;
    for (i = 0; i < n; i++) {
        char c = s[i];
        if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F')))
            return NULL;
    }
    return (void *)(uintptr_t)(0x12340000u + (unsigned)((unsigned char)s[0] & 0xFFu));
}
static int mock_is_valid(void *h) {
    return h != NULL;
}

static void test_match(void) {
    static const char *names[8] = {
        "main_menu_common", "pause_menu_common", "main_menu_coop_top", "main_menu_coop",
        "pause_invite_friends", "pause_co_op_menu", "pause_options_display_cal", "game_lobby"
    };
    char buf[256];
    int i;
    for (i = 0; i < 8; i++) {
        size_t k;
        CHECK(sr4_ui_test_match(names[i]) == i);

        _snprintf(buf, sizeof(buf), "%s.lua", names[i]);
        buf[sizeof(buf) - 1] = 0;
        CHECK(sr4_ui_test_match(buf) == i);

        _snprintf(buf, sizeof(buf), "interface/%s.lua", names[i]);
        buf[sizeof(buf) - 1] = 0;
        CHECK(sr4_ui_test_match(buf) == i);

        _snprintf(buf, sizeof(buf), "X:\\sr4\\interface\\unpacked\\%s", names[i]);
        buf[sizeof(buf) - 1] = 0;
        CHECK(sr4_ui_test_match(buf) == i);

        /* uppercase basename + uppercase suffix (case-insensitive) */
        _snprintf(buf, sizeof(buf), "dir/%s.LUA", names[i]);
        buf[sizeof(buf) - 1] = 0;
        for (k = 4; buf[k] && buf[k] != '/'; k++) {
            if (buf[k] >= 'a' && buf[k] <= 'z') buf[k] = (char)(buf[k] - 'a' + 'A');
        }
        CHECK(sr4_ui_test_match(buf) == i);
    }
    CHECK(sr4_ui_test_match(NULL) == -1);
    CHECK(sr4_ui_test_match("") == -1);
    CHECK(sr4_ui_test_match("dir/") == -1);
    CHECK(sr4_ui_test_match("main_menu_common.lua.bak") == -1);
    CHECK(sr4_ui_test_match("main_menu_commonx") == -1);
    CHECK(sr4_ui_test_match("main_menu_com.lua") == -1);
    CHECK(sr4_ui_test_match("x/game_lobby_extra") == -1);
    CHECK(sr4_ui_test_match("game_lobby.lu") == -1);
    CHECK(sr4_ui_test_match("main_menu_") == -1);
}

static void test_parse_tag(void) {
    unsigned long long v = 0;
    const unsigned long long max64 = 18446744073709551615ULL;

    CHECK(sr4_ui_test_parse_tag("76561198000000000", &v) == 1 && v == 76561198000000000ULL);
    CHECK(sr4_ui_test_parse_tag("0", &v) == 1 && v == 0ULL);
    CHECK(sr4_ui_test_parse_tag("18446744073709551615", &v) == 1 && v == max64);
    CHECK(sr4_ui_test_parse_tag("18446744073709551616", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("99999999999999999999", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("123456789012345678901", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("12a", &v) == 0);
    CHECK(sr4_ui_test_parse_tag(" 12", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("+12", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("12 ", &v) == 0);
    CHECK(sr4_ui_test_parse_tag("0x10", &v) == 0);
    CHECK(sr4_ui_test_parse_tag(NULL, &v) == 0);
    CHECK(sr4_ui_test_parse_tag("42", NULL) == 0);
}

static void test_parse_connect(void) {
    const char *puid = "0123456789abcdef0123456789ABCDEF";
    char s[160];
    unsigned long long got = 0;
    int flag = -1;
    void *expect = mock_from_string(puid);

    /* Without the PUID hooks, even a well-formed string is rejected. */
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);

    sr4_ui_test_set_puid_funcs(mock_from_string, mock_is_valid);

    got = 0; flag = -1;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1);
    CHECK(got == (unsigned long long)(uintptr_t)expect);
    CHECK(flag == 0);
    CHECK(strlen(s) == 48);

    _snprintf(s, sizeof(s), "-connect-lobby=1%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1 && flag == 1);

    /* Any flag char other than '1' maps to 0 (same as game 0x9A4C50). */
    _snprintf(s, sizeof(s), "-connect-lobby=2%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1 && flag == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=x%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 1 && flag == 0);

    /* Null out-pointers are accepted. */
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, NULL, NULL) == 1);

    /* Rejections. */
    CHECK(sr4_ui_test_parse_connect("-connect-lobby=0", &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect(puid, &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect("-connect-lobbyX0", &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect("-connect-lobby=", &got, &flag) == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", "0123456789abcdef0123456789abcde"); /* 31 chars */
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", "0123456789abcdef0123456789abcdef0"); /* 33 chars */
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", "g123456789abcdef0123456789ABCDEF"); /* non-hex */
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
    CHECK(sr4_ui_test_parse_connect(NULL, &got, &flag) == 0);

    sr4_ui_test_set_puid_funcs(NULL, NULL);
    _snprintf(s, sizeof(s), "-connect-lobby=0%s", puid);
    s[sizeof(s) - 1] = 0;
    CHECK(sr4_ui_test_parse_connect(s, &got, &flag) == 0);
}

static void test_gameid_mask(void) {
    /* CGameID low 24 bits are the AppID; compare like the bridge's playing check. */
    const uint32_t appid = 206420u; /* 0x00032654 */
    CHECK(sr4_ui_test_gameid_matches(0x0000000000032654ULL, appid) == 1);
    CHECK(sr4_ui_test_gameid_matches(0xFFFFFFFF00032654ULL, appid) == 1);
    CHECK(sr4_ui_test_gameid_matches(0x0000000000032654ULL, 12345u) == 0);
    CHECK(sr4_ui_test_gameid_matches(0x0000000000032655ULL, appid) == 0);
    CHECK(sr4_ui_test_gameid_matches(0, appid) == 0);
}

static void test_install_safe(void) {
    /* The test executable is not sr_hv.exe: install must fail cleanly. */
    g_sr4_backend = SR4_BACKEND_STEAM;
    CHECK(sr4_ui_installed() == 0);
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);

    g_sr4_backend = SR4_BACKEND_PASSTHROUGH;
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);

    g_sr4_backend = SR4_BACKEND_NONE;
    CHECK(sr4_ui_install() == 0);
    CHECK(sr4_ui_installed() == 0);
}

int main(void) {
    setvbuf(stdout, NULL, _IONBF, 0);
    printf("== test_ui start ==\n");
    sr4_log_open();

    test_match();
    test_parse_tag();
    test_parse_connect();
    test_gameid_mask();
    test_install_safe();

    printf("== test_ui: %d ok, %d failed ==\n", g_ok, g_fail);
    if (g_fail == 0) printf("ALL OK\n");
    sr4_log_close();
    return g_fail ? 1 : 0;
}
