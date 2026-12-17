"""`./rf level ...`: Level Lab commands (core/rf/cli.py hands the arguments over unchanged)."""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

import yaml

from . import guard, lm, mwl, yamlio

PACK = Path(__file__).resolve().parents[1]
ROOT = PACK.parents[1]
WORK = PACK / "build" / "work"


def _vanilla() -> bytes:
    sys.path.insert(0, str(ROOT / "core"))
    from rf.pack import load_pack
    return load_pack("smw").verify_rom()


def _vanilla_copy(name: str) -> Path:
    """A fresh, verified copy of roms/smw.sfc under build/work/ (LM adds its header to the copy, never to roms/)."""
    WORK.mkdir(parents=True, exist_ok=True)
    p = WORK / name
    p.write_bytes(_vanilla())
    return p


def _safe_rom(p: str) -> Path:
    rom = Path(p).resolve()
    if (ROOT / "roms") in rom.parents or "build" not in rom.parts:
        raise SystemExit(f"refusing to let Lunar Magic write {rom}: use a copy under a build/ folder")
    return rom


def same_level(a: bytes, b: bytes, ignore_number: bool = False) -> bool:
    """Equal MWL files, ignoring the source-address bytes 4-6 of the layer 1/2 and sprite section headers, which
    LM rewrites on every save and never reads (MWL File Format "Layer 1/2 Data and Sprite Data")."""
    ma, mb = mwl.Mwl.parse(a), mwl.Mwl.parse(b)
    for i, (x, y) in enumerate(zip(ma.sections, mb.sections)):
        if 1 <= i <= 3:
            x, y = x[:4] + x[7:], y[:4] + y[7:]
        if i == 0 and ignore_number:   # level info bytes 0-1: the source level number
            x, y = x[2:], y[2:]
        if x != y:
            return False
    return ma.version == mb.version and len(ma.sections) == len(mb.sections)


def cmd_decode(a):
    text = yamlio.mwl_to_yaml(Path(a.mwl).read_bytes(), source=Path(a.mwl).name)
    _out(a.out, text)


def cmd_encode(a):
    data = yamlio.yaml_to_mwl(Path(a.yaml).read_text())
    if not a.out:
        raise SystemExit("encode: give -o <file.mwl>")
    Path(a.out).write_bytes(data)
    print(f"{a.out}: {len(data)} bytes")


def cmd_export(a):
    rom = _safe_rom(a.rom) if a.rom else _vanilla_copy("export.smc")
    level = int(a.level, 16)
    tmp = WORK / f"level {level:03X}.mwl"
    lm.export_level(rom, tmp, level)
    _out(a.out, yamlio.mwl_to_yaml(tmp.read_bytes(), source=rom.name))


def cmd_import(a):
    rom = _safe_rom(a.rom)
    lv = yamlio.loads(Path(a.yaml).read_text())
    if guard.REF.exists() and guard.is_vanilla_level(lv):
        print("note: this level copies a vanilla level (fine in a ROM, never commit the YAML)", file=sys.stderr)
    data = mwl.encode(lv)
    WORK.mkdir(parents=True, exist_ok=True)
    tmp = WORK / f"import {lv.number:03X}.mwl"
    tmp.write_bytes(data)
    dest = int(a.level, 16) if a.level else None
    lm.ensure_restore(rom, _vanilla())
    print(lm.import_level(rom, tmp, dest).strip())
    if a.verify:
        back = WORK / f"verify {lv.number:03X}.mwl"
        lm.export_level(rom, back, dest if dest is not None else lv.number)
        ok = same_level(back.read_bytes(), data, ignore_number=dest is not None)
        print("re-export matches" if ok else "re-export DIFFERS")
        if not ok:
            raise SystemExit(1)


def cmd_ref(a):
    rom = _vanilla_copy("ref.smc")
    out = guard.REF
    files = lm.export_all(rom, out, jobs=a.jobs)
    print(f"{len(files)} vanilla levels in {out.relative_to(ROOT)} (gitignored: Nintendo content, never commit)")


