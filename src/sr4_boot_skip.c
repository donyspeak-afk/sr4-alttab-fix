/*
 * sr4_boot_skip.c - startup logo / boot-overlay timer skip (see sr4_boot_skip.h).
 *
 * Evidence: D:\sr4-re\work\research\boot_skip.md (build 10919019).
 * Patterns and replacement bytes are mirrored in tools/verify_build.py
 * (EXTRA_PATCHES["boot_skip"]).
 *
 *   logo_skip_videos           0x4B6E1B  75 0F -> 90 90
 *       forces the "logo videos already skipped" branch of 0x4B6E10
 *       ([0x6260004]=3; same path as display.ini SkipIntroVideo)
 *   boot_overlay_timer1_1ms    0x3648BB  1000 ms -> 1 ms (state 1 tail, 0x3648BA)
 *   boot_overlay_timer2_1ms    0x3649CE  2500 ms -> 1 ms (state 2 tail, 0x3649CD)
 *   boot_overlay_timer3_1ms    0x364A74  1000 ms -> 1 ms (state 3 tail, 0x364A73)
 *
 * The real completion gates ([0x5D3B068], [0x5D3B05B], [0x1CD1587]) and the
 * main-thread hand-off are left untouched.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stddef.h>
#include "sr4_boot_skip.h"
#include "sr4_log.h"

typedef struct Sr4BootPatch {
    const char *name;
    const unsigned char *pattern;
    size_t pattern_len;
    size_t patch_offset;
    const unsigned char *expected;
    const unsigned char *replacement;
    size_t patch_len;
    unsigned int expect_rva;
} Sr4BootPatch;

static const unsigned char P_LOGO[] = {
    0x48, 0x83, 0xec, 0x28, 0x80, 0x3d, 0x41, 0x5b, 0xac, 0x05, 0x01, 0x75,
    0x0f, 0xc7, 0x05, 0xdd, 0x91, 0xda, 0x05, 0x03, 0x00, 0x00, 0x00
};
static const unsigned char P_TIMER1[] = {
    0xe8, 0x26, 0xa1, 0xed, 0xff, 0xba, 0xe8, 0x03, 0x00, 0x00, 0x48, 0x8d,
    0x4d, 0x6f, 0xe8, 0x18, 0xf9, 0x8a, 0x00
};
static const unsigned char P_TIMER2[] = {
    0xba, 0xc4, 0x09, 0x00, 0x00, 0x48, 0x8d, 0x4d, 0x6f, 0xe8, 0x05, 0xf8,
    0x8a, 0x00
};
static const unsigned char P_TIMER3[] = {
    0xba, 0xe8, 0x03, 0x00, 0x00, 0x48, 0x8d, 0x4d, 0x6f, 0xe8, 0x5f, 0xf7,
    0x8a, 0x00, 0xbf
};
static const unsigned char O_JNE[] = { 0x75, 0x0f };
static const unsigned char R_NOP2[] = { 0x90, 0x90 };
static const unsigned char O_1000MS[] = { 0xe8, 0x03, 0x00, 0x00 };
static const unsigned char O_2500MS[] = { 0xc4, 0x09, 0x00, 0x00 };
static const unsigned char R_1MS[] = { 0x01, 0x00, 0x00, 0x00 };

static const Sr4BootPatch g_boot_patches[] = {
    { "logo_skip_videos", P_LOGO, sizeof(P_LOGO), 11, O_JNE, R_NOP2, 2, 0x4B6E1B },
    { "boot_overlay_timer1_1ms", P_TIMER1, sizeof(P_TIMER1), 6, O_1000MS, R_1MS, 4, 0x3648BB },
    { "boot_overlay_timer2_1ms", P_TIMER2, sizeof(P_TIMER2), 1, O_2500MS, R_1MS, 4, 0x3649CE },
    { "boot_overlay_timer3_1ms", P_TIMER3, sizeof(P_TIMER3), 1, O_1000MS, R_1MS, 4, 0x364A74 }
};

static int boot_mem_eq(const unsigned char *a, const unsigned char *b, size_t n) {
    size_t i;
    for (i = 0; i < n; i++) if (a[i] != b[i]) return 0;
    return 1;
}

static int boot_main_text(unsigned char **text_out, size_t *len_out, DWORD *rva_out) {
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
    if (nt->Signature != IMAGE_NT_SIGNATURE ||
        nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return 0;
    nsec = nt->FileHeader.NumberOfSections;
    sec = IMAGE_FIRST_SECTION(nt);
    for (i = 0; i < nsec; i++, sec++) {
        if (sec->Name[0] == '.' && sec->Name[1] == 't' && sec->Name[2] == 'e' &&
            sec->Name[3] == 'x' && sec->Name[4] == 't') {
            *text_out = (unsigned char *)(base + sec->VirtualAddress);
            *len_out = sec->Misc.VirtualSize < sec->SizeOfRawData
                           ? sec->Misc.VirtualSize : sec->SizeOfRawData;
            *rva_out = sec->VirtualAddress;
            return 1;
        }
    }
    return 0;
}

static int boot_find_site(const Sr4BootPatch *p, const unsigned char *text, size_t text_len,
                          unsigned char **site_out, unsigned int *rva_out, DWORD text_rva) {
    size_t i, hit = 0;
    int hits = 0;
    if (p->pattern_len < p->patch_offset + p->patch_len) {
        sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (bad table entry)", p->name);
        return 0;
    }
    for (i = 0; i + p->pattern_len <= text_len; i++) {
        if (text[i] == p->pattern[0] && boot_mem_eq(text + i, p->pattern, p->pattern_len)) {
            hit = i;
            hits++;
            if (hits > 1) break;
        }
    }
    if (hits != 1) {
        sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (signature matches=%d)", p->name, hits);
        return 0;
    }
    if (!boot_mem_eq(text + hit + p->patch_offset, p->expected, p->patch_len)) {
        sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (unexpected bytes at rva 0x%x)", p->name,
                (unsigned)(text_rva + hit + p->patch_offset));
        return 0;
    }
    {
        unsigned int rva = text_rva + (unsigned int)(hit + p->patch_offset);
        if (rva != p->expect_rva) {
            sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (rva 0x%x != expected 0x%x)", p->name,
                    rva, p->expect_rva);
            return 0;
        }
        *site_out = (unsigned char *)(text + hit + p->patch_offset);
        *rva_out = rva;
    }
    return 1;
}

int sr4_boot_skip_apply(int enable) {
    const int count = (int)(sizeof(g_boot_patches) / sizeof(g_boot_patches[0]));
    unsigned char *text = NULL;
    size_t text_len = 0;
    DWORD text_rva = 0;
    unsigned char *sites[8];
    unsigned int rvas[8];
    int i, written = 0;

    if (!enable) {
        sr4_log(SR4_LOG_INFO, "patches[boot_skip]: disabled by config");
        return 0;
    }
    if (!boot_main_text(&text, &text_len, &text_rva) || text_len < 0x1000) {
        sr4_log(SR4_LOG_INFO, "patches[boot_skip]: .text not found");
        return 0;
    }
    /* Locate + verify every site before writing any byte. */
    for (i = 0; i < count; i++) {
        sites[i] = NULL;
        rvas[i] = 0;
        if (!boot_find_site(&g_boot_patches[i], text, text_len, &sites[i], &rvas[i], text_rva)) {
            sr4_log(SR4_LOG_INFO, "patches[boot_skip]: verification failed at '%s'",
                    g_boot_patches[i].name);
            return 0;
        }
    }
    for (i = 0; i < count; i++) {
        DWORD old_prot = 0;
        size_t len = g_boot_patches[i].patch_len;
        if (!VirtualProtect(sites[i], len, PAGE_EXECUTE_READWRITE, &old_prot)) {
            sr4_log(SR4_LOG_INFO, "patch '%s': FAILED (VirtualProtect error %lu)",
                    g_boot_patches[i].name, (unsigned long)GetLastError());
            break;
        }
        CopyMemory(sites[i], g_boot_patches[i].replacement, len);
        VirtualProtect(sites[i], len, old_prot, &old_prot);
        FlushInstructionCache(GetCurrentProcess(), sites[i], len);
        written++;
    }
    if (written != count) {
        int j;
        sr4_log(SR4_LOG_INFO, "patches[boot_skip]: enable failed (%d/%d); restoring original bytes",
                written, count);
        for (j = 0; j < written; j++) {
            DWORD old_prot = 0;
            size_t len = g_boot_patches[j].patch_len;
            if (VirtualProtect(sites[j], len, PAGE_EXECUTE_READWRITE, &old_prot)) {
                CopyMemory(sites[j], g_boot_patches[j].expected, len);
                VirtualProtect(sites[j], len, old_prot, &old_prot);
                FlushInstructionCache(GetCurrentProcess(), sites[j], len);
            }
        }
        return 0;
    }
    for (i = 0; i < count; i++) {
        sr4_log(SR4_LOG_INFO, "patch '%s': applied at rva 0x%x (boot skip)", g_boot_patches[i].name,
                rvas[i]);
    }
    sr4_log(SR4_LOG_INFO, "patches[boot_skip]: enabled %d/%d", written, count);
    return written;
}
