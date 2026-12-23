/*
 * sr4_extra_patches.c - extra patch groups (see sr4_extra_patches.h).
 *
 * Patterns and replacement bytes are mirrored in tools/verify_build.py.
 * Patch semantics summary (full evidence: D:\sr4-re\reports\patch_plan.md):
 *
 * stability:
 *   watchdog_a_timeout_120s  0x5B3651  add eax,0x4E20  -> add eax,0x1D4C0 (20 s -> 120 s)
 *   watchdog_b_timeout_120s  0x5BA2A2  same immediate for the event 0x800 watchdog
 *   presence_timer_1000ms    0x99C76C  mov edx,0xBB8   -> mov edx,0x3E8   (3000 -> 1000 ms, 2 bytes b8 0b -> e8 03)
 *   connect_retry_10000ms    0x99A197  mov edx,0x4E20  -> mov edx,0x2710  (20000 -> 10000 ms, 4 bytes)
 * loading:
 *   scheduler_poll_sleep0    0xC2A972  mov ecx,1       -> mov ecx,0       (Sleep(1) -> Sleep(0))
 *   scheduler_join_sleep0    0xC2FB24  mov ecx,2       -> mov ecx,0       (Sleep(2) -> Sleep(0))
 *   thread_join_sleep0       0xC2FE63  mov ecx,2       -> mov ecx,0       (Sleep(2) -> Sleep(0))
 * loading_async (experimental, set 1A - all three or none):
 *   cf_open_overlapped_flag  0xC09676  0x80 -> 0x40000080 CreateFileA flag (FILE_FLAG_OVERLAPPED)
 *   cf_open_overlapped_mirror 0xC09682 [cfile+8] mirror 0x80 -> 0x40000080
 *   cf_read_pool_force_pool  0xC09917  je 0x140c09c2c -> 6x NOP ([cfile+0xc]&1 pool path)
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stddef.h>
#include "sr4_extra_patches.h"
#include "sr4_log.h"

typedef struct Sr4Patch {
    const char *name;
    const unsigned char *pattern;
    size_t pattern_len;
    size_t patch_offset;
    const unsigned char *expected;
    const unsigned char *replacement;
    size_t patch_len;
} Sr4Patch;

/* ---------- stability ---------- */
static const unsigned char P_WD_A[] = {
    0x85, 0xc0, 0x0f, 0x84, 0x2c, 0x01, 0x00, 0x00, 0x05, 0x20, 0x4e, 0x00, 0x00, 0x3b, 0x05, 0x49
};
static const unsigned char P_WD_B[] = {
    0x85, 0xc0, 0x0f, 0x84, 0x33, 0x01, 0x00, 0x00, 0x05, 0x20, 0x4e, 0x00, 0x00, 0x3b, 0x05, 0xf8
};
static const unsigned char P_PRESENCE[] = {
    0x79, 0x93, 0x25, 0x00, 0x84, 0xc0, 0x74, 0x6b, 0xba, 0xb8, 0x0b, 0x00, 0x00, 0x48, 0x8d, 0x0d
};
static const unsigned char P_RETRY[] = {
    0xff, 0x48, 0x8d, 0x0d, 0x2e, 0x73, 0xf7, 0x00, 0xba, 0x20, 0x4e, 0x00, 0x00, 0x0f, 0x95, 0x05
};
static const unsigned char O_204E0000[] = { 0x20, 0x4e, 0x00, 0x00 };
static const unsigned char R_120S[] = { 0xc0, 0xd4, 0x01, 0x00 };
static const unsigned char O_B80B[] = { 0xb8, 0x0b };
static const unsigned char R_1S[] = { 0xe8, 0x03 };
static const unsigned char R_10S[] = { 0x10, 0x27, 0x00, 0x00 };

static const Sr4Patch g_stability[] = {
    { "watchdog_a_timeout_120s", P_WD_A, sizeof(P_WD_A), 9, O_204E0000, R_120S, 4 },
    { "watchdog_b_timeout_120s", P_WD_B, sizeof(P_WD_B), 9, O_204E0000, R_120S, 4 },
    { "presence_timer_1000ms", P_PRESENCE, sizeof(P_PRESENCE), 9, O_B80B, R_1S, 2 },
    { "connect_retry_10000ms", P_RETRY, sizeof(P_RETRY), 9, O_204E0000, R_10S, 4 }
};

