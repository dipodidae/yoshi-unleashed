"""`./rf level render`: the emulator-truth level picture (Level Lab v0, packs/smw/LEVELLAB.md "Render").

Pipeline: level (YAML, .mwl or a level number) -> Lunar Magic -ImportLevel into a copy of the work ROM (a hack's
built ROM with --hack, else the cached SA-1 base) -> MesenCE headless runs packs/smw/lua/render.lua (enter the level
from power-on, freeze, pan the camera, one screenshot per 256x224 view, dump the level tile buffer) -> stitch ->
overlays (render.py: collision from the Map16 tiles in RAM, sprites and exits from the YAML, entrances) -> PNG.
"""
from __future__ import annotations

import shutil
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

from PIL import Image

from .render import (PACK, ROOT, Capture, acts_table, diff_image, draw_overlays, legend, sprite_boxes, stitch)

# ---------------------------------------------------------------------------------------------- emulator

def run_emulator(rom: Path, level: int, out: Path, entrances: list[int] = (), timeout: int = 120,
                 shots: bool = True) -> Capture:
    """MesenCE headless (core/rf/testrun.py run_script: always --testRunner via headless()) on render.lua."""
    sys.path.insert(0, str(ROOT / "core"))
    from rf import testrun
    from rf.paths import LUA_DIR
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    env = dict(RF_ROOT=str(ROOT), RF_LUA=str(LUA_DIR), RF_PACK_DIR=str(PACK), RF_HACK_DIR=str(out),
               RF_OUT=str(out), RF_LEVEL=f"{level:X}", RF_ENTRANCES=",".join(f"{e:X}" for e in entrances),
               RF_NO_SHOTS="" if shots else "1")
    rc, stdout, stderr, timed_out, secs = testrun.run_script(
        rom, PACK / "lua" / "render.lua", out, timeout, env, out, extra=["--snes.hideBgLayer3=true"])
    (out / "stdout.txt").write_text(stdout)
    (out / "stderr.txt").write_text(stderr)
    if timed_out or rc != 0 or "RF_RESULT: PASS" not in stdout:
        tail = "\n".join((stdout + stderr).strip().splitlines()[-8:])
        raise RuntimeError(f"render of level {level:03X} failed (exit {rc}{', timeout' if timed_out else ''}):\n{tail}")
    cap = Capture.load(out)
    cap.info["seconds"] = round(secs, 1)
    return cap


def picture(cap: Capture) -> Image.Image:
    return stitch([(Image.open(cap.dir / f"shot_{n:03d}.png"), x, y) for n, x, y in cap.shots], cap.width, cap.height)


# ---------------------------------------------------------------------------------------------- orchestration

@dataclass
class Source:
    level: int
    yaml: dict | None          # parsed YAML (overlays), or None
    mwl: bytes | None          # what to import, or None (render the level already in the ROM)


def level_dict(lv) -> dict:
    """The parts of a levellab Level the overlays read (same shape as the YAML)."""
    return {"header": lv.header, "layer1": lv.layer1, "sprites": lv.sprites, "entrances": lv.entrances}


def load_source(arg: str) -> Source:
    from . import mwl, yamlio
    p = Path(arg)
    if p.suffix in (".yaml", ".yml"):
        lv = yamlio.loads(p.read_text())
        return Source(lv.number, level_dict(lv), mwl.encode(lv))
    if p.suffix == ".mwl":
        b = p.read_bytes()
        return Source(mwl.decode(b).number, level_dict(mwl.decode(b)), b)
    try:
        return Source(int(arg, 16), None, None)
    except ValueError:
        raise SystemExit(f"render: {arg!r} is not a .yaml, a .mwl or a hex level number")


def work_rom(hack: str | None, out: Path) -> tuple[Path, bytes]:
    """A headered copy (for LM) of the hack's built ROM or the SA-1 base in `out`, with LM's restore file."""
    sys.path.insert(0, str(ROOT / "core"))
    from rf.pack import load_pack
    from . import lm
    pack = load_pack("smw")
    vanilla = pack.verify_rom()
    out.mkdir(parents=True, exist_ok=True)
    rom = out / "work.smc"
    if hack:
        from rf.hack import load_hack
        h = load_hack(hack)
        if not h.rom.exists():
            raise SystemExit(f"{h.rom} missing: run ./rf build {hack}")
        rom.write_bytes(bytes(lm.HEADER) + h.rom.read_bytes())
    else:
        from rf import smw
        shutil.copyfile(smw.ensure_base(pack) / "base.smc", rom)
    lm.ensure_restore(rom, vanilla)
    return rom, vanilla


