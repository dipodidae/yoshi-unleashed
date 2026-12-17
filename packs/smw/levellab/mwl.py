"""Lunar Magic .mwl level files <-> a Level model (plain dicts/lists, ready for YAML).

Container: "MWL File Format" (Ankouno/SMW-Data Misc/MWL File Format.md, LM 3.63; checked against LM 3.71 exports):
  0x00 "LM" + version (u16, 3.71 = 71 03), 0x04 pointer-list offset (u32), 0x08 its size (u32),
  0x0C 4 flag bytes (bit 0 = SMA2), 0x10 48-byte comment; pointer list = 8 x (offset u32, size u32):
  level info, layer 1, layer 2, sprites, palette, secondary entrances, ExAnimation, ExGFX/bypass.
All 512 vanilla exports use the canonical layout (list at 0x40, sections back to back in that order);
serialize() writes exactly that, parse() refuses anything else instead of losing bytes.

Field layouts inside the sections: smwspeedruns.com Level_Data_Format ("LDF", LM 3.70). Every byte is either
decoded into fields that cover all of its bits (uncovered bits go to `_rest*` keys) or kept as hex.
"""
from __future__ import annotations

import struct
from dataclasses import dataclass, field

from . import objects, sprites
from .fields import blob, hx, pack_bits, unblob, unpack_bits, unword_rows, word_rows, words

SECTIONS = ("info", "layer1", "layer2", "sprites", "palette", "entrances", "exanimation", "exgfx")


class MwlError(ValueError):
    pass


@dataclass
class Mwl:
    version: int = 0x0371
    flags: bytes = bytes(4)
    comment: bytes = bytes(48)
    sections: list[bytes] = field(default_factory=lambda: [b""] * 8)

    @classmethod
    def parse(cls, b: bytes) -> "Mwl":
        if len(b) < 0x80 or b[:2] != b"LM":
            raise MwlError("not an MWL file (no 'LM' magic)")
        ver, po, ps = struct.unpack_from("<HII", b, 2)
        if po != 0x40 or ps != 0x40:
            raise MwlError(f"non-canonical pointer list at {po:#x} size {ps:#x}")
        secs, off = [], 0x80
        for i in range(8):
            o, s = struct.unpack_from("<II", b, po + 8 * i)
            if o != off:
                raise MwlError(f"section {SECTIONS[i]} at {o:#x}, expected {off:#x} (non-canonical layout)")
            secs.append(b[o:o + s])
            off = o + s
        if off != len(b):
            raise MwlError(f"{len(b) - off} bytes after the last section")
        return cls(ver, b[0x0C:0x10], b[0x10:0x40], secs)

    def serialize(self) -> bytes:
        out = bytearray(b"LM" + struct.pack("<HII", self.version, 0x40, 0x40) + self.flags + self.comment)
        off = 0x80
        for s in self.sections:
            out += struct.pack("<II", off, len(s))
            off += len(s)
        for s in self.sections:
            out += s
        return bytes(out)


# ---------------------------------------------------------------- bitfield tables (LDF section cited per table)