/* ---------- loading (low risk polling) ---------- */
static const unsigned char P_SCHED_POLL[] = {
    0x0f, 0xb6, 0x43, 0x01, 0x84, 0xc0, 0x75, 0x13, 0xb9, 0x01, 0x00, 0x00, 0x00, 0xff, 0x15, 0xfc
};
static const unsigned char P_JOIN_SLEEP[] = {
    0x0b, 0x7d, 0x00, 0x40, 0x84, 0xf6, 0x75, 0x4b, 0xb9, 0x02, 0x00, 0x00, 0x00, 0xff, 0x15, 0x4a
};
static const unsigned char P_TJOIN_SLEEP[] = {
    0x08, 0x7d, 0x00, 0x40, 0x84, 0xf6, 0x75, 0x4a, 0xb9, 0x02, 0x00, 0x00, 0x00, 0xff, 0x15, 0x0b
};
static const unsigned char O_01[] = { 0x01 };
static const unsigned char O_02[] = { 0x02 };
static const unsigned char R_00[] = { 0x00 };

static const Sr4Patch g_loading[] = {
    { "scheduler_poll_sleep0", P_SCHED_POLL, sizeof(P_SCHED_POLL), 9, O_01, R_00, 1 },
    { "scheduler_join_sleep0", P_JOIN_SLEEP, sizeof(P_JOIN_SLEEP), 9, O_02, R_00, 1 },
    { "thread_join_sleep0", P_TJOIN_SLEEP, sizeof(P_TJOIN_SLEEP), 9, O_02, R_00, 1 }
};

/* ---------- loading_async (experimental set 1A) ---------- */
static const unsigned char P_CF_OPEN[] = {
    0x45, 0x33, 0xc9, 0x48, 0x89, 0x5c, 0x24, 0x30, 0xc7, 0x44, 0x24, 0x28, 0x80, 0x00, 0x00, 0x00
};
static const unsigned char P_CF_MIRROR[] = {
    0x00, 0x00, 0x00, 0x8b, 0xd5, 0x49, 0x8b, 0xcf, 0xc7, 0x47, 0x08, 0x80, 0x00, 0x00, 0x00, 0x89
};
static const unsigned char P_CF_POOL[] = {
    0x00, 0x33, 0xed, 0x41, 0xf6, 0x40, 0x0c, 0x01, 0x0f, 0x84, 0x0f, 0x03, 0x00, 0x00, 0x48, 0x8b
};
static const unsigned char O_00[] = { 0x00 };
static const unsigned char R_40[] = { 0x40 };
static const unsigned char O_JE6[] = { 0x0f, 0x84, 0x0f, 0x03, 0x00, 0x00 };
static const unsigned char R_NOP6[] = { 0x90, 0x90, 0x90, 0x90, 0x90, 0x90 };

static const Sr4Patch g_loading_async[] = {
    { "cf_open_overlapped_flag", P_CF_OPEN, sizeof(P_CF_OPEN), 15, O_00, R_40, 1 },
    { "cf_open_overlapped_mirror", P_CF_MIRROR, sizeof(P_CF_MIRROR), 14, O_00, R_40, 1 },
    { "cf_read_pool_force_pool", P_CF_POOL, sizeof(P_CF_POOL), 8, O_JE6, R_NOP6, 6 }
};

static int mem_eq(const unsigned char *a, const unsigned char *b, size_t n) {
    size_t i;
    for (i = 0; i < n; i++) if (a[i] != b[i]) return 0;
    return 1;
}

/* Finds the patch site in the mapped .text (which may already contain earlier
 * patches, exactly like apply_one in sr4_display_fix.c). Returns 1 on success
 * and writes the site pointer. Does not modify memory. */
static int find_site(const Sr4Patch *p, const unsigned char *text, size_t text_len,
                     unsigned char **site_out, unsigned int *rva_out, DWORD text_rva) {
    size_t i, hit = 0;
    int hits = 0;
    if (p->pattern_len < p->patch_offset + p->patch_len) {
        sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (bad table entry)", p->name);
        return 0;
    }
    for (i = 0; i + p->pattern_len <= text_len; i++) {
        if (text[i] == p->pattern[0] && mem_eq(text + i, p->pattern, p->pattern_len)) {
            hit = i;
            hits++;
            if (hits > 1) break;
        }
    }
    if (hits != 1) {
        sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (signature matches=%d)", p->name, hits);
        return 0;
    }
    if (!mem_eq(text + hit + p->patch_offset, p->expected, p->patch_len)) {
        sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (unexpected bytes at rva 0x%x)", p->name,
                (unsigned)(text_rva + hit + p->patch_offset));
        return 0;
    }
    *site_out = (unsigned char *)(text + hit + p->patch_offset);
    *rva_out = text_rva + (unsigned int)(hit + p->patch_offset);
    return 1;
}

