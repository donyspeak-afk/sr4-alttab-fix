/*
 * sr4_display_fix.c - Saints Row IV (Steam, Re-Elected / sr_hv.exe) Alt+Tab fix.
 *
 * Installed as <game>\dinput8.dll (sr_hv.exe imports DINPUT8.dll!DirectInput8Create,
 * so Windows loads this proxy automatically when the game starts; the export is
 * forwarded to the system dinput8.dll). The game EXE and display.ini are not modified.
 *
 * What it does (in memory, before the game's own code runs):
 *   1. Sets per-monitor-v2 DPI awareness (fallback: SetProcessDPIAware) so the
 *      window/mouse coordinates are native pixels on scaled displays.
 *   2. Patches the D3D11 renderer so "Fullscreen = true" becomes a borderless
 *      windowed fullscreen instead of DXGI exclusive fullscreen:
 *        - removes the two SetFullscreenState(TRUE, output) calls (initial swapchain
 *          creation and runtime display-mode switch / device reset) so the swapchain
 *          stays in windowed mode and never creates D3DProxyWindow / switches modes;
 *        - clears WS_EX_TOPMOST in the fullscreen window paths (window creation and
 *          windowed/fullscreen apply) so Alt+Tab can bring other windows above the game.
 *   The game still creates its 0,0..WxH borderless window for Fullscreen = true and
 *   the in-game Fullscreen / Alt+Enter toggle keeps working (borderless fullscreen
 *   <-> normal windowed); the exclusive-mode flicker on Alt+Tab is gone.
 *
 * Every patch is located by a unique byte signature (not hardcoded RVAs) and the
 * original bytes are verified before writing. Results go to <game>\sr4_display_fix.log.
 */

#define WIN32_LEAN_AND_MEAN
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <dxgi.h>
#include <stdarg.h>
#include <stddef.h>
#include "sr4_log.h"
#include "sr4_config.h"
#include "sr4_online.h"
#include "sr4_extra_patches.h"
#include "sr4_boot_skip.h"
#include "sr4_eos_shim.h"
#include "sr4_ui.h"
#include "sr4_loc.h"
#include "sr4_hooks.h"

#define SR4FIX_VERSION "1.3.0"

/* Supported game build lock. The loader is allowed to patch memory / run the
   hotplug thread only when the main EXE matches this exact build. On any other
   (e.g. Steam-updated) sr_hv.exe it logs the actual SHA-256 and disables itself,
   so the game runs unmodified instead of risking patches at shifted offsets. */
#define SR4_SUPPORTED_SHA256 "3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b"
#define SR4_BUILD_LABEL "Saints Row IV Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1 (28,780,032 B, PE 2023-04-03)"
#define MAX_LOG 4096

typedef BOOL (WINAPI *SetProcessDpiAwarenessContext_t)(HANDLE);
typedef BOOL (WINAPI *SetProcessDPIAware_t)(void);

typedef HRESULT (WINAPI *DirectInput8Create_t)(HINSTANCE hinst, DWORD dwVersion,
                                               const void *riidltf, void **ppvOut,
                                               void *punkOuter);

static DirectInput8Create_t g_real_di8create = NULL;
static volatile LONG g_di8_state = 0;
static unsigned char *g_base = NULL;
static int g_build_ok = 0;
static int g_patches_ok = 0;

static char g_log[MAX_LOG];
static DWORD g_log_len = 0;

static void log_append(const char *fmt, ...) {
    char tmp[1024];
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = wvsprintfA(tmp, fmt, ap);
    va_end(ap);
    if (n < 0) n = 0;
    if ((DWORD)n > sizeof(tmp) - 1) n = (int)(sizeof(tmp) - 1);
    if (g_log_len + (DWORD)n + 2 >= sizeof(g_log)) {
        DWORD half = g_log_len / 2;
        MoveMemory(g_log, g_log + half, g_log_len - half);
        g_log_len -= half;
    }
    CopyMemory(g_log + g_log_len, tmp, (size_t)n);
    g_log_len += (DWORD)n;
    if (g_log_len + 1 < sizeof(g_log)) {
        g_log[g_log_len++] = '\r';
        g_log[g_log_len++] = '\n';
        g_log[g_log_len] = 0;
    }
}

static void log_flush(void) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 40];
    DWORD n;
    HANDLE h;
    DWORD written = 0;
    n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    if (n == 0) return;
    exe[n] = 0;
    wsprintfW(path, L"%s%s", exe, L"sr4_display_fix.log");
    h = CreateFileW(path, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                    OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    SetFilePointer(h, 0, NULL, FILE_END);
    WriteFile(h, g_log, g_log_len, &written, NULL);
    CloseHandle(h);
    g_log_len = 0;
    g_log[0] = 0;
}

static void init_dpi_awareness(void) {
    HMODULE user32 = GetModuleHandleW(L"user32.dll");
    int pmv2_ok = 0, fallback_ok = 0;
    if (user32) {
        SetProcessDpiAwarenessContext_t pmv2 =
            (SetProcessDpiAwarenessContext_t)GetProcAddress(user32, "SetProcessDpiAwarenessContext");
        if (pmv2) {
            if (pmv2((HANDLE)(LONG_PTR)-4)) pmv2_ok = 1;
        }
        if (!pmv2_ok) {
            SetProcessDPIAware_t fb = (SetProcessDPIAware_t)GetProcAddress(user32, "SetProcessDPIAware");
            if (fb && fb()) fallback_ok = 1;
        }
    }
    log_append("dpi: pmv2_call=%d fallback_call=%d", pmv2_ok, fallback_ok);
}

/* ---------- SHA-256 (self-contained, used for the build lock) ---------- */

typedef struct {
    unsigned int state[8];
    unsigned long long bitlen;
    unsigned char data[64];
    unsigned int datalen;
} Sha256Ctx;

static const unsigned int g_sha_k[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
};

static unsigned int sha_rotr(unsigned int x, unsigned int n) { return (x >> n) | (x << (32 - n)); }

static void sha256_transform(Sha256Ctx *ctx, const unsigned char data[64]) {
    unsigned int m[64], a, b, c, d, e, f, g, h, t1, t2, s0, s1, ch, maj, S0, S1;
    int i;
    for (i = 0; i < 16; i++) {
        m[i] = ((unsigned int)data[i * 4] << 24) | ((unsigned int)data[i * 4 + 1] << 16) |
               ((unsigned int)data[i * 4 + 2] << 8) | (unsigned int)data[i * 4 + 3];
    }
    for (i = 16; i < 64; i++) {
        s0 = sha_rotr(m[i - 15], 7) ^ sha_rotr(m[i - 15], 18) ^ (m[i - 15] >> 3);
        s1 = sha_rotr(m[i - 2], 17) ^ sha_rotr(m[i - 2], 19) ^ (m[i - 2] >> 10);
        m[i] = m[i - 16] + s0 + m[i - 7] + s1;
    }
    a = ctx->state[0]; b = ctx->state[1]; c = ctx->state[2]; d = ctx->state[3];
    e = ctx->state[4]; f = ctx->state[5]; g = ctx->state[6]; h = ctx->state[7];
    for (i = 0; i < 64; i++) {
        S1 = sha_rotr(e, 6) ^ sha_rotr(e, 11) ^ sha_rotr(e, 25);
        ch = (e & f) ^ ((~e) & g);
        S0 = sha_rotr(a, 2) ^ sha_rotr(a, 13) ^ sha_rotr(a, 22);
        maj = (a & b) ^ (a & c) ^ (b & c);
        t1 = h + S1 + ch + g_sha_k[i] + m[i];
        t2 = S0 + maj;
        h = g; g = f; f = e; e = d + t1; d = c; c = b; b = a; a = t1 + t2;
    }
    ctx->state[0] += a; ctx->state[1] += b; ctx->state[2] += c; ctx->state[3] += d;
    ctx->state[4] += e; ctx->state[5] += f; ctx->state[6] += g; ctx->state[7] += h;
}

static void sha256_init(Sha256Ctx *ctx) {
    ctx->datalen = 0;
    ctx->bitlen = 0;
    ctx->state[0] = 0x6a09e667; ctx->state[1] = 0xbb67ae85; ctx->state[2] = 0x3c6ef372; ctx->state[3] = 0xa54ff53a;
    ctx->state[4] = 0x510e527f; ctx->state[5] = 0x9b05688c; ctx->state[6] = 0x1f83d9ab; ctx->state[7] = 0x5be0cd19;
}