def cmd_roundtrip(a):
    """The v0 proof: every reference .mwl -> YAML -> .mwl is byte-identical, and the YAML text is stable."""
    files = sorted(guard.REF.glob("*.mwl"))
    if not files:
        raise FileNotFoundError(f"no .mwl in {guard.REF}: run `./rf level ref`")
    bad = []
    for f in files:
        b = f.read_bytes()
        y = yamlio.mwl_to_yaml(b)
        back = yamlio.yaml_to_mwl(y)
        if back != b or yamlio.mwl_to_yaml(back) != y:
            bad.append(f.name)
    print(f"{len(files) - len(bad)}/{len(files)} byte-identical (mwl -> yaml -> mwl)")
    for n in bad:
        print(f"  differs: {n}")
    if bad:
        raise SystemExit(1)


def cmd_check(a):
    if a.hack:                                  # SMW-042 and other play warnings (levellab/lint.py)
        from . import lint
        kinds = lint.screw_kinds(ROOT / "hacks" / a.hack)
        for f in a.yaml:
            for w in lint.scroll_warnings(yaml.safe_load(Path(f).read_text()) or {}, kinds, f):
                print(f"warning: {w}")
    bad = 0
    for f in a.yaml:
        if f.endswith(".ops"):                  # a level patch: our ops only, never a copy (levellab/patch.py)
            from . import patch
            p = patch.parse(Path(f).read_text(), f)
            print(f"{f}: patch of vanilla level {p.level:03X} ({len(p.steps)} steps), no level data")
            continue
        hits = guard.vanilla_matches(Path(f).read_text())
        for h in hits:
            print(f"{f}: copies vanilla level {h['vanilla']} {h['part']} ({h['shared']} placements, {h['share']:.0%})")
        bad += bool(hits)
    if bad:
        raise SystemExit(1)
    print(f"{len(a.yaml)} level(s) original")


def cmd_patch(a):
    """Apply a level patch to the vanilla level from the human's ROM; the YAML goes under a build/ folder only."""
    from . import patch
    f = Path(a.ops)
    lv, lines = patch.build(f)
    for ln in lines:
        print(ln)
    h = patch.hack_of(f)
    out = Path(a.out) if a.out else (ROOT / "hacks" / h / "build" / "levels" / "patched" / f"{f.stem}.yaml" if h
                                     else PACK / "build" / "patched" / f"{f.stem}.yaml")
    print(f"wrote {patch.write_yaml(lv, out)} (vanilla-derived: stays in build/)")


def cmd_reach(a):
    from . import reach_run
    reach_run.main(a)


def cmd_render(a):
    from . import render_run
    render_run.main(a)


def parse_kv(tokens: list[str]) -> dict:
    """k=v tokens -> dict: ints (decimal or 0x hex), true/false, else the string (object/sprite names)."""
    out = {}
    for t in tokens:
        if "=" not in t:
            raise ValueError(f"expected key=value, got {t!r}")
        k, v = t.split("=", 1)
        if v.lower() in ("true", "false", "yes", "no"):
            out[k] = v.lower() in ("true", "yes")
            continue
        try:
            out[k] = int(v, 0)
        except ValueError:
            out[k] = v
    return out


def _load(path: str):
    return yamlio.loads(Path(path).read_text())


def _save(path: str, lv) -> None:
    text = yamlio.dumps(lv, source=Path(path).name)
    if yamlio.dumps(yamlio.loads(text), source=Path(path).name) != text:   # never write a file that drifts
        raise ValueError("internal: YAML does not round-trip after the op")
    Path(path).write_text(text)