# Primary level header, first 5 bytes of layer 1 data (LDF "Primary Level Header": BBBLLLLL CCCOOOOO 3MMMSSSS
# TTPPPFFF IIVVZZZZ; SMWDisX level_building_macros.asm:97-102 %L_Header packs the same fields).
PRIMARY = [
    [("bg_palette", 7, 5), ("last_screen", 4, 0)],
    [("back_area_color", 7, 5), ("mode", 4, 0)],
    [("layer3_priority", 7, 7), ("music", 6, 4), ("sprite_gfx", 3, 0)],
    [("timer", 7, 6), ("sprite_palette", 5, 3), ("fg_palette", 2, 0)],
    [("item_memory", 7, 6), ("vertical_scroll", 5, 4), ("fg_bg_gfx", 3, 0)],
]
# Secondary header tables (LDF "Secondary Level Header", LM 3.40+ row), keyed by their ROM table address.
SECONDARY = {
    "05F000": [("layer2_scroll", 7, 4), ("entrance_y", 3, 0)],                               # hhhhyyyy
    "05F200": [("layer3", 7, 6), ("entrance_action", 5, 3), ("entrance_x", 2, 0)],           # 33AAAxxx
    "05F400": [("midway_screen", 7, 4), ("entrance_fg", 3, 2), ("entrance_bg", 1, 0)],       # MMMMffbb
    "05F600": [("no_yoshi_intro", 7, 7), ("unknown_vertical", 6, 6), ("vertical_position", 5, 5),
               ("entrance_screen", 4, 0)],                                                   # NUVEEEEE
    "05DE00": [("slippery", 7, 7), ("water", 6, 6), ("position_method2", 5, 5), ("entrance_x_hi", 4, 3),
               ("smart_spawn", 2, 2), ("spawn_range", 1, 0)],                                # IWPXXtTT
    "06FC00": [("bg_relative", 7, 7), ("entrance_offset_hi", 6, 6), ("entrance_y_hi", 5, 0)],  # OFYYYYYY
    "06FE00": [("entrance_relative", 7, 7), ("face_left", 6, 6), ("bg_height", 4, 0)],          # RL-ooooo
    "expanded": [("uses_layer2_or_3", 7, 7), ("show_bottom_row", 6, 6), ("horizontal_mode", 4, 0)],  # TB0MMMMM
    "06FA00": [("separate_l2_scroll", 7, 7), ("layer2_scroll_hi", 6, 6), ("auto_screens", 5, 5),
               ("layer2_vscroll", 4, 0)],                                                    # SHCvvvvv
}
# Midway entrance tables 1-4 (LDF "Midway Entrances", 3.00+ row: IWHMXAAA yyyyxxxx RLE-ffbb -FYYYYYY).
MIDWAY = [
    [("slippery", 7, 7), ("water", 6, 6), ("separate", 5, 5), ("screen_hi", 4, 4), ("x_hi", 3, 3),
     ("action", 2, 0)],
    [("y", 7, 4), ("x", 3, 0)],
    [("relative", 7, 7), ("face_left", 6, 6), ("redirect", 5, 5), ("fg", 3, 2), ("bg", 1, 0)],
    [("offset_hi", 6, 6), ("y_hi", 5, 0)],
]
# Level info section byte offsets (MWL File Format "Level Information").
INFO_SECONDARY = {"05F000": 2, "05F200": 3, "05F400": 4, "05F600": 5, "05DE00": 6,
                  "06FC00": 14, "06FE00": 15, "expanded": 16, "06FA00": 17}
INFO_MIDWAY = 9
INFO_FIXED = 18
# Secondary entrance, 8 bytes (MWL "Secondary Entrances"; bits: LDF "Secondary Entrances", 3.00+ row).
ENTRANCE = {
    "05FA00": [("bg", 7, 6), ("fg", 5, 4), ("y", 3, 0)],                                      # bbffyyyy
    "05FC00": [("x", 7, 5), ("screen", 4, 0)],                                                # xxxSSSSS
    "05FE00": [("slippery", 7, 7), ("position_method2", 6, 6), ("x_hi", 5, 4), ("dest_hi", 3, 3),
               ("action", 2, 0)],                                                             # IPXXDAAA
    "dyn1": [("exit_to_overworld", 7, 7), ("offset_hi", 6, 6), ("y_hi", 5, 0)],               # EFYYYYYY
    "dyn2": [("relative", 7, 7), ("face_left", 6, 6), ("water", 5, 5)],                       # RLW-----
}
EXGFX_SLOTS = ("AN2", "LT3", "BG3", "BG2", "FG3", "BG1", "FG2", "FG1",
               "SP4", "SP3", "SP2", "SP1", "LG4", "LG3", "LG2", "LG1")   # MWL "ExGFX And Bypass Information"
L2_TILEMAP_BITS = 0x0A   # $0EF310 bbBBVFCT: V (vanilla BG) or C (custom BG) set = tilemap (LDF "Background Data")


