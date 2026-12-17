"""Vanilla-graphics leak detector. Ported from HUSH tools/gfx_leakcheck.py, game-agnostic.

Inputs: scene dumps from tests/gfx/*.lua (core/lua/gfx.lua: <scene>.vram 64 KiB, <scene>.cgram 512 B) and the
pack's reference (packs/<pack>/build/ref/tilehash.json + palettes_full.json, written by the pack's refdump.py).
Every 32-byte VRAM chunk is read as 4bpp, 3bpp-expanded and 2x 2bpp, with flips, and looked up among the vanilla
tiles; every CGRAM row is compared with vanilla palette rows (runs of 4 colours).
  LEAK = a rich tile (>= 3 colours, >= 24 opaque px) matches, or >= 3 distinct tiles of one vanilla sheet match,
         or a palette run matches.
  weak = an isolated simple-tile match (listed, not a failure).
`control=True` expects leaks (a build with vanilla graphics) and passes only if some were found.
"""
from __future__ import annotations

import collections
import json
from pathlib import Path

from .errors import RfError
from .tiles import decode_tile, tile_key, variants


def load_ref(ref: Path):
    if not (ref / "tilehash.json").exists():
        raise RfError(f"{ref}/tilehash.json missing: run ./rf refdump <pack>")
    d = json.loads((ref / "tilehash.json").read_text())
    sets = {k: set(v) for k, v in d["sets"].items()}
    grams: dict[tuple, str] = {}
    pal = ref / "palettes_full.json"
    for row in json.loads(pal.read_text()) if pal.exists() else []:
        c = row["colors"]
        for i in range(len(c) - 3):
            g = tuple(c[i:i + 4])
            if len({x for x in g if x not in (0x0000, 0x7FFF)}) >= 3:
                grams.setdefault(g, f"{row['label']}@${row['addr']:06X}")
    return sets, d.get("attrib", {}), grams


def check_vram(vram: bytes, sets, attrib):
    hits = []
    for n in range(len(vram) // 32):
        chunk = vram[n * 32:(n + 1) * 32]
        if not any(chunk):
            continue
        base = n * 32
        rows4 = decode_tile(chunk, 4)
        cands = [("4", rows4, base)]
        low = [[v & 7 for v in r] for r in rows4]
        if all(((v >> 3) & 1) == 0 for r in rows4 for v in r) or \
                all(((v >> 3) & 1) == (1 if (v & 7) else 0) for r in rows4 for v in r):
            cands.append(("3", low, base))
        cands += [("2", decode_tile(chunk[:16], 2), base), ("2", decode_tile(chunk[16:], 2), base + 16)]
        for bpp, rows, addr in cands:
            vals = {v for r in rows for v in r}
            opaque = sum(1 for r in rows for v in r if v)
            if len(vals) <= 1 or bpp not in sets:
                continue
            for var in variants(rows):
                k = tile_key(var)
                if k in sets[bpp]:
                    hits.append(dict(addr=addr, bpp=int(bpp), key=k, owner=attrib.get(f"{bpp}:{k}", "?:?"),
                                     rich=len(vals) >= 3 and opaque >= 24))
                    break
    return hits


def check_cgram(cg: bytes, grams):
    cols = [cg[i] | (cg[i + 1] << 8) for i in range(0, len(cg) - 1, 2)]
    merged = {}
    for row in range(len(cols) // 16):
        c = cols[row * 16:(row + 1) * 16]
        for i in range(len(c) - 3):
            g = tuple(c[i:i + 4])
            if g in grams:
                merged.setdefault((row, grams[g].split("@")[0]), dict(row=row, matches=grams[g]))
    return list(merged.values())


def decide(hits):
    uniq = collections.defaultdict(set)
    for h in hits:
        uniq[h["owner"].split(":")[0]].add(h["key"])
    leaks = [h for h in hits if h["rich"] or len(uniq[h["owner"].split(":")[0]]) >= 3]
    weak = [h for h in hits if h not in leaks]
    return leaks, weak


def run(results_root: Path, ref: Path, control: bool = False) -> tuple[bool, str]:
    scenes = sorted(p.with_suffix("") for d in results_root.glob("gfx_*") if d.is_dir() for p in d.glob("*.vram"))
    if not scenes:
        raise RfError(f"no scene dumps under {results_root}/gfx_* (add tests/gfx/*.lua that call gfx.snap)")
    sets, attrib, grams = load_ref(ref)
    lines, total = [], 0
    for base in scenes:
        leaks, weak = decide(check_vram(base.with_suffix(".vram").read_bytes(), sets, attrib))
        cg = base.with_suffix(".cgram")
        if not cg.exists():
            raise RfError(f"{cg} missing: gfx.snap writes .vram and .cgram together; rerun the gfx tests")
        pal = check_cgram(cg.read_bytes(), grams)
        total += len(leaks) + len(pal)
        lines.append(f"{base.parent.name}/{base.name}: tile leaks {len(leaks)}, palette leaks {len(pal)}, weak {len(weak)}")
        for h in leaks[:5]:
            lines.append(f"  LEAK VRAM ${h['addr']:04X} {h['bpp']}bpp = vanilla {h['owner']}")
        for p in pal[:5]:
            lines.append(f"  LEAK palette row {p['row']} = vanilla {p['matches']}")
    found = total > 0
    verdict = ("control: leaks detected, detector works" if found else "control: NO leaks in a vanilla build: detector broken") \
        if control else ("LEAKS FOUND" if found else "CLEAN")
    return (found if control else not found), "\n".join(lines + [f"leakcheck: {verdict} ({len(scenes)} scenes)"])