OPS = {
    "place": "obj=NAME|spr=NAME x= y= [w= h= type= s= extra= ext=]",
    "delete": "obj=NAME|spr=NAME|kind=obj|spr [x= y= i=]   (every match)",
    "move": "<selector as delete> dx= dy=  |  <selector> to_x= to_y=",
    "fill": "obj=NAME x0= y0= x1= y1= [type=..]   (chunks of 16x16)",
    "clear": "x0= y0= x1= y1= [what=all|objects|sprites]",
    "header": "field=value ...   (primary or secondary header field names; screens=N)",
    "exit": "screen= dest= [secondary=true] [water=true]",
    "entrance": "id= [x= y= screen= action= ...]   (secondary entrance, LDF fields)",
    "main-entrance": "x= y=   (player px, vanilla positions)",
    "background": "stock=0xFFD900   (layer 2 = a BG tilemap already in the ROM, by address)",
}


def run_op(lv, op: str, kv: dict) -> list[str]:
    from . import ops
    if op == "place":
        return ops.place(lv, kv)
    if op == "delete":
        return ops.delete(lv, kv)
    if op == "move":
        to = (kv.pop("to_x"), kv.pop("to_y")) if "to_x" in kv or "to_y" in kv else None
        dx, dy = kv.pop("dx", 0), kv.pop("dy", 0)
        return ops.move(lv, kv, dx, dy, to)
    if op == "fill":
        name = kv.pop("obj")
        return ops.fill(lv, name, kv.pop("x0"), kv.pop("y0"), kv.pop("x1"), kv.pop("y1"), **kv)
    if op == "clear":
        return ops.clear(lv, kv["x0"], kv["y0"], kv["x1"], kv["y1"], kv.get("what", "all"))
    if op == "header":
        return ops.set_header(lv, **kv)
    if op == "exit":
        return ops.set_exit(lv, kv["screen"], kv["dest"], kv.get("secondary", False), kv.get("water", False))
    if op == "entrance":
        return ops.set_entrance(lv, kv.pop("id"), **kv)
    if op == "main-entrance":
        return ops.set_main_entrance(lv, kv["x"], kv["y"])
    if op == "background":
        return ops.set_background(lv, kv["stock"])
    raise ValueError(f"unknown op {op!r}; ops: {', '.join(OPS)}")


def cmd_op(a):
    lv = _load(a.yaml)
    try:
        lines = run_op(lv, a.op, parse_kv(a.args))
    except KeyError as ex:
        raise ValueError(f"{a.op}: missing {ex.args[0]}= ({a.op} {OPS.get(a.op, '')})")
    for ln in lines:
        print(ln)
    if any(not ln.startswith("unchanged") for ln in lines):
        _save(a.yaml, lv)
    else:
        print(f"{a.yaml}: no change")


def cmd_stamp(a):
    from . import stamps
    if a.list or not a.yaml:
        for name, f in stamps.available(a.hack).items():
            d = stamps.load(name, a.hack)
            print(f"{name:14} {d.get('doc', '')}\n{'':14} params {d.get('params')}  ({f.relative_to(stamps.ROOT)})")
        return
    if not a.stamp:
        raise ValueError("stamp: give <file.yaml> <stamp> k=v ... (--list shows the stamps)")
    lv = _load(a.yaml)
    lines = stamps.apply(lv, a.stamp, parse_kv(a.args), a.hack)
    for ln in lines:
        print(ln)
    if any(not ln.startswith("unchanged") for ln in lines):
        _save(a.yaml, lv)
    else:
        print(f"{a.yaml}: no change")


