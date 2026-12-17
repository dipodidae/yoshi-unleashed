"""`./rf art exgfx <hack>`: pack sprites into sprite-GFX sheets the game can load as one block.

gfx/exgfx.toml:
    [[sheet]]
    name = "screw"                 # asm define prefix
    file = "screw_sp4"             # build/gfx/<file>.bin (tiles), .pal (palette row), .asm (tile defines)
    palette = "screw"              # gfx/palettes/<palette>.toml, one 16-colour row
    tile_base = 0x180              # OBJ tile number the sheet's tile 0 lands on (here: SMW slot SP4)
    sprites = ["screw_coil", "screw_ring", "charge_pip"]
    quadrant = ["screw_ring"]      # store only the top-left quarter (the sprite is H/V flip-symmetric)

Layout (the hardware's): a sheet is 16 tiles wide, tile n at column n & 15, row n >> 4, and a 16x16 OBJ uses
tiles n, n+1, n+16, n+17 (MesenCE Core/SNES/SnesPpu.cpp:751-756: column wraps inside 16, row = tile >> 4).
SMW uploads a sprite GFX slot as 128 tiles back to back (SMWDisX bank_00.asm:5354-5358 UploadSpriteGFX,
slot VRAM words $6000/$6800/$7000/$7800 = OBJ tiles $000/$080/$100/$180), so sheet tile t is OBJ tile
tile_base + t. Frames are placed first-fit in row-major order, each as one block of w/8 x h/8 tiles, so a
16x16 frame is always addressable by its top-left tile. Tile bytes: SNES 4bpp planar (snes.encode_tile).

The .asm file has one define per frame, the low 8 bits of its OBJ tile (OAM byte 2), plus the page bit
(OAM byte 3 bit 0) and the size: `!gfx_<sprite>_<frame> = $xx`, `!gfx_<name>_page`, `!gfx_<name>_bytes`.

Sheets that share OBJ page 1 with vanilla sprites (screwloose World 1, spikes/world1-obj.md) add:
    rows = 16                      # up to 16 rows (256 tiles) when tile_base is 0x100: both slots SP3 + SP4
    reserved = ["0x182-0x189", 0x1CE]   # OBJ tiles the sheet must not use (vanilla sprites draw them)
    slots = { ring = 4 }           # 16x16 cells left blank for frames streamed in at run time; or blocks of
                                   # [w, h] cells, e.g. ring = [[2, 1], [2, 1]]: two 32x16 blocks (fewer DMAs)
    prefix = "fx"                  # defines `!fx_<sprite>_<frame>` (default "gfx"): two sheets of one sprite
Slot defines: `!<prefix>_<name>_slot_<slot>_<i> = $xx`. `<file>.runs.asm` lists the sheet's tiles as upload runs,
`dw <VRAM word>, <byte offset in the .bin>, <bytes>` per run of tiles in one row (slots and reserved tiles are never
in a run), so a level can upload the sheet without touching a reserved tile; `!<prefix>_<name>_runs` = the count.
"""
from __future__ import annotations

import tomllib
from pathlib import Path

from ..errors import RfError
from ..hack import Hack
from . import pipeline, snes

COLS, MAX_ROWS = 16, 8                       # 128 tiles: one SMW sprite GFX slot


def config(h: Hack) -> list[dict]:
    f = h.dir / "gfx" / "exgfx.toml"
    return tomllib.loads(f.read_text()).get("sheet", []) if f.exists() else []


