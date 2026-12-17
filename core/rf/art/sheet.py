"""Review images. Claude reads images reliably from about 200 px; a 16 px sprite is far below that.
So: nearest-neighbour upscale (8-12x), a faint 8x8 tile grid, a palette strip, labels by row/column.
Claude judges the look against gfx/style.md; scripts (lint.py) check the hard rules."""
from __future__ import annotations

import html
from pathlib import Path

from PIL import Image, ImageDraw

from .dsl import Sprite

BG = (40, 40, 48)
GRID = (90, 90, 110)
TEXT = (230, 230, 230)


def render(grid, palette, scale: int = 1) -> Image.Image:
    h, w = len(grid), len(grid[0])
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    px = img.load()
    for y in range(h):
        for x in range(w):
            v = grid[y][x]
            if v:
                px[x, y] = palette.rgb[v - 1] + (255,)
    return img.resize((w * scale, h * scale), Image.NEAREST) if scale != 1 else img


def _checker(w, h, cell=8):
    img = Image.new("RGB", (w, h), BG)
    d = ImageDraw.Draw(img)
    for y in range(0, h, cell):
        for x in range(0, w, cell):
            if (x // cell + y // cell) % 2:
                d.rectangle([x, y, x + cell - 1, y + cell - 1], fill=(48, 48, 58))
    return img


def contact_sheet(sprites: list[Sprite], out: Path, scale: int | None = None, target_width: int = 1500) -> Path:
    """One row per sprite, one cell per frame, plus the 1x frames and the palette strip."""
    if not sprites:
        raise ValueError("no sprites")
    max_w = max(s.size[0] for s in sprites)
    max_frames = max(len(s.frames) for s in sprites)
    if scale is None:
        scale = max(4, min(12, target_width // max(1, max_frames * (max_w + 4))))
    pad, label_h = 12, 18
    cell_w = max_w * scale + pad
    rows = []
    for s in sprites:
        w, h = s.size
        row_h = label_h + h * scale + pad + 16 + 3 * h + 8
        row = Image.new("RGB", (max(600, cell_w * len(s.frames) + pad), row_h), BG)
        d = ImageDraw.Draw(row)
        d.text((pad, 2), f"row {len(rows)}: {s.name}  ({w}x{h}, palette {s.palette.name})", fill=TEXT)
        for c, (fname, g) in enumerate(s.frames.items()):
            x0, y0 = pad + c * cell_w, label_h
            bg = _checker(w * scale, h * scale, scale * 2)
            bg.paste(render(g, s.palette, scale), (0, 0), render(g, s.palette, scale))
            row.paste(bg, (x0, y0))
            dd = ImageDraw.Draw(row)
            for t in range(0, w + 1, 8):
                dd.line([(x0 + t * scale, y0), (x0 + t * scale, y0 + h * scale)], fill=GRID)
            for t in range(0, h + 1, 8):
                dd.line([(x0, y0 + t * scale), (x0 + w * scale, y0 + t * scale)], fill=GRID)
            dd.text((x0, y0 + h * scale + 2), f"col {c}: {fname}", fill=TEXT)
            one = render(g, s.palette, 1)
            row.paste(one, (x0, y0 + h * scale + 16), one)
            row.paste(render(g, s.palette, 3), (x0 + w + 6, y0 + h * scale + 16), render(g, s.palette, 3))
        sx = row.width - 16 * len(s.palette.rgb) - pad
        for i, c in enumerate(s.palette.rgb):
            d.rectangle([sx + i * 16, 2, sx + i * 16 + 14, 14], fill=c)
        rows.append(row)
    sheet = Image.new("RGB", (max(r.width for r in rows), sum(r.height for r in rows)), BG)
    y = 0
    for r in rows:
        sheet.paste(r, (0, y))
        y += r.height
    out.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out)
    return out


def gallery(sprites: list[Sprite], out: Path, title: str, notes: dict[str, list[str]] | None = None) -> Path:
    """One HTML page for the human to approve. Images are embedded as files next to the page."""
    out.parent.mkdir(parents=True, exist_ok=True)
    parts = [f"<!doctype html><meta charset=utf-8><title>{html.escape(title)}</title>",
             "<style>body{background:#1c1c24;color:#ddd;font:14px system-ui;margin:24px}"
             "img{image-rendering:pixelated;margin:4px;background:#30303a}.s{margin-bottom:28px}"
             ".bad{color:#f88}.ok{color:#8f8}</style>", f"<h1>{html.escape(title)}</h1>"]
    for s in sprites:
        parts.append(f"<div class=s><h2>{html.escape(s.name)}</h2>")
        for fname, g in s.frames.items():
            p = out.parent / f"{s.name}_{fname}.png"
            render(g, s.palette, 1).save(p)
            w, h = s.size
            parts.append(f'<img src="{p.name}" width={w * 6} height={h * 6} title="{html.escape(fname)}">'
                         f'<img src="{p.name}" width={w} height={h}>')
        for n in (notes or {}).get(s.name, []):
            parts.append(f"<p class={'bad' if 'FAIL' in n else 'ok'}>{html.escape(n)}</p>")
        parts.append("</div>")
    out.write_text("\n".join(parts))
    return out
