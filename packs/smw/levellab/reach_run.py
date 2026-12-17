"""`./rf level reach` and `./rf level render --overlay reach`: the emulator half of reachability.

Collision comes from the real tile buffer: the level is imported like a render (render_run.prepare), MesenCE runs
render.lua with RF_NO_SHOTS=1 (enter the level, dump the Map16 buffer, no pictures: ~5 s) and every tile is
resolved through LM's acts-like table into a collision group (render.category). The capture is cached under
packs/smw/build/reach/<name>/ keyed by the ROM's hash, so re-running reach on an unchanged level is instant.
Why not decode the YAML objects in Python: every object type (and every custom ExGFX/Map16/GPS block of a hack)
would need its own tile generator, which is the game's job; the buffer is exact and already read for the render.
"""
from __future__ import annotations

import hashlib
import sys
import time
import tomllib
from pathlib import Path

from PIL import ImageDraw

from . import arcs as arcs_mod
from . import reach
from .render import PACK, ROOT, Capture, acts_table, category, label, resolve_act


def hack_config(hack: str | None, charges: bool, coils: list[str]) -> tuple[reach.Config, dict]:
    """Config from hacks/<hack>/hack.toml [levellab] (coil_sprites, charge_cap, start_charges, refund_prefixes) and
    [levellab.moves.<name>] (launch_y_speed, frames): extra moves are (re-)estimated from the measured gravity,
    unless hacks/<hack>/levels/moves.json has them measured on the hack ROM (`./rf level arcs --measure --hack`)."""
    cfg = reach.Config(charges=charges, coil_sprites=set(coils))
    extra = None
    if hack:
        t = tomllib.loads((ROOT / "hacks" / hack / "hack.toml").read_text()).get("levellab", {})
        cfg.coil_sprites |= set(t.get("coil_sprites", []))
        cfg.cap = int(t.get("charge_cap", cfg.cap))
        cfg.start_charges = int(t.get("start_charges", cfg.start_charges))
        if "refund_prefixes" in t:
            cfg.refund_prefixes = tuple(t["refund_prefixes"])
        cfg.screw_break_tiles = {int(v) for v in t.get("screw_break_tiles", [])}
        moves = t.get("moves", {})
        if moves:
            extra = {n: {"launch_vy": (int(m["launch_y_speed"]) ^ 0x80) - 0x80, "frames": m.get("frames", 0),
                         "note": f"hacks/{hack}/hack.toml [levellab.moves.{n}]"} for n, m in moves.items()}
            cfg.screw = next(iter(moves))
            cfg.screw_frames = int(moves[cfg.screw].get("frames", cfg.screw_frames))
    model = arcs_mod.load()
    if extra:
        arcs_mod.add_estimates(model, extra)
        measured = arcs_mod.hack_moves_path(hack)          # `./rf level arcs --measure --hack H` wins over estimates
        if measured.exists():
            model["extra_moves"].update(arcs_mod.load(measured)["extra_moves"])
    return cfg, model


def capture(arg: str, hack: str | None) -> tuple[Capture, dict, list[int] | None, int]:
    from . import render_run
    name = Path(arg).stem.replace(" ", "_") + (f"-{hack}" if hack else "")
    work = PACK / "build" / "reach" / name
    src = render_run.load_source(arg)
    rom, level = render_run.prepare(src, hack, work)
    data = rom.read_bytes()
    key = hashlib.sha256(data).hexdigest()
    cap_dir = work / "capture"
    if (cap_dir / "key.txt").exists() and (cap_dir / "key.txt").read_text() == key:
        cap = Capture.load(cap_dir)
        cap.info["seconds"] = 0.0
    else:
        cap = render_run.run_emulator(rom, src.level, cap_dir, shots=False)
        (cap_dir / "key.txt").write_text(key)
    return cap, level, acts_table(data), render_run.tileset_of(level)


def categories(cap: Capture, table, tileset: int, breaks: set = frozenset()) -> list[list[str | None]]:
    """Collision group per cell; Map16 numbers in `breaks` (Config.screw_break_tiles) become "bolt"."""
    return [["bolt" if t in breaks else category(resolve_act(t, table), tileset) for t in row] for row in cap.grid()]


def analyse(cap: Capture, level: dict, table, tileset: int, cfg: reach.Config, model: dict,
            goal: tuple[int, int] | None = None) -> dict:
    sprites = (level.get("sprites") or {}).get("list") or []
    m = reach.Model(categories(cap, table, tileset, cfg.screw_break_tiles), model, sprites, cfg)
    start = m.land_start(int(cap.info["entrance_x"]), int(cap.info["entrance_y"]))
    if goal:
        goals, what = {n for n in m.nodes if abs(n[0] - goal[0]) <= 1 and abs(n[1] - goal[1]) <= 1}, f"tile {goal}"
    else:
        goals, what = reach.goals_from_sprites(m, sprites)
    res = {"model": m, "start": start, "goals": goals, "goal_what": what, "routes": {}}
    if start is None:
        return res
    modes = ["safe", "risky"] if cfg.charges else ["safe"]
    t0 = time.monotonic()
    for mode in modes:
        res["routes"][mode], _ = m.search(start, goals, mode)
    _, seen = m.search(start, set(), "risky")         # explore everything reachable (no goal: never stops early)
    res["seen"] = {n for n, _ in seen}
    res["seconds"] = round(time.monotonic() - t0, 1)
    return res


