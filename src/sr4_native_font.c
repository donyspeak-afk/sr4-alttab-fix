/*
 * sr4_native_font.c - in-memory VF3 patch + D3D11 atlas upload for [ui] uk
 * (see sr4_native_font.h). Memory-only, build-locked, fail-closed.
 *
 * Hooks the build-locked font loader 0xBF8870 (prologue
 * 48 89 5C 24 08 ...; replays the 5-byte prologue in a trampoline, then
 * jumps to target+5). After the original returns the new font index, the
 * registry slot [base+0x6AE7060 + index*8] is inspected: if its VF3 header
 * names font_body.peg / font_header_pc.peg and all layout invariants match
 * g_sr4_nf_body / g_sr4_nf_header, the 8 new UK glyph entries/atlas coords
 * are patched in place and the texture handle (+0x238) is recorded.
 *
 * The engine's live us<->uk switch is same-index (no font reload), so
 * Present also has a registry-scan fallback that patches the already loaded
 * fonts when UK mode is active. The engine creates the atlas textures
 * IMMUTABLE, so once per font generation the atlas is replaced through the
 * verified chain: 0xB7AC30(handle,1) -> entry+8 texinfo -> texinfo+0x38
 * 24-byte view record { ID3D11Texture2D*, SRV0, SRV1 } -> clone texture to
 * DEFAULT via [base+0x7667C70] CreateTexture2D -> context CopyResource from
 * the immutable original -> UpdateSubresource changed-block boxes -> create
 * matching SRVs (formats read via ID3D11ShaderResourceView::GetDesc) -> swap
 * the SRV pointers in the view record. Fail-closed at every step.
 */
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#pragma warning(push)
#pragma warning(disable: 4201) /* nonstandard extension: nameless struct/union in d3d11.h */
#include <d3d11.h>
#pragma warning(pop)
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>

#include "sr4_native_font.h"
#include "sr4_native_font_data.h"
#include "sr4_config.h"
#include "sr4_log.h"

#define SR4_NF_RVA_FONT_LOAD      0xBF8870u
#define SR4_NF_RVA_RESOLVE_TEX    0xB7AC30u
#define SR4_NF_RVA_FONT_REGISTRY  0x6AE7060u
#define SR4_NF_RVA_FONT_COUNT     0x6AE504Cu
#define SR4_NF_RVA_D3D_DEVICE     0x7667C70u
#define SR4_NF_RVA_D3D_CONTEXT    0x7667C78u

#define SR4_NF_KIND_BODY   0
#define SR4_NF_KIND_HEADER 1
#define SR4_NF_KIND_COUNT  2

/* First 5 bytes are replaced by E9 rel32; the full 20-byte prefix must match
 * the build-locked loader (48 89 5c 24 08 48 89 6c 24 10 48 89 74 24 18 57 48 83 ec 20). */
static const unsigned char g_nf_prologue[5] = { 0x48, 0x89, 0x5C, 0x24, 0x08 };
static const unsigned char g_nf_sig[20] = {
    0x48, 0x89, 0x5C, 0x24, 0x08, 0x48, 0x89, 0x6C, 0x24, 0x10,
    0x48, 0x89, 0x74, 0x24, 0x18, 0x57, 0x48, 0x83, 0xEC, 0x20
};

typedef int (__fastcall *NfFontLoadFn)(const char *name, void *ctx, int slot);
typedef void *(__fastcall *NfResolveTexFn)(int handle, unsigned char one);
typedef void (STDMETHODCALLTYPE *NfGetResourceFn)(void *self, void **resource);
typedef ULONG (STDMETHODCALLTYPE *NfReleaseFn)(void *self);
typedef void (STDMETHODCALLTYPE *NfGetDescFn)(void *self, D3D11_TEXTURE2D_DESC *desc);
typedef void (STDMETHODCALLTYPE *NfUpdateSubresourceFn)(void *self, void *dst,
    UINT subresource, const D3D11_BOX *box, const void *src,
    UINT row_pitch, UINT depth_pitch);
typedef void (STDMETHODCALLTYPE *NfCopyResourceFn)(void *self, void *dst, void *src);
typedef void (STDMETHODCALLTYPE *NfSrvGetDescFn)(void *self,
    D3D11_SHADER_RESOURCE_VIEW_DESC *desc);
typedef HRESULT (STDMETHODCALLTYPE *NfDeviceCreateTexture2DFn)(void *self,
    const D3D11_TEXTURE2D_DESC *desc, const D3D11_SUBRESOURCE_DATA *initial,
    ID3D11Texture2D **texture);
typedef HRESULT (STDMETHODCALLTYPE *NfDeviceCreateSrvFn)(void *self,
    ID3D11Resource *resource, const D3D11_SHADER_RESOURCE_VIEW_DESC *desc,
    ID3D11ShaderResourceView **view);

typedef struct NfAtlasInfo {
    unsigned int src_usage;
    unsigned int src_fmt;
    unsigned int srv_fmt[2];
    unsigned int had_view[2];
    void *record;
} NfAtlasInfo;

typedef struct NfFontState {
    void *font;             /* last patched VF3 pointer */
    void *bad_font;         /* VF3 pointer that failed validation (skip in scan) */
    unsigned int handle;    /* font+0x238 texture handle */
    int patched;            /* VF3 entries/atlas coords patched for font */
    int upload_ok;          /* atlas uploaded for the current patch generation */
    int hard_failed;        /* texture desc/API failure recorded for fail_gen */
    unsigned int fail_gen;
} NfFontState;

static SRWLOCK g_nf_lock = SRWLOCK_INIT;
static NfFontState g_nf_state[SR4_NF_KIND_COUNT];
static unsigned int g_nf_gen = 1;
static unsigned char *g_nf_base = NULL;
static NfFontLoadFn g_nf_tramp = NULL;
static int g_nf_installed = 0;
static volatile LONG g_nf_ready = 0;     /* both fonts patched + atlases uploaded */
static volatile LONG64 g_nf_last_try = 0; /* GetTickCount64 of last pending scan */
static LONG g_nf_patch_logs[SR4_NF_KIND_COUNT] = { 0, 0 };
static LONG g_nf_fail_logs = 0;
static LONG g_nf_upload_logs[SR4_NF_KIND_COUNT] = { 0, 0 };
static LONG g_nf_upload_fail_logs[SR4_NF_KIND_COUNT] = { 0, 0 };
static LONG g_nf_pending_logs[SR4_NF_KIND_COUNT] = { 0, 0 };
static LONG g_nf_install_logged = 0;

