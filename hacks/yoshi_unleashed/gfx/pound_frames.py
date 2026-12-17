"""The ground pound's Yoshi frames (design/pound.md "The drop pose and the squash"; gfx/src/yoshi_pound.md), painted in
PhotoCraft on copies of his vanilla blocks:

    .venv/bin/python hacks/yoshi_unleashed/gfx/ref_yoshi.py        # his vanilla blocks into build/ref/yoshi/
    .venv/bin/python hacks/yoshi_unleashed/gfx/pound_frames.py     # gfx/src/yoshi_pound_*.png (PhotoCraft, then checked)
    ./rf art import yoshi_unleashed                                 # -> gfx/sprites/yoshi_pound_*.toml

Each frame is one 16x16 block, stored facing left as vanilla stores Yoshi, RGBA in the yoshi_pitch palette's exact
colours (the importer maps colours to indices). The edits below are the art: every changed pixel by (x, y) and palette
letter (gfx/palettes/yoshi_pitch.toml: w white, k outline, d g l greens dark to light, r red-brown, o orange), painted
one pixel per `paint.pencil` stroke at its centre (CORE notes: a stroke's end pixel can be missed, so one point each),
then read back with Pillow and compared with the intended grid. The vanilla blocks come from the human's ROM into the
gitignored build/ (AGENTS.md "Legal"); the PNGs here are derived from them (gfx/PROVENANCE.md).
"""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image

HACK = Path(__file__).resolve().parents[1]
REF = HACK / "build/ref/yoshi"
SRC = HACK / "gfx/src"
LETTERS = ".wkdglro"            # index 0 (clear), then the palette's 7 colours in order

# frame: (vanilla block it starts from, {(x, y): letter})
FRAMES = {
    # the drop: a heavy lid over the top of his eye (light green, an outline under it) and the pupil 2x2 at its bottom
    # front: he looks down at the ground, set (P-10: the first version only moved the pupil, unreadable at 1x)
    "yoshi_pound_look": ("head_00", {
        (8, 2): "l", (9, 2): "l", (10, 2): "l",
        (9, 3): "k", (10, 3): "k", (11, 3): "k",
        (8, 4): "w",
        (8, 5): "k", (9, 5): "k",
        (8, 6): "k", (9, 6): "k"}),
    # the impact: the eye squeezed shut (the white gone to light green, a lid line across it)
    "yoshi_pound_shut": ("head_00", {
        (8, 2): "l", (9, 2): "l", (8, 3): "l", (9, 3): "l", (10, 3): "l",
        (8, 4): "k", (9, 4): "k", (10, 4): "k", (11, 4): "l",
        (8, 5): "l", (9, 5): "l", (10, 5): "k", (11, 5): "k",
        (9, 6): "l", (10, 6): "l"}),
    # the impact: his duck body with the shoe pressed flat (drawn over his squat, frame 4): 2 rows tall instead of 3,
    # spread across the block (x 1-13), the sole's outline under all of it (P-10: the first version only added a
    # pixel at each end)
    "yoshi_pound_flat": ("body_22", {
        (6, 8): "k", (7, 8): "k", (8, 8): "k", (9, 8): "k", (10, 8): "k",
        (0, 9): "k", (5, 9): "r", (11, 9): "r", (12, 9): "r", (13, 9): "k",
        (0, 10): "k", (1, 10): "r", (2, 10): "r", (3, 10): "r", (4, 10): "r",
        (11, 10): "r", (12, 10): "r", (13, 10): "r", (14, 10): "k",
        (0, 11): "k", (1, 11): "k", (2, 11): "k", (3, 11): "k", (12, 11): "k", (13, 11): "k", (14, 11): "k"}),
}


def palette() -> list[tuple[int, int, int]]:
    meta = json.loads((REF / "frames.json").read_text())
    return [tuple(int(h[i:i + 2], 16) for i in (1, 3, 5)) for h in meta["palette"]]


def grid(name: str) -> list[list[int]]:
    im = Image.open(REF / f"{name}.png")
    return [[im.getpixel((x, y)) for x in range(16)] for y in range(16)]


def rgba(g: list[list[int]], pal) -> Image.Image:
    im = Image.new("RGBA", (16, 16), (0, 0, 0, 0))
    for y, row in enumerate(g):
        for x, v in enumerate(row):
            if v:
                im.putpixel((x, y), pal[v - 1] + (255,))
    return im


def paint(base: Path, out: Path, edits: dict, pal) -> None:
    args = ["photocraft-cli", "run", str(base)]
    for (x, y), c in sorted(edits.items()):
        r, g, b = pal[LETTERS.index(c) - 1]
        args += ["--cmd", "paint.pencil", "--params", json.dumps(
            {"points": [[x + 0.5, y + 0.5]], "size": 1, "opacity": 1, "color": f"#{r:02x}{g:02x}{b:02x}"})]
    args += ["--out", str(out)]
    subprocess.run(args, check=True, capture_output=True)


def main() -> None:
    if not (REF / "frames.json").exists():
        sys.exit("run gfx/ref_yoshi.py first (his vanilla blocks into build/ref/yoshi/)")
    pal = palette()
    SRC.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for name, (start, edits) in FRAMES.items():
            g = grid(start)
            base = Path(tmp) / f"{name}_base.png"
            rgba(g, pal).save(base)
            out = SRC / f"{name}.png"
            paint(base, out, edits, pal)
            want = [row[:] for row in g]
            for (x, y), c in edits.items():
                want[y][x] = LETTERS.index(c)
            got = Image.open(out).convert("RGBA")
            index = {c: i + 1 for i, c in enumerate(pal)}
            for y in range(16):
                for x in range(16):
                    p = got.getpixel((x, y))
                    v = 0 if p[3] == 0 else index.get(p[:3], -1)
                    if v != want[y][x]:
                        sys.exit(f"{out.name}: pixel ({x}, {y}) is {p}, expected {LETTERS[want[y][x]]}")
            print(f"{out.relative_to(HACK.parents[1])}: {len(edits)} pixels painted on {start}, checked")


if __name__ == "__main__":
    main()
