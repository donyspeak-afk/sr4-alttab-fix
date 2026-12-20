#!/usr/bin/env python3
"""Verify that a sr_hv.exe matches the build supported by SR4 Alt+Tab Fix 1.0.2.

Checks:
  - file SHA-256 and size (the loader's build lock)
  - PE TimeDateStamp, x64 ImageBase/SizeOfImage
  - all 9 Alt+Tab/fullscreen patch signatures match exactly once in .text
    and the original bytes at each patch site are the expected ones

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

    for name, pat_hex, off, orig_hex, repl_hex in PATCHES:
        pat = hx(pat_hex); orig = hx(orig_hex); repl = hx(repl_hex)
        hits = []
        start = 0
        while True:
            i = pe.text.find(pat, start)
            if i < 0:
                break
            hits.append(i)
            start = i + 1
        if len(hits) != 1:
            print("FAIL: patch '%s': pattern matches=%d (expected 1)" % (name, len(hits))); ok = False
            continue
        site = hits[0] + off
        got = pe.text[site:site + len(orig)]
        if got != orig:
            print("FAIL: patch '%s': at RVA 0x%X expected %s, found %s" % (name, pe.rva_of_text_offset(site), orig.hex(), got.hex())); ok = False
        else:
            print("PASS: patch '%s': RVA 0x%X %s -> %s" % (name, pe.rva_of_text_offset(site), orig.hex(), repl.hex()))

    print("")
    if ok:
        print("RESULT: OK - this sr_hv.exe matches SR4 Alt+Tab Fix loader 1.0.2; all 9 patch sites found.")
        return 0
    print("RESULT: NOT SUPPORTED - loader will log 'build check: UNSUPPORTED' and stay disabled for this exe.")
    return 1


if __name__ == "__main__":
    sys.exit(main())
