"""Layer 1/2 object streams <-> lists of named objects with absolute tile coordinates.

Byte formats: smwspeedruns.com Level_Data_Format ("LDF", LM 3.70), sections "Object Data" .. "Extended Object 03";
the bit packing is also what SMWDisX's %L_Object / %L_ScreenExit / %L_ScreenJump macros emit
(SMWDisX lvl/level_building_macros.asm:15-80).

  standard object  NBBYYYYY bbbbXXXX SSSSSSSS        id = BB<<4|bbbb, N = new screen      (LDF "Standard Objects")
  extended object  N00YYYYY 0000XXXX EEEEEEEE        id 0, E = extended id                (LDF "Extended Objects")
  screen exit      000ppppp 0000wush 00000000 dddddddd                                     (LDF "Screen Exits")
  screen jump      000HHHHH 0000VVVV 00000001                                              (LDF "Screen Jump")
  15-bit exit      000ppppp 0000---- 00000010 dddddddd HHHHw11h                            (LDF "Extended Object 02")
  alt screen jump  000VVVVV 0000HHHH 00000011                                              (LDF "Extended Object 03")
  LM 22/23         4 bytes, 27/29: 5-8 bytes by form, 2D: 5 bytes, 24/25/26/28: 3 bytes    (LDF "Lunar Magic Objects")
  end              FF

Vertical levels swap the X/Y fields (LDF; SMWDisX level_building_macros.asm:20-27): the 5-bit field is X and
the nibble is Y within the screen. Horizontal: x = screen*16 + nibble, y = 32*V + 5-bit field (V = the jump's
vertical subscreen pair, LM 3.00+; 0 in vanilla).

Lossless rule: absolute positions are re-encoded the canonical way (new-screen flag for screen+1, else a screen
jump; a jump instead of the flag when the first byte would be FF, LDF "Screen Jump"). Any screen jump the
canonical encoder would not produce stays in the list as an explicit `{jump: ...}` entry. Anything not
understood (reserved LM objects 2A-2C, bad bits) ends decoding: the rest is kept as a raw `tail`.
"""
from __future__ import annotations

from functools import lru_cache

from . import names_gen as names
from .fields import hx

VERTICAL_MODES = {0x03, 0x04, 0x07, 0x08, 0x0A, 0x0D}   # SMWDisX level_building_macros.asm:2 isverticallevel()


def tileset_of(fg_bg_gfx: int) -> int:
    """FG/BG GFX setting -> tileset-specific object set 0-4 (SMWDisX level_building_macros.asm:5 tileset())."""
    s = fg_bg_gfx
    if s in (0, 7, 12, 15):
        return 0
    if s == 1:
        return 1
    if s in (2, 6, 8):
        return 2
    if s in (4, 5, 13):
        return 4
    return 3


# Settings byte usage per standard object, high nibble / low nibble (LDF "Standard Object List").
# h/w are stored minus one (SMWDisX: concat(<height>-1,<width>-1), e.g. level_building_macros.asm:516).
_HW = ("h", "w")
SETTINGS = {i: _HW for i in range(0x01, 0x0F)}
SETTINGS.update({
    0x0F: ("h", "type"), 0x10: ("type", "w"), 0x11: ("h", "unused"), 0x12: ("h", "type"), 0x13: ("h", "type"),
    0x14: _HW, 0x15: ("h", "type"), 0x16: _HW, 0x17: ("type", "w"), 0x18: _HW, 0x19: _HW, 0x1A: _HW, 0x1B: _HW,
    0x1C: ("unused", "w"), 0x1D: _HW, 0x1E: ("h", "type"), 0x1F: ("h", "unused"), 0x20: ("unused", "w"),
})
LONG_LEDGE = 0x21          # whole byte = width - 1 (LDF "Long ground ledge"; SMWDisX level_building_macros.asm:2044)
LM_DIRECT = (0x22, 0x23)   # 4 bytes: N10YYYYY 001BXXXX HHHHWWWW bbbbbbbb (LDF "Object 22/23")
LM_MAP16 = (0x27, 0x29)    # 5-8 bytes (LDF "Object 27/29")
LM_USER = 0x2D             # 5 bytes (LDF "Object 2D")
LM_RESERVED = (0x2A, 0x2B, 0x2C)
EXT_EXIT, EXT_JUMP, EXT_EXIT15, EXT_JUMP_ALT = 0x00, 0x01, 0x02, 0x03


# ---------------------------------------------------------------- names

