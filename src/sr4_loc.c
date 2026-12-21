/*
 * sr4_loc.c - runtime localization overrides (see sr4_loc.h).
 *
 * 1. loc_get detour (RVA 0x4B5570, build-locked sr_hv.exe 10919019):
 *    prologue 40 57 48 83 EC 20 (push rdi; sub rsp,0x20) is replaced with
 *    E9 rel32 + 90; the stub/trampoline live in a nearby RWX page.
 *    sr4_loc_get_hook(hash), __fastcall(ecx = hash):
 *      a. [ui] subtitles_en=1 and hash in the baked English subtitle table
 *         (src/sr4_sub_data.c) -> English string,
 *      b. [ui] language=uk and hash in the built-in Ukrainian table ->
 *         Ukrainian string,
 *      c. otherwise the original loc_get (engine tables for the loaded
 *         official language, or US).
 *
 * 2. Engine language pre-seed: sr_hv.exe statically imports DINPUT8.dll, so
 *    DllMain runs before the exe entry point and before init_language
 *    (0x4B68A0). That function skips platform detection when the language
 *    index global (RVA 0x1826368) is != -1; writing the target code-table
 *    index there makes 0x4B690F load the matching *_<LANG>.le_strings tables
 *    and charlist through 0x4B6590. -localize_language still wins because
 *    0x4B690F prefers the override buffer. uk/us use index 0 (US); auto leaves
 *    the game's own detection untouched.
 *
 * 3. Engine subtitles flag setter (RVA 0x3D1E60, 8 bytes:
 *    88 0D disp32 C3 = mov [base+0x17D3744], cl; ret). Startup language init
 *    sets the flag to (language index != 0) and the native Gameplay toggle
 *    calls the same setter. Our detour forces the flag to 1 while
 *    [ui] subtitles_en=1 and remembers the engine's own last value to restore
 *    it when the user switches our toggle off live.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <stdint.h>
#include <string.h>

#include "sr4_loc.h"
#include "sr4_loc_data.h"
#include "sr4_sub_data.h"
#include "sr4_config.h"
#include "sr4_log.h"

#define SR4_LOC_RVA_GET        0x4B5570u
#define SR4_LOC_RVA_LANG_INDEX 0x1826368u  /* int g_lang_index */
#define SR4_LOC_RVA_SUB_SET    0x3D1E60u   /* void set_subtitles_flag(cl) */
#define SR4_LOC_RVA_SUB_FLAG   0x17D3744u  /* byte engine subtitles flag */

/* First 6 bytes of loc_get (push rdi; sub rsp,0x20). */
static const unsigned char g_loc_prologue[6] = { 0x40, 0x57, 0x48, 0x83, 0xEC, 0x20 };

typedef const wchar_t *(__fastcall *Sr4LocGetFn)(unsigned int hash);
static Sr4LocGetFn g_loc_tramp = NULL;
static int g_loc_active = 0;

typedef void (__fastcall *Sr4SubSetFn)(unsigned char cl);
static Sr4SubSetFn g_sub_tramp = NULL;
static int g_sub_active = 0;
static unsigned char *g_sub_base = NULL;
static volatile LONG g_sub_orig = 0;
static volatile LONG g_sub_have_orig = 0;

int sr4_loc_hook_active(void) {
    return g_loc_active;
}

int sr4_loc_sub_hook_active(void) {
    return g_sub_active;
}

const wchar_t *sr4_loc_lookup_uk(unsigned int hash) {
    int lo = 0, hi = g_sr4_loc_hash_count - 1;
    while (lo <= hi) {
        int mid = lo + ((hi - lo) >> 1);
        unsigned int h = g_sr4_loc_hash[mid].hash;
        if (h == hash) return g_sr4_loc_hash[mid].text;
        if (h < hash) lo = mid + 1;
        else hi = mid - 1;
    }
    return NULL;
}

const wchar_t *sr4_loc_lookup_sub(unsigned int hash) {
    int lo = 0, hi = g_sr4_sub_hash_count - 1;
    while (lo <= hi) {
        int mid = lo + ((hi - lo) >> 1);
        unsigned int h = g_sr4_sub_hash[mid].hash;
        if (h == hash) return g_sr4_sub_hash[mid].text;
        if (h < hash) lo = mid + 1;
        else hi = mid - 1;
    }
    return NULL;
}

const char *sr4_loc_lookup_uk_text(const char *en) {
    int i;
    if (!en) return NULL;
    for (i = 0; i < g_sr4_loc_text_count; i++) {
        if (strcmp(g_sr4_loc_text[i].en, en) == 0) return g_sr4_loc_text[i].uk;
    }
    return NULL;
}

static const wchar_t *__fastcall sr4_loc_get_hook(unsigned int hash) {
    /* ui_language/subtitles_en are written by sr4_config_set (same UI thread
     * that resolves text tags); read them once per lookup. */
    if (g_sr4_cfg.subtitles_en) {
        const wchar_t *en = sr4_loc_lookup_sub(hash);
        if (en) return en;
    }
    if (g_sr4_cfg.ui_language == SR4_LANG_UK) {
        const wchar_t *uk = sr4_loc_lookup_uk(hash);
        if (uk) return uk;
    }
    return g_loc_tramp(hash);
}

