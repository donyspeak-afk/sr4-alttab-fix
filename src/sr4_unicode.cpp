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
#include <stdio.h>
#include <stdint.h>
#include <wchar.h>
#include <limits.h>

#include "sr4_log.h"
#include "sr4_unicode.h"

namespace {

/* ---- sr_hv.exe build 10919019 RVAs (verified by tools/verify_build.py) ---- */
const unsigned kRvaTextCbSlot   = 0x63C0F40u; /* iface+0x60: text callback ptr */
const unsigned kRvaTextCb       = 0x505420u;  /* default text callback */
const unsigned kRvaRendererGlob = 0x1CD2418u; /* renderer singleton global */
const unsigned kRvaColorGet     = 0xD9BA00u;  /* reads current RGBA floats */
const unsigned kRvaStyleTable   = 0x1CDAF20u; /* int triples per text style */
const unsigned kRvaStyleCount   = 0x1D299E8u; /* style table entry count */
const unsigned kRvaFontLookup   = 0xBF8550u;  /* int -> VF3 font object */

/* Layout width correction for non-ASCII text (research/width_hook.md):
 * text-service slot +0x40 (measure_pair, 0x4ED4A0) is called per UTF-16 code
 * unit by the VINT layout pass (0xCFA460); slot +0x50 (measure_string,
 * 0x4ED5A0) measures a whole run. Missing bitmap glyphs get width 0 there. */
const unsigned kRvaTsSlotPair    = 0x63C0EA0u; /* text-service iface + 0x40 */
const unsigned kRvaTsSlotString  = 0x63C0EB0u; /* text-service iface + 0x50 */
const unsigned kRvaMeasurePair   = 0x4ED4A0u;
const unsigned kRvaMeasureString = 0x4ED5A0u;
const unsigned kRvaGlyphLookup   = 0xBF8540u;  /* jmp 0xBE7BE0 (width lookup) */
const unsigned kRvaStyleToFont   = 0x234000u;  /* style -> measurement font idx */
const unsigned kRvaLangIndex     = 0x1826368u; /* engine language index (-1/0=US/..) */
const unsigned kRvaGlyphToUnicode = 0x4B69E0u; /* glyph code -> real Unicode unit */

const int kMaxRecords = 128;
const int kMaxText    = 512; /* UTF-16 units per queued run */
const int kMaxFormats = 16;

/* DirectWrite font sizes (px at 96 DPI) that reproduce the native VF3 text
 * metrics (font cell heights: body 33, header 93, ug-debug 20).  Tuned against
 * live English screenshots: body cap height 14 px / "LOAD GAME" 117 px wide
 * (Segoe UI 21 px -> 119 px), header cap height 55-56 px ("PAUSED" 248x55,
 * "CO-OP" 243x56; Segoe UI 77 px -> 55 px high).  These must stay close to
 * the engine's own glyph pixel sizes because the layout width hook converts
 * DirectWrite advances into engine raw units via an ASCII calibration sample
 * (see width_calibration): boxes then match the overlay's drawn text width.)
 * Cell ratio fallbacks: body 33, header 93, ug-debug 20. */
const float kBodyPx   = 21.0f;
const float kHeaderPx = 72.0f;
const float kOtherPx  = 13.0f;
const float kBodyCell = 33.0f;
const float kHeaderCell = 93.0f;
const float kOtherCell = 20.0f;

/* Pause CO-OP info/help lines, drawn as extra overlay records on every Present
 * while sr4_unicode_set_info_utf8() holds a non-empty string. The text may
 * contain one '\n': the first line is the row description, drawn where native
 * Settings screens draw their description; the second (or only) line is the
 * key legend, drawn where the native hint bar sits. Game logical frame is
 * 1280x720; positions measured from the native pause DISPLAY screen. */
const float kInfoDescX = 259.0f;
const float kInfoDescY = 543.0f;
const float kInfoHintX = 236.0f;
const float kInfoHintY = 630.0f;
const float kInfoPx = 22.0f;

/* Layout offsets from the engine's text cell origin to the DirectWrite layout
 * box origin (tuned against engine-drawn ASCII rows). */
float g_dx_body = 0.0f, g_dy_body = -2.0f;
float g_dx_header = 0.0f, g_dy_header = -20.0f;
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
typedef bool (__fastcall *fn_measure_pair)(int *out, wchar_t cur, wchar_t next, int style);
typedef bool (__fastcall *fn_measure_string)(int *out, int style, const wchar_t *s,
                                             int start, int limit);
typedef int (__fastcall *fn_glyph_lookup)(wchar_t cur, wchar_t next, int *out_adv,
                                          int *out_cursor, int font_idx);
typedef int (__fastcall *fn_style_to_font)(int style);
typedef wchar_t (__fastcall *fn_glyph_to_unicode)(wchar_t c);
typedef HRESULT (WINAPI *fn_d2d1_create_factory)(D2D1_FACTORY_TYPE, REFIID,
                                                 const D2D1_FACTORY_OPTIONS *, void **);
typedef HRESULT (WINAPI *fn_dwrite_create_factory)(DWRITE_FACTORY_TYPE, REFIID, IUnknown **);
typedef HRESULT (STDMETHODCALLTYPE *fn_present)(IDXGISwapChain *, UINT, UINT);

SRWLOCK g_q_lock = SRWLOCK_INIT;
DrawRec g_queue[kMaxRecords];
int g_q_count = 0;
DrawRec g_draw_local[kMaxRecords];

/* Persistent bottom info line (UTF-16, set by Lua via sr4fix_coop_info). */
SRWLOCK g_info_lock = SRWLOCK_INIT;
wchar_t g_info_text[kMaxText] = { 0 };
int g_info_len = 0;

/* ---- inline friend-list search box state ---- */
const int kSearchMax = 48;              /* UTF-16 units in the query */
const int kSearchPlaceholderMax = 80;   /* UTF-16 units */
const float kSearchBoxH = 27.0f;        /* design-space box height */
const float kSearchPx = 19.0f;          /* DirectWrite font px at 720p */
struct SearchState {
    volatile LONG active;               /* box visible + keys captured */
    volatile LONG revision;             /* bumped whenever the query changes */
    float x, y, w;                      /* 1280x720 design-space geometry */
    wchar_t placeholder[kSearchPlaceholderMax];
    wchar_t query[kSearchMax + 1];
    int qlen;
};
SRWLOCK g_search_lock = SRWLOCK_INIT;
SearchState g_search = { 0, 1, 0.0f, 0.0f, 0.0f, { 0 }, { 0 }, 0 };
struct SearchDraw {
    bool active;
    float x, y, w;
    bool has_query;
    int qlen;
    wchar_t text[kSearchMax + 4];
    wchar_t placeholder[kSearchPlaceholderMax];
};

/* ---- inline search keyboard capture (raw input) ----
 * WH_KEYBOARD_LL installed from a worker thread proved unreliable inside the
 * game process (callbacks were never dispatched in most runs, and Windows
 * silently drops LL hooks that time out), so keyboard capture uses raw input
 * on a dedicated message-only window thread (RIDEV_INPUTSINK).  Printable
 * keys are translated with ToUnicodeEx (tracked modifiers + foreground thread
 * layout) into the UTF-16 search query while the search box is active and one
 * of our windows is in the foreground.  Keys are not swallowed: native menu
 * navigation (Esc/Enter/arrows/F-keys) keeps working. */
volatile LONG g_ri_thread_started = 0;
struct ModKeys { int lshift, rshift, lctrl, rctrl, lalt, ralt, caps; };
ModKeys g_mods = { 0, 0, 0, 0, 0, 0, 0 };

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
fn_measure_pair g_orig_measure_pair = nullptr;
fn_measure_string g_orig_measure_string = nullptr;
fn_glyph_lookup g_glyph_lookup = nullptr;
fn_style_to_font g_style_to_font = nullptr;
fn_glyph_to_unicode g_glyph_to_unicode = nullptr;
volatile LONG g_width_ready = 0; /* width hook installed + DirectWrite ready */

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

/* Overlay renderer resources (created lazily in Present on the first queued
 * non-ASCII run). The game's D3D11 device is created without
 * D3D11_CREATE_DEVICE_BGRA_SUPPORT, so ID2D1Factory1::CreateDevice(dxgiDevice)
 * fails with E_INVALIDARG for it. Instead we draw the text into a 32-bit BGRA
 * DIB with ID2D1DCRenderTarget (Direct2D 1.0 software rasterizer, DirectWrite
 * text with system font fallback) and alpha-blend the DIB onto the swap-chain
 * back buffer on the CPU, copying through two staging textures. */
ID2D1Factory1 *g_d2d_factory = nullptr;
ID2D1DCRenderTarget *g_dc_rt = nullptr;
IDWriteFactory *g_dw_factory = nullptr;
ID3D11Device *g_game_dev = nullptr;
ID3D11DeviceContext *g_game_ctx = nullptr;
ID3D11Texture2D *g_stg_read = nullptr;
ID3D11Texture2D *g_stg_write = nullptr;
HDC g_dib_dc = nullptr;
HBITMAP g_dib_bmp = nullptr;
HBITMAP g_dib_old = nullptr;
void *g_dib_bits = nullptr;
int g_ov_w = 0, g_ov_h = 0;
int g_ov_format = 0;
struct FormatEntry {
    float px;
    int cls;
    IDWriteTextFormat *fmt;
};
FormatEntry g_fmts[kMaxFormats];
int g_fmt_count = 0;
bool g_d2d_tried = false;
bool g_d2d_ready = false;
volatile LONG g_draw_logged = 0;
volatile LONG g_hook_logged = 0;
volatile LONG g_blend_error_logged = 0;

/* ------------------------------------------------------------ text queue */

/* Engine language index (RVA 0x1826368): 0 = US (also used for uk/auto-US),
 * >0 = an official language whose le_strings are loaded in its own encoding
 * (Latin-1 for de/fr/es/it, VF3 glyph codes for ru/pl/jp). */
int engine_lang_index(void) {
    if (!g_base) return 0;
    return *(volatile int *)(g_base + kRvaLangIndex);
}

/* True when the loaded VF3 font can draw this unit natively. */
bool char_is_native(unsigned int c, wchar_t next, int font_idx) {
    int adv = 0, cursor = 0;
    if (c < 0x80u) return true;
    if (font_idx < 0 || !g_glyph_lookup) return false;
    return g_glyph_lookup((wchar_t)c, next, &adv, &cursor, font_idx) >= 0;
}

/* Maps an engine glyph code back to its real Unicode character. Identity for
 * ASCII, for real Unicode (0x4B69E0 returns the input on a miss) and when no
 * official language is loaded. */
wchar_t decode_glyph(wchar_t c) {
    if ((unsigned int)c < 0x80u) return c;
    if (engine_lang_index() != 0 && g_glyph_to_unicode) return g_glyph_to_unicode(c);
    return c;
}

/* Pure ASCII-check used by unit tests and the US/uk overlay path. */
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

/* Style-aware overlay decision. Under the US/uk base every run with a
 * non-ASCII unit is drawn by the overlay. When an official language is loaded,
 * runs that the engine's VF3 font can draw natively stay with the engine;
 * only runs containing at least one non-native unit (real-Unicode nicknames,
 * emoji, CJK, symbols missing from the font) are overlaid. */
bool needs_overlay_for_style(int style, const wchar_t *s, int len) {
    int i, font_idx;
    if (!needs_overlay(s, len)) return false;
    if (engine_lang_index() == 0) return true;
    if (!g_base || !g_style_to_font || !g_glyph_lookup) return true;
    font_idx = g_style_to_font(style);
    if (font_idx == -1) return true;
    for (i = 0; i < len; i++) {
        unsigned int c = (unsigned int)s[i];
        wchar_t next;
        if (c == 0) break;
        if (c < 0x80u) continue;
        next = (i + 1 < len) ? s[i + 1] : 0;
        if (!char_is_native(c, next, font_idx)) return true;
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

/* prepare_text + glyph-code decoding for official-language runs that need the
 * overlay (e.g. a ru/pl/jp UI string with a real-Unicode nickname inside). */
int prepare_overlay_text(const wchar_t *in, int in_len, wchar_t *out, int cap) {
    wchar_t tmp[kMaxText];
    int n, i;
    if (!in || !out || in_len <= 0 || cap <= 1) return 0;
    if (engine_lang_index() != 0 && g_glyph_to_unicode) {
        n = in_len < kMaxText ? in_len : kMaxText;
        for (i = 0; i < n; i++) tmp[i] = g_glyph_to_unicode(in[i]);
        return prepare_text(tmp, n, out, cap);
    }
    return prepare_text(in, in_len, out, cap);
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
            /* +4 is the primary font (what 0x234000 returns for measurement);
             * +8 is the secondary draw font (often -1). */
            memcpy(&fi, g_base + kRvaStyleTable + (size_t)si * 12u + 4u, 4);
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

SRWLOCK g_fmt_lock = SRWLOCK_INIT;
SRWLOCK g_dw_init_lock = SRWLOCK_INIT;
volatile LONG g_dw_failed = 0;
volatile LONG g_dw_logged = 0;

IDWriteTextFormat *format_for_px(float px, int cls) {
    int i;
    IDWriteTextFormat *result = nullptr;
    if (!g_dw_factory) return nullptr;
    AcquireSRWLockExclusive(&g_fmt_lock);
    for (i = 0; i < g_fmt_count; i++) {
        float d = g_fmts[i].px - px;
        if (d > -0.01f && d < 0.01f) {
            result = g_fmts[i].fmt;
            break;
        }
    }
    if (!result && g_fmt_count >= kMaxFormats) result = g_fmts[0].fmt;
    if (!result) {
        IDWriteTextFormat *fmt = nullptr;
        HRESULT hr = g_dw_factory->CreateTextFormat(L"Segoe UI", nullptr,
                                                    DWRITE_FONT_WEIGHT_NORMAL,
                                                    DWRITE_FONT_STYLE_NORMAL,
                                                    DWRITE_FONT_STRETCH_NORMAL,
                                                    px, L"en-us", &fmt);
        if (FAILED(hr) || !fmt) {
            result = g_fmt_count > 0 ? g_fmts[0].fmt : nullptr;
        } else {
            fmt->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
            fmt->SetTextAlignment(DWRITE_TEXT_ALIGNMENT_LEADING);
            fmt->SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_NEAR);
            g_fmts[g_fmt_count].px = px;
            g_fmts[g_fmt_count].cls = cls;
            g_fmts[g_fmt_count].fmt = fmt;
            g_fmt_count++;
            result = fmt;
        }
    }
    ReleaseSRWLockExclusive(&g_fmt_lock);
    return result;
}

/* Creates the shared DirectWrite factory early (at hook install time, not only
 * on the first Present) so the layout width hook and pre-warmed text formats
 * are available before the first frame is drawn. Thread-safe. */
bool ensure_dwrite(void) {
    int ok = 0;
    if (g_dw_factory) return true;
    if (InterlockedCompareExchange(&g_dw_failed, 0, 0) != 0) return false;
    AcquireSRWLockExclusive(&g_dw_init_lock);
    if (g_dw_factory) {
        ok = 1;
    } else if (InterlockedCompareExchange(&g_dw_failed, 0, 0) == 0) {
        HMODULE dw_mod = LoadLibraryW(L"dwrite.dll");
        fn_dwrite_create_factory dw_create = dw_mod
            ? (fn_dwrite_create_factory)(void *)GetProcAddress(dw_mod, "DWriteCreateFactory")
            : nullptr;
        if (dw_create) {
            HRESULT hr = dw_create(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory),
                                   (IUnknown **)&g_dw_factory);
            if (FAILED(hr) || !g_dw_factory) {
                g_dw_factory = nullptr;
                sr4_log(SR4_LOG_INFO, "unicode: DWriteCreateFactory failed (hr=%08x)", (unsigned)hr);
            }
        } else {
            sr4_log(SR4_LOG_INFO, "unicode: dwrite.dll / DWriteCreateFactory not available");
        }
        if (g_dw_factory) {
            /* Pre-warm the three fixed-size overlay formats. */
            format_for_px(kBodyPx, 0);
            format_for_px(kHeaderPx, 1);
            format_for_px(kOtherPx, 2);
            ok = format_for_px(kBodyPx, 0) != nullptr;
            if (!ok) sr4_log(SR4_LOG_INFO, "unicode: CreateTextFormat failed");
        }
        if (!ok) InterlockedExchange(&g_dw_failed, 1);
    }
    ReleaseSRWLockExclusive(&g_dw_init_lock);
    return ok != 0;
}

/* ------------------------------------------- layout width for non-ASCII text
 * The engine's VINT layout measures each UTF-16 code unit through text-service
 * slot +0x40 (measure_pair, RVA 0x4ED4A0) and gets 0 for characters missing
 * from the style's VF3 bitmap font. Our overlay draws those runs with
 * DirectWrite, so the measured width must use the same DirectWrite font/size.
 * We convert DirectWrite pixels into the engine's raw glyph units by
 * calibrating against the engine's own advances for an ASCII sample (via the
 * glyph lookup 0xBF8540) at the same style/size. Results are cached per
 * (font, class, px, code unit). ASCII always tails directly to the original. */

SRWLOCK g_width_lock = SRWLOCK_INIT;

const int kWidthCacheSize = 4096;
struct WidthCacheEntry {
    uint64_t key; /* 0 = empty; never 0 for measured code units >= 0x80 */
    int units;
};
WidthCacheEntry g_width_cache[kWidthCacheSize];

const int kWidthCalSize = 64;
struct WidthCalEntry {
    unsigned int font_idx;
    int cls;
    int pxq;
    float k;
};
WidthCalEntry g_width_cal[kWidthCalSize];
int g_width_cal_count = 0;
volatile LONG g_width_cal_logged = 0;

static bool wc_is_zero_width(wchar_t c) {
    unsigned int u = (unsigned int)c;
    if (u < 0x80u) return false;
    if (u == 0x00ADu || u == 0x200Bu || u == 0x200Cu || u == 0x200Du || u == 0xFEFFu) return true;
    if (u <= 0x9Fu) return true; /* C1 controls */
    if (u >= 0x0300u && u <= 0x036Fu) return true;
    if (u >= 0x0483u && u <= 0x0489u) return true;
    if (u >= 0x0591u && u <= 0x05BDu) return true;
    if (u == 0x05BFu || u == 0x05C1u || u == 0x05C2u || u == 0x05C4u || u == 0x05C5u || u == 0x05C7u)
        return true;
    if (u >= 0x0610u && u <= 0x061Au) return true;
    if (u >= 0x064Bu && u <= 0x065Fu) return true;
    if (u == 0x0670u) return true;
    if (u >= 0x06D6u && u <= 0x06DCu) return true;
    if (u >= 0x06DFu && u <= 0x06E4u) return true;
    if (u >= 0x06E7u && u <= 0x06E8u) return true;
    if (u >= 0x06EAu && u <= 0x06EDu) return true;
    if (u == 0x0711u) return true;
    if (u >= 0x0730u && u <= 0x074Au) return true;
    if (u >= 0x07A6u && u <= 0x07B0u) return true;
    if (u >= 0x07EBu && u <= 0x07F3u) return true;
    if (u >= 0x093Cu && u <= 0x094Du) return true;
    if (u >= 0x0951u && u <= 0x0954u) return true;
    if (u >= 0x0E31u && u <= 0x0E3Au) return true;
    if (u >= 0x0E47u && u <= 0x0E4Eu) return true;
    if (u >= 0x1AB0u && u <= 0x1AFFu) return true;
    if (u >= 0x1DC0u && u <= 0x1DFFu) return true;
    if (u >= 0x200Eu && u <= 0x200Fu) return true;
    if (u >= 0x202Au && u <= 0x202Eu) return true;
    if (u >= 0x2060u && u <= 0x2064u) return true;
    if (u >= 0x2066u && u <= 0x2069u) return true;
    if (u >= 0x20D0u && u <= 0x20FFu) return true;
    if (u >= 0xFE00u && u <= 0xFE0Fu) return true;
    if (u >= 0xFE20u && u <= 0xFE2Fu) return true;
    return false;
}

static uint64_t width_key(unsigned int font_idx, int cls, int pxq, wchar_t ch) {
    return ((uint64_t)(font_idx & 0xFFFFu) << 40) |
           ((uint64_t)(pxq & 0xFFFF) << 24) |
           ((uint64_t)(cls & 0xFF) << 16) |
           (uint64_t)(unsigned short)ch;
}

static unsigned int width_cache_hash(uint64_t key) {
    uint64_t x = key ^ (key >> 33);
    x *= 0xFF51AFD7ED558CCDULL;
    x ^= x >> 33;
    return (unsigned int)x & (unsigned int)(kWidthCacheSize - 1);
}

static bool width_cache_lookup(uint64_t key, int *out_units) {
    unsigned int idx = width_cache_hash(key);
    bool found = false;
    int i;
    AcquireSRWLockShared(&g_width_lock);
    for (i = 0; i < 48; i++) {
        const WidthCacheEntry *e = &g_width_cache[(idx + (unsigned int)i) & (kWidthCacheSize - 1)];
        if (e->key == key) { *out_units = e->units; found = true; break; }
        if (e->key == 0) break;
    }
    ReleaseSRWLockShared(&g_width_lock);
    return found;
}

static void width_cache_store(uint64_t key, int units) {
    unsigned int idx = width_cache_hash(key);
    int i;
    AcquireSRWLockExclusive(&g_width_lock);
    for (i = 0; i < 96; i++) {
        WidthCacheEntry *e = &g_width_cache[(idx + (unsigned int)i) & (kWidthCacheSize - 1)];
        if (e->key == key || e->key == 0) { e->key = key; e->units = units; break; }
    }
    ReleaseSRWLockExclusive(&g_width_lock);
}

/* DirectWrite advance width in px for 1-2 UTF-16 units, same format as the overlay. */
static float dw_advance_px(const wchar_t *s, int n, float px, int cls) {
    IDWriteTextFormat *fmt;
    IDWriteTextLayout *lay = nullptr;
    float w = -1.0f;
    if (!g_dw_factory || InterlockedCompareExchange(&g_overlay_failed, 0, 0) != 0) return -1.0f;
    fmt = format_for_px(px, cls);
    if (!fmt) return -1.0f;
    if (SUCCEEDED(g_dw_factory->CreateTextLayout(s, (UINT32)n, fmt, 10000.0f, 1024.0f, &lay)) && lay) {
        DWRITE_TEXT_METRICS tm;
        if (SUCCEEDED(lay->GetMetrics(&tm)) && tm.width >= 0.0f) w = tm.width;
        lay->Release();
    }
    return w;
}

/* Engine raw glyph units per DirectWrite pixel for this measurement font.
 * The sample for header styles (cls 1) is uppercase only: the native header
 * VF3 font has wide capitals but very narrow lowercase/digits, so a mixed
 * sample would calibrate Cyrillic capitals ~40% too narrow (visible in the
 * pause header box).  Body styles use the mixed sample. */
static float width_calibration(unsigned int font_idx, float px, int cls) {
    static const wchar_t kSampleMixed[] =
        L"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789";
    static const wchar_t kSampleCaps[] = L"ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    const wchar_t *kSample = (cls == 1) ? kSampleCaps : kSampleMixed;
    int pxq = (int)(px * 100.0f + 0.5f);
    int i, n = (int)wcslen(kSample);
    bool found = false;
    float k = 0.0f;
    int engine_units = 0;

    AcquireSRWLockShared(&g_width_lock);
    for (i = 0; i < g_width_cal_count; i++) {
        if (g_width_cal[i].font_idx == font_idx && g_width_cal[i].cls == cls &&
            g_width_cal[i].pxq == pxq) {
            k = g_width_cal[i].k;
            found = true;
            break;
        }
    }
    ReleaseSRWLockShared(&g_width_lock);
    if (found) return k;

    if (!g_glyph_lookup) return 0.0f;
    for (i = 0; i < n; i++) {
        int adv = 0, cursor = 0;
        int g = g_glyph_lookup(kSample[i], kSample[i + 1], &adv, &cursor, (int)font_idx);
        if (g >= 0) engine_units += cursor;
    }
    {
        float dw = dw_advance_px(kSample, n, px, cls);
        if (dw > 1.0f && engine_units > 0) k = (float)engine_units / dw;
    }
    AcquireSRWLockExclusive(&g_width_lock);
    if (g_width_cal_count < kWidthCalSize) {
        g_width_cal[g_width_cal_count].font_idx = font_idx;
        g_width_cal[g_width_cal_count].cls = cls;
        g_width_cal[g_width_cal_count].pxq = pxq;
        g_width_cal[g_width_cal_count].k = k;
        g_width_cal_count++;
    }
    ReleaseSRWLockExclusive(&g_width_lock);
    if (InterlockedIncrement(&g_width_cal_logged) <= 12) {
        sr4_log(SR4_LOG_INFO,
                "unicode: width calibration font=%u cls=%d pxq=%d engine_units=%d kx10000=%d",
                font_idx, cls, pxq, engine_units, (int)(k * 10000.0f + 0.5f));
    }
    return k;
}

/* Engine raw advance units for one non-ASCII code unit, or -1 -> original. */
static int unicode_advance_units(int style, unsigned int font_idx, wchar_t cur_in, wchar_t next_in) {
    float px, k, w;
    int cls = 0, pxq, units;
    uint64_t key;
    wchar_t buf[2];
    wchar_t cur = cur_in, next = next_in;
    int n = 1;

    if (engine_lang_index() != 0) {
        cur = decode_glyph(cur);
        next = decode_glyph(next);
    }
    if (wc_is_zero_width(cur)) return 0;
    if (cur >= 0xDC00u && cur <= 0xDFFFu) return 0; /* low surrogate: counted on high */
    if (cur >= 0xD800u && cur <= 0xDBFFu) {
        if (next >= 0xDC00u && next <= 0xDFFFu) {
            buf[0] = cur;
            buf[1] = next;
            n = 2;
        } else {
            buf[0] = (wchar_t)0xFFFD; /* overlay replaces lone surrogates */
        }
    } else {
        buf[0] = cur;
    }
    px = font_px_for_style(style, &cls);
    pxq = (int)(px * 100.0f + 0.5f);
    key = width_key(font_idx, cls, pxq, cur);
    if (width_cache_lookup(key, &units)) return units;
    k = width_calibration(font_idx, px, cls);
    if (!(k > 0.0f)) return -1;
    w = dw_advance_px(buf, n, px, cls);
    if (!(w >= 0.0f)) return -1;
    units = (int)(w * k + 0.5f);
    if (units < 0) units = 0;
    if (w > 0.0f && units == 0) units = 1; /* visible glyph must not collapse to zero */
    width_cache_store(key, units);
    return units;
}

static bool __fastcall measure_pair_hook(int *out, wchar_t cur, wchar_t next, int style) {
    if (out && (unsigned int)cur >= 0x80u &&
        InterlockedCompareExchange(&g_width_ready, 0, 0) != 0 &&
        InterlockedCompareExchange(&g_overlay_failed, 0, 0) == 0 && g_style_to_font) {
        int font_idx = g_style_to_font(style);
        if (font_idx != -1) {
            int u;
            if (engine_lang_index() != 0 && char_is_native((unsigned int)cur, next, font_idx))
                return g_orig_measure_pair(out, cur, next, style);
            u = unicode_advance_units(style, (unsigned int)font_idx, cur, next);
            if (u >= 0) {
                *out = u;
                return true;
            }
        }
    }
    return g_orig_measure_pair(out, cur, next, style);
}

static bool __fastcall measure_string_hook(int *out, int style, const wchar_t *s,
                                           int start, int limit) {
    const wchar_t *p;
    int font_idx, count, total = 0;
    bool has_wide = false;

    if (!out || !s || start < 0 ||
        InterlockedCompareExchange(&g_width_ready, 0, 0) == 0 ||
        InterlockedCompareExchange(&g_overlay_failed, 0, 0) != 0 || !g_style_to_font) {
        return g_orig_measure_string(out, style, s, start, limit);
    }
    p = s + start;
    for (count = 0; count < limit && p[count] != 0; count++) {
        if ((unsigned int)p[count] >= 0x80u) { has_wide = true; break; }
    }
    if (!has_wide) return g_orig_measure_string(out, style, s, start, limit);

    font_idx = g_style_to_font(style);
    *out = 0;
    if (font_idx == -1) return true;
    if (engine_lang_index() != 0) {
        /* Official language: all-native runs keep the engine's own widths. */
        int i;
        bool non_native = false;
        for (i = 0; i < limit && p[i] != 0; i++) {
            unsigned int c = (unsigned int)p[i];
            wchar_t next = (i + 1 < limit) ? p[i + 1] : 0;
            if (c >= 0x80u && !char_is_native(c, next, font_idx)) { non_native = true; break; }
        }
        if (!non_native) return g_orig_measure_string(out, style, s, start, limit);
    }
    for (count = 0; count < limit && p[count] != 0; count++) {
        wchar_t cur = p[count];
        wchar_t next = p[count + 1];
        if ((unsigned int)cur >= 0x80u &&
            (engine_lang_index() == 0 || !char_is_native((unsigned int)cur, next, font_idx))) {
            int u = unicode_advance_units(style, (unsigned int)font_idx, cur, next);
            if (u >= 0) {
                total += u;
                if (cur >= 0xD800u && cur <= 0xDBFFu && next >= 0xDC00u && next <= 0xDFFFu &&
                    count + 1 < limit)
                    count++;
                continue;
            }
        }
        {
            int adv = 0, cursor = 0;
            g_glyph_lookup(cur, next, &adv, &cursor, font_idx);
            total += cursor;
        }
    }
    *out = total;
    return true;
}

bool format_supported(int fmt) {
    return fmt == (int)DXGI_FORMAT_B8G8R8A8_UNORM ||
           fmt == (int)DXGI_FORMAT_B8G8R8A8_UNORM_SRGB ||
           fmt == (int)DXGI_FORMAT_R8G8B8A8_UNORM ||
           fmt == (int)DXGI_FORMAT_R8G8B8A8_UNORM_SRGB;
}

void release_targets(void) {
    if (g_stg_read) { g_stg_read->Release(); g_stg_read = nullptr; }
    if (g_stg_write) { g_stg_write->Release(); g_stg_write = nullptr; }
    if (g_dib_dc) {
        if (g_dib_old) { SelectObject(g_dib_dc, g_dib_old); g_dib_old = nullptr; }
        if (g_dib_bmp) { DeleteObject(g_dib_bmp); g_dib_bmp = nullptr; }
        DeleteDC(g_dib_dc);
        g_dib_dc = nullptr;
    }
    g_dib_bits = nullptr;
    g_ov_w = 0;
    g_ov_h = 0;
    g_ov_format = 0;
}

bool ensure_targets(int w, int h, int fmt) {
    D3D11_TEXTURE2D_DESC td;
    BITMAPINFO bmi;
    void *bits = nullptr;
    if (w <= 0 || h <= 0 || w > 16384 || h > 16384) return false;
    if (g_stg_read && g_stg_write && g_dib_bits && g_ov_w == w && g_ov_h == h &&
        g_ov_format == fmt) {
        return true;
    }
    release_targets();
    memset(&bmi, 0, sizeof(bmi));
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = w;
    bmi.bmiHeader.biHeight = -h; /* top-down */
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    g_dib_dc = CreateCompatibleDC(nullptr);
    if (!g_dib_dc) return false;
    g_dib_bmp = CreateDIBSection(g_dib_dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
    if (!g_dib_bmp || !bits) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateDIBSection failed (err %lu)",
                (unsigned long)GetLastError());
        release_targets();
        return false;
    }
    g_dib_bits = bits;
    g_dib_old = (HBITMAP)SelectObject(g_dib_dc, g_dib_bmp);

    memset(&td, 0, sizeof(td));
    td.Width = (UINT)w;
    td.Height = (UINT)h;
    td.MipLevels = 1;
    td.ArraySize = 1;
    td.Format = (DXGI_FORMAT)fmt;
    td.SampleDesc.Count = 1;
    td.Usage = D3D11_USAGE_STAGING;
    td.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    if (FAILED(g_game_dev->CreateTexture2D(&td, nullptr, &g_stg_read)) || !g_stg_read) {
        sr4_log(SR4_LOG_INFO, "unicode: staging read texture creation failed (fmt=%d)", fmt);
        release_targets();
        return false;
    }
    td.CPUAccessFlags = D3D11_CPU_ACCESS_WRITE;
    if (FAILED(g_game_dev->CreateTexture2D(&td, nullptr, &g_stg_write)) || !g_stg_write) {
        sr4_log(SR4_LOG_INFO, "unicode: staging write texture creation failed (fmt=%d)", fmt);
        release_targets();
        return false;
    }
    g_ov_w = w;
    g_ov_h = h;
    g_ov_format = fmt;
    return true;
}

bool init_overlay(IDXGISwapChain *swap) {
    HMODULE d2d_mod = nullptr;
    fn_d2d1_create_factory d2d_create = nullptr;
    D2D1_RENDER_TARGET_PROPERTIES rtprops;
    HRESULT hr = E_FAIL;

    if (g_d2d_tried) return g_d2d_ready;
    g_d2d_tried = true;
    d2d_mod = LoadLibraryW(L"d2d1.dll");
    if (d2d_mod) d2d_create = (fn_d2d1_create_factory)(void *)GetProcAddress(d2d_mod, "D2D1CreateFactory");
    if (!d2d_create || !ensure_dwrite()) {
        sr4_log(SR4_LOG_INFO, "unicode: Direct2D/DirectWrite not available (d2d=%d dwrite=%d)",
                d2d_create != nullptr, g_dw_factory != nullptr);
        return false;
    }
    hr = d2d_create(D2D1_FACTORY_TYPE_MULTI_THREADED, __uuidof(ID2D1Factory1), nullptr,
                    (void **)&g_d2d_factory);
    if (FAILED(hr) || !g_d2d_factory) {
        sr4_log(SR4_LOG_INFO, "unicode: D2D1CreateFactory failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    hr = swap->GetDevice(__uuidof(ID3D11Device), (void **)&g_game_dev);
    if (FAILED(hr) || !g_game_dev) {
        sr4_log(SR4_LOG_INFO, "unicode: swapchain GetDevice failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    g_game_dev->GetImmediateContext(&g_game_ctx);
    if (!g_game_ctx) {
        sr4_log(SR4_LOG_INFO, "unicode: GetImmediateContext failed");
        return false;
    }
    memset(&rtprops, 0, sizeof(rtprops));
    rtprops.type = D2D1_RENDER_TARGET_TYPE_DEFAULT;
    rtprops.pixelFormat.format = DXGI_FORMAT_B8G8R8A8_UNORM;
    rtprops.pixelFormat.alphaMode = D2D1_ALPHA_MODE_PREMULTIPLIED;
    rtprops.dpiX = 96.0f;
    rtprops.dpiY = 96.0f;
    rtprops.usage = D2D1_RENDER_TARGET_USAGE_NONE;
    rtprops.minLevel = D2D1_FEATURE_LEVEL_DEFAULT;
    hr = g_d2d_factory->CreateDCRenderTarget(&rtprops, &g_dc_rt);
    if (FAILED(hr) || !g_dc_rt) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateDCRenderTarget failed (hr=%08x)", (unsigned)hr);
        return false;
    }
    if (!format_for_px(kBodyPx, 0)) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateTextFormat failed");
        return false;
    }
    g_d2d_ready = true;
    sr4_log(SR4_LOG_INFO, "unicode: Direct2D/DirectWrite overlay ready (DC target + CPU blend)");
    return true;
}

void draw_record(ID2D1RenderTarget *rt, const DrawRec *rec) {
    ID2D1SolidColorBrush *brush = nullptr;
    IDWriteTextFormat *fmt = format_for_px(rec->px, rec->cls);
    D2D1_COLOR_F col;
    D2D1_RECT_F rect;
    float dx = g_dx_body, dy = g_dy_body;
    if (rec->cls == 1) { dx = g_dx_header; dy = g_dy_header; }
    else if (rec->cls == 2) { dx = g_dx_other; dy = g_dy_other; }
    if (!fmt) return;
    col.r = rec->color[0];
    col.g = rec->color[1];
    col.b = rec->color[2];
    col.a = rec->color[3];
    if (FAILED(rt->CreateSolidColorBrush(&col, nullptr, &brush)) || !brush) return;
    rect.left = rec->x + dx;
    rect.top = rec->y + dy;
    rect.right = rect.left + 8192.0f;
    rect.bottom = rect.top + 1024.0f;
    rt->DrawText(rec->text, (UINT32)rec->len, fmt, &rect, brush,
                 D2D1_DRAW_TEXT_OPTIONS_NONE, DWRITE_MEASURING_MODE_NATURAL);
    brush->Release();
}

void push_info_rec(DrawRec *r, float x, float y, const wchar_t *text, int len) {
    r->x = x;
    r->y = y;
    r->px = kInfoPx;
    r->cls = 0;
    r->color[0] = 1.0f;
    r->color[1] = 1.0f;
    r->color[2] = 1.0f;
    r->color[3] = 1.0f;
    r->len = len;
    memcpy(r->text, text, (size_t)len * sizeof(wchar_t));
    r->text[len] = 0;
}

/* Draws the inline friend-list search box (design-space geometry scaled to
 * the real back buffer) into the Direct2D DIB: dark rounded field, thin
 * outline, placeholder (grey) or live query (white) and a caret positioned
 * after the measured text width. */
void draw_search_box(ID2D1RenderTarget *rt, const SearchDraw *sd) {
    float sx, sy, left, top, right, bottom, pad, tleft, tright, ttop;
    D2D1_ROUNDED_RECT rr;
    D2D1_RECT_F tr, cr;
    D2D1_COLOR_F col;
    ID2D1SolidColorBrush *br = nullptr;
    IDWriteTextFormat *fmt;
    const wchar_t *txt;
    int tlen;
    float cx;

    if (!rt || !sd || !sd->active || g_ov_w <= 0 || g_ov_h <= 0) return;
    sx = (float)g_ov_w / 1280.0f;
    sy = (float)g_ov_h / 720.0f;
    left = sd->x * sx;
    top = sd->y * sy;
    right = (sd->x + sd->w) * sx;
    bottom = (sd->y + kSearchBoxH) * sy;
    rr.rect.left = left;
    rr.rect.top = top;
    rr.rect.right = right;
    rr.rect.bottom = bottom;
    rr.radiusX = 4.0f * sy;
    rr.radiusY = 4.0f * sy;

    col.r = 0.04f; col.g = 0.04f; col.b = 0.05f; col.a = 0.78f;
    if (SUCCEEDED(rt->CreateSolidColorBrush(&col, nullptr, &br)) && br) {
        rt->FillRoundedRectangle(&rr, br);
        br->Release();
        br = nullptr;
    }
    col.r = 0.72f; col.g = 0.72f; col.b = 0.78f; col.a = 0.85f;
    if (SUCCEEDED(rt->CreateSolidColorBrush(&col, nullptr, &br)) && br) {
        rt->DrawRoundedRectangle(&rr, br, 1.5f, nullptr);
        br->Release();
        br = nullptr;
    }

    fmt = format_for_px(kSearchPx, 2);
    if (!fmt) return;
    pad = 10.0f * sx;
    tleft = left + pad;
    tright = right - pad;
    ttop = top + (bottom - top - kSearchPx * 1.32f * sy) * 0.5f;
    tr.left = tleft; tr.top = ttop; tr.right = tright; tr.bottom = bottom;

    txt = sd->has_query ? sd->text : sd->placeholder;
    tlen = sd->has_query ? sd->qlen : (int)wcslen(sd->placeholder);

    /* Text (placeholder grey, typed query white). */
    col.r = 1.0f; col.g = 1.0f; col.b = 1.0f; col.a = sd->has_query ? 1.0f : 0.55f;
    if (SUCCEEDED(rt->CreateSolidColorBrush(&col, nullptr, &br)) && br) {
        rt->DrawText(txt, (UINT32)tlen, fmt, &tr, br, D2D1_DRAW_TEXT_OPTIONS_NONE,
                     DWRITE_MEASURING_MODE_NATURAL);
        br->Release();
        br = nullptr;
    }

    /* Caret just after the measured text width. */
    cx = tleft;
    if (g_dw_factory) {
        IDWriteTextLayout *lay = nullptr;
        if (SUCCEEDED(g_dw_factory->CreateTextLayout(txt, (UINT32)tlen, fmt, 10000.0f, 64.0f, &lay)) && lay) {
            DWRITE_TEXT_METRICS tm;
            if (SUCCEEDED(lay->GetMetrics(&tm))) cx += tm.width;
            lay->Release();
        }
    }
    if (cx > tright - 2.0f) cx = tright - 2.0f;
    col.r = 1.0f; col.g = 1.0f; col.b = 1.0f; col.a = 0.9f;
    if (SUCCEEDED(rt->CreateSolidColorBrush(&col, nullptr, &br)) && br) {
        cr.left = cx;
        cr.top = ttop + 1.0f * sy;
        cr.right = cx + 1.5f * sx;
        cr.bottom = ttop + kSearchPx * 1.25f * sy;
        rt->FillRectangle(&cr, br);
        br->Release();
    }
}

void draw_overlay(IDXGISwapChain *swap) {
    int n = 0, i;
    SearchDraw sd;
    bool search_active = false;
    ID3D11Texture2D *bb = nullptr;
    D3D11_TEXTURE2D_DESC bd;
    RECT rc;
    HRESULT hr = E_FAIL, end_hr = S_OK;
    int y0, y1, rb_swap;
    D3D11_MAPPED_SUBRESOURCE mr, mw;

    memset(&sd, 0, sizeof(sd));
    AcquireSRWLockExclusive(&g_q_lock);
    if (g_q_count > 0) {
        n = g_q_count;
        memcpy(g_draw_local, g_queue, (size_t)n * sizeof(DrawRec));
        g_q_count = 0;
    }
    ReleaseSRWLockExclusive(&g_q_lock);
    /* Append the persistent pause CO-OP info/help lines, if set: optional
     * description (first line) + key legend (second line / only line). */
    {
        wchar_t info[kMaxText];
        int info_len = 0;
        AcquireSRWLockShared(&g_info_lock);
        info_len = g_info_len;
        if (info_len > 0 && info_len < kMaxText) {
            memcpy(info, g_info_text, (size_t)(info_len + 1) * sizeof(wchar_t));
        } else {
            info_len = 0;
        }
        ReleaseSRWLockShared(&g_info_lock);
        if (info_len > 0) {
            int nl = -1, k;
            for (k = 0; k < info_len; k++) {
                if (info[k] == L'\n') { nl = k; break; }
            }
            if (nl >= 0) {
                if (nl > 0 && n < kMaxRecords) {
                    push_info_rec(&g_draw_local[n++], kInfoDescX, kInfoDescY, info, nl);
                }
                if (info_len - nl - 1 > 0 && n < kMaxRecords) {
                    push_info_rec(&g_draw_local[n++], kInfoHintX, kInfoHintY,
                                  info + nl + 1, info_len - nl - 1);
                }
            } else if (n < kMaxRecords) {
                push_info_rec(&g_draw_local[n++], kInfoDescX, kInfoDescY, info, info_len);
            }
        }
    }
    /* Snapshot the inline search box state (drawn over the friend list). */
    AcquireSRWLockShared(&g_search_lock);
    if (g_search.active) {
        int qn = g_search.qlen;
        if (qn < 0) qn = 0;
        if (qn > kSearchMax) qn = kSearchMax;
        search_active = true;
        sd.active = true;
        sd.x = g_search.x;
        sd.y = g_search.y;
        sd.w = g_search.w;
        sd.has_query = qn > 0;
        sd.qlen = qn;
        memcpy(sd.text, g_search.query, (size_t)qn * sizeof(wchar_t));
        sd.text[qn] = 0;
        wcsncpy(sd.placeholder, g_search.placeholder, kSearchPlaceholderMax - 1);
        sd.placeholder[kSearchPlaceholderMax - 1] = 0;
    }
    ReleaseSRWLockShared(&g_search_lock);
    if (n == 0 && !search_active) return;

    if (!g_d2d_ready && !init_overlay(swap)) {
        InterlockedExchange(&g_overlay_failed, 1);
        return;
    }
    hr = swap->GetBuffer(0, __uuidof(ID3D11Texture2D), (void **)&bb);
    if (FAILED(hr) || !bb) {
        if (InterlockedExchange(&g_blend_error_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: GetBuffer(ID3D11Texture2D) failed (hr=%08x)", (unsigned)hr);
        }
        return;
    }
    bb->GetDesc(&bd);
    if (!format_supported((int)bd.Format)) {
        if (InterlockedExchange(&g_blend_error_logged, 2) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: unsupported back-buffer format %d; overlay disabled",
                    (int)bd.Format);
        }
        InterlockedExchange(&g_overlay_failed, 1);
        bb->Release();
        return;
    }
    if (!ensure_targets((int)bd.Width, (int)bd.Height, (int)bd.Format)) {
        InterlockedExchange(&g_overlay_failed, 1);
        bb->Release();
        return;
    }

    /* 1) Rasterise all queued runs into the transparent BGRA DIB. */
    memset(g_dib_bits, 0, (size_t)g_ov_w * (size_t)g_ov_h * 4u);
    rc.left = 0;
    rc.top = 0;
    rc.right = g_ov_w;
    rc.bottom = g_ov_h;
    hr = g_dc_rt->BindDC(g_dib_dc, &rc);
    if (FAILED(hr) && InterlockedExchange(&g_blend_error_logged, 3) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: DCRenderTarget BindDC failed (hr=%08x)", (unsigned)hr);
    }
    g_dc_rt->SetDpi(96.0f, 96.0f);
    g_dc_rt->SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
    g_dc_rt->BeginDraw();
    for (i = 0; i < n; i++) draw_record(g_dc_rt, &g_draw_local[i]);
    if (search_active) draw_search_box(g_dc_rt, &sd);
    end_hr = g_dc_rt->EndDraw();
    if (FAILED(end_hr) && InterlockedExchange(&g_blend_error_logged, 4) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: DCRenderTarget EndDraw failed (hr=%08x)", (unsigned)end_hr);
    }

    /* 2) Alpha-blend the DIB rows that can contain text onto the back buffer. */
    y0 = g_ov_h;
    y1 = -1;
    for (i = 0; i < n; i++) {
        const DrawRec *r = &g_draw_local[i];
        float dy = g_dy_body;
        int top, bottom;
        if (r->cls == 1) dy = g_dy_header;
        else if (r->cls == 2) dy = g_dy_other;
        top = (int)(r->y + dy) - 6;
        bottom = (int)(r->y + dy + r->px * 2.0f) + 8;
        if (top < 0) top = 0;
        if (bottom > g_ov_h) bottom = g_ov_h;
        if (top < y0) y0 = top;
        if (bottom > y1) y1 = bottom;
    }
    if (search_active) {
        float sx = (float)g_ov_w / 1280.0f;
        float sy = (float)g_ov_h / 720.0f;
        int top = (int)(sd.y * sy) - 6;
        int bottom = (int)((sd.y + kSearchBoxH) * sy) + 8;
        if (top < 0) top = 0;
        if (bottom > g_ov_h) bottom = g_ov_h;
        if (top < y0) y0 = top;
        if (bottom > y1) y1 = bottom;
        (void)sx;
    }
    if (y1 < y0) { bb->Release(); return; }

    g_game_ctx->CopyResource(g_stg_read, bb);
    memset(&mr, 0, sizeof(mr));
    memset(&mw, 0, sizeof(mw));
    hr = g_game_ctx->Map(g_stg_read, 0, D3D11_MAP_READ, 0, &mr);
    if (FAILED(hr) || !mr.pData) {
        if (InterlockedExchange(&g_blend_error_logged, 5) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: Map(read staging) failed (hr=%08x)", (unsigned)hr);
        }
        bb->Release();
        return;
    }
    hr = g_game_ctx->Map(g_stg_write, 0, D3D11_MAP_WRITE, 0, &mw);
    if (FAILED(hr) || !mw.pData) {
        if (InterlockedExchange(&g_blend_error_logged, 6) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: Map(write staging) failed (hr=%08x)", (unsigned)hr);
        }
        g_game_ctx->Unmap(g_stg_read, 0);
        bb->Release();
        return;
    }
    rb_swap = (bd.Format != DXGI_FORMAT_B8G8R8A8_UNORM && bd.Format != DXGI_FORMAT_B8G8R8A8_UNORM_SRGB);
    {
        size_t row_bytes = (size_t)g_ov_w * 4u;
        int y;
        for (y = 0; y < g_ov_h; y++) {
            const unsigned int *src = (const unsigned int *)((const unsigned char *)mr.pData +
                                                             (size_t)y * mr.RowPitch);
            unsigned int *dst = (unsigned int *)((unsigned char *)mw.pData +
                                                 (size_t)y * mw.RowPitch);
            if (y < y0 || y > y1) {
                memcpy(dst, src, row_bytes);
                continue;
            }
            {
                const unsigned int *ov = (const unsigned int *)((const unsigned char *)g_dib_bits +
                                                                (size_t)y * row_bytes);
                int x;
                for (x = 0; x < g_ov_w; x++) {
                    unsigned int sv = ov[x];
                    unsigned int sa = sv >> 24;
                    unsigned int d = src[x];
                    unsigned int sr, sg, sb, dr, dg, db, ia, r, g, b;
                    if (sa == 0u) { dst[x] = d; continue; }
                    /* DIB / D2D premultiplied BGRA: byte0 B, byte1 G, byte2 R, byte3 A */
                    sb = sv & 0xFFu;
                    sg = (sv >> 8) & 0xFFu;
                    sr = (sv >> 16) & 0xFFu;
                    if (rb_swap) { /* back buffer R8G8B8A8: byte0 R, byte1 G, byte2 B */
                        dr = d & 0xFFu;
                        dg = (d >> 8) & 0xFFu;
                        db = (d >> 16) & 0xFFu;
                    } else {       /* back buffer B8G8R8A8: byte0 B, byte1 G, byte2 R */
                        db = d & 0xFFu;
                        dg = (d >> 8) & 0xFFu;
                        dr = (d >> 16) & 0xFFu;
                    }
                    if (sa >= 255u) {
                        r = sr; g = sg; b = sb;
                    } else {
                        ia = 255u - sa;
                        r = sr + (dr * ia + 127u) / 255u;
                        g = sg + (dg * ia + 127u) / 255u;
                        b = sb + (db * ia + 127u) / 255u;
                        if (r > 255u) r = 255u;
                        if (g > 255u) g = 255u;
                        if (b > 255u) b = 255u;
                    }
                    if (rb_swap) dst[x] = r | (g << 8) | (b << 16) | (d & 0xFF000000u);
                    else         dst[x] = b | (g << 8) | (r << 16) | (d & 0xFF000000u);
                }
            }
        }
    }
    g_game_ctx->Unmap(g_stg_write, 0);
    g_game_ctx->Unmap(g_stg_read, 0);
    g_game_ctx->CopyResource(bb, g_stg_write);
    bb->Release();
    if (InterlockedIncrement(&g_draw_logged) <= 3) {
        sr4_log(SR4_LOG_INFO, "unicode: overlay drawn (records=%d rows %d..%d buf=%ux%u fmt=%d)",
                n, y0, y1, (unsigned)bd.Width, (unsigned)bd.Height, (int)bd.Format);
    }
}

/* ------------------------------------------------------------ keyboard capture +
 * search state helpers */

bool search_match_wide(const wchar_t *name, int nlen, const wchar_t *query, int qlen) {
    wchar_t un[512], uq[kSearchMax + 2];
    int i, j;
    if (qlen <= 0) return true;
    if (!name || nlen < qlen || nlen <= 0) return false;
    if (qlen > kSearchMax) qlen = kSearchMax;
    if (qlen > (int)(sizeof(uq) / sizeof(uq[0])) - 1) qlen = (int)(sizeof(uq) / sizeof(uq[0])) - 1;
    if (nlen > (int)(sizeof(un) / sizeof(un[0])) - 1) nlen = (int)(sizeof(un) / sizeof(un[0])) - 1;
    for (i = 0; i < nlen; i++) un[i] = name[i];
    un[nlen] = 0;
    for (i = 0; i < qlen; i++) uq[i] = query[i];
    uq[qlen] = 0;
    CharUpperBuffW(un, (DWORD)nlen);
    CharUpperBuffW(uq, (DWORD)qlen);
    for (i = 0; i + qlen <= nlen; i++) {
        for (j = 0; j < qlen; j++) {
            if (un[i + j] != uq[j]) break;
        }
        if (j == qlen) return true;
    }
    return false;
}

void search_copy_placeholder_locked(const char *utf8) {
    int w = 0;
    memset(g_search.placeholder, 0, sizeof(g_search.placeholder));
    if (utf8 && utf8[0]) {
        w = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, g_search.placeholder,
                                kSearchPlaceholderMax);
        if (w <= 0) g_search.placeholder[0] = 0;
        else g_search.placeholder[kSearchPlaceholderMax - 1] = 0;
    }
}

int search_query_utf8_locked(char *out, int cap) {
    int need;
    if (!out || cap <= 0) return 0;
    out[0] = 0;
    if (g_search.qlen <= 0) return 0;
    need = WideCharToMultiByte(CP_UTF8, 0, g_search.query, g_search.qlen, out, cap, nullptr, nullptr);
    if (need < 0) need = 0;
    if (need < cap) out[need] = 0;
    else out[cap - 1] = 0;
    return need;
}

static void search_backspace_locked(void) {
    if (g_search.qlen > 0) {
        g_search.qlen--;
        if (g_search.qlen > 0 && g_search.query[g_search.qlen] >= 0xDC00 &&
            g_search.query[g_search.qlen] <= 0xDFFF) {
            g_search.qlen--;
        }
        g_search.query[g_search.qlen] = 0;
        g_search.revision++;
    }
}

/* Runs on the raw-input window thread: allocation-free, no file I/O. */
static void search_handle_raw_key(unsigned vk, unsigned make, unsigned flags, unsigned msg) {
    int down = (msg == WM_KEYDOWN || msg == WM_SYSKEYDOWN);
    int up = (msg == WM_KEYUP || msg == WM_SYSKEYUP);
    int e0 = (flags & RI_KEY_E0) != 0;
    if (!down && !up) return;
    vk &= 0xFFu;
    make &= 0xFFu;
    switch (vk) {
    case VK_SHIFT:
        if (make == 0x36) g_mods.rshift = down ? 1 : 0;
        else g_mods.lshift = down ? 1 : 0;
        return;
    case VK_LSHIFT: g_mods.lshift = down ? 1 : 0; return;
    case VK_RSHIFT: g_mods.rshift = down ? 1 : 0; return;
    case VK_CONTROL:
        if (e0) g_mods.rctrl = down ? 1 : 0; else g_mods.lctrl = down ? 1 : 0;
        return;
    case VK_LCONTROL: g_mods.lctrl = down ? 1 : 0; return;
    case VK_RCONTROL: g_mods.rctrl = down ? 1 : 0; return;
    case VK_MENU:
        if (e0) g_mods.ralt = down ? 1 : 0; else g_mods.lalt = down ? 1 : 0;
        return;
    case VK_LMENU: g_mods.lalt = down ? 1 : 0; return;
    case VK_RMENU: g_mods.ralt = down ? 1 : 0; return;
    case VK_CAPITAL: if (down) g_mods.caps ^= 1; return;
    default: break;
    }
    if (!down) return;
    if (InterlockedCompareExchange(&g_search.active, 0, 0) == 0) return;
    /* Only capture while a window of this process is in the foreground
     * (the Steam overlay / shell dialogs take focus when they are open). */
    {
        DWORD fgpid = 0, fg_tid = 0;
        HWND fg = GetForegroundWindow();
        fg_tid = fg ? GetWindowThreadProcessId(fg, &fgpid) : 0;
        if (!fg || !fg_tid || fgpid != GetCurrentProcessId()) return;
        if (g_mods.lctrl || g_mods.rctrl || g_mods.lalt || g_mods.ralt) return;
        if (vk == VK_BACK) {
            AcquireSRWLockExclusive(&g_search_lock);
            search_backspace_locked();
            ReleaseSRWLockExclusive(&g_search_lock);
            return;
        }
        {
            unsigned char ks[256];
            wchar_t buf[8];
            int rc, i;
            memset(ks, 0, sizeof(ks));
            if (g_mods.lshift || g_mods.rshift) {
                ks[VK_SHIFT] = ks[VK_LSHIFT] = ks[VK_RSHIFT] = 0x80;
            }
            if (g_mods.caps) ks[VK_CAPITAL] = 0x01;
            rc = ToUnicodeEx((UINT)vk, (UINT)make, ks, buf, 8, 0, GetKeyboardLayout(fg_tid));
            if (rc <= 0) return;
            AcquireSRWLockExclusive(&g_search_lock);
            for (i = 0; i < rc; i++) {
                wchar_t ch = buf[i];
                if (ch < 0x20 || ch == 0x7F) continue;
                if (ch >= 0xDC00 && ch <= 0xDFFF) continue; /* lone low surrogate */
                if (ch >= 0xD800 && ch <= 0xDBFF) {
                    if (i + 1 < rc && buf[i + 1] >= 0xDC00 && buf[i + 1] <= 0xDFFF &&
                        g_search.qlen + 2 <= kSearchMax) {
                        g_search.query[g_search.qlen++] = ch;
                        g_search.query[g_search.qlen++] = buf[i + 1];
                        g_search.query[g_search.qlen] = 0;
                        g_search.revision++;
                    }
                    i++;
                    continue;
                }
                if (g_search.qlen + 1 <= kSearchMax) {
                    g_search.query[g_search.qlen++] = ch;
                    g_search.query[g_search.qlen] = 0;
                    g_search.revision++;
                }
            }
            ReleaseSRWLockExclusive(&g_search_lock);
        }
    }
}

LRESULT CALLBACK ri_wnd_proc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    (void)wParam;
    if (msg == WM_INPUT) {
        RAWINPUT ri;
        UINT size = sizeof(ri);
        UINT got;
        got = GetRawInputData((HRAWINPUT)lParam, RID_INPUT, &ri, &size, sizeof(RAWINPUTHEADER));
        if (got != (UINT)-1 && got != 0 && ri.header.dwType == RIM_TYPEKEYBOARD) {
            search_handle_raw_key(ri.data.keyboard.VKey, ri.data.keyboard.MakeCode,
                                  ri.data.keyboard.Flags, ri.data.keyboard.Message);
        }
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}

DWORD WINAPI kb_thread_proc(LPVOID) {
    HMODULE hm = nullptr;
    WNDCLASSEXW wc;
    HWND hwnd;
    RAWINPUTDEVICE rid;
    MSG msg;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                            GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCWSTR)(const void *)&ri_wnd_proc, &hm)) {
        hm = nullptr;
    }
    memset(&wc, 0, sizeof(wc));
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = ri_wnd_proc;
    wc.hInstance = hm;
    wc.lpszClassName = L"Sr4FixSearchInputWnd";
    if (!RegisterClassExW(&wc) && GetLastError() != ERROR_CLASS_ALREADY_EXISTS) {
        sr4_log(SR4_LOG_INFO, "unicode: RegisterClassEx(search raw input) failed (err %lu)",
                (unsigned long)GetLastError());
        InterlockedExchange(&g_ri_thread_started, 0);
        return 1;
    }
    hwnd = CreateWindowExW(0, wc.lpszClassName, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, hm, nullptr);
    if (!hwnd) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateWindowEx(search raw input) failed (err %lu)",
                (unsigned long)GetLastError());
        InterlockedExchange(&g_ri_thread_started, 0);
        return 1;
    }
    memset(&rid, 0, sizeof(rid));
    rid.usUsagePage = 0x01;
    rid.usUsage = 0x06;
    rid.dwFlags = RIDEV_INPUTSINK;
    rid.hwndTarget = hwnd;
    if (!RegisterRawInputDevices(&rid, 1, sizeof(rid))) {
        sr4_log(SR4_LOG_INFO, "unicode: RegisterRawInputDevices(keyboard) failed (err %lu)",
                (unsigned long)GetLastError());
        InterlockedExchange(&g_ri_thread_started, 0);
        return 1;
    }
    sr4_log(SR4_LOG_INFO, "unicode: search keyboard raw input registered (thread %lu)",
            (unsigned long)GetCurrentThreadId());
    while (GetMessageW(&msg, nullptr, 0, 0) > 0) {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    sr4_log(SR4_LOG_INFO, "unicode: search raw input thread loop ended");
    InterlockedExchange(&g_ri_thread_started, 0);
    return 0;
}

