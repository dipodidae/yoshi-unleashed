"""Sprite DSL: sprites are TOML files with text grids of palette chars.

    palette = "hero"              # gfx/palettes/hero.toml
    outline = true                # add a 1 px outline around the silhouette, per-colour (palette [outline])
    [frames.idle]
    grid = '''
    ....ssss....
    '''

Every frame is one grid; '.' is transparent. Deterministic and diffable, so frames stay consistent.
"""
from __future__ import annotations

import tomllib
from dataclasses import dataclass, field
from pathlib import Path

from .palette import Palette


class DslError(ValueError):
    pass


Grid = list[list[int]]


@dataclass
class Sprite:
    name: str
    palette: Palette
    frames: dict[str, Grid] = field(default_factory=dict)

    @property
    def size(self) -> tuple[int, int]:
        g = next(iter(self.frames.values()))
        return len(g[0]), len(g)


def parse_grid(text: str, palette: Palette, where: str = "") -> Grid:
    rows = [ln.strip() for ln in text.strip("\n").splitlines() if ln.strip()]
    grid = []
    for y, row in enumerate(rows):
        out = []
        for x, ch in enumerate(row):
            try:
                out.append(palette.index(ch))
            except KeyError:
                raise DslError(f"{where} row {y} col {x}: unknown palette char '{ch}' (palette {palette.name})") from None
        grid.append(out)
    if not grid:
        raise DslError(f"{where}: empty grid")
    if len({len(r) for r in grid}) != 1:
        raise DslError(f"{where}: rows have different widths {sorted({len(r) for r in grid})}")
    return grid


def auto_outline(grid: Grid, palette: Palette) -> Grid:
    """Transparent pixels 4-adjacent to the silhouette get the outline colour of their neighbour's fill
    (first neighbour in up, left, right, down order). Selective, hue-tinted outlines instead of flat black."""
    h, w = len(grid), len(grid[0])
    out = [row[:] for row in grid]
    for y in range(h):
        for x in range(w):
            if grid[y][x]:
                continue
            for dx, dy in ((0, -1), (-1, 0), (1, 0), (0, 1)):
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h and grid[ny][nx]:
                    o = palette.outline_index(grid[ny][nx])
                    if o is not None:
                        out[y][x] = o
                        break
    return out


def parse_sprite(text: str, palette: Palette, name: str = "sprite") -> Sprite:
    try:
        t = tomllib.loads(text)
    except tomllib.TOMLDecodeError as ex:
        raise DslError(f"{name}: {ex}") from None
    frames = t.get("frames") or {}
    if not frames:
        raise DslError(f"{name}: no [frames.<name>] tables")
    s = Sprite(name, palette)
    for fname, f in frames.items():
        g = parse_grid(f["grid"], palette, f"{name}/{fname}")
        if t.get("outline"):
            g = auto_outline(g, palette)
        s.frames[fname] = g
    return s


def load_sprite(path: Path, palettes_dir: Path) -> Sprite:
    text = Path(path).read_text()
    pal_name = tomllib.loads(text).get("palette")
    if not pal_name:
        raise DslError(f"{path}: missing `palette = \"...\"`")
    return parse_sprite(text, Palette.load(palettes_dir / f"{pal_name}.toml"), Path(path).stem)