def prepare(src: Source, hack: str | None, out: Path) -> tuple[Path, dict]:
    """Import the level (if any) into a work ROM; returns (headerless ROM for MesenCE, YAML dict for overlays)."""
    from . import lm, mwl
    rom, _ = work_rom(hack, out)
    if src.mwl is not None:
        f = out / f"import {src.level:03X}.mwl"
        f.write_bytes(src.mwl)
        lm.import_level(rom, f, src.level)
    level = src.yaml
    if level is None:
        f = out / f"export {src.level:03X}.mwl"
        lm.export_level(rom, f, src.level)
        level = level_dict(mwl.decode(f.read_bytes()))
    data = rom.read_bytes()
    plain = out / "render.sfc"
    plain.write_bytes(data[lm.HEADER:] if len(data) % 0x8000 == lm.HEADER else data)
    return plain, level


def tileset_of(level: dict) -> int:
    from . import objects
    return objects.tileset_of((level.get("header") or {}).get("fg_bg_gfx", 0))


def render_one(arg: str, hack: str | None, work: Path) -> tuple[Image.Image, Capture, dict, bytes]:
    src = load_source(arg)
    rom, level = prepare(src, hack, work)
    ents = [e["id"] for e in (level.get("entrances") or {}).get("list") or [] if "id" in e]
    cap = run_emulator(rom, src.level, work / "capture", ents)
    return picture(cap), cap, level, rom.read_bytes()


def main(a) -> None:
    t0 = time.monotonic()
    layers = {s.strip() for s in (a.overlay or "").split(",") if s.strip()}
    bad = layers - {"collision", "sprites", "entrances", "reach"}
    if bad:
        raise SystemExit(f"--overlay: unknown {', '.join(sorted(bad))} (known: collision, sprites, entrances, reach)")
    base = PACK / "build" / "render"
    name = Path(a.level).stem.replace(" ", "_")
    jobs = [(a.level, base / name)] + ([(a.diff, base / (name + "-old"))] if a.diff else [])
    with ThreadPoolExecutor(max_workers=len(jobs)) as ex:      # the diff's two renders run side by side
        results = list(ex.map(lambda j: render_one(j[0], a.hack, j[1]), jobs))
    img, cap, level, rom = results[0]
    table = acts_table(rom)
    ts = tileset_of(level)
    res = draw_overlays(img, cap, level, layers, table, ts)
    if "reach" in layers:     # reachability on the same tile buffer (reach_run.py)
        from . import reach_run
        cfg, model = reach_run.hack_config(a.hack, getattr(a, "charges", False), getattr(a, "coil", None) or [])
        r = reach_run.analyse(cap, level, table, ts, cfg, model)
        for ln in reach_run.report(r, cfg):
            print(ln)
        reach_run.draw(res["image"], r)
    out_img = legend(res["image"], res.get("collision")) if "collision" in layers else res["image"]
    if a.diff:
        old_img, old_cap, old_level, old_rom = results[1]
        old = draw_overlays(old_img, old_cap, old_level, layers, acts_table(old_rom), tileset_of(old_level))["image"]
        out_img, stats = diff_image(old, res["image"], old_cap.grid(), cap.grid(),
                                    sprite_boxes(old_level, old_cap.vertical), sprite_boxes(level, cap.vertical))
        print(f"diff: {stats['tiles_changed']} tiles changed, {stats['sprites_removed']} sprites removed, "
              f"{stats['sprites_added']} added")
    out = Path(a.out) if a.out else base / f"{name}.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    out_img.convert("RGB").save(out)
    print(f"level {load_source(a.level).level:03X}: {cap.width}x{cap.height} px, {len(cap.shots)} shots, "
          f"{'vertical' if cap.vertical else 'horizontal'}; emulator {cap.info['seconds']}s, "
          f"total {time.monotonic() - t0:.1f}s")
    print(f"wrote {out}")