@lru_cache(maxsize=None)
def _maps(tileset: int):
    by_key, by_name = {}, {}
    for k, (n, _) in names.STANDARD.items():
        by_key[("std", k)] = n
    for k, (n, _) in names.EXTENDED.items():
        by_key[("ext", k)] = n
    for (t, k), (n, _) in names.TILESET.items():
        if t == tileset:
            by_key[("std", k)] = n
    for key, n in by_key.items():
        if n in by_name:
            raise ValueError(f"object name {n} is not unique in tileset {tileset}")
        by_name[n] = key
    return by_key, by_name


def obj_name(kind: str, oid: int, tileset: int) -> str:
    n = _maps(tileset)[0].get((kind, oid))
    return n or (f"Object{oid:02X}" if kind == "std" else f"Ext{oid:02X}")


def obj_key(name: str, tileset: int) -> tuple[str, int]:
    k = _maps(tileset)[1].get(name)
    if k:
        return k
    for prefix, kind in (("Object", "std"), ("Ext", "ext")):
        if name.startswith(prefix):
            try:
                return kind, int(name[len(prefix):], 16)
            except ValueError:
                pass
    raise ValueError(f"unknown object {name!r} (tileset {tileset}); use a name from names_gen.py or Object2E/Ext98")


# ---------------------------------------------------------------- decode

def _size(data: bytes, i: int) -> int | None:
    """Byte length of the object at data[i], or None when not understood."""
    if i + 3 > len(data):
        return None
    b0, b1, b2 = data[i], data[i + 1], data[i + 2]
    oid = ((b0 >> 5) & 3) << 4 | b1 >> 4
    if oid == 0:
        return {EXT_EXIT: 4, EXT_EXIT15: 5}.get(b2, 3)
    if oid in LM_DIRECT:
        return 4
    if oid in LM_MAP16:
        if i + 4 > len(data):
            return None
        form = data[i + 3] >> 6   # 00/01: 5 bytes, 10: 6, 11: 7, or 8 with the conditional flag (byte 2 bit 7)
        return (5, 5, 6, 8 if b2 & 0x80 else 7)[form]
    if oid == LM_USER:
        return 5
    if oid in LM_RESERVED:
        return None
    return 3


def decode(data: bytes, vertical: bool, tileset: int) -> tuple[list[dict], bytes]:
    """Object stream (after the 5-byte primary header) -> (entries, tail). tail = terminator onwards."""
    entries, i, h, v = [], 0, 0, 0
    while i < len(data) and data[i] != 0xFF:
        n = _size(data, i)
        if n is None or i + n > len(data):
            break
        b = data[i:i + n]
        oid = ((b[0] >> 5) & 3) << 4 | b[1] >> 4
        if oid == 0 and b[2] in (EXT_EXIT, EXT_EXIT15, EXT_JUMP, EXT_JUMP_ALT):
            if b[0] & 0xE0 or b[1] & 0xF0:
                break
            e = _decode_special(b)
            if e is None:
                break
            if "jump" in e:
                h, v = e["jump"]
            elif "jump_alt" in e:
                v, h = e["jump_alt"]
            entries.append(e)
            i += n
            continue
        if b[0] & 0x80:
            h += 1
        f5, nib = b[0] & 0x1F, b[1] & 0x0F
        x, y = (f5, h * 16 + nib) if vertical else (h * 16 + nib, v * 32 + f5)
        kind, key = ("ext", b[2]) if oid == 0 else ("std", oid)
        e = {"obj": obj_name(kind, key, tileset), "x": x, "y": y}
        e.update(_decode_args(oid, b))
        entries.append(e)
        i += n
    return _minimize(entries, data[:i], vertical, tileset), data[i:]


def _decode_special(b: bytes) -> dict | None:
    if b[2] == EXT_JUMP:
        return {"jump": [b[0] & 0x1F, b[1] & 0x0F]}
    if b[2] == EXT_JUMP_ALT:
        return {"jump_alt": [b[0] & 0x1F, b[1] & 0x0F]}
    if b[2] == EXT_EXIT:   # 000ppppp 0000wush 00000000 dddddddd
        return {"exit": b[0] & 0x1F, "dest": hx(((b[1] & 1) << 8) | b[3], 3), "secondary": bool(b[1] & 2),
                "lm": bool(b[1] & 4), "water_or_midway": bool(b[1] & 8)}
    # 15-bit exit: 000ppppp 0000---- 00000010 dddddddd HHHHw11h
    if b[4] & 0x06 != 0x06:
        return None
    e = {"exit15": b[0] & 0x1F, "dest": hx((b[4] >> 4) << 9 | (b[4] & 1) << 8 | b[3], 4), "water": bool(b[4] & 8)}
    if b[1] & 0x0F:
        e["unused"] = b[1] & 0x0F
    return e


