"""Keep vanilla levels out of git: compare a level with the decoded vanilla reference in packs/smw/build/ref/levels/.

A level counts as vanilla when its layer 1 objects or its sprites are an exact copy of a vanilla level's, or a
near copy: at least MIN_SHARED placements (name + position + settings) in common and they make up at least
NEAR_SHARE of the level's own placements. Tiny levels (fewer than MIN_SHARED placements) never match, so an
empty test room is not flagged.
"""
from __future__ import annotations

import json
from pathlib import Path

from . import mwl, yamlio

REF = Path(__file__).resolve().parents[1] / "build" / "ref" / "levels"
MIN_SHARED = 8
NEAR_SHARE = 0.6


def placements(entries: list[dict]) -> list[str]:
    """Each object/sprite as one comparable string; screen jumps/exits ignored."""
    out = []
    for e in entries:
        if "obj" in e or "spr" in e:
            out.append(json.dumps({k: (int(v) if isinstance(v, int) else v) for k, v in e.items()}, sort_keys=True))
    return out


def _index(ref: Path) -> dict:
    files = sorted(ref.glob("*.mwl"))
    if not files:
        raise FileNotFoundError(f"no vanilla reference in {ref}: run `./rf level ref` (needs roms/smw.sfc)")
    cache = ref / ".guard-index.json"
    stamp = [len(files), max(f.stat().st_mtime for f in files)]
    if cache.exists():
        data = json.loads(cache.read_text())
        if data.get("stamp") == stamp:
            return data["levels"]
    levels = {}
    for f in files:
        lv = mwl.decode(f.read_bytes())
        levels[f"{lv.number:03X}"] = {"objects": placements(lv.layer1.get("objects", [])),
                                      "sprites": placements(lv.sprites.get("list", []))}
    cache.write_text(json.dumps({"stamp": stamp, "levels": levels}))
    return levels


def vanilla_matches(level: mwl.Level | str, ref: Path = REF) -> list[dict]:
    """[{vanilla, part, shared, share}] for every vanilla level this one copies (empty list = original)."""
    if isinstance(level, str):
        level = yamlio.loads(level)
    mine = {"objects": placements(level.layer1.get("objects", [])),
            "sprites": placements(level.sprites.get("list", []))}
    hits = []
    for num, van in _index(ref).items():
        for part in ("objects", "sprites"):
            a, b = mine[part], set(van[part])
            if len(a) < MIN_SHARED:
                continue
            shared = sum(1 for p in a if p in b)
            share = shared / len(a)
            if a == van[part] or (shared >= MIN_SHARED and share >= NEAR_SHARE):
                hits.append({"vanilla": num, "part": part, "shared": shared, "share": round(share, 2)})
    return hits


def is_vanilla_level(level: mwl.Level | str, ref: Path = REF) -> bool:
    return bool(vanilla_matches(level, ref))