def cmd_arcs(a):
    from . import arcs
    if a.hack:
        hm = arcs.measure_extra(a.hack) if a.measure else arcs.load(arcs.hack_moves_path(a.hack))
        if a.measure:
            print(f"wrote {arcs.hack_moves_path(a.hack).relative_to(arcs.ROOT)}")
        for name, m in hm["extra_moves"].items():
            print(f"{name} (measured on hacks/{a.hack}): launch vy {m['launch_vy']}, peak {m['peak_px']} px at frame "
                  f"{m['peak_frame']}")
            for case, c in m["cases"].items():
                print(f"  {case:14} vx {c['vx']:4} vy0 {c['launch_vy']:4} peak {c['peak_px']:3} px (frame "
                      f"{c['peak_frame']:2}), active {c['active_frames']:2} frames, landed after {c['landed_after']}")
        return
    model = arcs.measure() if a.measure else arcs.load()
    if a.measure:
        print(f"wrote {arcs.ARCS.relative_to(arcs.ROOT)} (emulator {model['measured_how']['emulator_seconds']}s)")
    print(f"{'move':22} {'vx':>5} {'vy0':>5} {'peak px':>8} {'peak f':>6} {'reach@0':>8}  reach px by landing height "
          f"(tiles, -=up)")
    for name, m in model["moves"].items():
        r = m["reach_px_by_tiles"]
        tbl = " ".join(f"{k}:{v}" for k, v in r.items() if int(k) in (-5, -4, -3, -2, -1, 0, 2, 4, 8))
        print(f"{name:22} {m['takeoff_vx']:5} {m['takeoff_vy']:5} {m['peak_px']:8} {m['peak_frame']:6} "
              f"{str(m['reach_same_height_px']):>8}  {tbl}")
    for name, m in model.get("extra_moves", {}).items():
        print(f"{name:22} (estimated) launch vy {m['launch_vy']}, peak {m['peak_px']} px at frame {m['peak_frame']}")
    print(f"gravity: {model['gravity']}")


def cmd_new(a):
    from . import ops
    p = Path(a.yaml)
    if p.exists() and not a.force:
        raise ValueError(f"{p} exists (--force to overwrite)")
    lv = ops.new_level(int(a.level, 16), a.mode, a.screens, int(a.tileset, 0), int(a.sprite_gfx, 0))
    p.parent.mkdir(parents=True, exist_ok=True)
    _save(str(p), lv)
    print(f"wrote {p}: empty {a.mode} level {lv.number:03X}, {a.screens} screens, fg_bg_gfx {a.tileset}")


def _out(path, text):
    if path:
        Path(path).write_text(text)
        print(f"wrote {path}")
    else:
        sys.stdout.write(text)


