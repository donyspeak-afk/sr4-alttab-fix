/*
 * sr4_eos_ident.c - EpicAccountId / ProductUserId identity interning + codec.
 *
 * String form: 32 lowercase hex chars = high64 (16 hex) then low64 (16 hex).
 *   low64  = SteamID64
 *   high64 = mix64(low64 ^ tag)      tag: PUID "PUID" 0x50554944, EPIC "EPIC" 0x45504943
 *   mix64(z): z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9
 *             z = (z ^ (z >> 27)) * 0x94D049BB133111EB
 *             z ^= z >> 31
 * Decode accepts only strings whose high64 matches the tag and whose low64 is a
 * valid SteamID64 (universe 1..10, type 1..4, account id != 0).  Any other
 * non-empty string of length <= 32 is interned as an opaque identity
 * (steamid = 0) and is still a valid handle.
 *
 * Records live in a fixed static pool and are never freed or reused, so handle
 * pointers are stable forever and pointer equality == string equality.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <string.h>
#include <stdio.h>

#include "sr4_eos_internal.h"

#define SR4_IDENT_MAGIC 0x53494431u /* "SID1" */
#define SR4_IDENT_MAX   2048

#define SR4_TAG_PUID 0x50554944ULL
#define SR4_TAG_EPIC 0x45504943ULL

typedef struct Sr4Ident {
    uint32_t magic;
    int kind;
    uint64_t steamid;
    char str[0x21];
} Sr4Ident;

static Sr4Ident g_idents[SR4_IDENT_MAX];
static int g_ident_count = 0;
static SRWLOCK g_ident_lock = SRWLOCK_INIT;

static uint64_t mix64(uint64_t z) {
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ULL;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBULL;
    return z ^ (z >> 31);
}