/* ---------- live group toggle (in-game SR4 settings) ---------- */

typedef struct Sr4PatchGroupState {
    const Sr4Patch *patches;
    int count;
    unsigned char *sites[8];
    unsigned int rvas[8];
    int located;   /* find_site succeeded for every patch in the group */
    int enabled;   /* replacement bytes are currently written */
} Sr4PatchGroupState;

static Sr4PatchGroupState g_group_state[3];

static void init_group_state(Sr4PatchGroupState *g, const Sr4Patch *patches, int count) {
    int i;
    g->patches = patches;
    g->count = count > 8 ? 8 : count;
    for (i = 0; i < 8; i++) { g->sites[i] = NULL; g->rvas[i] = 0; }
    g->located = 0;
    g->enabled = 0;
}

/* Locates the .text section of the main module. */
static int main_text(unsigned char **text_out, size_t *len_out, DWORD *rva_out) {
    HMODULE mod = GetModuleHandleW(NULL);
    const unsigned char *base = (const unsigned char *)mod;
    const IMAGE_DOS_HEADER *dos;
    const IMAGE_NT_HEADERS64 *nt;
    const IMAGE_SECTION_HEADER *sec;
    WORD i, nsec;
    if (!base) return 0;
    dos = (const IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
    nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return 0;
    nsec = nt->FileHeader.NumberOfSections;
    sec = IMAGE_FIRST_SECTION(nt);
    for (i = 0; i < nsec; i++, sec++) {
        if (sec->Name[0] == '.' && sec->Name[1] == 't' && sec->Name[2] == 'e' && sec->Name[3] == 'x' && sec->Name[4] == 't') {
            *text_out = (unsigned char *)(base + sec->VirtualAddress);
            *len_out = sec->Misc.VirtualSize < sec->SizeOfRawData ? sec->Misc.VirtualSize : sec->SizeOfRawData;
            *rva_out = sec->VirtualAddress;
            return 1;
        }
    }
    return 0;
}

/* Finds (once) every patch site of a group in the current .text. The group
 * must currently hold its original bytes (never applied or disabled again). */
static int group_locate(Sr4PatchGroupState *g, const char *name) {
    unsigned char *text = NULL;
    size_t text_len = 0;
    DWORD text_rva = 0;
    int i;
    if (g->located) return 1;
    if (!main_text(&text, &text_len, &text_rva) || text_len < 0x1000) return 0;
    for (i = 0; i < g->count; i++) {
        g->sites[i] = NULL;
        if (!find_site(&g->patches[i], text, text_len, &g->sites[i], &g->rvas[i], text_rva)) {
            sr4_log(SR4_LOG_INFO, "patches[%s]: verification failed at '%s'", name, g->patches[i].name);
            return 0;
        }
    }
    g->located = 1;
    return 1;
}

/* Writes the replacement (enable=1) or expected (enable=0) bytes at every
 * located site. Returns the number of sites written. */
static int group_write_bytes(Sr4PatchGroupState *g, int enable) {
    int i, ok = 0;
    for (i = 0; i < g->count; i++) {
        DWORD old_prot = 0;
        const unsigned char *src = enable ? g->patches[i].replacement : g->patches[i].expected;
        size_t len = g->patches[i].patch_len;
        if (!VirtualProtect(g->sites[i], len, PAGE_EXECUTE_READWRITE, &old_prot)) {
            sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (VirtualProtect error %lu)", g->patches[i].name,
                    (unsigned long)GetLastError());
            continue;
        }
        CopyMemory(g->sites[i], src, len);
        VirtualProtect(g->sites[i], len, old_prot, &old_prot);
        FlushInstructionCache(GetCurrentProcess(), g->sites[i], len);
        ok++;
    }
    return ok;
}

/* Applies or reverts the whole group. Never leaves a half-patched group: on a
 * partial failure the previous state is restored. Returns 1 on success. */