/* --------------------------------------------------------------- readers */

static uint32_t nf_read_u32(const unsigned char *p, unsigned int off) {
    uint32_t v = 0;
    memcpy(&v, p + off, sizeof(v));
    return v;
}

static int32_t nf_read_i32(const unsigned char *p, unsigned int off) {
    int32_t v = 0;
    memcpy(&v, p + off, sizeof(v));
    return v;
}

static int16_t nf_read_i16(const unsigned char *p, unsigned int off) {
    int16_t v = 0;
    memcpy(&v, p + off, sizeof(v));
    return v;
}

static const Sr4NfFontDesc *nf_desc(int kind) {
    return kind == SR4_NF_KIND_HEADER ? &g_sr4_nf_header : &g_sr4_nf_body;
}

/* Bounded fixed-field string compare (field maxlen bytes incl. NUL). */
static int nf_field_equals(const unsigned char *p, unsigned int off,
                           unsigned int maxlen, const char *want) {
    size_t wl = strlen(want), i;
    if (wl + 1 > maxlen) return 0;
    for (i = 0; i < wl; i++) {
        if (p[off + i] != (unsigned char)want[i]) return 0;
    }
    return p[off + wl] == 0;
}

static int nf_ptr_equals(const unsigned char *p, unsigned int off, const void *want) {
    uintptr_t got = 0;
    memcpy(&got, p + off, sizeof(got));
    return got == (uintptr_t)want;
}

/* Returns SR4_NF_KIND_BODY/HEADER when the VF3 name field matches a known
 * descriptor, -1 for any other font (or non-VF3/garbage header). */
static int nf_identify_kind(const unsigned char *p) {
    int i;
    if (nf_read_u32(p, 0) != 0x56464E54u /* "TNFV" */) return -1;
    if (nf_read_i32(p, 4) != 4) return -1;
    for (i = 0; i < SR4_NF_KIND_COUNT; i++) {
        if (nf_field_equals(p, 0x28, 0x100, nf_desc(i)->vf3_name)) return i;
    }
    return -1;
}

/* ----------------------------------------------------- descriptor checks */

static int nf_format_ok(const Sr4NfFontDesc *d, DXGI_FORMAT fmt) {
    if (d->tex_bc == 2) {
        return fmt == DXGI_FORMAT_BC2_TYPELESS ||
               fmt == DXGI_FORMAT_BC2_UNORM ||
               fmt == DXGI_FORMAT_BC2_UNORM_SRGB;
    }
    if (d->tex_bc == 3) {
        return fmt == DXGI_FORMAT_BC3_TYPELESS ||
               fmt == DXGI_FORMAT_BC3_UNORM ||
               fmt == DXGI_FORMAT_BC3_UNORM_SRGB;
    }
    return 0;
}

/* Validates the embedded descriptor against itself and its block payload
 * (no game memory touched). Used at install and by the offline tests. */
static int nf_desc_static_ok(const Sr4NfFontDesc *d) {
    unsigned int i;
    uint64_t off = 0;
    if (!d || !d->vf3_name || !d->tex_name || !d->patches || !d->mips || !d->blocks) return 0;
    if (!d->vf3_name[0] || !d->tex_name[0]) return 0;
    if (d->vf3_size == 0 || d->count == 0 || d->count > 4096) return 0;
    if (d->tex_w < 4 || d->tex_h < 4 || d->tex_mips == 0 || d->tex_mips > 16) return 0;
    if (d->tex_bc != 2 && d->tex_bc != 3) return 0;
    if (d->line_h <= 0 || d->cell_h <= 0) return 0;
    if (d->off_ent != 0x250u + (unsigned int)d->kern * 6u) return 0;
    if (d->off_sx != d->off_ent + d->count * 16u) return 0;
    if (d->off_sy != d->off_sx + d->count * 4u) return 0;
    if (d->vf3_size != d->off_sy + d->count * 4u) return 0;
    if (d->patch_count == 0 || d->mip_count == 0) return 0;

    for (i = 0; i < d->patch_count; i++) {
        const Sr4NfVf3Patch *pt = &d->patches[i];
        unsigned int idx, eoff, xoff, yoff;
        int same_orig;
        if (pt->code < d->first || pt->code >= d->first + d->count) return 0;
        idx = pt->code - d->first;
        eoff = d->off_ent + idx * 16u;
        xoff = d->off_sx + idx * 4u;
        yoff = d->off_sy + idx * 4u;
        if (pt->entry_off != eoff || pt->x_off != xoff || pt->y_off != yoff) return 0;
        if (pt->cursor <= 0 || pt->advance != pt->cursor) return 0;
        if ((uint64_t)pt->x + (unsigned int)pt->cursor > d->tex_w) return 0;
        if ((uint64_t)pt->y + (unsigned int)d->cell_h > d->tex_h) return 0;
        same_orig = pt->orig_entry[0] == pt->cursor &&
                    pt->orig_entry[1] == pt->advance &&
                    pt->orig_entry[2] == 0 &&
                    pt->orig_entry[3] == -1 &&
                    pt->orig_entry[4] == 0 &&
                    pt->orig_x == pt->x && pt->orig_y == pt->y;
        if (same_orig) return 0; /* original and target must be distinguishable */
    }

    for (i = 0; i < d->mip_count; i++) {
        const Sr4NfMipBox *b = &d->mips[i];
        uint32_t mw, mh, bw, bh;
        uint64_t len;
        if (b->mip >= d->tex_mips) return 0;
        if ((b->left & 3u) || (b->top & 3u) || (b->right & 3u) || (b->bottom & 3u)) return 0;
        if (b->right <= b->left || b->bottom <= b->top) return 0;
        mw = d->tex_w >> b->mip;
        mh = d->tex_h >> b->mip;
        if (mw == 0) mw = 1;
        if (mh == 0) mh = 1;
        bw = ((mw + 3u) / 4u) * 4u;
        bh = ((mh + 3u) / 4u) * 4u;
        if (b->right > bw || b->bottom > bh) return 0;
        len = (uint64_t)((b->right - b->left) / 4u) *
              (uint64_t)((b->bottom - b->top) / 4u) * 16u;
        if (b->data_len != len) return 0;
        if (b->data_off != off) return 0;
        off += len;
        if (off > d->blocks_len) return 0;
    }
    if (off != d->blocks_len) return 0;
    return 1;
}

