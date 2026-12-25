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
#include <math.h>

#include "sr4_log.h"
#include "sr4_unicode.h"
extern "C" {
#include "sr4_hooks.h"
#include "sr4_config.h"
#include "sr4_uk_text.h"
#include "sr4_native_font.h"
}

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
const int kMaxFormats = 64;  /* DWrite formats are process-lifetime; 64 covers all sizes/resolutions */

/* ---- ordered layer capture (r130_R2_overlay_research.md §8.2) ----
 * The overlay intercepts non-ASCII text runs and paints them after the engine
 * frame, so it has no draw order relative to the engine's own quads (dialog
 * panels, save_warning black, screen_fade, ...). We hook the document render
 * entry (0xce2070) and the quad/sprite draw (0x5044f0) to capture the engine's
 * quad draws in the same monotonic sequence as the queued text records, then
 * replay the event stream into the DIB at Present: when a quad is reached the
 * DIB batch is flushed and the quad is applied to the already-rasterised
 * overlay pixels inside its screen rectangle (erase for opaque, premultiplied
 * colour-lerp for translucent). Text drawn later is unaffected. */
const unsigned kRvaDocRender = 0xCE2070u;  /* document render entry (doc, dl) */
const unsigned kRvaQuadDraw  = 0x5044F0u;  /* iface+0x48 quad/sprite draw */
const int kDocDepthOffset = 0x5d8;         /* int32 document_depth in doc */
const int kMaxQuads = 512;
const int kMaxDocs  = 64;
const int kOwnerDepth  = -100;             /* owner layer of synthetic info/search */
const int kDialogDepth = -450;             /* doc depth <= this means a dialog is visible */

/* Verified 16-byte prologues (instruction boundaries, no RIP-relative operands).
 * 0xce2070: mov rax,rsp; mov [rax+0x18],rbx; mov [rax+0x20],rdi; push rbp;
 *           lea rbp,[rax-0x5f]
 * 0x5044f0: mov rax,rsp; push rbx; push rbp; push rsi; push rdi; push r14;
 *           sub rsp,0xe0 */
const unsigned char kDocPrologue[16] = {
    0x48, 0x8B, 0xC4, 0x48, 0x89, 0x58, 0x18, 0x48, 0x89, 0x78, 0x20,
    0x55, 0x48, 0x8D, 0x68, 0xA1
};
const unsigned char kQuadPrologue[16] = {
    0x48, 0x8B, 0xC4, 0x53, 0x55, 0x56, 0x57, 0x41, 0x56, 0x48, 0x81, 0xEC,
    0xE0, 0x00, 0x00, 0x00
};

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
const float kInfoRightMargin = 16.0f; /* design px kept clear at the right screen edge */
const float kUiDesignH = 720.0f;      /* logical frame height the constants above target */

/* Layout offsets from the engine's text cell origin to the DirectWrite layout
 * box origin (tuned against engine-drawn ASCII rows). */
float g_dx_body = 0.0f, g_dy_body = -2.0f;
float g_dx_header = 0.0f, g_dy_header = -20.0f;
float g_dx_other = 0.0f, g_dy_other = 0.0f;

/* ---- active VINT clip capture (r131_overlay_clip.md) ----
 * The engine clips VINT children with a D3D11 scissor pushed by 0xCE2B50
 * (clip element) onto a per-document stack: int32 count at doc+0x5D0 and
 * 1-based 16-byte {left,top,right,bottom} entries in back-buffer pixels at
 * doc+16*N (entry 1 = doc+0x10, entry 8 = doc+0x80). For count > 8 the engine
 * stops issuing scissor calls, so entry 8 is the last applied scissor. The
 * callback hooks capture the active scissor per text run / quad; Present
 * replay then applies it, because the engine scissor state is gone by then
 * and the overlay draws after the engine frame. */
const int kDocClipCountOffset = 0x5d0; /* int32 active clip stack count */
const int kDocClipEntryStride = 16;    /* 4 x int32, 1-based; entry N at doc+16*N */
const int kDocClipMax         = 8;     /* engine stops pushing scissor at count>=8 */

enum ClipKind : unsigned char {
    CLIP_NONE  = 0, /* no VINT clip active: draw unclipped */
    CLIP_RECT  = 1, /* draw clipped to l,t,r,b in back-buffer pixels */
    CLIP_EMPTY = 2  /* active clip is empty/disjoint: cull the record */
};

struct ClipInfo {
    int l, t, r, b;      /* back-buffer pixels; meaningful when kind == CLIP_RECT */
    unsigned char kind;
};

struct DrawRec {
    float x;
    float y;
    float px;        /* DirectWrite font size in DIPs (1 DIP = 1 px at 96 dpi) */
    float color[4];  /* straight RGBA 0..1 */
    int   cls;       /* 0 body, 1 header, 2 other (for logging/tuning) */
    int   len;       /* UTF-16 units */
    unsigned int seq;   /* shared monotonic frame event sequence */
    unsigned char flag; /* text_cb_hook flag argument (debug only) */
    unsigned char design; /* 1 = x/y/px are 1280x720 design units (synthetic info) */
    float wrap_w;     /* design-px wrap width for design records; 0 = no wrap */
    ClipInfo clip;   /* active VINT scissor at callback time */
    wchar_t text[kMaxText];
};

struct QuadEvent {
    unsigned int seq;
    float depth;     /* current document depth when the quad was drawn */
    float l, t, r, b;/* screen-space AABB in back-buffer pixels */
    float rgba[4];   /* straight RGBA 0..1 (TLS render colour at draw time) */
    int atlas;       /* ecx argument (-1 = blank) */
    ClipInfo clip;   /* active VINT scissor when quad was drawn */
};

struct DocEvent {
    int depth;       /* *(int *)(doc + 0x5d8) */
    unsigned int start_seq;
    unsigned int end_seq;
};

struct StreamItem {
    double key;
    int kind;        /* 0 text record, 1 quad, 2 synthetic */
    int idx;
};

typedef void (__fastcall *fn_text_cb)(int style, const wchar_t *text, int start,
                                      int count, const void *blockA,
                                      const float *pos, unsigned char flag);
typedef void (__fastcall *fn_doc_render)(void *doc, int a2);
typedef void (__fastcall *fn_quad_draw)(int atlas, const float *q6, const float *pos,
                                        const int *src, const int *cell);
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

/* Ordered layer event capture (guarded by g_q_lock, drained in draw_overlay). */
volatile LONG g_event_seq = 0;      /* shared monotonic text/quad sequence */
QuadEvent g_quads[kMaxQuads];
int g_quad_count = 0;
QuadEvent g_quads_local[kMaxQuads];
DocEvent g_docs[kMaxDocs];
int g_doc_count = 0;
DocEvent g_docs_local[kMaxDocs];
volatile LONG g_layer_hooks_ok = 0;
volatile LONG g_dialog_visible_this_frame = 0;
volatile LONG g_quad_overflow_logged = 0;
volatile LONG g_doc_overflow_logged = 0;
volatile LONG g_quad_logged = 0;
volatile LONG g_frame_events_logged = 0;
__declspec(thread) int t_doc_depth = 0; /* current thread's document depth */
__declspec(thread) int t_doc_nest = 0;  /* doc render nesting depth */
__declspec(thread) void *t_current_doc = nullptr; /* doc being rendered on this thread */
fn_doc_render g_orig_doc_render = nullptr;
fn_quad_draw g_orig_quad_draw = nullptr;

/* Bounded clip diagnostics (SR4_LOG_DEBUG, verbose=1 only): first few clipped
 * text/quad records, first distinct docs seen at text callbacks and first
 * frames with any clip activity. Normal frames log nothing. */
const int kClipTextLogMax  = 24; /* clipped text records per session */
const int kClipQuadLogMax  = 8;  /* clipped quad records per session */
const int kClipDocLogMax   = 16; /* distinct docs seen in text_cb_hook */
const int kClipFrameLogMax = 12; /* frames with non-trivial clip state */
volatile LONG g_clip_text_logged = 0;
volatile LONG g_clip_quad_logged = 0;
volatile LONG g_clip_frame_logged = 0;
SRWLOCK g_clip_doc_lock = SRWLOCK_INIT;
void *g_clip_docs_logged[kClipDocLogMax] = { nullptr };
int g_clip_doc_n = 0;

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
volatile LONG g_uk_raw_overlay_logged = 0;
volatile LONG g_blend_error_logged = 0;

/* ------------------------------------------- ordered layer helpers (pure) */

/* Screen-space AABB of a draw-list cmd 3 quad (0x5044f0). The engine writes
 * the four vertex positions (verified from the disassembly at
 * 0x504732-0x5047d0):
 *   v0 = pos
 *   v1 = pos + (q6[0]*w0 + q6[2], q6[3]*w0 + q6[5])
 *   v2 = pos + (q6[1]*h0 + q6[2], q6[4]*h0 + q6[5])
 *   v3 = v1 + v2 - v0
 * with w0 = (float)cell[0], h0 = (float)cell[1]. */
static void quad_aabb(const float q6[6], const float pos[2], const int cell[2], float out[4]) {
    float w0 = (float)cell[0];
    float h0 = (float)cell[1];
    float ax = q6[0] * w0 + q6[2];
    float ay = q6[3] * w0 + q6[5];
    float bx = q6[1] * h0 + q6[2];
    float by = q6[4] * h0 + q6[5];
    float xs[4], ys[4];
    float l, t, r, b;
    int i;
    xs[0] = pos[0];           ys[0] = pos[1];
    xs[1] = pos[0] + ax;      ys[1] = pos[1] + ay;
    xs[2] = pos[0] + bx;      ys[2] = pos[1] + by;
    xs[3] = pos[0] + ax + bx; ys[3] = pos[1] + ay + by;
    l = r = xs[0];
    t = b = ys[0];
    for (i = 1; i < 4; i++) {
        if (xs[i] < l) l = xs[i];
        if (xs[i] > r) r = xs[i];
        if (ys[i] < t) t = ys[i];
        if (ys[i] > b) b = ys[i];
    }
    out[0] = l;
    out[1] = t;
    out[2] = r;
    out[3] = b;
}

/* Rejects NaN/huge/inverted quad geometry before recording. */
static bool quad_rect_valid(const float rect[4]) {
    int i;
    for (i = 0; i < 4; i++) {
        float v = rect[i];
        if (!(v == v)) return false;
        if (v < -65536.0f || v > 65536.0f) return false;
    }
    if (!(rect[2] > rect[0]) || !(rect[3] > rect[1])) return false;
    return true;
}

static bool quad_args_valid(const float q6[6], const float pos[2], const int cell[2]) {
    int i;
    for (i = 0; i < 6; i++) {
        float v = q6[i];
        if (!(v == v) || v < -1048576.0f || v > 1048576.0f) return false;
    }
    for (i = 0; i < 2; i++) {
        float v = pos[i];
        if (!(v == v) || v < -1048576.0f || v > 1048576.0f) return false;
    }
    if (cell[0] < -65536 || cell[0] > 65536 || cell[1] < -65536 || cell[1] > 65536) return false;
    return true;
}

/* Float AABB -> clamped integer rectangle [left,right) x [top,bottom). */
static void quad_int_rect(const float rect[4], int w, int h, int out[4]) {
    int l = (int)floorf(rect[0]);
    int t = (int)floorf(rect[1]);
    int r = (int)ceilf(rect[2]);
    int b = (int)ceilf(rect[3]);
    if (l < 0) l = 0;
    if (t < 0) t = 0;
    if (r > w) r = w;
    if (b > h) b = h;
    out[0] = l;
    out[1] = t;
    out[2] = r;
    out[3] = b;
}

/* Pure reader for the engine's active VINT scissor stack in a document
 * buffer (0xCE2B50 push). No SEH here so tests can drive it on synthetic
 * buffers; get_active_clip() wraps it with SEH for live documents. */
