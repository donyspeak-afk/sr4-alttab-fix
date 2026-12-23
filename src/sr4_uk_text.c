/*
 * sr4_uk_text.c - native-engine Ukrainian glyph-code codec (see sr4_uk_text.h).
 *
 * Glyph-code map (matches tools/loc/build_loc.py and the VF3 patches in
 * src/sr4_native_font_data.c):
 *   ASCII 0x20..0x7E + \t \n \r      passthrough
 *   0x80=Є 0x81=є 0x82=Ґ 0x83=ґ      new slots (sr4_native_font)
 *   0x84=— 0x85=→ 0xAB=« 0xBB=»      new slots (sr4_native_font)
 *   0x124=Ё, 0x125..0x144=А..Я, 0x145..0x164=а..я, 0x165=ё
 *   0x166=– 0x167=‘ 0x168=’ 0x169=‚ 0x16A=“ 0x16B=” 0x16C=„
 *   0x16D=… 0x16E=€ 0x16F=™ 0x170=▯
 *   0xA9=©, 0xAE=®, 0xBA=º (№ -> 'N' 0xBA), 0xCF=Ї(Ï), 0xEF=ї(ï)
 *   І/і -> I/i (0x49/0x69); U+0301 combining acute dropped.
 */
#include "sr4_uk_text.h"

int sr4_uk_encode_raw_cp(uint32_t cp, uint16_t out[2]) {
    if (!out) return -1;

    /* Printable ASCII and the whitespace units the blob/label pipeline keeps. */
    if ((cp >= 0x20u && cp <= 0x7Eu) || cp == 0x09u || cp == 0x0Au || cp == 0x0Du) {
        out[0] = (uint16_t)cp;
        return 1;
    }

    /* Combining acute accent: dropped (only occurrence in the corpus is a
     * stress mark that has no glyph and no spacing in the VF3 font). */
    if (cp == 0x0301u) return 0;

    switch (cp) {
    /* New Ukrainian glyph slots. */
    case 0x0404u: out[0] = 0x80u; return 1; /* Є */
    case 0x0454u: out[0] = 0x81u; return 1; /* є */
    case 0x0490u: out[0] = 0x82u; return 1; /* Ґ */
    case 0x0491u: out[0] = 0x83u; return 1; /* ґ */
    case 0x2014u: out[0] = 0x84u; return 1; /* — */
    case 0x2192u: out[0] = 0x85u; return 1; /* → */
    /* Existing low charlist slots shared with raw Latin-1/symbols. */
    case 0x00A9u: out[0] = 0xA9u; return 1; /* © */
    case 0x00ABu: out[0] = 0xABu; return 1; /* « */
    case 0x00AEu: out[0] = 0xAEu; return 1; /* ® */
    case 0x00BAu: out[0] = 0xBAu; return 1; /* º */
    case 0x00BBu: out[0] = 0xBBu; return 1; /* » */
    /* Ukrainian letters that reuse existing glyph shapes. */
    case 0x0406u: out[0] = 0x49u; return 1; /* І -> I */
    case 0x0456u: out[0] = 0x69u; return 1; /* і -> i */
    case 0x0407u: out[0] = 0xCFu; return 1; /* Ї -> Ï slot */
    case 0x0457u: out[0] = 0xEFu; return 1; /* ї -> ï slot */
    case 0x2116u: out[0] = 0x4Eu; out[1] = 0xBAu; return 2; /* № -> Nº */
    /* Cyrillic high slots. */
    case 0x0401u: out[0] = 0x124u; return 1; /* Ё */
    case 0x0451u: out[0] = 0x165u; return 1; /* ё */
    /* Punctuation high slots. */
    case 0x2013u: out[0] = 0x166u; return 1; /* – */
    case 0x2018u: out[0] = 0x167u; return 1; /* ‘ */
    case 0x2019u: out[0] = 0x168u; return 1; /* ’ */
    case 0x201Au: out[0] = 0x169u; return 1; /* ‚ */
    case 0x201Cu: out[0] = 0x16Au; return 1; /* “ */
    case 0x201Du: out[0] = 0x16Bu; return 1; /* ” */
    case 0x201Eu: out[0] = 0x16Cu; return 1; /* „ */
    case 0x2026u: out[0] = 0x16Du; return 1; /* … */
    case 0x20ACu: out[0] = 0x16Eu; return 1; /* € */
    case 0x2122u: out[0] = 0x16Fu; return 1; /* ™ */
    case 0x25AFu: out[0] = 0x170u; return 1; /* ▯ */
    default: break;
    }

    /* А..Я (0x125..0x144) and а..я (0x145..0x164): code = cp - 0x2EB. */
    if (cp >= 0x0410u && cp <= 0x044Fu) {
        out[0] = (uint16_t)(cp - 0x2EBu);
        return 1;
    }
    return -1;
}

int sr4_uk_encode_cp(uint32_t cp, uint16_t out[2]) {
    int k = sr4_uk_encode_raw_cp(cp, out);
    if (k >= 0) return k;
    if (!out) return -1;
    /* Already-emitted glyph-code units pass through (idempotence): new slots
     * 0x80..0x85, Ї/ї slots 0xCF/0xEF and the Cyrillic/punctuation range
     * 0x124..0x170 (the other emitted codes are also raw Unicode chars). */
    if ((cp >= 0x80u && cp <= 0x85u) || cp == 0xCFu || cp == 0xEFu ||
        (cp >= 0x124u && cp <= 0x170u)) {
        out[0] = (uint16_t)cp;
        return 1;
    }
    return -1;
}