static void sha256_update(Sha256Ctx *ctx, const unsigned char *data, size_t len) {
    size_t i;
    for (i = 0; i < len; i++) {
        ctx->data[ctx->datalen++] = data[i];
        if (ctx->datalen == 64) {
            sha256_transform(ctx, ctx->data);
            ctx->bitlen += 512;
            ctx->datalen = 0;
        }
    }
}

static void sha256_final(Sha256Ctx *ctx, unsigned char hash[32]) {
    unsigned int i = ctx->datalen;
    if (ctx->datalen < 56) {
        ctx->data[i++] = 0x80;
        while (i < 56) ctx->data[i++] = 0;
    } else {
        ctx->data[i++] = 0x80;
        while (i < 64) ctx->data[i++] = 0;
        sha256_transform(ctx, ctx->data);
        ZeroMemory(ctx->data, 56);
    }
    ctx->bitlen += (unsigned long long)ctx->datalen * 8;
    for (i = 0; i < 8; i++) ctx->data[63 - i] = (unsigned char)(ctx->bitlen >> (i * 8));
    sha256_transform(ctx, ctx->data);
    for (i = 0; i < 8; i++) {
        hash[i * 4] = (unsigned char)((ctx->state[i] >> 24) & 0xff);
        hash[i * 4 + 1] = (unsigned char)((ctx->state[i] >> 16) & 0xff);
        hash[i * 4 + 2] = (unsigned char)((ctx->state[i] >> 8) & 0xff);
        hash[i * 4 + 3] = (unsigned char)(ctx->state[i] & 0xff);
    }
}

static int sr4_sha256_file(const wchar_t *path, char out_hex[65], unsigned long *out_size) {
    HANDLE h;
    unsigned char *buf;
    Sha256Ctx ctx;
    unsigned char dig[32];
    LARGE_INTEGER li;
    size_t i;
    static const char hexd[] = "0123456789abcdef";
    h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL,
                    OPEN_EXISTING, FILE_FLAG_SEQUENTIAL_SCAN, NULL);
    if (h == INVALID_HANDLE_VALUE) return 0;
    if (out_size) {
        if (GetFileSizeEx(h, &li)) *out_size = (unsigned long)li.QuadPart;
        else *out_size = 0;
    }
    buf = (unsigned char *)HeapAlloc(GetProcessHeap(), 0, 65536);
    if (!buf) { CloseHandle(h); return 0; }
    sha256_init(&ctx);
    for (;;) {
        DWORD got = 0;
        if (!ReadFile(h, buf, 65536, &got, NULL)) { HeapFree(GetProcessHeap(), 0, buf); CloseHandle(h); return 0; }
        if (got == 0) break;
        sha256_update(&ctx, buf, (size_t)got);
    }
    HeapFree(GetProcessHeap(), 0, buf);
    CloseHandle(h);
    sha256_final(&ctx, dig);
    for (i = 0; i < 32; i++) {
        out_hex[i * 2] = hexd[dig[i] >> 4];
        out_hex[i * 2 + 1] = hexd[dig[i] & 15];
    }
    out_hex[64] = 0;
    return 1;
}

/* ---------- in-memory patch engine ---------- */

typedef struct {
    const char *name;
    const unsigned char *pattern;
    size_t pattern_len;
    size_t patch_offset;
    const unsigned char *expected;   /* original bytes at patch_offset inside pattern */
    const unsigned char *replacement;
    size_t patch_len;
} Patch;

static const unsigned char P_SETFS_INIT[] = {
    0x8b, 0xd3, 0x48, 0x8b, 0x01, 0xff, 0x50, 0x50, 0x48, 0x8b, 0x8d, 0x10, 0x01, 0x00, 0x00,
    0x48, 0x8b, 0x01, 0xff, 0x50, 0x10
};
static const unsigned char P_SETFS_RECREATE[] = {
    0x48, 0x8b, 0x8f, 0x18, 0x01, 0x00, 0x00, 0xba, 0x01, 0x00, 0x00, 0x00, 0x4c, 0x8b, 0x44,
    0x24, 0x30, 0x48, 0x8b, 0x01, 0xff, 0x50, 0x50
};
static const unsigned char P_CW_EXSTYLE_INIT[] = {
    0x8b, 0x7d, 0xb4, 0x41, 0xbd, 0x08, 0x00, 0x00, 0x00, 0xe9
};
static const unsigned char P_CW_EXSTYLE_TOPMOST[] = {
    0xba, 0xec, 0xff, 0xff, 0xff, 0x83, 0xc8, 0x08, 0x44, 0x8b, 0xc0
};
static const unsigned char P_CW_SETWINDOWPOS_TOP[] = {
    0x89, 0x44, 0x24, 0x20, 0x48, 0x8d, 0x50, 0xff, 0xff, 0x15
};
static const unsigned char P_APPLY_EXSTYLE_TOPMOST[] = {
    0x41, 0x8d, 0x54, 0x24, 0xec, 0x49, 0x8b, 0xcd, 0x83, 0xc8, 0x08, 0x44, 0x8b, 0xc0
};
static const unsigned char P_APPLY_SETWINDOWPOS_TOP[] = {
    0xc7, 0x44, 0x24, 0x30, 0x21, 0x00, 0x00, 0x00, 0x49, 0x8d, 0x54, 0x24, 0xff, 0x44, 0x89,
    0x64, 0x24, 0x28
};
/* On WM_ACTIVATE / WM_ACTIVATEAPP deactivation while fullscreen, the game queues a
   switch to windowed mode and minimizes the window (0xa11f9c..0xa11fb3). Turn the
   "pending change?" JNE into an unconditional JMP so Alt+Tab leaves the borderless
   fullscreen window alone. */
static const unsigned char P_NO_WINDOWED_ON_DEACT[] = {
    0x75, 0x14, 0xe8, 0x07, 0xe4, 0xff, 0xff, 0x3c, 0x01, 0x75, 0x0b, 0x88, 0x05
};
/* After creating the D3D device, the game verifies IDXGISwapChain::GetFullscreenState();
   because the SetFullscreenState(TRUE) calls above are disabled it sees "not fullscreen"
   and immediately toggles Fullscreen=true back to windowed. Skip that fallback call
   (0xa128ed: call 0xa13aa0) so the startup Fullscreen=true stays borderless fullscreen. */
static const unsigned char P_NO_STARTUP_FS_FALLBACK[] = {
    0x84, 0xc0, 0x75, 0x05, 0xe8, 0xae, 0x11, 0x00, 0x00, 0x48, 0x8b, 0x5c, 0x24, 0x30
};

static const unsigned char R_NOP3[] = { 0x90, 0x90, 0x90 };
static const unsigned char R_NOP5[] = { 0x90, 0x90, 0x90, 0x90, 0x90 };
static const unsigned char R_ZERO1[] = { 0x00 };
static const unsigned char O_FF5050[] = { 0xff, 0x50, 0x50 };
static const unsigned char O_08[] = { 0x08 };
static const unsigned char O_7514[] = { 0x75, 0x14 };
static const unsigned char R_EB14[] = { 0xeb, 0x14 };
static const unsigned char O_CALL_A13AA0[] = { 0xe8, 0xae, 0x11, 0x00, 0x00 };

static const Patch g_patches[] = {
    { "dxgi SetFullscreenState(TRUE) at init", P_SETFS_INIT, sizeof(P_SETFS_INIT), 5, O_FF5050, R_NOP3, 3 },
    { "dxgi SetFullscreenState(TRUE) at mode switch", P_SETFS_RECREATE, sizeof(P_SETFS_RECREATE), 20, O_FF5050, R_NOP3, 3 },
    { "window create fullscreen exstyle init", P_CW_EXSTYLE_INIT, sizeof(P_CW_EXSTYLE_INIT), 5, O_08, R_ZERO1, 1 },
    { "window create fullscreen WS_EX_TOPMOST", P_CW_EXSTYLE_TOPMOST, sizeof(P_CW_EXSTYLE_TOPMOST), 7, O_08, R_ZERO1, 1 },
    { "window create HWND_TOPMOST -> HWND_TOP", P_CW_SETWINDOWPOS_TOP, sizeof(P_CW_SETWINDOWPOS_TOP), 7, O_FF5050, R_ZERO1, 1 },
    { "display apply WS_EX_TOPMOST", P_APPLY_EXSTYLE_TOPMOST, sizeof(P_APPLY_EXSTYLE_TOPMOST), 10, O_08, R_ZERO1, 1 },
    { "display apply HWND_TOPMOST -> HWND_TOP", P_APPLY_SETWINDOWPOS_TOP, sizeof(P_APPLY_SETWINDOWPOS_TOP), 12, O_FF5050, R_ZERO1, 1 },
    { "no fullscreen->windowed/minimize on focus loss", P_NO_WINDOWED_ON_DEACT, sizeof(P_NO_WINDOWED_ON_DEACT), 0, O_7514, R_EB14, 2 },
    { "no startup windowed fallback when swapchain stays windowed", P_NO_STARTUP_FS_FALLBACK, sizeof(P_NO_STARTUP_FS_FALLBACK), 4, O_CALL_A13AA0, R_NOP5, 5 }
};

