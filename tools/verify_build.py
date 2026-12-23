#!/usr/bin/env python3
"""Verify that a sr_hv.exe matches the build supported by SR4 Alt+Tab + Online Fix 1.3.0.

Checks:
  - file SHA-256 and size (the loader's build lock)
  - PE TimeDateStamp, x64 ImageBase/SizeOfImage
  - all 9 Alt+Tab/fullscreen patch signatures match exactly once in .text
    and the original bytes at each patch site are the expected ones
  - the extra signature patch groups (stability, loading, loading_async) match
    exactly once and have the expected original bytes, simulated in the same
    order as the loader (9 display patches applied first, then each extra group
    verified on the patched image and written verify-all-then-write)
  - no patch byte range overlaps another patch or the 92 EOS IAT slots
  - runtime hook targets and r131 live-language-switch signatures/data
    invariants (src/sr4_loc.c: load/unregister/controls/refresh/detection
    RVAs, language whitelist/code table, table names/count, section placement)

Usage:
  python tools/verify_build.py [path\\to\\sr_hv.exe]

If no path is given, the script looks for Saints Row IV in the local Steam
libraries (HKCU\\Software\\Valve\\Steam\\SteamPath and libraryfolders.vdf).
Requires only the Python standard library.
"""
import hashlib
import os
import re
import struct
import sys

LOADER_VERSION = "1.3.0"
EXPECTED_SHA256 = "3528a583c78fc6586ef121c15d7a0136b80c1a8c18f7003b68abaa0f1e3df20b"
EXPECTED_SIZE = 28780032
EXPECTED_TIMESTAMP = 0x642AD908          # 2023-04-03T13:47:52Z
EXPECTED_IMAGE_BASE = 0x140000000
EXPECTED_SIZE_OF_IMAGE = 0x7CF8000
SUPPORTED_LABEL = "Steam app 206420 build 10919019, sr_hv.exe 1.0.7.1"

# name, pattern (hex), patch offset inside pattern, original bytes, replacement bytes
PATCHES = [
    ("1 dxgi SetFullscreenState(TRUE) at init",
     "8b d3 48 8b 01 ff 50 50 48 8b 8d 10 01 00 00 48 8b 01 ff 50 10", 5, "ff 50 50", "90 90 90"),
    ("2 dxgi SetFullscreenState(TRUE) at mode switch",
     "48 8b 8f 18 01 00 00 ba 01 00 00 00 4c 8b 44 24 30 48 8b 01 ff 50 50", 20, "ff 50 50", "90 90 90"),
    ("3 window create fullscreen exstyle init",
     "8b 7d b4 41 bd 08 00 00 00 e9", 5, "08", "00"),
    ("4 window create fullscreen WS_EX_TOPMOST",
     "ba ec ff ff ff 83 c8 08 44 8b c0", 7, "08", "00"),
    ("5 window create HWND_TOPMOST -> HWND_TOP",
     "89 44 24 20 48 8d 50 ff ff 15", 7, "ff", "00"),
    ("6 display apply WS_EX_TOPMOST",
     "41 8d 54 24 ec 49 8b cd 83 c8 08 44 8b c0", 10, "08", "00"),
    ("7 display apply HWND_TOPMOST -> HWND_TOP",
     "c7 44 24 30 21 00 00 00 49 8d 54 24 ff 44 89 64 24 28", 12, "ff", "00"),
    ("8 no fullscreen->windowed/minimize on focus loss",
     "75 14 e8 07 e4 ff ff 3c 01 75 0b 88 05", 0, "75 14", "eb 14"),
    ("9 no startup windowed fallback when swapchain stays windowed",
     "84 c0 75 05 e8 ae 11 00 00 48 8b 5c 24 30", 4, "e8 ae 11 00 00", "90 90 90 90 90"),
]