static void __fastcall sr4_sub_set_hook(unsigned char cl) {
    cl = cl ? 1 : 0;
    /* Track what the engine itself wants so a live switch-off of our toggle
     * restores the native Subtitles option value. */
    InterlockedExchange(&g_sub_orig, (LONG)cl);
    InterlockedExchange(&g_sub_have_orig, 1);
    if (g_sr4_cfg.subtitles_en) {
        g_sub_tramp(1);
        return;
    }
    g_sub_tramp(cl);
}

int sr4_loc_apply_subtitles(void) {
    int orig;
    if (!g_sub_active || !g_sub_tramp) return 0;
    orig = (int)InterlockedCompareExchange(&g_sub_orig, 0, 0);
    if (g_sr4_cfg.subtitles_en) {
        if (!InterlockedCompareExchange(&g_sub_have_orig, 0, 0) && g_sub_base) {
            orig = (int)g_sub_base[SR4_LOC_RVA_SUB_FLAG];
            InterlockedExchange(&g_sub_orig, (LONG)orig);
            InterlockedExchange(&g_sub_have_orig, 1);
        }
        g_sub_tramp(1);
    } else if (InterlockedCompareExchange(&g_sub_have_orig, 0, 0)) {
        g_sub_tramp((unsigned char)(orig ? 1 : 0));
    }
    return 1;
}