static int mem_eq(const unsigned char *a, const unsigned char *b, size_t n) {
    size_t i;
    for (i = 0; i < n; i++) if (a[i] != b[i]) return 0;
    return 1;
}

static int apply_one(const Patch *p, unsigned char *text, size_t text_len, DWORD text_rva) {
    size_t i, hit = 0;
    int hits = 0;
    DWORD old_prot = 0;
    unsigned char *site;
    if (p->pattern_len < p->patch_offset + p->patch_len) return 0;
    for (i = 0; i + p->pattern_len <= text_len; i++) {
        if (text[i] == p->pattern[0] && mem_eq(text + i, p->pattern, p->pattern_len)) {
            hit = i;
            hits++;
            if (hits > 1) break;
        }
    }
    if (hits != 1) {
        log_append("patch '%s': FAILED (signature matches=%d)", p->name, hits);
        return 0;
    }
    site = text + hit + p->patch_offset;
    if (!mem_eq(site, p->expected, p->patch_len)) {
        log_append("patch '%s': FAILED (unexpected bytes at rva 0x%x)", p->name, (unsigned)(text_rva + hit + p->patch_offset));
        return 0;
    }
    if (!VirtualProtect(site, p->patch_len, PAGE_EXECUTE_READWRITE, &old_prot)) {
        log_append("patch '%s': FAILED (VirtualProtect error %lu)", p->name, GetLastError());
        return 0;
    }
    CopyMemory(site, p->replacement, p->patch_len);
    VirtualProtect(site, p->patch_len, old_prot, &old_prot);
    FlushInstructionCache(GetCurrentProcess(), site, p->patch_len);
    log_append("patch '%s': applied at rva 0x%x", p->name, (unsigned)(text_rva + hit + p->patch_offset));
    return 1;
}

static void apply_all_patches(void) {
    HMODULE mod = GetModuleHandleW(NULL);
    const unsigned char *base = (const unsigned char *)mod;
    const IMAGE_DOS_HEADER *dos;
    const IMAGE_NT_HEADERS64 *nt;
    const IMAGE_SECTION_HEADER *sec;
    unsigned char *text = NULL;
    size_t text_len = 0;
    DWORD text_rva = 0;
    WORD i, nsec;
    int ok = 0, total = (int)(sizeof(g_patches) / sizeof(g_patches[0]));

    log_append("SR4 Alt+Tab display fix loader %s", SR4FIX_VERSION);
    if (!base) { log_append("no main module"); return; }
    g_base = (unsigned char *)base;
    dos = (const IMAGE_DOS_HEADER *)base;
    if (dos->e_magic != IMAGE_DOS_SIGNATURE) { log_append("bad DOS header"); return; }
    nt = (const IMAGE_NT_HEADERS64 *)(base + dos->e_lfanew);
    if (nt->Signature != IMAGE_NT_SIGNATURE || nt->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) {
        log_append("unexpected PE headers (not x64 sr_hv.exe)");
        return;
    }
    {
        wchar_t exe_path[MAX_PATH];
        char hex[65];
        unsigned long fsize = 0;
        if (GetModuleFileNameW(NULL, exe_path, MAX_PATH) == 0) {
            log_append("build check: cannot get main exe path");
            return;
        }
        if (!sr4_sha256_file(exe_path, hex, &fsize)) {
            log_append("build check: cannot read/hash main exe");
            return;
        }
        if (lstrcmpiA(hex, SR4_SUPPORTED_SHA256) != 0) {
            log_append("build check: UNSUPPORTED game build, sr_hv.exe sha256=%s size=%lu", hex, fsize);
            log_append("supported build: %s", SR4_BUILD_LABEL);
            log_append("expected sr_hv.exe sha256=%s", SR4_SUPPORTED_SHA256);
            log_append("loader disabled: no patches applied, no hotplug thread; game runs unmodified");
            return;
        }
        g_build_ok = 1;
        log_append("build check: OK (%s)", SR4_BUILD_LABEL);
        log_append("sr_hv.exe sha256=%s size=%lu", hex, fsize);
    }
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
    if (!text || text_len < 0x1000) { log_append(".text section not found"); return; }
    log_append("main module base=%p imageSize=0x%x", base, (unsigned)nt->OptionalHeader.SizeOfImage);

    for (i = 0; i < (WORD)total; i++) ok += apply_one(&g_patches[i], text, text_len, text_rva);
    log_append("patches applied: %d/%d", ok, total);
    if (ok == total) g_patches_ok = 1;
    else log_append("loader: incomplete patches (%d/%d) - hotplug thread disabled", ok, total);
}

/* ---------- hot-plug monitor detection / fallback (loader 1.0.1) ----------

   SR4 enumerates DXGI outputs once in 0xE4F1A0 and never handles monitor
   hot-plug (WM_DISPLAYCHANGE is ignored). This thread polls the live DXGI
   output list. On topology change it rebuilds the game's display tables
   (globals 0x7A69764 count / 0x7A69768 table pointer / 0x7A69770 entries /
   0x7A698F0 mode descriptors) so the Display options list and mode lookup
   match reality. If the monitor currently used by the renderer disappeared
   (or shifted index), it queues a display-mode change through the game's
   own pending mechanism (globals 0x19131F0 display index, 0x19131EC mode
   index, 0x67F0A88 mode struct, 0x67F0A6D pending flag) which the frame
   loop applies via 0xA0EA70 -> 0xA0EB40 -> 0xE4E2F0 -> 0xE4E700 (borderless
   window moves to the new monitor and swapchain is recreated). display.ini
   is updated with the new DisplayIndex / resolution / refresh rate.

   Game globals (RVAs from the same sr_hv.exe build):
     0x1B6FB50  renderer/display-manager object pointer
     renderer+0xF0 display index, +0xF4 mode index, +0xF8 16-byte mode struct,
     +0xFC fullscreen byte
     0x7A69764  display count, 0x7A69768 table base pointer, 0x7A69770 entries
     (0x20 bytes each: +0 MSAA count, +8 MSAA array ptr 0x7A697F0, +0x10 mode
     count, +0x18 mode array ptr into 0x7A698F0, modes are 16 bytes
     {width,height,refresh_num,refresh_den} = DXGI_MODE_DESC first 4 dwords)
     0x19131F0  pending display index, 0x19131EC pending mode index
     0x67F0A88  pending mode struct (copy of renderer+0xF8, +4 = fullscreen)
     0x67F0A6D  pending display-change flag
*/

#define HP_MAX_DISPLAYS   4
#define HP_MAX_TOTAL_MODES 1000
#define HP_MAX_MODES_PER_DISPLAY 256

typedef struct {
    int w, h, rn, rd;
} HpMode;

typedef struct {
    int attached;
    HMONITOR mon;
    wchar_t dev[32];
    RECT rect;
    int mode_start;
    int mode_count;
    unsigned __int64 mode_hash;
} HpOutput;

typedef struct {
    int count;
    HpOutput out[HP_MAX_DISPLAYS];
    HpMode modes[HP_MAX_TOTAL_MODES];
} HpTopo;

static HpTopo g_hp_stable;
static HpTopo g_hp_cand;
static HpTopo g_hp_cur;

static unsigned __int64 hp_hash_update(unsigned __int64 h, const void *data, size_t len) {
    const unsigned char *p = (const unsigned char *)data;
    size_t i;
    for (i = 0; i < len; i++) { h ^= p[i]; h *= 1099511628211ULL; }
    return h;
}