# Extra patch groups (must mirror src/sr4_extra_patches.c).
# name, pattern (hex), patch offset inside pattern, original bytes, replacement bytes, target RVA (sanity check)
EXTRA_PATCHES = {
    "stability": [
        ("watchdog_a_timeout_120s",
         "85 c0 0f 84 2c 01 00 00 05 20 4e 00 00 3b 05 49", 9, "20 4e 00 00", "c0 d4 01 00", 0x5B3651),
        ("watchdog_b_timeout_120s",
         "85 c0 0f 84 33 01 00 00 05 20 4e 00 00 3b 05 f8", 9, "20 4e 00 00", "c0 d4 01 00", 0x5BA2A2),
        ("presence_timer_1000ms",
         "79 93 25 00 84 c0 74 6b ba b8 0b 00 00 48 8d 0d", 9, "b8 0b", "e8 03", 0x99C76C),
        ("connect_retry_10000ms",
         "ff 48 8d 0d 2e 73 f7 00 ba 20 4e 00 00 0f 95 05", 9, "20 4e 00 00", "10 27 00 00", 0x99A197),
    ],
    "loading": [
        ("scheduler_poll_sleep0",
         "0f b6 43 01 84 c0 75 13 b9 01 00 00 00 ff 15 fc", 9, "01", "00", 0xC2A972),
        ("scheduler_join_sleep0",
         "0b 7d 00 40 84 f6 75 4b b9 02 00 00 00 ff 15 4a", 9, "02", "00", 0xC2FB24),
        ("thread_join_sleep0",
         "08 7d 00 40 84 f6 75 4a b9 02 00 00 00 ff 15 0b", 9, "02", "00", 0xC2FE63),
    ],
    "loading_async": [
        ("cf_open_overlapped_flag",
         "45 33 c9 48 89 5c 24 30 c7 44 24 28 80 00 00 00", 15, "00", "40", 0xC09676),
        ("cf_open_overlapped_mirror",
         "00 00 00 8b d5 49 8b cf c7 47 08 80 00 00 00 89", 14, "00", "40", 0xC09682),
        ("cf_read_pool_force_pool",
         "00 33 ed 41 f6 40 0c 01 0f 84 0f 03 00 00 48 8b", 8, "0f 84 0f 03 00 00", "90 90 90 90 90 90", 0xC09917),
    ],
    # Startup-only group ([ui] skip_boot=1), mirrors src/sr4_boot_skip.c.
    "boot_skip": [
        ("logo_skip_videos",
         "48 83 ec 28 80 3d 41 5b ac 05 01 75 0f c7 05 dd 91 da 05 03 00 00 00", 11, "75 0f", "90 90", 0x4B6E1B),
        ("boot_overlay_timer1_1ms",
         "e8 26 a1 ed ff ba e8 03 00 00 48 8d 4d 6f e8 18 f9 8a 00", 6, "e8 03 00 00", "01 00 00 00", 0x3648BB),
        ("boot_overlay_timer2_1ms",
         "ba c4 09 00 00 48 8d 4d 6f e8 05 f8 8a 00", 1, "c4 09 00 00", "01 00 00 00", 0x3649CE),
        ("boot_overlay_timer3_1ms",
         "ba e8 03 00 00 48 8d 4d 6f e8 5f f7 8a 00 bf", 1, "e8 03 00 00", "01 00 00 00", 0x364A74),
    ],
}

# 92 EOS SDK import slots (IAT RVAs 0x1400110..0x14003E8), from src/sr4_eos_imports.h (generated from the PE).
EOS_IAT_RVA_MIN = 0x1400110
EOS_IAT_RVA_MAX = 0x14003E8


def hx(s):
    return bytes.fromhex(s)


def find_steam_sr4():
    candidates = []
    try:
        import winreg
        key = winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam")
        try:
            steam_path, _ = winreg.QueryValueEx(key, "SteamPath")
            steam_path = os.path.normpath(steam_path)
            candidates.append(steam_path)
            vdf = os.path.join(steam_path, "steamapps", "libraryfolders.vdf")
            if os.path.isfile(vdf):
                with open(vdf, "r", encoding="utf-8", errors="replace") as f:
                    text = f.read()
                for m in re.finditer(r'"path"\s+"([^"]+)"', text):
                    candidates.append(os.path.normpath(m.group(1).replace("\\\\", "\\")))
        finally:
            winreg.CloseKey(key)
    except Exception:
        pass
    for base in candidates:
        p = os.path.join(base, "steamapps", "common", "Saints Row IV", "sr_hv.exe")
        if os.path.isfile(p):
            return p
    return None


