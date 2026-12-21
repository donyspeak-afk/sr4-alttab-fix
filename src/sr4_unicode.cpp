/*
 * sr4_unicode.cpp - full-Unicode text rendering overlay for SR4 (Re-Elected).
 *
 * The engine's VINT UI text pipeline is:
 *   draw-list interpreter (0xCF7880)
 *     -> render interface text callback [iface+0x60] (slot at RVA 0x63C0F40,
 *        default implementation 0x505420)
 *     -> style router 0x2340C0 (style -> 1-2 VF3 bitmap font indices)
 *     -> glyph renderer 0x2835B0 (glyph lookup 0xBE7BE0; chars outside the
 *        font's [first, first+count) range get glyph index -1 and a blank cell)
 *
 * We replace the callback slot with text_cb_hook(). The hook receives the exact
 * laid-out UTF-16 run (text pointer, start index, count), its transformed screen
 * position (float x/y) and style id. When the run contains any code point
 * >= U+0080 we read the current render-state colour, derive the pixel font
 * height from the style's VF3 font, queue a draw record and skip the engine
 * call (the bitmap font cannot draw the run anyway). The Present hook renders
 * the queued runs on the swap-chain back buffer with Direct2D 1.1 + DirectWrite,
 * whose system font fallback covers all Unicode scripts installed in Windows
 * (Latin, Cyrillic, Greek, CJK, hieroglyphs, symbols, ...).
 *
 * Present hook installation: sr_hv.exe only imports D3D11CreateDevice; the
 * IDXGISwapChain implementation (dxgi.dll) shares one vtable across swap
 * chains. sr4_unicode_install() creates hidden dummy swap chains once (during
 * script load, outside DllMain) and patches the Present slot (index 8) of that
 * vtable. The dummy objects stay alive but are never used for rendering.
 */
#include <windows.h>
#include <d3d11.h>
#include <dxgi.h>
#include <d2d1.h>
#include <d2d1_1.h>
#include <dwrite.h>
#include <string.h>
#include <wchar.h>

#include "sr4_log.h"
#include "sr4_unicode.h"