static void hp_snapshot(HpTopo *t) {
    IDXGIFactory *fac = NULL;
    IDXGIAdapter *ad = NULL;
    UINT i;
    ZeroMemory(t, sizeof(*t));
    if (FAILED(CreateDXGIFactory(&IID_IDXGIFactory, (void **)&fac)) || !fac) return;
    if (SUCCEEDED(IDXGIFactory_EnumAdapters(fac, 0, &ad)) && ad) {
        for (i = 0; i < HP_MAX_DISPLAYS; i++) {
            IDXGIOutput *out = NULL;
            DXGI_OUTPUT_DESC desc;
            UINT nm = 0;
            DXGI_MODE_DESC *arr = NULL;
            int cnt = 0, start, room;
            unsigned __int64 h = 1469598103934665603ULL;
            if (FAILED(IDXGIAdapter_EnumOutputs(ad, i, &out)) || !out) break;
            ZeroMemory(&desc, sizeof(desc));
            if (SUCCEEDED(IDXGIOutput_GetDesc(out, &desc)) && desc.AttachedToDesktop && t->count < HP_MAX_DISPLAYS) {
                HpOutput *o = &t->out[t->count];
                o->attached = 1;
                o->mon = desc.Monitor;
                o->rect = desc.DesktopCoordinates;
                lstrcpynW(o->dev, desc.DeviceName, 32);
                if (SUCCEEDED(IDXGIOutput_GetDisplayModeList(out, DXGI_FORMAT_R8G8B8A8_UNORM, 0, &nm, NULL)) && nm > 0) {
                    arr = (DXGI_MODE_DESC *)HeapAlloc(GetProcessHeap(), 0, (SIZE_T)nm * sizeof(DXGI_MODE_DESC));
                    if (arr) {
                        UINT got = nm;
                        if (FAILED(IDXGIOutput_GetDisplayModeList(out, DXGI_FORMAT_R8G8B8A8_UNORM, 0, &nm, arr))) nm = 0;
                        if (nm > got) nm = got;
                    } else {
                        nm = 0;
                    }
                } else {
                    nm = 0;
                }
                start = t->count == 0 ? 0 : (t->out[t->count - 1].mode_start + t->out[t->count - 1].mode_count);
                room = HP_MAX_TOTAL_MODES - start;
                cnt = (int)nm;
                if (cnt > HP_MAX_MODES_PER_DISPLAY) cnt = HP_MAX_MODES_PER_DISPLAY;
                if (cnt > room) cnt = room;
                if (cnt < 0) cnt = 0;
                {
                    int j;
                    for (j = 0; j < cnt; j++) {
                        HpMode *m = &t->modes[start + j];
                        m->w = (int)arr[j].Width;
                        m->h = (int)arr[j].Height;
                        m->rn = (int)arr[j].RefreshRate.Numerator;
                        m->rd = (int)arr[j].RefreshRate.Denominator;
                        h = hp_hash_update(h, m, sizeof(*m));
                    }
                }
                o->mode_start = start;
                o->mode_count = cnt;
                o->mode_hash = h;
                t->count++;
            }
            if (arr) HeapFree(GetProcessHeap(), 0, arr);
            IDXGIOutput_Release(out);
        }
        IDXGIAdapter_Release(ad);
    }
    IDXGIFactory_Release(fac);
}

static int hp_equal(const HpTopo *a, const HpTopo *b) {
    int i;
    if (a->count != b->count) return 0;
    for (i = 0; i < a->count; i++) {
        const HpOutput *x = &a->out[i];
        const HpOutput *y = &b->out[i];
        if (x->attached != y->attached) return 0;
        if (x->rect.left != y->rect.left || x->rect.top != y->rect.top ||
            x->rect.right != y->rect.right || x->rect.bottom != y->rect.bottom) return 0;
        if (lstrcmpiW(x->dev, y->dev) != 0) return 0;
        if (x->mode_count != y->mode_count || x->mode_hash != y->mode_hash) return 0;
    }
    return 1;
}

static int hp_find_same_monitor(const HpTopo *t, const wchar_t *dev, HMONITOR mon) {
    int i;
    if (dev && dev[0]) {
        for (i = 0; i < t->count; i++) if (lstrcmpiW(t->out[i].dev, dev) == 0) return i;
    }
    if (mon) {
        for (i = 0; i < t->count; i++) if (t->out[i].mon == mon) return i;
    }
    return -1;
}

static int hp_primary_index(const HpTopo *t) {
    HMONITOR pm;
    int i;
    if (t->count <= 0) return -1;
    pm = MonitorFromPoint((POINT){0, 0}, MONITOR_DEFAULTTOPRIMARY);
    for (i = 0; i < t->count; i++) if (t->out[i].mon == pm) return i;
    for (i = 0; i < t->count; i++) if (t->out[i].rect.left == 0 && t->out[i].rect.top == 0) return i;
    return 0;
}

static int hp_find_mode(const HpTopo *t, int disp, int w, int h, double hz, double tol) {
    const HpOutput *o;
    int j, best = -1;
    double bestdiff = 1e9;
    if (disp < 0 || disp >= t->count || w <= 0 || h <= 0) return -1;
    o = &t->out[disp];
    for (j = 0; j < o->mode_count; j++) {
        const HpMode *m = &t->modes[o->mode_start + j];
        double hzv, diff;
        if (m->w != w || m->h != h || m->rd <= 0) continue;
        hzv = (double)m->rn / (double)m->rd;
        diff = hzv > hz ? hzv - hz : hz - hzv;
        if (diff <= tol && diff < bestdiff) { best = j; bestdiff = diff; }
    }
    return best;
}

static int hp_choose_mode(const HpTopo *t, int disp, const HpMode *oldm, HpMode *out) {
    int idx = -1;
    DEVMODEW dm;
    if (disp < 0 || disp >= t->count || t->out[disp].mode_count <= 0) return -1;
    if (oldm && oldm->rd > 0) {
        double hz = (double)oldm->rn / (double)oldm->rd;
        idx = hp_find_mode(t, disp, oldm->w, oldm->h, hz, 1.0);
    }
    if (idx < 0) {
        ZeroMemory(&dm, sizeof(dm));
        dm.dmSize = sizeof(dm);
        if (EnumDisplaySettingsW(t->out[disp].dev, ENUM_CURRENT_SETTINGS, &dm)) {
            idx = hp_find_mode(t, disp, (int)dm.dmPelsWidth, (int)dm.dmPelsHeight, (double)dm.dmDisplayFrequency, 1.5);
        }
    }
    if (idx < 0) idx = hp_find_mode(t, disp, 1920, 1080, 60.0, 1.5);
    if (idx < 0) idx = 0;
    if (out) *out = t->modes[t->out[disp].mode_start + idx];
    return idx;
}

static int hp_read_game_mode(int disp, int mode, HpMode *out) {
    unsigned char *tbl;
    unsigned char *e, *mp, *md;
    unsigned int mc;
    if (!g_base || disp < 0 || mode < 0) return 0;
    if ((unsigned int)disp >= *(volatile unsigned int *)(g_base + 0x7a69764)) return 0;
    tbl = *(unsigned char * volatile *)(g_base + 0x7a69768);
    if (!tbl) return 0;
    e = tbl + disp * 0x20;
    mc = *(unsigned int *)(e + 0x10);
    if ((unsigned int)mode >= mc) return 0;
    mp = *(unsigned char **)(e + 0x18);
    if (!mp) return 0;
    md = mp + mode * 16;
    out->w = *(int *)(md + 0);
    out->h = *(int *)(md + 4);
    out->rn = *(int *)(md + 8);
    out->rd = *(int *)(md + 12);
    return (out->w > 0 && out->h > 0 && out->rd > 0);
}

static void hp_write_table(const HpTopo *t) {
    unsigned char *base = g_base;
    unsigned char *entries = base + 0x7a69770;
    unsigned char *msaa = base + 0x7a697f0;
    unsigned char *modes = base + 0x7a698f0;
    int i, total = 0;
    if (!base) return;
    for (i = 0; i < HP_MAX_DISPLAYS; i++) {
        unsigned char *e = entries + i * 0x20;
        if (i < t->count) {
            const HpOutput *o = &t->out[i];
            int j, start = total, cnt = 0;
            for (j = 0; j < o->mode_count && total < HP_MAX_TOTAL_MODES; j++, total++, cnt++) {
                const HpMode *m = &t->modes[o->mode_start + j];
                unsigned char *dst = modes + total * 16;
                *(int *)(dst + 0) = m->w;
                *(int *)(dst + 4) = m->h;
                *(int *)(dst + 8) = m->rn;
                *(int *)(dst + 12) = m->rd;
            }
            *(unsigned int *)(e + 0x00) = 4;
            *(unsigned int *)(e + 0x04) = 0;
            *(unsigned __int64 *)(e + 0x08) = (unsigned __int64)(ULONG_PTR)msaa;
            *(unsigned int *)(e + 0x10) = (unsigned int)cnt;
            *(unsigned __int64 *)(e + 0x18) = (unsigned __int64)(ULONG_PTR)(modes + start * 16);
        } else {
            ZeroMemory(e, 0x20);
        }
    }
    *(unsigned char * volatile *)(base + 0x7a69768) = entries;
    MemoryBarrier();
    *(volatile unsigned int *)(base + 0x7a69764) = (unsigned int)t->count;
}