class PE:
    def __init__(self, path, data):
        self.path = path
        self.data = data
        if data[:2] != b"MZ":
            raise ValueError("not a DOS/PE file")
        self.pe_off = struct.unpack_from("<I", data, 0x3C)[0]
        if data[self.pe_off:self.pe_off + 4] != b"PE\0\0":
            raise ValueError("PE signature not found")
        self.machine = struct.unpack_from("<H", data, self.pe_off + 4)[0]
        self.nsect = struct.unpack_from("<H", data, self.pe_off + 6)[0]
        self.timestamp = struct.unpack_from("<I", data, self.pe_off + 8)[0]
        self.opt_size = struct.unpack_from("<H", data, self.pe_off + 20)[0]
        self.opt_off = self.pe_off + 24
        self.magic = struct.unpack_from("<H", data, self.opt_off)[0]
        self.image_base = struct.unpack_from("<Q", data, self.opt_off + 24)[0] if self.magic == 0x20B else struct.unpack_from("<I", data, self.opt_off + 28)[0]
        self.size_of_image = struct.unpack_from("<I", data, self.opt_off + 56)[0]
        self.secs = []
        sec_off = self.opt_off + self.opt_size
        for i in range(self.nsect):
            o = sec_off + i * 40
            name = data[o:o + 8].rstrip(b"\0").decode("ascii", "replace")
            vsize, vaddr, rsize, rptr = struct.unpack_from("<IIII", data, o + 8)
            self.secs.append((name, vaddr, vsize, rptr, rsize))
        text = next((s for s in self.secs if s[0] == ".text"), None)
        if not text:
            raise ValueError(".text section not found")
        self.text_rva, self.text_raw, self.text_size = text[1], text[3], text[4]
        self.text = data[self.text_raw:self.text_raw + self.text_size]

    def rva_of_text_offset(self, off):
        return self.text_rva + off