void ensure_kb_hook(void) {
    HANDLE th;
    if (InterlockedCompareExchange(&g_ri_thread_started, 1, 0) != 0) return;
    th = CreateThread(nullptr, 0, kb_thread_proc, nullptr, 0, nullptr);
    if (!th) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateThread(search raw input) failed (err %lu)",
                (unsigned long)GetLastError());
        InterlockedExchange(&g_ri_thread_started, 0);
        return;
    }
    CloseHandle(th);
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
        if (needs_overlay_for_style(style, s, count)) {
            wchar_t buf[kMaxText];
            int n = prepare_overlay_text(s, count, buf, kMaxText);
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
                    if (InterlockedIncrement(&g_hook_logged) <= 16) {
                        char uhex[192];
                        int hlen = 0, k;
                        uhex[0] = 0;
                        for (k = 0; k < n && k < 16; k++) {
                            int w = sprintf(uhex + hlen, " %04x", (unsigned)(unsigned short)buf[k]);
                            if (w <= 0 || hlen + w >= (int)sizeof(uhex) - 1) break;
                            hlen += w;
                        }
                        sr4_log(SR4_LOG_DEBUG,
                                "unicode: hook#%d style=%d cls=%d px=%d at %d,%d len=%d col=%d,%d,%d,%d%s",
                                (int)g_hook_logged, style, cls, (int)(px + 0.5f), (int)x, (int)y, n,
                                (int)(color[0] * 255.0f + 0.5f), (int)(color[1] * 255.0f + 0.5f),
                                (int)(color[2] * 255.0f + 0.5f), (int)(color[3] * 255.0f + 0.5f), uhex);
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

extern "C" void sr4_unicode_set_info_utf8(const char *utf8) {
    wchar_t raw[kMaxText];
    wchar_t clean[kMaxText];
    int m = 0;
    if (utf8 && utf8[0]) {
        int w = MultiByteToWideChar(CP_UTF8, 0, utf8, -1, raw, kMaxText);
        if (w > 1) m = prepare_text(raw, w - 1, clean, kMaxText);
    }
    if (m < 0) m = 0;
    if (m == 0) clean[0] = 0;
    AcquireSRWLockExclusive(&g_info_lock);
    if (m > 0) memcpy(g_info_text, clean, (size_t)m * sizeof(wchar_t));
    g_info_text[m] = 0;
    g_info_len = m;
    ReleaseSRWLockExclusive(&g_info_lock);
}

extern "C" void sr4_unicode_search_begin(float x, float y, float w, const char *placeholder_utf8) {
    LONG changed = 0;
    AcquireSRWLockExclusive(&g_search_lock);
    g_search.active = 1;
    if (x >= 0.0f && x < 1280.0f && y >= 0.0f && y < 720.0f && w >= 40.0f && w <= 1280.0f) {
        g_search.x = x;
        g_search.y = y;
        g_search.w = w;
    }
    search_copy_placeholder_locked(placeholder_utf8);
    if (g_search.qlen > 0) {
        g_search.qlen = 0;
        g_search.query[0] = 0;
        g_search.revision++;
        changed = 1;
    }
    ReleaseSRWLockExclusive(&g_search_lock);
    (void)changed;
    ensure_kb_hook();
    sr4_log(SR4_LOG_DEBUG, "unicode: search begin at %d,%d w=%d", (int)x, (int)y, (int)w);
}

extern "C" void sr4_unicode_search_show(float x, float y, float w, const char *placeholder_utf8) {
    AcquireSRWLockExclusive(&g_search_lock);
    g_search.active = 1;
    if (x >= 0.0f && x < 1280.0f && y >= 0.0f && y < 720.0f && w >= 40.0f && w <= 1280.0f) {
        g_search.x = x;
        g_search.y = y;
        g_search.w = w;
    }
    if (placeholder_utf8) search_copy_placeholder_locked(placeholder_utf8);
    ReleaseSRWLockExclusive(&g_search_lock);
    ensure_kb_hook();
}

extern "C" void sr4_unicode_search_end(void) {
    LONG changed = 0;
    AcquireSRWLockExclusive(&g_search_lock);
    if (g_search.qlen > 0) {
        g_search.qlen = 0;
        g_search.query[0] = 0;
        g_search.revision++;
        changed = 1;
    }
    if (g_search.active) g_search.active = 0;
    ReleaseSRWLockExclusive(&g_search_lock);
    (void)changed;
}

extern "C" int sr4_unicode_search_revision(void) {
    int r;
    AcquireSRWLockShared(&g_search_lock);
    r = (int)g_search.revision;
    ReleaseSRWLockShared(&g_search_lock);
    return r;
}

extern "C" int sr4_unicode_search_has_query(void) {
    int q;
    AcquireSRWLockShared(&g_search_lock);
    q = g_search.qlen > 0 ? 1 : 0;
    ReleaseSRWLockShared(&g_search_lock);
    return q;
}

extern "C" int sr4_unicode_search_query_utf8(char *out, int cap) {
    int n;
    AcquireSRWLockShared(&g_search_lock);
    n = search_query_utf8_locked(out, cap);
    ReleaseSRWLockShared(&g_search_lock);
    return n;
}

extern "C" int sr4_unicode_search_match_utf8(const char *name_utf8) {
    wchar_t q[kSearchMax + 2], name[512];
    int qlen, nlen;
    AcquireSRWLockShared(&g_search_lock);
    qlen = g_search.qlen;
    if (qlen > kSearchMax) qlen = kSearchMax;
    if (qlen > 0) memcpy(q, g_search.query, (size_t)qlen * sizeof(wchar_t));
    q[qlen > 0 ? qlen : 0] = 0;
    ReleaseSRWLockShared(&g_search_lock);
    if (qlen <= 0) return 1;
    if (!name_utf8 || !name_utf8[0]) return 0;
    nlen = MultiByteToWideChar(CP_UTF8, 0, name_utf8, -1, name, 512);
    if (nlen <= 1) return 0;
    /* nlen includes the terminating NUL */
    return search_match_wide(name, nlen - 1, q, qlen) ? 1 : 0;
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
    g_glyph_lookup = (fn_glyph_lookup)(void *)(base + kRvaGlyphLookup);
    g_style_to_font = (fn_style_to_font)(void *)(base + kRvaStyleToFont);
    g_glyph_to_unicode = (fn_glyph_to_unicode)(void *)(base + kRvaGlyphToUnicode);
    g_orig_measure_pair = (fn_measure_pair)(void *)(base + kRvaMeasurePair);
    g_orig_measure_string = (fn_measure_string)(void *)(base + kRvaMeasureString);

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

    /* Layout width hook for non-ASCII text: text-service slots +0x40/+0x50.
     * The DirectWrite factory is created now (before the first Present) so the
     * layout pass can already measure Unicode text with the overlay's font. */
    if (ensure_dwrite()) {
        void *want_pair = (void *)(base + kRvaMeasurePair);
        void *want_str = (void *)(base + kRvaMeasureString);
        void *cur_pair = nullptr, *cur_str = nullptr;
        memcpy(&cur_pair, base + kRvaTsSlotPair, sizeof(cur_pair));
        memcpy(&cur_str, base + kRvaTsSlotString, sizeof(cur_str));
        if (cur_pair == want_pair) {
            int pair_ok = 0, str_ok = 0;
            if (VirtualProtect(base + kRvaTsSlotPair, sizeof(void *), PAGE_READWRITE, &old_prot)) {
                void *h = (void *)&measure_pair_hook;
                memcpy(base + kRvaTsSlotPair, &h, sizeof(h));
                VirtualProtect(base + kRvaTsSlotPair, sizeof(void *), old_prot, &tmp_prot);
                FlushInstructionCache(GetCurrentProcess(), base + kRvaTsSlotPair, sizeof(void *));
                memcpy(&cur_pair, base + kRvaTsSlotPair, sizeof(cur_pair));
                pair_ok = (cur_pair == h);
            }
            if (cur_str == want_str &&
                VirtualProtect(base + kRvaTsSlotString, sizeof(void *), PAGE_READWRITE, &old_prot)) {
                void *h = (void *)&measure_string_hook;
                memcpy(base + kRvaTsSlotString, &h, sizeof(h));
                VirtualProtect(base + kRvaTsSlotString, sizeof(void *), old_prot, &tmp_prot);
                FlushInstructionCache(GetCurrentProcess(), base + kRvaTsSlotString, sizeof(void *));
                memcpy(&cur_str, base + kRvaTsSlotString, sizeof(cur_str));
                str_ok = (cur_str == h);
            }
            if (pair_ok) {
                InterlockedExchange(&g_width_ready, 1);
                sr4_log(SR4_LOG_INFO,
                        "unicode: width hook active (measure_pair slot 0x%x -> 0x%x%s)",
                        (unsigned)kRvaTsSlotPair, (unsigned)kRvaMeasurePair,
                        str_ok ? ", measure_string" : "");
            } else {
                sr4_log(SR4_LOG_INFO, "unicode: width hook NOT installed (slot write failed at 0x%x)",
                        (unsigned)kRvaTsSlotPair);
            }
        } else {
            sr4_log(SR4_LOG_INFO,
                    "unicode: width hook slot not ready (got %08x, expected %08x); layout widths stay native",
                    (unsigned)((uintptr_t)cur_pair & 0xffffffffu),
                    (unsigned)((uintptr_t)want_pair & 0xffffffffu));
        }
    } else {
        sr4_log(SR4_LOG_INFO, "unicode: width hook disabled (DirectWrite factory unavailable)");
    }

    /* Present hook is installed now (script-load time, outside DllMain). */
    ensure_present_hook();
    if (InterlockedCompareExchange(&g_overlay_failed, 0, 0) == 0) {
        InterlockedExchange(&g_installed, 1);
        sr4_log(SR4_LOG_INFO, "unicode: text callback hook active at rva 0x%x; full-Unicode overlay enabled",
                (unsigned)kRvaTextCbSlot);
        InterlockedExchange(&g_install_busy, 0);
        ensure_kb_hook();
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

extern "C" int sr4_unicode_test_search_match(const unsigned short *name, int name_len,
                                             const unsigned short *query, int query_len) {
    return search_match_wide((const wchar_t *)name, name_len,
                             (const wchar_t *)query, query_len) ? 1 : 0;
}

extern "C" void sr4_unicode_test_search_set(const unsigned short *query, int query_len) {
    int i, n = query_len;
    if (!query || n < 0) n = 0;
    if (n > kSearchMax) n = kSearchMax;
    AcquireSRWLockExclusive(&g_search_lock);
    for (i = 0; i < n; i++) g_search.query[i] = (wchar_t)query[i];
    g_search.qlen = n;
    g_search.query[n] = 0;
    g_search.revision++;
    ReleaseSRWLockExclusive(&g_search_lock);
}

extern "C" int sr4_unicode_test_search_query(unsigned short *out, int cap) {
    int i, n;
    if (!out || cap <= 0) return 0;
    AcquireSRWLockShared(&g_search_lock);
    n = g_search.qlen;
    if (n > cap) n = cap;
    for (i = 0; i < n; i++) out[i] = (unsigned short)g_search.query[i];
    ReleaseSRWLockShared(&g_search_lock);
    return n;
}
#endif