static void hp_trigger_switch(int disp, int mode, int fs) {
    unsigned char *base = g_base;
    unsigned char *rend;
    unsigned char ms[16];
    if (!base) return;
    rend = *(unsigned char * volatile *)(base + 0x1b6fb50);
    if (!rend) return;
    CopyMemory(ms, rend + 0xf8, 16);
    ms[4] = fs ? 1 : 0;
    CopyMemory(base + 0x67f0a88, ms, 16);
    *(volatile int *)(base + 0x19131f0) = disp;
    *(volatile int *)(base + 0x19131ec) = mode;
    *(volatile unsigned char *)(base + 0x67f0a6e) = 0;
    MemoryBarrier();
    *(volatile unsigned char *)(base + 0x67f0a6d) = 1;
}

static int hp_line_is_key(const char *s, const char *end, const char *key) {
    const char *p = s;
    for (; *key; key++, p++) {
        char a, b;
        if (p >= end) return 0;
        a = *p; b = *key;
        if (a >= 'A' && a <= 'Z') a = (char)(a - 'A' + 'a');
        if (b >= 'A' && b <= 'Z') b = (char)(b - 'A' + 'a');
        if (a != b) return 0;
    }
    if (p < end && *p != ' ' && *p != '\t' && *p != '=') return 0;
    return 1;
}