def quadrant(grid: list[list[int]], where: str) -> list[list[int]]:
    h, w = len(grid), len(grid[0])
    for y in range(h):
        for x in range(w):
            if grid[y][x] != grid[y][w - 1 - x] or grid[y][x] != grid[h - 1 - y][x]:
                raise RfError(f"{where}: not H/V flip-symmetric at ({x},{y}); drop it from `quadrant`")
    return [row[:w // 2] for row in grid[:h // 2]]


def place(used: set[int], tw: int, th: int, where: str, rows: int = MAX_ROWS) -> int:
    for t in range(COLS * rows):
        c, r = t % COLS, t // COLS
        cells = {(r + dy) * COLS + c + dx for dy in range(th) for dx in range(tw)}
        if c + tw <= COLS and r + th <= rows and not cells & used:
            used |= cells
            return t
    raise RfError(f"{where}: does not fit in a {COLS}x{rows}-tile sheet (minus its reserved tiles)")


def tile_set(items, where: str) -> set[int]:
    """[0x1CE, "0x182-0x189", ...] -> OBJ tile numbers."""
    out = set()
    for it in items:
        if isinstance(it, int):
            out.add(it)
        else:
            a, _, b = str(it).partition("-")
            try:
                lo, hi = int(a, 0), int(b or a, 0)
            except ValueError:
                raise RfError(f"{where}: reserved entry {it!r}: a tile number or 'first-last'") from None
            out |= set(range(lo, hi + 1))
    return out


def runs(tiles: set[int], base: int) -> list[tuple[int, int, int]]:
    """Sheet tiles -> (VRAM word, byte offset, bytes) per run of consecutive tiles within one sheet row."""
    out, t = [], None
    for n in sorted(tiles):
        if t is not None and n == t[1] + 1 and n % COLS != 0:
            t[1] = n
        else:
            if t is not None:
                out.append(t)
            t = [n, n]
    if t is not None:
        out.append(t)
    return [(0x6000 + (base + a) * 16, a * 32, (b - a + 1) * 32) for a, b in out]


def build_sheet(h: Hack, cfg: dict) -> list[Path]:
    name, out = cfg["name"], h.build_dir / "gfx"
    ss, errors = pipeline.sprites(h, cfg["sprites"])
    missing = set(cfg["sprites"]) - {s.name for s in ss}
    if errors or missing:
        raise RfError("exgfx: " + "; ".join(errors + [f"no gfx/sprites/{m}.toml" for m in sorted(missing)]))
    order = {n: i for i, n in enumerate(cfg["sprites"])}
    tiles: dict[int, bytes] = {}
    base, rows, prefix = int(cfg["tile_base"]), int(cfg.get("rows", MAX_ROWS)), cfg.get("prefix", "gfx")
    if not 1 <= rows <= 16 or (rows > MAX_ROWS and base + rows * COLS > 0x200):
        raise RfError(f"exgfx sheet {name}: rows {rows} from tile_base ${base:03X} leaves OBJ $000-$1FF")
    reserved = {t - base for t in tile_set(cfg.get("reserved", []), f"exgfx sheet {name}")}
    used: set[int] = set(reserved)
    defines = []
    for slot, n in cfg.get("slots", {}).items():            # streamed cells first, left blank
        blocks = n if isinstance(n, list) else [[1, 1]] * int(n)
        for i, (w, hh) in enumerate(blocks):
            at = place(used, 2 * int(w), 2 * int(hh), f"{name} slot {slot}", rows)
            defines.append(f"!{prefix}_{name}_slot_{slot}_{i} = ${(base + at) & 0xFF:02X}    ; sheet tile ${at:02X}, "
                           f"{16 * int(w)}x{16 * int(hh)}, streamed")
    for s in sorted(ss, key=lambda s: order[s.name]):
        if s.palette.name != cfg["palette"]:
            raise RfError(f"exgfx sheet {name}: {s.name} uses palette {s.palette.name}, the sheet {cfg['palette']}")
        bpp, _ = pipeline.sprite_rules(h, s.name)
        if bpp != 4:
            raise RfError(f"exgfx sheet {name}: {s.name} is {bpp}bpp; SMW sprite slots are 4bpp")
        for fr, grid in s.frames.items():
            where = f"{s.name}.{fr}"
            if s.name in cfg.get("quadrant", []):
                grid = quadrant(grid, where)
            tw, th = len(grid[0]) // 8, len(grid) // 8
            at = place(used, tw, th, where, rows)
            for i, t in enumerate(snes.split_tiles(grid)):
                tiles[at + (i // tw) * COLS + i % tw] = snes.encode_tile(t, 4)
            obj = base + at
            defines.append(f"!{prefix}_{s.name}_{fr} = ${obj & 0xFF:02X}    ; sheet tile ${at:02X}, {tw * 8}x{th * 8}")
    nrows = max(tiles) // COLS + 1
    data = b"".join(tiles.get(t, bytes(32)) for t in range(nrows * COLS))
    pal = ss[0].palette
    out.mkdir(parents=True, exist_ok=True)
    paths = [out / f"{cfg['file']}.bin", out / f"{cfg['file']}.pal", out / f"{cfg['file']}.asm"]
    paths[0].write_bytes(data)
    paths[1].write_bytes(snes.palette_bytes(pal))
    rr = runs(set(tiles), base)
    paths[2].write_text(
        f"; generated by ./rf art exgfx from gfx/exgfx.toml (sheet {name}); do not edit\n"
        f"!{prefix}_{name}_tile_base = ${base:03X}    ; OBJ tile of sheet tile 0\n"
        f"!{prefix}_{name}_page = {(base >> 8) & 1}\n"
        f"!{prefix}_{name}_bytes = {len(data)}    ; {nrows} row(s) of {COLS} tiles\n"
        f"!{prefix}_{name}_runs = {len(rr)}    ; upload runs in {cfg['file']}.runs.asm\n" + "\n".join(defines) + "\n")
    paths.append(out / f"{cfg['file']}.runs.asm")
    paths[3].write_text(f"; generated by ./rf art exgfx (sheet {name}): VRAM word, byte offset in {cfg['file']}.bin, "
                        f"bytes\n" + "".join(f"    dw ${v:04X},${o:04X},${n:04X}\n" for v, o, n in rr))
    return paths


def build(h: Hack) -> list[Path]:
    return [p for cfg in config(h) for p in build_sheet(h, cfg)]
