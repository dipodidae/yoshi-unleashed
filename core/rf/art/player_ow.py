"""The player on the overworld map (SMW pack): `gfx/player.toml` `[overworld]` -> build/gfx/player/ow_*.bin.

How SMW draws the map player (SMWDisX bank_04.asm; addresses SMW_U.sym):
  - CODE_04894F (:935-1019) draws 4 8x8 OBJ tiles (TL, TR, BL, BR) per player from OWPlayerTiles ($0487CB,
    :883-931): 12 animations (`OWPlayerAnimation` $1F13, even values $00-$16) x 4 frames (TrueFrame & $18) x 4
    entries (tile, yxppccct). Attribute $24: sprite palette 2; player 2 adds $0200 = palette 3 (:990-993).
    $00 up, $02 down (:1898-1901 "facing down"), $04 left, $06 right (+2 when the speed is positive, :2535-2549),
    +$08 in water (bottom row = ripple tiles $38/$39), $10/$12 entering a level (:1788-1798), $14/$16 climbing.
    The star warp spins through anims 2, 6, 0, 4 frame 0 (OWWarpIndex, :932); out of lives freezes frame 0.
  - On Yoshi (SavedPlayerYoshi != 0) CODE_048CE6 (:1124-1196) draws 8 tiles from DATA_0489DE ($0489DE): 12 anims
    x 2 frames, offsets DATA_048B5E/DATA_048C1E. Entries in palette 1 are Yoshi (recoloured by DATA_048CDE); the
    rider's are palette 2 like on foot. Rider-only tiles: $64-$67, $74-$77; the rest is shared with walking.
  - The tiles are OBJ $00-$7F = sprite slot SP1, which GM0C fills with GFX10 (SpriteTileset $11 = 10/0F/1C/1D,
    bank_04.asm:5646-5648, bank_00.asm:5249 SPRITEGFXLIST, upload :4334). GFX10 is 3bpp (UploadGFXFile leaves
    plane 4 empty except in GFX01/17, :5401-5470), so no overworld sprite draws colours 8-15: the hero's map
    figure uses palette 2 colours 8-15 = CGRAM $A8-$AF ($B8-$BF for player 2). Colours 1-7 stay vanilla: red and
    green Yoshi use palettes 2 and 3 (DATA_048CDE).
  - Other users of these tiles: the two-player lives exchange draws $0A as a 16x16 (= down0) in palettes 2/3
    (CODE_04F56C, :7636-7650). The figure in the map border is the level player (DrawMarioAndYoshi, :603-622),
    whose MarioGFXDMA writes only OBJ $00-$05/$10-$15/$7F there (PlayerGfxTileCount 6, bank_00.asm:4551-4610). No overworld sprite, event tile or smoke uses them (bank_04.asm:6834, :6962,
    :7357, :8318 callers; DATA_04EBE1, DATA_04F9A8, DATA_04FA3A; event tiles are in the second table, ORA #$11).

Slots: `ow.<anim><f>` (16x16, every distinct frame), `ow.ripple0/1` (16x8, the water ripple), `ow.yoshi_<anim><f>`
(16x16, the rider's 4 tiles). Frames share tiles, often mirrored (right = left flipped); mapping one frame fixes
them in every frame that shows them, and two mappings that disagree fail the build. `draw` = the frames that own a
tile no earlier frame has: map those and every other frame follows.

Unmapped tiles keep vanilla's (the game writes only mapped tiles), unless the test flag is set: then every slot
shows a numbered block (its first tile in hex). Nothing of vanilla's pixels is read here, only the tables.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

from ..errors import RfError
from . import pipeline, snes
from .palette import Palette

T_TILES, T_YOSHI, T_YX, T_YY = 0x0487CB, 0x0489DE, 0x048B5E, 0x048C1E
ANIMS = ["up", "down", "left", "right", "swim_up", "swim_down", "swim_left", "swim_right", "enter", "enter_swim",
         "climb", "climb_b"]                         # OWPlayerAnimation $00, $02, ... $16
FIRST_OW = 8                                         # palette 2 colours 8-15 are ours (CGRAM $A8-$AF)
RIPPLE = (0x38, 0x39)


def lorom(a: int) -> int:
    return ((a >> 16) & 0x7F) * 0x8000 + (a & 0x7FFF)


@dataclass
class Slot:
    key: str
    w: int
    h: int
    tiles: list[tuple[int, int, int, bool, bool]]    # (OBJ tile, x, y, x flip, y flip) inside the frame
    shown: list[tuple[str, int, int]] | None = None  # where the game shows it: (where, anim, frame)
    draw: bool = False                               # owns a tile no earlier slot has


def s8(v: int) -> int:
    return v - 256 if v > 127 else v


def slots(rom: bytes) -> dict[str, Slot]:
    r = lambda a, n: rom[lorom(a):lorom(a) + n]
    t, y, yx, yy = r(T_TILES, 384), r(T_YOSHI, 384), r(T_YX, 192), r(T_YY, 192)
    out: dict[str, Slot] = {}
    seen: dict[tuple, str] = {}

    def add(key, w, h, tiles, where):
        sig = tuple(tiles)
        if sig in seen:                              # the same picture under another name: one slot
            out[seen[sig]].shown.append(where)
            return
        seen[sig] = key
        out[key] = Slot(key, w, h, tiles, [where])

    for a, name in enumerate(ANIMS):
        for f in range(4):                           # index = anim * $10 + (TrueFrame & $18), :950-958
            i = a * 32 + f * 8
            e = [(t[i + 2 * k], t[i + 2 * k + 1]) for k in range(4)]
            tiles = [(n, 8 * (k & 1), 8 * (k >> 1), bool(at & 0x40), bool(at & 0x80)) for k, (n, at) in enumerate(e)]
            if name.startswith("swim") and f == 0:   # the ripple on its own, before the swim frames
                for rk, rt in enumerate(RIPPLE):
                    add(f"ow.ripple{rk}", 16, 8, [(rt, 0, 0, False, False), (rt, 8, 0, True, False)],
                        ("ripple", 2 * a, rk))
            add(f"ow.{name}{f}", 16, 16, tiles, ("", 2 * a, f))
    yoshi = {y[i] for i in range(0, 384, 2) if y[i] != 0xFF and (y[i + 1] >> 1) & 7 == 1}
    for a, name in enumerate(ANIMS):
        for f in range(2):                           # index = anim * $10 + (TrueFrame & 8) * 2, :1128-1135
            i = a * 32 + f * 16
            rider = []
            for k in range(8):
                n, at = y[i + 2 * k], y[i + 2 * k + 1]
                j = (i + 2 * k) // 2
                if (n, at) != (0xFF, 0xFF) and (at >> 1) & 7 == 2 and n not in yoshi and n not in RIPPLE:
                    rider.append((n, s8(yx[j]), s8(yy[j]), bool(at & 0x40), bool(at & 0x80)))
            if len(rider) != 4:
                raise RfError(f"overworld Yoshi anim ${2 * a:02X} frame {f}: {len(rider)} rider tiles, expected 4")
            x0, y0 = min(p[1] for p in rider), min(p[2] for p in rider)
            tiles = sorted(((n, x - x0, yy_ - y0, h, v) for n, x, yy_, h, v in rider), key=lambda p: (p[2], p[1]))
            if [(p[1], p[2]) for p in tiles] != [(0, 0), (8, 0), (0, 8), (8, 8)]:
                raise RfError(f"overworld Yoshi anim ${2 * a:02X} frame {f}: rider tiles are not a 16x16 square")
            add(f"ow.yoshi_{name}{f}", 16, 16, tiles, ("Yoshi ", 2 * a, f))
    owned: set[int] = set()
    for s in out.values():
        new = {p[0] for p in s.tiles} - owned
        s.draw = bool(new)
        owned |= new
    return out


# ------------------------------------------------------------------------------------------- test pattern
INK, TEXT = 8, 8
BG = {"ripple": 12, "swim": 12, "enter": 11, "climb": 13, "yoshi": 14}


def unflip(px: list[list[int]], h: bool, v: bool) -> list[list[int]]:
    px = [row[::-1] for row in px] if h else [row[:] for row in px]
    return px[::-1] if v else px


def pattern_tiles(sl: dict[str, Slot]) -> dict[int, list[list[int]]]:
    """A numbered block (first tile, hex) per `draw` slot; each tile stored as the game's unflipped tile."""
    from .player import pattern
    out: dict[int, list[list[int]]] = {}
    for s in sl.values():
        if not s.draw:
            continue
        kind = s.key[3:].split("_")[0].rstrip("0123456789")
        g = pattern(s.w, s.h, f"{s.tiles[0][0]:02X}", BG.get(kind, 10)) if s.w == 16 and s.h == 16 else None
        for n, x, y, h, v in s.tiles:
            if n in out:
                continue
            px = [row[x:x + 8] for row in g[y:y + 8]] if g else pattern(8, 8, f"{n:02X}", BG.get(kind, 10))
            px = [[INK if c == 6 else TEXT if c == 9 else c for c in row] for row in px]
            out[n] = unflip(px, h, v)
    return out