def scan_unique(buf, pat):
    hits = []
    start = 0
    while True:
        i = buf.find(pat, start)
        if i < 0:
            break
        hits.append(i)
        start = i + 1
    return hits


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else find_steam_sr4()
    if not path or not os.path.isfile(path):
        print("ERROR: sr_hv.exe not found. Pass the full path: python tools/verify_build.py \"<game>\\sr_hv.exe\"")
        return 2
    data = open(path, "rb").read()
    sha = hashlib.sha256(data).hexdigest()
    print("File   :", path)
    print("Size   :", len(data), "bytes")
    print("SHA256 :", sha)
    ok = True
    if sha.lower() != EXPECTED_SHA256 or len(data) != EXPECTED_SIZE:
        print("FAIL: build fingerprint mismatch (supported: %s, size %d, sha256 %s)" % (SUPPORTED_LABEL, EXPECTED_SIZE, EXPECTED_SHA256))
        ok = False
    else:
        print("PASS: SHA-256 and size match supported build (%s)" % SUPPORTED_LABEL)

    try:
        pe = PE(path, data)
    except Exception as e:
        print("FAIL: cannot parse PE: %s" % e)
        return 1
    print("PE     : machine=0x%04X timestamp=0x%08X imageBase=0x%X sizeOfImage=0x%X" % (pe.machine, pe.timestamp, pe.image_base, pe.size_of_image))
    if pe.machine != 0x8664:
        print("FAIL: not x64 (machine 0x%04X)" % pe.machine); ok = False
    if pe.timestamp != EXPECTED_TIMESTAMP:
        print("FAIL: PE timestamp mismatch (expected 0x%08X)" % EXPECTED_TIMESTAMP); ok = False
    if pe.image_base != EXPECTED_IMAGE_BASE or pe.size_of_image != EXPECTED_SIZE_OF_IMAGE:
        print("FAIL: ImageBase/SizeOfImage mismatch (expected 0x%X / 0x%X)" % (EXPECTED_IMAGE_BASE, EXPECTED_SIZE_OF_IMAGE)); ok = False

    # Simulated in-memory .text image exactly as the loader sees it:
    # the display patches are applied sequentially (apply_one rescans the
    # already-patched image), the extra groups are verified on that image and
    # then written verify-all-then-write.
    sim = bytearray(pe.text)
    ranges = []   # (start_rva, end_rva, name)

    def rva_hx(rva):
        return "0x%X" % rva

    for name, pat_hex, off, orig_hex, repl_hex in PATCHES:
        pat = hx(pat_hex); orig = hx(orig_hex); repl = hx(repl_hex)
        hits = scan_unique(sim, pat)
        if len(hits) != 1:
            print("FAIL: patch '%s': pattern matches=%d (expected 1)" % (name, len(hits))); ok = False
            continue
        site = hits[0] + off
        got = bytes(sim[site:site + len(orig)])
        if got != orig:
            print("FAIL: patch '%s': at RVA 0x%X expected %s, found %s" % (name, pe.rva_of_text_offset(site), orig.hex(), got.hex())); ok = False
            continue
        print("PASS: patch '%s': RVA 0x%X %s -> %s" % (name, pe.rva_of_text_offset(site), orig.hex(), repl.hex()))
        sim[site:site + len(repl)] = repl
        ranges.append((pe.rva_of_text_offset(site), pe.rva_of_text_offset(site) + len(repl), name))

    for group, entries in EXTRA_PATCHES.items():
        sites = []
        group_ok = True
        for name, pat_hex, off, orig_hex, repl_hex, expect_rva in entries:
            pat = hx(pat_hex); orig = hx(orig_hex); repl = hx(repl_hex)
            hits = scan_unique(sim, pat)
            if len(hits) != 1:
                print("FAIL: patch [%s] '%s': pattern matches=%d (expected 1)" % (group, name, len(hits))); ok = False; group_ok = False
                continue
            site = hits[0] + off
            rva = pe.rva_of_text_offset(site)
            got = bytes(sim[site:site + len(orig)])
            if got != orig:
                print("FAIL: patch [%s] '%s': at RVA 0x%X expected %s, found %s" % (group, name, rva, orig.hex(), got.hex())); ok = False; group_ok = False
                continue
            if rva != expect_rva:
                print("FAIL: patch [%s] '%s': RVA 0x%X != expected 0x%X" % (group, name, rva, expect_rva)); ok = False; group_ok = False
                continue
            sites.append((name, site, rva, orig, repl))
        if not group_ok:
            print("FAIL: patch group '%s' would be disabled (incomplete verification)" % group)
            continue
        for name, site, rva, orig, repl in sites:
            sim[site:site + len(repl)] = repl
            ranges.append((rva, rva + len(repl), name))
            print("PASS: patch [%s] '%s': RVA 0x%X %s -> %s" % (group, name, rva, orig.hex(), repl.hex()))
        print("PASS: patch group '%s': %d/%d patches verified" % (group, len(sites), len(entries)))

    # Overlap analysis between all patch byte ranges and the EOS IAT slots.
    ranges.sort()
    overlaps = 0
    for i in range(len(ranges)):
        a0, a1, an = ranges[i]
        if a1 > a0 and a0 <= EOS_IAT_RVA_MAX and a1 > EOS_IAT_RVA_MIN:
            print("FAIL: patch '%s' overlaps the EOS IAT range" % an); ok = False; overlaps += 1
        for j in range(i + 1, len(ranges)):
            b0, b1, bn = ranges[j]
            if b0 >= a1:
                break
            print("NOTE: patch '%s' (0x%X..0x%X) overlaps patch '%s' (0x%X..0x%X)" % (an, a0, a1, bn, b0, b1))
            overlaps += 1
    if overlaps == 0:
        print("PASS: no patch byte range overlaps another patch (%d ranges) or the EOS IAT" % len(ranges))

    # Runtime hook targets verified in memory by the loader (src/sr4_loc.c,
    # src/sr4_unicode.cpp): loc_get prologue, subtitles flag setter, glyph code
    # decoder and the engine language index global pre-seeded before init.
    def raw_at_rva(rva, n):
        for name, vaddr, vsize, rptr, rsize in pe.secs:
            if vaddr <= rva < vaddr + max(vsize, rsize):
                o = rptr + (rva - vaddr)
                return data[o:o + n]
        return None

    hook_checks = [
        ("loc_get prologue", 0x4B5570, "40 57 48 83 ec 20"),
        ("subtitles flag setter", 0x3D1E60, "88 0d de 18 40 01 c3"),
        # r135 HUD subtitle funnel detour target (src/sr4_loc.c caption hook)
        ("hud_subtitle_funnel", 0x3D18F0, "4c 8b dc 55 56"),
        ("glyph->unicode helper", 0x4B69E0, "66 83 f9 7f 72 2a"),
        # r131 live engine language switch (src/sr4_loc.c, report r131 Q6.3)
        ("init_language", 0x4B68A0, "48 89 5c 24 10 56 48 83 ec 20 8b 1d b8 fa 36 01"),
        ("load_language_code", 0x4B6590, "4c 8b dc 53 48 81 ec 50 02 00 00 48 8b 05 06 8d"),
        ("load_table_by_name", 0x4B5E20, "48 89 5c 24 10 48 89 6c 24 18 56 57 41 56 48 81 ec 50 01 00 00 48 8b 05 6c 94 52 01"),
        ("unregister_name", 0x4B6B20, "48 85 c9 0f 84 b2 00 00 00 57 48 83 ec 20 48 8b 05 43 f8 36"),
        ("loc_get_or_default", 0x4B5770, "48 89 5c 24 18 57 48 81 ec 30 02 00 00 48 8b 05 24 9b 52 01"),
        ("engine_lang_index", 0x4B5960, "8b 05 02 0a 37 01 c3 cc cc cc cc cc cc cc cc cc"),
        ("engine_lang_code", 0x4B5970, "48 63 05 f1 09 37 01 85 c0 79 08 48 8d 05 8e 8e"),
        ("text_refresh_all", 0xCDFCC0, "40 53 48 83 ec 20 48 8b 1d bb 63 c9 00 48 85 db"),
        # font setup run by boot right after init_language (r131 live switch fix)
        ("font_setup_post_load", 0x233A00, "40 53 56 57 48 83 ec 50 0f 29 74 24 40 e8 4e 1f"),
        ("platform_detect", 0x999880, "b8 02 00 00 00 c3 cc cc cc cc cc cc cc cc cc cc 48 83 ec 48"),
        ("steam_lang_index", 0x9976C0, "48 83 ec 28 48 8d 0d d5 9e f7 00 ff 15 37 9f a6"),
        # r134 native UK fonts (src/sr4_native_font.c): font loader detour
        # target, VF3 setup (font pointer registry), texture handle resolver
        # and D3D texture descriptor helper.
        ("native_font_load", 0xBF8870, "48 89 5c 24 08 48 89 6c 24 10 48 89 74 24 18 57 48 83 ec 20"),
        ("native_font_setup", 0xBF8AF0, "48 89 5c 24 10 48 89 6c 24 20 56 57 41 54 41 56 41 57 48 81 ec 50 04 00"),
        ("native_font_resolve_tex", 0xB7AC30, "4c 63 c1 85 c9 78 72 44 3b 05 8e a6 d9 05 7d 69 4c 8b 0d 91"),
        ("native_font_tex_op", 0xE2C9E0, "40 53 48 83 ec 20 0f b6 da 83 f9 ff 74 4f 0f ba e1 18 73 19 e8 37 c3 f6"),
        # r136 startup display.ini reader detour target (src/sr4_display_fix.c):
        # 17-byte RIP-free prologue, in-memory fullscreen resolution validation.
        ("display_ini_reader", 0x9A5EC0, "4c 8b dc 55 57 48 8d 6c 24 88 48 81 ec 78 01 00 00"),
    ]
    for name, rva, hexpat in hook_checks:
        want = hx(hexpat)
        got = raw_at_rva(rva, len(want))
        if got == want:
            print("PASS: hook target '%s': RVA 0x%X %s" % (name, rva, want.hex()))
        else:
            print("FAIL: hook target '%s': RVA 0x%X expected %s, found %s" %
                  (name, rva, want.hex(), got.hex() if got else "None"))
            ok = False
    lang = raw_at_rva(0x1826368, 4)
    if lang == b"\xff\xff\xff\xff":
        print("PASS: engine language index global (RVA 0x1826368) initial value -1 (auto-detect; pre-seed valid)")
    else:
        print("FAIL: engine language index global (RVA 0x1826368) initial value %s (expected ffffffff)" %
              (lang.hex() if lang else "None"))
        ok = False

    # r131 live engine language switch data invariants (mirrors the runtime
    # validation in src/sr4_loc.c and report r131_live_language_switch.md Q6.3).
    def cstr_at(rva, maxn=96):
        b = raw_at_rva(rva, maxn)
        if not b:
            return None
        return b.split(b"\0", 1)[0]

    def section_of(rva):
        for name, vaddr, vsize, rptr, rsize in pe.secs:
            if vaddr <= rva < vaddr + max(vsize, rsize):
                return name
        return None

    def qwords_at(rva, n):
        b = raw_at_rva(rva, n * 8)
        if not b or len(b) != n * 8:
            return None
        return list(struct.unpack("<%dQ" % n, b))

    string_checks = [
        ("language whitelist", 0x1462CD8, b"US DE ES FR JP IT RU PL"),
        ("table filename format", 0x1462D30, b"%s_%s.%s_strings"),
        ("table extension", 0x1462D2C, b"le"),
        ("platform table format", 0x1462D50, b"platform_%s"),
        ("platform table value", 0x1462CD0, b"PC"),
        ("charlist filename format", 0x1462CF0, b"charlist_%s.dat"),
    ]
    for label, rva, want in string_checks:
        got = cstr_at(rva, len(want) + 4)
        if got == want:
            print("PASS: r131 %s (RVA 0x%X) = %r" % (label, rva, want.decode("ascii")))
        else:
            print("FAIL: r131 %s (RVA 0x%X) expected %r, found %r" % (label, rva, want, got))
            ok = False

    expected_codes = ["US", "ES", "IT", "JP", "DE", "FR", "NL", "SE", "DK", "CZ", "PL", "SK", "RU", "CH"]
    ct = qwords_at(0x14614C0, 14)
    got_codes = []
    if ct:
        for q in ct:
            r = q - pe.image_base
            got_codes.append(cstr_at(r, 8).decode("ascii", "replace") if 0 <= r < pe.size_of_image else "?")
    if got_codes == expected_codes:
        print("PASS: r131 engine language code table (RVA 0x14614C0): 14 codes %s" % " ".join(expected_codes))
    else:
        print("FAIL: r131 engine language code table (RVA 0x14614C0): expected %s, found %s" %
              (" ".join(expected_codes), " ".join(got_codes)))
        ok = False

    expected_names = ["static", "hud", "activity", "diversion", "mission", "menu",
                      "multiplayer", "customize", "subtitle", "new_sr35", "optional_quests"]
    cnt_raw = raw_at_rva(0x18245E8, 4)
    cnt = struct.unpack("<I", cnt_raw)[0] if cnt_raw and len(cnt_raw) == 4 else -1
    tn = qwords_at(0x1824590, 11)
    got_names = []
    if tn:
        for q in tn:
            r = q - pe.image_base
            got_names.append(cstr_at(r, 32).decode("ascii", "replace") if 0 <= r < pe.size_of_image else "?")
    if cnt == 11 and got_names == expected_names:
        print("PASS: r131 table names (0x1824590) = 11 entries [%s]; count (0x18245E8) = 11" %
              ", ".join(expected_names))
    else:
        print("FAIL: r131 table names/count: count=%r names=%r" % (cnt, got_names))
        ok = False

    data_sections = [
        (".data", [0x1826368, 0x5F9FFFA, 0x71BD92B, 0x1824580, 0x1824570, 0x1824578,
                   0x1824590, 0x18245E8, 0x17D3744, 0x1826370, 0x1826378,
                   0x19115A0, 0x1974A38, 0x1974A0C, 0x1976088, 0x71BE2C0,
                   # r134 native UK fonts: font registry, registry count,
                   # D3D11 device and immediate context globals.
                   0x6AE7060, 0x6AE504C, 0x7667C70, 0x7667C78]),
        (".rdata", [0x1462CD8, 0x14614C0, 0x1462D30, 0x1462D2C, 0x1462D50, 0x1462CD0, 0x1462CF0]),
    ]
    for want_sec, rvas in data_sections:
        bad = [r for r in rvas if section_of(r) != want_sec]
        if not bad:
            print("PASS: r131 %d data RVAs are in expected section %s" % (len(rvas), want_sec))
        else:
            print("FAIL: r131 data RVAs not in %s: %s" %
                  (want_sec, ", ".join("0x%X" % r for r in bad)))
            ok = False

    sg = qwords_at(0x19115A0, 1)
    if sg and pe.image_base <= sg[0] < pe.image_base + pe.size_of_image:
        print("PASS: r131 steam language global (RVA 0x19115A0) points into the image (0x%X)" % sg[0])
    else:
        print("FAIL: r131 steam language global (RVA 0x19115A0) = %s" % (hex(sg[0]) if sg else "None"))
        ok = False
    sent = raw_at_rva(0x1974A0C, 4)
    sent_ptr = qwords_at(0x1974A38, 1)
    if sent == b"\xff\xff\xff\xff" and sent_ptr and sent_ptr[0] == pe.image_base + 0x1974A0C:
        print("PASS: r131 active-text sentinel [0x1974A38] -> 0x%X (value -1)" % sent_ptr[0])
    else:
        print("FAIL: r131 active-text sentinel mismatch (ptr=%s value=%s)" %
              (hex(sent_ptr[0]) if sent_ptr else "None", sent.hex() if sent else "None"))
        ok = False

    print("")
    if ok:
        print("RESULT: OK - this sr_hv.exe matches SR4 Alt+Tab + Online Fix loader %s; all %d patch sites verified." % (LOADER_VERSION, len(ranges)))
        return 0
    print("RESULT: NOT SUPPORTED - loader will log 'build check: UNSUPPORTED' (or a group will be disabled) for this exe.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