def main(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(prog="rf level", description="Level Lab: SMW levels as YAML (packs/smw/LEVELLAB.md)")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("decode", help=".mwl -> YAML"); p.add_argument("mwl"); p.add_argument("-o", "--out")
    p.set_defaults(fn=cmd_decode)
    p = sub.add_parser("encode", help="YAML -> .mwl"); p.add_argument("yaml"); p.add_argument("-o", "--out")
    p.set_defaults(fn=cmd_encode)
    p = sub.add_parser("export", help="level from a ROM (default: a copy of roms/smw.sfc) -> YAML via Lunar Magic")
    p.add_argument("level", help="level number, hex (e.g. 105)"); p.add_argument("--rom"); p.add_argument("-o", "--out")
    p.set_defaults(fn=cmd_export)
    p = sub.add_parser("import", help="YAML -> a ROM under build/ via Lunar Magic -ImportLevel")
    p.add_argument("yaml"); p.add_argument("rom"); p.add_argument("--level", help="destination level, hex")
    p.add_argument("--verify", action="store_true", help="re-export and compare with what was imported")
    p.set_defaults(fn=cmd_import)
    p = sub.add_parser("ref", help="export every vanilla level to packs/smw/build/ref/levels/ (for the guard)")
    p.add_argument("--jobs", type=int, default=8); p.set_defaults(fn=cmd_ref)
    p = sub.add_parser("roundtrip", help="prove the codec on every level in packs/smw/build/ref/levels/")
    p.set_defaults(fn=cmd_roundtrip)
    p = sub.add_parser("check", help="fail if a YAML level copies a vanilla level (a .ops patch is fine); --hack: "
                                     "also its play warnings")
    p.add_argument("yaml", nargs="+"); p.add_argument("--hack", help="warn per hacks/<hack>/hack.toml [levellab]")
    p.set_defaults(fn=cmd_check)
    p = sub.add_parser("render", help="emulator-truth PNG of a level (YAML, .mwl or hex number), with overlays")
    p.add_argument("level", help="level.yaml, level.mwl or a hex level number (rendered from the ROM as is)")
    p.add_argument("--hack", help="render in this hack's built ROM (its PIXI sprites, GPS blocks, ExGFX)")
    p.add_argument("--out", "-o", help="output PNG (default packs/smw/build/render/<name>.png)")
    p.add_argument("--overlay", default="", help="comma list: collision,sprites,entrances,reach")
    p.add_argument("--charges", action="store_true", help="reach overlay: resource-aware (Screw charges)")
    p.add_argument("--coil", action="append", help="reach overlay: sprite name that gives a charge (repeatable)")
    p.add_argument("--diff", metavar="OLD", help="also render OLD (yaml/mwl/number) and write old-vs-new")
    p.set_defaults(fn=cmd_render)
    p = sub.add_parser("op", help="edit a YAML level: " + ", ".join(OPS),
                       epilog="\n".join(f"{k}: {v}" for k, v in OPS.items()),
                       formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("yaml"); p.add_argument("op", choices=list(OPS)); p.add_argument("args", nargs="*")
    p.set_defaults(fn=cmd_op)
    p = sub.add_parser("stamp", help="place a pattern stamp (packs/smw/levellab/stamps/, hacks/<h>/levels/stamps/)")
    p.add_argument("yaml", nargs="?"); p.add_argument("stamp", nargs="?"); p.add_argument("args", nargs="*")
    p.add_argument("--hack", help="also search hacks/<hack>/levels/stamps/ (its stamps win)")
    p.add_argument("--list", action="store_true"); p.set_defaults(fn=cmd_stamp)
    p = sub.add_parser("patch", help="apply levels/patches/<name>.ops to the vanilla level -> YAML under build/")
    p.add_argument("ops"); p.add_argument("-o", "--out", help="output YAML (must be under a build/ folder)")
    p.set_defaults(fn=cmd_patch)
    p = sub.add_parser("reach", help="is the goal reachable from the main entrance? (measured arcs, real collision)")
    p.add_argument("level", help="level.yaml, level.mwl or a hex level number")
    p.add_argument("--hack", help="use this hack's built ROM and hack.toml [levellab] (coil sprites, extra moves)")
    p.add_argument("--charges", action="store_true", help="resource-aware search: Screws cost 1, Coils give 1")
    p.add_argument("--coil", action="append", help="sprite name that gives a charge (repeatable; adds to the hack's)")
    p.add_argument("--goal", help="goal tile x,y (default: the goal tape or keyhole sprite)")
    p.set_defaults(fn=cmd_reach)
    p = sub.add_parser("arcs", help="Mario's measured jump arcs (packs/smw/levellab/arcs.json)")
    p.add_argument("--measure", action="store_true", help="re-measure: one headless MesenCE run on the SA-1 base")
    p.add_argument("--hack", help="the hack's extra moves (hack.toml [levellab.moves]) measured on its ROM: "
                                  "hacks/<hack>/levels/moves.json")
    p.set_defaults(fn=cmd_arcs)
    p = sub.add_parser("new", help="an empty original level (no vanilla content)")
    p.add_argument("yaml"); p.add_argument("--level", default="1C0", help="level number, hex (default 1C0)")
    p.add_argument("--mode", default="horizontal", choices=["horizontal", "vertical"])
    p.add_argument("--screens", type=int, default=4)
    p.add_argument("--tileset", default="0", help="FG/BG GFX setting (header fg_bg_gfx, 0-15; 105 uses 7)")
    p.add_argument("--sprite-gfx", default="0", help="sprite GFX setting (header sprite_gfx)")
    p.add_argument("--force", action="store_true"); p.set_defaults(fn=cmd_new)
    a = ap.parse_args(argv)
    try:
        a.fn(a)
    except (mwl.MwlError, lm.LMError, ValueError, FileNotFoundError, RuntimeError) as ex:   # ops.OpError too
        print(f"ERROR: {ex}", file=sys.stderr)
        return 1
    return 0
