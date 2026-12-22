#!/usr/bin/env python3
"""Read-only audit for the r130 localization work (issues 1, 4, 5, 6, 8, 12).

Checks, against the r130 research extracts, the canonical US corpus and the
generated full Ukrainian table (tools/loc/uk_strings.tsv -> src/sr4_loc_data.c):
  * tag coverage per category (loading/save/autosave, native dialogs, ticker,
    tag-keyed credits) is complete in uk_strings.tsv and every tag resolves in
    the US le_strings data (dead / platform-placeholder tags are excluded);
  * REQUIRED_R130_TAGS matches the union of the categories minus the release
    1.2.0 commit's UA_TAGS keys (pre-r130 baseline, 1e3831a);
  * uk_strings.tsv validates against the US corpus (no pending rows) and the
    generated g_sr4_loc_hash[] matches the active translated rows (sorted,
    unique; blob parity is covered by tools/loc/test_uk_table.py);
  * placeholders ({0}, %ls, %d, {SCAN_IMG}, newlines) survive translation;
  * Ukrainian, Russian, Polish and Japanese text is real Unicode, never VF3 /
    le_strings glyph-code mojibake (Latin-Extended / IPA / Arabic / etc.);
  * every UI_I18N entry has all 7 languages non-empty and keys match UA_TEXT;
  * generated src/sr4_ui_i18n_data.c/.h match UI_I18N (sorted by en byte order).

Usage: python tools/loc/check_r130.py   (exit 0 = all green, 1 = problems)
"""
from __future__ import annotations

import csv
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import build_loc as B  # noqa: E402  (read-only import of the tables)

R1 = Path(r"D:\sr4-re\reports\r130_r1")
R3 = Path(r"D:\sr4-re\reports\r130_r3")
SRC = ROOT / "src"

PROBLEMS: list[str] = []
WARNINGS: list[str] = []


def fail(msg: str) -> None:
    PROBLEMS.append(msg)


def warn(msg: str) -> None:
    WARNINGS.append(msg)


def read_tsv(path: Path) -> list[dict[str, str]]:
    with open(path, encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f, delimiter="\t"))


# --------------------------------------------------------------------------
# Unicode validation
# --------------------------------------------------------------------------
PUNCT = set("\u00a0\u00a9\u00ab\u00bb\u00ae\u2013\u2014\u2018\u2019\u201c\u201d\u201e\u2026"
            "\u2116\u2122\u2192\u0301")  # incl. right arrow and stress acute (r133 full table)
PL_EXTRA = set("ĄĆĘŁŃÓŚŹŻąćęłńóśźż")
VF3_RANGES = (
    (0x0100, 0x024F, "Latin Extended-A/B (VF3 glyph mojibake)"),
    (0x0250, 0x02FF, "IPA/spacing modifiers (VF3 glyph mojibake)"),
    (0x0300, 0x036F, "combining marks (VF3 glyph mojibake)"),
    (0x0370, 0x03FF, "Greek (VF3 glyph mojibake)"),
    (0x0600, 0x06FF, "Arabic (VF3 glyph mojibake)"),
    (0x1E00, 0x1EFF, "Latin Extended Additional (VF3 glyph mojibake)"),
)


def vf3_label(o: int) -> str | None:
    for lo, hi, name in VF3_RANGES:
        if lo <= o <= hi:
            return name
    return None


def _check_chars(s: str, ok) -> list[str]:
    bad: list[str] = []
    for ch in s:
        o = ord(ch)
        if ch == "\n" or 0x20 <= o < 0x7F:
            continue
        if ok(ch, o):
            continue
        if o == 0xFFFD:
            bad.append("U+FFFD replacement char")
            continue
        tag = vf3_label(o)
        if tag:
            bad.append(f"{ch!r} U+{o:04X} in {tag}")
        else:
            bad.append(f"{ch!r} U+{o:04X} not allowed")
    return bad


def _ok_cyrillic(ch: str, o: int) -> bool:
    return 0x0400 <= o <= 0x04FF or ch in PUNCT


def _ok_polish(ch: str, o: int) -> bool:
    return ch in PL_EXTRA or ch in PUNCT