# ------------------------------------------------------------------------------------------- build
def assemble(h, ow: dict, sl: dict[str, Slot]) -> tuple[dict[int, list], dict[int, list], list[str]]:
    """(drawn tiles, test tiles = pattern + drawn, errors)."""
    errors: list[str] = []
    mapped = ow.get("slots", {})
    names = sorted({v.split(".")[0] for v in mapped.values()})
    ss, errs = pipeline.sprites(h, names) if names else ([], [])
    errors += errs
    by_name = {s.name: s for s in ss}
    art: dict[int, list] = {}
    owner: dict[int, str] = {}
    for key, ref in sorted(mapped.items()):
        if key not in sl:
            errors.append(f"player.toml [overworld.slots]: unknown slot {key} (see gfx/PLAYER.md 'Overworld')")
            continue
        spr, _, fr = ref.partition(".")
        if spr not in by_name or fr not in by_name[spr].frames:
            errors.append(f"player.toml [overworld.slots]: {key} -> {ref}: no such sprite frame in gfx/sprites/")
            continue
        s, g = sl[key], by_name[spr].frames[fr]
        if (len(g[0]), len(g)) != (s.w, s.h):
            errors.append(f"{ref}: is {len(g[0])}x{len(g)}, slot {key} needs {s.w}x{s.h}")
            continue
        if any(0 < c < FIRST_OW for row in g for c in row):
            errors.append(f"{ref}: uses colours 1-7; on the map the hero owns only 8-15 (CGRAM $A8-$AF)")
        for n, x, y, hf, vf in s.tiles:
            px = unflip([row[x:x + 8] for row in g[y:y + 8]], hf, vf)
            if n in art and art[n] != px:
                errors.append(f"{key} and {owner[n]} share OBJ tile ${n:02X} but draw it differently "
                              f"(gfx/PLAYER.md 'Overworld': frames share tiles, often mirrored)")
            art.setdefault(n, px)
            owner.setdefault(n, key)
    test = pattern_tiles(sl)
    test.update(art)
    return art, test, errors