static void hp_update_ini(int disp, int width, int height, int refresh) {
    wchar_t exe[MAX_PATH];
    wchar_t path[MAX_PATH + 40];
    DWORD n, size = 0, got = 0, wrote = 0;
    HANDLE h;
    char *buf, *out, *q;
    const char *p;
    if (!g_base) return;
    n = GetModuleFileNameW(NULL, exe, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return;
    while (n > 0 && exe[n - 1] != L'\\' && exe[n - 1] != L'/') n--;
    if (n == 0) return;
    exe[n] = 0;
    wsprintfW(path, L"%s%s", exe, L"display.ini");
    h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    size = GetFileSize(h, NULL);
    if (size == 0 || size > 65536) { CloseHandle(h); return; }
    buf = (char *)HeapAlloc(GetProcessHeap(), 0, size + 1);
    out = (char *)HeapAlloc(GetProcessHeap(), 0, size + 4096);
    if (!buf || !out) {
        if (buf) HeapFree(GetProcessHeap(), 0, buf);
        if (out) HeapFree(GetProcessHeap(), 0, out);
        CloseHandle(h);
        return;
    }
    if (!ReadFile(h, buf, size, &got, NULL)) got = 0;
    CloseHandle(h);
    buf[got] = 0;
    p = buf;
    q = out;
    while (*p) {
        const char *line = p, *end, *eol, *s;
        while (*p && *p != '\n' && *p != '\r') p++;
        end = p;
        eol = p;
        while (*p == '\r' || *p == '\n') p++;
        s = line;
        while (s < end && (*s == ' ' || *s == '\t')) s++;
        if (hp_line_is_key(s, end, "DisplayIndex")) {
            q += wsprintfA(q, "DisplayIndex = %d", disp);
        } else if (hp_line_is_key(s, end, "ResolutionWidth")) {
            q += wsprintfA(q, "ResolutionWidth = %d", width);
        } else if (hp_line_is_key(s, end, "ResolutionHeight")) {
            q += wsprintfA(q, "ResolutionHeight = %d", height);
        } else if (hp_line_is_key(s, end, "RefreshRate")) {
            q += wsprintfA(q, "RefreshRate = %d", refresh);
        } else {
            CopyMemory(q, line, (size_t)(end - line));
            q += end - line;
        }
        if (p > eol) {
            CopyMemory(q, eol, (size_t)(p - eol));
            q += p - eol;
        }
    }
    *q = 0;
    h = CreateFileW(path, GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        WriteFile(h, out, (DWORD)(q - out), &wrote, NULL);
        CloseHandle(h);
    }
    HeapFree(GetProcessHeap(), 0, buf);
    HeapFree(GetProcessHeap(), 0, out);
}

static void hp_apply_change(const HpTopo *nt) {
    unsigned char *base = g_base;
    unsigned char *rend;
    int old_disp, old_mode, fs;
    int new_disp, same_monitor, new_mode, need_apply = 0;
    wchar_t old_dev[32];
    HMONITOR old_mon = NULL;
    HpMode old_desc, new_desc;
    double old_hz, cur_hz;

    if (!base || nt->count <= 0) return;
    rend = *(unsigned char * volatile *)(base + 0x1b6fb50);
    if (!rend) return;
    old_disp = *(volatile int *)(rend + 0xf0);
    old_mode = *(volatile int *)(rend + 0xf4);
    fs = *(rend + 0xfc) ? 1 : 0;

    old_dev[0] = 0;
    if (old_disp >= 0 && old_disp < g_hp_stable.count) {
        lstrcpynW(old_dev, g_hp_stable.out[old_disp].dev, 32);
        old_mon = g_hp_stable.out[old_disp].mon;
    }
    if (!hp_read_game_mode(old_disp, old_mode, &old_desc)) {
        old_desc.w = 1920; old_desc.h = 1080; old_desc.rn = 60; old_desc.rd = 1;
    }

    new_disp = hp_find_same_monitor(nt, old_dev, old_mon);
    same_monitor = (new_disp >= 0);
    if (!same_monitor) new_disp = hp_primary_index(nt);
    if (new_disp < 0) new_disp = 0;
    if (new_disp >= nt->count) return;

    new_mode = hp_choose_mode(nt, new_disp, &old_desc, &new_desc);
    if (new_mode < 0) return;

    hp_write_table(nt);

    if (!same_monitor || new_disp != old_disp) {
        need_apply = 1;
    } else {
        /* same display entry: apply only if the selected mode descriptor changed */
        if (old_mode < 0 || old_mode >= nt->out[new_disp].mode_count) {
            need_apply = 1;
        } else {
            const HpMode *cm = &nt->modes[nt->out[new_disp].mode_start + old_mode];
            old_hz = old_desc.rd > 0 ? (double)old_desc.rn / (double)old_desc.rd : 0.0;
            cur_hz = cm->rd > 0 ? (double)cm->rn / (double)cm->rd : 0.0;
            if (cm->w != old_desc.w || cm->h != old_desc.h ||
                (cur_hz > old_hz ? cur_hz - old_hz : old_hz - cur_hz) > 0.5) {
                need_apply = 1;
            }
        }
    }

    if (need_apply) {
        int hz_int = new_desc.rd > 0 ? (int)((double)new_desc.rn / (double)new_desc.rd + 0.5) : 60;
        hp_trigger_switch(new_disp, new_mode, fs);
        hp_update_ini(new_disp, new_desc.w, new_desc.h, hz_int);
        log_append("hotplug: displays=%d, active display %d -> %d, mode=%d (%dx%d@%dHz) fullscreen=%d%s",
                   nt->count, old_disp, new_disp, new_mode, new_desc.w, new_desc.h, hz_int, fs,
                   same_monitor ? "" : " (previous monitor gone, switched to primary)");
    } else {
        log_append("hotplug: displays=%d, display list refreshed (active display %d kept)", nt->count, old_disp);
    }
    log_flush();
}

/* Keep the borderless fullscreen window at the origin of the monitor selected
   in the renderer (+0x110 HMONITOR). Without DXGI SetFullscreenState the engine
   creates the window on the primary monitor even when DisplayIndex points to
   another output; this moves it to the right monitor (and also corrects the
   position after a hot-plug display-mode apply). Runs on every poll; it only
   calls SetWindowPos when the position is actually wrong. */
static void hp_place_window(const HpTopo *t) {
    unsigned char *base = g_base;
    unsigned char *rend;
    HWND hwnd;
    int fs, disp;
    RECT r;
    LONG left, top;
    if (!base || !t) return;
    rend = *(unsigned char * volatile *)(base + 0x1b6fb50);
    if (!rend) return;
    fs = *(rend + 0xfc) ? 1 : 0;
    if (!fs) return; /* normal windowed mode keeps its own position */
    disp = *(volatile int *)(rend + 0xf0);
    if (disp < 0 || disp >= t->count) return;
    left = t->out[disp].rect.left;
    top = t->out[disp].rect.top;
    hwnd = FindWindowW(L"SRE4", NULL);
    if (!hwnd) return;
    if (!GetWindowRect(hwnd, &r)) return;
    if (r.left != left || r.top != top) {
        SetWindowPos(hwnd, NULL, left, top, 0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
        log_append("hotplug: fullscreen window moved to display %d monitor at (%ld,%ld)",
                   disp, left, top);
        log_flush();
    }
}

static DWORD WINAPI hotplug_thread(LPVOID param) {
    int i, cand_count = 0;
    (void)param;
    Sleep(1500);
    for (i = 0; i < 300; i++) {
        if (g_base) {
            void *rend = *(void * volatile *)(g_base + 0x1b6fb50);
            unsigned int dc = *(volatile unsigned int *)(g_base + 0x7a69764);
            if (rend && dc > 0 && FindWindowW(L"SRE4", NULL)) break;
        }
        Sleep(200);
    }
    Sleep(1500);
    hp_snapshot(&g_hp_stable);
    hp_place_window(&g_hp_stable);
    for (;;) {
        Sleep(350);
        if (!g_base) continue;
        if (!*(void * volatile *)(g_base + 0x1b6fb50)) continue;
        hp_snapshot(&g_hp_cur);
        if (g_hp_cur.count > 0) hp_place_window(&g_hp_cur);
        if (g_hp_cur.count <= 0) { cand_count = 0; continue; }
        if (hp_equal(&g_hp_cur, &g_hp_stable)) { cand_count = 0; continue; }
        if (cand_count > 0 && hp_equal(&g_hp_cur, &g_hp_cand)) {
            cand_count++;
        } else {
            g_hp_cand = g_hp_cur;
            cand_count = 1;
        }
        if (cand_count >= 2) {
            hp_apply_change(&g_hp_cand);
            g_hp_stable = g_hp_cand;
            cand_count = 0;
            Sleep(800);
        }
    }
}

/* ---------- startup display.ini resolution validation (fullscreen) ----------

   0x9A5EC0 is the game's display.ini reader, called once from startup
   0x235682 with rcx = options struct (stack, rbp+0xc0 in startup):
     +0x00 DisplayIndex (int)     +0x04 ResolutionWidth (int)
     +0x08 ResolutionHeight (int) +0x0c RefreshRate (int)
     +0x10 Fullscreen (byte)      +0x14 VerifyResolution (int)
     ... more display/audio/game options read by the same function.
   The 17-byte prologue has no RIP-relative operand, so a 14-byte inline
   detour is safe. After the original reader returns, a fullscreen config
   is checked against the live DXGI output/mode list and repaired in memory
   only (display.ini on disk is never modified). Windowed configs are left
   exactly as written. */

#define DISP_READER_RVA 0x9A5EC0u
static const unsigned char g_disp_reader_head[17] = {
    0x4C, 0x8B, 0xDC, 0x55, 0x57, 0x48, 0x8D, 0x6C, 0x24, 0x88, 0x48, 0x81, 0xEC, 0x78, 0x01, 0x00, 0x00
};
typedef unsigned __int64 (*DispReaderFn)(void *opts);
static DispReaderFn g_disp_reader_orig = NULL;
static int g_disp_reader_hooked = 0;

static int disp_round_hz(const HpMode *m) {
    if (!m || m->rd <= 0) return 60;
    return (int)((double)m->rn / (double)m->rd + 0.5);
}

/* Fullscreen display.ini validation: fix an out-of-range DisplayIndex and a
   width/height/refresh combination that the selected output does not offer.
   Preference for a replacement mode: current desktop (native) mode, then
   1920x1080@60, then the first listed mode. */
static void disp_validate_fullscreen(void *opts_ptr) {
    unsigned char *opts = (unsigned char *)opts_ptr;
    int old_disp, old_w, old_h, old_hz;
    int new_disp, new_w, new_h, new_hz, fixed = 0;
    unsigned char fs;
    HpTopo topo;
    HpMode oldm, chosen;
    if (!opts) return;
    fs = opts[0x10];
    if (!fs) return; /* windowed: arbitrary resolutions stay as written */
    old_disp = *(int *)(opts + 0x00);
    old_w = *(int *)(opts + 0x04);
    old_h = *(int *)(opts + 0x08);
    old_hz = *(int *)(opts + 0x0c);
    hp_snapshot(&topo);
    if (topo.count <= 0) {
        log_append("display: startup fullscreen check: no DXGI outputs enumerated; display.ini values kept (%dx%d@%dHz display=%d)",
                   old_w, old_h, old_hz, old_disp);
        log_flush();
        return;
    }
    new_disp = old_disp;
    if (new_disp < 0 || new_disp >= topo.count) {
        new_disp = hp_primary_index(&topo);
        if (new_disp < 0) new_disp = 0;
        fixed = 1;
    }
    new_w = old_w; new_h = old_h; new_hz = old_hz;
    if (old_w > 0 && old_h > 0) {
        if (old_hz > 0) {
            if (hp_find_mode(&topo, new_disp, old_w, old_h, (double)old_hz, 1.5) >= 0) {
                /* requested mode is offered by the selected output */
            } else {
                fixed = 1;
            }
        } else {
            /* RefreshRate omitted/zero: accept the size if the output has it,
               canonicalise the refresh rate to a real listed value. */
            int j, best = -1, bestdiff = 1000000;
            const HpOutput *o = &topo.out[new_disp];
            for (j = 0; j < o->mode_count; j++) {
                const HpMode *m = &topo.modes[o->mode_start + j];
                int d;
                if (m->w != old_w || m->h != old_h || m->rd <= 0) continue;
                d = disp_round_hz(m) - 60;
                if (d < 0) d = -d;
                if (d < bestdiff) { best = j; bestdiff = d; }
            }
            if (best >= 0) {
                new_hz = disp_round_hz(&topo.modes[topo.out[new_disp].mode_start + best]);
                fixed = 1;
            } else {
                fixed = 1;
            }
        }
    } else {
        fixed = 1;
    }
    if (fixed) {
        oldm.w = old_w; oldm.h = old_h;
        oldm.rn = old_hz > 0 ? old_hz : 0;
        oldm.rd = old_hz > 0 ? 1 : 0;
        if (old_hz <= 0 && old_w > 0 && old_h > 0) {
            /* size existed: keep it and use the canonicalised refresh chosen above */
            oldm.rn = new_hz; oldm.rd = 1;
        }
        if (hp_choose_mode(&topo, new_disp, &oldm, &chosen) < 0) {
            log_append("display: startup fullscreen check: could not choose a replacement mode (display=%d); values kept", new_disp);
            log_flush();
            return;
        }
        /* If the requested size was valid but only the refresh was missing,
           hp_choose_mode finds it through oldm; otherwise it falls back to the
           desktop/native mode, then 1920x1080@60, then the first mode. */
        new_w = chosen.w; new_h = chosen.h; new_hz = disp_round_hz(&chosen);
        *(int *)(opts + 0x00) = new_disp;
        *(int *)(opts + 0x04) = new_w;
        *(int *)(opts + 0x08) = new_h;
        *(int *)(opts + 0x0c) = new_hz;
        log_append("display: startup fullscreen config fixed in memory: %dx%d@%dHz display=%d -> %dx%d@%dHz display=%d (displays=%d; display.ini untouched)",
                   old_w, old_h, old_hz, old_disp, new_w, new_h, new_hz, new_disp, topo.count);
        sr4_log(SR4_LOG_INFO, "display: startup fullscreen config fixed in memory: %dx%d@%dHz display=%d -> %dx%d@%dHz display=%d (displays=%d; display.ini untouched)",
                old_w, old_h, old_hz, old_disp, new_w, new_h, new_hz, new_disp, topo.count);
        log_flush();
    } else {
        log_append("display: startup fullscreen config valid: %dx%d@%dHz display=%d (displays=%d)",
                   old_w, old_h, old_hz, old_disp, topo.count);
        log_flush();
    }
}

static unsigned __int64 disp_reader_hook(void *opts) {
    unsigned __int64 ret = 0;
    if (!g_disp_reader_orig) return 0;
    ret = g_disp_reader_orig(opts);
    __try {
        disp_validate_fullscreen(opts);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        log_append("display: startup fullscreen check raised an exception; display.ini values kept");
        log_flush();
    }
    return ret;
}

static void display_startup_hook_install(void) {
    unsigned char *target;
    unsigned char orig[17];
    void *tramp = NULL;
    if (!g_base || g_disp_reader_hooked) return;
    target = g_base + DISP_READER_RVA;
    if (!mem_eq(target, g_disp_reader_head, sizeof(g_disp_reader_head))) {
        log_append("display: startup reader hook skipped (unexpected prologue bytes at rva 0x9a5ec0)");
        sr4_log(SR4_LOG_INFO, "display: startup reader hook skipped (unexpected prologue bytes at rva 0x9a5ec0)");
        log_flush();
        return;
    }
    if (!sr4_hook_install(target, (void *)disp_reader_hook, (int)sizeof(g_disp_reader_head), orig, &tramp) || !tramp) {
        log_append("display: startup reader hook install FAILED at rva 0x9a5ec0");
        sr4_log(SR4_LOG_INFO, "display: startup reader hook install FAILED at rva 0x9a5ec0");
        log_flush();
        return;
    }
    g_disp_reader_orig = (DispReaderFn)tramp;
    g_disp_reader_hooked = 1;
    log_append("display: startup reader hook installed at rva 0x9a5ec0 (fullscreen resolution validation, memory-only)");
    sr4_log(SR4_LOG_INFO, "display: startup reader hook installed at rva 0x9a5ec0 (fullscreen resolution validation, memory-only)");
    log_flush();
}

/* ---------- live online mode switch (r136) ----------

   Switching [online] mode mid-session uses the game's own paired online
   lifecycle: 0x5384D0 (shutdown) then 0x538430(base+0x1CD64B0) (initialize).
   0x538430 is called only from startup 0x235DA3 and 0x5384D0 only from
   shutdown 0x2403E4, and startup-only packet handler registration
   (0x53D7D0/0x5374E0/0x5B6B20) is left intact by the native shutdown, so
   re-running the pair re-creates EOS/Steam + the online network state without
   restarting the process. The engine's fixed 0x19000-byte linear pool at
   0x1CD64B0 is consumed by the network init 0xC05A70 (0x18a8c connection
   table) and the native shutdown 0xC05510 does not reset it, so the pool
   position is reset through its own native method 0xC2CDF0(pool, 0) between
   shutdown and reinit. Residual EOS/login flags left stale by 0x99C890
   are cleared in memory before reinit; the EOS IAT shim is swapped to match
   the target backend, and the Lua/UI backend cache is refreshed. display.ini
   and sr4fix.ini are only written through the normal config save path. */

#define ONLINE_SHUTDOWN_RVA 0x5384D0u
#define ONLINE_INIT_RVA     0x538430u
#define ONLINE_POOL_RVA     0x1CD64B0u
#define ONLINE_POOL_RESET_RVA 0xC2CDF0u
#define ONLINE_GUARD_RVA    0x63CBCC6u

static const unsigned char k_online_shutdown_head[14] = {
    0x48, 0x83, 0xEC, 0x28, 0x80, 0x3D, 0xEB, 0x37, 0xE9, 0x05, 0x00, 0x74, 0x16, 0xE8
};
static const unsigned char k_online_init_head[14] = {
    0x40, 0x53, 0x48, 0x83, 0xEC, 0x20, 0x80, 0x3D, 0x89, 0x38, 0xE9, 0x05, 0x00, 0x48
};

typedef void (*OnlineShutdownFn)(void);
typedef void (*OnlineInitFn)(void *pool);
typedef int (__cdecl *OnlinePoolResetFn)(void *pool, unsigned __int64 pos);

/* EOS/Steam state bytes written by 0x99C1A0 (and login callbacks) that the
 * native shutdown 0x99C890 does not clear. 0x67E5D32/0x67E5D34 are the
 * logged-in/service flags read by 0x99C960 (login trigger 0x547FB0); clearing
 * them makes the engine run its normal login flow for the new backend.
 * 0x6714D68 is the pending-login flag set by 0x999BB0/0x999F80 (0x99C170
 * returns early while it is set) and 0x67E5CD0 the stored login callback.
 * 0x63CB6B8/0x63CB6C0 are the cached EOS Epic account id / local PUID from
 * the previous login. */
static void online_clear_residual_state(unsigned char *base) {
    *(volatile unsigned char *)(base + 0x67E787F) = 0; /* EOS init guard */
    *(volatile unsigned char *)(base + 0x67E5D31) = 0; /* EOS init attempted */
    *(volatile unsigned char *)(base + 0x67E5D32) = 0; /* Auth/service state */
    *(volatile unsigned char *)(base + 0x67E5D33) = 0; /* SteamAPI_Init ok */
    *(volatile unsigned char *)(base + 0x67E5D34) = 0; /* service state */
    *(volatile unsigned long long *)(base + 0x67E5D38) = 0; /* achievements iface */
    *(volatile unsigned long long *)(base + 0x67E5F80) = 0; /* presence iface */
    *(volatile unsigned long long *)(base + 0x67E5F88) = 0; /* HUI iface */
    *(volatile unsigned char *)(base + 0x6714D68) = 0;      /* login pending */
    *(volatile unsigned long long *)(base + 0x67E5CD0) = 0; /* login callback */
    *(volatile unsigned long long *)(base + 0x63CB6B8) = 0; /* Epic account id */
    *(volatile unsigned long long *)(base + 0x63CB6C0) = 0; /* local PUID */
}

/* The engine's global linear pool (vtable 0x1413880, base+0x40, size
 * +0x48, alignment +0x50, used +0x58, committed +0x60) is exclusively
 * consumed by the Winsock/network init 0xC05A70 (single 0x18a8c alloc),
 * and native shutdown 0xC05510 only closes the sockets and clears its init
 * flag. Reset the pool position with its native method 0xC2CDF0(pool, 0)
 * so the second 0xC05A70 call can allocate its table again. */
static int online_reset_network_pool(unsigned char *base) {
    unsigned char *pool = base + ONLINE_POOL_RVA;
    OnlinePoolResetFn reset_fn = (OnlinePoolResetFn)(void *)(base + ONLINE_POOL_RESET_RVA);
    unsigned __int64 size = *(volatile unsigned __int64 *)(pool + 0x48);
    unsigned __int64 used_before = *(volatile unsigned __int64 *)(pool + 0x58);
    unsigned __int64 committed_before = *(volatile unsigned __int64 *)(pool + 0x60);
    unsigned __int64 used_after;
    int ok = 0;
    if (size != 0x19000ull) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch FAILED (network pool size 0x%I64x, expected 0x19000)",
                size);
        log_append("online: live mode switch FAILED (network pool layout mismatch)");
        log_flush();
        return 0;
    }
    __try {
        ok = reset_fn(pool, 0);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ok = 0;
    }
    used_after = *(volatile unsigned __int64 *)(pool + 0x58);
    if (!ok || used_after != 0) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch FAILED (network pool reset ok=%d used=0x%I64x)",
                ok, used_after);
        log_append("online: live mode switch FAILED (network pool reset ok=%d used=0x%I64x)", ok, used_after);
        log_flush();
        return 0;
    }
    sr4_log(SR4_LOG_INFO, "online: live mode switch: network pool reset (used 0x%I64x -> 0x%I64x, size 0x%I64x)",
            used_before, used_after, size);
    sr4_log_diag("online: live mode switch diag: pool used_before=0x%I64x committed_before=0x%I64x used_after=0x%I64x",
                 used_before, committed_before, used_after);
    return 1;
}

