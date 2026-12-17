"""Sprite data <-> list of named sprites with absolute tile coordinates.

Format (smwspeedruns.com Level_Data_Format "Sprite Header" / "Sprite Data"; SMWDisX
lvl/level_building_macros.asm:2524-2543 %S_Sprite / %S_Header):

  header   SBNMMMMM            S buoyancy, B no sprite-Layer 2 interaction, N new sprite system (LM 3.00+), M memory
  sprite   yyyyEESY XXXXssss NNNNNNNN [extension bytes]
           horizontal: y = yyyy|Y<<4, x = XXXX|ssss<<4|S<<8, EE extra bits, N sprite id; vertical levels swap x/y
  end      FF  (new system: FF FE; FF 00-7F = Y position jump; FF FF = a sprite whose first byte is FF)

Extension bytes: the MWL does not store each sprite's size (MWL File Format, Ankouno/SMW-Data). Decoding assumes
3 bytes unless a size table is given: when ROM byte $0EF30F == 0x42, read3($0EF30C) points at 0x400 sizes,
indexed extra_bits*0x100 + id (Level_Data_Format "Sprite Data"). Encoding needs no table: each sprite carries its
own `ext` bytes. Y-position jumps stay explicit `{yjump: n}` entries; sprite y values after one are the raw
5-bit field plus screen bits, not offset by the jump.
"""
from __future__ import annotations

from . import names_gen as names
from .fields import pack_bits, unpack_bits

HEADER = [("buoyancy", 7, 7), ("no_layer2_interaction", 6, 6), ("new_system", 5, 5), ("memory", 4, 0)]
_BY_NAME = {n: k for k, (n, _) in names.SPRITES.items()}


def sprite_name(sid: int) -> str:
    return names.SPRITES[sid][0] if sid in names.SPRITES else f"Sprite{sid:02X}"


def sprite_id(name: str) -> int:
    if name in _BY_NAME:
        return _BY_NAME[name]
    if name.startswith("Sprite"):
        return int(name[6:], 16)
    raise ValueError(f"unknown sprite {name!r}; use a name from names_gen.py or Sprite<hex id>")


def kind(e: dict) -> str:
    """What a placed sprite is for tools (reach, render labels): `Custom<id>` when its extra bits have bit 1 set
    (Lunar Magic / PIXI custom sprites use extra bits 2 and 3: PIXI README "Extra bits"), else its vanilla name.
    The YAML keeps the vanilla name + `extra`, so the codec stays lossless."""
    if int(e.get("extra", 0)) & 2:
        return f"Custom{sprite_id(str(e['spr'])):02X}"
    return str(e["spr"])


def sizes_from_rom(rom: bytes) -> bytes | None:
    """The 0x400-byte sprite size table of an LM ROM, or None (vanilla: all sprites are 3 bytes)."""
    off = 0x200 if len(rom) % 0x8000 == 0x200 else 0

    def pc(snes: int) -> int:   # LoROM (pack.toml mapper = "lorom")
        return off + ((snes >> 16) & 0x7F) * 0x8000 + (snes & 0x7FFF)

    if rom[pc(0x0EF30F)] != 0x42:
        return None
    p = pc(0x0EF30C)
    table = rom[p] | rom[p + 1] << 8 | rom[p + 2] << 16
    return rom[pc(table):pc(table) + 0x400]


def decode(data: bytes, vertical: bool, sizes: bytes | None = None) -> tuple[dict, list[dict], bytes]:
    """Sprite section payload -> (header fields, sprites, tail from the terminator on)."""
    header = unpack_bits(data[0], HEADER)
    new = header["new_system"]
    out, i = [], 1
    while i < len(data):
        if data[i] == 0xFF:
            if not new or i + 1 >= len(data) or data[i + 1] == 0xFE:
                break
            cmd = data[i + 1]
            if cmd < 0x80:
                out.append({"yjump": cmd})
                i += 2
                continue
            if cmd != 0xFF:
                break
            i += 1   # FF FF: the second FF is the sprite's first byte
        if i + 3 > len(data):
            break
        b0, b1, sid = data[i], data[i + 1], data[i + 2]
        extra = (b0 >> 2) & 3
        n = sizes[extra * 0x100 + sid] if sizes else 3
        if n < 3 or i + n > len(data):
            break
        a = b0 >> 4 | (b0 & 1) << 4
        c = b1 >> 4 | (b1 & 0x0F) << 4 | (b0 & 2) << 7
        x, y = (a, c) if vertical else (c, a)
        e = {"spr": sprite_name(sid), "x": x, "y": y}
        if extra:
            e["extra"] = extra
        if n > 3:
            e["ext"] = data[i + 3:i + n].hex(" ").upper()
        out.append(e)
        i += n
    return header, out, data[i:]


def encode(header: dict, sprites: list[dict], vertical: bool) -> bytes:
    hb = pack_bits(header, HEADER)
    new = bool(header.get("new_system"))
    out = bytearray([hb])
    for e in sprites:
        if "yjump" in e:
            out += bytes([0xFF, int(e["yjump"])])
            continue
        x, y = int(e["x"]), int(e["y"])
        a, c = (x, y) if vertical else (y, x)
        if a > 0x1F or c > 0x1FF:
            raise ValueError(f"sprite {e['spr']} at ({x},{y}) is out of range")
        b0 = (a & 0x0F) << 4 | (int(e.get("extra", 0)) & 3) << 2 | (c >> 8 & 1) << 1 | (a >> 4 & 1)
        b1 = (c & 0x0F) << 4 | (c >> 4 & 0x0F)
        if b0 == 0xFF:   # would read as the end marker: only the new system can escape it (FF FF)
            if not new:
                raise ValueError(f"sprite {e['spr']} at ({x},{y}) encodes as FF: needs header new_system")
            out.append(0xFF)
        out += bytes([b0, b1, sprite_id(str(e["spr"]))])
        if e.get("ext"):
            out += bytes.fromhex(str(e["ext"]))
    return bytes(out)

