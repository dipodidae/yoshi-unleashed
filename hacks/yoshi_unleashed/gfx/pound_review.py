"""Review strips of the ground pound from per-frame OAM/VRAM/CGRAM dumps (design/pound.md; test-runner screenshots
lag and repeat frames, so the strips are drawn from what the PPU holds at each frame's end).

    ./rf test yoshi_unleashed gfx/ref_pound.lua           # dumps build/test-results/ref_pound/fNN.{oam,vram,cgram}
    .venv/bin/python hacks/yoshi_unleashed/gfx/pound_review.py [name]   # build/review/pound_<name>.png

The dumps hold the player's ROM's pixels: they stay in the gitignored build/ (AGENTS.md "Legal"). Every sprite in the
OAM is drawn (both pages, 8x8 and 16x16, flips, its palette from CGRAM) on sky blue, lowest OAM index in front, in a
window centred on the pair (the middle of the box of Mario's and Yoshi's 4 dynamic blocks, OBJ $00 $02 $06 $08: the
flip turns them about it), so neither the camera's scrolling nor the flip moves the window.
"""
from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageDraw

HACK = Path(__file__).resolve().parents[1]
DUMPS = HACK / "build/test-results/ref_pound"
REVIEW = HACK / "build/review"
SKY = (92, 148, 252)
W, H = 64, 72                   # the window, the pair's middle at (32, 36)
BX, BY = 32, 36


def bgr15(w: int) -> tuple[int, int, int]:
    return tuple(((w >> s) & 31) * 255 // 31 for s in (0, 5, 10))


def tile(vram: bytes, t: int) -> list[list[int]]:
    """OBJ tile t (0-511): name base at word $6000, page 1 at word $7000 (byte $C000 / $E000)."""
    b = 0xC000 + t * 32
    d = vram[b:b + 32]
    return [[((d[2 * y] >> (7 - x)) & 1) | (((d[2 * y + 1] >> (7 - x)) & 1) << 1)
             | (((d[16 + 2 * y] >> (7 - x)) & 1) << 2) | (((d[17 + 2 * y] >> (7 - x)) & 1) << 3) for x in range(8)]
            for y in range(8)]


def frame(name: str) -> Image.Image | None:
    oam, vram, cg = ((DUMPS / f"{name}.{e}").read_bytes() for e in ("oam", "vram", "cgram"))
    sprites = []
    pair = []
    for k in range(128):
        x, y, t, a = oam[4 * k:4 * k + 4]
        hi = (oam[512 + k // 4] >> (2 * (k % 4))) & 3
        x = x | (hi & 1) << 8
        x = x - 512 if x >= 256 else x
        big = bool(hi & 2)
        page = a & 1
        if 0xE0 <= y <= 0xF0:           # parked ($F0) or below the screen
            continue
        if y > 0xF0:                    # wraps to the top
            y -= 256
        if t in (0x00, 0x02, 0x06, 0x08) and page == 0 and big:
            pair.append((x, y))
        sprites.append((k, x, y, t | page << 8, a, big))
    if len(pair) < 4:
        return None
    body = ((min(p[0] for p in pair) + max(p[0] for p in pair) + 16) // 2,
            (min(p[1] for p in pair) + max(p[1] for p in pair) + 16) // 2)
    img = Image.new("RGB", (W, H), SKY)
    px = img.load()
    for k, x, y, t, a, big in sorted(sprites, reverse=True):
        n = 2 if big else 1
        grid = [[0] * (8 * n) for _ in range(8 * n)]
        for ty in range(n):
            for tx in range(n):
                for yy, row in enumerate(tile(vram, (t + tx + 16 * ty) & 0x1FF)):
                    for xx, v in enumerate(row):
                        grid[8 * ty + yy][8 * tx + xx] = v
        if a & 0x40:
            grid = [r[::-1] for r in grid]
        if a & 0x80:
            grid = grid[::-1]
        pal = 8 + ((a >> 1) & 7)
        for yy, row in enumerate(grid):
            for xx, v in enumerate(row):
                sx, sy = x - body[0] + BX + xx, y - body[1] + BY + yy
                if v and 0 <= sx < W and 0 <= sy < H:
                    w = cg[2 * (pal * 16 + v)] | cg[2 * (pal * 16 + v) + 1] << 8
                    px[sx, sy] = bgr15(w)
    return img


def gif(out_name: str, names: list[str], scale: int = 4, ms: int = 17) -> Path:
    """The frames as an animation (17 ms: about 60 fps; 68 ms: a quarter speed)."""
    pics = [frame(n) for n in names]
    pics = [p.resize((W * scale, H * scale), Image.NEAREST) for p in pics if p is not None]
    out = REVIEW / f"pound_{out_name}.gif"
    pics[0].save(out, save_all=True, append_images=pics[1:], duration=ms, loop=0)
    return out


def strip(out_name: str, scale: int = 3, cols: int = 12) -> Path:
    log = {}
    if (DUMPS / "frames.txt").exists():
        for line in (DUMPS / "frames.txt").read_text().splitlines():
            p = line.split()
            log[p[0]] = " ".join(p[1:3])
    names = sorted(p.stem for p in DUMPS.glob("f*.oam"))
    pics = [(n, frame(n)) for n in names]
    pics = [(n, p) for n, p in pics if p is not None]
    rows = (len(pics) + cols - 1) // cols
    cw, ch = W * scale + 6, H * scale + 26
    img = Image.new("RGB", (cols * cw + 6, rows * ch + 6), (40, 40, 48))
    d = ImageDraw.Draw(img)
    for i, (n, p) in enumerate(pics):
        r, c = divmod(i, cols)
        x0, y0 = 6 + c * cw, 6 + r * ch
        img.paste(p.resize((W * scale, H * scale), Image.NEAREST), (x0, y0 + 20))
        d.text((x0, y0 + 2), f"{n} {log.get(n, '')}", fill="white")
    REVIEW.mkdir(parents=True, exist_ok=True)
    out = REVIEW / f"pound_{out_name}.png"
    img.save(out)
    return out


if __name__ == "__main__":
    name = sys.argv[1] if len(sys.argv) > 1 else "strip"
    print(strip(name).relative_to(HACK.parents[1]))
    frames = sorted(p.stem for p in DUMPS.glob("f*.oam"))
    print(gif(name, frames).relative_to(HACK.parents[1]))
    print(gif(name + "_slow", frames, ms=68).relative_to(HACK.parents[1]))
