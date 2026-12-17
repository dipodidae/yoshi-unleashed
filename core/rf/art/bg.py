"""`./rf art bg <hack>`: full-screen Mode 1 backgrounds (title screens) from per-layer PNGs.

gfx/bg.toml:
    [[screen]]
    name = "title"          # folder gfx/<name>/ and output folder build/gfx/<name>/, asm define prefix

gfx/<name>/ holds (the artist's format, e.g. hacks/screwloose/gfx/title/README.md):
    bg1.png, bg2.png   indexed 256x224, pixel value = CGRAM index (row*16 + idx), 0 = transparent (4bpp)
    bg3.png            indexed 256x224, pixel value = pal*4 + idx (2bpp, Mode 1), 0 = transparent
    tilepal.json       {"bg1_row": 28x32, "bg2_row": 28x32, "bg3_pal": 28x32}: the palette of every 8x8 cell
    palettes.toml      [bg.rowN] / [bg3.palN] {cgram_base, colors=[{index, bgr15}]}, [backdrop] bgr15,
                       optional cycles: any table with `cgram_indices` + `frames` (e.g. [crackle])

Output, build/gfx/<name>/ (written before asar runs, so src/ can incbin it):
    bg_tiles.bin   BG1+BG2 4bpp tiles, one shared pool (tile 0 blank), deduplicated with H/V/HV flips
    bg3_tiles.bin  BG3 2bpp tiles (tile 0 blank), deduplicated the same way
    bg1_map.bin, bg2_map.bin, bg3_map.bin   32x32 tilemaps, words `vhopppcc cccccccc` (BG3 priority 1)
    cgram.bin      128 BGR15 words (CGRAM $00-$7F): backdrop, rows and BG3 palettes
    <cycle>.bin    a cycle's frames, len(cgram_indices) words per frame, frame after frame
    <name>_bg.asm  sizes and counts as asar defines (`!<name>_bg_tiles`, `!<name>_bg_tiles_bytes`, ...)

Fails (RfError, naming the cell) on: a cell whose pixels use two palette rows or disagree with tilepal.json, a
pixel at CGRAM $64 (SMW rewrites it every NMI: hacks/screwloose/spikes/title.md), more than 768 BG1+BG2 tiles
(VRAM words $0000-$2FFF) or more than 256 BG3 tiles, and a CGRAM index two palettes give different colours.
Tile bytes: SNES planar (snes.encode_tile); map format: fullsnes "BG Map" (bit 15 V, 14 H, 13 priority, 10-12 pal).
"""
from __future__ import annotations

import json
import tomllib
from pathlib import Path

from ..errors import RfError
from ..hack import Hack
from . import snes

W, H = 256, 224
COLS, ROWS = W // 8, H // 8                  # 32 x 28 visible cells; maps are 32x32 (rows 28-31 blank)
MAX_BG, MAX_BG3 = 768, 256
NMI_COLOUR = 0x64                            # FlashingColors, CODE_00A418 (SMWDisX bank_00.asm:4661-4675)
CGRAM_WORDS = 128


def config(h: Hack) -> list[dict]:
    f = h.dir / "gfx" / "bg.toml"
    return tomllib.loads(f.read_text()).get("screen", []) if f.exists() else []


def load_png(path: Path) -> list[list[int]]:
    from PIL import Image
    im = Image.open(path)
    if im.mode != "P":
        raise RfError(f"{path}: must be an indexed PNG (pixel value = CGRAM index), not mode {im.mode}")
    if im.size != (W, H):
        raise RfError(f"{path}: must be {W}x{H}, is {im.size[0]}x{im.size[1]}")
    px = im.load()
    return [[px[x, y] for x in range(W)] for y in range(H)]


def cell(img: list[list[int]], cx: int, cy: int) -> list[list[int]]:
    return [img[cy * 8 + y][cx * 8:cx * 8 + 8] for y in range(8)]


def flips(t: tuple) -> list[tuple[tuple, int]]:
    """(tile, flip bits) for the tile as drawn, H, V and HV flipped: bits are map bits 14 (H) and 15 (V)."""
    rows = [t[i * 8:i * 8 + 8] for i in range(8)]
    h = tuple(v for r in rows for v in reversed(r))
    v = tuple(x for r in reversed(rows) for x in r)
    hv = tuple(reversed(t))
    return [(t, 0), (h, 0x4000), (v, 0x8000), (hv, 0xC000)]


class Pool:
    """Unique 8x8 tiles; a tile matches a stored one as is or flipped. Tile 0 is the blank tile."""

    def __init__(self) -> None:
        self.tiles: list[tuple] = [tuple([0] * 64)]
        self.index: dict[tuple, tuple[int, int]] = {self.tiles[0]: (0, 0)}

    def add(self, t: tuple) -> tuple[int, int]:
        for f, bits in flips(t):
            if f in self.index:
                n, _ = self.index[f]
                return n, bits
        n = len(self.tiles)
        self.tiles.append(t)
        self.index[t] = (n, 0)
        return n, 0