def _ok_latin(ch: str, o: int) -> bool:
    return 0x00A0 <= o <= 0x017F or ch in PUNCT


def _ok_japanese(ch: str, o: int) -> bool:
    return (0x3000 <= o <= 0x30FF or 0x4E00 <= o <= 0x9FFF or
            0xFF00 <= o <= 0xFFEF or ch in PUNCT)


def unicode_problems(text: str, kind: str) -> list[str]:
    if kind in ("uk", "ru"):
        return _check_chars(text, _ok_cyrillic)
    if kind == "pl":
        return _check_chars(text, _ok_polish)
    if kind == "jp":
        return _check_chars(text, _ok_japanese)
    return _check_chars(text, _ok_latin)  # fr, de, it, es


# --------------------------------------------------------------------------
# C literal decoding / generated-table parsing
# --------------------------------------------------------------------------
def decode_c_octal(lit: str) -> str:
    assert lit.startswith('"') and lit.endswith('"'), lit
    body = lit[1:-1]
    out = bytearray()
    i = 0
    while i < len(body):
        c = body[i]
        if c == "\\":
            nxt = body[i + 1]
            if nxt in "01234567":
                j = i + 1
                k = j
                while k < len(body) and k < j + 3 and body[k] in "01234567":
                    k += 1
                out.append(int(body[j:k], 8))
                i = k
            elif nxt == "\\":
                out.append(0x5C)
                i += 2
            elif nxt == '"':
                out.append(0x22)
                i += 2
            elif nxt == "n":
                out.append(0x0A)
                i += 2
            else:
                raise ValueError("unknown C escape " + repr(body[i:i + 2]))
        else:
            out.extend(c.encode("ascii"))
            i += 1
    return out.decode("utf-8")


def decode_c_wide(lit: str) -> str:
    assert lit.startswith('L"') and lit.endswith('"'), lit
    body = lit[2:-1]
    out: list[str] = []
    i = 0
    while i < len(body):
        c = body[i]
        if c == "\\":
            nxt = body[i + 1]
            if nxt == "u":
                out.append(chr(int(body[i + 2:i + 6], 16)))
                i += 6
            elif nxt == "n":
                out.append("\n")
                i += 2
            elif nxt == '"':
                out.append('"')
                i += 2
            elif nxt == "\\":
                out.append("\\")
                i += 2
            else:
                raise ValueError("unknown wide escape " + repr(body[i:i + 2]))
        else:
            out.append(c)
            i += 1
    return "".join(out).encode("utf-16", "surrogatepass").decode("utf-16")


C_STR = r'"(?:[^"\\]|\\.)*"'
C_WIDE = r'L"(?:[^"\\]|\\.)*"'


def parse_loc_data_c(path: Path):
    text = path.read_text(encoding="utf-8")
    m = re.search(r"const Sr4LocHashEntry g_sr4_loc_hash\[\] = \{\n(.*?)\n\};", text, re.S)
    if not m:
        fail("sr4_loc_data.c: g_sr4_loc_hash[] not found")
        return None, None
    hashes = []
    pat = re.compile(r"^\s*\{ 0x([0-9A-Fa-f]{8})u, (" + C_WIDE + r") \},$")
    for line in m.group(1).split("\n"):
        if not line.strip():
            continue
        mm = pat.match(line)
        if not mm:
            fail(f"sr4_loc_data.c: unparsed hash row: {line[:80]!r}")
            continue
        hashes.append((int(mm.group(1), 16), decode_c_wide(mm.group(2))))
    m2 = re.search(r"const Sr4LocTextEntry g_sr4_loc_text\[\] = \{\n(.*?)\n\};", text, re.S)
    texts = []
    if not m2:
        fail("sr4_loc_data.c: g_sr4_loc_text[] not found")
        return hashes, None
    pat2 = re.compile(r"^\s*\{ (" + C_STR + r"), (" + C_STR + r") \},$")
    for line in m2.group(1).split("\n"):
        if not line.strip():
            continue
        mm = pat2.match(line)
        if not mm:
            fail(f"sr4_loc_data.c: unparsed text row: {line[:80]!r}")
            continue
        texts.append((decode_c_octal(mm.group(1)), decode_c_octal(mm.group(2))))
    return hashes, texts


