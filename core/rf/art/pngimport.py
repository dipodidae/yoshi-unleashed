"""`./rf art import <hack> [names]`: sprites drawn as PNGs (PhotoCraft or any editor) -> sprite DSL files.

gfx/import.toml:
    [sprites.hero]
    palette = "hero"               # gfx/palettes/hero.toml
    png = "gfx/src/hero.png"       # relative to the hack folder
    frame = [16, 16]               # width, height of one frame (default: the whole image is one frame)
    frames = ["reach", "set"]      # frame names in reading order: left to right, then top to bottom
    outline = false                # optional, as in the DSL

Pixels: in an indexed PNG (mode P) the pixel value is the palette index (0 transparent, 1..n the palette file's
colours in order). Its own colour table must agree: every index the image uses (1..n) holds that palette colour
(index 0's colour is free), and a transparent index (tRNS) can only be 0, so a table reordered after drawing fails
instead of importing scrambled colours. In an RGB/RGBA PNG alpha 0 is transparent and an opaque pixel must have
the exact RGB of exactly one palette colour. Cells after the named frames must be fully transparent. Errors name
the sprite, the frame, the pixel (x, y) in the PNG and the colour or index.

gfx/sprites/<name>.toml is generated (its first line says so) and rewritten only when its text changes;
`./rf art lint` fails while it differs from a fresh import (pipeline.lint_all), and a LOCKED sprite is never
written (pipeline.import_pngs).
"""
from __future__ import annotations

import re
import tomllib

from ..errors import RfError
from ..hack import Hack
from .dsl import DslError, auto_outline, parse_sprite
from .palette import Palette

KEYS = {"palette", "png", "frame", "frames", "outline"}
NAME = re.compile(r"[A-Za-z0-9_-]+")         # TOML bare keys: sprite file stems, frame tables, palette stems
SHOWN = 8                                    # problems listed per sprite
FIX = ("the colour table does not match palette {}: set it before drawing (image.mode.colorTable custom), "
       "or export RGBA in the palette's exact colours")


def config(h: Hack) -> dict[str, dict]:
    f = h.dir / "gfx" / "import.toml"
    if not f.exists():
        return {}
    try:
        s = tomllib.loads(f.read_text()).get("sprites", {})
    except tomllib.TOMLDecodeError as ex:
        raise RfError(f"gfx/import.toml: {ex}") from None
    if not isinstance(s, dict) or not all(isinstance(v, dict) for v in s.values()):
        raise RfError("gfx/import.toml: sprites must be tables, [sprites.<name>]")
    return s


def check(name: str, cfg: dict) -> None:
    def bad(what):
        raise RfError(f"{name}: gfx/import.toml [sprites.{name}] {what}")
    if not NAME.fullmatch(name):
        bad("name: letters, digits, _ and - only (it names gfx/sprites/<name>.toml)")
    if set(cfg) - KEYS or not {"palette", "png", "frames"} <= set(cfg):
        bad(f"has keys {sorted(cfg)}; needs palette, png, frames, may have frame, outline")
    if not isinstance(cfg["palette"], str) or not NAME.fullmatch(cfg["palette"]):
        bad("palette: the stem of a gfx/palettes/<palette>.toml")
    if not isinstance(cfg["png"], str) or cfg["png"].startswith("/") or ".." in cfg["png"].split("/"):
        bad("png: a path inside the hack folder")
    fr = cfg["frames"]
    if not isinstance(fr, list) or not fr or len(set(fr)) != len(fr) or \
            not all(isinstance(f, str) and NAME.fullmatch(f) for f in fr):
        bad("frames: a list of distinct names (letters, digits, _ and -)")
    size = cfg.get("frame", [1, 1])
    if not isinstance(size, list) or len(size) != 2 or not all(type(v) is int and v > 0 for v in size):
        bad("frame: [width, height] in pixels")
    if not isinstance(cfg.get("outline", False), bool):
        bad("outline: true or false")


