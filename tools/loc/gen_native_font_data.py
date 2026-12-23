#!/usr/bin/env python3
"""Generate src/sr4_native_font_data.c/.h from the patched VF3/atlas research data.

Inputs (default: ../r133/font_ui relative to the repository root):
  font_patch_info.json          VF3 entry/atlas-x/y patches (from font_patch.py)
  patched_body_atlas.bin        patched BC2 512x512 1-mip body atlas payload
  patched_header_atlas.bin      patched BC3 1024x1024 9-mip header atlas payload
  pack_extract/font_body.vf3_pc        original VF3 (for header constants/orig x,y)
  pack_extract/font_header_pc.vf3_pc
  pack_extract/font_body_nobdr.gvbm_pc     original atlas payloads (for diff/bbox)
  pack_extract/font_header_pc_nobdr.gvbm_pc

Only the changed-block bounding box of each mip is emitted (full blocks inside
the box, unchanged blocks included so UpdateSubresource with a DstBox can
write it directly); untouched blocks are byte-identical by construction.

Usage: python tools/loc/gen_native_font_data.py [--src-dir DIR] [--out-dir src]
"""
import argparse
import json
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SRC = ROOT.parent / "r133" / "font_ui"

FONTS = {
    "body": dict(
        vf3="font_body.vf3_pc", vf3_name="font_body.peg", tex_name="font_body_nobdr.tga",
        orig_atlas="font_body_nobdr.gvbm_pc", patched="patched_body_atlas.bin",
        tex_w=512, tex_h=512, tex_mips=1, bc=2, desc="g_sr4_nf_body", blocks="g_sr4_nf_body_blocks",
    ),
    "header": dict(
        vf3="font_header_pc.vf3_pc", vf3_name="font_header_pc.peg", tex_name="font_header_pc_nobdr.tga",
        orig_atlas="font_header_pc_nobdr.gvbm_pc", patched="patched_header_atlas.bin",
        tex_w=1024, tex_h=1024, tex_mips=9, bc=3, desc="g_sr4_nf_header", blocks="g_sr4_nf_header_blocks",
    ),
}


def parse_vf3_header(d: bytes) -> dict:
    assert d[:4] == b"TNFV", "bad VF3 magic"
    ver = struct.unpack_from("<I", d, 4)[0]
    assert ver == 4
    count, first = struct.unpack_from("<ii", d, 8)
    line_h, cell_h = struct.unpack_from("<hh", d, 0x14)
    spacing = struct.unpack_from("<i", d, 0x1C)[0]
    kern = struct.unpack_from("<i", d, 0x20)[0]
    off_ent = 0x250 + kern * 6
    off_sx = off_ent + count * 16
    off_sy = off_sx + count * 4
    return dict(size=len(d), count=count, first=first, line_h=line_h, cell_h=cell_h,
                spacing=spacing, kern=kern, off_ent=off_ent, off_sx=off_sx, off_sy=off_sy)


def build_mips(orig: bytes, patched: bytes, w: int, h: int, mips: int):
    assert len(orig) == len(patched)
    off = 0
    mw, mh = w, h
    boxes = []
    out = bytearray()
    for m in range(mips):
        bw, bh = mw // 4, mh // 4
        nblocks = bw * bh * 16
        assert off + nblocks <= len(orig)
        changed = []
        for by in range(bh):
            for bx in range(bw):
                p = off + (by * bw + bx) * 16
                if orig[p:p + 16] != patched[p:p + 16]:
                    changed.append((bx, by))
        if changed:
            x0 = min(b[0] for b in changed)
            x1 = max(b[0] for b in changed)
            y0 = min(b[1] for b in changed)
            y1 = max(b[1] for b in changed)
            row_blocks = x1 - x0 + 1
            rows = y1 - y0 + 1
            start = len(out)
            for by in range(y0, y1 + 1):
                p0 = off + (by * bw + x0) * 16
                p1 = off + (by * bw + x1 + 1) * 16
                out += patched[p0:p1]
                # all blocks outside the bbox must be unchanged
            # verify the emitted box covers every changed block and nothing else changed
            xdata = bytes(out[start:])
            assert len(xdata) == row_blocks * rows * 16
            # verify unchanged blocks inside the box are identical
            for iy, by in enumerate(range(y0, y1 + 1)):
                for ix, bx in enumerate(range(x0, x1 + 1)):
                    p = off + (by * bw + bx) * 16
                    q = start + (iy * row_blocks + ix) * 16
                    assert out[q:q + 16] == patched[p:p + 16]
                    if orig[p:p + 16] != patched[p:p + 16]:
                        assert x0 <= bx <= x1 and y0 <= by <= y1
            boxes.append(dict(mip=m, left=x0 * 4, top=y0 * 4, right=(x1 + 1) * 4,
                              bottom=(y1 + 1) * 4, data_off=start, data_len=len(xdata),
                              changed=len(changed)))
        off += nblocks
        mw //= 2
        mh //= 2
    assert off == len(orig), (off, len(orig))
    return boxes, bytes(out)


