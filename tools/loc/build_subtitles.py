#!/usr/bin/env python3
"""Generate src/sr4_sub_data.c/.h - the baked English subtitle table.

Sources (extracted Steam Re-Elected locales, US English):
  * subtitle_us.le_strings   - cutscene subtitle lines (603 entries)
  * voice_us.le_strings      - ambient/dialog captions (16,797 entries)
  * voice_script_us          - voice script captions (1 entry)
  * dlc1/dlc2 <Subtitle> tags found in cutscene tables (*.cte_xtbl) that
    resolve through dlc1_us / dlc2_us (<Subtitle> entries are not present in
    subtitle_us; the base name is the DLC table name)

The generated table is a hash-sorted array consumed by sr4_loc_get_hook when
[ui] subtitles_en=1: any localized tag whose hash is in this table is served as
English regardless of the selected language.
"""
from __future__ import annotations

import glob
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import build_loc as B  # noqa: E402

EXTRACT = r"D:\sr4-re\extracted\relected"


def find_misc() -> str:
    for cand in (os.path.join(EXTRACT, "misc"),
                 os.path.join(EXTRACT, "misc", "misc")):
        if os.path.exists(os.path.join(cand, "subtitle_us.le_strings")):
            return cand
    raise SystemExit("subtitle_us.le_strings not found under " + EXTRACT)


def cutscene_tags() -> set[str]:
    pats = [
        os.path.join(EXTRACT, "cutscene_tables", "*.cte_xtbl"),
        os.path.join(EXTRACT, "dlc*_unpacked", "**", "*.cte_xtbl"),
        os.path.join(EXTRACT, "dlc*", "*.cte_xtbl"),
        os.path.join(EXTRACT, "dlc*", "**", "*.cte_xtbl"),
    ]
    files: list[str] = []
    for p in pats:
        files.extend(glob.glob(p, recursive=True))
    files = sorted(set(files))
    tags: set[str] = set()
    for f in files:
        try:
            s = open(f, "r", encoding="utf-8", errors="replace").read()
        except OSError:
            continue
        for m in re.finditer(r"<Subtitle>\s*([^<]+?)\s*</Subtitle>", s):
            tags.add(m.group(1).strip())
    return tags


def cwide(s: str) -> str:
    out = []
    for ch in s:
        o = ord(ch)
        if ch == "\\":
            out.append("\\\\")
        elif ch == '"':
            out.append("\\\"")
        elif 0x20 <= o < 0x7F:
            out.append(ch)
        elif ch == "\t":
            out.append("\\t")
        elif ch == "\n":
            out.append("\\n")
        elif ch == "\r":
            out.append("\\r")
        elif o <= 0xFFFF and not (0xD800 <= o <= 0xDFFF):
            out.append("\\u%04x" % o)
        else:
            raise ValueError("unsupported char U+%04X in %r" % (o, s[:40]))
    return 'L"' + "".join(out) + '"'


def main() -> int:
    misc = find_misc()
    tables: dict[str, dict[int, str]] = {}
    for base in ("subtitle", "voice", "voice_script", "dlc1", "dlc2", "dlc3",
                 "dlc4", "dlc5", "dlc6", "dlc7"):
        p = os.path.join(misc, "%s_us.le_strings" % base)
        if os.path.exists(p):
            tables[base] = B.parse_le_strings(p)
    entries: dict[int, str] = {}
    src: dict[str, int] = {}

    def add(base: str, h: int, text: str) -> None:
        if h in entries:
            return
        entries[h] = text
        src[base] = src.get(base, 0) + 1

    for base in ("subtitle", "voice", "voice_script"):
        for h, text in tables.get(base, {}).items():
            add(base, h, text)

    tags = cutscene_tags()
    extra = 0
    for tag in sorted(tags):
        h = B.crc_volition(tag)
        if h in entries:
            continue
        for base in ("dlc1", "dlc2", "dlc3", "dlc4", "dlc5", "dlc6", "dlc7"):
            t = tables.get(base, {})
            if h in t:
                add(base + "_tag", h, t[h])
                extra += 1
                break
        else:
            print("warning: cutscene subtitle tag unresolved: %s" % tag)

    items = sorted(entries.items())
    total_chars = sum(len(t) + 1 for _, t in items)
    print("misc: %s" % misc)
    print("cutscene tags: %d (resolved via dlc tables: %d)" % (len(tags), extra))
    print("entries by source: %s" % ", ".join("%s=%d" % kv for kv in sorted(src.items())))
    print("total entries: %d, utf-16 units incl NUL: %d, max len %d" %
          (len(items), total_chars, max(len(t) for _, t in items)))

    out_c = os.path.join(ROOT, "src", "sr4_sub_data.c")
    out_h = os.path.join(ROOT, "src", "sr4_sub_data.h")
    with open(out_h, "w", encoding="utf-8", newline="\n") as f:
        f.write(
            "/*\n"
            " * sr4_sub_data.h - generated English subtitle/caption table\n"
            " * (tools/loc/build_subtitles.py; do not edit).\n"
            " *\n"
            " * Sorted by hash. Used by sr4_loc_get_hook when [ui] subtitles_en=1:\n"
            " * hashes in this table resolve to the baked US English string.\n"
            " */\n"
            "#ifndef SR4_SUB_DATA_H\n"
            "#define SR4_SUB_DATA_H\n"
            "\n"
            "#include <wchar.h>\n"
            "\n"
            "typedef struct Sr4SubEntry {\n"
            "    unsigned int hash;\n"
            "    const wchar_t *text;\n"
            "} Sr4SubEntry;\n"
            "\n"
            "extern const Sr4SubEntry g_sr4_sub_hash[];\n"
            "extern const int g_sr4_sub_hash_count;\n"
            "\n"
            "#endif /* SR4_SUB_DATA_H */\n"
        )
    with open(out_c, "w", encoding="utf-8", newline="\n") as f:
        f.write(
            "/* Generated by tools/loc/build_subtitles.py - do not edit.\n"
            " * English subtitle + dialog caption table (US Re-Elected locales):\n"
            " * subtitle_us, voice_us, voice_script_us and the dlc1/dlc2 cutscene\n"
            " * <Subtitle> tags; %d entries, sorted by hash. */\n" % len(items)
        )
        f.write('#include "sr4_sub_data.h"\n\n')
        f.write("const Sr4SubEntry g_sr4_sub_hash[] = {\n")
        for h, text in items:
            f.write("    { 0x%08xu, %s },\n" % (h, cwide(text)))
        f.write("};\n")
        f.write("const int g_sr4_sub_hash_count = %d;\n" % len(items))
    print("wrote %s (%d bytes), %s (%d bytes)" %
          (out_c, os.path.getsize(out_c), out_h, os.path.getsize(out_h)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