def pack(tiles: dict[int, list]) -> bytes:
    """count, tile numbers, then 32 bytes of 4bpp per tile (as sp1.bin)."""
    ts = sorted(tiles)
    return bytes([len(ts)]) + bytes(ts) + b"".join(snes.encode_tile(tiles[t], 4) for t in ts)


def build(h, cfg: dict, rom: bytes) -> tuple[dict[str, bytes], str, list[str]]:
    """{file: bytes}, player.asm lines, errors."""
    ow = cfg.get("overworld", {})
    sl = slots(rom)
    art, test, errors = assemble(h, ow, sl)
    pal = b""
    try:
        p = Palette.load(h.dir / "gfx" / "palettes" / f"{ow['palette']}.toml")
        if len(p.rgb) != 15:
            raise ValueError(f"palette {p.name} needs 15 colours (1-7 reserved placeholders, 8-15 the map hero's)")
        pal = b"".join(w.to_bytes(2, "little") for w in p.words()[FIRST_OW:16])
    except (KeyError, FileNotFoundError, ValueError) as ex:
        errors.append(f"player.toml [overworld] palette: {ex}")
    files = {"ow_pal.bin": pal, "ow_art.bin": pack(art), "ow_test.bin": pack(test)}
    asm = (f"!player_ow_art_count = {len(art)}    ; overworld tiles drawn (gfx/player.toml [overworld.slots])\n"
           f"!player_ow_test_count = {len(test)}   ; every overworld player tile (test flag: numbered blocks)\n")
    return files, asm, errors