namespace {

/* ---- sr_hv.exe build 10919019 RVAs (verified by tools/verify_build.py) ---- */
const unsigned kRvaTextCbSlot   = 0x63C0F40u; /* iface+0x60: text callback ptr */
const unsigned kRvaTextCb       = 0x505420u;  /* default text callback */
const unsigned kRvaRendererGlob = 0x1CD2418u; /* renderer singleton global */
const unsigned kRvaColorGet     = 0xD9BA00u;  /* reads current RGBA floats */
const unsigned kRvaStyleTable   = 0x3CDAF20u; /* int triples per text style */
const unsigned kRvaStyleCount   = 0x3D299E8u; /* style table entry count */
const unsigned kRvaFontLookup   = 0xBF8550u;  /* int -> VF3 font object */

const int kMaxRecords = 128;
const int kMaxText    = 512; /* UTF-16 units per queued run */
const int kMaxFormats = 16;

/* DirectWrite font sizes (px at 96 DPI) for the three VF3 font families,
 * derived from each font's +0x16 cell height (body 33, header 93, ug-debug
 * 20) and tuned against live screenshots. */
const float kBodyPx   = 29.0f;
const float kHeaderPx = 118.0f;
const float kOtherPx  = 24.0f;
const float kBodyCell = 33.0f;
const float kHeaderCell = 93.0f;
const float kOtherCell = 27.0f;

/* Layout offsets from the engine's text cell origin to the DirectWrite layout
 * box origin (tuned against engine-drawn ASCII rows). */
float g_dx_body = 0.0f, g_dy_body = 0.0f;
float g_dx_header = 0.0f, g_dy_header = 0.0f;
float g_dx_other = 0.0f, g_dy_other = 0.0f;

struct DrawRec {
    float x;
    float y;
    float px;        /* DirectWrite font size in DIPs (1 DIP = 1 px at 96 dpi) */
    float color[4];  /* straight RGBA 0..1 */
    int   cls;       /* 0 body, 1 header, 2 other (for logging/tuning) */
    int   len;       /* UTF-16 units */
    wchar_t text[kMaxText];
};

typedef void (__fastcall *fn_text_cb)(int style, const wchar_t *text, int start,
                                      int count, const void *blockA,
                                      const float *pos, unsigned char flag);
typedef void (__fastcall *fn_color_get)(void *renderer, float *out);
typedef void *(__fastcall *fn_font_lookup)(int index);
typedef HRESULT (WINAPI *fn_d2d1_create_factory)(D2D1_FACTORY_TYPE, REFIID,
                                                 const D2D1_FACTORY_OPTIONS *, void **);
typedef HRESULT (WINAPI *fn_dwrite_create_factory)(DWRITE_FACTORY_TYPE, REFIID, IUnknown **);
typedef HRESULT (STDMETHODCALLTYPE *fn_present)(IDXGISwapChain *, UINT, UINT);

SRWLOCK g_q_lock = SRWLOCK_INIT;
DrawRec g_queue[kMaxRecords];
int g_q_count = 0;
DrawRec g_draw_local[kMaxRecords];

volatile LONG g_installed = 0;
volatile LONG g_install_busy = 0;
volatile LONG g_install_logged = 0;
volatile LONG g_overlay_failed = 0;
volatile LONG g_present_installed = 0;
volatile LONG g_present_seen = 0;
volatile LONG g_first_draw_logged = 0;
volatile LONG g_d2d_error_logged = 0;

unsigned char *g_base = nullptr;
fn_text_cb g_orig_text_cb = nullptr;
fn_color_get g_color_get = nullptr;
fn_font_lookup g_font_lookup = nullptr;

/* Dummy objects that own the patched swap-chain vtable. */
HWND g_dummy_hwnd = nullptr;
IDXGISwapChain *g_dummy_swap[2] = { nullptr, nullptr };
ID3D11Device *g_dummy_dev[2] = { nullptr, nullptr };
ID3D11DeviceContext *g_dummy_ctx[2] = { nullptr, nullptr };

struct PatchedVtable {
    void *vt;
    fn_present orig_present;
};
PatchedVtable g_patched_vt[4];
int g_patched_vt_count = 0;
SRWLOCK g_vt_lock = SRWLOCK_INIT;

/* Direct2D / DirectWrite resources (created lazily in Present). */
ID2D1Factory1 *g_d2d_factory = nullptr;
ID2D1Device *g_d2d_device = nullptr;
ID2D1DeviceContext *g_d2d_ctx = nullptr;
IDWriteFactory *g_dw_factory = nullptr;
struct FormatEntry {
    float px;
    int cls;
    IDWriteTextFormat *fmt;
};
FormatEntry g_fmts[kMaxFormats];
int g_fmt_count = 0;
bool g_d2d_tried = false;
bool g_d2d_ready = false;

/* ------------------------------------------------------------ text queue */

bool needs_overlay(const wchar_t *s, int len) {
    int i;
    if (!s) return false;
    for (i = 0; i < len; i++) {
        unsigned int c = (unsigned int)s[i];
        if (c == 0) break;
        if (c >= 0x80u) return true;
    }
    return false;
}

/* Copies a laid-out run into out[] dropping C0/C1 controls, DEL, BOM, soft
 * hyphen and bidi/format overrides; keeps all printable Unicode (including
 * surrogate pairs verbatim) so DirectWrite can shape/draw it. */
int prepare_text(const wchar_t *in, int in_len, wchar_t *out, int cap) {
    int i, m = 0;
    if (!in || !out || in_len <= 0 || cap <= 1) return 0;
    for (i = 0; i < in_len && m < cap - 1; i++) {
        unsigned int c = (unsigned int)in[i];
        if (c == 0) break;
        if (c < 0x20u || (c >= 0x7Fu && c <= 0x9Fu)) {
            if (c == '\t') out[m++] = L' ';
            continue;
        }
        if (c == 0xADu || c == 0xFEFFu) continue;
        if ((c >= 0x200Eu && c <= 0x200Fu) || (c >= 0x202Au && c <= 0x202Eu) ||
            (c >= 0x2060u && c <= 0x2064u) || (c >= 0x2066u && c <= 0x2069u)) continue;
        if (c >= 0xD800u && c <= 0xDBFFu) {
            if (i + 1 < in_len && (unsigned int)in[i + 1] >= 0xDC00u &&
                (unsigned int)in[i + 1] <= 0xDFFFu) {
                if (m + 2 <= cap - 1) {
                    out[m++] = in[i];
                    out[m++] = in[i + 1];
                }
                i++;
                continue;
            }
            out[m++] = (wchar_t)0xFFFDu;
            continue;
        }
        if (c >= 0xDC00u && c <= 0xDFFFu) {
            out[m++] = (wchar_t)0xFFFDu;
            continue;
        }
        out[m++] = in[i];
    }
    out[m] = 0;
    return m;
}

bool queue_push(float x, float y, float px, int cls, const float color[4],
                const wchar_t *text, int len) {
    bool ok = false;
    AcquireSRWLockExclusive(&g_q_lock);
    if (g_q_count < kMaxRecords) {
        DrawRec *r = &g_queue[g_q_count];
        int i;
        r->x = x;
        r->y = y;
        r->px = px;
        for (i = 0; i < 4; i++) r->color[i] = color[i];
        r->cls = cls;
        r->len = len;
        for (i = 0; i < len; i++) r->text[i] = text[i];
        r->text[len] = 0;
        g_q_count++;
        ok = true;
    }
    ReleaseSRWLockExclusive(&g_q_lock);
    return ok;
}

/* ------------------------------------------------------------ engine helpers */

void read_render_color(float out[4]) {
    float c[4] = { 1.0f, 1.0f, 1.0f, 1.0f };
    int i;
    out[0] = out[1] = out[2] = out[3] = 1.0f;
    if (!g_color_get || !g_base) return;
    {
        void *renderer = nullptr;
        memcpy(&renderer, g_base + kRvaRendererGlob, sizeof(renderer));
        g_color_get(renderer, c);
    }
    for (i = 0; i < 4; i++) {
        float v = c[i];
        if (!(v == v)) v = 1.0f; /* NaN */
        if (v < 0.0f) v = 0.0f;
        if (v > 1.0f) v = 1.0f;
        out[i] = v;
    }
}

/* Resolves the style's VF3 font via the engine style table and returns the
 * tuned DirectWrite pixel size and font class (0 body, 1 header, 2 other). */
float font_px_for_style(int style, int *out_cls) {
    *out_cls = 0;
    if (g_base && g_font_lookup) {
        unsigned int count = 0;
        memcpy(&count, g_base + kRvaStyleCount, 4);
        if (count > 0 && count <= 4096) {
            unsigned int si = (unsigned int)style;
            int fi = -1;
            if (si >= count) si = 0;
            memcpy(&fi, g_base + kRvaStyleTable + (size_t)si * 12u + 8u, 4);
            if (fi >= 0 && fi < 4096) {
                const unsigned char *font = (const unsigned char *)g_font_lookup(fi);
                if (font) {
                    short cell = 0;
                    char name[24];
                    memcpy(&cell, font + 0x16, 2);
                    memcpy(name, font + 0x28, sizeof(name) - 1);
                    name[sizeof(name) - 1] = 0;
                    if (cell > 4 && cell < 512 && name[0]) {
                        if (strstr(name, "header")) {
                            *out_cls = 1;
                            return (float)cell * (kHeaderPx / kHeaderCell);
                        }
                        if (strstr(name, "body")) {
                            *out_cls = 0;
                            return (float)cell * (kBodyPx / kBodyCell);
                        }
                        *out_cls = 2;
                        return (float)cell * (kOtherPx / kOtherCell);
                    }
                }
            }
        }
    }
    *out_cls = 0;
    return kBodyPx;
}

/* ------------------------------------------------------------ overlay renderer */

IDWriteTextFormat *format_for_px(float px, int cls) {
    int i;
    if (!g_dw_factory) return nullptr;
    for (i = 0; i < g_fmt_count; i++) {
        float d = g_fmts[i].px - px;
        if (d > -0.01f && d < 0.01f) return g_fmts[i].fmt;
    }
    if (g_fmt_count >= kMaxFormats) return g_fmts[0].fmt;
    {
        IDWriteTextFormat *fmt = nullptr;
        HRESULT hr = g_dw_factory->CreateTextFormat(L"Segoe UI", nullptr,
                                                    DWRITE_FONT_WEIGHT_NORMAL,
                                                    DWRITE_FONT_STYLE_NORMAL,
                                                    DWRITE_FONT_STRETCH_NORMAL,
                                                    px, L"en-us", &fmt);
        if (FAILED(hr) || !fmt) return g_fmt_count > 0 ? g_fmts[0].fmt : nullptr;
        fmt->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
        fmt->SetTextAlignment(DWRITE_TEXT_ALIGNMENT_LEADING);
        fmt->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_NEAR);
        g_fmts[g_fmt_count].px = px;
        g_fmts[g_fmt_count].cls = cls;
        g_fmts[g_fmt_count].fmt = fmt;
        g_fmt_count++;
        return fmt;
    }
}