/* Allocates one RWX page within rel32 range of `target`. */
static unsigned char *loc_alloc_near(const void *target, size_t size) {
    SYSTEM_INFO si;
    uintptr_t gran;
    uintptr_t base;
    uintptr_t step;
    GetSystemInfo(&si);
    gran = si.dwAllocationGranularity ? (uintptr_t)si.dwAllocationGranularity : 0x10000u;
    base = (uintptr_t)target & ~(gran - 1);
    for (step = gran; step < 0x60000000u; step += gran) {
        if (base + step > base) {
            void *p = VirtualAlloc((void *)(base + step), size, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (p) return (unsigned char *)p;
        }
        if (base > step) {
            void *p = VirtualAlloc((void *)(base - step), size, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
            if (p) return (unsigned char *)p;
        }
    }
    return NULL;
}

/* Writes `mov rax, imm64(addr); jmp rax` (12 bytes) into dst. */
static void loc_emit_abs_jmp(unsigned char *dst, const void *addr) {
    uintptr_t p = (uintptr_t)addr;
    dst[0] = 0x48; dst[1] = 0xB8;
    memcpy(dst + 2, &p, sizeof(p));
    dst[10] = 0xFF; dst[11] = 0xE0;
}

/* Pre-seeds the engine language index before the game's language init. */
static void loc_preseed_engine_language(unsigned char *base) {
    volatile int *slot = (volatile int *)(base + SR4_LOC_RVA_LANG_INDEX);
    int before, after, want;
    want = sr4_lang_engine_index(g_sr4_cfg.ui_language);
    before = *slot;
    if (want < 0) {
        sr4_log(SR4_LOG_INFO, "loc: language=auto -> engine language left to the game (initial index %d)", before);
        return;
    }
    *slot = want;
    after = *slot;
    sr4_log(SR4_LOG_INFO, "loc: language=%s -> engine language index pre-set %d -> %d (%s)",
            sr4_config_language_name(g_sr4_cfg.ui_language), before, after,
            after == want ? "ok" : "WRITE FAILED");
}

/* Hooks the engine subtitles flag setter (0x3D1E60). */
static int loc_install_sub_hook(unsigned char *base) {
    unsigned char *target = base + SR4_LOC_RVA_SUB_SET;
    unsigned char *mem, *stub, *tramp;
    DWORD old_prot = 0, tmp_prot = 0;
    int32_t disp = 0, want_disp, t32;
    intptr_t delta, td;
    int32_t rel;

    want_disp = (int32_t)((int64_t)SR4_LOC_RVA_SUB_FLAG - (int64_t)(SR4_LOC_RVA_SUB_SET + 6));
    memcpy(&disp, target + 2, 4);
    if (target[0] != 0x88 || target[1] != 0x0D || target[6] != 0xC3 || disp != want_disp) {
        sr4_log(SR4_LOG_INFO, "loc: subtitles setter prologue mismatch at rva 0x%x; subtitles_en force disabled",
                SR4_LOC_RVA_SUB_SET);
        return 0;
    }
    mem = loc_alloc_near(target, 4096);
    if (!mem) {
        sr4_log(SR4_LOG_INFO, "loc: no memory near subtitles setter; subtitles_en force disabled");
        return 0;
    }
    stub = mem;        /* 32 bytes */
    tramp = mem + 64;  /* 32 bytes */
    loc_emit_abs_jmp(stub, (const void *)&sr4_sub_set_hook);

    /* tramp: mov byte ptr [rip+disp], cl ; ret  (disp re-based on tramp) */
    td = (intptr_t)(base + SR4_LOC_RVA_SUB_FLAG) - (intptr_t)(tramp + 6);
    if (td < INT32_MIN || td > INT32_MAX) {
        sr4_log(SR4_LOG_INFO, "loc: subtitles trampoline out of rel32 range; subtitles_en force disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    t32 = (int32_t)td;
    tramp[0] = 0x88; tramp[1] = 0x0D;
    memcpy(tramp + 2, &t32, 4);
    tramp[6] = 0xC3;

    delta = (intptr_t)stub - (intptr_t)(target + 5);
    if (delta > 0x7FFFFFFFLL || delta < -0x80000000LL) {
        sr4_log(SR4_LOG_INFO, "loc: subtitles stub out of rel32 range; subtitles_en force disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    rel = (int32_t)delta;
    g_sub_tramp = (Sr4SubSetFn)(void *)tramp;
    FlushInstructionCache(GetCurrentProcess(), mem, 128);

    if (!VirtualProtect(target, 7, PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "loc: VirtualProtect(subtitles setter) failed (err %lu); subtitles_en force disabled",
                (unsigned long)GetLastError());
        g_sub_tramp = NULL;
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    target[0] = 0xE9;
    memcpy(target + 1, &rel, 4);
    target[5] = 0x90;
    target[6] = 0x90;
    VirtualProtect(target, 7, old_prot, &tmp_prot);
    FlushInstructionCache(GetCurrentProcess(), target, 7);

    g_sub_active = 1;
    g_sub_base = base;
    sr4_log(SR4_LOG_INFO, "loc: subtitles flag setter hooked at rva 0x%x (flag 0x%x; [ui] subtitles_en forces it on)",
            SR4_LOC_RVA_SUB_SET, SR4_LOC_RVA_SUB_FLAG);
    return 1;
}

int sr4_loc_install(void) {
    unsigned char *base;
    unsigned char *target;
    unsigned char *mem;
    unsigned char *stub;
    unsigned char *tramp;
    DWORD old_prot = 0;
    intptr_t delta;
    int32_t rel;

    if (g_loc_active) return 1;
    base = (unsigned char *)GetModuleHandleW(NULL);
    if (!base) return 0;

    /* Must run before the exe's language init (statically imported DLL). */
    loc_preseed_engine_language(base);

    target = base + SR4_LOC_RVA_GET;
    if (memcmp(target, g_loc_prologue, sizeof(g_loc_prologue)) != 0) {
        sr4_log(SR4_LOG_INFO, "loc: prologue mismatch at rva 0x%x; localization hooks disabled", SR4_LOC_RVA_GET);
        return 0;
    }
    mem = loc_alloc_near(target, 4096);
    if (!mem) {
        sr4_log(SR4_LOG_INFO, "loc: no memory within rel32 range of rva 0x%x; localization hooks disabled", SR4_LOC_RVA_GET);
        return 0;
    }
    stub = mem;          /* 32 bytes */
    tramp = mem + 64;    /* 32 bytes */
    loc_emit_abs_jmp(stub, (const void *)&sr4_loc_get_hook);

    /* tramp: original 6 prologue bytes; mov rax, imm64(target+6); jmp rax */
    memcpy(tramp, g_loc_prologue, sizeof(g_loc_prologue));
    loc_emit_abs_jmp(tramp + 6, (const void *)(target + 6));

    delta = (intptr_t)stub - (intptr_t)(target + 5);
    if (delta > 0x7FFFFFFFLL || delta < -0x80000000LL) {
        sr4_log(SR4_LOG_INFO, "loc: stub out of rel32 range; localization hooks disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    rel = (int32_t)delta;
    g_loc_tramp = (Sr4LocGetFn)(void *)tramp;
    FlushInstructionCache(GetCurrentProcess(), mem, 128);

    if (!VirtualProtect(target, sizeof(g_loc_prologue), PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "loc: VirtualProtect failed (err %lu); localization hooks disabled", (unsigned long)GetLastError());
        g_loc_tramp = NULL;
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    target[0] = 0xE9;
    memcpy(target + 1, &rel, sizeof(rel));
    target[5] = 0x90;
    VirtualProtect(target, sizeof(g_loc_prologue), old_prot, &old_prot);
    FlushInstructionCache(GetCurrentProcess(), target, sizeof(g_loc_prologue));

    g_loc_active = 1;
    sr4_log(SR4_LOG_INFO,
            "loc: loc_get hook active at rva 0x%x (stub %p, tramp %p; %d Ukrainian tags, %d English subtitle entries)",
            SR4_LOC_RVA_GET, (void *)stub, (void *)tramp, g_sr4_loc_hash_count, g_sr4_sub_hash_count);
    loc_install_sub_hook(base);
    return 1;
}