def report(res: dict, cfg: reach.Config) -> list[str]:
    m = res["model"]
    out = [f"goal: {res['goal_what']} ({len(res['goals'])} standing spots)",
           f"start: {res['start']} (measured main entrance)", f"standing nodes: {len(m.nodes)}, "
           f"reached: {len(res.get('seen', ()))}, search {res.get('seconds', 0)}s"]
    if res["start"] is None:
        return out + ["REACHABLE: no (the entrance is not above any ground)"]
    for mode, path in res["routes"].items():
        tag = f"{mode} route" if cfg.charges else "route"
        if path is None:
            out.append(f"REACHABLE ({tag}): no")
            continue
        steps = reach.summarize(path)
        out.append(f"REACHABLE ({tag}): yes, {len(steps)} steps")
        if cfg.charges:
            b = reach.budget(path, cfg.start_charges)
            out.append(f"  charge budget: start {cfg.start_charges}, spends {b['spent']}, gains {b['gained']}, "
                       f"lowest held {b['lowest']}, ends with {b['ends_with']} (cap {cfg.cap})")
        for s in steps:
            extra = "" if s["margin"] is None else f"  margin {s['margin']} px"
            ch = f"  charges {s['charges']}" if cfg.charges else ""
            out.append(f"  {s['kind']:28} {s['from']} -> {s['to']}{extra}{ch}")
        tight = sorted((s for s in steps if s["margin"] is not None), key=lambda s: s["margin"])[:3]
        out.append("  tightest: " + ", ".join(f"{s['kind']} at {s['from']} ({s['margin']} px)" for s in tight))
    runs = reach.unreachable_runs(m, res.get("seen", set()))
    out.append(f"unreachable standing areas: {len(runs)}" + (" (row, columns), largest first: " + ", ".join(
        f"r{r} c{a}-{b}" for r, a, b in runs[:8]) if runs else ""))
    return out


def draw(img, res: dict) -> None:
    """Reach overlay: reached nodes green, unreached standing nodes red, routes as lines (safe yellow, risky
    orange), Screw launches as S, margins on the tightest jumps."""
    d = ImageDraw.Draw(img)
    m, seen = res["model"], res.get("seen", set())
    for c, r in m.nodes:
        col = (0, 255, 0) if (c, r) in seen else (255, 40, 40)
        d.rectangle([c * 16 + 6, r * 16 - 4, c * 16 + 9, r * 16 - 1], fill=col)
    for mode, colour in (("risky", (255, 140, 0)), ("safe", (255, 255, 0))):
        path = res["routes"].get(mode)
        if not path:
            continue
        for s in reach.summarize(path):
            if s["kind"] == "walk":
                (a, r1), (b, r2) = s["from"], s["to"]
                d.line([a * 16 + 8, r1 * 16 - 6, b * 16 + 8, r2 * 16 - 6], fill=colour, width=2)
                continue
            pts = [(p[0] + 8, p[1] + 26) for p in s["trail"]]
            if len(pts) > 1:
                d.line(pts, fill=colour, width=2)
            for p in s["trail"]:
                if len(p) == 3:
                    label(d, (int(p[0]) + 4, int(p[1]) + 10), "S", fg=(0, 0, 0), bg=(120, 255, 160))
            if s["margin"] is not None and s["margin"] < 24:
                fx, fy = s["from"]
                label(d, (fx * 16, fy * 16 - 48), f"{s['margin']}px", fg=(255, 255, 255), bg=(160, 0, 0))
    if res["start"]:
        c, r = res["start"]
        label(d, (c * 16, r * 16 - 60), "start", fg=(0, 0, 0), bg=(0, 255, 0))
    for c, r in sorted(res["goals"])[:1]:
        label(d, (c * 16, r * 16 - 60), "goal", fg=(0, 0, 0), bg=(255, 255, 0))


def main(a) -> None:
    t0 = time.monotonic()
    cfg, model = hack_config(a.hack, a.charges, a.coil or [])
    cap, level, table, ts = capture(a.level, a.hack)
    goal = tuple(int(v) for v in a.goal.split(",")) if a.goal else None
    res = analyse(cap, level, table, ts, cfg, model, goal)
    for ln in report(res, cfg):
        print(ln)
    print(f"emulator {cap.info.get('seconds', 0)}s (0 = cached capture), total {time.monotonic() - t0:.1f}s")
    if not any(res["routes"].values()):
        sys.exit(2)
