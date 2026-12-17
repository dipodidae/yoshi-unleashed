"""Mario's measured movement model (`./rf level arcs`; LEVELLAB.md "Movement model").

`measure()` imports rooms/arclab.yaml (an original test room built with Level Lab) into a copy of the SA-1 base,
runs packs/smw/lua/arcs.lua once in MesenCE (headless via core/rf/testrun.py) and turns the logged frames into
arcs.json: one trajectory per (powerup, speed, move) relative to the takeoff point, its peak, its reach at every
landing height, the speeds, and the gravity the frames show. `derive()` is the pure half (tests feed it rows).

Extra moves a hack adds (hack.toml `[levellab.moves.<name>]`, e.g. Screw Loose's Screw: a mid-air launch with
Y speed $B8) are not measured until the hack's ROM exists: `estimate()` builds their arc from the measured
gravity, starting at the launch Y speed, and marks it "estimated".
"""
from __future__ import annotations

import csv
import io
import json
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PACK = HERE.parent
ROOT = PACK.parents[1]
ARCS = HERE / "arcs.json"
ROOM = HERE / "rooms" / "arclab.yaml"
EDGE = 64 * 16            # the arc room's ledge ends at column 64 (rooms/arclab.yaml)
SUB = 16                  # speeds are in 1/16 px per frame (RAM.md player_x_speed / player_y_speed)


# ---------------------------------------------------------------------------------------------- derive

def _rows(text: str) -> dict[str, list[dict]]:
    out: dict[str, list[dict]] = {}
    for r in csv.DictReader(io.StringIO(text)):
        out.setdefault(r["case"], []).append({k: int(v) for k, v in r.items() if k != "case"})
    return out


def trajectory(frames: list[dict]) -> dict:
    """Frames of one case -> takeoff-relative path. Takeoff = the last frame on the ground before the first
    airborne frame; the path ends on the landing frame."""
    first_air = next(i for i, f in enumerate(frames) if f["in_air"])
    origin = frames[first_air - 1]
    land = next((i for i in range(first_air, len(frames)) if not frames[i]["in_air"]), len(frames) - 1)
    air = frames[first_air:land + 1]
    path = [[f["x"] - origin["x"], f["y"] - origin["y"]] for f in air]
    vys = [f["vy"] for f in air]
    return {"origin": [origin["x"], origin["y"]], "p_meter": origin["p_meter"], "vx": air[0]["vx"], "vy0": vys[0], "path": path, "vy": vys,
            "held": True}