def load_palette(h: Hack, name: str, cfg: dict) -> Palette:
    try:
        return Palette.load(h.dir / "gfx" / "palettes" / f"{cfg['palette']}.toml")
    except FileNotFoundError:
        raise RfError(f"{name}: no gfx/palettes/{cfg['palette']}.toml") from None
    except (ValueError, KeyError) as ex:
        raise RfError(f"{name}: palette {cfg['palette']}: {ex}") from None


def hexrgb(c) -> str:
    return "#" + "".join(f"{v:02X}" for v in c)


def table_problems(im, pal: Palette) -> list[str]:
    """An indexed PNG's own colour table against the palette: indices other than 0 that its tRNS makes (partly)
    transparent, then the used indices 1..n whose table colour is not the palette's (index 0's colour is free).
    Pillow gives tRNS as one index, or as bytes (an alpha per entry) when it is not a single transparent entry."""
    t, table, n = im.info.get("transparency"), im.getpalette() or [], len(pal.chars)
    alpha = {t: 0} if isinstance(t, int) else dict(enumerate(t or b""))
    entry = lambda i: tuple(table[3 * i:3 * i + 3])
    got = lambda i: hexrgb(entry(i)) if len(entry(i)) == 3 else "missing"
    ours = lambda i: f"'{pal.chars[i - 1]}' {hexrgb(pal.rgb[i - 1])}" if 1 <= i <= n else "none"
    out = [f"index {i} is {got(i)} at alpha {a} (palette: {ours(i)}; only index 0 may be transparent)"
           for i, a in sorted(alpha.items()) if i and a != 255]
    used = sorted(c for _, c in im.getcolors(256))
    return out + [f"index {i} is {got(i)} (palette: {ours(i)})" for i in used if 1 <= i <= n and entry(i) != pal.rgb[i - 1]]


def pixels(path, png: str, name: str, pal: Palette):
    """(width, height, value(x, y) -> (index or None, what the pixel is, problem or None))."""
    from PIL import Image
    try:
        with Image.open(path) as im:
            im.load()
    except FileNotFoundError:
        raise RfError(f"{name}: {png} not found (gfx/import.toml)") from None
    except OSError as ex:                    # PIL.UnidentifiedImageError is an OSError
        raise RfError(f"{name}: cannot read {png}: {ex}") from None
    n, w, hh = len(pal.chars), im.width, im.height
    if im.mode == "P":
        bad = table_problems(im, pal)
        if bad:
            more = f", and {len(bad) - SHOWN} more" if len(bad) > SHOWN else ""
            raise RfError(f"{name}: {png} colour table: {', '.join(bad[:SHOWN])}{more}; {FIX.format(pal.name)}")
        px = im.load()

        def value(x, y):
            v = px[x, y]
            return (v, f"index {v}", None) if v <= n else \
                (None, f"index {v}", f"index {v} is past the {n} colours of palette {pal.name}")
    elif im.mode in ("RGB", "RGBA"):
        px = im.convert("RGBA").load()       # an RGB PNG's tRNS colour key becomes alpha 0
        owners: dict[tuple, list[int]] = {}
        for i, c in enumerate(pal.rgb, 1):
            owners.setdefault(c, []).append(i)

        def value(x, y):
            r, g, b, a = px[x, y]
            hx = f"#{r:02X}{g:02X}{b:02X}"
            what, hits = f"{hx} alpha {a}", owners.get((r, g, b), [])
            if a == 0:
                return 0, what, None
            if a != 255:
                return None, what, f"{hx} has alpha {a}; use 0 (transparent) or 255"
            if len(hits) == 1:
                return hits[0], what, None
            if not hits:
                return None, what, f"colour {hx} is not in palette {pal.name}"
            return None, what, f"colour {hx} is shared by palette {pal.name} entries " + \
                " and ".join(f"'{pal.chars[i - 1]}' ({i})" for i in hits) + "; draw it indexed or split the colour"
    else:
        raise RfError(f"{name}: {png} is mode {im.mode}; use an indexed (P), RGB or RGBA PNG")
    return w, hh, value


