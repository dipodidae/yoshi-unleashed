"""Level Lab render, the image half: tile grid, collision groups, stitching, overlays, diff (no ROM, no emulator;
tests: core/tests/test_levelrender.py). The emulator half and `./rf level render` are in render_run.py.
"""
from __future__ import annotations

import sys
from dataclasses import dataclass, field
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

from . import sprites

PACK = Path(__file__).resolve().parents[1]
ROOT = PACK.parents[1]
VIEW_W, VIEW_H = 256, 224
MAP16_LO, MAP16_HI = 0x40C800, 0x41C800      # RAM.md `map16_lo` / `map16_hi` (SA-1 bus addresses)
ACTS_PTR = 0x06F624                          # operand of LM's `LDA.l <acts-like table>,X : CMP #$0200` (base ROM
                                             # bytes at $06F623); GPS writes the same pointer (gps144/main.asm:36-37)

# ---------------------------------------------------------------------------------------------- collision

# (name, RGBA) in legend order. Groups follow the vanilla interaction code for acts-like numbers 000-1FF:
CATEGORIES = {
    "solid": (230, 40, 40, 110),       # 111-16D solid on all sides (SMWDisX bank_00.asm:12076-12079, :12145-12149);
                                       # also 1D8-1FF, page-1 tiles the slope code skips (:12228-12231), used as the
                                       # fill under slopes and ledges (seen in level 0EA's tile buffer)
    "top-solid": (255, 150, 0, 120),   # 100-110 handled apart from solid blocks (bank_00.asm:12076-12077)
    "slope": (230, 60, 230, 110),      # 16E-1D7 slopes (bank_00.asm:12078-12082, :12228-12231)
    "hurt": (255, 255, 0, 150),        # 12F always; 159-15B in tilesets 1/5/D; 15C, 166-169 in tileset 1 (bank_00.asm:12777-12814)
    "liquid": (30, 110, 255, 110),     # 000-005 water/lava (bank_00.asm:13041 "Liquid? (0-5)")
    "climb": (30, 200, 60, 110),       # 006 vine, 007-01C nets (bank_00.asm:13065-13071)
    "door": (140, 60, 255, 130),       # 01F small, 020, 027/028 P-switch doors, 09C castle door in tileset 1 (bank_00.asm:12101-12115)
    "coin": (0, 230, 230, 130),        # 02A-02E coins (bank_00.asm:13082-13085)
    "item": (255, 255, 255, 110),      # 038 midway tape (:13047), 06E moon (:13087), 06F-072 1-up points (:13010-13014)
}


def category(act: int, tileset: int) -> str | None:
    """Collision group of a vanilla acts-like number (000-1FF), or None for air and decoration."""
    if act >= 0x200:
        return "solid"
    if act >= 0x100:
        lo = act & 0xFF
        if lo == 0x2F or (0x59 <= lo <= 0x5B and tileset in (1, 5, 0x0D)) or \
                ((lo == 0x5C or 0x66 <= lo <= 0x69) and tileset == 1):
            return "hurt"
        if lo <= 0x10:
            return "top-solid"
        if lo < 0x6E or lo >= 0xD8:
            return "solid"
        return "slope"
    if act <= 0x05:
        return "liquid"
    if act <= 0x1C:
        return "climb"
    if act in (0x1F, 0x20, 0x27, 0x28) or (act == 0x9C and tileset == 1):
        return "door"
    if 0x2A <= act <= 0x2E:
        return "coin"
    if act in (0x38, 0x6E) or 0x6F <= act <= 0x72:
        return "item"
    return None