def parse_i18n_data_c(path: Path):
    text = path.read_text(encoding="utf-8")
    m = re.search(r"const Sr4UiI18nEntry g_sr4_ui_i18n\[\] = \{\n(.*?)\n\};", text, re.S)
    if not m:
        fail("sr4_ui_i18n_data.c: g_sr4_ui_i18n[] not found")
        return None
    rows = []
    lit_re = re.compile(C_STR)
    for line in m.group(1).split("\n"):
        if not line.strip():
            continue
        lits = lit_re.findall(line)
        if len(lits) != 9 or line.strip() != "{ " + ", ".join(lits) + " },":
            fail(f"sr4_ui_i18n_data.c: unparsed entry row: {line[:80]!r}")
            continue
        rows.append(tuple(decode_c_octal(x) for x in lits))
    if "const int g_sr4_ui_i18n_count = (int)(sizeof(g_sr4_ui_i18n) / sizeof(g_sr4_ui_i18n[0]));" not in text:
        fail("sr4_ui_i18n_data.c: g_sr4_ui_i18n_count definition missing")
    return rows


# --------------------------------------------------------------------------
# Audit
# --------------------------------------------------------------------------
PH_RE = re.compile(r"\{[A-Za-z0-9_]+\}|%[A-Za-z]")


PRE_R130_REV = "1e3831a"  # Release 1.2.0 - last commit before the r130 work (UA_TAGS had 295 keys)


def pre_r130_ua_tags() -> set[str] | None:
    """UA_TAGS keys from the pre-r130 build_loc.py (release 1.2.0 commit), via git show.

    Returns None when git or the baseline commit is unavailable (the exact-set
    check is then skipped with a warning instead of guessing)."""
    import subprocess
    try:
        r = subprocess.run(
            ["git", "-C", str(ROOT), "show", PRE_R130_REV + ":tools/loc/build_loc.py"],
            capture_output=True, text=True, encoding="utf-8", timeout=20)
    except Exception:
        return None
    if r.returncode != 0:
        return None
    m = re.search(r"^UA_TAGS\s*(?::[^=]+)?=\s*\{\n(.*?)\n\}\n", r.stdout, re.S | re.M)
    if not m:
        return None
    keys = set(re.findall(r"^\s*['\"]([A-Z0-9_]+)['\"]\s*:", m.group(1), re.M))
    return keys or None