def shown(s: Slot) -> str:
    """'anim $02 f0 f2; Yoshi $02 f0 f1' (frame = TrueFrame & $18 / 8; on Yoshi & 8 / 8)."""
    if s.shown[0][0] == "ripple":
        return "bottom row of every swim frame (" + ", ".join(sorted({f"${a:02X}" for _, a, _ in s.shown})) + ")"
    groups: dict[tuple[str, int], list[int]] = {}
    for where, a, f in s.shown:
        groups.setdefault((where, a), []).append(f)
    return "; ".join(f"{w or 'anim '}${a:02X} f{' f'.join(map(str, fs))}" for (w, a), fs in groups.items())


def doc_table(rom: bytes) -> str:
    """Markdown slot table for gfx/PLAYER.md 'Overworld' (./rf art player <hack> --doc)."""
    lines = ["| Slot | Size | Draw | OBJ tiles (x = mirrored) | Shown |", "|---|---|---|---|---|"]
    for k, s in slots(rom).items():
        ts = " ".join(f"${n:02X}{'x' if hf else ''}{'y' if vf else ''}" for n, _, _, hf, vf in s.tiles)
        lines.append(f"| `{k}` | {s.w}x{s.h} | {'**draw**' if s.draw else 'follows'} | {ts} | {shown(s)} |")
    return "\n".join(lines) + "\n"


def preview(h, cfg: dict) -> Path:
    """build/review/player_ow.png: every overworld slot at 4x as the game assembles it (test blocks where undrawn)."""
    from PIL import Image, ImageDraw
    ow = cfg.get("overworld", {})
    sl = slots(h.pack.verify_rom())
    _, test, errors = assemble(h, ow, sl)
    if errors:
        raise RfError("player gfx:\n  - " + "\n  - ".join(errors))
    p = Palette.load(h.dir / "gfx" / "palettes" / f"{ow['palette']}.toml")
    colours = [(0, 0, 0)] + p.rgb
    S, COLS, cell = 4, 9, 22 * 4
    keys = list(sl)
    im = Image.new("RGB", (COLS * cell, ((len(keys) + COLS - 1) // COLS) * (cell + 12)), (40, 44, 52))
    d = ImageDraw.Draw(im)
    for i, k in enumerate(keys):
        s = sl[k]
        ox, oy = (i % COLS) * cell, (i // COLS) * (cell + 12)
        for n, x, y, hf, vf in s.tiles:
            g = unflip(test[n], hf, vf)
            for yy in range(8):
                for xx in range(8):
                    if g[yy][xx]:
                        d.rectangle([ox + (x + xx) * S, oy + (y + yy) * S, ox + (x + xx + 1) * S - 1,
                                     oy + (y + yy + 1) * S - 1], fill=colours[g[yy][xx]])
        d.text((ox, oy + s.h * S + 1), k[3:] + ("" if s.draw else " ="), fill=(255, 255, 255) if s.draw else (150, 150, 150))
    path = h.build_dir / "review" / "player_ow.png"
    path.parent.mkdir(parents=True, exist_ok=True)
    im.save(path)
    return path
