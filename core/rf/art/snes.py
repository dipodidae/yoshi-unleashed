"""SNES encodings: BGR15 palettes and planar 2/4bpp tiles (row-major 8x8 tiles of a sprite)."""
from __future__ import annotations

from .palette import Palette


def palette_bytes(p: Palette) -> bytes:
    words = p.words()
    words += [0] * (16 - len(words))
    return b"".join(w.to_bytes(2, "little") for w in words[:16])


def encode_tile(rows: list[list[int]], bpp: int) -> bytes:
    """One 8x8 tile, SNES planar: planes (0,1) interleaved per row, then (2,3). Ported from HUSH gfxlib."""
    if bpp not in (2, 4):
        raise ValueError(f"bpp {bpp} not supported (2 or 4)")
    pl = [[0] * 8 for _ in range(bpp)]
    for y in range(8):
        for x in range(8):
            v = rows[y][x]
            if v >= (1 << bpp):
                raise ValueError(f"pixel value {v} does not fit {bpp}bpp")
            for p in range(bpp):
                pl[p][y] |= ((v >> p) & 1) << (7 - x)
    out = bytearray()
    for y in range(8):
        out += bytes((pl[0][y], pl[1][y]))
    if bpp == 4:
        for y in range(8):
            out += bytes((pl[2][y], pl[3][y]))
    return bytes(out)


def split_tiles(grid: list[list[int]]) -> list[list[list[int]]]:
    h, w = len(grid), len(grid[0])
    if w % 8 or h % 8:
        raise ValueError(f"{w}x{h} is not a multiple of 8")
    return [[row[tx:tx + 8] for row in grid[ty:ty + 8]] for ty in range(0, h, 8) for tx in range(0, w, 8)]


def encode_tiles(grid: list[list[int]], bpp: int) -> bytes:
    return b"".join(encode_tile(t, bpp) for t in split_tiles(grid))
