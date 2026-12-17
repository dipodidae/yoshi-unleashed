"""Hard rules for art. Scripts check these; Claude never counts pixels."""
from __future__ import annotations

from .dsl import Sprite
from .palette import Palette
from .snes import split_tiles

DRIFT_LIMIT = 0.35     # fraction of the union silhouette that may change between consecutive frames


def lint_palette(p: Palette, bpp: int = 4) -> list[str]:
    limit = (1 << bpp) - 1
    if len(p.chars) > limit:
        return [f"palette {p.name}: {len(p.chars)} colours; {bpp}bpp allows {limit} + transparent ({limit + 1} colours)"]
    return []


def _tile_keys(t):
    h = [r[::-1] for r in t]
    v = t[::-1]
    hv = [r[::-1] for r in v]
    return {tuple(map(tuple, x)) for x in (t, h, v, hv)}


def unique_tiles(s: Sprite) -> int:
    """Distinct non-empty 8x8 tiles over all frames, H/V flips counted as the same tile (OAM can flip)."""
    seen: list[set] = []
    for g in s.frames.values():
        for t in split_tiles(g):
            if not any(v for r in t for v in r):
                continue
            keys = _tile_keys(t)
            if not any(keys & k for k in seen):
                seen.append(keys)
    return len(seen)


def drift(a, b) -> float:
    ma = {(x, y) for y, r in enumerate(a) for x, v in enumerate(r) if v}
    mb = {(x, y) for y, r in enumerate(b) for x, v in enumerate(r) if v}
    union = ma | mb
    return len(ma ^ mb) / len(union) if union else 0.0


def lint_sprite(s: Sprite, bpp: int = 4, tile_budget: int | None = None) -> list[str]:
    errors = lint_palette(s.palette, bpp)
    sizes = {(len(g[0]), len(g)) for g in s.frames.values()}
    if len(sizes) > 1:
        errors.append(f"{s.name}: frames differ in size {sorted(sizes)}")
    for w, h in sizes:
        if w % 8 or h % 8:
            errors.append(f"{s.name}: {w}x{h} is not a multiple of 8 (SNES tiles are 8x8)")
    if errors:
        return errors
    names = list(s.frames)
    for a, b in zip(names, names[1:]):
        d = drift(s.frames[a], s.frames[b])
        if d > DRIFT_LIMIT:
            errors.append(f"{s.name}: silhouette drift {a}->{b} is {d:.0%} (limit {DRIFT_LIMIT:.0%}); frames look like different characters")
    if tile_budget is not None:
        n = unique_tiles(s)
        if n > tile_budget:
            errors.append(f"{s.name}: {n} unique tiles after flip dedupe; tile budget is {tile_budget}")
    return errors
