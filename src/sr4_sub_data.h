/*
 * sr4_sub_data.h - generated English subtitle/caption table
 * (tools/loc/build_subtitles.py; do not edit).
 *
 * Sorted by hash. Used by sr4_loc_get_hook when [ui] subtitles_en=1:
 * hashes in this table resolve to the baked US English string.
 */
#ifndef SR4_SUB_DATA_H
#define SR4_SUB_DATA_H

#include <wchar.h>

typedef struct Sr4SubEntry {
    unsigned int hash;
    const wchar_t *text;
} Sr4SubEntry;

extern const Sr4SubEntry g_sr4_sub_hash[];
extern const int g_sr4_sub_hash_count;

#endif /* SR4_SUB_DATA_H */