def main() -> int:
    tables = B.load_le_corpus()
    corpus = B.canonical_corpus(tables)
    us = {h: e["en"] for h, e in corpus["entries"].items()}
    uk_rows, fmt_errors = B.load_uk_strings(ROOT / "tools" / "loc" / "uk_strings.tsv")
    uk_val = B.validate_uk_strings(corpus, uk_rows)
    uk_errors = fmt_errors + uk_val["errors"]
    for e in uk_errors[:12]:
        fail("uk_strings.tsv: " + e)
    if len(uk_errors) > 12:
        fail(f"uk_strings.tsv: ... and {len(uk_errors) - 12} more validation errors")
    seen_rows = uk_val["seen"]
    ua = {h: r["uk_text"] for h, r in seen_rows.items()
          if r["status"] in ("ok", "conflict") and r["uk_text"].strip()}
    st = uk_val["stats"]

    print("== r130 localization audit ==")
    print(f"uk_strings.tsv: {len(uk_rows)} rows, {len(ua)} active translations "
          f"(ok={st['ok']}, conflict={st['conflict']}, empty={st['empty']}, pending={st['pending']}); "
          f"UA_TEXT: {len(B.UA_TEXT)}; UI_I18N: {len(B.UI_I18N)}; "
          f"REQUIRED_R130_TAGS: {len(B.REQUIRED_R130_TAGS)}")

    # ---- 1. categories and tag coverage -----------------------------------
    loading_rows = read_tsv(R1 / "loading.tsv")
    ticker_rows = read_tsv(R1 / "ticker.tsv")
    dialog_rows = read_tsv(R1 / "dialog_autosave.tsv")
    credits_rows = read_tsv(R1 / "credits.tsv")

    missing_dialog_rows: list[tuple[str, str]] = []
    for line in (R3 / "missing_dialog_us.out.txt").read_text(encoding="utf-8").splitlines():
        if " | " not in line or line.startswith("tag |"):
            continue
        parts = [p.strip() for p in line.split(" | ")]
        if len(parts) < 4:
            continue
        tag, crc, usx = parts[0], parts[1], " | ".join(parts[3:])
        if "(not in any" in usx:
            continue
        pairs = re.findall(r"(\w+)='([^']*)'", usx)
        real = [(base, txt) for base, txt in pairs if len(txt) > 2]
        if not real:
            continue  # single-letter platform placeholders (Q/E/O/U)
        missing_dialog_rows.append((tag, real[0][1]))

    credits_tags = [r for r in credits_rows
                    if r["in_us_le_strings"] == "tag" and r["us_value"].strip()]
    credits_empty = [r for r in credits_rows
                     if r["in_us_le_strings"] == "tag" and not r["us_value"].strip()]
    ticker_nonempty = [r for r in ticker_rows if r["us_text"].strip()]

    categories: list[tuple[str, list[tuple[str, str]]]] = [
        ("loading.tsv", [(r["tag"], r["us_text"]) for r in loading_rows]),
        ("dialog_autosave.tsv", [(r["tag"], r["us_text"]) for r in dialog_rows]),
        ("missing_dialog_us", missing_dialog_rows),
        ("ticker.tsv", [(r["tag"], r["us_text"]) for r in ticker_nonempty]),
        ("credits.tsv (tag-keyed)", [(r["text"], r["us_value"]) for r in credits_tags]),
    ]
    required_union: set[str] = set()
    pc_set = set(corpus["pc_hashes"])
    for name, rows in categories:
        tags = [t for t, _ in rows]
        required_union.update(tags)
        not_pc = [t for t in tags if B.crc_volition(t) not in pc_set]
        miss_ua = [t for t in tags if B.crc_volition(t) in pc_set and B.crc_volition(t) not in ua]
        miss_us = [t for t in tags if B.crc_volition(t) not in us]
        empty_uk = [t for t in tags if B.crc_volition(t) in ua and not ua[B.crc_volition(t)].strip()]
        print(f"  {name}: {len(tags)} required, {len(not_pc)} console-only (non-PC excluded), "
              f"{len(miss_ua)} missing in uk_strings.tsv, "
              f"{len(miss_us)} missing in US data, {len(empty_uk)} empty UK")
        for t in miss_ua:
            fail(f"[{name}] tag missing from uk_strings.tsv: {t}")
        for t in miss_us:
            fail(f"[{name}] tag not found in US le_strings: {t}")
        for t in empty_uk:
            fail(f"[{name}] empty uk_strings.tsv value: {t}")
        # placeholder / newline parity against the US string
        for t, us_text in rows:
            h = B.crc_volition(t)
            if h not in ua or h not in us:
                continue
            usv = us[h]
            ukv = ua[h]
            if sorted(PH_RE.findall(usv)) != sorted(PH_RE.findall(ukv)):
                fail(f"[{name}] placeholder mismatch {t}: US {PH_RE.findall(usv)} vs UK {PH_RE.findall(ukv)}")
            if usv.count("\n") != ukv.count("\n"):
                fail(f"[{name}] newline count mismatch {t}: US {usv.count(chr(10))} vs UK {ukv.count(chr(10))}")

    # dead / placeholder tags that must NOT be translated
    if B.crc_volition("NEWSTICKER_LOCAL_MOTD_02") in ua:
        fail("NEWSTICKER_LOCAL_MOTD_02 (empty in US data) must not be active in uk_strings.tsv")
    if B.crc_volition("AUTOSAVE") in us or B.crc_volition("AUTOSAVE") in ua:
        fail("AUTOSAVE (dead tag, absent from US data) must not be in the corpus/table")
    print(f"  ticker: {len(ticker_rows)} rows, {len(ticker_nonempty)} non-empty required; "
          f"credits: {len(credits_tags)} non-empty tags, {len(credits_empty)} empty skipped")

    req = set(B.REQUIRED_R130_TAGS)
    if len(B.REQUIRED_R130_TAGS) != len(req):
        fail("REQUIRED_R130_TAGS contains duplicate entries")
    outside = sorted(req - required_union)
    for t in outside:
        fail(f"REQUIRED_R130_TAGS has tag outside the r130 categories: {t}")
    # The 159 r130-new tags are the category tags that were NOT already covered
    # by the pre-r130 UA_TAGS table (release 1.2.0 commit 1e3831a, 295 keys).
    preexisting = pre_r130_ua_tags()
    if preexisting is not None:
        expected_new = required_union - preexisting
        for t in sorted(expected_new - req):
            fail(f"REQUIRED_R130_TAGS is missing r130-new tag: {t}")
        for t in sorted(req - expected_new):
            why = "already in pre-r130 UA_TAGS" if t in preexisting else "not in any category"
            fail(f"REQUIRED_R130_TAGS has tag that is not r130-new ({why}): {t}")
        print(f"  r130-new tags (category union minus pre-r130 UA_TAGS): {len(expected_new)}")
    else:
        warn(f"could not read pre-r130 build_loc.py from git ({PRE_R130_REV}); "
             "REQUIRED_R130_TAGS exact-set check skipped")
    req_present = [t for t in B.REQUIRED_R130_TAGS
                   if B.crc_volition(t) in ua and B.crc_volition(t) in us]
    req_console = [t for t in B.REQUIRED_R130_TAGS
                   if B.crc_volition(t) not in pc_set]
    print(f"  r130 required tags present: {len(req_present)}/{len(B.REQUIRED_R130_TAGS) - len(req_console)} "
          f"PC-loadable (console-only excluded: {len(req_console)})")
    for t in req_console:
        if B.crc_volition(t) in ua:
            fail(f"REQUIRED_R130_TAGS console-only entry unexpectedly active in PC uk_strings.tsv: {t}")
        if B.crc_volition(t) not in us:
            fail(f"REQUIRED_R130_TAGS console-only entry not in US data: {t}")
    if len(req_present) != len(B.REQUIRED_R130_TAGS) - len(req_console):
        for t in B.REQUIRED_R130_TAGS:
            if B.crc_volition(t) not in pc_set:
                continue
            if B.crc_volition(t) not in ua:
                fail(f"REQUIRED_R130_TAGS entry has no active translation: {t}")
            elif B.crc_volition(t) not in us:
                fail(f"REQUIRED_R130_TAGS entry not in US data: {t}")

    # ---- 2. full-UA table + generated sr4_loc_data.c ----------------------
    print(f"  uk_strings.tsv: {len(uk_rows)} rows / {len(ua)} active translations; "
          f"{len(corpus['pc_hashes'])} PC-loadable hashes, {len(corpus['conflicts'])} conflicts, "
          f"pending={st['pending']}")
    if st["pending"]:
        fail(f"uk_strings.tsv has {st['pending']} pending rows")
    loc_c = SRC / "sr4_loc_data.c"
    loc_h = SRC / "sr4_loc_data.h"
    if not loc_c.is_file():
        fail("src/sr4_loc_data.c missing (run python tools/loc/build_loc.py)")
    else:
        try:
            import test_uk_table as T
            g = T.parse_generated(loc_c.read_text(encoding="utf-8"),
                                  loc_h.read_text(encoding="utf-8") if loc_h.is_file() else "")
            gh = [h for h, _ in (g["index"] or [])]
            exp = sorted(ua)
            if gh != exp:
                fail(f"sr4_loc_data.c index differs from active uk_strings.tsv rows "
                     f"(file {len(gh)} rows vs expected {len(exp)})")
            else:
                print(f"  sr4_loc_data.c: {len(gh)} index entries match active uk_strings.tsv rows "
                      "(sorted, unique; blob parity in tools/loc/test_uk_table.py)")
            if g["texts"] != sorted(B.UA_TEXT.items()):
                fail(f"sr4_loc_data.c g_sr4_loc_text differs from UA_TEXT "
                     f"({len(g['texts'] or [])} vs {len(B.UA_TEXT)})")
            else:
                print(f"  sr4_loc_data.c: {len(B.UA_TEXT)} raw text entries match UA_TEXT")
        except Exception as exc:
            fail(f"sr4_loc_data.c parse failed: {exc}")
    if not loc_h.is_file():
        fail("src/sr4_loc_data.h missing")

    # ---- 3. Unicode: no VF3 / mojibake in authored text -------------------
    uni_bad = 0
    for h, ukv in ua.items():
        bad = unicode_problems(ukv, "uk")
        if bad:
            uni_bad += 1
            fail(f"uk_strings[{h:08x}] UK not proper Unicode: {bad[:4]}")
    for en, ukv in B.UA_TEXT.items():
        bad = unicode_problems(ukv, "uk")
        if bad:
            uni_bad += 1
            fail(f"UA_TEXT[{en!r}] UK not proper Unicode: {bad[:4]}")
    for en, langs in B.UI_I18N.items():
        for lang, val in langs.items():
            bad = unicode_problems(val, lang)
            if bad:
                uni_bad += 1
                fail(f"UI_I18N[{en!r}][{lang}] not proper Unicode: {bad[:4]}")
    print(f"  Unicode (uk/ru/pl/jp + latin) problems: {uni_bad}")

    # ---- 4. UI_I18N <-> UA_TEXT consistency --------------------------------
    langs_expected = tuple(B.UI_I18N_LANGS)
    if langs_expected != ("fr", "de", "it", "es", "pl", "ru", "jp"):
        fail(f"UI_I18N_LANGS order/values unexpected: {langs_expected}")
    ui_bad = 0
    for en, langs in B.UI_I18N.items():
        if set(langs) != set(langs_expected):
            ui_bad += 1
            fail(f"UI_I18N[{en!r}] languages {sorted(langs)} != {sorted(langs_expected)}")
        for lang in langs_expected:
            if not (langs.get(lang) or "").strip():
                ui_bad += 1
                fail(f"UI_I18N[{en!r}][{lang!r}] is empty")
        if en not in B.UA_TEXT:
            ui_bad += 1
            fail(f"UI_I18N key not in UA_TEXT: {en!r}")
    for en in B.UA_TEXT:
        if en not in B.UI_I18N:
            ui_bad += 1
            fail(f"UA_TEXT key missing from UI_I18N: {en!r}")
    n_values = sum(1 for en in B.UI_I18N for lang in langs_expected
                   if (B.UI_I18N[en].get(lang) or "").strip())
    print(f"  UI_I18N: {len(B.UI_I18N)} entries x {len(langs_expected)} languages = "
          f"{n_values} non-empty values; consistency problems: {ui_bad}")

    # values identical to English: only brand names / "AUTO" are legitimate
    allow_same = {
        ("AUTO", "fr"), ("AUTO", "de"), ("AUTO", "it"), ("AUTO", "es"), ("AUTO", "pl"),
        ("SR4 FIX", "fr"), ("SR4 FIX", "de"), ("SR4 FIX", "it"), ("SR4 FIX", "es"),
        ("SR4 FIX", "pl"), ("SR4 FIX", "ru"), ("SR4 FIX", "jp"),
        ("STEAM", "fr"), ("STEAM", "de"), ("STEAM", "it"), ("STEAM", "es"),
        ("STEAM", "pl"), ("STEAM", "ru"), ("STEAM", "jp"),
        ("EPIC", "fr"), ("EPIC", "de"), ("EPIC", "it"), ("EPIC", "es"),
        ("EPIC", "pl"), ("EPIC", "ru"), ("EPIC", "jp"),
        ("STEAM ONLINE", "de"), ("STEAM ONLINE", "it"), ("STEAM ONLINE", "pl"),
        ("EPIC ONLINE", "de"), ("EPIC ONLINE", "it"), ("EPIC ONLINE", "pl"),
    }
    same = []
    for en, langs in B.UI_I18N.items():
        for lang in langs_expected:
            if langs[lang] == en:
                same.append((en, lang))
                if (en, lang) not in allow_same:
                    fail(f"UI_I18N[{en!r}][{lang!r}] is untranslated (identical to English)")
    print(f"  UI_I18N values identical to English (brand/AUTO whitelist): {len(same)}")

    # Lua pairs: informational (the Lua agent may be mid-edit)
    try:
        pairs = B.lua_ui_pairs()
    except Exception as exc:  # pragma: no cover - defensive
        pairs = []
        warn(f"could not read Lua pairs: {exc}")
    seen: dict[str, tuple[str, str]] = {}
    for en, uk, src in pairs:
        if en and en not in seen:
            seen[en] = (uk, src)
    lua_bad = 0
    for en, (uk, src) in seen.items():
        if en not in B.UA_TEXT:
            lua_bad += 1
            warn(f"Lua pair not in UA_TEXT ({src}): {en!r}")
        elif B.UA_TEXT[en] != uk:
            lua_bad += 1
            warn(f"Lua pair UK differs from UA_TEXT ({src}): {en!r}")
        if en not in B.UI_I18N:
            lua_bad += 1
            warn(f"Lua pair not in UI_I18N ({src}): {en!r}")
    print(f"  Lua UI pairs: {len(seen)} unique checked, {lua_bad} warnings (non-fatal)")

    # ---- 5. generated sr4_ui_i18n_data.c/.h --------------------------------
    i18n_c = SRC / "sr4_ui_i18n_data.c"
    i18n_h = SRC / "sr4_ui_i18n_data.h"
    if not i18n_c.is_file() or not i18n_h.is_file():
        fail("src/sr4_ui_i18n_data.c/.h missing (run python tools/loc/build_loc.py)")
    else:
        htxt = i18n_h.read_text(encoding="utf-8")
        for needle in ("typedef struct Sr4UiI18nEntry", "const char *en; const char *uk;",
                       "const char *fr; const char *de; const char *it; const char *es; const char *pl;",
                       "const char *ru; const char *jp;", "} Sr4UiI18nEntry;",
                       "extern const Sr4UiI18nEntry g_sr4_ui_i18n[];",
                       "extern const int g_sr4_ui_i18n_count;", "SR4_UI_I18N_DATA_H"):
            if needle not in htxt:
                fail(f"sr4_ui_i18n_data.h missing: {needle!r}")
        rows = parse_i18n_data_c(i18n_c)
        if rows is not None:
            exp_keys = sorted(B.UI_I18N, key=lambda k: k.encode("utf-8"))
            got_keys = [r[0] for r in rows]
            if got_keys != exp_keys:
                fail(f"sr4_ui_i18n_data.c entries differ from UI_I18N keys "
                     f"(file {len(got_keys)} vs expected {len(exp_keys)})")
            if got_keys != sorted(got_keys, key=lambda k: k.encode("utf-8")):
                fail("sr4_ui_i18n_data.c is not sorted by en byte order")
            for r in rows:
                en = r[0]
                if en not in B.UI_I18N:
                    continue
                lg = B.UI_I18N[en]
                exp = (en, B.UA_TEXT.get(en, ""), lg["fr"], lg["de"], lg["it"],
                       lg["es"], lg["pl"], lg["ru"], lg["jp"])
                if r != exp:
                    fail(f"sr4_ui_i18n_data.c row mismatch for {en!r}")
            print(f"  sr4_ui_i18n_data.c: {len(rows)} entries match UI_I18N + UA_TEXT (sorted by en)")

    # hand-written lookup files
    for name, needles in (
        ("sr4_ui_i18n.h", ("const char *sr4_ui_i18n_lookup(const char *en, const char *uk, const char *lang);",
                           "int sr4_ui_i18n_count(void);")),
        ("sr4_ui_i18n.c", ("sr4_ui_i18n_lookup", "sr4_ui_i18n_count", "g_sr4_ui_i18n_count")),
    ):
        p = SRC / name
        if not p.is_file():
            fail(f"src/{name} missing")
            continue
        txt = p.read_text(encoding="utf-8")
        for needle in needles:
            if needle not in txt:
                fail(f"src/{name} missing {needle!r}")

    # ---- summary -----------------------------------------------------------
    if WARNINGS:
        print(f"\nWarnings ({len(WARNINGS)}):")
        for w in WARNINGS:
            print("  WARN", w)
    if PROBLEMS:
        print(f"\nProblems ({len(PROBLEMS)}):")
        for p in PROBLEMS[:60]:
            print("  FAIL", p)
        if len(PROBLEMS) > 60:
            print(f"  ... and {len(PROBLEMS) - 60} more")
        print("\nRESULT: FAIL")
        return 1
    print("\nRESULT: PASS (all r130 localization checks green)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