int sr4_uk_is_glyph_code(uint32_t c) {
    if ((c >= 0x20u && c <= 0x7Eu) || c == 0x09u || c == 0x0Au || c == 0x0Du) return 1;
    if (c >= 0x80u && c <= 0x85u) return 1;
    switch (c) {
    case 0xA9u: case 0xABu: case 0xAEu: case 0xBAu:
    case 0xBBu: case 0xCFu: case 0xEFu:
        return 1;
    default:
        break;
    }
    return c >= 0x124u && c <= 0x170u;
}

uint32_t sr4_uk_decode_code(uint32_t c) {
    if (c < 0x80u) return c;
    switch (c) {
    case 0x80u: return 0x0404u; /* Є */
    case 0x81u: return 0x0454u; /* є */
    case 0x82u: return 0x0490u; /* Ґ */
    case 0x83u: return 0x0491u; /* ґ */
    case 0x84u: return 0x2014u; /* — */
    case 0x85u: return 0x2192u; /* → */
    case 0xA9u: return 0x00A9u; /* © */
    case 0xABu: return 0x00ABu; /* « */
    case 0xAEu: return 0x00AEu; /* ® */
    case 0xBAu: return 0x00BAu; /* º */
    case 0xBBu: return 0x00BBu; /* » */
    case 0xCFu: return 0x0407u; /* Ї */
    case 0xEFu: return 0x0457u; /* ї */
    default: break;
    }
    if (c == 0x124u) return 0x0401u; /* Ё */
    if (c >= 0x125u && c <= 0x164u) return c + 0x2EBu; /* А..Я, а..я */
    if (c == 0x165u) return 0x0451u; /* ё */
    switch (c) {
    case 0x166u: return 0x2013u; /* – */
    case 0x167u: return 0x2018u; /* ‘ */
    case 0x168u: return 0x2019u; /* ’ */
    case 0x169u: return 0x201Au; /* ‚ */
    case 0x16Au: return 0x201Cu; /* “ */
    case 0x16Bu: return 0x201Du; /* ” */
    case 0x16Cu: return 0x201Eu; /* „ */
    case 0x16Du: return 0x2026u; /* … */
    case 0x16Eu: return 0x20ACu; /* € */
    case 0x16Fu: return 0x2122u; /* ™ */
    case 0x170u: return 0x25AFu; /* ▯ */
    default: break;
    }
    return c;
}

/* Reads one code point from in[*pos..n); returns 0 on a lone/unpaired surrogate. */
static int uk_next_cp(const uint16_t *in, int n, int *pos, uint32_t *out_cp) {
    int i = *pos;
    uint32_t c = in[i];
    if (c >= 0xD800u && c <= 0xDBFFu) {
        if (i + 1 < n && in[i + 1] >= 0xDC00u && in[i + 1] <= 0xDFFFu) {
            *out_cp = 0x10000u + ((c - 0xD800u) << 10) + (uint32_t)(in[i + 1] - 0xDC00u);
            *pos = i + 2;
            return 1;
        }
        return 0;
    }
    if (c >= 0xDC00u && c <= 0xDFFFu) return 0;
    *out_cp = c;
    *pos = i + 1;
    return 1;
}

static int uk_encode_units_impl(const uint16_t *in, int in_n, uint16_t *out,
                                int cap, int *out_n, int strict) {
    int i, need = 0, written = 0;
    uint16_t tmp[2];

    if (out_n) *out_n = 0;
    if (in_n < 0 || cap < 0) return 0;
    if (in_n == 0) return 1;
    if (!in || !out || cap <= 0) return 0;

    /* Reject overlapping buffers: an expansion (№ -> 2 units) could overwrite
     * unread input, and the all-or-nothing contract is easiest to keep with
     * distinct source/destination storage. */
    {
        uintptr_t a = (uintptr_t)(const void *)in;
        uintptr_t b = (uintptr_t)(const void *)out;
        uintptr_t a_end = a + (uintptr_t)in_n * sizeof(uint16_t);
        uintptr_t b_end = b + (uintptr_t)cap * sizeof(uint16_t);
        if (a < b_end && b < a_end) return 0;
    }

    /* Pass 1: validate the whole string and count the output units. */
    for (i = 0; i < in_n; ) {
        uint32_t cp;
        int k;
        if (!uk_next_cp(in, in_n, &i, &cp)) return 0;
        k = strict ? sr4_uk_encode_raw_cp(cp, tmp) : sr4_uk_encode_cp(cp, tmp);
        if (k < 0) return 0;
        need += k;
        if (need > cap) return 0;
    }

    /* Pass 2: write (validated above, cannot fail). */
    for (i = 0; i < in_n; ) {
        uint32_t cp;
        int k;
        uk_next_cp(in, in_n, &i, &cp);
        k = strict ? sr4_uk_encode_raw_cp(cp, tmp) : sr4_uk_encode_cp(cp, tmp);
        if (k <= 0) continue;
        out[written++] = tmp[0];
        if (k == 2) out[written++] = tmp[1];
    }
    if (out_n) *out_n = written;
    return 1;
}

int sr4_uk_encode_units(const uint16_t *in, int in_n, uint16_t *out, int cap,
                        int *out_n) {
    return uk_encode_units_impl(in, in_n, out, cap, out_n, 0);
}

int sr4_uk_encode_raw_units(const uint16_t *in, int in_n, uint16_t *out, int cap,
                            int *out_n) {
    return uk_encode_units_impl(in, in_n, out, cap, out_n, 1);
}