def acts_table(rom: bytes) -> list[int] | None:
    """Lunar Magic's acts-like table (0x4000 x 16-bit, tile 0000-3FFF) from a headerless SA-1 ROM, or None."""
    sys.path.insert(0, str(ROOT / "core"))
    from rf.addr import sa1rom_to_pc
    try:
        p = sa1rom_to_pc(ACTS_PTR)
        q = sa1rom_to_pc(rom[p] | rom[p + 1] << 8 | rom[p + 2] << 16)
    except ValueError:
        return None
    t = rom[q:q + 0x8000]
    return [t[2 * i] | t[2 * i + 1] << 8 for i in range(len(t) // 2)] if len(t) == 0x8000 else None


def resolve_act(tile: int, table: list[int] | None) -> int:
    """Follow acts-like links until a vanilla number (< 0x200), as LM's `CMP #$0200 : BCS` loop does.
    Without a table (no LM ROM) tiles act as themselves."""
    a = tile
    for _ in range(16):
        if a < 0x200 or table is None or a >= len(table):
            return a
        a = table[a]
    return a


# ---------------------------------------------------------------------------------------------- tile grid

@dataclass
class Capture:
    """What render.lua wrote: shots, level size, tile buffer."""
    dir: Path
    info: dict
    shots: list[tuple[int, int, int]]          # (index, camera x, camera y)
    lo: bytes = b""
    hi: bytes = b""
    screens_lo: list[int] = field(default_factory=list)
    entrances: list[tuple[int, int, int, int]] = field(default_factory=list)   # (id, level, x, y), measured

    @property
    def width(self) -> int:
        return self.info["width"]

    @property
    def height(self) -> int:
        return self.info["height"]

    @property
    def vertical(self) -> bool:
        return bool(self.info["vertical"])

    @classmethod
    def load(cls, d: Path) -> "Capture":
        info = {}
        for line in (d / "info.txt").read_text().splitlines():
            if line.strip():
                k, v = line.split(None, 1)
                info[k] = float(v) if "." in v else int(v)
        shots = [tuple(int(x) for x in ln.split()) for ln in (d / "shots.txt").read_text().splitlines() if ln.strip()]
        sp = (d / "screens.bin").read_bytes()
        lo_ptrs = [sp[i] | sp[i + 1] << 8 | sp[i + 2] << 16 for i in range(0, 96, 3)]
        ents = []
        f = d / "entrances.txt"
        for ln in (f.read_text().splitlines() if f.exists() else []):
            if ln.strip():
                i, lvl, x, y = ln.split()
                ents.append((int(i, 16), int(lvl), int(x), int(y)))
        return cls(d, info, shots, (d / "map16_lo.bin").read_bytes(), (d / "map16_hi.bin").read_bytes(), lo_ptrs, ents)

    def tile_index(self, x: int, y: int) -> int | None:
        """Offset into the tile buffer of 16x16 tile (x, y), or None outside the level."""
        if x < 0 or y < 0 or x * 16 >= self.width or y * 16 >= self.height:
            return None
        if self.vertical:   # vanilla: $200 per screen row, left half then right half (bank_00.asm:13338-13362)
            return (y // 16) * 0x200 + (x // 16) * 0x100 + (y % 16) * 16 + (x % 16)
        # horizontal: Lunar Magic's per-screen pointers, screen = 16 columns x level_height/16 rows (lm.c:450-457)
        return self.screens_lo[x // 16] - MAP16_LO + y * 16 + (x % 16)

    def tile(self, x: int, y: int) -> int:
        i = self.tile_index(x, y)
        if i is None or i >= len(self.lo):
            return 0x25
        return self.hi[i] << 8 | self.lo[i]

    def grid(self) -> list[list[int]]:
        return [[self.tile(x, y) for x in range(self.width // 16)] for y in range(self.height // 16)]


# ---------------------------------------------------------------------------------------------- images

def stitch(shots: list[tuple[Image.Image, int, int]], width: int, height: int) -> Image.Image:
    """Paste each 256x224 view at its camera position; later shots win where they overlap."""
    out = Image.new("RGB", (width, height), (0, 0, 0))
    for img, x, y in shots:
        out.paste(img.convert("RGB"), (x, y))
    return out


def font() -> ImageFont.ImageFont:
    return ImageFont.load_default()


def draw_collision(img: Image.Image, grid: list[list[int]], table: list[int] | None, tileset: int) -> dict:
    """Tint every 16x16 tile by its collision group; returns {group: tile count}."""
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    counts: dict[str, int] = {}
    for y, row in enumerate(grid):
        for x, t in enumerate(row):
            c = category(resolve_act(t, table), tileset)
            if c:
                counts[c] = counts.get(c, 0) + 1
                d.rectangle([x * 16, y * 16, x * 16 + 15, y * 16 + 15], fill=CATEGORIES[c])
    img.alpha_composite(layer) if img.mode == "RGBA" else img.paste(Image.alpha_composite(img.convert("RGBA"), layer))
    return counts


def label(d: ImageDraw.ImageDraw, xy: tuple[int, int], text: str, fg=(255, 255, 255), bg=(0, 0, 0)) -> None:
    x, y = xy
    l, t, r, b = d.textbbox((x, y), text, font=font())
    d.rectangle([l - 1, t - 1, r + 1, b + 1], fill=bg)
    d.text((x, y), text, fill=fg, font=font())


def sprite_boxes(level: dict, vertical: bool) -> list[tuple[int, int, str]]:
    """(x px, y px, name) per sprite in the YAML; YAML x/y are already absolute tiles (LEVELLAB.md)."""
    out = []
    for s in (level.get("sprites") or {}).get("list") or []:
        if "spr" in s:
            out.append((s["x"] * 16, s["y"] * 16, sprites.kind(s)))
    return out


def screen_exits(level: dict) -> list[tuple[int, str]]:
    """(screen, text) for each screen exit object in layer 1."""
    out = []
    for o in (level.get("layer1") or {}).get("objects") or []:
        if "exit" in o:
            kind = "sec " if o.get("secondary") else ""
            out.append((o["exit"], f"exit {kind}{o['dest']:03X}"))
    return out


def secondary_entrances(cap: "Capture", level: dict | None) -> list[tuple[int, int, str]]:
    """(x px, y px, label) per secondary entrance render.lua entered and found in this level (entrances.txt)."""
    out = []
    for id_, lvl, x, y in cap.entrances:
        if lvl == cap.info.get("level"):
            out.append((x, y, f"entrance {id_:03X}"))
    return out


def draw_overlays(img: Image.Image, cap: Capture, level: dict | None, layers: set[str], table, tileset: int) -> dict:
    img = img if img.mode == "RGBA" else img.convert("RGBA")
    stats: dict = {}
    if "collision" in layers:
        stats["collision"] = draw_collision(img, cap.grid(), table, tileset)
    d = ImageDraw.Draw(img)
    if level and "sprites" in layers:
        boxes = sprite_boxes(level, cap.vertical)
        for x, y, name in boxes:
            d.rectangle([x, y, x + 15, y + 15], outline=(255, 0, 255), width=2)
            label(d, (x, y - 11), name, fg=(255, 200, 255))
        stats["sprites"] = len(boxes)
    if "entrances" in layers:
        ex, ey = cap.info.get("entrance_x"), cap.info.get("entrance_y")
        marks = [(ex, ey, "entrance (main)")] if ex is not None else []
        marks += secondary_entrances(cap, level)
        for x, y, text in marks:     # player position = top-left of a 16x32 Mario
            d.rectangle([x, y, x + 15, y + 31], outline=(0, 255, 0), width=2)
            label(d, (x, y + 33), text, fg=(160, 255, 160))
        if level:
            for scr, text in screen_exits(level):
                x, y = (0, scr * 256) if cap.vertical else (scr * 256, 0)
                d.line([x, y, x + (255 if cap.vertical else 0), y + (0 if cap.vertical else img.height)],
                       fill=(0, 255, 0, 160), width=1)
                label(d, (x + 2, y + 2), text, fg=(160, 255, 160))
        stats["entrances"] = len(marks)
    return {"image": img, **stats}


def legend(img: Image.Image, counts: dict | None) -> Image.Image:
    """Add a legend strip under the level."""
    strip = Image.new("RGBA", (max(img.width, 600), 18), (20, 20, 20, 255))
    d = ImageDraw.Draw(strip)
    x = 4
    for name, rgba in CATEGORIES.items():
        d.rectangle([x, 4, x + 10, 14], fill=rgba[:3] + (255,))
        text = f"{name} {counts.get(name, 0)}" if counts is not None else name
        d.text((x + 14, 4), text, fill=(255, 255, 255), font=font())
        x += 20 + int(d.textlength(text, font=font()))
    out = Image.new("RGBA", (max(img.width, strip.width), img.height + strip.height), (20, 20, 20, 255))
    out.paste(img, (0, 0))
    out.paste(strip, (0, img.height))
    return out


def diff_image(old: Image.Image, new: Image.Image, old_grid: list[list[int]], new_grid: list[list[int]],
               old_sprites: list, new_sprites: list) -> tuple[Image.Image, dict]:
    """Old on top, new below; changed Map16 tiles outlined in red on both, added/removed sprites in yellow."""
    w, h = max(old.width, new.width), max(old.height, new.height)
    a, b = old.convert("RGBA"), new.convert("RGBA")
    da, db = ImageDraw.Draw(a), ImageDraw.Draw(b)
    changed = 0
    for y in range(h // 16):
        for x in range(w // 16):
            ta = old_grid[y][x] if y < len(old_grid) and x < len(old_grid[y]) else None
            tb = new_grid[y][x] if y < len(new_grid) and x < len(new_grid[y]) else None
            if ta != tb:
                changed += 1
                for d in (da, db):
                    d.rectangle([x * 16, y * 16, x * 16 + 15, y * 16 + 15], outline=(255, 0, 0), width=2)
    so, sn = set(old_sprites), set(new_sprites)
    for (x, y, name) in so - sn:
        da.rectangle([x - 2, y - 2, x + 17, y + 17], outline=(255, 255, 0), width=2)
        label(da, (x, y + 18), "- " + name, fg=(255, 255, 0))
    for (x, y, name) in sn - so:
        db.rectangle([x - 2, y - 2, x + 17, y + 17], outline=(255, 255, 0), width=2)
        label(db, (x, y + 18), "+ " + name, fg=(255, 255, 0))
    out = Image.new("RGBA", (w, 2 * h + 14), (40, 0, 0, 255))
    out.paste(a, (0, 0))
    out.paste(b, (0, h + 14))
    d = ImageDraw.Draw(out)
    stats = {"tiles_changed": changed, "sprites_removed": len(so - sn), "sprites_added": len(sn - so)}
    d.text((4, h + 2), f"above: old, below: new | {changed} tiles changed, -{stats['sprites_removed']} "
                       f"+{stats['sprites_added']} sprites", fill=(255, 255, 255), font=font())
    return out, stats