def decode(h: Hack, name: str, cfg: dict, pal: Palette) -> dict[str, list[list[int]]]:
    png, frames = cfg["png"], cfg["frames"]
    w, hh, value = pixels(h.dir / png, png, name, pal)
    fw, fh = cfg.get("frame", [w, hh])
    if w % fw or hh % fh:
        raise RfError(f"{name}: {png} is {w}x{hh}, not a whole multiple of frame {fw}x{fh}")
    cols, cells = w // fw, (w // fw) * (hh // fh)
    if cells < len(frames):
        raise RfError(f"{name}: {png} holds {cells} cells of {fw}x{fh}; frames lists {len(frames)} names")
    grids = {f: [[0] * fw for _ in range(fh)] for f in frames}
    seen: dict[tuple, list] = {}              # one line per problem kind: the first pixel, and a count
    for y in range(hh):
        for x in range(w):
            cell = (y // fh) * cols + x // fw
            v, what, err = value(x, y)
            if cell < len(frames) and err is None:
                grids[frames[cell]][y % fh][x % fw] = v
                continue
            if cell < len(frames):
                key, msg = (cell, err), f"{name}: frame {frames[cell]}, pixel ({x}, {y}) in {png}: {err}"
            elif v == 0:
                continue
            else:
                key, msg = (cell,), (f"{name}: pixel ({x}, {y}) in {png} is in cell {cell}, after the {len(frames)} "
                                     f"named frames, and must be transparent (it is {what})")
            seen.setdefault(key, [msg, 0])[1] += 1
    if seen:
        lines = [m + (f" (and {k - 1} more pixels like it)" if k > 1 else "") for m, k in seen.values()]
        more = [f"{name}: {len(lines) - SHOWN} more problems"] if len(lines) > SHOWN else []
        raise RfError("\n".join(lines[:SHOWN] + more))
    return grids


def generate(h: Hack, name: str, cfg: dict) -> str:
    """The text of gfx/sprites/<name>.toml from a fresh import of its PNG; RfError naming every problem."""
    check(name, cfg)
    pal = load_palette(h, name, cfg)
    grids = decode(h, name, cfg, pal)
    chars = "." + "".join(pal.chars)
    text = (f"# generated by ./rf art import from {cfg['png']} (gfx/import.toml); edit the PNG, not this file\n"
            f'palette = "{cfg["palette"]}"\noutline = {"true" if cfg.get("outline") else "false"}\n')
    for f, g in grids.items():
        text += f"\n[frames.{f}]\ngrid = '''\n" + "\n".join("".join(chars[v] for v in r) for r in g) + "\n'''\n"
    want = {f: auto_outline(g, pal) if cfg.get("outline") else g for f, g in grids.items()}
    try:
        same = parse_sprite(text, pal, name).frames == want
    except DslError:
        same = False
    if not same:
        raise RfError(f"{name}: palette {cfg['palette']} has a char a DSL grid cannot hold (a quote or a space)")
    return text


def stale(h: Hack, names=None) -> list[str]:
    """Lint: every manifest sprite (or only `names`) whose PNG fails to import or whose file is stale/missing."""
    try:
        cfgs = config(h)
    except RfError as ex:
        return [str(ex)]
    errors = []
    for name, cfg in cfgs.items():
        if names and name not in names:
            continue
        try:
            text = generate(h, name, cfg)
        except RfError as ex:
            errors += str(ex).splitlines()
            continue
        f = h.dir / "gfx" / "sprites" / f"{name}.toml"
        if not f.exists() or f.read_text() != text:
            errors.append(f"{name}: gfx/sprites/{name}.toml is stale against {cfg['png']}; run ./rf art import {h.name}")
    return errors
