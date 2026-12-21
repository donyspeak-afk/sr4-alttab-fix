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

/* ---- VINT label encoder tests -------------------------------------------- */

static int test_blob_decode(const unsigned char *b, int len, unsigned short *out, int cap) {
    int i = 1, n = 0;
    if (len < 3 || b[0] != 0x81) return -1;
    while (i < len) {
        unsigned int flag, lo, hi;
        if (b[i] == 0x80) {
            if (i + 1 < len && b[i + 1] != 0) return -1;
            return n;
        }
        if (i + 2 >= len) return -1;
        flag = b[i];
        lo = (flag & 2u) ? 0u : b[i + 1];
        hi = (flag & 4u) ? 0u : b[i + 2];
        if (n >= cap) return -1;
        out[n++] = (unsigned short)(lo | (hi << 8));
        i += 3;
    }
    return -1;
}

/* Test-side blob builder for raw UTF-16 units (e.g. pre-mojibake fixtures). */
static int test_blob_raw(const unsigned short *units, int n, unsigned char *out) {
    int i, o = 0;
    out[o++] = 0x81;
    for (i = 0; i < n; i++) {
        unsigned int lo = units[i] & 0xFFu, hi = (units[i] >> 8) & 0xFFu, flag = 1u;
        if (lo == 0) { flag |= 2u; lo = 0xFFu; }
        if (hi == 0) { flag |= 4u; hi = 0xFFu; }
        out[o++] = (unsigned char)flag;
        out[o++] = (unsigned char)lo;
        out[o++] = (unsigned char)hi;
    }
    out[o++] = 0x80;
    out[o++] = 0x00;
    return o - 1; /* C string length (excludes trailing NUL) */
}

static int test_blob_equals(const unsigned char *blob, int blen, const unsigned short *expect, int en) {
    unsigned short got[512];
    int gn, i;
    gn = test_blob_decode(blob, blen + 1, got, 512);
    if (gn != en) return 0;
    for (i = 0; i < en; i++) if (got[i] != expect[i]) return 0;
    return 1;
}

static int test_blob_no_interior_nul(const unsigned char *blob, int slen) {
    int i;
    for (i = 0; i < slen; i++) if (blob[i] == 0) return 0;
    return 1;
}