static int group_write(Sr4PatchGroupState *g, const char *name, int enable) {
    int ok, i;
    if (!g->located) return 0;
    ok = group_write_bytes(g, enable);
    if (ok != g->count) {
        int restored;
        sr4_log(SR4_LOG_INFO, "patches[%s]: %s failed (%d/%d); restoring previous state",
                name, enable ? "enable" : "disable", ok, g->count);
        restored = group_write_bytes(g, g->enabled);
        sr4_log(SR4_LOG_INFO, "patches[%s]: rollback %s (%d/%d), group remains %s", name,
                restored == g->count ? "complete" : "INCOMPLETE", restored, g->count,
                g->enabled ? "enabled" : "disabled");
        return 0;
    }
    g->enabled = enable ? 1 : 0;
    for (i = 0; i < g->count; i++) {
        sr4_log(SR4_LOG_INFO, "patch '%s': %s at rva 0x%x %s", g->patches[i].name,
                enable ? "applied" : "reverted", g->rvas[i], enable ? "(live)" : "(live off)");
    }
    sr4_log(SR4_LOG_INFO, "patches[%s]: %s %d/%d", name, enable ? "enabled live" : "disabled live", ok, g->count);
    return 1;
}

static Sr4PatchGroupState *group_for_index(int group) {
    if (group == 0) return &g_group_state[0];
    if (group == 1) return &g_group_state[1];
    if (group == 2) return &g_group_state[2];
    return NULL;
}

/* Applies one patch group immediately (live from the in-game settings UI).
 * group: 0 = stability, 1 = loading, 2 = loading_async. enable 0/1.
 * Returns 1 when the group is in the requested state. Safe to call repeatedly. */
int sr4_extra_patches_set_group(int group, int enable) {
    Sr4PatchGroupState *g = group_for_index(group);
    const char *name = group == 0 ? "stability" : group == 1 ? "loading" : "loading_async";
    enable = enable ? 1 : 0;
    if (!g) return 0;
    sr4_log_diag("patches[%s]: live request enable=%d (located=%d enabled=%d)", name, enable, g->located, g->enabled);
    if (g->located && g->enabled == enable) return 1;
    if (enable) {
        if (!group_locate(g, name)) return 0;
        return group_write(g, name, 1);
    }
    if (!g->located) { g->enabled = 0; return 1; }
    return group_write(g, name, 0);
}

int sr4_extra_patches_apply(int stability, int loading, int loading_async) {
    HMODULE mod = GetModuleHandleW(NULL);
    const unsigned char *base = (const unsigned char *)mod;
    const IMAGE_DOS_HEADER *dos;
    const IMAGE_NT_HEADERS64 *nt;
    const IMAGE_SECTION_HEADER *sec;
    unsigned char *text = NULL;
    size_t text_len = 0;
    DWORD text_rva = 0;
    WORD i, nsec;
    int total = 0;

    if (!base) { sr4_log(SR4_LOG_INFO, "extra patches: no main module"); return 0; }
    dos = (const IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) return 0;
    nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return 0;
    nsec = nt->FileHeader.NumberOfSections;
    sec = IMAGE_FIRST_SECTION(nt);
    for (i = 0; i < nsec; i++, sec++) {
        if (sec->Name[0] == '.' && sec->Name[1] == 't' && sec->Name[2] == 'e' && sec->Name[3] == 'x' && sec->Name[4] == 't') {
            text = (unsigned char *)(base + sec->VirtualAddress);
            text_len = sec->Misc.VirtualSize < sec->SizeOfRawData ? sec->Misc.VirtualSize : sec->SizeOfRawData;
            text_rva = sec->VirtualAddress;
            break;
        }
    }
    if (!text || text_len < 0x1000) { sr4_log(SR4_LOG_INFO, "extra patches: .text not found"); return 0; }

    init_group_state(&g_group_state[0], g_stability, (int)(sizeof(g_stability) / sizeof(g_stability[0])));
    init_group_state(&g_group_state[1], g_loading, (int)(sizeof(g_loading) / sizeof(g_loading[0])));
    init_group_state(&g_group_state[2], g_loading_async, (int)(sizeof(g_loading_async) / sizeof(g_loading_async[0])));

    if (stability) {
        if (group_locate(&g_group_state[0], "stability"))
            total += group_write(&g_group_state[0], "stability", 1) ? g_group_state[0].count : 0;
    } else
        sr4_log(SR4_LOG_INFO, "patches[stability]: disabled by config");
    if (loading) {
        if (group_locate(&g_group_state[1], "loading"))
            total += group_write(&g_group_state[1], "loading", 1) ? g_group_state[1].count : 0;
    } else
        sr4_log(SR4_LOG_INFO, "patches[loading]: disabled by config");
    if (loading_async) {
        if (group_locate(&g_group_state[2], "loading_async"))
            total += group_write(&g_group_state[2], "loading_async", 1) ? g_group_state[2].count : 0;
    } else
        sr4_log(SR4_LOG_INFO, "patches[loading_async]: disabled by config");
    return total;
}
