#!/usr/bin/env python3
"""README media for the public mirror: hero.gif, flutter.png, egg_line.png, aim.png, ricochet.png.

Run it from a romforge tree (or a ./rf export of it) with the hack built (pitcher frames on, map switch off, ground pound in):

    ./rf build yoshi_unleashed
    .venv/bin/python hacks/yoshi_unleashed/tests/media/capture.py <out dir> [shot ...]

Each shot is one cold boot of tests/media/capture.lua through `./rf test <hack> <script>` (core/rf/cli.py `test`
-> core/rf/testrun.py run_script: MesenCE --testRunner under xvfb; env RF_MEDIA_SHOT / RF_MEDIA_OUT are inherited by
the Lua script, as run_script copies os.environ). The Lua side saves every NEW picture (the runner repeats pictures:
see the header of capture.lua) as <work>/<shot>/<game frame>.png with <shot>/marks.txt; this script picks the frames
by those marks (PICK below, offsets in game frames after a mark) and scales with nearest-neighbour (Pillow).
Output: STILL_SCALE x for the PNGs, GIF_SCALE x for hero.gif (looping, shared palette, size checked against GIF_MAX).
"""
import os
import subprocess
import sys
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]                      # <repo>/hacks/<hack>/tests/media -> <repo>
HACK = HERE.parents[1].name
STILL_SCALE, GIF_SCALE = 3, 2
GIF_MAX = 5 * 1024 * 1024

# shot -> (name of the mark, game frames after it, output file); the nearest picture at or after is used
PICK = {
    "flutter": ("kick", 24, "flutter.png"),
    "line": ("walked", -6, "egg_line.png"),
    "aim": ("aim", 16, "aim.png"),
    "ricochet": ("throw", 8, "ricochet.png"),
}
ALL = ["flutter", "line", "aim", "ricochet", "hero"]


def capture(shot: str, work: Path) -> None:
    env = dict(os.environ, RF_MEDIA_SHOT=shot, RF_MEDIA_OUT=str(work))
    cmd = ["./rf", "test", HACK, str(HERE / "capture.lua")]
    r = subprocess.run(cmd, cwd=ROOT, env=env, capture_output=True, text=True)
    if "PASS=1" not in r.stdout:
        sys.exit(f"{shot}: capture failed\n{r.stdout[-2000:]}\n{r.stderr[-1000:]}")


def frames(work: Path, shot: str) -> list[tuple[int, Path]]:
    return sorted((int(p.stem), p) for p in (work / shot).glob("*.png"))


def marks(work: Path, shot: str) -> dict[str, int]:
    m = {}
    for line in (work / shot / "marks.txt").read_text().splitlines():
        f, name, *_ = line.split()
        m.setdefault(name, int(f))
    return m


def still(work: Path, out: Path, shot: str) -> Path:
    mark, off, name = PICK[shot]
    fs = frames(work, shot)
    want = marks(work, shot)[mark] + off if mark in marks(work, shot) else fs[-1][0] + off
    n, p = next(((n, p) for n, p in fs if n >= want), fs[-1])
    im = Image.open(p).convert("RGB")
    im = im.resize((im.width * STILL_SCALE, im.height * STILL_SCALE), Image.NEAREST)
    im.save(out / name, optimize=True)
    print(f"{name}: game frame {n} ({mark} {off:+d}) {im.size}")
    return out / name


def gif(work: Path, out: Path, fps_cap: int = 30) -> Path:
    fs = frames(work, "hero")
    ims = [Image.open(p).convert("RGB") for _, p in fs]
    # a picture lasts until the next one: game frames at 60 Hz, GIF delays are whole 10 ms
    t = [round(n * 100 / 60) for n, _ in fs]
    dur = [max(1, t[i + 1] - t[i]) * 10 for i in range(len(t) - 1)] + [1200]
    ims = [im.resize((im.width * GIF_SCALE, im.height * GIF_SCALE), Image.NEAREST) for im in ims]
    # one palette for the whole clip, no dithering: flat colours stay flat and the frame diffs stay small
    pal = Image.new("RGB", (ims[0].width, ims[0].height * 8))
    for i, k in enumerate(range(0, len(ims), max(1, len(ims) // 8))[:8]):
        pal.paste(ims[k], (0, i * ims[0].height))
    pal = pal.quantize(colors=128, method=Image.MEDIANCUT, dither=Image.NONE)
    q = [im.quantize(palette=pal, dither=Image.NONE) for im in ims]
    path = out / "hero.gif"
    q[0].save(path, save_all=True, append_images=q[1:], duration=dur, loop=0, optimize=False, disposal=1)
    print(f"hero.gif: {len(q)} pictures, {sum(dur) / 1000:.1f} s, {ims[0].size}, {path.stat().st_size / 1e6:.2f} MB")
    return path


def main() -> None:
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    out = Path(args[0]).resolve()
    shots = args[1:] or ALL
    out.mkdir(parents=True, exist_ok=True)
    work = ROOT / "hacks" / HACK / "build" / "media"          # gitignored scratch: every picture of every shot
    for s in shots:
        capture(s, work)
        gif(work, out) if s == "hero" else still(work, out, s)
    if (out / "hero.gif").exists() and (out / "hero.gif").stat().st_size > GIF_MAX:
        sys.exit("hero.gif is over 5 MB: lower GIF_SCALE or the palette")


if __name__ == "__main__":
    main()