static void test_label(void) {
    unsigned char out[1024], fixture[1024];
    int n;
    /* UTF-8 "Привет" */
    static const unsigned char utf8_privet[12] = {
        0xD0, 0x9F, 0xD1, 0x80, 0xD0, 0xB8, 0xD0, 0xB2, 0xD0, 0xB5, 0xD1, 0x82
    };
    static const unsigned short w_privet[6] = { 0x041F, 0x0440, 0x0438, 0x0432, 0x0435, 0x0442 };
    static const unsigned short w_alice_steam[] = {
        'A','l','i','c','e',' ','(','S','t','e','a','m',')'
    };
    unsigned short units[512];
    int i;

    /* ASCII + suffix */
    n = sr4_ui_test_label("Alice", 5, " (Steam)", out, (int)sizeof(out));
    CHECK(n == 1 + 13 * 3 + 1); /* 0x81 + groups + 0x80 (NUL terminator excluded from n) */
    CHECK(n > 0 && out[0] == 0x81 && out[n - 1] == 0x80);
    CHECK(test_blob_no_interior_nul(out, n));
    CHECK(test_blob_equals(out, n, w_alice_steam, 13));

    /* ASCII without suffix */
    n = sr4_ui_test_label("Bob", 3, NULL, out, (int)sizeof(out));
    CHECK(n > 0 && out[0] == 0x81 && out[n - 1] == 0x80);
    units[0] = 'B'; units[1] = 'o'; units[2] = 'b';
    CHECK(test_blob_equals(out, n, units, 3));

    /* Raw UTF-8 (Steam persona name) -> real UTF-16 */
    n = sr4_ui_test_label((const char *)utf8_privet, 12, NULL, out, (int)sizeof(out));
    CHECK(n > 0);
    CHECK(test_blob_equals(out, n, w_privet, 6));

    /* Existing mojibake VINT blob (UTF-8 bytes widened 1:1) -> repaired */
    for (i = 0; i < 12; i++) units[i] = (unsigned short)utf8_privet[i];
    {
        int flen = test_blob_raw(units, 12, fixture);
        n = sr4_ui_test_label((const char *)fixture, flen, NULL, out, (int)sizeof(out));
        CHECK(n > 0);
        CHECK(test_blob_equals(out, n, w_privet, 6));
    }
    {
        unsigned char good[256];
        int glen;
        static const unsigned short w_suffix[7] = { ' ', '(', 'E', 'p', 'i', 'c', ')' };
        glen = sr4_ui_test_label((const char *)utf8_privet, 12, NULL, good, (int)sizeof(good));
        CHECK(glen > 0);
        n = sr4_ui_test_label((const char *)good, glen, " (Epic)", out, (int)sizeof(out));
        CHECK(n > 0);
        for (i = 0; i < 6; i++) units[i] = w_privet[i];
        for (i = 0; i < 7; i++) units[6 + i] = w_suffix[i];
        CHECK(test_blob_equals(out, n, units, 13));
        /* Idempotent: same correct blob without suffix decodes identically */
        n = sr4_ui_test_label((const char *)good, glen, NULL, out, (int)sizeof(out));
        CHECK(n == glen && memcmp(out, good, (size_t)glen) == 0);
    }

    /* Latin-1 byte that is not valid UTF-8 stays as-is ("René") */
    n = sr4_ui_test_label("Ren\xE9", 4, NULL, out, (int)sizeof(out));
    CHECK(n > 0);
    units[0] = 'R'; units[1] = 'e'; units[2] = 'n'; units[3] = 0x00E9;
    CHECK(test_blob_equals(out, n, units, 4));

    /* Double mojibake: UTF-8("Ã©") bytes widened 1:1 -> "é" after 2 passes */
    {
        static const unsigned char dbl[4] = { 0xC3, 0x83, 0xC2, 0xA9 };
        units[0] = 0x00E9;
        n = sr4_ui_test_label((const char *)dbl, 4, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, units, 1));
    }

    /* 4-byte UTF-8 (emoji U+1F600) -> UTF-16 surrogate pair */
    {
        static const unsigned char emoji[4] = { 0xF0, 0x9F, 0x98, 0x80 };
        units[0] = 0xD83D; units[1] = 0xDE00;
        n = sr4_ui_test_label((const char *)emoji, 4, NULL, out, (int)sizeof(out));
        CHECK(n > 0 && test_blob_equals(out, n, units, 2));
    }

    /* Empty input (+ suffix) */
    n = sr4_ui_test_label("", 0, NULL, out, (int)sizeof(out));
    CHECK(n == 2 && out[0] == 0x81 && out[1] == 0x80 && out[2] == 0);
    n = sr4_ui_test_label("", 0, " (Epic)", out, (int)sizeof(out));
    {
        static const unsigned short w_epic[] = { ' ', '(', 'E', 'p', 'i', 'c', ')' };
        CHECK(n > 0 && test_blob_equals(out, n, w_epic, 7));
    }

    /* Long input is truncated safely, never overflows or emits interior NUL */
    {
        char longname[400];
        memset(longname, 'A', sizeof(longname));
        n = sr4_ui_test_label(longname, (int)sizeof(longname), " (Steam)", out, (int)sizeof(out));
        CHECK(n > 0 && n < (int)sizeof(out) && out[0] == 0x81 && out[n - 1] == 0x80);
        CHECK(test_blob_no_interior_nul(out, n));
    }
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
    test_label();
    test_install_safe();

    printf("== test_ui: %d ok, %d failed ==\n", g_ok, g_fail);
    if (g_fail == 0) printf("ALL OK\n");
    sr4_log_close();
    return g_fail ? 1 : 0;
}