def _bits_multi(data: bytes, table: dict, at: dict) -> dict:
    out = {}
    for key, spec in table.items():
        out.update(unpack_bits(data[at[key]], spec, rest=f"_rest_{key}"))
    return out


def _pack_multi(d: dict, table: dict, at: dict, buf: bytearray) -> None:
    for key, spec in table.items():
        buf[at[key]] = pack_bits(d, spec, rest=f"_rest_{key}")


# ---------------------------------------------------------------- Level

@dataclass
class Level:
    """One level, every MWL byte accounted for. Dict/list fields are exactly what yamlio writes."""
    number: int = 0
    mwl: dict = field(default_factory=dict)
    info: dict = field(default_factory=dict)
    header: dict = field(default_factory=dict)
    layer1: dict = field(default_factory=dict)
    layer2: dict = field(default_factory=dict)
    sprites: dict = field(default_factory=dict)
    palette: dict = field(default_factory=dict)
    entrances: dict = field(default_factory=dict)
    exanimation: dict = field(default_factory=dict)
    exgfx: dict = field(default_factory=dict)

    @property
    def vertical(self) -> bool:
        return self.header.get("mode", 0) in objects.VERTICAL_MODES

    @property
    def tileset(self) -> int:
        return objects.tileset_of(self.header.get("fg_bg_gfx", 0))


def decode(b: bytes, sprite_sizes: bytes | None = None) -> Level:
    m = Mwl.parse(b)
    s = dict(zip(SECTIONS, m.sections))
    lv = Level()
    lv.mwl = {"lm_version": hx(m.version, 4), "flags": blob(m.flags), "comment": m.comment.decode("latin-1")}
    if lv.mwl["comment"].encode("latin-1") != m.comment:
        raise MwlError("comment is not latin-1 round-trippable")

    info = s["info"]   # MWL "Level Information"
    lv.number = info[0] | info[1] << 8
    lv.info = {
        "secondary": _bits_multi(info, SECONDARY, INFO_SECONDARY),
        "midway": {k: v for i, spec in enumerate(MIDWAY)
                   for k, v in unpack_bits(info[INFO_MIDWAY + i], spec, rest=f"_rest_t{i + 1}").items()},
        "unused": blob(info[7:9] + info[13:14]),
        "padding": blob(info[INFO_FIXED:]),
    }

    l1 = s["layer1"]   # 8-byte header, then the raw layer 1 data (MWL "Layer 1/2 Data and Sprite Data")
    for i, spec in enumerate(PRIMARY):
        lv.header.update(unpack_bits(l1[8 + i], spec))
    objs, tail = objects.decode(l1[13:], lv.vertical, lv.tileset)
    lv.layer1 = {"section_header": blob(l1[:8]), "objects": objs}
    if tail != b"\xff":
        lv.layer1["tail"] = blob(tail)

    l2 = s["layer2"]
    lv.layer2 = {"section_header": blob(l2[:8])}
    if len(l2) <= 8:
        pass
    elif l2[0] & L2_TILEMAP_BITS:   # BG tilemap: 16-bit Map16 tiles, left half then right half
        lv.layer2["bg_tilemap"] = word_rows(words(l2[8:]))
    else:   # object data with its own (ignored) 5-byte primary header
        objs, tail = objects.decode(l2[13:], lv.vertical, lv.tileset)
        lv.layer2.update({"primary_header": blob(l2[8:13]), "objects": objs})
        if tail != b"\xff":
            lv.layer2["tail"] = blob(tail)

    sp = s["sprites"]
    hdr, sprs, tail = sprites.decode(sp[8:], lv.vertical, sprite_sizes)
    lv.sprites = {"section_header": blob(sp[:8]), "header": hdr, "list": sprs}
    if tail != (b"\xff\xfe" if hdr["new_system"] else b"\xff"):
        lv.sprites["tail"] = blob(tail)

    pal = s["palette"]   # 8-byte header, then 16-bit colours; the last one is the back area colour
    lv.palette = {"section_header": blob(pal[:8]), "colors": word_rows(words(pal[8:]))}

    en = s["entrances"]
    lv.entrances = {"section_header": blob(en[:8]), "list": [_entrance(en[i:i + 8]) for i in range(8, len(en), 8)]}

    ex = s["exanimation"]
    lv.exanimation = {"section_header": blob(ex[:8]), "data": blob(ex[8:])}

    g = s["exgfx"]
    lv.exgfx = {slot: hx(w, 4) for slot, w in zip(EXGFX_SLOTS, words(g[:32]))}
    if len(g) != 32:
        lv.exgfx["_extra"] = blob(g[32:])
    return lv