static volatile LONG g_mode_switch_busy = 0;

static int __cdecl live_mode_switch(int mode) {
    unsigned char *base = (unsigned char *)GetModuleHandleW(NULL);
    int cur, target;
    int result = SR4_ONLINE_APPLY_FAILED;
    int shut_ok = 0, init_ok = 0;
    OnlineShutdownFn shut_fn;
    OnlineInitFn init_fn;
    (void)mode; /* g_sr4_cfg.online_mode already holds the requested mode */
    if (!base || !g_build_ok) return SR4_ONLINE_APPLY_FAILED;
    if (InterlockedCompareExchange(&g_mode_switch_busy, 1, 0) != 0) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch refused (another switch is in progress)");
        return SR4_ONLINE_APPLY_BLOCKED;
    }
    if (!mem_eq(base + ONLINE_SHUTDOWN_RVA, k_online_shutdown_head, sizeof(k_online_shutdown_head)) ||
        !mem_eq(base + ONLINE_INIT_RVA, k_online_init_head, sizeof(k_online_init_head))) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch refused (native lifecycle signature mismatch)");
        log_append("online: live mode switch refused (native lifecycle signature mismatch)");
        log_flush();
        goto done;
    }
    cur = (int)InterlockedCompareExchange(&g_sr4_backend, 0, 0);
    target = sr4_online_resolve_backend();
    if (target == SR4_BACKEND_NONE) goto done;
    if (target == cur) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch: backend already %s (no reinit needed)",
                sr4_online_backend_name(target));
        result = SR4_ONLINE_APPLY_OK;
        goto done;
    }
    shut_fn = (OnlineShutdownFn)(void *)(base + ONLINE_SHUTDOWN_RVA);
    init_fn = (OnlineInitFn)(void *)(base + ONLINE_INIT_RVA);

    sr4_log(SR4_LOG_INFO, "online: live mode switch: %s -> %s (shutdown + reinit)",
            sr4_online_backend_name(cur), sr4_online_backend_name(target));
    __try {
        shut_fn();
        shut_ok = 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        shut_ok = 0;
    }
    if (!shut_ok) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch FAILED (native shutdown raised)");
        log_append("online: live mode switch FAILED (native shutdown raised)");
        log_flush();
        goto done;
    }
    online_clear_residual_state(base);
    if (!online_reset_network_pool(base)) goto done;

    if (target == SR4_BACKEND_PASSTHROUGH) {
        sr4_eos_shim_uninstall();
        InterlockedExchange(&g_sr4_backend, SR4_BACKEND_PASSTHROUGH);
        (void)sr4_ui_apply_backend(0);
    } else {
        if (!sr4_eos_shim_install()) {
            /* Keep the previous (EOS) backend alive after the shutdown above. */
            sr4_log(SR4_LOG_INFO, "online: live mode switch FAILED (EOS IAT shim install); reinitializing previous backend");
            log_append("online: live mode switch FAILED (EOS IAT shim install); reinitializing previous backend");
            __try {
                init_fn(base + ONLINE_POOL_RVA);
            } __except (EXCEPTION_EXECUTE_HANDLER) {
            }
            log_flush();
            goto done;
        }
        InterlockedExchange(&g_sr4_backend, SR4_BACKEND_STEAM);
        (void)sr4_ui_apply_backend(1);
    }

    __try {
        init_fn(base + ONLINE_POOL_RVA);
        init_ok = 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        init_ok = 0;
    }
    if (!init_ok || *(volatile unsigned char *)(base + ONLINE_GUARD_RVA) == 0) {
        sr4_log(SR4_LOG_INFO, "online: live mode switch FAILED during reinit (exception=%d guard=%d, now %s)",
                !init_ok, *(volatile unsigned char *)(base + ONLINE_GUARD_RVA),
                sr4_online_backend_name((int)g_sr4_backend));
        log_append("online: live mode switch FAILED during reinit (exception=%d guard=%d)",
                   !init_ok, *(volatile unsigned char *)(base + ONLINE_GUARD_RVA));
        log_flush();
        goto done;
    }
    sr4_log(SR4_LOG_INFO, "online: live mode switch OK: backend=%s (Steam shim hooked=%d, epicstore byte=%s)",
            sr4_online_backend_name(target), sr4_eos_shim_hooked_count(),
            target == SR4_BACKEND_STEAM ? "false" : "true");
    log_append("online: live mode switch OK: backend=%s (Steam shim hooked=%d)",
               sr4_online_backend_name(target), sr4_eos_shim_hooked_count());
    log_flush();
    result = SR4_ONLINE_APPLY_OK;