static int nf_texture_desc_ok(const Sr4NfFontDesc *d, const D3D11_TEXTURE2D_DESC *td,
                              char *err, size_t errcap) {
    int bad = 0;
    if (td->Width != d->tex_w || td->Height != d->tex_h) bad = 1;
    if (td->MipLevels != d->tex_mips) bad = 1;
    if (td->ArraySize != 1) bad = 1;
    if (td->SampleDesc.Count != 1 || td->SampleDesc.Quality != 0) bad = 1;
    if ((td->BindFlags & D3D11_BIND_SHADER_RESOURCE) == 0) bad = 1;
    if (td->Usage != D3D11_USAGE_IMMUTABLE && td->Usage != D3D11_USAGE_DEFAULT) bad = 1;
    if (td->CPUAccessFlags != 0) bad = 1;
    if (!nf_format_ok(d, td->Format)) bad = 1;
    if (!bad) return 1;
    if (err && errcap) {
        _snprintf(err, errcap,
                  "texture desc mismatch: %ux%u mips=%u array=%u fmt=%u usage=%u sample=%u/%u bind=0x%x cpu=0x%x "
                  "(expected %ux%u mips=%u BC%u family, immutable/default usage, array 1)",
                  td->Width, td->Height, td->MipLevels, td->ArraySize, (unsigned)td->Format,
                  (unsigned)td->Usage, td->SampleDesc.Count, td->SampleDesc.Quality,
                  td->BindFlags, td->CPUAccessFlags,
                  d->tex_w, d->tex_h, d->tex_mips, d->tex_bc);
        err[errcap - 1] = 0;
    }
    return 0;
}

static int nf_srv_desc_ok(const Sr4NfFontDesc *d, const D3D11_SHADER_RESOURCE_VIEW_DESC *sd,
                          char *err, size_t errcap) {
    int fmt_ok = 0;
    if (d->tex_bc == 2) {
        fmt_ok = (sd->Format == DXGI_FORMAT_BC2_UNORM ||
                  sd->Format == DXGI_FORMAT_BC2_UNORM_SRGB);
    } else if (d->tex_bc == 3) {
        fmt_ok = (sd->Format == DXGI_FORMAT_BC3_UNORM ||
                  sd->Format == DXGI_FORMAT_BC3_UNORM_SRGB);
    }
    if (fmt_ok && sd->ViewDimension == D3D11_SRV_DIMENSION_TEXTURE2D &&
        sd->Texture2D.MostDetailedMip == 0 &&
        (sd->Texture2D.MipLevels == d->tex_mips || sd->Texture2D.MipLevels == 0xFFFFFFFFu)) {
        return 1;
    }
    if (err && errcap) {
        _snprintf(err, errcap,
                  "view desc mismatch: fmt=%u dim=%u mip0=%u mips=%u (expected BC%u typed TEXTURE2D all mips)",
                  (unsigned)sd->Format, (unsigned)sd->ViewDimension,
                  sd->Texture2D.MostDetailedMip, sd->Texture2D.MipLevels, d->tex_bc);
        err[errcap - 1] = 0;
    }
    return 0;
}

/* -------------------------------------------------- VF3 validate / patch */

#define NF_FAIL(...) do { \
    if (err && errcap) { \
        _snprintf(err, errcap, __VA_ARGS__); \
        err[errcap - 1] = 0; \
    } \
    return 0; \
} while (0)

/* Validates the in-memory VF3 against the descriptor and applies (or
 * recognises as already applied) all new-glyph entry/atlas patches.
 * Caller holds g_nf_lock and wraps this in SEH. */