def _entrance(e: bytes) -> dict:
    if len(e) != 8:
        return {"raw": blob(e)}
    d = {"id": hx(e[0] | e[1] << 8, 3)}
    if e[5] & 0x80:   # "exit to overworld": a different format (LDF), kept as bytes in v0
        d["raw"] = blob(e[2:])
        return d
    for i, (key, spec) in enumerate(ENTRANCE.items()):
        d.update(unpack_bits(e[2 + i], spec, rest=f"_rest_{key}"))
    if e[7]:
        d["unused"] = hx(e[7])
    return d


def _entrance_bytes(d: dict) -> bytes:
    if "id" not in d:
        return unblob(d["raw"])
    i = int(d["id"])
    if "raw" in d:
        return bytes([i & 0xFF, i >> 8]) + unblob(d["raw"])
    body = bytes(pack_bits(d, spec, rest=f"_rest_{key}") for key, spec in ENTRANCE.items())
    return bytes([i & 0xFF, i >> 8]) + body + bytes([int(d.get("unused", 0))])


def encode(lv: Level) -> bytes:
    m = Mwl(int(lv.mwl.get("lm_version", 0x0371)), unblob(lv.mwl.get("flags", "00*4")),
            str(lv.mwl.get("comment", "")).encode("latin-1").ljust(48, b"\0")[:48])

    info = bytearray(INFO_FIXED) + unblob(lv.info.get("padding", ""))
    info[0:2] = bytes([lv.number & 0xFF, lv.number >> 8])
    _pack_multi(lv.info.get("secondary", {}), SECONDARY, INFO_SECONDARY, info)
    mid = lv.info.get("midway", {})
    for i, spec in enumerate(MIDWAY):
        info[INFO_MIDWAY + i] = pack_bits(mid, spec, rest=f"_rest_t{i + 1}")
    unused = unblob(lv.info.get("unused", "00 00 00"))
    info[7:9], info[13] = unused[:2], unused[2]

    hdr = bytes(pack_bits(lv.header, spec) for spec in PRIMARY)
    l1 = (unblob(lv.layer1["section_header"]) + hdr
          + objects.encode(lv.layer1.get("objects", []), lv.vertical, lv.tileset)
          + unblob(lv.layer1.get("tail", "FF")))

    l2d = lv.layer2
    l2 = unblob(l2d["section_header"])
    if "bg_tilemap" in l2d:
        l2 += unword_rows(l2d["bg_tilemap"])
    elif "objects" in l2d:
        l2 += (unblob(l2d["primary_header"]) + objects.encode(l2d["objects"], lv.vertical, lv.tileset)
               + unblob(l2d.get("tail", "FF")))

    sp = lv.sprites
    new = bool(sp["header"].get("new_system"))
    spr = (unblob(sp["section_header"]) + sprites.encode(sp["header"], sp.get("list", []), lv.vertical)
           + unblob(sp.get("tail", "FF FE" if new else "FF")))

    pal = unblob(lv.palette["section_header"]) + unword_rows(lv.palette["colors"])
    ent = unblob(lv.entrances["section_header"]) + b"".join(_entrance_bytes(e) for e in lv.entrances.get("list", []))
    exa = unblob(lv.exanimation["section_header"]) + unblob(lv.exanimation.get("data", ""))
    gfx = b"".join(int(lv.exgfx.get(sl, 0)).to_bytes(2, "little") for sl in EXGFX_SLOTS)
    gfx += unblob(lv.exgfx.get("_extra", ""))

    m.sections = [bytes(info), l1, l2, spr, pal, ent, exa, gfx]
    return m.serialize()