static int hex_nib(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static int parse_hex64(const char *s, uint64_t *out) {
    uint64_t v = 0;
    int i;
    for (i = 0; i < 16; i++) {
        int d = hex_nib(s[i]);
        if (d < 0) return 0;
        v = (v << 4) | (uint64_t)d;
    }
    *out = v;
    return 1;
}

int sr4_ident_steamid_valid(uint64_t id) {
    uint64_t universe = (id >> 56) & 0xFFULL;
    uint64_t type = (id >> 52) & 0xFULL;
    uint64_t acct = id & 0xFFFFFFFFULL;
    if (acct == 0) return 0;
    if (universe < 1 || universe > 10) return 0;
    if (type < 1 || type > 4) return 0;
    return 1;
}

static uint64_t tag_for_kind(int kind) {
    return kind == SR4_ID_EPIC ? SR4_TAG_EPIC : SR4_TAG_PUID;
}

/* Decode a 32-hex string for the given kind.  Returns 1 and sets *out_id on success. */
static int decode_id(const char *s, size_t len, int kind, uint64_t *out_id) {
    uint64_t hi = 0, lo = 0;
    if (len != 32) return 0;
    if (!parse_hex64(s, &hi) || !parse_hex64(s + 16, &lo)) return 0;
    if (hi != mix64(lo ^ tag_for_kind(kind))) return 0;
    if (!sr4_ident_steamid_valid(lo)) return 0;
    *out_id = lo;
    return 1;
}

static void format_id(uint64_t steamid, int kind, char out[33]) {
    static const char hx[] = "0123456789abcdef";
    uint64_t hi = mix64(steamid ^ tag_for_kind(kind));
    uint64_t vals[2];
    int h, i;
    vals[0] = hi;
    vals[1] = steamid;
    for (h = 0; h < 2; h++) {
        for (i = 0; i < 16; i++) {
            out[h * 16 + i] = hx[(vals[h] >> (60 - i * 4)) & 0xF];
        }
    }
    out[32] = 0;
}

void *sr4_ident_intern(const char *s, size_t len, int kind) {
    char tmp[33];
    uint64_t sid = 0;
    int i, n;
    int found = -1;
    if (!s || len == 0 || len > 32) return NULL;
    if (kind != SR4_ID_PUID && kind != SR4_ID_EPIC) return NULL;
    memcpy(tmp, s, len);
    tmp[len] = 0;
    /* Reject embedded NULs (length must match the C string). */
    if (strlen(tmp) != len) return NULL;
    if (len == 32) (void)decode_id(tmp, len, kind, &sid);

    AcquireSRWLockExclusive(&g_ident_lock);
    n = g_ident_count;
    for (i = 0; i < n; i++) {
        if (g_idents[i].kind == kind && strcmp(g_idents[i].str, tmp) == 0) {
            found = i;
            break;
        }
    }
    if (found < 0) {
        if (n >= SR4_IDENT_MAX) {
            ReleaseSRWLockExclusive(&g_ident_lock);
            return NULL;
        }
        found = n;
        memset(&g_idents[found], 0, sizeof(g_idents[found]));
        g_idents[found].kind = kind;
        g_idents[found].steamid = sid;
        memcpy(g_idents[found].str, tmp, len + 1);
        g_idents[found].magic = SR4_IDENT_MAGIC;
        g_ident_count = n + 1;
    }
    ReleaseSRWLockExclusive(&g_ident_lock);
    return &g_idents[found];
}

void *sr4_ident_from_steamid(uint64_t steamid, int kind) {
    char buf[33];
    if (!sr4_ident_steamid_valid(steamid)) return NULL;
    if (kind != SR4_ID_PUID && kind != SR4_ID_EPIC) return NULL;
    format_id(steamid, kind, buf);
    return sr4_ident_intern(buf, 32, kind);
}

static Sr4Ident *ident_check(const void *h, int kind, int *ok) {
    const Sr4Ident *rec = (const Sr4Ident *)h;
    uintptr_t base = (uintptr_t)&g_idents[0];
    uintptr_t p = (uintptr_t)h;
    size_t off;
    *ok = 0;
    if (!h) return NULL;
    if (p < base) return NULL;
    off = (size_t)(p - base);
    if (off % sizeof(Sr4Ident) != 0) return NULL;
    if (off / sizeof(Sr4Ident) >= SR4_IDENT_MAX) return NULL;
    if (rec->magic != SR4_IDENT_MAGIC) return NULL;
    if (kind && rec->kind != kind) return NULL;
    *ok = 1;
    return (Sr4Ident *)rec;
}

int sr4_ident_is_valid(const void *h, int kind) {
    int ok = 0;
    AcquireSRWLockShared(&g_ident_lock);
    (void)ident_check(h, kind, &ok);
    ReleaseSRWLockShared(&g_ident_lock);
    return ok;
}

const char *sr4_ident_str(const void *h) {
    int ok = 0;
    Sr4Ident *rec;
    AcquireSRWLockShared(&g_ident_lock);
    rec = ident_check(h, 0, &ok);
    ReleaseSRWLockShared(&g_ident_lock);
    return ok ? rec->str : NULL;
}

uint64_t sr4_ident_steamid(const void *h) {
    int ok = 0;
    Sr4Ident *rec;
    uint64_t v;
    AcquireSRWLockShared(&g_ident_lock);
    rec = ident_check(h, 0, &ok);
    v = ok ? rec->steamid : 0;
    ReleaseSRWLockShared(&g_ident_lock);
    return v;
}

void sr4_ident_local_ids(void **epic_out, void **puid_out) {
    uint64_t id = sr4_steam_local_id();
    if (epic_out) *epic_out = id ? sr4_ident_from_steamid(id, SR4_ID_EPIC) : NULL;
    if (puid_out) *puid_out = id ? sr4_ident_from_steamid(id, SR4_ID_PUID) : NULL;
}

void *sr4_ident_local_epic(void) {
    void *e = NULL;
    sr4_ident_local_ids(&e, NULL);
    return e;
}

void *sr4_ident_local_puid(void) {
    void *p = NULL;
    sr4_ident_local_ids(NULL, &p);
    return p;
}