done:
    InterlockedExchange(&g_mode_switch_busy, 0);
    return result;
}

/* ---------- DirectInput8Create proxy ---------- */

static void ensure_real_dinput8(void) {
    LONG state;
    if (g_real_di8create) return;
    state = InterlockedCompareExchange(&g_di8_state, 1, 0);
    if (state == 0) {
        wchar_t sys[MAX_PATH];
        wchar_t path[MAX_PATH + 24];
        UINT n = GetSystemDirectoryW(sys, MAX_PATH);
        HMODULE h = NULL;
        if (n > 0 && n < MAX_PATH - 20) {
            wsprintfW(path, L"%s%s", sys, L"\\dinput8.dll");
            h = LoadLibraryW(path);
        }
        if (h) g_real_di8create = (DirectInput8Create_t)GetProcAddress(h, "DirectInput8Create");
        InterlockedExchange(&g_di8_state, 2);
    } else {
        while (g_di8_state != 2) Sleep(1);
    }
}

__declspec(dllexport) HRESULT WINAPI DirectInput8Create(HINSTANCE hinst, DWORD dwVersion,
                                                         const void *riidltf, void **ppvOut,
                                                         void *punkOuter) {
    ensure_real_dinput8();
    if (!g_real_di8create) return E_FAIL;
    return g_real_di8create(hinst, dwVersion, riidltf, ppvOut, punkOuter);
}

BOOL WINAPI DllMain(HINSTANCE hinst, DWORD reason, LPVOID reserved) {
    (void)reserved;
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(hinst);
        g_log_len = 0;
        g_log[0] = 0;
        sr4_log_open();
        sr4_config_load();
        sr4_log_set_verbose(g_sr4_cfg.verbose);
        sr4_log_set_diag(g_sr4_cfg.diagnostics);
        sr4_log_banner("SR4 Alt+Tab + Online Fix loader", SR4FIX_VERSION);
        sr4_log(SR4_LOG_INFO, "config: file_loaded=%d created=%d mode=%s stability=%d loading=%d loading_async=%d diagnostics=%d verbose=%d language=%s",
                g_sr4_cfg.loaded, g_sr4_cfg.created, sr4_config_online_mode_name(g_sr4_cfg.online_mode),
                g_sr4_cfg.stability, g_sr4_cfg.loading, g_sr4_cfg.loading_async, g_sr4_cfg.diagnostics, g_sr4_cfg.verbose,
                sr4_config_language_name(g_sr4_cfg.ui_language));
        init_dpi_awareness();
        apply_all_patches();
        if (g_build_ok && g_patches_ok) {
            HANDLE th;
            log_append("hotplug monitor thread: started");
            log_flush();
            th = CreateThread(NULL, 0, hotplug_thread, NULL, 0, NULL);
            if (th) CloseHandle(th);
        } else {
            log_append("hotplug monitor thread: disabled (unsupported build or incomplete patches)");
            log_flush();
        }
        /* ---- extended features (1.1.0): extra patches + online backend ---- */
        if (g_build_ok) {
            sr4_log(SR4_LOG_INFO, "display patches: %s (hotplug thread %s)",
                    g_patches_ok ? "all applied" : "INCOMPLETE", (g_build_ok && g_patches_ok) ? "started" : "disabled");
            sr4_extra_patches_apply(g_sr4_cfg.stability, g_sr4_cfg.loading, g_sr4_cfg.loading_async);
            sr4_boot_skip_apply(g_sr4_cfg.skip_boot); /* logo + boot overlay timers; next launch */
            display_startup_hook_install(); /* display.ini fullscreen validation; memory-only */
            sr4_loc_install(); /* Ukrainian override hook; live-gated on [ui] language=uk */
            if (sr4_online_select_backend() == SR4_BACKEND_STEAM) {
                if (sr4_eos_shim_install()) {
                    sr4_log(SR4_LOG_INFO, "online: Steam-native shim active (Steam lobbies + Steam P2P); Epic cross-play requires mode=eos");
                } else {
                    sr4_log(SR4_LOG_INFO, "online: Steam shim unavailable (incomplete EOS IAT hook); switching to real EOS passthrough");
                    InterlockedExchange(&g_sr4_backend, SR4_BACKEND_PASSTHROUGH);
                }
            } else {
                sr4_log(SR4_LOG_INFO, "online: real EOS passthrough (EOS IAT untouched)");
            }
            /* Mode-aware Lua UI (embedded patched interface scripts) + sr4fix_* bridge.
             * Runs in both modes; the game_is_pc_epicstore patch is STEAM-mode only. */
            sr4_ui_install();
            /* Runtime [online] mode switches: native online shutdown + reinit. */
            sr4_online_set_mode_switch(live_mode_switch);
        } else {
            sr4_log(SR4_LOG_INFO, "build lock failed: extra patches and online hooks disabled; game runs unmodified");
        }
        sr4_log(SR4_LOG_INFO, "loader init complete");
    }
    return TRUE;
}