static int nf_validate_and_patch(unsigned char *font, const Sr4NfFontDesc *d,
                                 int *already_out, char *err, size_t errcap) {
    int32_t count, first, spacing, kern;
    int16_t line_h, cell_h;
    uint32_t off_ent, off_sx, off_sy;
    unsigned int i;
    int have_orig = 0, have_applied = 0;

    if (!font) NF_FAIL("null font pointer");
    if (nf_read_u32(font, 0) != 0x56464E54u) NF_FAIL("bad TNFV magic 0x%08x", nf_read_u32(font, 0));
    if (nf_read_i32(font, 4) != 4) NF_FAIL("unexpected VF3 version %d", (int)nf_read_i32(font, 4));
    count = nf_read_i32(font, 8);
    first = nf_read_i32(font, 12);
    line_h = nf_read_i16(font, 0x14);
    cell_h = nf_read_i16(font, 0x16);
    spacing = nf_read_i32(font, 0x1C);
    kern = nf_read_i32(font, 0x20);
    if (count != (int32_t)d->count || first != (int32_t)d->first)
        NF_FAIL("count/first %d/%d != %u/%u", count, first, d->count, d->first);
    if (line_h != (int16_t)d->line_h || cell_h != (int16_t)d->cell_h)
        NF_FAIL("line_h/cell_h %d/%d != %d/%d", line_h, cell_h, d->line_h, d->cell_h);
    if (spacing != d->spacing) NF_FAIL("spacing %d != %d", spacing, d->spacing);
    if (kern < 0 || (unsigned int)kern != d->kern) NF_FAIL("kern %d != %u", kern, d->kern);
    if (!nf_field_equals(font, 0x28, 0x100, d->vf3_name))
        NF_FAIL("VF3 name1 mismatch (expected %s)", d->vf3_name);
    if (!nf_field_equals(font, 0x128, 0x100, d->tex_name))
        NF_FAIL("VF3 texture name mismatch (expected %s)", d->tex_name);

    off_ent = 0x250u + (unsigned int)kern * 6u;
    off_sx = off_ent + d->count * 16u;
    off_sy = off_sx + d->count * 4u;
    if (off_ent != d->off_ent || off_sx != d->off_sx || off_sy != d->off_sy)
        NF_FAIL("computed offsets %u/%u/%u != descriptor %u/%u/%u",
                off_ent, off_sx, off_sy, d->off_ent, d->off_sx, d->off_sy);
    if (!nf_ptr_equals(font, 0x228, font + 0x250) ||
        !nf_ptr_equals(font, 0x230, font + d->off_ent) ||
        !nf_ptr_equals(font, 0x240, font + d->off_sx) ||
        !nf_ptr_equals(font, 0x248, font + d->off_sy))
        NF_FAIL("VF3 internal table pointers do not match layout");

    for (i = 0; i < d->patch_count; i++) {
        const Sr4NfVf3Patch *pt = &d->patches[i];
        unsigned int idx = pt->code - d->first;
        unsigned int eoff = d->off_ent + idx * 16u;
        unsigned int xoff = d->off_sx + idx * 4u;
        unsigned int yoff = d->off_sy + idx * 4u;
        int32_t cur, adv, unk;
        int16_t k0, k1;
        uint32_t ax, ay;
        int is_orig_entry, is_new_entry, is_orig_xy, is_new_xy;

        if (eoff != pt->entry_off || xoff != pt->x_off || yoff != pt->y_off)
            NF_FAIL("patch 0x%02x descriptor offsets inconsistent", pt->code);
        cur = nf_read_i32(font, eoff);
        adv = nf_read_i32(font, eoff + 4);
        unk = nf_read_i32(font, eoff + 8);
        k0 = nf_read_i16(font, eoff + 12);
        k1 = nf_read_i16(font, eoff + 14);
        ax = nf_read_u32(font, xoff);
        ay = nf_read_u32(font, yoff);
        is_orig_entry = (cur == pt->orig_entry[0] && adv == pt->orig_entry[1] &&
                         unk == pt->orig_entry[2] && k0 == (int16_t)pt->orig_entry[3] &&
                         k1 == (int16_t)pt->orig_entry[4]);
        is_new_entry = (cur == pt->cursor && adv == pt->advance && unk == 0 &&
                        k0 == -1 && k1 == 0);
        is_orig_xy = (ax == pt->orig_x && ay == pt->orig_y);
        is_new_xy = (ax == pt->x && ay == pt->y);
        if (is_orig_entry && is_orig_xy) {
            have_orig = 1;
        } else if (is_new_entry && is_new_xy) {
            have_applied = 1;
        } else {
            NF_FAIL("glyph 0x%02x unexpected current state entry=(%d,%d,%d,%d,%d) xy=(%u,%u)",
                    pt->code, cur, adv, unk, k0, k1, ax, ay);
        }
    }
    if (have_orig && have_applied) NF_FAIL("glyph slots partially patched; refusing mixed state");
    if (have_applied) {
        *already_out = 1;
        return 1;
    }

    for (i = 0; i < d->patch_count; i++) {
        const Sr4NfVf3Patch *pt = &d->patches[i];
        int32_t v;
        int16_t s;
        v = pt->cursor;
        memcpy(font + pt->entry_off + 0, &v, 4);
        v = pt->advance;
        memcpy(font + pt->entry_off + 4, &v, 4);
        v = 0;
        memcpy(font + pt->entry_off + 8, &v, 4);
        s = -1; /* no kerning entry */
        memcpy(font + pt->entry_off + 12, &s, 2);
        s = 0;
        memcpy(font + pt->entry_off + 14, &s, 2);
        memcpy(font + pt->x_off, &pt->x, 4);
        memcpy(font + pt->y_off, &pt->y, 4);
    }
    *already_out = 0;
    return 1;
}

