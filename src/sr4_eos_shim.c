/*
 * sr4_eos_shim.c - IAT wrappers + installation for the Steam-native EOS shim.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include "sr4_eos_imports.h"
#include "sr4_eos_handlers.h"
#include "sr4_iat.h"
#include "sr4_log.h"

/* One wrapper per import. Windows x64 has a single calling convention, so a
 * plain C function taking/returning 64-bit integers in the argument registers
 * can stand in for any EOS export. Integer-returning EOS functions only read
 * EAX at the call site; 64-bit handles/notification ids use all of RAX; void
 * functions ignore RAX. The extra arguments are harmless: the real EOS
 * functions with fewer parameters simply ignore them, and the game always
 * passes the full set its call site provides. */
static void eos_trace_line(int diag, const char *name, sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4, sr4_u64 ret) {
    /* sr4_log uses wvsprintfA: no 64-bit length modifiers, so print halves. */
    if (diag) {
        sr4_log_diag("eos %s(a1=%x:%x a2=%x:%x a3=%x:%x a4=%x:%x) -> %x:%x",
                name,
                (unsigned)(a1 >> 32), (unsigned)a1,
                (unsigned)(a2 >> 32), (unsigned)a2,
                (unsigned)(a3 >> 32), (unsigned)a3,
                (unsigned)(a4 >> 32), (unsigned)a4,
                (unsigned)(ret >> 32), (unsigned)ret);
    } else {
        sr4_log(SR4_LOG_DEBUG, "eos %s(a1=%x:%x a2=%x:%x a3=%x:%x a4=%x:%x) -> %x:%x",
                name,
                (unsigned)(a1 >> 32), (unsigned)a1,
                (unsigned)(a2 >> 32), (unsigned)a2,
                (unsigned)(a3 >> 32), (unsigned)a3,
                (unsigned)(a4 >> 32), (unsigned)a4,
                (unsigned)(ret >> 32), (unsigned)ret);
    }
}

#define SR4_SHIM_WRAP(name, kind, rva) \
    static sr4_u64 wrap_##name(sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4, \
                               sr4_u64 a5, sr4_u64 a6, sr4_u64 a7, sr4_u64 a8) { \
        sr4_u64 r = sh_##name(a1, a2, a3, a4, a5, a6, a7, a8); \
        if (sr4_log_verbose()) eos_trace_line(0, #name, a1, a2, a3, a4, r); \
        else if (sr4_log_diag_enabled()) eos_trace_line(1, #name, a1, a2, a3, a4, r); \
        return r; \
    }
SR4_EOS_IMPORT_LIST(SR4_SHIM_WRAP)
#undef SR4_SHIM_WRAP

static Sr4IatEntry g_eos_iat[] = {
#define SR4_SHIM_ENTRY(name, kind, rva) { #name, (void *)&wrap_##name, 0, 0, 0, 0 },
    SR4_EOS_IMPORT_LIST(SR4_SHIM_ENTRY)
#undef SR4_SHIM_ENTRY
};

static const unsigned int g_eos_expected_rva[] = {
#define SR4_SHIM_RVA(name, kind, rva) rva,
    SR4_EOS_IMPORT_LIST(SR4_SHIM_RVA)
#undef SR4_SHIM_RVA
};

static const char *const g_eos_names[] = {
#define SR4_SHIM_NAME(name, kind, rva) #name,
    SR4_EOS_IMPORT_LIST(SR4_SHIM_NAME)
#undef SR4_SHIM_NAME
};

static const int g_eos_count = (int)(sizeof(g_eos_iat) / sizeof(g_eos_iat[0]));
static int g_eos_hooked = 0;

void sr4_eos_trace(const char *name, sr4_u64 a1, sr4_u64 a2, sr4_u64 a3, sr4_u64 a4, sr4_u64 ret) {
    eos_trace_line(0, name, a1, a2, a3, a4, ret);
}

int sr4_eos_shim_install(void) {
    int i, n, bad_rva = 0;
    if (g_eos_hooked) return 1;
    n = sr4_iat_install(L"EOSSDK-Win64-Shipping.dll", g_eos_iat, g_eos_count);
    for (i = 0; i < g_eos_count; i++) {
        if (!g_eos_iat[i].hooked) {
            sr4_log(SR4_LOG_INFO, "eos shim: IAT slot missing for %s (expected rva 0x%x)", g_eos_names[i], g_eos_expected_rva[i]);
            continue;
        }
        if (g_eos_iat[i].iat_rva != g_eos_expected_rva[i]) {
            sr4_log(SR4_LOG_INFO, "eos shim: IAT rva mismatch for %s: found 0x%x expected 0x%x",
                    g_eos_names[i], g_eos_iat[i].iat_rva, g_eos_expected_rva[i]);
            bad_rva++;
        }
        if (!g_eos_iat[i].orig) {
            sr4_log(SR4_LOG_INFO, "eos shim: empty original target for %s", g_eos_names[i]);
        }
    }
    if (n != g_eos_count || bad_rva != 0) {
        sr4_log(SR4_LOG_INFO, "eos shim: FATAL incomplete IAT hook (%d/%d slots, %d rva mismatches) - rolling back",
                n, g_eos_count, bad_rva);
        sr4_iat_uninstall(g_eos_iat, g_eos_count);
        return 0;
    }
    g_eos_hooked = 1;
    sr4_log(SR4_LOG_INFO, "eos shim: installed %d/%d EOS IAT hooks", n, g_eos_count);
    return 1;
}

void sr4_eos_shim_uninstall(void) {
    if (!g_eos_hooked) return;
    sr4_iat_uninstall(g_eos_iat, g_eos_count);
    g_eos_hooked = 0;
}

int sr4_eos_shim_hooked_count(void) {
    return g_eos_hooked ? g_eos_count : 0;
}