def _decode_args(oid: int, b: bytes) -> dict:
    if oid == 0:
        return {}
    if oid in LM_DIRECT:
        return {"tile": hx((oid & 1) << 8 | b[3], 3), "size": hx(b[2])}
    if oid in LM_MAP16 or oid == LM_USER:
        return {"data": " ".join(f"{c:02X}" for c in b[2:])}
    if oid == LONG_LEDGE:
        return {"w": b[2] + 1}
    roles = SETTINGS.get(oid)
    if roles is None:   # tileset-specific 2E-3F and LM bypass objects: meaning varies, keep the byte
        return {"s": hx(b[2])}
    out = {}
    for role, val in zip(roles, (b[2] >> 4, b[2] & 0x0F)):
        if role in ("h", "w"):
            out[role] = val + 1
        elif role == "type" or val:
            out[role] = val
    return out


def _minimize(entries: list[dict], original: bytes, vertical: bool, tileset: int) -> list[dict]:
    """Drop the screen jumps that the canonical encoder regenerates by itself."""
    out = list(entries)
    i = 0
    while i < len(out):
        if "jump" in out[i]:
            trial = out[:i] + out[i + 1:]
            try:
                if encode(trial, vertical, tileset) == original:
                    out = trial
                    continue
            except ValueError:
                pass
        i += 1
    return out


# ---------------------------------------------------------------- encode

def encode(entries: list[dict], vertical: bool, tileset: int) -> bytes:
    """Entries -> object stream bytes (without the FF terminator; callers add the decoded tail)."""
    out, h, v = bytearray(), 0, 0
    for e in entries:
        if "jump" in e:
            h, v = (int(c) for c in e["jump"])
            out += bytes([h & 0x1F, v & 0x0F, EXT_JUMP])
            continue
        if "jump_alt" in e:
            v, h = (int(c) for c in e["jump_alt"])
            out += bytes([v & 0x1F, h & 0x0F, EXT_JUMP_ALT])
            continue
        if "exit" in e:
            d = int(e["dest"])
            out += bytes([int(e["exit"]) & 0x1F, (8 if e.get("water_or_midway") else 0) | (4 if e.get("lm") else 0)
                          | (2 if e.get("secondary") else 0) | (d >> 8 & 1), EXT_EXIT, d & 0xFF])
            continue
        if "exit15" in e:
            d = int(e["dest"])
            out += bytes([int(e["exit15"]) & 0x1F, int(e.get("unused", 0)) & 0x0F, EXT_EXIT15, d & 0xFF,
                          (d >> 9 & 0x0F) << 4 | (8 if e.get("water") else 0) | 0x06 | (d >> 8 & 1)])
            continue
        kind, key = obj_key(str(e["obj"]), tileset)
        if kind == "std" and key in LM_DIRECT:   # the tile number picks page 0 (22) or page 1 (23)
            key = LM_DIRECT[int(e["tile"]) >> 8 & 1]
        oid = 0 if kind == "ext" else key
        x, y = int(e["x"]), int(e["y"])
        if vertical:
            th, tv, f5, nib = y >> 4, 0, x, y & 0x0F
            if x > 0x1F:
                raise ValueError(f"{e['obj']} x={x} is outside a vertical level (0-31)")
        else:
            th, tv, f5, nib = x >> 4, y >> 5, y & 0x1F, x & 0x0F
        b0 = (oid >> 4 & 3) << 5 | f5
        flag = 0
        if (th, tv) != (h, v):
            if tv == v and th == h + 1 and (b0 | 0x80) != 0xFF:
                flag, h = 0x80, th
            else:
                h, v = th, tv
                out += bytes([h & 0x1F, v & 0x0F, EXT_JUMP])
        out += bytes([flag | b0, (oid & 0x0F) << 4 | nib]) + _encode_args(oid, key, e)
    return bytes(out)


def _encode_args(oid: int, key: int, e: dict) -> bytes:
    if oid == 0:
        return bytes([key])
    if oid in LM_DIRECT:
        return bytes([int(e["size"]), int(e["tile"]) & 0xFF])
    if oid in LM_MAP16 or oid == LM_USER:
        return bytes.fromhex(str(e["data"]))
    if oid == LONG_LEDGE:
        return bytes([int(e["w"]) - 1])
    roles = SETTINGS.get(oid)
    if roles is None:
        return bytes([int(e["s"])])
    nibs = []
    for role in roles:
        val = int(e.get(role, 1 if role in ("h", "w") else 0))
        nibs.append(val - 1 if role in ("h", "w") else val)
    if not all(0 <= n <= 15 for n in nibs):
        raise ValueError(f"{e.get('obj')}: settings {dict(zip(roles, nibs))} out of range (h/w 1-16, type 0-15)")
    return bytes([nibs[0] << 4 | nibs[1]])
