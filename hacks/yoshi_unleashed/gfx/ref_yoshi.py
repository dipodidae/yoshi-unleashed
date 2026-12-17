"""Green Yoshi's vanilla frames, read from the human's ROM, as the starting point of the pitcher frames
(design/eggs.md "Hold and throw"; gfx/src/yoshi_pitch.md), and the review of those frames.

    .venv/bin/python hacks/yoshi_unleashed/gfx/ref_yoshi.py          # extract + reference sheets
    ./rf test yoshi_unleashed gfx/ref_rider.lua                       # optional: caped Mario on Yoshi, for the review
    .venv/bin/python hacks/yoshi_unleashed/gfx/ref_yoshi.py review   # review sheet + GIFs of gfx/src/yoshi_pitch_*.png

Raw ROM pixels go only to the gitignored build/ref/yoshi/ and build/review/ (AGENTS.md "Legal"); this file holds no
ROM bytes. Addresses are SMWDisX labels read from vendor/smw/SMWDisX/SMW_U.sym; file:line under vendor/smw/SMWDisX/.

- GFX33 (LC_LZ2, decompressor CODE_00B8DE bank_00.asm:6294-6413; US copy offsets are big-endian, :6383-6390) is
  unpacked at boot into $7E2000 and its 3bpp tiles widened to 4bpp (plane 3 = 0) into AnimatedTiles $7E7D00-$7EACFF
  (CODE_00B888, :6250-6291; rammap.asm:2092-2093). Yoshi's sheet is the part at $7E8500 (AnimatedTiles + $800).
- HandleOffYoshi turns Yoshi's OAM tile T into the DMA sources $8500 + T*32 (top row) and +$200 (bottom row)
  (bank_01.asm:14858-14894), so a 16x16 block T is sheet tiles T, T+1, T+16, T+17 of a 16-tile-wide sheet.
- Frame f (the ridden frame $1602): head tile SprTilemap[SprTilemapOffset[$35] + YoshiHeadTiles[f]], body tile
  ... + YoshiBodyTiles[f] (bank_01.asm:3795-3840, :14810-14816, :4148-4160); the head is drawn at
  (x + YoshiHeadDispX[f (+13 facing left)], y + YoshiPositionY[f] + YoshiHeadDispY[f]), the body at
  (x, y + YoshiPositionY[f] + 16) (CODE_01EF18, :14933-14998; tables :14818-14836). The tiles are stored facing
  left: facing right (157C = 0) sets the X flip (SubSprGfx2Entry1, :4166-4171).
- Green Yoshi is OBJ palette 5 (attribute $0A, CGRAM $D0-$DF): colour 1 white $7FFF (LoadPalette, bank_00.asm:
  5601-5604), colours 2-7 StandardColors row $D (:5614-5622: rows 4-D, 6 colours each); a 3bpp file uses 0-7.
- The egg (for the review only): GFX13 (GFXFilesLow/High/Bank, :6415-6571) tiles 0,1,16,17 = OBJ $100/$101/$110/
  $111 in SP3, the 16x16 sprite $2C draws (design/eggs.md "Egg art"), widened with plane 3 = 0 (UploadGFXFile, :5410-5478).
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

HACK = Path(__file__).resolve().parents[1]
ROOT = HACK.parents[1]
sys.path.insert(0, str(ROOT / "core"))

from PIL import Image, ImageDraw  # noqa: E402

from rf.addr import lorom_to_pc  # noqa: E402
from rf.pack import load_pack  # noqa: E402

SYM = ROOT / "vendor/smw/SMWDisX/SMW_U.sym"
REF = HACK / "build/ref/yoshi"
REVIEW = HACK / "build/review"
YOSHI_SPRITE = 0x35
ANIMATED_TILES = 0x7D00          # rammap.asm:2093, offset in bank $7E
YOSHI_SHEET = 0x8500             # bank_01.asm:14878
SHEET_TILES = 96                 # 6 rows: every tile the frames use (blocks up to $42 + $11)
FRAMES = 13                      # YoshiHeadTiles has 13 entries (bank_01.asm:14810-14812)
NAMES = {0: "stand / walk 3", 1: "walk 2", 2: "walk 1 / fall", 3: "turn", 4: "duck", 5: "rise", 6: "tongue up",
         7: "tongue", 8: "pipe", 9: "pipe", 10: "(no head)", 11: "(no head)", 12: ""}


def symbols() -> dict[str, int]:
    out = {}
    for line in SYM.read_text(errors="replace").splitlines():
        parts = line.split()
        if len(parts) == 2 and not line.startswith(";"):
            out[parts[1]] = int(parts[0], 16)
    return out


def lz2(rom: bytes, addr: int) -> bytes:
    """LC_LZ2 as CODE_00B8DE unpacks it (US: copy offsets big-endian)."""
    p, out = lorom_to_pc(addr), bytearray()
    while True:
        h = rom[p]; p += 1
        if h == 0xFF:
            return bytes(out)
        if h & 0xE0 == 0xE0:
            cmd, n = (h << 3) & 0xE0, ((h & 3) << 8 | rom[p]) + 1; p += 1
        else:
            cmd, n = h & 0xE0, (h & 0x1F) + 1
        if cmd == 0x00:
            out += rom[p:p + n]; p += n
        elif cmd == 0x20:
            out += bytes([rom[p]]) * n; p += 1
        elif cmd == 0x40:
            a, b = rom[p], rom[p + 1]; p += 2
            out += bytes(a if i % 2 == 0 else b for i in range(n))
        elif cmd == 0x60:
            v = rom[p]; p += 1
            out += bytes((v + i) & 0xFF for i in range(n))
        else:
            src = rom[p] << 8 | rom[p + 1]; p += 2
            for i in range(n):
                out.append(out[src + i])


def widen(data3: bytes) -> bytes:
    """3bpp tiles (24 bytes) -> 4bpp (32 bytes) with plane 3 = 0, as CODE_00B888 and UploadGFXFile (_A = 0) do."""
    out = bytearray()
    for t in range(len(data3) // 24):
        d = data3[t * 24:(t + 1) * 24]
        out += d[:16] + bytes(b for r in range(8) for b in (d[16 + r], 0))
    return bytes(out)


def tile_pixels(data4: bytes, t: int) -> list[list[int]]:
    d = data4[t * 32:(t + 1) * 32]
    rows = []
    for y in range(8):
        p0, p1, p2, p3 = d[2 * y], d[2 * y + 1], d[16 + 2 * y], d[17 + 2 * y]
        rows.append([((p0 >> (7 - x)) & 1) | (((p1 >> (7 - x)) & 1) << 1) | (((p2 >> (7 - x)) & 1) << 2)
                     | (((p3 >> (7 - x)) & 1) << 3) for x in range(8)])
    return rows


def block(data4: bytes, t: int, base: int = 0) -> list[list[int]]:
    """16x16 block T of a 16-tile-wide sheet: tiles T, T+1, T+16, T+17."""
    q = [tile_pixels(data4, base + t + o) for o in (0, 1, 16, 17)]
    return [q[0][y] + q[1][y] for y in range(8)] + [q[2][y] + q[3][y] for y in range(8)]


def bgr15(w: int) -> tuple[int, int, int]:
    return tuple(((w >> s) & 31) * 255 // 31 for s in (0, 5, 10))


def green_palette(rom: bytes, sym: dict[str, int]) -> list[tuple[int, int, int]]:
    """CGRAM $D1-$D7: white, then StandardColors row $D (row 4 is the table's first)."""
    base = lorom_to_pc(sym["StandardColors"]) + (0xD - 4) * 12
    words = [0x7FFF] + [rom[base + 2 * i] | rom[base + 2 * i + 1] << 8 for i in range(6)]
    return [bgr15(w) for w in words]


def indexed_png(grid: list[list[int]], pal: list[tuple[int, int, int]], path: Path) -> None:
    img = Image.new("P", (len(grid[0]), len(grid)))
    flat = [(255, 0, 255)] + list(pal)
    img.putpalette([c for rgb in flat for c in rgb] + [0] * (768 - 3 * len(flat)))   # full palette (CORE-020)
    img.putdata([v for row in grid for v in row])
    img.save(path, transparency=0)


def rgba(grid: list[list[int]], pal: list[tuple[int, int, int]]) -> Image.Image:
    img = Image.new("RGBA", (len(grid[0]), len(grid)), (0, 0, 0, 0))
    px = img.load()
    for y, row in enumerate(grid):
        for x, v in enumerate(row):
            if v:
                px[x, y] = pal[v - 1] + (255,)
    return img


def mirror(grid):
    return [row[::-1] for row in grid]


def extract() -> dict:
    sym = symbols()
    rom = load_pack("smw").verify_rom()
    r = lambda label, i=0: rom[lorom_to_pc(sym[label] + i)]          # noqa: E731
    s8 = lambda v: v - 256 if v >= 128 else v                         # noqa: E731

    gfx33 = lz2(rom, sym["GFX33"])
    if len(gfx33) < 0x2400:
        raise SystemExit(f"GFX33 unpacked to {len(gfx33)} bytes; CODE_00B888 widens $2400")
    wide = widen(gfx33[:0x2400])
    sheet = wide[YOSHI_SHEET - ANIMATED_TILES:]
    pal = green_palette(rom, sym)

    REF.mkdir(parents=True, exist_ok=True)
    (REF / "yoshi_sheet.4bpp").write_bytes(sheet[:SHEET_TILES * 32])
    grid = [[0] * 128 for _ in range(8 * SHEET_TILES // 16)]
    for t in range(SHEET_TILES):
        for y, row in enumerate(tile_pixels(sheet, t)):
            grid[(t // 16) * 8 + y][(t % 16) * 8:(t % 16) * 8 + 8] = row
    indexed_png(grid, pal, REF / "yoshi_sheet.png")

    tm_off = r("SprTilemapOffset", YOSHI_SPRITE)
    frames = []
    for f in range(FRAMES):
        ht, bt = r("YoshiHeadTiles", f), r("YoshiBodyTiles", f)
        head = r("SprTilemap", (tm_off + ht) & 0xFF)           # 8-bit ADC (bank_01.asm:4154-4159)
        body = r("SprTilemap", (tm_off + bt) & 0xFF)
        fr = dict(frame=f, name=NAMES.get(f, ""), head_tile=head, body_tile=body,
                  head_src=YOSHI_SHEET + head * 32, body_src=YOSHI_SHEET + body * 32,
                  head_dx_right=s8(r("YoshiHeadDispX", f)), head_dx_left=s8(r("YoshiHeadDispX", f + 13)),
                  head_dy=r("YoshiHeadDispY", f), pos_y=r("YoshiPositionY", f))
        frames.append(fr)
        indexed_png(block(sheet, head), pal, REF / f"head_{head:02X}.png")
        indexed_png(block(sheet, body), pal, REF / f"body_{body:02X}.png")

    gfx13 = widen(lz2(rom, r("GFXFilesBank", 0x13) << 16 | r("GFXFilesHigh", 0x13) << 8 | r("GFXFilesLow", 0x13)))
    indexed_png(block(gfx13, 0), pal, REF / "egg_green.png")

    meta = dict(palette=["#%02x%02x%02x" % c for c in pal], walk_frames=[r("YoshiWalkFrames", i) for i in range(3)],
                frames=frames)
    (REF / "frames.json").write_text(json.dumps(meta, indent=1))
    reference_sheet(sheet, pal, frames)
    return meta


def compose(head, body, dx, dy, pos_y=0, facing="right"):
    """Yoshi as the game places him, sprite position = (16, 24) on a 48x56 canvas: list of (img, x, y)."""
    if facing == "right":
        head, body = mirror(head), mirror(body)
    return [(body, 16, 24 + pos_y + 16), (head, 16 + dx, 24 + pos_y + dy)]


def paste(canvas: Image.Image, parts, pal, scale=1):
    for grid, x, y in parts:
        im = rgba(grid, pal)
        if scale != 1:
            im = im.resize((im.width * scale, im.height * scale), Image.NEAREST)
        canvas.alpha_composite(im, (x * scale, y * scale))


def reference_sheet(sheet: bytes, pal, frames) -> Path:
    REVIEW.mkdir(parents=True, exist_ok=True)
    s, cw, ch = 4, 48, 56
    img = Image.new("RGBA", (16 + len(frames) * (cw * s + 8), 40 + ch * s + ch + 40), (40, 40, 48, 255))
    d = ImageDraw.Draw(img)
    d.text((8, 4), "green Yoshi, vanilla frames 0-12 facing right (4x above, 1x below); + = sprite position", fill="white")
    for i, fr in enumerate(frames):
        x0 = 8 + i * (cw * s + 8)
        cell = Image.new("RGBA", (cw * s, ch * s), (92, 148, 252, 255))
        if fr["frame"] in (10, 11):
            parts = compose([[0] * 16] * 16, block(sheet, fr["body_tile"]), 0, 0, fr["pos_y"])
        else:
            parts = compose(block(sheet, fr["head_tile"]), block(sheet, fr["body_tile"]), fr["head_dx_right"],
                            fr["head_dy"], fr["pos_y"])
        paste(cell, parts, pal, s)
        dc = ImageDraw.Draw(cell)
        dc.line([(16 * s - 6, 24 * s), (16 * s + 6, 24 * s)], fill="red")
        dc.line([(16 * s, 24 * s - 6), (16 * s, 24 * s + 6)], fill="red")
        img.alpha_composite(cell, (x0, 36))
        small = Image.new("RGBA", (cw, ch), (92, 148, 252, 255))
        paste(small, parts, pal, 1)
        img.alpha_composite(small, (x0, 40 + ch * s))
        d.text((x0, 20), f"{fr['frame']}: {fr['name']}", fill="white")
        d.text((x0, 44 + ch * s + ch), f"h${fr['head_tile']:02X} b${fr['body_tile']:02X} dx{fr['head_dx_right']} "
               f"dy{fr['head_dy']} py{fr['pos_y']}", fill="white")
    out = REVIEW / "yoshi_vanilla_frames.png"
    img.save(out)
    big = Image.new("RGBA", (128 * 6, 48 * 6), (92, 148, 252, 255))
    grid = [[0] * 128 for _ in range(48)]
    for t in range(SHEET_TILES):
        for y, row in enumerate(tile_pixels(sheet, t)):
            grid[(t // 16) * 8 + y][(t % 16) * 8:(t % 16) * 8 + 8] = row
    paste(big, [(grid, 0, 0)], pal, 6)
    bd = ImageDraw.Draw(big)
    for t in range(0, 16, 2):
        for row in range(0, 6, 2):
            bd.text((t * 48 + 2, row * 48 + 1), f"{row * 16 + t:02X}", fill="black")
    big.save(REVIEW / "yoshi_vanilla_sheet.png")
    return out


PITCH = ["reach", "set", "swing", "release", "follow"]
# the egg's top-left from Yoshi's sprite position, facing right (gfx/src/yoshi_pitch.md "The egg"); the first line egg
# sits 16.5 px behind him on his body row (design/eggs.md "The line")
EGG_AT = {"reach": (8, -11), "set": (8, -11), "swing": (12, -15), "release": (20, -14), "follow": (28, -6)}
LINE_EGG = (-17, 16)
RIDER = HACK / "build/test-results/ref_rider"   # gfx/ref_rider.lua: OAM/VRAM/CGRAM with caped Mario on Yoshi
W, H, OX, OY = 60, 66, 22, 30                   # review canvas; Yoshi's sprite position at (OX, OY)
SKY = (92, 148, 252, 255)


def pitch_frames(pal) -> dict[str, tuple[list, list]]:
    """gfx/src/yoshi_pitch_<frame>.png (stored facing left, exact palette colours) -> (head, body) facing right."""
    index = {c: i + 1 for i, c in enumerate(pal)}
    out = {}
    for f in PITCH:
        im = Image.open(HACK / "gfx/src" / f"yoshi_pitch_{f}.png").convert("RGBA")
        g = [[0 if im.getpixel((x, y))[3] == 0 else index[im.getpixel((x, y))[:3]] for x in range(32)] for y in range(16)]
        out[f] = (mirror([r[:16] for r in g]), mirror([r[16:] for r in g]))
    return out


def rider(name: str = "ride_right"):
    """Mario's OAM tiles ($00 top, $02 bottom, $04 cape) of the rider dump around Yoshi, or None without a dump."""
    files = [RIDER / f"{name}.{e}" for e in ("oam", "vram", "cgram", "txt")]
    if not all(p.exists() for p in files):
        return None
    oam, vram, cg = (p.read_bytes() for p in files[:3])
    st = dict(line.split("=") for line in files[3].read_text().split())
    yoshi = [k for k in range(128) if oam[4 * k + 2] == 0x08 and not oam[4 * k + 3] & 1 and oam[4 * k + 1] < 0xE0]
    if not yoshi:
        return None
    k = yoshi[0]
    sx, sy = oam[4 * k], oam[4 * k + 1] - 16                                                # his sprite position
    img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    for k in reversed(range(128)):
        x, y, t, a = oam[4 * k:4 * k + 4]
        hi = (oam[512 + k // 4] >> (2 * (k % 4))) & 3
        x = x | (hi & 1) << 8
        x = x - 512 if x >= 256 else x
        if t not in (0x00, 0x02, 0x04) or a & 1 or y >= 0xE0 or not hi & 2:
            continue
        q = [tile_pixels(vram[0xC000:], t + o) for o in (0, 1, 16, 17)]
        g = [q[0][r] + q[1][r] for r in range(8)] + [q[2][r] + q[3][r] for r in range(8)]
        g = mirror(g) if a & 0x40 else g
        row = 8 + ((a >> 1) & 7)
        for yy, rr in enumerate(g):
            for xx, v in enumerate(rr):
                px, py = x - sx + OX + xx, y - sy + OY + yy
                if v and 0 <= px < W and 0 <= py < H:
                    w = cg[2 * (row * 16 + v)] | cg[2 * (row * 16 + v) + 1] << 8
                    img.putpixel((px, py), bgr15(w) + (255,))
    return img if st.get("yoshi_dir") == "0" else None


def scene(pal, egg, head, body, egg_xy, hx=10, hy=0, py=0, mario=None):
    """Yoshi facing right (head at (hx, hy), the frame's YoshiPositionY py), the egg behind him, Mario in front."""
    c = Image.new("RGBA", (W, H), SKY)
    if egg_xy:
        c.alpha_composite(rgba(egg, pal), (OX + round(egg_xy[0]), OY + round(egg_xy[1]) + py))
    c.alpha_composite(rgba(body, pal), (OX, OY + 16 + py))
    c.alpha_composite(rgba(head, pal), (OX + hx, OY + hy + py))
    if mario is not None:
        c.alpha_composite(mario, (0, py))
    return c


def throw(pal, egg, frames, stand, aim_deg=30):
    """The aim and throw at 60 fps as (label, head, body, egg) from design/eggs.md's timing: WINDUP 5 (reach on its
    last 3; the egg half the way up each frame), AIM (set; 12 frames here), THROW 4 (set on the press frame, swing 2,
    release 1), the launch and RECOVER (follow for 6, the egg flying at 7.9 px a frame), then his vanilla stand."""
    seq = [("stand", *stand, LINE_EGG)] * 10
    pos = LINE_EGG
    for i in range(5):
        pos = EGG_AT["set"] if i == 4 else ((pos[0] + EGG_AT["set"][0]) / 2, (pos[1] + EGG_AT["set"][1]) / 2)
        seq.append(("reach", *frames["reach"], pos) if i >= 2 else ("windup", *stand, pos))
    seq += [("set", *frames["set"], EGG_AT["set"])] * 13
    seq += [("swing", *frames["swing"], EGG_AT["swing"])] * 2 + [("release", *frames["release"], EGG_AT["release"])]
    x, y = EGG_AT["follow"]
    for _ in range(6):
        seq.append(("follow", *frames["follow"], (x, y)))
        x, y = x + 7.9 * math.cos(math.radians(aim_deg)), y - 7.9 * math.sin(math.radians(aim_deg))
    return seq + [("stand", *stand, None)] * 20


def review() -> list[Path]:
    """build/review/yoshi_pitch_review.png (4x: vanilla stand + the 5 frames standing with Mario and the egg, alone,
    over his walking legs; 1x below), yoshi_pitch_throw.gif (60 fps), _slow.gif (1/4 speed), _strip.png."""
    meta = json.loads((REF / "frames.json").read_text())
    pal = [tuple(int(h[i:i + 2], 16) for i in (1, 3, 5)) for h in meta["palette"]]
    sheet = (REF / "yoshi_sheet.4bpp").read_bytes()
    egg = [list(r) for r in _png_grid(REF / "egg_green.png")]
    stand = (mirror(block(sheet, 0x00)), mirror(block(sheet, 0x02)))
    walk = mirror(block(sheet, 0x0A))                     # walking frame 2: head (10, 1), YoshiPositionY 1
    frames = pitch_frames(pal)
    mario = rider()
    cols = [("vanilla stand", *stand, None)] + [(f, *frames[f], EGG_AT[f]) for f in PITCH]
    rows = [("with Mario", lambda h, b, e: scene(pal, egg, h, b, e, mario=mario)),
            ("alone", lambda h, b, e: scene(pal, egg, h, b, e)),
            ("walking: head only", lambda h, b, e: scene(pal, egg, h, walk, e, 10, 1, 1, mario=mario))]
    s = 4
    img = Image.new("RGBA", (12 + len(cols) * (W * s + 12), 24 + len(rows) * (H * s + 22) + H + 30), (40, 40, 48, 255))
    d = ImageDraw.Draw(img)
    for r, (rl, fn) in enumerate(rows):
        for c, (label, h, b, e) in enumerate(cols):
            x0, y0 = 12 + c * (W * s + 12), 24 + r * (H * s + 22)
            img.alpha_composite(fn(h, b, e).resize((W * s, H * s), Image.NEAREST), (x0, y0 + 14))
            d.text((x0, y0), f"{label} - {rl}", fill="white")
    y1 = 24 + len(rows) * (H * s + 22)
    d.text((12, y1), "1x (game scale), with Mario:", fill="white")
    for c, (label, h, b, e) in enumerate(cols):
        img.alpha_composite(rows[0][1](h, b, e), (12 + c * (W * s + 12), y1 + 16))
    REVIEW.mkdir(parents=True, exist_ok=True)
    out = [REVIEW / "yoshi_pitch_review.png", REVIEW / "yoshi_pitch_throw.gif", REVIEW / "yoshi_pitch_throw_slow.gif",
           REVIEW / "yoshi_pitch_strip.png"]
    img.save(out[0])
    seq = throw(pal, egg, frames, stand)
    pics = [scene(pal, egg, h, b, e, mario=mario) for _, h, b, e in seq]
    big = [p.resize((W * 4, H * 4), Image.NEAREST).convert("RGB") for p in pics]
    big[0].save(out[1], save_all=True, append_images=big[1:], duration=20, loop=0)     # 2 cs: the fastest GIF delay
    big[0].save(out[2], save_all=True, append_images=big[1:], duration=80, loop=0)
    keep = [i for i in range(len(seq)) if i == 0 or seq[i][0] != seq[i - 1][0] or seq[i][0] in ("reach", "follow")]
    keep = [i for i in keep if i < len(seq) - 19]
    st = Image.new("RGBA", (6 + len(keep) * (W * 3 + 6), H * 3 + 26), (40, 40, 48, 255))
    sd = ImageDraw.Draw(st)
    for j, i in enumerate(keep):
        st.alpha_composite(pics[i].resize((W * 3, H * 3), Image.NEAREST), (6 + j * (W * 3 + 6), 22))
        sd.text((6 + j * (W * 3 + 6), 4), f"f{i}: {seq[i][0]}", fill="white")
    st.save(out[3])
    return out


def _png_grid(path: Path) -> list[list[int]]:
    im = Image.open(path)
    w, h = im.size
    return [[im.getpixel((x, y)) for x in range(w)] for y in range(h)]


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "review":
        for p in review():
            print(p.relative_to(ROOT))
    else:
        m = extract()
        for fr in m["frames"]:
            print(fr)
        print("palette", m["palette"], "walk", m["walk_frames"])