def layer(img, pal_grid, bpp: int, pool: Pool, prio: int, where: str) -> bytes:
    """One layer -> 32x32 map words; adds its tiles to `pool`. Checks every cell's palette."""
    shift, mask = (4, 15) if bpp == 4 else (2, 3)
    if len(pal_grid) != ROWS or any(len(r) != COLS for r in pal_grid):
        raise RfError(f"{where}: tilepal grid must be {ROWS} rows x {COLS} cells")
    words = [0] * (32 * 32)
    for cy in range(ROWS):
        for cx in range(COLS):
            c = cell(img, cx, cy)
            here = f"{where} cell ({cx},{cy}) at pixel ({cx * 8},{cy * 8})"
            if bpp == 4 and any(v == NMI_COLOUR for r in c for v in r):
                raise RfError(f"{here}: uses CGRAM ${NMI_COLOUR:02X}, which SMW rewrites every NMI (FlashingColors)")
            used = sorted({v >> shift for r in c for v in r if v & mask})
            if len(used) > 1:
                raise RfError(f"{here}: uses palette rows {used}; an 8x8 tile has one row")
            pal = int(pal_grid[cy][cx])
            if used and used[0] != pal:
                raise RfError(f"{here}: pixels use palette {used[0]}, tilepal.json says {pal}")
            n, bits = pool.add(tuple(v & mask for r in c for v in r))
            words[cy * 32 + cx] = bits | (prio << 13) | ((pal & 7) << 10) | n
    return b"".join(w.to_bytes(2, "little") for w in words)


def cgram(pals: dict, where: str) -> bytes:
    words: dict[int, int] = {0: int(pals.get("backdrop", {}).get("bgr15", 0))}
    for group in ("bg", "bg3"):
        for name, p in pals.get(group, {}).items():
            base = int(p["cgram_base"])
            for c in p.get("colors", []):
                i, w = base + int(c["index"]), int(c["bgr15"])
                if i == NMI_COLOUR:
                    raise RfError(f"{where} [{group}.{name}]: CGRAM ${i:02X} is rewritten every NMI; leave it out")
                if not 0 < i < CGRAM_WORDS or w > 0x7FFF:
                    raise RfError(f"{where} [{group}.{name}]: index {i} / colour {w:#x} out of range")
                if words.get(i, w) != w:
                    raise RfError(f"{where} [{group}.{name}]: CGRAM {i} is {words[i]:#06x} elsewhere, {w:#06x} here")
                words[i] = w
    return b"".join(words.get(i, 0).to_bytes(2, "little") for i in range(CGRAM_WORDS))


def cycles(pals: dict) -> dict[str, dict]:
    return {k: v for k, v in pals.items() if isinstance(v, dict) and "cgram_indices" in v and "frames" in v}


def build_screen(h: Hack, cfg: dict) -> list[Path]:
    name = cfg["name"]
    src, out = h.dir / "gfx" / name, h.build_dir / "gfx" / name
    where = f"gfx/{name}"
    tilepal = json.loads((src / "tilepal.json").read_text())
    pals = tomllib.loads((src / "palettes.toml").read_text())
    files: dict[str, bytes] = {}
    pool, pool3 = Pool(), Pool()
    for n in ("bg1", "bg2"):
        if (src / f"{n}.png").exists():
            files[f"{n}_map.bin"] = layer(load_png(src / f"{n}.png"), tilepal[f"{n}_row"], 4, pool, 0, f"{where}/{n}.png")
    if (src / "bg3.png").exists():
        files["bg3_map.bin"] = layer(load_png(src / "bg3.png"), tilepal["bg3_pal"], 2, pool3, 1, f"{where}/bg3.png")
    if len(pool.tiles) > MAX_BG:
        raise RfError(f"{where}: {len(pool.tiles)} unique BG1+BG2 tiles, the VRAM map holds {MAX_BG}")
    if len(pool3.tiles) > MAX_BG3:
        raise RfError(f"{where}: {len(pool3.tiles)} unique BG3 tiles, the VRAM map holds {MAX_BG3}")
    grid = lambda t: [list(t[i * 8:i * 8 + 8]) for i in range(8)]
    files["bg_tiles.bin"] = b"".join(snes.encode_tile(grid(t), 4) for t in pool.tiles)
    files["bg3_tiles.bin"] = b"".join(snes.encode_tile(grid(t), 2) for t in pool3.tiles)
    files["cgram.bin"] = cgram(pals, f"{where}/palettes.toml")
    defs = [f"; generated by ./rf art bg from {where}/ (core/rf/art/bg.py); do not edit",
            f"!{name}_bg_tiles = {len(pool.tiles)}",
            f"!{name}_bg3_tiles = {len(pool3.tiles)}"]
    for cname, cyc in cycles(pals).items():
        idx = [int(i) for i in cyc["cgram_indices"]]
        if any(len(f) != len(idx) for f in cyc["frames"]):
            raise RfError(f"{where}/palettes.toml [{cname}]: every frame needs {len(idx)} colours")
        if NMI_COLOUR in idx or idx != list(range(idx[0], idx[0] + len(idx))):
            raise RfError(f"{where}/palettes.toml [{cname}]: cgram_indices must be consecutive and avoid ${NMI_COLOUR:02X}")
        files[f"{cname}.bin"] = b"".join(int(w).to_bytes(2, "little") for f in cyc["frames"] for w in f)
        defs += [f"!{name}_{cname}_cgram = ${idx[0]:02X}", f"!{name}_{cname}_colours = {len(idx)}",
                 f"!{name}_{cname}_frames = {len(cyc['frames'])}"]
    defs += [f"!{name}_{f.removesuffix('.bin')}_bytes = {len(d)}" for f, d in files.items()]
    out.mkdir(parents=True, exist_ok=True)
    paths = []
    for f, d in files.items():
        (out / f).write_bytes(d)
        paths.append(out / f)
    (out / f"{name}_bg.asm").write_text("\n".join(defs) + "\n")
    return paths + [out / f"{name}_bg.asm"]


def build(h: Hack) -> list[Path]:
    return [p for cfg in config(h) for p in build_screen(h, cfg)]
