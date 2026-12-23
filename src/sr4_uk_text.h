/*
 * sr4_uk_text.h - native-engine Ukrainian glyph-code codec.
 *
 * The game's VF3 bitmap fonts use per-language "charlist" glyph codes.
 * Official Slavic charlists share one 284-entry layout; Ukrainian reuses it
 * (Cyrillic in 0x124..0x165, punctuation 0x166..0x170, Latin I/i for І/і,
 * Latin-Ï/ï slots 0xCF/0xEF for Ї/ї) and adds 8 new glyph slots in unused
 * low codes patched in memory by sr4_native_font.c:
 *
 *   0x80=Є  0x81=є  0x82=Ґ  0x83=ґ
 *   0x84=—  0x85=→  0xAB=«  0xBB=»
 *
 * All functions are pure and allocation-free.
 */
#ifndef SR4_UK_TEXT_H
#define SR4_UK_TEXT_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Maps one Unicode code point to 1 or 2 UK glyph-code units.
 * Returns the unit count (1 or 2), 0 when the code point is dropped
 * (combining acute U+0301), or -1 when it has no UK glyph mapping.
 * Already-emitted glyph-code units are accepted as passthrough so encoding
 * an encoded string is idempotent (U+0301 excepted, which is dropped).
 * out must have room for 2 uint16_t units. */
int sr4_uk_encode_cp(uint32_t cp, uint16_t out[2]);

/* Strict raw-Unicode variant of sr4_uk_encode_cp: accepts only real source
 * characters (no passthrough of already-emitted glyph-code units), so raw
 * Latin-1 Ï/ï and Latin Extended-A letters Ĥ..ŷ are rejected instead of
 * being mistaken for glyph codes. Use this for raw UTF-8/Unicode text; keep
 * sr4_uk_encode_cp / sr4_uk_encode_units for already-encoded strings. */
int sr4_uk_encode_raw_cp(uint32_t cp, uint16_t out[2]);

/* True when c is a code unit the patched UK font path can draw natively:
 * printable ASCII, tab/LF/CR, the 8 new UK glyph slots and the low/high
 * charlist slots the UK encoder emits. Closed set: raw Unicode Cyrillic
 * (U+0400..) or other scripts are NOT glyph codes and need the overlay. */
int sr4_uk_is_glyph_code(uint32_t c);

/* Maps a UK glyph code back to the Unicode character it represents.
 * Units outside the UK glyph-code map are returned unchanged. */
uint32_t sr4_uk_decode_code(uint32_t c);

/* Encodes UTF-16 units in[0..in_n) to UK glyph codes, all-or-nothing.
 *   - returns 1 and writes *out_n units to out[] (no NUL terminator appended;
 *     out_n may be NULL) when every code point maps and the result fits cap;
 *   - returns 0 and writes nothing when any unit is unmappable (including
 *     lone/unpaired surrogates and supplementary code points), cap is too
 *     small, or in/out buffers overlap.
 * A zero-length input succeeds with *out_n = 0 (in/out may be NULL). */
int sr4_uk_encode_units(const uint16_t *in, int in_n, uint16_t *out, int cap,
                        int *out_n);

/* Strict raw-Unicode variant of sr4_uk_encode_units (uses
 * sr4_uk_encode_raw_cp). Same all-or-nothing / overlap / cap contract. */
int sr4_uk_encode_raw_units(const uint16_t *in, int in_n, uint16_t *out, int cap,
                            int *out_n);

#ifdef __cplusplus
}
#endif

#endif /* SR4_UK_TEXT_H */