def c_bytes(name: str, data: bytes) -> str:
    lines = [f"const unsigned char {name}[{len(data)}] = {{"]
    for i in range(0, len(data), 16):
        chunk = data[i:i + 16]
        lines.append("    " + ", ".join("0x%02x" % b for b in chunk) + ",")
    lines.append("};")
    return "\n".join(lines)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src-dir", default=str(DEFAULT_SRC))
    ap.add_argument("--out-dir", default=str(ROOT / "src"))
    args = ap.parse_args()
    src = Path(args.src_dir)
    out = Path(args.out_dir)
    info = json.loads((src / "font_patch_info.json").read_text(encoding="utf-8"))

    hdr = [
        "/* sr4_native_font_data.h - GENERATED by tools/loc/gen_native_font_data.py; do not edit.",
        " * Patched VF3 glyph entries/atlas placements + changed-block atlas boxes for",
        " * the synthesized Ukrainian glyphs (0x80=Є, 0x81=є, 0x82=Ґ, 0x83=ґ, 0x84=—,",
        " * 0x85=→, 0xAB=«, 0xBB=»). */",
        "#ifndef SR4_NATIVE_FONT_DATA_H",
        "#define SR4_NATIVE_FONT_DATA_H",
        "",
        "typedef struct Sr4NfVf3Patch {",
        "    unsigned short code;      /* glyph code (entry index = code - first) */",
        "    unsigned short pad;",
        "    unsigned int entry_off;   /* VF3 file offset of the 16-byte glyph entry */",
        "    unsigned int x_off;       /* VF3 file offset of uint32 atlas x */",
        "    unsigned int y_off;       /* VF3 file offset of uint32 atlas y */",
        "    unsigned int x, y;        /* target atlas placement */",
        "    int cursor, advance;      /* target entry cursor/advance (== cell width) */",
        "    int orig_entry[5];        /* original (cursor, advance, unk, kern16, pad16) */",
        "    unsigned int orig_x, orig_y;",
        "} Sr4NfVf3Patch;",
        "",
        "typedef struct Sr4NfMipBox {",
        "    unsigned int mip;",
        "    unsigned int left, top, right, bottom; /* pixels; multiples of 4 */",
        "    unsigned int data_off;    /* byte offset into the font's block payload */",
        "    unsigned int data_len;    /* (right-left)/4 * (bottom-top)/4 * 16 */",
        "} Sr4NfMipBox;",
        "",
        "typedef struct Sr4NfFontDesc {",
        "    const char *vf3_name;     /* expected VF3 name field (+0x28) */",
        "    const char *tex_name;     /* expected VF3 texture name field (+0x128) */",
        "    unsigned int vf3_size;",
        "    unsigned int count, first;",
        "    unsigned int line_h, cell_h;",
        "    int spacing;",
        "    unsigned int kern;",
        "    unsigned int off_ent, off_sx, off_sy;",
        "    unsigned int tex_w, tex_h, tex_mips;",
        "    unsigned int tex_bc;      /* 2 = BC2 family, 3 = BC3 family */",
        "    unsigned int patch_count;",
        "    const Sr4NfVf3Patch *patches;",
        "    unsigned int mip_count;",
        "    const Sr4NfMipBox *mips;",
        "    const unsigned char *blocks;",
        "    unsigned int blocks_len;",
        "} Sr4NfFontDesc;",
        "",
        "extern const Sr4NfFontDesc g_sr4_nf_body;",
        "extern const Sr4NfFontDesc g_sr4_nf_header;",
        "extern const unsigned char g_sr4_nf_body_blocks[];",
        "extern const unsigned char g_sr4_nf_header_blocks[];",
        "",
        "#endif /* SR4_NATIVE_FONT_DATA_H */",
        "",
    ]
    c_lines = [
        "/* sr4_native_font_data.c - GENERATED by tools/loc/gen_native_font_data.py; do not edit. */",
        '#include "sr4_native_font_data.h"',
        "",
    ]
    summary = {}
    for key in ("body", "header"):
        spec = FONTS[key]
        vf3 = (src / "pack_extract" / spec["vf3"]).read_bytes()
        vh = parse_vf3_header(vf3)
        orig_atlas = (src / "pack_extract" / spec["orig_atlas"]).read_bytes()
        patched_atlas = (src / spec["patched"]).read_bytes()
        assert len(patched_atlas) == len(orig_atlas)
        boxes, blocks = build_mips(orig_atlas, patched_atlas, spec["tex_w"], spec["tex_h"], spec["tex_mips"])
        patches = info[key]["vf3_patches"]
        p_lines = []
        for p in patches:
            eoff, xoff, yoff = p["entry_off"], p["x_off"], p["y_off"]
            assert eoff + 16 <= len(vf3) and xoff + 4 <= len(vf3) and yoff + 4 <= len(vf3)
            orig_entry = struct.unpack_from("<iiihh", vf3, eoff)
            assert list(orig_entry) == p["orig_entry"], (key, hex(p["code"]), orig_entry, p["orig_entry"])
            orig_x = struct.unpack_from("<I", vf3, xoff)[0]
            orig_y = struct.unpack_from("<I", vf3, yoff)[0]
            assert p["adv"] == p["wid"]
            p_lines.append(
                "    { 0x%04xu, 0u, %uu, %uu, %uu, %uu, %uu, %d, %d, { %d, %d, %d, %d, %d }, %uu, %uu },"
                % (p["code"], eoff, xoff, yoff, p["x"], p["y"], p["adv"], p["wid"],
                   orig_entry[0], orig_entry[1], orig_entry[2], orig_entry[3], orig_entry[4],
                   orig_x, orig_y))
        m_lines = []
        for b in boxes:
            assert b["data_len"] == ((b["right"] - b["left"]) // 4) * ((b["bottom"] - b["top"]) // 4) * 16
            m_lines.append("    { %uu, %uu, %uu, %uu, %uu, %uu, %uu }," % (
                b["mip"], b["left"], b["top"], b["right"], b["bottom"], b["data_off"], b["data_len"]))
        assert blocks
        c_lines.append(c_bytes(spec["blocks"], blocks))
        c_lines.append(f"static const Sr4NfVf3Patch {spec['desc']}_patches[{len(patches)}] = {{")
        c_lines.extend(p_lines)
        c_lines.append("};")
        c_lines.append(f"static const Sr4NfMipBox {spec['desc']}_mips[{len(boxes)}] = {{")
        c_lines.extend(m_lines)
        c_lines.append("};")
        c_lines.append(f"const Sr4NfFontDesc {spec['desc']} = {{")
        c_lines.append(f'    "{spec["vf3_name"]}", "{spec["tex_name"]}",')
        c_lines.append(f"    {vh['size']}u, {vh['count']}u, {vh['first']}u, {vh['line_h']}u, {vh['cell_h']}u,")
        c_lines.append(f"    {vh['spacing']}, {vh['kern']}u, {vh['off_ent']}u, {vh['off_sx']}u, {vh['off_sy']}u,")
        c_lines.append(f"    {spec['tex_w']}u, {spec['tex_h']}u, {spec['tex_mips']}u, {spec['bc']}u,")
        c_lines.append(f"    {len(patches)}u, {spec['desc']}_patches, {len(boxes)}u, {spec['desc']}_mips,")
        c_lines.append(f"    {spec['blocks']}, {len(blocks)}u")
        c_lines.append("};")
        c_lines.append("")
        summary[key] = dict(patches=len(patches), mips=len(boxes), blocks=len(blocks),
                            changed=sum(b["changed"] for b in boxes))
    (out / "sr4_native_font_data.h").write_text("\n".join(hdr), encoding="utf-8", newline="\n")
    (out / "sr4_native_font_data.c").write_text("\n".join(c_lines), encoding="utf-8", newline="\n")
    print("wrote", out / "sr4_native_font_data.c", summary)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
