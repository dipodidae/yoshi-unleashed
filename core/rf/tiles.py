"""Planar tile decode (2/3/4bpp; 3bpp = the ALttP layout). Ported from HUSH tools/gfxlib.py."""
from __future__ import annotations

import hashlib


def decode_tile(data: bytes, bpp: int) -> list[list[int]]:
    rows = [[0] * 8 for _ in range(8)]
    for y in range(8):
        planes = [data[2 * y], data[2 * y + 1]]
        if bpp >= 3:
            planes.append(data[16 + y] if bpp == 3 else data[16 + 2 * y])
        if bpp == 4:
            planes.append(data[17 + 2 * y])
        for x in range(8):
            v = 0
            for p, b in enumerate(planes):
                v |= ((b >> (7 - x)) & 1) << p
            rows[y][x] = v
    return rows


def tile_key(rows) -> str:
    return hashlib.sha1(bytes(v for r in rows for v in r)).hexdigest()[:16]


def variants(rows):
    """Tile + its H, V and HV flips: VRAM tiles may be stored flipped relative to the source."""
    return [rows, [r[::-1] for r in rows], rows[::-1], [r[::-1] for r in rows[::-1]]]