ClipInfo clip_from_doc_buffer(const void *doc) {
    ClipInfo c = { 0, 0, 0, 0, CLIP_NONE };
    int count, idx;
    const int *rc;
    if (!doc) return c;
    count = *(const int *)((const unsigned char *)doc + kDocClipCountOffset);
    if (count > 0) {
        idx = count <= kDocClipMax ? count : kDocClipMax;
        rc = (const int *)((const unsigned char *)doc +
                           (size_t)idx * kDocClipEntryStride);
        c.l = rc[0];
        c.t = rc[1];
        c.r = rc[2];
        c.b = rc[3];
        c.kind = (c.r > c.l && c.b > c.t) ? CLIP_RECT : CLIP_EMPTY;
    }
    return c;
}

ClipInfo get_active_clip(void *doc) {
    ClipInfo c = { 0, 0, 0, 0, CLIP_NONE };
    if (!doc) return c;
    __try {
        c = clip_from_doc_buffer(doc);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        c.l = c.t = c.r = c.b = 0;
        c.kind = CLIP_NONE; /* fail open to pre-fix behavior */
    }
    return c;
}

/* Reads count + entry index for debug logging only (SEH-safe). */
void read_clip_diag(void *doc, int *out_count, int *out_idx) {
    int count = 0, idx = 0;
    if (doc) {
        __try {
            count = *(const int *)((const unsigned char *)doc + kDocClipCountOffset);
            if (count > 0) idx = count <= kDocClipMax ? count : kDocClipMax;
        } __except (EXCEPTION_EXECUTE_HANDLER) {
            count = 0;
            idx = 0;
        }
    }
    if (out_count) *out_count = count;
    if (out_idx) *out_idx = idx;
}

/* Clips a ClipInfo to the DIB [0,w] x [0,h]. Pure for testability.
 * Returns 0 = cull, 1 = clipped to out[4], 2 = unclipped. */
int clamp_clip_to(const ClipInfo *c, int w, int h, int out[4]) {
    int l, t, r, b;
    if (!c || c->kind == CLIP_NONE) return 2;
    if (c->kind == CLIP_EMPTY) return 0;
    l = c->l; t = c->t; r = c->r; b = c->b;
    if (l < 0) l = 0;
    if (t < 0) t = 0;
    if (r > w) r = w;
    if (b > h) b = h;
    if (r <= l || b <= t) return 0;
    out[0] = l; out[1] = t; out[2] = r; out[3] = b;
    return 1;
}

/* Clips a ClipInfo to the live overlay DIB (g_ov_w/g_ov_h). */
int clamp_clip(const ClipInfo *c, int out[4]) {
    return clamp_clip_to(c, g_ov_w, g_ov_h, out);
}

/* Logs one line the first time a document pointer shows up in a queued text
 * callback (verbose only, bounded to kClipDocLogMax docs per session). */
void log_clip_doc_once(void *doc, int depth, int count, int idx, const ClipInfo *clip,
                       float x, float y, int style) {
    int i, slot = -1;
    if (!doc || !sr4_log_verbose()) return;
    AcquireSRWLockExclusive(&g_clip_doc_lock);
    for (i = 0; i < g_clip_doc_n; i++) {
        if (g_clip_docs_logged[i] == doc) { slot = -2; break; }
    }
    if (slot == -1 && g_clip_doc_n < kClipDocLogMax) {
        slot = g_clip_doc_n;
        g_clip_docs_logged[g_clip_doc_n++] = doc;
    }
    ReleaseSRWLockExclusive(&g_clip_doc_lock);
    if (slot >= 0) {
        sr4_log(SR4_LOG_DEBUG,
                "unicode: clipdoc#%d doc=%p depth=%d count=%d idx=%d kind=%d rect=%d,%d..%d,%d at=%d,%d style=%d",
                slot + 1, doc, depth, count, idx, (int)clip->kind,
                clip->l, clip->t, clip->r, clip->b, (int)x, (int)y, style);
    }
}

/* Applies a quad's colour to premultiplied BGRA overlay DIB pixels (byte0 B,
 * byte1 G, byte2 R, byte3 A) inside [left,right) x [top,bottom). Opaque quads
 * erase the overlay pixels; translucent quads colour-lerp the premultiplied
 * text so it composites under the quad exactly like native text:
 *   C' = (1 - qa) * C + qa * q_rgb * a8      (a8 in 0..255, alpha unchanged) */
static void apply_quad_dib(unsigned int *dib, int w, int h, int left, int top,
                           int right, int bottom, const float rgba[4]) {
    int x, y;
    float qa, qr, qg, qb, f;
    if (!dib || !rgba || w <= 0 || h <= 0) return;
    qa = rgba[3];
    if (!(qa > 0.0f)) return;
    if (qa > 1.0f) qa = 1.0f;
    if (left < 0) left = 0;
    if (top < 0) top = 0;
    if (right > w) right = w;
    if (bottom > h) bottom = h;
    if (right <= left || bottom <= top) return;
    if (qa >= 0.999f) {
        for (y = top; y < bottom; y++) {
            unsigned int *row = dib + (size_t)y * (size_t)w;
            for (x = left; x < right; x++) {
                if ((row[x] >> 24) == 0u) continue;
                row[x] = 0u;
            }
        }
        return;
    }
    qr = rgba[0]; qg = rgba[1]; qb = rgba[2];
    if (!(qr == qr) || qr < 0.0f) qr = 0.0f; if (qr > 1.0f) qr = 1.0f;
    if (!(qg == qg) || qg < 0.0f) qg = 0.0f; if (qg > 1.0f) qg = 1.0f;
    if (!(qb == qb) || qb < 0.0f) qb = 0.0f; if (qb > 1.0f) qb = 1.0f;
    f = 1.0f - qa;
    for (y = top; y < bottom; y++) {
        unsigned int *row = dib + (size_t)y * (size_t)w;
        for (x = left; x < right; x++) {
            unsigned int p = row[x];
            unsigned int a8 = p >> 24;
            float af, b, g, r;
            unsigned int bi, gi, ri;
            if (a8 == 0u) continue;
            af = (float)a8;
            b = (float)(p & 0xFFu) * f + qb * qa * af;
            g = (float)((p >> 8) & 0xFFu) * f + qg * qa * af;
            r = (float)((p >> 16) & 0xFFu) * f + qr * qa * af;
            bi = (unsigned int)(b + 0.5f); if (bi > 255u) bi = 255u;
            gi = (unsigned int)(g + 0.5f); if (gi > 255u) gi = 255u;
            ri = (unsigned int)(r + 0.5f); if (ri > 255u) ri = 255u;
            row[x] = bi | (gi << 8) | (ri << 16) | (a8 << 24);
        }
    }
}

/* Timeline position of synthetic overlay items (info lines + search box).
 * Doc events are in draw order (larger document_depth first). Owner layer is
 * kOwnerDepth (-100): the synthetic items sit just after the last doc with
 * depth >= owner_depth, or just before the first doc if every doc is deeper
 * (screen_fade -200 / dialog -500). Returns 0 when no docs were recorded. */
static int layer_synth_seq(const int *depths, const unsigned int *starts,
                           const unsigned int *ends, int ndocs, int owner_depth,
                           double *out_seq) {
    int i, found = -1;
    if (out_seq) *out_seq = 0.0;
    if (ndocs <= 0 || !depths || !starts || !ends) return 0;
    for (i = 0; i < ndocs; i++) {
        if (depths[i] >= owner_depth) found = i;
    }
    if (out_seq) {
        if (found >= 0) *out_seq = (double)ends[found] + 0.5;
        else *out_seq = (double)starts[0] - 0.5;
    }
    return 1;
}

/* Merges ascending engine record keys, ascending quad keys and synth_total
 * synthetic events at synth_seq into one ascending stream. Returns the number
 * of items written (<= cap). */
static int stream_merge(const double *rec_keys, int nrec, const double *quad_keys, int nquad,
                        int synth_total, double synth_seq, StreamItem *out, int cap) {
    int ri = 0, qi = 0, si = 0, n = 0;
    while ((ri < nrec || qi < nquad || si < synth_total) && n < cap) {
        double rk = ri < nrec ? rec_keys[ri] : 0.0;
        double qk = qi < nquad ? quad_keys[qi] : 0.0;
        double sk = si < synth_total ? synth_seq : 0.0;
        if (ri < nrec && (qi >= nquad || rk <= qk) && (si >= synth_total || rk <= sk)) {
            out[n].key = rk;
            out[n].kind = 0;
            out[n].idx = ri++;
        } else if (qi < nquad && (si >= synth_total || qk <= sk)) {
            out[n].key = qk;
            out[n].kind = 1;
            out[n].idx = qi++;
        } else {
            out[n].key = sk;
            out[n].kind = 2;
            out[n].idx = si++;
        }
        n++;
    }
    return n;
}

/* ------------------------------------------------------------ text queue */

/* Engine language index (RVA 0x1826368): 0 = US (also used for uk/auto-US),
 * >0 = an official language whose le_strings are loaded in its own encoding
 * (Latin-1 for de/fr/es/it, VF3 glyph codes for ru/pl/jp). */
/* True when the built-in Ukrainian localization is selected ([ui]
 * language=uk). It swaps the engine's string tables to UK glyph-code strings
 * drawn by the in-memory patched VF3 fonts (sr4_native_font.c) instead of raw
 * Unicode, so UK runs in the closed glyph-code set are engine-native. */
bool uk_mode() {
    return g_sr4_cfg.ui_language == SR4_LANG_UK;
}

int engine_lang_index(void) {
    if (!g_base) return 0;
    return *(volatile int *)(g_base + kRvaLangIndex);
}

/* True when the engine font lookup resolves this style font id. Style table
 * ids are encoded: negative values (0x80000000 | n) remap through the current
 * language's style-font table to a physical VF3 font slot, so the raw id must
 * be handed to the engine lookup (masking it to its low bits or sign-testing
 * picks an unrelated slot that may not be loaded in this language). The
 * engine's glyph lookup (0xBF8540 -> 0xBE7BE0) dereferences the resolved font
 * object without a NULL check, so every caller must validate here first. */
static bool font_index_valid(int font_idx) {
    if (!g_font_lookup || font_idx == -1) return false;
    return g_font_lookup(font_idx) != nullptr;
}

/* True when the loaded VF3 font can draw this unit natively. Encoded style
 * font ids (negative) are always handled by the overlay: official-language
 * tables feed VF3 glyph codes through them, while mod/dynamic text can carry
 * real Unicode in the same styles, and the overlay's decode_glyph() maps
 * both to true Unicode for DirectWrite; a raw glyph lookup would treat a
 * Cyrillic code point as a JP glyph index.
 * [ui] language=uk runs on engine index 0 (US base) with UK glyph-code strings
 * handled by the patched fonts: a unit in the closed UK glyph-code set is
 * native, any other non-ASCII unit (raw Unicode names etc.) needs the overlay. */
bool char_is_native(unsigned int c, wchar_t next, int font_idx) {
    int adv = 0, cursor = 0;
    if (c < 0x80u) return true;
    if (uk_mode()) return sr4_uk_is_glyph_code(c) != 0;
    if (font_idx < 0 || !g_glyph_lookup || !font_index_valid(font_idx)) return false;
    return g_glyph_lookup((wchar_t)c, next, &adv, &cursor, font_idx) >= 0;
}

/* Maps an engine glyph code back to its real Unicode character. Identity for
 * ASCII, for real Unicode (0x4B69E0 returns the input on a miss) and when no
 * official language is loaded. In UK mode the closed UK glyph-code set maps
 * through sr4_uk_decode_code (new slots 0x80..0x85, ї slots, Cyrillic range,
 * punctuation); other units pass through unchanged. */