def reach_table(path: list[list[int]], max_drop_tiles: int = 12) -> dict[str, int]:
    """For each landing height in tiles (negative = above the takeoff surface), how far (px, horizontally) the
    feet are when they come down through that height: the furthest a landing at that height can be."""
    out: dict[str, int] = {}
    peak = min(dy for _, dy in path)
    for t in range(-((-peak) // 16), max_drop_tiles + 1):
        h = t * 16
        for (x0, y0), (x1, y1) in zip([[0, 0]] + path, path):
            if y0 < h <= y1:                      # coming down through height h (y grows downwards)
                out[str(t)] = round(x0 + (x1 - x0) * (h - y0) / (y1 - y0))
                break
    return out


def gravity(cases: dict[str, dict]) -> dict:
    """Per-frame Y speed change seen in the jumps (button held) and falls, keyed by situation."""
    rising, falling, maxfall = set(), set(), 0
    for name, c in cases.items():
        for a, b in zip(c["vy"], c["vy"][1:]):
            if a < 0 and b > a and name.endswith(("jump", "spin")):
                rising.add(b - a)
            elif a >= 0 and b > a:
                falling.add(b - a)
            maxfall = max(maxfall, b)
    return {"rising_held": sorted(rising), "falling": sorted(falling), "max_fall": maxfall}


def derive(csv_text: str, info_text: str) -> dict:
    info = {}
    for ln in info_text.splitlines():
        if ln.strip():
            k, v = ln.split(None, 1)
            info[k] = v
    cases = {name: trajectory(fr) for name, fr in _rows(csv_text).items()}
    moves = {}
    for name, c in sorted(cases.items()):
        powerup, speed, move = name.split("_")
        path = c["path"]
        peak = min(dy for _, dy in path)
        back = reach_table(path).get("0")
        moves[name] = {
            "powerup": powerup, "speed": speed, "move": move, "measured": True,
            "takeoff_vx": c["vx"], "takeoff_vy": c["vy0"], "takeoff_p_meter": c["p_meter"], "vx_px_per_frame": round(c["vx"] / SUB, 4),
            "peak_px": -peak, "peak_frame": next(i for i, (_, dy) in enumerate(path) if dy == peak),
            "reach_same_height_px": back, "reach_px_by_tiles": reach_table(path),
            "path": path,
        }
    leave = [c["origin"][0] - EDGE for n, c in cases.items() if n.endswith("fall")]
    return {
        "format": "levellab/arcs/1",
        "units": "px; dx right, dy down (negative = up), relative to the takeoff frame; 60 frames/s; feet = y + 32",
        "gravity": gravity(cases),
        "ledge_leave_x_minus_edge": sorted(set(leave)),
        "runup": {k: v for k, v in info.items() if k.startswith("runup")},
        "moves": moves,
    }


# ---------------------------------------------------------------------------------------------- estimates

def simulate(vy0: int, vx: int, frames: int, rising: int, falling: int, max_fall: int, until_dy: int = 13 * 16):
    """A path from Y speed vy0 (1/16 px/frame) with constant gravity steps; positions in 1/16 px like the game's
    sub-pixel accumulators."""
    x = y = 0
    vy = vy0
    path = []
    for _ in range(frames):
        x += vx
        y += vy
        path.append([x // SUB if x >= 0 else -((-x) // SUB), y // SUB if y >= 0 else -((-y) // SUB)])
        vy = min(max_fall, vy + (rising if vy < 0 else falling))
        if path[-1][1] >= until_dy:
            break
    return path


def estimate(model: dict, name: str, launch_vy: int, frames: int, note: str) -> dict:
    """An extra move (mid-air launch with Y speed launch_vy, signed 1/16 px) from the measured gravity."""
    g = model["gravity"]
    rising = max(g["rising_held"]) if g["rising_held"] else 3
    falling = max(g["falling"]) if g["falling"] else 6
    path = simulate(launch_vy, 0, 400, rising, falling, g["max_fall"])
    peak = min(dy for _, dy in path)
    return {"move": name, "measured": False, "estimated": True, "launch_vy": launch_vy, "frames": frames,
            "peak_px": -peak, "peak_frame": next(i for i, (_, dy) in enumerate(path) if dy == peak),
            "dy_path": [dy for _, dy in path], "note": note,
            "basis": f"measured gravity: +{rising}/frame rising with the button held, +{falling} falling, "
                     f"max fall {g['max_fall']} (1/16 px per frame); horizontal speed kept (any measured vx)"}


# Extra moves estimated in arcs.json until a hack ROM lets us measure them (hack.toml [levellab.moves.<name>]).
EXTRA = {
    "screw": {"launch_vy": -0x48, "frames": 40,
              "note": "Screw Loose Screw: R in mid-air sets Y speed $B8 (-$48) once, keeps X speed, lasts 40 frames "
                      "(hacks/screwloose/design/handoff.md 'What a Screw does', branch hack/screwloose). Assumes the "
                      "jump button stays held (rising gravity +3) like the measured jumps; re-measure on the hack ROM."},
}


def add_estimates(model: dict, extra: dict | None = None) -> dict:
    model.setdefault("extra_moves", {})
    for name, m in (extra or EXTRA).items():
        model["extra_moves"][name] = estimate(model, name, int(m["launch_vy"]), int(m.get("frames", 0)),
                                              m.get("note", ""))
    return model


def dumps(model: dict) -> str:
    """JSON with number lists (paths) on one line each."""
    import re
    text = json.dumps(model, indent=1)
    text = re.sub(r"\[\s*(-?\d+(?:,\s*-?\d+)*)\s*\]", lambda m: "[" + ", ".join(m.group(1).split()).replace(",,", ",") + "]",
                  text)
    text = re.sub(r"\[\s*(\[[^\[\]]*\](?:,\s*\[[^\[\]]*\])*)\s*\]",
                  lambda m: "[" + re.sub(r",\s+", ", ", m.group(1)) + "]", text)
    return text + "\n"


def derive_extra(csv_text: str, name: str, frames: int) -> dict:
    """extra.csv (lua/arcs_extra.lua) -> a measured extra move: per case the path relative to the position before
    the fire frame (t = 0 is the fire frame, so dy_path[0] is the first frame's move), its peak, the frames the
    move stayed active; the `run_held` case (B held, the usual jump + button) is the one reach.py flies."""
    cases: dict[str, list[dict]] = {}
    for r in csv.DictReader(io.StringIO(csv_text)):
        cases.setdefault(r["case"], []).append({k: int(v) for k, v in r.items() if k != "case"})
    out = {}
    for case, fr in cases.items():
        o, fr = fr[0], [f for f in fr if f["t"] >= 0]
        ox, oy = o["x"], o["y"]
        path = [[f["x"] - ox, f["y"] - oy] for f in fr]
        peak = min(dy for _, dy in path)
        out[case] = {"launch_vy": fr[0]["vy"], "vx": fr[0]["vx"], "peak_px": -peak,
                     "peak_frame": next(i for i, (_, dy) in enumerate(path) if dy == peak),
                     "active_frames": sum(1 for f in fr if f["active"]), "landed_after": len(fr), "path": path}
    main = out.get("run_held") or next(iter(out.values()))
    return {"move": name, "measured": True, "estimated": False, "launch_vy": main["launch_vy"], "frames": frames,
            "peak_px": main["peak_px"], "peak_frame": main["peak_frame"], "dy_path": [dy for _, dy in main["path"]],
            "cases": out,
            "note": "measured on the hack ROM (lua/arcs_extra.lua): fired at a jump's peak with B held (run_held, "
                    "used by reach.py); released = B let go after firing; fall = fired 8 frames after walking off"}


def hack_moves_path(hack: str) -> Path:
    return ROOT / "hacks" / hack / "levels" / "moves.json"


def measure_extra(hack: str) -> dict:
    """Measure the hack's [levellab.moves.<name>] (button, set, active) on its built ROM in the arc room; writes
    hacks/<hack>/levels/moves.json, which reach_run.hack_config prefers over the estimate."""
    import shutil
    import sys
    import tomllib
    sys.path.insert(0, str(ROOT / "core"))
    from rf import testrun
    from rf.paths import LUA_DIR
    from . import render_run
    hack_dir = ROOT / "hacks" / hack
    moves = tomllib.loads((hack_dir / "hack.toml").read_text()).get("levellab", {}).get("moves", {})
    if not moves:
        raise ValueError(f"hacks/{hack}/hack.toml has no [levellab.moves.<name>] to measure")
    work = PACK / "build" / "arcs" / f"extra-{hack}"
    src = render_run.load_source(str(ROOM))
    rom, _ = render_run.prepare(src, hack, work)
    model = {"format": "levellab/moves/1", "hack": hack, "extra_moves": {}}
    for name, m in moves.items():
        out = work / f"run-{name}"
        shutil.rmtree(out, ignore_errors=True)
        out.mkdir(parents=True)
        env = dict(RF_ROOT=str(ROOT), RF_LUA=str(LUA_DIR), RF_PACK_DIR=str(PACK), RF_HACK_DIR=str(hack_dir),
                   RF_OUT=str(out), RF_LEVEL=f"{src.level:X}", RF_EDGE=str(EDGE), RF_MOVE=name,
                   RF_MOVE_BUTTON=m.get("button", "r"), RF_MOVE_SET=m.get("set", ""),
                   RF_MOVE_ACTIVE=m.get("active", ""))
        rc, stdout, stderr, timed_out, secs = testrun.run_script(rom, PACK / "lua" / "arcs_extra.lua", out, 240,
                                                                env, out)
        (out / "stdout.txt").write_text(stdout)
        (out / "stderr.txt").write_text(stderr)
        if timed_out or rc != 0 or "RF_RESULT: PASS" not in stdout:
            tail = "\n".join((stdout + stderr).strip().splitlines()[-8:])
            raise RuntimeError(f"{name} measurement failed (exit {rc}{', timeout' if timed_out else ''}):\n{tail}")
        mv = derive_extra((out / "extra.csv").read_text(), name, int(m.get("frames", 0)))
        mv["measured_how"] = {"date": time.strftime("%Y-%m-%d"), "rom": f"hacks/{hack}/build/{hack}.sfc",
                              "room": str(ROOM.relative_to(ROOT)), "script": "packs/smw/lua/arcs_extra.lua",
                              "emulator_seconds": round(secs, 1)}
        model["extra_moves"][name] = mv
    p = hack_moves_path(hack)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(dumps(model))
    return model


def load(path: Path = ARCS) -> dict:
    if not path.exists():
        raise FileNotFoundError(f"{path} missing: run `./rf level arcs --measure`")
    return json.loads(path.read_text())


# ---------------------------------------------------------------------------------------------- measure

def measure(out_json: Path = ARCS) -> dict:
    """One headless MesenCE run on the SA-1 base with the arc room imported (see the module docstring)."""
    import sys
    sys.path.insert(0, str(ROOT / "core"))
    from rf import testrun
    from rf.paths import LUA_DIR
    from . import render_run
    work = PACK / "build" / "arcs"
    src = render_run.load_source(str(ROOM))
    rom, _ = render_run.prepare(src, None, work)
    out = work / "run"
    import shutil
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    env = dict(RF_ROOT=str(ROOT), RF_LUA=str(LUA_DIR), RF_PACK_DIR=str(PACK), RF_HACK_DIR=str(out), RF_OUT=str(out),
               RF_LEVEL=f"{src.level:X}", RF_EDGE=str(EDGE))
    rc, stdout, stderr, timed_out, secs = testrun.run_script(rom, PACK / "lua" / "arcs.lua", out, 240, env, out)
    (out / "stdout.txt").write_text(stdout)
    (out / "stderr.txt").write_text(stderr)
    if timed_out or rc != 0 or "RF_RESULT: PASS" not in stdout:
        tail = "\n".join((stdout + stderr).strip().splitlines()[-8:])
        raise RuntimeError(f"arc measurement failed (exit {rc}{', timeout' if timed_out else ''}):\n{tail}")
    model = derive((out / "arcs.csv").read_text(), (out / "info.txt").read_text())
    model["measured_how"] = {
        "date": time.strftime("%Y-%m-%d"), "rom": "SA-1 base (packs/smw/build/base, roms/smw.sfc + pack.toml kit)",
        "room": str(ROOM.relative_to(ROOT)), "script": "packs/smw/lua/arcs.lua", "emulator_seconds": round(secs, 1),
        "method": "rf.smw.enter_level into the arc room; per powerup x speed: run right (walk: Right, run: Right+Y, "
                  "pspeed: Right+Y from the level start until the P-meter is full), snapshot 48 px before the ledge "
                  "edge, then per move restore and hold the move's button(s) from edge-16 px until landing 13 rows "
                  "lower; player_x/player_y logged every frame (RAM.md).",
    }
    add_estimates(model)
    out_json.write_text(dumps(model))
    return model
