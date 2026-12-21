import glob, os, struct, zlib, sys

d = r"D:\sr4-re\extracted\relected\misc"


def parse(path):
    b = open(path, "rb").read()
    magic, ver, nb, sc = struct.unpack_from("<IHHI", b, 0)
    recs = {}
    for i in range(nb):
        cnt, off = struct.unpack_from("<QQ", b, 12 + i * 16)
        if cnt == 0 or off == 0 or off + 8 * cnt > len(b):
            continue
        for o in struct.unpack_from("<%dQ" % cnt, b, off):
            if o == 0 or o + 4 > len(b):
                continue
            h, = struct.unpack_from("<I", b, o)
            end = o + 4
            while end + 1 < len(b) and b[end:end + 2] != b"\x00\x00":
                end += 2
            recs[h] = b[o + 4:end].decode("utf-16-le", "replace")
    return recs, ver, len(b)


locales = {}
for f in glob.glob(os.path.join(d, "*_*.le_strings")):
    base = os.path.basename(f)
    stem, ext = os.path.splitext(base)
    loc = stem.rsplit("_", 1)[1]
    locales.setdefault(loc, []).append(f)

print("locales:", {k: len(v) for k, v in sorted(locales.items())})
all_recs = {}
for loc in sorted(locales):
    recs = {}
    tot = 0
    ver = None
    for f in sorted(locales[loc]):
        r, v, sz = parse(f)
        recs.update(r)
        tot += sz
        ver = v
    all_recs[loc] = recs
    raw = "\n".join(recs.values()).encode("utf-8")
    comp = zlib.compress(raw, 9)
    print("%s: files=%d strings=%d ver=%s rawbytes=%d utf8=%d zlib=%d" % (loc, len(locales[loc]), len(recs), ver, tot, len(raw), len(comp)))

for loc in ("ru", "de", "fr", "es", "it", "pl", "jp", "cz", "nl", "sk", "ko"):
    if loc not in all_recs:
        continue
    recs = all_recs[loc]
    # find the string for hash of COOP_MENU_INVITE
    def crcv(tag):
        crc = 0
        for ch in tag.lower().encode("ascii"):
            crc ^= ch
            for _ in range(8):
                crc = (crc >> 1) ^ (0xEDB88320 if crc & 1 else 0)
        return crc & 0xFFFFFFFF
    h = crcv("COOP_MENU_INVITE")
    s = recs.get(h)
    print(loc, "COOP_MENU_INVITE:", repr(s), [hex(ord(c)) for c in (s or "")[:10]])