/* SEH wrapper for nf_validate_and_patch + texture-handle read. */
static int nf_patch_seh(unsigned char *font, const Sr4NfFontDesc *d,
                        int *already_out, unsigned int *handle_out,
                        char *err, size_t errcap) {
    volatile int ok = 0;
    volatile unsigned long exc = 0;
    __try {
        int already = 0;
        unsigned int handle = 0;
        if (nf_validate_and_patch(font, d, &already, err, errcap)) {
            handle = nf_read_u32(font, 0x238);
            *already_out = already;
            *handle_out = handle;
            ok = 1;
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        exc = GetExceptionCode();
        ok = 0;
    }
    if (exc) {
        _snprintf(err, errcap, "exception 0x%08lx while validating VF3", (unsigned long)exc);
        if (errcap) err[errcap - 1] = 0;
    }
    return (int)ok;
}

/* Identifies + patches one loaded font if it is the body/header font.
 * `where` describes the caller for logs ("loader hook" / "registry scan"). */
static void nf_process_font(void *font, const char *where) {
    unsigned char *p = (unsigned char *)font;
    int kind = -1;
    char err[192];
    int already = 0;
    unsigned int handle = 0;
    const Sr4NfFontDesc *d;

    if (!font) return;
    err[0] = 0;
    {
        volatile int k = -1;
        __try {
            k = nf_identify_kind(p);
        } __except (EXCEPTION_EXECUTE_HANDLER) {
            k = -1;
        }
        kind = (int)k;
    }
    if (kind < 0) return;
    d = nf_desc(kind);

    AcquireSRWLockExclusive(&g_nf_lock);
    if (g_sr4_cfg.ui_language != SR4_LANG_UK) {
        /* Non-UK reloads stay unpatched: drop any recorded state for this
         * font so a later reload to UK patches/uploads fresh fonts. */
        if (g_nf_state[kind].font != NULL || g_nf_state[kind].patched) {
            sr4_log(SR4_LOG_INFO,
                    "native font: %s reloaded outside UK mode (%s); recorded patch state cleared",
                    d->vf3_name, where);
        }
        memset(&g_nf_state[kind], 0, sizeof(g_nf_state[kind]));
        InterlockedExchange(&g_nf_ready, 0);
        g_nf_gen++;
        ReleaseSRWLockExclusive(&g_nf_lock);
        return;
    }
    if (g_nf_state[kind].patched && g_nf_state[kind].font == font) {
        ReleaseSRWLockExclusive(&g_nf_lock);
        return;
    }
    if (g_nf_state[kind].bad_font == font) {
        ReleaseSRWLockExclusive(&g_nf_lock);
        return;
    }

    if (!nf_patch_seh(p, d, &already, &handle, err, sizeof(err))) {
        memset(&g_nf_state[kind], 0, sizeof(g_nf_state[kind]));
        g_nf_state[kind].bad_font = font;
        InterlockedExchange(&g_nf_ready, 0);
        g_nf_gen++;
        if (InterlockedIncrement(&g_nf_fail_logs) <= 8) {
            sr4_log(SR4_LOG_INFO,
                    "native font: %s VF3 validation FAILED (%s, %s); font left unpatched",
                    d->vf3_name, err[0] ? err : "unknown mismatch", where);
        }
        ReleaseSRWLockExclusive(&g_nf_lock);
        return;
    }

    g_nf_state[kind].font = font;
    g_nf_state[kind].bad_font = NULL;
    g_nf_state[kind].handle = handle;
    g_nf_state[kind].patched = 1;
    g_nf_state[kind].upload_ok = 0;
    g_nf_state[kind].hard_failed = 0;
    g_nf_state[kind].fail_gen = 0;
    InterlockedExchange(&g_nf_ready, 0);
    g_nf_gen++;
    if (InterlockedIncrement(&g_nf_patch_logs[kind]) <= 8) {
        sr4_log(SR4_LOG_INFO,
                "native font: %s VF3 %s in memory (%s, %u glyph slots, tex handle 0x%08x, gen %u)",
                d->vf3_name, already ? "patch already present" : "patched", where,
                d->patch_count, handle, g_nf_gen);
    }
    ReleaseSRWLockExclusive(&g_nf_lock);
}

/* ------------------------------------------------------ loader detour */

static int __fastcall nf_font_load_hook(const char *name, void *ctx, int slot) {
    int index = g_nf_tramp ? g_nf_tramp(name, ctx, slot) : -1;
    if (index >= 0 && g_nf_base) {
        volatile void *font = NULL;
        volatile int ok = 0;
        __try {
            unsigned char *arr = NULL;
            memcpy(&arr, g_nf_base + SR4_NF_RVA_FONT_REGISTRY, sizeof(arr));
            if (arr && index < 64) memcpy((void *)&font, arr + (size_t)index * 8, sizeof(font));
            ok = 1;
        } __except (EXCEPTION_EXECUTE_HANDLER) {
            ok = 0;
        }
        if (ok && font) nf_process_font((void *)font, "loader hook");
    }
    return index;
}

/* ---------------------------------------------------- registry fallback */

/* Reads the font registry snapshot into caller storage (SEH-guarded). */
static int nf_read_registry(unsigned char *base, int *count_out, void **arr_out) {
    volatile int ok = 0;
    __try {
        int c = *(volatile int *)(base + SR4_NF_RVA_FONT_COUNT);
        void *a = NULL;
        memcpy(&a, base + SR4_NF_RVA_FONT_REGISTRY, sizeof(a));
        *count_out = c;
        *arr_out = a;
        ok = 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ok = 0;
    }
    return (int)ok;
}

static int nf_all_patched(void) {
    int done;
    AcquireSRWLockShared(&g_nf_lock);
    done = g_nf_state[0].patched && g_nf_state[1].patched;
    ReleaseSRWLockShared(&g_nf_lock);
    return done;
}

/* Same-index us->uk live switches do not reload fonts: scan the font
 * registry for the body/header VF3 objects and patch them in place. */
static void nf_ensure_fonts(void) {
    unsigned char *base = g_nf_base;
    int count = 0, i, ok;
    void *arr = NULL;

    if (!base || g_sr4_cfg.ui_language != SR4_LANG_UK || nf_all_patched()) return;
    ok = nf_read_registry(base, &count, &arr);
    if (!ok || !arr || count <= 0 || count > 64) return;
    for (i = 0; i < count; i++) {
        volatile void *font = NULL;
        volatile int rok = 0;
        __try {
            memcpy((void *)&font, (const unsigned char *)arr + (size_t)i * 8, sizeof(font));
            rok = 1;
        } __except (EXCEPTION_EXECUTE_HANDLER) {
            rok = 0;
        }
        if (rok && font) nf_process_font((void *)font, "registry scan");
        if (nf_all_patched()) break;
    }
}

/* ----------------------------------------------------- D3D11 atlas upload */

static int nf_read_d3d_ptrs(unsigned char *base, void **dev_out, void **ctx_out) {
    volatile int ok = 0;
    __try {
        void *d = NULL, *c = NULL;
        memcpy(&d, base + SR4_NF_RVA_D3D_DEVICE, sizeof(d));
        memcpy(&c, base + SR4_NF_RVA_D3D_CONTEXT, sizeof(c));
        *dev_out = d;
        *ctx_out = c;
        ok = 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        ok = 0;
    }
    return (int)ok;
}

static void nf_com_release(void *obj) {
    if (!obj) return;
    __try {
        void **vt = *(void ***)obj;
        if (vt && vt[2]) ((NfReleaseFn)(void *)vt[2])(obj);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        /* corrupt vtable: leak one reference rather than crash */
    }
}

/* The engine's font atlases are D3D11_USAGE_IMMUTABLE. Clone the texture
 * into a DEFAULT texture (same dims/format/mips/array), copy the original
 * mip chain with CopyResource, upload the embedded changed-block boxes with
 * UpdateSubresource, create replacement SRVs matching each original view's
 * desc, and swap the SRV pointers inside the engine's 24-byte view record
 * { ID3D11Texture2D*, SRV0, SRV1 } (texinfo+0x38). All-or-nothing: the
 * record is touched only after all D3D calls succeeded. */
static int nf_replace_atlas_inner(unsigned char *base, const Sr4NfFontDesc *d,
                                  unsigned int handle, char *err, size_t errcap,
                                  int *pending_out, NfAtlasInfo *info) {
    void *dev = NULL, *ctx = NULL;
    void *entry = NULL, *texinfo = NULL, *rec = NULL;
    void *rec_ptrs[3] = { NULL, NULL, NULL };
    void *res = NULL;
    ID3D11Texture2D *clone = NULL;
    ID3D11ShaderResourceView *newv[2] = { NULL, NULL };
    D3D11_TEXTURE2D_DESC td, cd;
    D3D11_SHADER_RESOURCE_VIEW_DESC sdesc[2];
    int present[2] = { 0, 0 };
    void **svt = NULL, **rvt = NULL, **cvt = NULL, **dvt = NULL;
    int ok = 0;
    unsigned int i;
    HRESULT hr;
    void *cur[3];

    memset(info, 0, sizeof(*info));
    memset(&td, 0, sizeof(td));
    memset(sdesc, 0, sizeof(sdesc));
    *pending_out = 0;

    if (!nf_read_d3d_ptrs(base, &dev, &ctx) || !dev || !ctx) {
        *pending_out = 1;
        _snprintf(err, errcap, "D3D11 device/context not ready");
        goto cleanup;
    }
    entry = ((NfResolveTexFn)(void *)(base + SR4_NF_RVA_RESOLVE_TEX))((int)handle, 1);
    if (!entry) {
        *pending_out = 1;
        _snprintf(err, errcap, "texture registry entry 0x%08x not ready", handle);
        goto cleanup;
    }
    memcpy(&texinfo, (const unsigned char *)entry + 8, sizeof(texinfo));
    if (texinfo) memcpy(&rec, (const unsigned char *)texinfo + 0x38, sizeof(rec));
    if (!rec) {
        *pending_out = 1;
        _snprintf(err, errcap, "texture view record not ready (entry=%p texinfo=%p)", entry, texinfo);
        goto cleanup;
    }
    memcpy(rec_ptrs, rec, sizeof(rec_ptrs));
    if (!rec_ptrs[1] && !rec_ptrs[2]) {
        *pending_out = 1;
        _snprintf(err, errcap, "texture view record has no views");
        goto cleanup;
    }

    /* Read the source texture desc via the first available SRV. */
    svt = *(void ***)(rec_ptrs[1] ? rec_ptrs[1] : rec_ptrs[2]);
    if (!svt || !svt[7]) {
        _snprintf(err, errcap, "view vtable/GetResource missing");
        goto cleanup;
    }
    ((NfGetResourceFn)(void *)svt[7])(rec_ptrs[1] ? rec_ptrs[1] : rec_ptrs[2], &res);
    if (!res) {
        *pending_out = 1;
        _snprintf(err, errcap, "view GetResource returned null");
        goto cleanup;
    }
    rvt = *(void ***)res;
    if (!rvt || !rvt[10]) {
        _snprintf(err, errcap, "texture vtable/GetDesc missing");
        goto cleanup;
    }
    ((NfGetDescFn)(void *)rvt[10])(res, &td);
    if (!nf_texture_desc_ok(d, &td, err, errcap)) goto cleanup;

    /* Read each original SRV desc so the replacements match their formats. */
    for (i = 0; i < 2; i++) {
        void *v = rec_ptrs[i + 1];
        void **vvt;
        if (!v) continue;
        vvt = *(void ***)v;
        if (!vvt || !vvt[8]) {
            _snprintf(err, errcap, "view%u vtable/GetDesc missing", i);
            goto cleanup;
        }
        memset(&sdesc[i], 0, sizeof(sdesc[i]));
        ((NfSrvGetDescFn)(void *)vvt[8])(v, &sdesc[i]);
        if (!nf_srv_desc_ok(d, &sdesc[i], err, errcap)) goto cleanup;
        present[i] = 1;
    }

    dvt = *(void ***)dev;
    cvt = *(void ***)ctx;
    if (!dvt || !dvt[5] || !dvt[7]) {
        _snprintf(err, errcap, "device vtable/CreateTexture2D/CreateShaderResourceView missing");
        goto cleanup;
    }
    if (!cvt || !cvt[47] || !cvt[48]) {
        _snprintf(err, errcap, "context vtable/CopyResource/UpdateSubresource missing");
        goto cleanup;
    }

    cd = td;
    cd.Usage = D3D11_USAGE_DEFAULT;
    cd.CPUAccessFlags = 0;
    hr = ((NfDeviceCreateTexture2DFn)(void *)dvt[5])(dev, &cd, NULL, &clone);
    if (FAILED(hr) || !clone) {
        _snprintf(err, errcap, "CreateTexture2D(clone %ux%u mips=%u fmt=%u) failed hr=0x%08lx",
                  cd.Width, cd.Height, cd.MipLevels, (unsigned)cd.Format, (unsigned long)hr);
        goto cleanup;
    }
    ((NfCopyResourceFn)(void *)cvt[47])(ctx, (void *)clone, (void *)res);
    for (i = 0; i < d->mip_count; i++) {
        const Sr4NfMipBox *b = &d->mips[i];
        D3D11_BOX box;
        UINT row_pitch = ((b->right - b->left) / 4u) * 16u;
        box.left = b->left;
        box.top = b->top;
        box.front = 0;
        box.right = b->right;
        box.bottom = b->bottom;
        box.back = 1;
        ((NfUpdateSubresourceFn)(void *)cvt[48])(ctx, clone, b->mip, &box,
                                                 d->blocks + b->data_off, row_pitch, 0);
    }
    for (i = 0; i < 2; i++) {
        if (!present[i]) continue;
        hr = ((NfDeviceCreateSrvFn)(void *)dvt[7])(dev, (ID3D11Resource *)clone,
                                                   &sdesc[i], &newv[i]);
        if (FAILED(hr) || !newv[i]) {
            _snprintf(err, errcap, "CreateShaderResourceView[%u] failed hr=0x%08lx",
                      i, (unsigned long)hr);
            goto cleanup;
        }
    }

    /* Re-check the record just before the pointer swap. */
    memcpy(cur, rec, sizeof(cur));
    if (memcmp(cur, rec_ptrs, sizeof(cur)) != 0) {
        _snprintf(err, errcap, "view record changed during replacement");
        goto cleanup;
    }
    if (present[0]) {
        InterlockedExchangePointer((PVOID volatile *)&((void **)rec)[1], newv[0]);
        newv[0] = NULL;
    }
    if (present[1]) {
        InterlockedExchangePointer((PVOID volatile *)&((void **)rec)[2], newv[1]);
        newv[1] = NULL;
    }
    info->src_usage = (unsigned int)td.Usage;
    info->src_fmt = (unsigned int)td.Format;
    info->had_view[0] = present[0];
    info->had_view[1] = present[1];
    info->srv_fmt[0] = present[0] ? (unsigned int)sdesc[0].Format : 0u;
    info->srv_fmt[1] = present[1] ? (unsigned int)sdesc[1].Format : 0u;
    info->record = rec;
    ok = 1;

cleanup:
    if (!ok) {
        if (newv[0]) nf_com_release(newv[0]);
        if (newv[1]) nf_com_release(newv[1]);
    }
    if (clone) nf_com_release(clone);
    if (res) nf_com_release(res);
    if (errcap) err[errcap - 1] = 0;
    return ok;
}

static int nf_replace_atlas(unsigned char *base, const Sr4NfFontDesc *d,
                            unsigned int handle, char *err, size_t errcap,
                            int *pending_out, NfAtlasInfo *info) {
    volatile int ok = 0;
    volatile unsigned long exc = 0;
    err[0] = 0;
    *pending_out = 0;
    memset(info, 0, sizeof(*info));
    __try {
        ok = nf_replace_atlas_inner(base, d, handle, err, errcap, pending_out, info);
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        exc = GetExceptionCode();
        ok = 0;
    }
    if (exc) {
        _snprintf(err, errcap, "exception 0x%08lx during atlas replacement", (unsigned long)exc);
        if (errcap) err[errcap - 1] = 0;
        *pending_out = 0;
        return 0;
    }
    return (int)ok;
}

static void nf_upload_one(int kind) {
    const Sr4NfFontDesc *d = nf_desc(kind);
    NfFontState snap;
    NfAtlasInfo info;
    unsigned int gen;
    unsigned char *base = g_nf_base;
    char err[256];
    int pending = 0, hard = 0, uploaded = 0, committed = 0;

    if (!base) return;
    AcquireSRWLockShared(&g_nf_lock);
    snap = g_nf_state[kind];
    gen = g_nf_gen;
    ReleaseSRWLockShared(&g_nf_lock);

    if (g_sr4_cfg.ui_language != SR4_LANG_UK) return;
    if (!snap.patched || !snap.font || snap.handle == 0) return;
    if (snap.upload_ok) return;
    if (snap.hard_failed && snap.fail_gen == gen) return;

    err[0] = 0;
    memset(&info, 0, sizeof(info));
    uploaded = nf_replace_atlas(base, d, snap.handle, err, sizeof(err), &pending, &info);
    hard = !uploaded && !pending;

    if (uploaded) {
        AcquireSRWLockExclusive(&g_nf_lock);
        if (g_nf_gen == gen && g_nf_state[kind].patched &&
            g_nf_state[kind].handle == snap.handle) {
            g_nf_state[kind].upload_ok = 1;
            g_nf_state[kind].hard_failed = 0;
            committed = 1;
        }
        ReleaseSRWLockExclusive(&g_nf_lock);
        if (committed && InterlockedIncrement(&g_nf_upload_logs[kind]) <= 8) {
            unsigned int bytes = 0, j;
            for (j = 0; j < d->mip_count; j++) bytes += d->mips[j].data_len;
            sr4_log(SR4_LOG_INFO,
                    "native font: uploaded %s atlas patch (handle 0x%08x, gen %u, %u mip box(es), %u bytes)",
                    d->vf3_name, snap.handle, gen, d->mip_count, bytes);
            sr4_log(SR4_LOG_INFO,
                    "native font: %s atlas cloned+views swapped (handle 0x%08x, gen %u, %ux%u mips=%u src fmt=%u usage=%u -> DEFAULT, views=%u/%u, srv fmt=%u/%u, record %p)",
                    d->vf3_name, snap.handle, gen, d->tex_w, d->tex_h, d->tex_mips,
                    info.src_fmt, info.src_usage, info.had_view[0], info.had_view[1],
                    info.srv_fmt[0], info.srv_fmt[1], info.record);
        }
        return;
    }

    if (hard) {
        AcquireSRWLockExclusive(&g_nf_lock);
        if (g_nf_gen == gen && g_nf_state[kind].handle == snap.handle) {
            g_nf_state[kind].hard_failed = 1;
            g_nf_state[kind].fail_gen = gen;
        }
        ReleaseSRWLockExclusive(&g_nf_lock);
        if (InterlockedIncrement(&g_nf_upload_fail_logs[kind]) <= 4) {
            sr4_log(SR4_LOG_INFO,
                    "native font: %s atlas upload FAILED (handle 0x%08x, gen %u): %s; left unmodified",
                    d->vf3_name, snap.handle, gen, err[0] ? err : "unknown failure");
        }
    } else {
        if (InterlockedIncrement(&g_nf_pending_logs[kind]) <= 4) {
            sr4_log(SR4_LOG_INFO,
                    "native font: %s atlas texture not ready (handle 0x%08x, gen %u): %s; will retry",
                    d->vf3_name, snap.handle, gen, err[0] ? err : "pending");
        }
    }
}

/* ------------------------------------------------------------ public API */

int sr4_native_font_install(void) {
    unsigned char *base, *target, *mem, *stub, *tramp;
    DWORD old_prot = 0, tmp_prot = 0;
    intptr_t delta;
    int32_t rel;

    if (g_nf_installed) return 1;
    base = (unsigned char *)GetModuleHandleW(NULL);
    if (!base) return 0;
    g_nf_base = base;

    if (!nf_desc_static_ok(&g_sr4_nf_body) || !nf_desc_static_ok(&g_sr4_nf_header)) {
        if (InterlockedExchange(&g_nf_install_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO, "native font: embedded glyph patch data invalid; UK native fonts disabled");
        }
        return 0;
    }

    target = base + SR4_NF_RVA_FONT_LOAD;
    if (memcmp(target, g_nf_sig, sizeof(g_nf_sig)) != 0) {
        if (InterlockedExchange(&g_nf_install_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO,
                    "native font: font loader signature mismatch at rva 0x%x; UK native fonts disabled",
                    SR4_NF_RVA_FONT_LOAD);
        }
        return 0;
    }
    mem = NULL;
    {
        SYSTEM_INFO si;
        uintptr_t gran, start, step;
        GetSystemInfo(&si);
        gran = si.dwAllocationGranularity ? (uintptr_t)si.dwAllocationGranularity : 0x10000u;
        start = (uintptr_t)target & ~(gran - 1);
        for (step = gran; step < 0x60000000u; step += gran) {
            if (start + step > start) {
                void *p = VirtualAlloc((void *)(start + step), 4096,
                                       MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
                if (p) { mem = (unsigned char *)p; break; }
            }
            if (start > step) {
                void *p = VirtualAlloc((void *)(start - step), 4096,
                                       MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
                if (p) { mem = (unsigned char *)p; break; }
            }
        }
    }
    if (!mem) {
        if (InterlockedExchange(&g_nf_install_logged, 1) == 0) {
            sr4_log(SR4_LOG_INFO, "native font: no memory near font loader; UK native fonts disabled");
        }
        return 0;
    }
    stub = mem;
    tramp = mem + 64;
    /* stub: mov rax, hook; jmp rax */
    {
        uintptr_t p = (uintptr_t)&nf_font_load_hook;
        stub[0] = 0x48; stub[1] = 0xB8;
        memcpy(stub + 2, &p, sizeof(p));
        stub[10] = 0xFF; stub[11] = 0xE0;
    }
    /* tramp: replay 5-byte prologue; mov rax, target+5; jmp rax */
    memcpy(tramp, g_nf_prologue, sizeof(g_nf_prologue));
    {
        uintptr_t p = (uintptr_t)(target + 5);
        tramp[5] = 0x48; tramp[6] = 0xB8;
        memcpy(tramp + 7, &p, sizeof(p));
        tramp[15] = 0xFF; tramp[16] = 0xE0;
    }
    delta = (intptr_t)stub - (intptr_t)(target + 5);
    if (delta > 0x7FFFFFFFLL || delta < -0x80000000LL) {
        sr4_log(SR4_LOG_INFO, "native font: loader stub out of rel32 range; UK native fonts disabled");
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    rel = (int32_t)delta;
    g_nf_tramp = (NfFontLoadFn)(void *)tramp;
    FlushInstructionCache(GetCurrentProcess(), mem, 128);

    if (!VirtualProtect(target, sizeof(g_nf_prologue), PAGE_EXECUTE_READWRITE, &old_prot)) {
        sr4_log(SR4_LOG_INFO, "native font: VirtualProtect(loader) failed (err %lu); UK native fonts disabled",
                (unsigned long)GetLastError());
        g_nf_tramp = NULL;
        VirtualFree(mem, 0, MEM_RELEASE);
        return 0;
    }
    target[0] = 0xE9;
    memcpy(target + 1, &rel, sizeof(rel));
    VirtualProtect(target, sizeof(g_nf_prologue), old_prot, &tmp_prot);
    FlushInstructionCache(GetCurrentProcess(), target, sizeof(g_nf_prologue));

    g_nf_installed = 1;
    sr4_log(SR4_LOG_INFO,
            "native font: loader 0x%x hooked (stub %p, tramp %p); UK glyph patch data valid (%u + %u slots)",
            SR4_NF_RVA_FONT_LOAD, (void *)stub, (void *)tramp,
            g_sr4_nf_body.patch_count, g_sr4_nf_header.patch_count);
    return 1;
}

void sr4_native_font_present(void) {
    int i, done;
    LONGLONG now, last;
    if (!g_nf_base || g_sr4_cfg.ui_language != SR4_LANG_UK) return;
    if (InterlockedCompareExchange(&g_nf_ready, 0, 0) != 0) return;
    /* Throttle pending retries: Present runs every frame and loc_get_hook
     * can call this from boot-time string lookups. */
    now = (LONGLONG)GetTickCount64();
    last = InterlockedCompareExchange64(&g_nf_last_try, 0, 0);
    if (now - last < 25) return;
    InterlockedExchange64(&g_nf_last_try, now);
    nf_ensure_fonts();
    for (i = 0; i < SR4_NF_KIND_COUNT; i++) nf_upload_one(i);
    AcquireSRWLockShared(&g_nf_lock);
    done = g_nf_state[0].patched && g_nf_state[0].upload_ok &&
           g_nf_state[1].patched && g_nf_state[1].upload_ok;
    ReleaseSRWLockShared(&g_nf_lock);
    if (done) InterlockedExchange(&g_nf_ready, 1);
}

void sr4_native_font_on_font_setup(void) {
    if (!g_nf_base || g_sr4_cfg.ui_language != SR4_LANG_UK) return;
    nf_ensure_fonts();
}

#ifdef SR4_SELFTEST
int sr4_native_font_test_data_valid(void) {
    return nf_desc_static_ok(&g_sr4_nf_body) && nf_desc_static_ok(&g_sr4_nf_header);
}

int sr4_native_font_test_ready(void) {
    int ready;
    AcquireSRWLockShared(&g_nf_lock);
    ready = g_nf_state[0].patched && g_nf_state[0].upload_ok &&
            g_nf_state[1].patched && g_nf_state[1].upload_ok;
    ReleaseSRWLockShared(&g_nf_lock);
    return ready;
}
#endif