wchar_t decode_glyph(wchar_t c) {
    if ((unsigned int)c < 0x80u) return c;
    if (uk_mode()) return (wchar_t)sr4_uk_decode_code((uint32_t)(unsigned short)c);
    if (engine_lang_index() != 0 && g_glyph_to_unicode) return g_glyph_to_unicode(c);
    return c;
}

/* True when every unit of a run is drawable natively by the patched UK
 * fonts: printable ASCII/whitespace or a UK glyph code (sr4_uk_text.h).
 * Units >= 0x80 outside that closed set (raw Unicode names, CJK, emoji) need
 * the DirectWrite overlay. */
bool uk_run_native(const wchar_t *s, int len) {
    int i;
    for (i = 0; i < len; i++) {
        unsigned int c = (unsigned int)s[i];
        if (c == 0) break;
        if (c >= 0x80u && !sr4_uk_is_glyph_code(c)) return false;
    }
    return true;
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

/* Style-aware overlay decision. Under the US base every run with a
 * non-ASCII unit is drawn by the overlay; [ui] language=uk instead keeps runs
 * whose non-ASCII units are all UK glyph codes native and only overlays runs
 * with real Unicode outside that set. When an official language is loaded,
 * runs that the engine's VF3 font can draw natively stay with the engine;
 * only runs containing at least one non-native unit (real-Unicode nicknames,
 * emoji, CJK, symbols missing from the font) are overlaid. */
bool needs_overlay_for_style(int style, const wchar_t *s, int len) {
    int i, font_idx;
    if (!needs_overlay(s, len)) return false;
    if (engine_lang_index() == 0 && !uk_mode()) return true;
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
 * overlay (e.g. a ru/pl/jp UI string with a real-Unicode nickname inside) and
 * for UK runs that fall back to the overlay. */
int prepare_overlay_text(const wchar_t *in, int in_len, wchar_t *out, int cap) {
    wchar_t tmp[kMaxText];
    int n, i;
    if (!in || !out || in_len <= 0 || cap <= 1) return 0;
    if (uk_mode()) {
        n = in_len < kMaxText ? in_len : kMaxText;
        for (i = 0; i < n; i++) tmp[i] = decode_glyph(in[i]);
        return prepare_text(tmp, n, out, cap);
    }
    if (engine_lang_index() != 0 && g_glyph_to_unicode) {
        n = in_len < kMaxText ? in_len : kMaxText;
        for (i = 0; i < n; i++) tmp[i] = g_glyph_to_unicode(in[i]);
        return prepare_text(tmp, n, out, cap);
    }
    return prepare_text(in, in_len, out, cap);
}

bool queue_push(float x, float y, float px, int cls, const float color[4],
                const wchar_t *text, int len, unsigned int seq, unsigned char flag,
                const ClipInfo *clip) {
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
        r->seq = seq;
        r->flag = flag;
        r->design = 0;
        r->wrap_w = 0.0f;
        if (clip) r->clip = *clip;
        else { r->clip.l = 0; r->clip.t = 0; r->clip.r = 0; r->clip.b = 0; r->clip.kind = CLIP_NONE; }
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

/* ------------------------------------------------------------ layer hooks */

/* 0xce2070 (doc, dl): tracks the current document depth per thread and records
 * DocEvent { depth, start_seq, end_seq } on exit. */
void __fastcall doc_render_hook(void *doc, int a2) {
    int prev_depth = t_doc_depth;
    int prev_nest = t_doc_nest;
    void *prev_doc = t_current_doc;
    int depth = 0;
    int slot = -1;
    int overflow = 0;
    unsigned int start_seq = 0;

    __try {
        if (doc) depth = *(const int *)((const unsigned char *)doc + kDocDepthOffset);
        t_doc_depth = depth;
        t_doc_nest = prev_nest + 1;
        t_current_doc = doc;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        depth = 0;
        t_current_doc = nullptr; /* unreadable doc: keep records unclipped */
    }
    if (InterlockedCompareExchange(&g_layer_hooks_ok, 0, 0) != 0) {
        start_seq = (unsigned int)InterlockedCompareExchange(&g_event_seq, 0, 0);
        AcquireSRWLockExclusive(&g_q_lock);
        if (g_doc_count < kMaxDocs) {
            slot = g_doc_count++;
            g_docs[slot].depth = depth;
            g_docs[slot].start_seq = start_seq;
            g_docs[slot].end_seq = start_seq;
        } else {
            overflow = 1;
        }
        ReleaseSRWLockExclusive(&g_q_lock);
        if (overflow && InterlockedExchange(&g_doc_overflow_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: doc event buffer full (%d); extra docs ignored this frame",
                    kMaxDocs);
        }
    }
    if (g_orig_doc_render) g_orig_doc_render(doc, a2);
    if (slot >= 0) {
        unsigned int end_seq = (unsigned int)InterlockedCompareExchange(&g_event_seq, 0, 0);
        AcquireSRWLockExclusive(&g_q_lock);
        if (slot < g_doc_count) g_docs[slot].end_seq = end_seq;
        ReleaseSRWLockExclusive(&g_q_lock);
    }
    t_doc_depth = prev_depth;
    t_doc_nest = prev_nest;
    t_current_doc = prev_doc;
}

/* 0x5044f0 (atlas, q6, pos, src, cell): records every quad draw in the shared
 * text/quad event sequence with its screen AABB, TLS colour and document depth. */
void __fastcall quad_draw_hook(int atlas, const float *q6, const float *pos,
                               const int *src, const int *cell) {
    int log_idx = 0;
    unsigned int log_seq = 0;
    int log_depth = 0, log_atlas = 0;
    float log_rect[4] = { 0, 0, 0, 0 };
    float log_rgba[4] = { 0, 0, 0, 0 };
    int log_qc = 0, log_qc_depth = 0, log_qc_count = 0, log_qc_idx = 0;
    unsigned int log_qc_seq = 0;
    float log_qc_rect[4] = { 0, 0, 0, 0 };
    ClipInfo log_qc_clip = { 0, 0, 0, 0, CLIP_NONE };
    __try {
        if (InterlockedCompareExchange(&g_layer_hooks_ok, 0, 0) != 0 &&
            q6 && pos && cell && quad_args_valid(q6, pos, cell)) {
            float rect[4];
            float rgba[4];
            ClipInfo clip = { 0, 0, 0, 0, CLIP_NONE };
            int valid = 0;
            quad_aabb(q6, pos, cell, rect);
            if (quad_rect_valid(rect)) {
                read_render_color(rgba);
                if (rgba[3] > 0.002f) valid = 1;
            }
            if (valid) {
                unsigned int seq = (unsigned int)InterlockedIncrement(&g_event_seq);
                int depth = t_doc_depth;
                void *qdoc = t_current_doc;
                int overflow = 0, slot = 0, k;
                clip = get_active_clip(qdoc);
                AcquireSRWLockExclusive(&g_q_lock);
                if (g_quad_count < kMaxQuads) {
                    QuadEvent *q = &g_quads[g_quad_count++];
                    q->seq = seq;
                    q->depth = (float)depth;
                    q->l = rect[0];
                    q->t = rect[1];
                    q->r = rect[2];
                    q->b = rect[3];
                    for (k = 0; k < 4; k++) q->rgba[k] = rgba[k];
                    q->atlas = atlas;
                    q->clip = clip;
                    slot = g_quad_count;
                } else {
                    overflow = 1;
                }
                ReleaseSRWLockExclusive(&g_q_lock);
                if (overflow) {
                    if (InterlockedExchange(&g_quad_overflow_logged, 1) == 0) {
                        sr4_log(SR4_LOG_INFO,
                                "unicode: quad event buffer full (%d); extra quads ignored this frame",
                                kMaxQuads);
                    }
                } else if (slot > 0) {
                    int n = (int)InterlockedIncrement(&g_quad_logged);
                    if (n <= 8) {
                        log_idx = n;
                        log_seq = seq;
                        log_depth = depth;
                        log_atlas = atlas;
                        for (k = 0; k < 4; k++) { log_rect[k] = rect[k]; log_rgba[k] = rgba[k]; }
                    }
                    if (clip.kind != CLIP_NONE && sr4_log_verbose()) {
                        LONG cn = InterlockedIncrement(&g_clip_quad_logged);
                        if (cn <= kClipQuadLogMax) {
                            log_qc = (int)cn;
                            log_qc_seq = seq;
                            log_qc_depth = depth;
                            for (k = 0; k < 4; k++) log_qc_rect[k] = rect[k];
                            log_qc_clip = clip;
                            read_clip_diag(qdoc, &log_qc_count, &log_qc_idx);
                        }
                    }
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        log_idx = 0;
        log_qc = 0;
    }
    if (log_qc > 0) {
        sr4_log(SR4_LOG_DEBUG,
                "unicode: clipquad#%d seq=%u depth=%d count=%d idx=%d kind=%d clip=%d,%d..%d,%d rect=%d,%d..%d,%d",
                log_qc, log_qc_seq, log_qc_depth, log_qc_count, log_qc_idx,
                (int)log_qc_clip.kind, log_qc_clip.l, log_qc_clip.t, log_qc_clip.r, log_qc_clip.b,
                (int)log_qc_rect[0], (int)log_qc_rect[1], (int)log_qc_rect[2], (int)log_qc_rect[3]);
    }
    if (log_idx > 0) {
        sr4_log(SR4_LOG_DEBUG,
                "unicode: quad#%d seq=%u depth=%d atlas=%d rect=%d,%d..%d,%d col=%d,%d,%d,%d",
                log_idx, log_seq, log_depth, log_atlas,
                (int)log_rect[0], (int)log_rect[1], (int)log_rect[2], (int)log_rect[3],
                (int)(log_rgba[0] * 255.0f + 0.5f), (int)(log_rgba[1] * 255.0f + 0.5f),
                (int)(log_rgba[2] * 255.0f + 0.5f), (int)(log_rgba[3] * 255.0f + 0.5f));
    }
    if (g_orig_quad_draw) g_orig_quad_draw(atlas, q6, pos, src, cell);
}

/* Verifies the two 16-byte prologues and installs the doc + quad detours.
 * Failure never fails the overlay: the flat post-frame behaviour is kept. */
void install_layer_hooks(unsigned char *base) {
    unsigned char *doc_fn = base + kRvaDocRender;
    unsigned char *quad_fn = base + kRvaQuadDraw;
    int doc_ok = memcmp(doc_fn, kDocPrologue, sizeof(kDocPrologue)) == 0;
    int quad_ok = memcmp(quad_fn, kQuadPrologue, sizeof(kQuadPrologue)) == 0;
    void *tramp = nullptr;
    if (!doc_ok) {
        sr4_log(SR4_LOG_INFO, "unicode: doc hook prologue mismatch; layer occlusion disabled");
    }
    if (!quad_ok) {
        sr4_log(SR4_LOG_INFO, "unicode: quad hook prologue mismatch; layer occlusion disabled");
    }
    if (!doc_ok || !quad_ok) {
        InterlockedExchange(&g_layer_hooks_ok, 0);
        return;
    }
    if (!sr4_hook_install(doc_fn, (void *)&doc_render_hook, (int)sizeof(kDocPrologue),
                          nullptr, &tramp)) {
        sr4_log(SR4_LOG_INFO, "unicode: doc hook install failed; layer occlusion disabled");
        InterlockedExchange(&g_layer_hooks_ok, 0);
        return;
    }
    g_orig_doc_render = (fn_doc_render)tramp;
    tramp = nullptr;
    if (!sr4_hook_install(quad_fn, (void *)&quad_draw_hook, (int)sizeof(kQuadPrologue),
                          nullptr, &tramp)) {
        sr4_log(SR4_LOG_INFO, "unicode: quad hook install failed; layer occlusion disabled");
        InterlockedExchange(&g_layer_hooks_ok, 0);
        return;
    }
    g_orig_quad_draw = (fn_quad_draw)tramp;
    InterlockedExchange(&g_layer_hooks_ok, 1);
    sr4_log(SR4_LOG_INFO, "unicode: layer hooks active (doc=0xce2070 quad=0x5044f0)");
}

/* Classifies a VF3 font object (cell height at +0x16, name at +0x28) and maps
 * it to the DirectWrite pixel size the overlay draws with (0 body, 1 header,
 * 2 other), tuned against live screenshots. Returns 0 when the font object is
 * not resolvable (caller falls back). */
static float font_px_for_font(int font_idx, int *out_cls) {
    const unsigned char *font;
    short cell = 0;
    char name[24];
    *out_cls = 0;
    if (!g_base || !g_font_lookup || font_idx == -1) return 0.0f;
    font = (const unsigned char *)g_font_lookup(font_idx);
    if (!font) return 0.0f;
    memcpy(&cell, font + 0x16, 2);
    memcpy(name, font + 0x28, sizeof(name) - 1);
    name[sizeof(name) - 1] = 0;
    if (!(cell > 4 && cell < 512 && name[0])) return 0.0f;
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

/* Overlay draw size/class for a style: the native renderer 0x2340C0 draws the
 * style's +8 draw font first and then +4 when different, so derive the glyph
 * size from +8 when present and fall back to the +4 measurement font. */
float font_px_for_style(int style, int *out_cls) {
    *out_cls = 0;
    if (g_base) {
        unsigned int count = 0;
        memcpy(&count, g_base + kRvaStyleCount, 4);
        if (count > 0 && count <= 4096) {
            unsigned int si = (unsigned int)style;
            int draw_fi = -1, prim_fi = -1;
            float px;
            if (si >= count) si = 0;
            memcpy(&prim_fi, g_base + kRvaStyleTable + (size_t)si * 12u + 4u, 4);
            memcpy(&draw_fi, g_base + kRvaStyleTable + (size_t)si * 12u + 8u, 4);
            if (draw_fi >= 0 && draw_fi < 4096) {
                px = font_px_for_font(draw_fi, out_cls);
                if (px > 0.0f) return px;
            }
            if (prim_fi >= 0 && prim_fi < 4096) {
                px = font_px_for_font(prim_fi, out_cls);
                if (px > 0.0f) return px;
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
volatile LONG g_fmt_error_logged = 0;

/* Returns the process-lifetime DirectWrite format for (px, cls). Never falls
 * back to a different size: if creation fails or the cache is full the caller
 * receives nullptr (the run is skipped and the failure is logged once) so a
 * wrong-size format can never silently disagree with the width metrics. */
IDWriteTextFormat *format_for_px(float px, int cls) {
    int i, err = 0;
    IDWriteTextFormat *result = nullptr;
    HRESULT hr = E_FAIL;
    if (!g_dw_factory) return nullptr;
    if (!(px == px) || px <= 0.0f || px >= 4096.0f) {
        if (InterlockedExchange(&g_fmt_error_logged, 1) == 0)
            sr4_log(SR4_LOG_INFO, "unicode: invalid DirectWrite font size %.2f (cls %d); run skipped", px, cls);
        return nullptr;
    }
    AcquireSRWLockExclusive(&g_fmt_lock);
    for (i = 0; i < g_fmt_count; i++) {
        float d = g_fmts[i].px - px;
        if (d > -0.01f && d < 0.01f) {
            result = g_fmts[i].fmt;
            break;
        }
    }
    if (!result) {
        if (g_fmt_count >= kMaxFormats) {
            err = 2;
        } else {
            IDWriteTextFormat *fmt = nullptr;
            hr = g_dw_factory->CreateTextFormat(L"Segoe UI", nullptr,
                                                DWRITE_FONT_WEIGHT_NORMAL,
                                                DWRITE_FONT_STYLE_NORMAL,
                                                DWRITE_FONT_STRETCH_NORMAL,
                                                px, L"en-us", &fmt);
            if (FAILED(hr) || !fmt) {
                if (fmt) fmt->Release();
                err = 3;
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
    }
    ReleaseSRWLockExclusive(&g_fmt_lock);
    if (err == 2 && InterlockedExchange(&g_fmt_error_logged, 2) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: DirectWrite format cache full (%d); size %.2f (cls %d) skipped",
                kMaxFormats, px, cls);
    } else if (err == 3 && InterlockedExchange(&g_fmt_error_logged, 3) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: CreateTextFormat failed (hr=%08x) size %.2f cls %d; run skipped",
                (unsigned)hr, px, cls);
    }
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
volatile LONG g_invalid_font_logged = 0;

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

/* 62-bit cache key: font id folded to 12 bits | pxq (16) | cls (2) |
 * cur (16) | next/context (16). Style font ids may be encoded (0x8000000n)
 * and are passed raw, so fold all 32 bits into the 12-bit field instead of
 * masking. Context (the following UTF-16 unit, including the low half of a
 * surrogate pair) is part of the key so kerning/shaping results are never
 * reused for a different pair. 0 is reserved as empty. */
static uint64_t width_key(unsigned int font_idx, int cls, int pxq,
                          wchar_t cur, wchar_t next) {
    unsigned int fk = (font_idx ^ (font_idx >> 12) ^ (font_idx >> 24)) & 0xFFFu;
    uint64_t k = ((uint64_t)fk << 50) |
                 ((uint64_t)(pxq & 0xFFFF) << 34) |
                 ((uint64_t)(cls & 0x3) << 32) |
                 ((uint64_t)(unsigned short)cur << 16) |
                 (uint64_t)(unsigned short)next;
    return k ? k : 1u;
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

/* Engine units and DirectWrite px for the sample characters the engine VF3
 * font actually contains (missing glyphs contribute neither side). */
static float sample_engine_units(unsigned int font_idx, const wchar_t *sample, int n,
                                 wchar_t *used, int cap, int *out_used) {
    int i, ulen = 0;
    float units = 0.0f;
    if (!g_glyph_lookup || !font_index_valid((int)font_idx)) {
        if (used && cap > 0) used[0] = 0;
        if (out_used) *out_used = 0;
        return 0.0f;
    }
    for (i = 0; i < n; i++) {
        int adv = 0, cursor = 0;
        wchar_t next = (i + 1 < n) ? sample[i + 1] : 0;
        int g = g_glyph_lookup(sample[i], next, &adv, &cursor, (int)font_idx);
        if (g >= 0) {
            units += (float)cursor;
            if (ulen < cap - 1) used[ulen++] = sample[i];
        }
    }
    used[ulen] = 0;
    if (out_used) *out_used = ulen;
    return units;
}

/* Engine raw glyph units per DirectWrite pixel for this measurement font.
 * The sample for header styles (cls 1) is uppercase only: the native header
 * VF3 font has wide capitals but very narrow lowercase/digits, so a mixed
 * sample would calibrate Cyrillic capitals ~40% too narrow (visible in the
 * pause header box).  Body/other styles use a mixed sample (upper, lower,
 * digits, common punctuation, Latin diacritics) filtered to the glyphs the
 * measurement font actually contains.  Residual probes log how far the fitted
 * scale is from engine widths for caps/mixed strings (tuning diagnostic). */
static float width_calibration(unsigned int font_idx, float px, int cls) {
    static const wchar_t kSampleMixed[] =
        L"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.,:;!?-/'() "
        L"\u0104\u0106\u0118\u0141\u0143\u00D3\u015A\u0179\u017B"
        L"\u0105\u0107\u0119\u0142\u0144\u00F3\u015B\u017A\u017C";
    static const wchar_t kSampleCaps[] = L"ABCDEFGHIJKLMNOPQRSTUVWXYZ";
    static const wchar_t kProbeCaps[] = L"PAUSE MENU OPTIONS SR4 FIX 123";
    static const wchar_t kProbeMixed[] =
        L"Wczoraj w nocy szybko bieg\u0142em przez \u015Bnieg 0123456789 (test)";
    const wchar_t *kSample = (cls == 1) ? kSampleCaps : kSampleMixed;
    int pxq = (int)(px * 100.0f + 0.5f);
    int i, n = (int)wcslen(kSample);
    bool found = false;
    float k = 0.0f;
    float engine_units = 0.0f;
    float resid_caps = 0.0f, resid_mixed = 0.0f;
    wchar_t used[256];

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

    if (!g_glyph_lookup || !font_index_valid((int)font_idx)) {
        if (InterlockedIncrement(&g_width_cal_logged) <= 12) {
            sr4_log(SR4_LOG_INFO,
                    "unicode: width calibration FAILED (font %u not loaded) cls=%d pxq=%d",
                    font_idx, cls, pxq);
        }
        return 0.0f;
    }
    {
        int un = 0;
        engine_units = sample_engine_units(font_idx, kSample, n, used, 256, &un);
        float dw = un > 0 ? dw_advance_px(used, un, px, cls) : -1.0f;
        if (dw > 1.0f && engine_units > 1.0f) k = engine_units / dw;
        if (k > 0.0f) {
            wchar_t pu[256];
            int pn = 0;
            float e, d;
            e = sample_engine_units(font_idx, kProbeCaps, (int)wcslen(kProbeCaps), pu, 256, &pn);
            d = pn > 0 ? dw_advance_px(pu, pn, px, cls) : -1.0f;
            if (d > 1.0f) resid_caps = e / (d * k);
            e = sample_engine_units(font_idx, kProbeMixed, (int)wcslen(kProbeMixed), pu, 256, &pn);
            d = pn > 0 ? dw_advance_px(pu, pn, px, cls) : -1.0f;
            if (d > 1.0f) resid_mixed = e / (d * k);
        }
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
    if (k <= 0.0f) {
        if (InterlockedIncrement(&g_width_cal_logged) <= 12) {
            sr4_log(SR4_LOG_INFO,
                    "unicode: width calibration FAILED font=%u cls=%d pxq=%d engine_units=%d (sample width unavailable; widths fall back to native)",
                    font_idx, cls, pxq, (int)(engine_units + 0.5f));
        }
    } else if (InterlockedIncrement(&g_width_cal_logged) <= 12) {
        sr4_log(SR4_LOG_INFO,
                "unicode: width calibration font=%u cls=%d pxq=%d engine_units=%d kx10000=%d resid_caps_x1000=%d resid_mixed_x1000=%d",
                font_idx, cls, pxq, (int)(engine_units + 0.5f), (int)(k * 10000.0f + 0.5f),
                (int)(resid_caps * 1000.0f + 0.5f), (int)(resid_mixed * 1000.0f + 0.5f));
    }
    return k;
}

/* Engine raw advance units for one non-ASCII code unit, or -1 -> original.
 * Measures the shaped pair (cur,next) minus isolated next so kerning between
 * the unit and its successor is reflected in the per-unit advance the engine
 * layout passes expect. */
static int unicode_advance_units(int style, unsigned int font_idx, wchar_t cur_in, wchar_t next_in) {
    float px, k, w;
    int cls = 0, pxq, units;
    uint64_t key;
    wchar_t buf[3], single[1], key_next = 0;
    wchar_t cur = cur_in, next = next_in;
    int n = 1, has_ctx = 0;

    (void)style;
    if (!font_index_valid((int)font_idx)) return -1;
    if (uk_mode() || engine_lang_index() != 0) {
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
            key_next = next;
            next = 0;
        } else {
            buf[0] = (wchar_t)0xFFFD; /* overlay replaces lone surrogates */
        }
    } else {
        buf[0] = cur;
        if (next != 0 && (unsigned int)next >= 0x20u &&
            !(next >= 0xD800u && next <= 0xDFFFu) && !wc_is_zero_width(next)) {
            buf[1] = next;
            has_ctx = 1;
            key_next = next;
        }
    }
    px = font_px_for_font((int)font_idx, &cls);
    if (!(px > 0.0f)) { cls = 0; px = kBodyPx; }
    pxq = (int)(px * 100.0f + 0.5f);
    key = width_key(font_idx, cls, pxq, cur, key_next);
    if (width_cache_lookup(key, &units)) return units;
    k = width_calibration(font_idx, px, cls);
    if (!(k > 0.0f)) return -1;
    if (n == 2) {
        w = dw_advance_px(buf, 2, px, cls);
    } else if (has_ctx) {
        float wp = dw_advance_px(buf, 2, px, cls);
        float wn = dw_advance_px(&next, 1, px, cls);
        w = wp;
        if (wp >= 0.0f && wn >= 0.0f) {
            w = wp - wn;
            if (!(w >= 0.0f)) {
                single[0] = buf[0];
                w = dw_advance_px(single, 1, px, cls);
            }
        }
    } else {
        w = dw_advance_px(buf, 1, px, cls);
    }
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
            if (!font_index_valid(font_idx)) {
                /* The style's font slot is not loaded in this language state.
                 * Calling the engine's glyph lookup (or its original
                 * measure_pair with this style) would dereference a NULL VF3
                 * font; missing glyphs measure as zero width instead. */
                if (InterlockedIncrement(&g_invalid_font_logged) <= 8) {
                    sr4_log(SR4_LOG_INFO,
                            "unicode: measure_pair font %d (style %d) not loaded; width 0 (cur=%04x)",
                            font_idx, style, (unsigned)cur);
                }
                *out = 0;
                return true;
            }
            if ((engine_lang_index() != 0 || uk_mode()) &&
                char_is_native((unsigned int)cur, next, font_idx))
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
    int font_idx, count, run_len = 0, total = 0, cls = 0;
    float px, k, w;
    bool has_wide = false;

    if (!out || !s || start < 0 ||
        InterlockedCompareExchange(&g_width_ready, 0, 0) == 0 ||
        InterlockedCompareExchange(&g_overlay_failed, 0, 0) != 0 || !g_style_to_font) {
        return g_orig_measure_string(out, style, s, start, limit);
    }
    p = s + start;
    for (count = 0; count < limit && p[count] != 0; count++) {
        if ((unsigned int)p[count] >= 0x80u) has_wide = true;
    }
    run_len = count;
    if (!has_wide) return g_orig_measure_string(out, style, s, start, limit);

    font_idx = g_style_to_font(style);
    *out = 0;
    if (font_idx == -1) return true;
    if (!font_index_valid(font_idx)) return true; /* font slot not loaded: zero width, no engine glyph lookup */
    if (engine_lang_index() == 0) {
        if (uk_mode()) {
            /* Ukrainian over the US base: runs whose non-ASCII units are all
             * UK glyph codes are drawn natively by the patched VF3 fonts, so
             * the engine's own widths apply. Only runs with at least one
             * non-native unit (real Unicode) use the DirectWrite path. */
            if (uk_run_native(p, run_len))
                return g_orig_measure_string(out, style, s, start, limit);
        }
        /* US / custom-uk overlay fallback: the overlay draws the entire run
         * with DirectWrite, so shape the same prepared run once at the run's
         * font size/class. This matches draw_record's run shaping (kerning,
         * fallback fonts, surrogate pairs) exactly. */
        if (run_len > 0 && run_len < kMaxText) {
            wchar_t prep[kMaxText];
            int pn = prepare_overlay_text(p, run_len, prep, kMaxText);
            if (pn <= 0) return true;
            px = font_px_for_font(font_idx, &cls);
            if (!(px > 0.0f)) { cls = 0; px = kBodyPx; }
            k = width_calibration((unsigned int)font_idx, px, cls);
            if (k > 0.0f) {
                w = dw_advance_px(prep, pn, px, cls);
                if (w >= 0.0f) {
                    total = (int)(w * k + 0.5f);
                    if (total < 0) total = 0;
                    if (w > 0.0f && total == 0) total = 1;
                    *out = total;
                    return true;
                }
            }
        }
        /* Fall through to per-unit measurement when the run is too long or
         * DirectWrite measurement is unavailable. */
    } else {
        /* Official language: all-native runs keep the engine's own widths. */
        int i;
        bool non_native = false;
        for (i = 0; i < run_len; i++) {
            unsigned int c = (unsigned int)p[i];
            wchar_t next = (i + 1 < run_len) ? p[i + 1] : 0;
            if (c >= 0x80u && !char_is_native(c, next, font_idx)) { non_native = true; break; }
        }
        if (!non_native) return g_orig_measure_string(out, style, s, start, limit);
    }
    for (count = 0; count < run_len; count++) {
        wchar_t cur = p[count];
        wchar_t next = (count + 1 < run_len) ? p[count + 1] : 0;
        if ((unsigned int)cur >= 0x80u &&
            (engine_lang_index() == 0 || !char_is_native((unsigned int)cur, next, font_idx))) {
            int u = unicode_advance_units(style, (unsigned int)font_idx, cur, next);
            if (u >= 0) {
                total += u;
                if (cur >= 0xD800u && cur <= 0xDBFFu && next >= 0xDC00u && next <= 0xDFFFu &&
                    count + 1 < run_len)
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

/* Native VINT/VDO UI scales uniformly with back-buffer height (1.5x at
 * 1920x1080 vs 1280x720). Record x/y from the engine text callback are
 * already back-buffer pixels; font px and tuned offsets are 720p design px
 * and scale here. Synthetic info records keep design coordinates/px and are
 * scaled here too. (Whether non-16:9 uses a separate x scale is
 * UNVERIFIED — needs live experiment/test; height scale matches 16:9.) */
static float overlay_scale(void) {
    if (g_ov_h <= 0) return 1.0f;
    return (float)g_ov_h / kUiDesignH;
}

static void rec_geom(const DrawRec *r, float s, float *x, float *y, float *px,
                     float *dx, float *dy) {
    float rx = r->x, ry = r->y;
    if (r->design) { rx *= s; ry *= s; }
    *x = rx;
    *y = ry;
    *px = r->px * s;
    if (r->cls == 1) { *dx = g_dx_header * s; *dy = g_dy_header * s; }
    else if (r->cls == 2) { *dx = g_dx_other * s; *dy = g_dy_other * s; }
    else { *dx = g_dx_body * s; *dy = g_dy_body * s; }
}

/* Conservative drawn bounds of a record in back-buffer pixels (used for the
 * dirty rect and the blend row band). */
static void rec_bounds(const DrawRec *r, float s, float out[4]) {
    float x, y, px, dx, dy, l, t, rr, bb;
    rec_geom(r, s, &x, &y, &px, &dx, &dy);
    if (r->design) {
        x += dx;
        y += dy;
        if (x < 0.0f) x = 0.0f; else if (x > (float)g_ov_w) x = (float)g_ov_w;
        if (y < 0.0f) y = 0.0f; else if (y > (float)g_ov_h) y = (float)g_ov_h;
        if (r->wrap_w > 0.0f && r->len > 0) {
            float wrap_px = r->wrap_w * s;
            float need = px * (float)r->len; /* full-width glyphs worst case */
            int lines = 1;
            if (wrap_px < 1.0f) wrap_px = 1.0f;
            if (need > 0.0f) {
                float lf = ceilf(need / wrap_px);
                if (lf > 16.0f) lf = 16.0f;
                if (lf >= 1.0f) lines = (int)lf;
            }
            l = x - 4.0f;
            t = y - 6.0f;
            rr = x + wrap_px + 4.0f;
            bb = y + px * 1.6f * (float)lines + px + 8.0f;
        } else {
            l = x - 4.0f;
            t = y - 6.0f;
            rr = x + px * (float)r->len * 1.2f + 32.0f;
            bb = y + px * 2.2f + 8.0f;
        }
    } else {
        l = x + dx - 4.0f;
        t = y + dy - 6.0f;
        rr = x + dx + px * (float)r->len * 1.2f + 32.0f;
        bb = y + dy + px * 2.2f + 8.0f;
    }
    out[0] = l; out[1] = t; out[2] = rr; out[3] = bb;
}

void draw_record(ID2D1RenderTarget *rt, const DrawRec *rec) {
    ID2D1SolidColorBrush *brush = nullptr;
    IDWriteTextFormat *fmt;
    D2D1_COLOR_F col;
    D2D1_RECT_F rect;
    float s = overlay_scale();
    float x, y, px, dx, dy, left, top;
    int cr[4];
    int mode;
    if (!rt || !rec) return;
    mode = clamp_clip(&rec->clip, cr);
    if (mode == 0) return; /* empty / outside DIB: cull */
    rec_geom(rec, s, &x, &y, &px, &dx, &dy);
    if (rec->design) {
        /* Synthetic info: clamp bounds to the screen; CLIP_NONE only after
         * this clamp, so it can never paint outside the back buffer. */
        left = x + dx;
        top = y + dy;
        if (left < 0.0f) left = 0.0f; else if (left > (float)g_ov_w) left = (float)g_ov_w;
        if (top < 0.0f) top = 0.0f; else if (top > (float)g_ov_h) top = (float)g_ov_h;
        if (mode == 2) {
            cr[0] = 0; cr[1] = 0; cr[2] = g_ov_w; cr[3] = g_ov_h;
            mode = 1;
        }
    } else {
        left = x + dx;
        top = y + dy;
    }
    fmt = format_for_px(px, rec->cls);
    if (!fmt) return;
    col.r = rec->color[0];
    col.g = rec->color[1];
    col.b = rec->color[2];
    col.a = rec->color[3];
    if (FAILED(rt->CreateSolidColorBrush(&col, nullptr, &brush)) || !brush) return;
    if (mode == 1) {
        D2D1_RECT_F clip = { (float)cr[0], (float)cr[1], (float)cr[2], (float)cr[3] };
        rt->PushAxisAlignedClip(&clip, D2D1_ANTIALIAS_MODE_ALIASED);
    }
    if (rec->design && g_dw_factory) {
        /* Word-wrapped synthesized line (pause CO-OP description/hints):
         * measured by DirectWrite itself, grows up/left only as needed to
         * stay on screen. */
        IDWriteTextLayout *lay = nullptr;
        float wrap_px = rec->wrap_w > 0.0f ? rec->wrap_w * s : (float)g_ov_w - left;
        if (wrap_px < 1.0f) wrap_px = 1.0f;
        if (left + wrap_px > (float)g_ov_w) wrap_px = (float)g_ov_w - left;
        if (wrap_px > 0.0f &&
            SUCCEEDED(g_dw_factory->CreateTextLayout(rec->text, (UINT32)rec->len, fmt,
                                                     wrap_px, (float)g_ov_h, &lay)) && lay) {
            DWRITE_TEXT_METRICS tm;
            D2D1_POINT_2F org;
            lay->SetWordWrapping(DWRITE_WORD_WRAPPING_WRAP);
            if (SUCCEEDED(lay->GetMetrics(&tm))) {
                if (top + tm.height > (float)g_ov_h) top = (float)g_ov_h - tm.height;
                if (top < 0.0f) top = 0.0f;
                if (left + tm.width > (float)g_ov_w) left = (float)g_ov_w - tm.width;
                if (left < 0.0f) left = 0.0f;
            }
            org.x = left;
            org.y = top;
            rt->DrawTextLayout(org, lay, brush, D2D1_DRAW_TEXT_OPTIONS_CLIP);
            lay->Release();
        }
    } else {
        rect.left = left;
        rect.top = top;
        rect.right = left + 8192.0f;
        rect.bottom = top + 1024.0f;
        rt->DrawText(rec->text, (UINT32)rec->len, fmt, &rect, brush,
                     D2D1_DRAW_TEXT_OPTIONS_NONE, DWRITE_MEASURING_MODE_NATURAL);
    }
    if (mode == 1) rt->PopAxisAlignedClip();
    brush->Release();
}

void push_info_rec(DrawRec *r, float x, float y, float wrap_w, const wchar_t *text, int len) {
    if (len < 0) len = 0;
    if (len > kMaxText - 1) len = kMaxText - 1;
    r->x = x;          /* design-space units (1280x720); scaled at draw time */
    r->y = y;
    r->px = kInfoPx;   /* design px; scaled at draw time */
    r->cls = 0;
    r->color[0] = 1.0f;
    r->color[1] = 1.0f;
    r->color[2] = 1.0f;
    r->color[3] = 1.0f;
    r->len = len;
    r->seq = 0;
    r->flag = 0;
    r->design = 1;
    r->wrap_w = wrap_w;
    r->clip.l = 0;
    r->clip.t = 0;
    r->clip.r = 0;
    r->clip.b = 0;
    r->clip.kind = CLIP_NONE; /* clamped to screen bounds in draw_record/rec_bounds */
    if (len > 0 && text) memcpy(r->text, text, (size_t)len * sizeof(wchar_t));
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

    float fpx = kSearchPx * sy; /* one scaled font for DrawText, ttop and caret */
    fmt = format_for_px(fpx, 2);
    if (!fmt) return;
    pad = 10.0f * sx;
    tleft = left + pad;
    tright = right - pad;
    ttop = top + (bottom - top - fpx * 1.32f) * 0.5f;
    tr.left = tleft; tr.top = ttop; tr.right = tright; tr.bottom = bottom;
    if (tright <= tleft + 2.0f) return;

    txt = sd->has_query ? sd->text : sd->placeholder;
    tlen = sd->has_query ? sd->qlen : (int)wcslen(sd->placeholder);

    {
        D2D1_RECT_F cl;
        cl.left = left + 2.0f;
        cl.top = top + 2.0f;
        cl.right = right - 2.0f;
        cl.bottom = bottom - 2.0f;
        if (cl.right <= cl.left || cl.bottom <= cl.top) return;
        rt->PushAxisAlignedClip(&cl, D2D1_ANTIALIAS_MODE_ALIASED);
    }

    /* Text (placeholder grey, typed query white). */
    col.r = 1.0f; col.g = 1.0f; col.b = 1.0f; col.a = sd->has_query ? 1.0f : 0.55f;
    if (SUCCEEDED(rt->CreateSolidColorBrush(&col, nullptr, &br)) && br) {
        rt->DrawText(txt, (UINT32)tlen, fmt, &tr, br, D2D1_DRAW_TEXT_OPTIONS_NONE,
                     DWRITE_MEASURING_MODE_NATURAL);
        br->Release();
        br = nullptr;
    }

    /* Caret just after the measured text width (same scaled font). */
    cx = tleft;
    if (g_dw_factory) {
        IDWriteTextLayout *lay = nullptr;
        if (SUCCEEDED(g_dw_factory->CreateTextLayout(txt, (UINT32)tlen, fmt, 10000.0f, 64.0f * sy, &lay)) && lay) {
            DWRITE_TEXT_METRICS tm;
            if (SUCCEEDED(lay->GetMetrics(&tm))) cx += tm.width;
            lay->Release();
        }
    }
    if (cx < tleft) cx = tleft;
    if (cx > tright - 2.0f) cx = tright - 2.0f;
    col.r = 1.0f; col.g = 1.0f; col.b = 1.0f; col.a = 0.9f;
    if (SUCCEEDED(rt->CreateSolidColorBrush(&col, nullptr, &br)) && br) {
        cr.left = cx;
        cr.top = ttop + 1.0f * sy;
        cr.right = cx + 1.5f * sx;
        cr.bottom = ttop + fpx * 1.25f;
        if (cr.right > tright) cr.right = tright;
        rt->FillRectangle(&cr, br);
        br->Release();
    }
    rt->PopAxisAlignedClip();
}

/* ---- ordered replay helpers (draw_overlay) ---- */

/* Expands the conservative overlay-dirty rectangle [l,t,r,b) with a float
 * box, clamped to the DIB. Empty dirty is represented by r <= l or b <= t. */
void dirty_expand_f(int dirty[4], float l, float t, float r, float b) {
    int il, it, ir, ib;
    if (!(l == l) || !(t == t) || !(r == r) || !(b == b)) return;
    if (l < 0.0f) l = 0.0f; else if (l > (float)g_ov_w) l = (float)g_ov_w;
    if (r < 0.0f) r = 0.0f; else if (r > (float)g_ov_w) r = (float)g_ov_w;
    if (t < 0.0f) t = 0.0f; else if (t > (float)g_ov_h) t = (float)g_ov_h;
    if (b < 0.0f) b = 0.0f; else if (b > (float)g_ov_h) b = (float)g_ov_h;
    il = (int)floorf(l);
    it = (int)floorf(t);
    ir = (int)ceilf(r);
    ib = (int)ceilf(b);
    if (ir <= il || ib <= it) return;
    if (dirty[2] <= dirty[0] || dirty[3] <= dirty[1]) {
        dirty[0] = il; dirty[1] = it; dirty[2] = ir; dirty[3] = ib;
    } else {
        if (il < dirty[0]) dirty[0] = il;
        if (it < dirty[1]) dirty[1] = it;
        if (ir > dirty[2]) dirty[2] = ir;
        if (ib > dirty[3]) dirty[3] = ib;
    }
}

void dirty_expand_text(int dirty[4], const DrawRec *rec) {
    float bnd[4], l, t, r, b;
    int cr[4];
    int mode = clamp_clip(&rec->clip, cr);
    if (mode == 0) return;
    rec_bounds(rec, overlay_scale(), bnd);
    l = bnd[0]; t = bnd[1]; r = bnd[2]; b = bnd[3];
    if (rec->design && mode == 2) {
        cr[0] = 0; cr[1] = 0; cr[2] = g_ov_w; cr[3] = g_ov_h;
        mode = 1;
    }
    if (mode == 1) {
        if (l < (float)cr[0]) l = (float)cr[0];
        if (t < (float)cr[1]) t = (float)cr[1];
        if (r > (float)cr[2]) r = (float)cr[2];
        if (b > (float)cr[3]) b = (float)cr[3];
        if (r <= l || b <= t) return;
    }
    dirty_expand_f(dirty, l, t, r, b);
}

void dirty_expand_search(int dirty[4], const SearchDraw *sd) {
    float sx = (float)g_ov_w / 1280.0f;
    float sy = (float)g_ov_h / 720.0f;
    dirty_expand_f(dirty, sd->x * sx - 4.0f, sd->y * sy - 4.0f,
                   (sd->x + sd->w) * sx + 4.0f, (sd->y + kSearchBoxH) * sy + 4.0f);
}

void draw_overlay(IDXGISwapChain *swap) {
    int n = 0, nq = 0, nd = 0, i;
    int hooks_ok;
    int synth_n = 0;
    bool synth_search = false;
    double synth_seq = 0.0;
    int erased = 0;
    int clip_recs = 0, clip_quads = 0;
    int clip_drawn = 0, clip_culled = 0, clip_qskip = 0;
    int dirty[4] = { 0, 0, 0, 0 };
    DrawRec synth_info[2];
    SearchDraw sd;
    bool search_active = false;
    ID3D11Texture2D *bb = nullptr;
    D3D11_TEXTURE2D_DESC bd;
    RECT rc;
    HRESULT hr = E_FAIL, end_hr = S_OK;
    int y0, y1, rb_swap;
    D3D11_MAPPED_SUBRESOURCE mr, mw;

    memset(&sd, 0, sizeof(sd));
    hooks_ok = InterlockedCompareExchange(&g_layer_hooks_ok, 0, 0) != 0;
    AcquireSRWLockExclusive(&g_q_lock);
    if (g_q_count > 0) {
        n = g_q_count;
        memcpy(g_draw_local, g_queue, (size_t)n * sizeof(DrawRec));
        g_q_count = 0;
    }
    if (hooks_ok) {
        if (g_quad_count > 0) {
            nq = g_quad_count;
            memcpy(g_quads_local, g_quads, (size_t)nq * sizeof(QuadEvent));
            g_quad_count = 0;
        }
        if (g_doc_count > 0) {
            nd = g_doc_count;
            memcpy(g_docs_local, g_docs, (size_t)nd * sizeof(DocEvent));
            g_doc_count = 0;
        }
    } else {
        g_quad_count = 0;
        g_doc_count = 0;
    }
    InterlockedExchange(&g_event_seq, 0);
    ReleaseSRWLockExclusive(&g_q_lock);

    for (i = 0; i < n; i++) {
        if (g_draw_local[i].clip.kind != CLIP_NONE) clip_recs++;
    }
    if (hooks_ok) {
        for (i = 0; i < nq; i++) {
            if (g_quads_local[i].clip.kind != CLIP_NONE) clip_quads++;
        }
    }

    /* Dialog visibility for raw-input gating: any document at depth <= -450
     * (native dialog document depth is -500). Reset every Present. */
    InterlockedExchange(&g_dialog_visible_this_frame, 0);
    for (i = 0; i < nd; i++) {
        if (g_docs_local[i].depth <= kDialogDepth) {
            InterlockedExchange(&g_dialog_visible_this_frame, 1);
            break;
        }
    }

    /* Persistent pause CO-OP info/help lines, if set: optional description
     * (first line) + key legend (second line / only line). Flat mode (layer
     * hooks inactive) appends them to the record list exactly as before;
     * ordered mode keeps them as synthetic events at the owner layer. */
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
        if (info_len > 0 &&
            InterlockedCompareExchange(&g_dialog_visible_this_frame, 0, 0) == 0) {
            int nl = -1, k;
            for (k = 0; k < info_len; k++) {
                if (info[k] == L'\n') { nl = k; break; }
            }
            if (hooks_ok) {
                if (nd > 0) {
                    if (nl >= 0) {
                        if (nl > 0 && synth_n < 2) {
                            push_info_rec(&synth_info[synth_n++], kInfoDescX, kInfoDescY,
                                          1280.0f - kInfoDescX - kInfoRightMargin, info, nl);
                        }
                        if (info_len - nl - 1 > 0 && synth_n < 2) {
                            push_info_rec(&synth_info[synth_n++], kInfoHintX, kInfoHintY,
                                          1280.0f - kInfoHintX - kInfoRightMargin,
                                          info + nl + 1, info_len - nl - 1);
                        }
                    } else if (synth_n < 2) {
                        push_info_rec(&synth_info[synth_n++], kInfoDescX, kInfoDescY,
                                      1280.0f - kInfoDescX - kInfoRightMargin, info, info_len);
                    }
                }
            } else if (nl >= 0) {
                if (nl > 0 && n < kMaxRecords) {
                    push_info_rec(&g_draw_local[n++], kInfoDescX, kInfoDescY,
                                  1280.0f - kInfoDescX - kInfoRightMargin, info, nl);
                }
                if (info_len - nl - 1 > 0 && n < kMaxRecords) {
                    push_info_rec(&g_draw_local[n++], kInfoHintX, kInfoHintY,
                                  1280.0f - kInfoHintX - kInfoRightMargin,
                                  info + nl + 1, info_len - nl - 1);
                }
            } else if (n < kMaxRecords) {
                push_info_rec(&g_draw_local[n++], kInfoDescX, kInfoDescY,
                              1280.0f - kInfoDescX - kInfoRightMargin, info, info_len);
            }
        }
    }
    /* Snapshot the inline search box state (drawn over the friend list);
     * hide it while a native dialog (doc depth <= -450) is visible. */
    AcquireSRWLockShared(&g_search_lock);
    if (g_search.active &&
        InterlockedCompareExchange(&g_dialog_visible_this_frame, 0, 0) == 0) {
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

    if (hooks_ok) {
        /* Synthetic info/search live at the owner layer (-100): after the last
         * doc with depth >= -100, or before the first doc when all are deeper.
         * With no docs recorded this frame, synthetic items are skipped. */
        if (nd > 0 && (synth_n > 0 || search_active)) {
            int depths[kMaxDocs];
            unsigned int starts[kMaxDocs], ends[kMaxDocs];
            for (i = 0; i < nd; i++) {
                depths[i] = g_docs_local[i].depth;
                starts[i] = g_docs_local[i].start_seq;
                ends[i] = g_docs_local[i].end_seq;
            }
            if (layer_synth_seq(depths, starts, ends, nd, kOwnerDepth, &synth_seq)) {
                if (search_active) synth_search = true;
            } else {
                synth_n = 0;
            }
        }
        {
            int any = (synth_n > 0) || synth_search;
            if (!any) {
                for (i = 0; i < n; i++) {
                    /* Do not call clamp_clip here: g_ov_w/g_ov_h are only
                     * refreshed later in ensure_targets(). CLIP_EMPTY can be
                     * rejected without geometry. */
                    if (g_draw_local[i].clip.kind != CLIP_EMPTY &&
                        g_draw_local[i].color[3] > 0.004f) { any = 1; break; }
                }
            }
            if (!any) return;
        }
    } else {
        if (n == 0 && !search_active) return;
    }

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

    /* 1) Rasterise queued runs / ordered events into the transparent BGRA DIB. */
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
    if (!hooks_ok) {
        for (i = 0; i < n; i++) draw_record(g_dc_rt, &g_draw_local[i]);
        if (search_active) draw_search_box(g_dc_rt, &sd);
    } else {
        double rec_keys[kMaxRecords];
        double quad_keys[kMaxQuads];
        StreamItem items[kMaxRecords + kMaxQuads + 2];
        int synth_total = synth_n + (synth_search ? 1 : 0);
        int total, si;
        for (i = 0; i < n; i++) rec_keys[i] = (double)g_draw_local[i].seq;
        for (i = 0; i < nq; i++) quad_keys[i] = (double)g_quads_local[i].seq;
        total = stream_merge(rec_keys, n, quad_keys, nq, synth_total, synth_seq,
                             items, kMaxRecords + kMaxQuads + 2);
        for (si = 0; si < total; si++) {
            int kind = items[si].kind;
            int idx = items[si].idx;
            if (kind == 0) {
                const DrawRec *rec = &g_draw_local[idx];
                if (rec->color[3] > 0.004f) {
                    int cr[4];
                    int mode = clamp_clip(&rec->clip, cr);
                    if (mode == 0) {
                        clip_culled++;
                    } else {
                        if (mode == 1) clip_drawn++;
                        draw_record(g_dc_rt, rec);
                        dirty_expand_text(dirty, rec);
                    }
                }
            } else if (kind == 1) {
                const QuadEvent *q = &g_quads_local[idx];
                float qrect[4];
                int qr[4];
                int qmode;
                qrect[0] = q->l; qrect[1] = q->t; qrect[2] = q->r; qrect[3] = q->b;
                qmode = clamp_clip(&q->clip, qr);
                if (qmode == 0) {
                    clip_qskip++;
                    continue;
                }
                if (qmode == 1) {
                    if (qrect[0] < (float)qr[0]) qrect[0] = (float)qr[0];
                    if (qrect[1] < (float)qr[1]) qrect[1] = (float)qr[1];
                    if (qrect[2] > (float)qr[2]) qrect[2] = (float)qr[2];
                    if (qrect[3] > (float)qr[3]) qrect[3] = (float)qr[3];
                    if (!(qrect[2] > qrect[0] && qrect[3] > qrect[1])) {
                        clip_qskip++;
                        continue;
                    }
                }
                quad_int_rect(qrect, g_ov_w, g_ov_h, qr);
                if (qr[2] <= qr[0] || qr[3] <= qr[1]) {
                    clip_qskip++;
                    continue;
                }
                if (dirty[2] > dirty[0] && dirty[3] > dirty[1] &&
                    qr[0] < dirty[2] && qr[2] > dirty[0] &&
                    qr[1] < dirty[3] && qr[3] > dirty[1]) {
                    end_hr = g_dc_rt->EndDraw();
                    if (FAILED(end_hr) && InterlockedExchange(&g_blend_error_logged, 4) == 0) {
                        sr4_log(SR4_LOG_INFO, "unicode: DCRenderTarget EndDraw failed (hr=%08x)",
                                (unsigned)end_hr);
                    }
                    apply_quad_dib((unsigned int *)g_dib_bits, g_ov_w, g_ov_h,
                                   qr[0], qr[1], qr[2], qr[3], q->rgba);
                    erased++;
                    g_dc_rt->BeginDraw();
                }
            } else {
                if (idx < synth_n) {
                    const DrawRec *rec = &synth_info[idx];
                    draw_record(g_dc_rt, rec);
                    dirty_expand_text(dirty, rec);
                } else {
                    draw_search_box(g_dc_rt, &sd);
                    dirty_expand_search(dirty, &sd);
                }
            }
        }
    }
    end_hr = g_dc_rt->EndDraw();
    if (FAILED(end_hr) && InterlockedExchange(&g_blend_error_logged, 4) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: DCRenderTarget EndDraw failed (hr=%08x)", (unsigned)end_hr);
    }
    if (hooks_ok && (n > 0 || nq > 0 || nd > 0) &&
        InterlockedIncrement(&g_frame_events_logged) <= 4) {
        sr4_log(SR4_LOG_DEBUG,
                "unicode: frame events recs=%d quads=%d docs=%d synth_seq=%d erased=%d",
                n, nq, nd, (int)floor(synth_seq), erased);
    }
    if ((clip_recs > 0 || clip_quads > 0) && sr4_log_verbose()) {
        LONG cfn = InterlockedIncrement(&g_clip_frame_logged);
        if (cfn <= kClipFrameLogMax) {
            sr4_log(SR4_LOG_DEBUG,
                    "unicode: clipframe#%d recs=%d clipped_recs=%d drawn_clipped=%d culled_recs=%d quads=%d clipped_quads=%d skipped_quads=%d docs=%d",
                    (int)cfn, n, clip_recs, clip_drawn, clip_culled, nq, clip_quads,
                    clip_qskip, nd);
        }
    }

    /* 2) Alpha-blend the DIB rows that can contain text onto the back buffer. */
    y0 = g_ov_h;
    y1 = -1;
    {
        float s = overlay_scale();
        for (i = 0; i < n; i++) {
            const DrawRec *r = &g_draw_local[i];
            float x, y, px, dx, dy;
            int top, bottom;
            int cr[4];
            int mode;
            if (hooks_ok && !(r->color[3] > 0.004f)) continue;
            mode = clamp_clip(&r->clip, cr); /* g_ov_w/g_ov_h valid here */
            if (mode == 0) continue;
            rec_geom(r, s, &x, &y, &px, &dx, &dy);
            if (r->design) {
                float bnd[4];
                rec_bounds(r, s, bnd);
                top = (int)floorf(bnd[1]);
                bottom = (int)ceilf(bnd[3]);
            } else {
                top = (int)(y + dy) - 6;
                bottom = (int)(y + dy + px * 2.0f) + 8;
            }
            if (mode == 1) {
                if (top < cr[1]) top = cr[1];
                if (bottom > cr[3]) bottom = cr[3];
                if (top >= bottom) continue;
            }
            if (top < 0) top = 0;
            if (bottom > g_ov_h) bottom = g_ov_h;
            if (top < y0) y0 = top;
            if (bottom > y1) y1 = bottom;
        }
        if (hooks_ok) {
            for (i = 0; i < synth_n; i++) {
                const DrawRec *r = &synth_info[i];
                float bnd[4];
                int top, bottom;
                rec_bounds(r, s, bnd);
                top = (int)floorf(bnd[1]);
                bottom = (int)ceilf(bnd[3]);
                if (top < 0) top = 0;
                if (bottom > g_ov_h) bottom = g_ov_h;
                if (top < y0) y0 = top;
                if (bottom > y1) y1 = bottom;
            }
        }
    }
    if (hooks_ok ? synth_search : search_active) {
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
        /* A visible dialog (doc depth <= -450) owns the keyboard: printable
         * keys must not type into the hidden/covered search box. */
        if (InterlockedCompareExchange(&g_dialog_visible_this_frame, 0, 0) != 0) return;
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

/* Layered Present-hook guard. Steam's overlay and our full-Unicode overlay
 * both hook IDXGISwapChain::Present; during fullscreen swapchain recreation
 * their hooks can call back into each other. draw_overlay has an ~18 KB stack
 * frame, so recursion quickly exhausts the thread stack (0xC00000FD) and the
 * engine's VEH terminates the process silently. Keep our overlay draw strictly
 * non-reentrant, check stack headroom before entering its large frame, and cap
 * nested chaining to break a mutual hook loop without crashing the game. */
typedef void (WINAPI *fn_get_thread_stack_limits)(PULONG_PTR, PULONG_PTR);
static fn_get_thread_stack_limits g_get_stack_limits = nullptr;
static __declspec(thread) int t_present_depth = 0;
static __declspec(thread) fn_present t_present_orig = nullptr;
static __declspec(thread) IDXGISwapChain *t_present_swap = nullptr;
static volatile LONG g_present_nested_logged = 0;
static volatile LONG g_present_low_stack_logged = 0;

HRESULT STDMETHODCALLTYPE present_hook(IDXGISwapChain *swap, UINT sync_interval, UINT flags) {
    fn_present orig = nullptr;
    void *vt = nullptr;
    int i, depth;
    volatile char sp_probe = 0;
    HRESULT ret;
    depth = ++t_present_depth;
    if (depth > 8) {
        /* Mutual hook loop (e.g. Steam overlay re-hooked our vtable slot):
         * unwind instead of overflowing the stack. */
        t_present_depth = depth - 1;
        return S_OK;
    }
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

    if (depth > 1 && orig && orig == t_present_orig && swap == t_present_swap) {
        /* The outer call already chained into this exact Present implementation;
         * re-entering it would loop back to our hook forever. Never call the
         * hooked orig again from here - just unwind the nested Present. */
        if (InterlockedCompareExchange(&g_present_nested_logged, 1, 0) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: Present hook cycle broken (depth=%d, tid=%lu)",
                    depth, (unsigned long)GetCurrentThreadId());
        }
        t_present_depth = depth - 1;
        return S_OK;
    }
    if (depth == 1) {
        t_present_orig = orig;
        t_present_swap = swap;
        int stack_ok = 1;
        if (!g_get_stack_limits) {
            g_get_stack_limits = (fn_get_thread_stack_limits)(void *)GetProcAddress(
                GetModuleHandleW(L"kernel32.dll"), "GetCurrentThreadStackLimits");
        }
        if (g_get_stack_limits) {
            ULONG_PTR low = 0, high = 0;
            g_get_stack_limits(&low, &high);
            /* draw_overlay frame is ~18 KB; require 48 KB headroom for it and
             * its Direct2D/DirectWrite callees before entering. */
            if ((ULONG_PTR)&sp_probe < low + 49152u || (ULONG_PTR)&sp_probe > high) stack_ok = 0;
        }
        if (stack_ok) {
            /* Native UK text path: ensure loaded UK fonts are patched (same-index
             * live switch fallback) and their glyph atlas is uploaded once per font
             * generation. No-op outside [ui] language=uk and never throws. */
            sr4_native_font_present();
            __try {
                draw_overlay(swap);
            } __except (EXCEPTION_EXECUTE_HANDLER) {
                if (InterlockedExchange(&g_d2d_error_logged, 2) == 0) {
                    sr4_log(SR4_LOG_INFO, "unicode: overlay draw exception caught; overlay disabled");
                }
                InterlockedExchange(&g_overlay_failed, 1);
            }
        } else if (InterlockedCompareExchange(&g_present_low_stack_logged, 1, 0) == 0) {
            sr4_log(SR4_LOG_INFO, "unicode: overlay draw skipped (low stack headroom, tid=%lu)",
                    (unsigned long)GetCurrentThreadId());
        }
    } else if (InterlockedCompareExchange(&g_present_nested_logged, 1, 0) == 0) {
        sr4_log(SR4_LOG_INFO, "unicode: nested Present hook (depth=%d, tid=%lu); overlay draw skipped",
                depth, (unsigned long)GetCurrentThreadId());
    }

    ret = orig ? orig(swap, sync_interval, flags) : E_FAIL;
    t_present_depth = depth - 1;
    return ret;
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
    /* Steam's overlay installs its own inline + vtable Present hooks before our
     * script-load-time install. A second vtable Present hook on that chain feeds
     * Steam's inline detour straight back into our hook on fullscreen apply,
     * overflowing the thread stack (0xC00000FD, engine VEH terminates silently).
     * Let Steam own Present whenever its renderer is loaded; engine text stays
     * native and all display/online/locale fixes remain active. */
    if (GetModuleHandleW(L"GameOverlayRenderer64.dll")) {
        InterlockedExchange(&g_overlay_failed, 1);
        sr4_log(SR4_LOG_INFO, "unicode: Steam overlay owns Present; Unicode Present hook skipped");
        return;
    }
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

/* Detects raw (not glyph-coded) Ukrainian-range text reaching the overlay
 * while UK mode is active; such text would indicate a label/string that
 * missed the native VF3 glyph-code path. Chooser names (CJK/French/Spanish)
 * and other genuinely non-native scripts do not match. */
static int uk_raw_overlay_text(const wchar_t *s, int n) {
    int i;
    for (i = 0; i < n; i++) {
        unsigned int w = (unsigned int)(unsigned short)s[i];
        if ((w >= 0x0400u && w <= 0x04FFu) || w == 0x2014u || w == 0x2192u ||
            w == 0x00ABu || w == 0x00BBu || w == 0x2116u) return 1;
    }
    return 0;
}

void __fastcall text_cb_hook(int style, const wchar_t *text, int start, int count,
                             const void *blockA, const float *pos, unsigned char flag) {
    if (text && count > 0 && count <= 0x10000 && start >= 0 && start < 0x10000 &&
        InterlockedCompareExchange(&g_overlay_failed, 0, 0) == 0) {
        const wchar_t *s = text + start;
        if (needs_overlay_for_style(style, s, count)) {
            wchar_t buf[kMaxText];
            int n;
            if (g_sr4_cfg.ui_language == SR4_LANG_UK && uk_raw_overlay_text(s, count) &&
                InterlockedIncrement(&g_uk_raw_overlay_logged) <= 8) {
                sr4_log(SR4_LOG_INFO,
                        "unicode: raw UK text routed to overlay (style=%d len=%d first=0x%04x)",
                        style, count, (unsigned)(unsigned short)s[0]);
            }
            n = prepare_overlay_text(s, count, buf, kMaxText);
            if (n > 0) {
                float color[4] = { 1.0f, 1.0f, 1.0f, 1.0f };
                int cls = 0;
                int queued = 0;
                float x = pos ? pos[0] : 0.0f;
                float y = pos ? pos[1] : 0.0f;
                float px = kBodyPx;
                void *doc = t_current_doc;
                ClipInfo clip = { 0, 0, 0, 0, CLIP_NONE };
                __try {
                    unsigned int seq = (unsigned int)InterlockedIncrement(&g_event_seq);
                    px = font_px_for_style(style, &cls);
                    read_render_color(color);
                    clip = get_active_clip(doc);
                    queued = queue_push(x, y, px, cls, color, buf, n, seq, flag, &clip) ? 1 : 0;
                } __except (EXCEPTION_EXECUTE_HANDLER) {
                    queued = 0;
                    clip.l = clip.t = clip.r = clip.b = 0;
                    clip.kind = CLIP_NONE;
                }
                if (queued) {
                    if (sr4_log_verbose()) {
                        int clip_count = 0, clip_idx = 0;
                        read_clip_diag(doc, &clip_count, &clip_idx);
                        log_clip_doc_once(doc, t_doc_depth, clip_count, clip_idx, &clip, x, y, style);
                        if (clip.kind != CLIP_NONE) {
                            LONG cn = InterlockedIncrement(&g_clip_text_logged);
                            if (cn <= kClipTextLogMax) {
                                sr4_log(SR4_LOG_DEBUG,
                                        "unicode: cliptext#%d doc=%p depth=%d count=%d idx=%d kind=%d rect=%d,%d..%d,%d at=%d,%d style=%d len=%d",
                                        (int)cn, doc, t_doc_depth, clip_count, clip_idx,
                                        (int)clip.kind, clip.l, clip.t, clip.r, clip.b,
                                        (int)x, (int)y, style, n);
                            }
                        }
                    }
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

/* Drops cached non-ASCII advances and font calibration factors. Called after
 * the engine rebuilds its font registry (loc_font_setup / loc_post_load /
 * successful live language switch) so stale font-index metrics are never
 * reused. Format objects are px/class keyed and process-lifetime, so they
 * stay valid. */
extern "C" void sr4_unicode_reset_metrics(void) {
    AcquireSRWLockExclusive(&g_width_lock);
    memset(g_width_cache, 0, sizeof(g_width_cache));
    memset(g_width_cal, 0, sizeof(g_width_cal));
    g_width_cal_count = 0;
    ReleaseSRWLockExclusive(&g_width_lock);
    InterlockedExchange(&g_width_cal_logged, 0);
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
    /* Check Steam Overlay before installing ANY overlay hook (text, DirectWrite,
     * width, or doc/quad layer hooks). Previously ensure_present_hook() ran
     * last, leaving doc_render_hook/quad_draw_hook and width hooks firing every
     * frame with undrained buffers when Steam owned Present. */
    if (GetModuleHandleW(L"GameOverlayRenderer64.dll")) {
        InterlockedExchange(&g_overlay_failed, 1);
        sr4_log(SR4_LOG_INFO, "unicode: Steam overlay owns Present; Unicode overlay hooks skipped");
        return 0;
    }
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

    /* Ordered layer capture (doc render + quad draw); failure keeps the flat
     * post-frame overlay behaviour and never fails the overlay itself. */
    install_layer_hooks(base);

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
    /* Roll back text/width/layer hooks so the engine keeps drawing natively
     * with zero per-frame overhead. */
    InterlockedExchange(&g_layer_hooks_ok, 0);
    InterlockedExchange(&g_width_ready, 0);
    if (VirtualProtect(base + kRvaTextCbSlot, sizeof(void *), PAGE_READWRITE, &old_prot)) {
        void *orig = (void *)(base + kRvaTextCb);
        memcpy(base + kRvaTextCbSlot, &orig, sizeof(orig));
        VirtualProtect(base + kRvaTextCbSlot, sizeof(void *), old_prot, &tmp_prot);
        FlushInstructionCache(GetCurrentProcess(), base + kRvaTextCbSlot, sizeof(void *));
    }
    if (VirtualProtect(base + kRvaTsSlotPair, sizeof(void *), PAGE_READWRITE, &old_prot)) {
        void *orig_pair = (void *)(base + kRvaMeasurePair);
        void *cur_pair = nullptr;
        memcpy(&cur_pair, base + kRvaTsSlotPair, sizeof(cur_pair));
        if (cur_pair == (void *)&measure_pair_hook) {
            memcpy(base + kRvaTsSlotPair, &orig_pair, sizeof(orig_pair));
            FlushInstructionCache(GetCurrentProcess(), base + kRvaTsSlotPair, sizeof(void *));
        }
        VirtualProtect(base + kRvaTsSlotPair, sizeof(void *), old_prot, &tmp_prot);
    }
    if (VirtualProtect(base + kRvaTsSlotString, sizeof(void *), PAGE_READWRITE, &old_prot)) {
        void *orig_str = (void *)(base + kRvaMeasureString);
        void *cur_str = nullptr;
        memcpy(&cur_str, base + kRvaTsSlotString, sizeof(cur_str));
        if (cur_str == (void *)&measure_string_hook) {
            memcpy(base + kRvaTsSlotString, &orig_str, sizeof(orig_str));
            FlushInstructionCache(GetCurrentProcess(), base + kRvaTsSlotString, sizeof(void *));
        }
        VirtualProtect(base + kRvaTsSlotString, sizeof(void *), old_prot, &tmp_prot);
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

extern "C" int sr4_unicode_test_decode_glyph(unsigned int c) {
    return (int)(unsigned int)decode_glyph((wchar_t)c);
}

extern "C" int sr4_unicode_test_char_is_native(unsigned int c, int font_idx) {
    return char_is_native(c, 0, font_idx) ? 1 : 0;
}

extern "C" int sr4_unicode_test_prepare_overlay_text(const unsigned short *in, int in_len,
                                                     unsigned short *out, int cap) {
    return prepare_overlay_text((const wchar_t *)in, in_len, (wchar_t *)out, cap);
}

extern "C" int sr4_unicode_test_uk_run_native(const unsigned short *text, int len) {
    return uk_run_native((const wchar_t *)text, len) ? 1 : 0;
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

extern "C" void sr4_unicode_test_quad_aabb(const float q6[6], const float pos[2],
                                           const int cell[2], float out[4]) {
    if (!q6 || !pos || !cell || !out) return;
    quad_aabb(q6, pos, cell, out);
}

extern "C" void sr4_unicode_test_apply_quad(unsigned int *pixels, int w, int h,
                                            int l, int t, int r, int b,
                                            const float rgba[4]) {
    apply_quad_dib(pixels, w, h, l, t, r, b, rgba);
}

extern "C" int sr4_unicode_test_layer_seq(const int *depths, const unsigned *starts,
                                          const unsigned *ends, int ndocs, int owner_depth,
                                          double *out_seq) {
    return layer_synth_seq(depths, starts, ends, ndocs, owner_depth, out_seq);
}

extern "C" int sr4_unicode_test_stream_order(const unsigned *rec_seqs, int nrec,
                                             const unsigned *quad_seqs, int nquad,
                                             double synth_seq, int has_synth,
                                             double *out_keys, int *out_kinds, int cap) {
    double rk[kMaxRecords];
    double qk[kMaxQuads];
    StreamItem items[kMaxRecords + kMaxQuads + 2];
    int i, n, total;
    if (nrec < 0) nrec = 0;
    if (nquad < 0) nquad = 0;
    if (nrec > kMaxRecords) nrec = kMaxRecords;
    if (nquad > kMaxQuads) nquad = kMaxQuads;
    for (i = 0; i < nrec; i++) rk[i] = rec_seqs ? (double)rec_seqs[i] : 0.0;
    for (i = 0; i < nquad; i++) qk[i] = quad_seqs ? (double)quad_seqs[i] : 0.0;
    n = stream_merge(rk, nrec, qk, nquad, has_synth ? 1 : 0, synth_seq, items,
                     kMaxRecords + kMaxQuads + 2);
    if (!out_keys || !out_kinds || cap <= 0) return 0;
    total = n < cap ? n : cap;
    for (i = 0; i < total; i++) {
        out_keys[i] = items[i].key;
        out_kinds[i] = items[i].kind;
    }
    return total;
}

extern "C" int sr4_unicode_test_clip_from_doc(const void *doc, int *out_l, int *out_t,
                                              int *out_r, int *out_b) {
    ClipInfo c = clip_from_doc_buffer(doc);
    if (out_l) *out_l = c.l;
    if (out_t) *out_t = c.t;
    if (out_r) *out_r = c.r;
    if (out_b) *out_b = c.b;
    return (int)c.kind;
}

extern "C" int sr4_unicode_test_clamp_clip(int kind, int l, int t, int r, int b,
                                           int w, int h, int *out) {
    ClipInfo c;
    int tmp[4];
    c.l = l;
    c.t = t;
    c.r = r;
    c.b = b;
    c.kind = (unsigned char)kind;
    return clamp_clip_to(&c, w, h, out ? out : tmp);
}
#endif
