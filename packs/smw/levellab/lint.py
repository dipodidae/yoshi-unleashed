"""Level Lab lint: warnings about a hack's YAML levels that build fine but play wrong. Printed by the build's
`levels` step (so `./rf check` shows them) and by `./rf level check --hack <h>`.

- SMW-042: a level with Screw sprites (hack.toml [levellab] coil_sprites) needs header `vertical_scroll: 1`
  (scroll at will). With 0 or 2 the camera never rises (`VertLayer1Setting`, SMWDisX bank_05.asm:636-645), and
  CODE_00F595 (bank_00.asm:13470-13476) clamps Mario to $80 px above it: a Screw from a high jump stops dead.
  A hack whose own code turns the scroll on during a Screw lists the header values it handles in hack.toml
  [levellab] `screw_scroll_ok` (default [1]; screwloose: [0, 1], uberasm/level/screw_scroll.asm).
"""
from __future__ import annotations

import tomllib
from pathlib import Path

import yaml

from .sprites import kind

SCROLL_AT_WILL = 1


def scroll_warnings(level: dict, screw_kinds: set[str], name: str = "level",
                    ok: tuple[int, ...] = (SCROLL_AT_WILL,)) -> list[str]:
    placed = [e for e in (level.get("sprites") or {}).get("list") or [] if isinstance(e, dict) and "spr" in e]
    screws = sorted({kind(e) for e in placed} & screw_kinds)
    vs = (level.get("header") or {}).get("vertical_scroll")
    if screws and vs not in ok:
        return [f"{name}: has {', '.join(screws)} but header vertical_scroll is {vs}, not 1 (scroll at will): "
                f"the camera never rises and a Screw stops dead $80 px above it (SMW-042)"]
    return []


def _levellab(hack_dir: Path) -> dict:
    f = hack_dir / "hack.toml"
    return tomllib.loads(f.read_text()).get("levellab", {}) if f.exists() else {}


def screw_kinds(hack_dir: Path) -> set[str]:
    return set(_levellab(hack_dir).get("coil_sprites", []))


def lint_hack(hack_dir: Path, patched: Path | None = None) -> list[str]:
    """The hack's levels/*.yaml, plus the patched vanilla levels the build wrote to `patched` (levellab/patch.py)."""
    kinds = screw_kinds(hack_dir)
    ok = tuple(int(v) for v in _levellab(hack_dir).get("screw_scroll_ok", [SCROLL_AT_WILL]))
    out = []
    files = [(f, f"levels/{f.name}") for f in sorted((hack_dir / "levels").glob("*.yaml"))]
    if patched is not None and patched.is_dir():
        files += [(f, f"levels/patches/{f.stem}.ops") for f in sorted(patched.glob("*.yaml"))]
    for f, name in files if kinds else []:
        out += scroll_warnings(yaml.safe_load(f.read_text()) or {}, kinds, name, ok)
    return out
