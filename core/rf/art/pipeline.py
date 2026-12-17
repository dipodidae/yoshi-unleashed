"""Per-hack art commands. Layout inside a hack:
  gfx/palettes/<name>.toml     palettes (index 0 transparent)
  gfx/sprites/<name>.toml      sprite DSL files (core/rf/art/dsl.py)
  gfx/import.toml              sprites drawn as PNGs: [sprites.<name>] palette, png, frame, frames, outline
  gfx/src/<file>.png           those PNGs; ./rf art import writes their gfx/sprites/<name>.toml (pngimport.py)
  gfx/art.toml                 per-sprite rules: bpp, tile budget ([sprites.<name>] bpp = 4, tiles = 16)
  gfx/LOCKED                   approved sprite names, one per line: generators must not overwrite them
  build/gfx/<name>.bin, <palette>.pal   SNES data for `incbin` (written by ./rf art build)
"""
from __future__ import annotations

import tomllib
from pathlib import Path

from ..errors import RfError
from ..hack import Hack
from . import lint, pngimport, sheet, snes
from .dsl import DslError, load_sprite


def rules(h: Hack) -> dict:
    f = h.dir / "gfx" / "art.toml"
    return tomllib.loads(f.read_text()) if f.exists() else {}


def locked(h: Hack) -> set[str]:
    f = h.dir / "gfx" / "LOCKED"
    if not f.exists():
        return set()
    return {l.split("#")[0].strip() for l in f.read_text().splitlines() if l.split("#")[0].strip()}


def sprites(h: Hack, names: list[str] | None = None):
    d = h.dir / "gfx" / "sprites"
    files = sorted(d.glob("*.toml")) if d.exists() else []
    if names:
        files = [f for f in files if f.stem in names]
    out, errors = [], []
    for f in files:
        try:
            out.append(load_sprite(f, h.dir / "gfx" / "palettes"))
        except (DslError, ValueError, KeyError, FileNotFoundError) as ex:
            errors.append(f"{f.name}: {ex}")
    return out, errors


def sprite_rules(h: Hack, name: str) -> tuple[int, int | None]:
    """(bpp, tile budget) for one sprite: [sprites.<name>] in gfx/art.toml, else the file defaults."""
    r = rules(h)
    cfg = r.get("sprites", {}).get(name, {})
    return cfg.get("bpp", r.get("bpp", 4)), cfg.get("tiles")


def provenance(h: Hack) -> set[str]:
    f = h.dir / "gfx" / "PROVENANCE.md"
    rows = f.read_text().splitlines() if f.exists() else []
    return {r.split("|")[1].strip() for r in rows if r.startswith("|") and r.count("|") > 2}


def lint_all(h: Hack, names=None) -> list[str]:
    ss, errors = sprites(h, names)
    prov = provenance(h)
    for s in ss:
        bpp, tiles = sprite_rules(h, s.name)
        errors += lint.lint_sprite(s, bpp=bpp, tile_budget=tiles)
        if s.name not in prov:
            errors.append(f"{s.name}: no row in gfx/PROVENANCE.md (who made it, with what)")
    return errors + pngimport.stale(h, names)


def import_pngs(h: Hack, names=None) -> list[tuple[Path, bool]]:
    """gfx/import.toml sprites (all, or `names`) -> gfx/sprites/<name>.toml, as (file, written) pairs. All or nothing:
    a problem in any PNG, or a LOCKED sprite whose file would change, raises before anything is written."""
    cfgs = pngimport.config(h)
    if not cfgs:
        raise RfError(f"{h.name}: no sprites in gfx/import.toml (format: core/rf/art/pngimport.py)")
    unknown = sorted(set(names or []) - set(cfgs))
    if unknown:
        raise RfError(f"not in gfx/import.toml: {', '.join(unknown)} (it lists {', '.join(cfgs)})")
    out, errors, lk = [], [], locked(h)
    for name, cfg in cfgs.items():
        if names and name not in names:
            continue
        try:
            text = pngimport.generate(h, name, cfg)
        except RfError as ex:
            errors.append(str(ex))
            continue
        f = h.dir / "gfx" / "sprites" / f"{name}.toml"
        changed = not f.exists() or f.read_text() != text
        if changed and name in lk:
            errors.append(f"{name} is LOCKED (gfx/LOCKED): its import from {cfg['png']} differs from "
                          f"gfx/sprites/{name}.toml; ask the human to unlock it")
        out.append((f, text, changed))
    if errors:
        raise RfError("\n".join(errors))
    for f, text, changed in out:
        if changed:
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(text)
    return [(f, changed) for f, _, changed in out]


def build(h: Hack) -> list[Path]:
    errors = lint_all(h)
    if errors:
        raise RfError("art lint failed:\n  - " + "\n  - ".join(errors))
    ss, _ = sprites(h)
    out_dir = h.build_dir / "gfx"
    out_dir.mkdir(parents=True, exist_ok=True)
    written = []
    for s in ss:
        bpp, _ = sprite_rules(h, s.name)
        data = b"".join(snes.encode_tiles(g, bpp) for g in s.frames.values())
        p = out_dir / f"{s.name}.bin"
        p.write_bytes(data)
        pal = out_dir / f"{s.palette.name}.pal"
        pal.write_bytes(snes.palette_bytes(s.palette))
        written += [p, pal]
    return written


def review_sheet(h: Hack, names=None) -> Path:
    ss, errors = sprites(h, names)
    if errors:
        raise RfError("\n".join(errors))
    if not ss:
        raise RfError(f"no sprites in {h.dir / 'gfx' / 'sprites'}")
    return sheet.contact_sheet(ss, h.build_dir / "review" / "sheet.png")


def gallery(h: Hack) -> Path:
    ss, errors = sprites(h)
    if errors:
        raise RfError("\n".join(errors))
    notes = {}
    for s in ss:
        bpp, tiles = sprite_rules(h, s.name)
        e = lint.lint_sprite(s, bpp=bpp, tile_budget=tiles)
        notes[s.name] = [f"FAIL {x}" for x in e] or [f"lint ok, {lint.unique_tiles(s)} unique tiles" +
                                                     (", LOCKED" if s.name in locked(h) else "")]
    return sheet.gallery(ss, h.build_dir / "gallery" / "index.html", f"{h.title}: art gallery", notes)