bool init_d2d(IDXGISwapChain *swap) {
    HMODULE d2d_mod = nullptr, dw_mod = nullptr;
    fn_d2d1_create_factory d2d_create = nullptr;
    fn_dwrite_create_factory dw_create = nullptr;
    HRESULT hr = E_FAIL;
    ID3D11Device *dev = nullptr;
    IDXGIDevice *dxgi_dev = nullptr;

    if (g_d2d_tried) return g_d2d_ready;
    g_d2d_tried = true;
    d2d_mod = LoadLibraryW(L"d2d1.dll");
    dw_mod = LoadLibraryW(L"dwrite.dll");
    if (d2d_mod) d2d_create = (fn_d2d1_create_factory)(void *)GetProcAddress(d2d_mod, "D2D1CreateFactory");
    if (dw_mod) dw_create = (fn_dwrite_create_factory)(void *)GetProcAddress(dw_mod, "DWriteCreateFactory");
    if (!d2d_create || !dw_create) {
        sr4_log(SR4_LOG_INFO, "unicode: Direct2D/DirectWrite not available (d2d=%d dwrite=%d)",
                d2d_create != nullptr, dw_create != nullptr);
        return false;
    }
    hr = d2d_create(D2D1_FACTORY_TYPE_MULTI_THREADED, __uuidof(ID2D1Factory1), nullptr,
                    (void **)&g_d2d_factory);
    if (FAILED(hr) || !g_d2d_factory) {
        sr4_log(SR4_LOG_INFO, "unicode: D2D1CreateFactory failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    hr = swap->GetDevice(__uuidof(ID3D11Device), (void **)&dev);
    if (FAILED(hr) || !dev) {
        sr4_log(SR4_LOG_INFO, "unicode: swapchain GetDevice failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    hr = dev->QueryInterface(__uuidof(IDXGIDevice), (void **)&dxgi_dev);
    dev->Release();
    if (FAILED(hr) || !dxgi_dev) {
        sr4_log(SR4_LOG_INFO, "unicode: QueryInterface(IDXGIDevice) failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    hr = g_d2d_factory->CreateDevice(dxgi_dev, &g_d2d_device);
    dxgi_dev->Release();
    if (FAILED(hr) || !g_d2d_device) {
        sr4_log(SR4_LOG_INFO, "unicode: D2D CreateDevice failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    hr = g_d2d_device->CreateDeviceContext(D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &g_d2d_ctx);
    if (FAILED(hr) || !g_d2d_ctx) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateDeviceContext failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    hr = dw_create(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory), (IUnknown **)&g_dw_factory);
    if (FAILED(hr) || !g_dw_factory) {
        sr4_log(SR4_LOG_INFO, "unicode: DWriteCreateFactory failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    {
        IDWriteTextFormat *fmt = format_for_px(kBodyPx, 0);
        if (!fmt) {
            sr4_log(SR4_LOG_INFO, "unicode: CreateTextFormat failed");
            return false;
        }
    }
    g_d2d_ready = true;
    sr4_log(SR4_LOG_INFO, "unicode: Direct2D/DirectWrite overlay ready");
    return true;
}

void draw_one_record(const DrawRec *rec) {
    ID2D1SolidColorBrush *brush = nullptr;
    IDWriteTextFormat *fmt = format_for_px(rec->px, rec->cls);
    D2D1_COLOR_F col;
    D2D1_RECT_F rect;
    float dx = g_dx_body, dy = g_dy_body;
    if (rec->cls == 1) { dx = g_dx_header; dy = g_dy_header; }
    else if (rec->cls == 2) { dx = g_dx_other; dy = g_dy_other; }
    if (!fmt || !g_d2d_ctx) return;
    col.r = rec->color[0];
    col.g = rec->color[1];
    col.b = rec->color[2];
    col.a = rec->color[3];
    if (FAILED(g_d2d_ctx->CreateSolidColorBrush(&col, nullptr, &brush)) || !brush) return;
    rect.left = rec->x + dx;
    rect.top = rec->y + dy;
    rect.right = rect.left + 8192.0f;
    rect.bottom = rect.top + 1024.0f;
    g_d2d_ctx->DrawText(rec->text, (UINT32)rec->len, fmt, &rect, brush,
                        D2D1_DRAW_TEXT_OPTIONS_NONE, DWRITE_MEASURING_MODE_NATURAL);
    brush->Release();
}

void draw_overlay(IDXGISwapChain *swap) {
    int n = 0, i;
    IDXGISurface *surf = nullptr;
    DXGI_SWAP_CHAIN_DESC desc;
    D2D1_BITMAP_PROPERTIES1 props;
    ID2D1Bitmap1 *bmp = nullptr;
    HRESULT hr = E_FAIL;

    AcquireSRWLockExclusive(&g_q_lock);
    if (g_q_count > 0) {
        n = g_q_count;
        memcpy(g_draw_local, g_queue, (size_t)n * sizeof(DrawRec));
        g_q_count = 0;
    }
    ReleaseSRWLockExclusive(&g_q_lock);
    if (n == 0) return;

    if (!g_d2d_ready && !init_d2d(swap)) {
        InterlockedExchange(&g_overlay_failed, 1);
        return;
    }
    if (FAILED(swap->GetDesc(&desc))) return;
    hr = swap->GetBuffer(0, __uuidof(IDXGISurface), (void **)&surf);
    if (FAILED(hr) || !surf) return;

    memset(&props, 0, sizeof(props));
    props.pixelFormat.format = desc.BufferDesc.Format;
    props.pixelFormat.alphaMode = D2D1_ALPHA_MODE_IGNORE;
    props.dpiX = 96.0f;
    props.dpiY = 96.0f;
    props.bitmapOptions = D2D1_BITMAP_OPTIONS_TARGET;
    hr = g_d2d_ctx->CreateBitmapFromDxgiSurface(surf, &props, &bmp);
    if (SUCCEEDED(hr) && bmp) {
        g_d2d_ctx->SetDpi(96.0f, 96.0f);
        g_d2d_ctx->SetTarget(bmp);
        g_d2d_ctx->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
        g_d2d_ctx->BeginDraw();
        for (i = 0; i < n; i++) draw_one_record(&g_draw_local[i]);
        hr = g_d2d_ctx->EndDraw();
        g_d2d_ctx->SetTarget(nullptr);
        bmp->Release();
        if (FAILED(hr) && InterlockedExchange(&g_d2d_error_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: overlay EndDraw failed (hr=%08x, format=%d)",
                    (unsigned)hr, (int)desc.BufferDesc.Format);
        }
    } else if (InterlockedExchange(&g_d2d_error_logged, 1) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateBitmapFromDxgiSurface failed (hr=%08x, format=%d)",
                (unsigned)hr, (int)desc.BufferDesc.Format);
    }
    surf->Release();
}

HRESULT STDMETHODCALLTYPE present_hook(IDXGISwapChain *swap, UINT sync_interval, UINT flags) {
    fn_present orig = nullptr;
    void *vt = nullptr;
    int i;
    if (InterlockedExchange(&g_present_seen, 1) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: Present hook active");
    }
    memcpy(&vt, (const void *)swap, sizeof(vt)); /* first member: vtable ptr */
    AcquireSRWLockShared(&g_vt_lock);
    for (i = 0; i < g_patched_vt_count; i++) {
        if (g_patched_vt[i].vt == vt) { orig = g_patched_vt[i].orig_present; break; }
    }
    if (!orig && g_patched_vt_count > 0) orig = g_patched_vt[0].orig_present;
    ReleaseSRWLockShared(&g_vt_lock);

    __try {
        draw_overlay(swap);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        if (InterlockedExchange(&g_d2d_error_logged, 2) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: overlay draw exception caught; overlay disabled");
        }
        InterlockedExchange(&g_overlay_failed, 1);
    }
    if (!orig) return E_FAIL;
    return orig(swap, sync_interval, flags);
}

/* Patches Present (slot 8) in a swap-chain vtable; returns true on success. */
bool patch_vtable(void *vt) {
    void **slots = (void **)vt;
    void *orig = nullptr;
    DWORD old_prot = 0, tmp_prot = 0;
    int i;
    if (!slots) return false;
    AcquireSRWLockExclusive(&g_vt_lock);
    for (i = 0; i < g_patched_vt_count; i++) {
        if (g_patched_vt[i].vt == vt) {
            ReleaseSRWLockExclusive(&g_vt_lock);
            return true; /* already patched this vtable */
        }
    }
    if (g_patched_vt_count >= 4) {
        ReleaseSRWLockExclusive(&g_vt_lock);
        return false;
    }
    orig = slots[8];
    if (!VirtualProtect(&slots[8], sizeof(void *), PAGE_READWRITE, &old_prot)) {
        ReleaseSRWLockExclusive(&g_vt_lock);
        sr4_log(SR4_LOG_INFO, "unicode: VirtualProtect(vtable Present) failed (err %lu)",
                (unsigned long)GetLastError());
        return false;
    }
    slots[8] = (void *)&present_hook;
    VirtualProtect(&slots[8], sizeof(void *), old_prot, &tmp_prot);
    FlushInstructionCache(GetCurrentProcess(), &slots[8], sizeof(void *));
    g_patched_vt[g_patched_vt_count].vt = vt;
    g_patched_vt[g_patched_vt_count].orig_present = (fn_present)orig;
    g_patched_vt_count++;
    ReleaseSRWLockExclusive(&g_vt_lock);
    return true;
}

/* Creates one hidden dummy swap chain to obtain the IDXGISwapChain vtable and
 * patches its Present slot. */
bool create_dummy_and_patch(DXGI_SWAP_EFFECT effect, const char *label) {
    typedef HRESULT (WINAPI *fn_d3d11_create_dev_swap)(void *, D3D_DRIVER_TYPE, HMODULE, UINT,
        const D3D_FEATURE_LEVEL *, UINT, UINT, const DXGI_SWAP_CHAIN_DESC *, IDXGISwapChain **,
        ID3D11Device **, D3D_FEATURE_LEVEL *, ID3D11DeviceContext **);
    HMODULE mod = GetModuleHandleW(L"d3d11.dll");
    fn_d3d11_create_dev_swap create = nullptr;
    DXGI_SWAP_CHAIN_DESC sd;
    HRESULT hr;
    int slot = -1;
    void *vt = nullptr;

    if (g_dummy_swap[0] && g_dummy_swap[1]) return true;
    if (!mod) mod = LoadLibraryW(L"d3d11.dll");
    if (!mod) return false;
    create = (fn_d3d11_create_dev_swap)(void *)GetProcAddress(mod, "D3D11CreateDeviceAndSwapChain");
    if (!create) return false;

    if (!g_dummy_hwnd) {
        WNDCLASSW wc;
        memset(&wc, 0, sizeof(wc));
        wc.lpfnWndProc = DefWindowProcW;
        wc.hInstance = GetModuleHandleW(nullptr);
        wc.lpszClassName = L"Sr4UnicodeOverlayHidden";
        RegisterClassW(&wc);
        g_dummy_hwnd = CreateWindowExW(0, wc.lpszClassName, L"", WS_POPUP, 0, 0, 16, 16,
                                       nullptr, nullptr, wc.hInstance, nullptr);
        if (!g_dummy_hwnd) return false;
    }
    slot = g_dummy_swap[0] ? 1 : 0;

    memset(&sd, 0, sizeof(sd));
    sd.BufferCount = (effect == DXGI_SWAP_EFFECT_DISCARD) ? 1 : 2;
    sd.BufferDesc.Width = 16;
    sd.BufferDesc.Height = 16;
    sd.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    sd.OutputWindow = g_dummy_hwnd;
    sd.SampleDesc.Count = 1;
    sd.Windowed = TRUE;
    sd.SwapEffect = effect;
    hr = create(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, nullptr, 0, D3D11_SDK_VERSION,
                &sd, &g_dummy_swap[slot], &g_dummy_dev[slot], nullptr, &g_dummy_ctx[slot]);
    if (FAILED(hr) || !g_dummy_swap[slot]) {
        sr4_log(SR4_LOG_INFO, "unicode: dummy swapchain (%s) creation failed (hr=%08x)",
                label, (unsigned)hr);
        return false;
    }
    memcpy(&vt, g_dummy_swap[slot], sizeof(vt));
    if (!patch_vtable(vt)) return false;
    sr4_log(SR4_LOG_INFO, "unicode: Present hook installed via %s vtable %08x",
            label, (unsigned)((uintptr_t)vt & 0xffffffffu));
    return true;
}

void ensure_present_hook(void) {
    int ok = 0;
    if (InterlockedCompareExchange(&g_present_installed, 0, 0) != 0) return;
    if (InterlockedCompareExchange(&g_overlay_failed, 0, 0) != 0) return;
    __try {
        if (create_dummy_and_patch(DXGI_SWAP_EFFECT_DISCARD, "discard")) ok = 1;
        if (create_dummy_and_patch(DXGI_SWAP_EFFECT_FLIP_DISCARD, "flip")) ok = 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ok = 0;
    }
    if (ok) InterlockedExchange(&g_present_installed, 1);
    else {
        InterlockedExchange(&g_overlay_failed, 1);
        sr4_log(SR4_LOG_INFO, "unicode: Present hook installation failed; engine text left untouched");
    }
}

/* ------------------------------------------------------------ text callback hook */

void __fastcall text_cb_hook(int style, const wchar_t *text, int start, int count,
                             const void *blockA, const float *pos, unsigned char flag) {
    if (text && count > 0 && count <= 0x10000 && start >= 0 && start < 0x10000 &&
        InterlockedCompareExchange(&g_overlay_failed, 0, 0) == 0) {
        const wchar_t *s = text + start;
        if (needs_overlay(s, count)) {
            wchar_t buf[kMaxText];
            int n = prepare_text(s, count, buf, kMaxText);
            if (n > 0) {
                float color[4] = { 1.0f, 1.0f, 1.0f, 1.0f };
                int cls = 0;
                int queued = 0;
                float x = pos ? pos[0] : 0.0f;
                float y = pos ? pos[1] : 0.0f;
                float px = kBodyPx;
                __try {
                    px = font_px_for_style(style, &cls);
                    read_render_color(color);
                    queued = queue_push(x, y, px, cls, color, buf, n) ? 1 : 0;
                } __except (EXCEPTION_EXECUTE_HANDLER) {
                    queued = 0;
                }
                if (queued) {
                    if (InterlockedCompareExchange(&g_first_draw_logged, 2, 0) == 0) {
                        sr4_log(SR4_LOG_INFO,
                                "unicode: overlay text hooked (style=%d cls=%d px=%d x=%d y=%d len=%d)",
                                style, cls, (int)(px + 0.5f), (int)x, (int)y, n);
                    }
                    return; /* engine bitmap font cannot draw this run */
                }
            }
        }
    }
    if (g_orig_text_cb) g_orig_text_cb(style, text, start, count, blockA, pos, flag);
}

} /* namespace */

extern "C" int sr4_unicode_installed(void) {
    return InterlockedCompareExchange(&g_installed, 0, 0) != 0 ? 1 : 0;
}

extern "C" int sr4_unicode_install(void) {
    unsigned char *base;
    void *cur = nullptr;
    DWORD old_prot = 0, tmp_prot = 0;

    if (InterlockedCompareExchange(&g_installed, 0, 0) != 0) return 1;
    if (InterlockedCompareExchange(&g_overlay_failed, 0, 0) != 0) return 0;
    if (InterlockedCompareExchange(&g_install_busy, 1, 0) != 0) return 0;

    base = (unsigned char *)GetModuleHandleW(nullptr);
    if (!base) {
        InterlockedExchange(&g_install_busy, 0);
        return 0;
    }
    g_base = base;
    g_color_get = (fn_color_get)(void *)(base + kRvaColorGet);
    g_font_lookup = (fn_font_lookup)(void *)(base + kRvaFontLookup);
    g_orig_text_cb = (fn_text_cb)(void *)(base + kRvaTextCb);

    memcpy(&cur, base + kRvaTextCbSlot, sizeof(cur));
    if (cur != (void *)(base + kRvaTextCb)) {
        if (InterlockedExchange(&g_install_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO,
                    "unicode: text callback slot not initialised yet (got %08x, expected %08x); will retry on next script load",
                    (unsigned)((uintptr_t)cur & 0xffffffffu),
                    (unsigned)((uintptr_t)(base + kRvaTextCb) & 0xffffffffu));
        }
        InterlockedExchange(&g_install_busy, 0);
        return 0;
    }
    if (!VirtualProtect(base + kRvaTextCbSlot, sizeof(void *), PAGE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "unicode: VirtualProtect(text slot) failed (err %lu)",
                (unsigned long)GetLastError());
        InterlockedExchange(&g_install_busy, 0);
        return 0;
    }
    {
        void *hook = (void *)&text_cb_hook;
        memcpy(base + kRvaTextCbSlot, &hook, sizeof(hook));
    }
    VirtualProtect(base + kRvaTextCbSlot, sizeof(void *), old_prot, &tmp_prot);
    FlushInstructionCache(GetCurrentProcess(), base + kRvaTextCbSlot, sizeof(void *));
    memcpy(&cur, base + kRvaTextCbSlot, sizeof(cur));
    if (cur != (void *)&text_cb_hook) {
        sr4_log(SR4_LOG_INFO, "unicode: text callback slot write verification failed; overlay disabled");
        InterlockedExchange(&g_overlay_failed, 1);
        InterlockedExchange(&g_install_busy, 0);
        return 0;
    }

    /* Present hook is installed now (script-load time, outside DllMain). */
    ensure_present_hook();
    if (InterlockedCompareExchange(&g_overlay_failed, 0, 0) == 0) {
        InterlockedExchange(&g_installed, 1);
        sr4_log(SR4_LOG_INFO, "unicode: text callback hook active at rva 0x%x; full-Unicode overlay enabled",
                (unsigned)kRvaTextCbSlot);
        InterlockedExchange(&g_install_busy, 0);
        return 1;
    }
    /* Roll back the text hook so the engine keeps drawing natively. */
    if (VirtualProtect(base + kRvaTextCbSlot, sizeof(void *), PAGE_READWRITE, &old_prot)) {
        void *orig = (void *)(base + kRvaTextCb);
        memcpy(base + kRvaTextCbSlot, &orig, sizeof(orig));
        VirtualProtect(base + kRvaTextCbSlot, sizeof(void *), old_prot, &tmp_prot);
        FlushInstructionCache(GetCurrentProcess(), base + kRvaTextCbSlot, sizeof(void *));
    }
    InterlockedExchange(&g_install_busy, 0);
    return 0;
}

#ifdef SR4_SELFTEST
extern "C" int sr4_unicode_test_needs_overlay(const unsigned short *text, int len) {
    return needs_overlay((const wchar_t *)text, len) ? 1 : 0;
}

extern "C" int sr4_unicode_test_prepare_text(const unsigned short *in, int in_len,
                                             unsigned short *out, int cap) {
    return prepare_text((const wchar_t *)in, in_len, (wchar_t *)out, cap);
}
#endif
