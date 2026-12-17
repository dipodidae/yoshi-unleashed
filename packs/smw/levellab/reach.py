"""Reachability on a level's real collision grid (`./rf level reach`; LEVELLAB.md "Reachability").

Pure Python, no ROM: the caller hands over a grid of collision groups (render.category of every Map16 tile the
emulator loaded, render_run/reach_run), the sprites from the YAML, the measured start and the measured arcs
(arcs.json). Model, in level pixels (Mario = the 16x32 box at the player position; feet = y + 32):

- A *standing node* is a column c whose cell (c, r) is ground (solid, top-solid, slope) with the body cells above it
  free; Mario stands at x = 16c, y = 16r - 32.
- Edges: walking to a neighbour node (same row, or one row up/down when a slope is involved), and *arcs*: every
  measured jump and walk-off (walk, run, P-speed) to the left and right, with the horizontal part scaled by
  f = 0, 1/8 .. 1 (holding the d-pad less). Run/P-speed arcs need the measured run-up behind the node. An arc
  stops when the body (x+2..x+13, y+BODY_TOP..y+31) hits a solid or hurt cell (conservative: no wall slides or
  head bumps), lands when the feet come down through the top of a ground cell, dies below the level.
- Margin of a landing = min(horizontal: how many px further than the near edge of the landing platform the arc
  still lands there; vertical: how many px above the landing surface the arc peaked). Small = tight.
- Charges (--charges): a Screw (extra move, arcs.json `extra_moves.screw`, estimated until measured) can start
  4 frames after takeoff (EARLY), at the peak of any arc, 8 or 16 frames later, or the frame a Coil is touched, if
  Mario holds a charge. It
  costs 1; touching a Coil sprite gives +1 (cap); touching an enemy during the 40 Screw frames refunds +1.
  A Screw fired during a Screw starts at its peak or 16 frames later; identical launches (same pixel, speed,
  charges, touched sprites) are flown once and reused (a 15-screen level with 17 Coils: ~35 s).
  Coil and enemy kinds come from sprites.kind (custom sprites are `Custom<id>`).
  Coils relight (handoff: 180 frames), so they are not used up. Several Screws chain in one flight.
"""
from __future__ import annotations

import heapq
from dataclasses import dataclass, field

from .sprites import kind as spr_kind

GROUND = {"solid", "top-solid", "slope", "bolt"}
BLOCK = {"solid", "bolt"}         # "bolt": a solid block a Screw breaks (Config.screw_break_tiles, Bolt Block)
DEADLY = {"hurt"}
BODY_TOP = 8            # big Mario's head point (SMWDisX bank_00.asm:11673-11690 PlayerX/YHitboxPoints): y + 8
OVERHANG = 9            # px past a ledge Mario still stands (measured: arcs.json ledge_leave_x_minus_edge -7/-6)
FS = [i / 8 for i in range(9)]
SPEEDS = ("walk", "run", "pspeed")
JUMP_COST = 30          # safe search: a jump costs as much as 30 frames of walking (prefer walking when possible)
EARLY = 4               # a Screw may also start this many frames after takeoff: R right after B, under a low ceiling
                        # (hacks/screwloose/tests/world1/iggy_secret.lua: R on frame 4 clears a 2-row slab 96 px up)


@dataclass
class Config:
    charges: bool = False
    cap: int = 3
    start_charges: int = 0
    coil_sprites: set = field(default_factory=set)      # sprite kinds (names, or CustomNN: sprites.kind) giving +1
    refund_prefixes: tuple = ("Koopa", "Goomba", "Paratroopa", "BulletBill", "SuperKoopa", "Rex", "Spiny",
                              "BuzzyBeetle", "CheepCheep", "MontyMole")
    screw: str = "screw"
    screw_frames: int = 40
    max_launches: int = 4
    screw_break_tiles: set = field(default_factory=set)   # Map16 numbers a Screw flies through (hack.toml)
    runway_tiles: dict = field(default_factory=lambda: {"walk": 0, "run": 4, "pspeed": 44})


@dataclass
class Edge:
    dest: tuple
    charges: int
    spent: int
    gained: int
    frames: int
    margin: int | None
    kind: str
    trail: list


class Model:
    def __init__(self, cat: list[list[str | None]], arcs: dict, sprites: list[dict] = (), config: Config | None = None):
        self.cat, self.h, self.w = cat, len(cat), len(cat[0]) if cat else 0
        self.cfg = config or Config()
        self.arcs = {}
        for speed in SPEEDS:
            for move in ("jump", "fall"):
                m = arcs["moves"][f"big_{speed}_{move}"]
                self.arcs[(speed, move)] = ([p[0] for p in m["path"]], [p[1] for p in m["path"]], m["takeoff_vx"])
        self.max_fall = arcs["gravity"]["max_fall"] / 16
        s = arcs.get("extra_moves", {}).get(self.cfg.screw)
        self.screw_dy = s["dy_path"] if s else None
        sprs = [(p, spr_kind(p)) for p in sprites if "spr" in p]
        self.coils = [(int(p["x"]) * 16, int(p["y"]) * 16) for p, k in sprs if k in self.cfg.coil_sprites]
        self.enemies = [(int(p["x"]) * 16, int(p["y"]) * 16) for p, k in sprs
                        if k.startswith(self.cfg.refund_prefixes)]
        self.nodes = {(c, r) for c in range(self.w) for r in range(2, self.h) if self.standable(c, r)}
        self._edges: dict = {}
        self._flights: dict = {}
        self._near: dict = {}                  # (x >> 5) -> coils/enemies within reach of a body there
        for kind, pts in (("c", self.coils), ("e", self.enemies)):
            for j, (sx, _) in enumerate(pts):
                for b in range((sx - 24) >> 5, ((sx + 24) >> 5) + 1):
                    self._near.setdefault(b, []).append((kind, j))

    # ------------------------------------------------------------------ grid
    def at(self, c: int, r: int) -> str | None:
        if c < 0 or c >= self.w:
            return "solid"                     # the level's left/right ends
        if r < 0 or r >= self.h:
            return None
        return self.cat[r][c]

    def standable(self, c: int, r: int) -> bool:
        return self.at(c, r) in GROUND and self.at(c, r - 1) not in BLOCK | DEADLY and \
            self.at(c, r - 2) not in BLOCK | DEADLY and self.at(c, r - 1) not in GROUND - {"top-solid"}

    def body_hits(self, x: float, y: float, screwing: bool = False) -> str | None:
        """'block' / 'dead' when the body box overlaps a solid / hurt cell. While screwing, "bolt" cells break
        (conservative: they only stay open for this flight, the model forgets them afterwards)."""
        x0, x1 = int(x + 2) >> 4, int(x + 13) >> 4
        y0, y1 = int(y + BODY_TOP) >> 4, int(y + 31) >> 4
        hit = None
        for r in range(y0, y1 + 1):
            for c in range(x0, x1 + 1):
                k = self.at(c, r)
                if k in DEADLY:
                    return "dead"
                if k in BLOCK and not (screwing and k == "bolt"):
                    hit = "block"
        return hit

    def segment(self, c: int, r: int) -> tuple[int, int]:
        """(first, last) column of the run of standing nodes on row r containing c."""
        a = b = c
        while (a - 1, r) in self.nodes:
            a -= 1
        while (b + 1, r) in self.nodes:
            b += 1
        return a, b

    def runway(self, c: int, r: int, d: int) -> int:
        n, k = 0, c - d
        while (k, r) in self.nodes:
            n, k = n + 1, k - d
        return n

    # ------------------------------------------------------------------ flight
    def fly(self, x: float, y: float, dxs, dys, charges: int, launches: int, screw_left: int, touched: frozenset,
            peak_launch: bool):
        """Follow one path from (x, y); yields (landing node, land x, charges, spent, gained, frames, min y, trail)."""
        cfg = self.cfg
        n = len(dys)
        peak = min(range(n), key=lambda i: dys[i]) if n else 0
        cands = {EARLY, peak, peak + 8, peak + 16} if peak_launch else {peak, peak + 16}   # nested Screws: fewer
        prev_feet = y + 32
        gained = spent = 0
        miny = y
        trail = []
        i = 0
        vx_end = (dxs[-1] - dxs[-2]) if n > 1 else 0
        while True:
            if i < n:
                px, py = x + dxs[i], y + dys[i]
            else:
                px = x + dxs[-1] + vx_end * (i - n + 1)
                py = y + dys[-1] + self.max_fall * (i - n + 1)
            if py > self.h * 16:
                return                                            # fell out of the level
            hit = self.body_hits(px, py, screw_left > 0)
            feet = py + 32
            if feet > prev_feet:                                   # coming down: land on ground under a foot
                for top_r in range(int(prev_feet) // 16 + 1, int(feet) // 16 + 1):   # tops strictly crossed
                    for fc in ((int(px) + 8) >> 4, (int(px) + 5) >> 4, (int(px) + 10) >> 4):
                        if (fc, top_r) in self.nodes and not (screw_left > 0 and self.at(fc, top_r) == "bolt"):
                            yield (fc, top_r), px, charges, spent, gained, i + 1, miny, trail + [(px, top_r * 16 - 32)]
                            return
            if hit:
                return
            miny = min(miny, py)
            if i % 3 == 0:
                trail.append((px, py))
            screw_left -= 1
            touch_frame = False
            near = self._near.get(int(px) >> 5, ())
            for j in near:
                if j[0] != "c":
                    continue
                cx, cy = self.coils[j[1]]
                if j not in touched and abs(px - cx) < 14 and -8 < py + 16 - cy < 24:
                    touched = touched | {j}
                    charges, gained, touch_frame = min(cfg.cap, charges + 1), gained + 1, True
            if screw_left > 0:
                for j in near:
                    if j[0] != "e":
                        continue
                    ex, ey = self.enemies[j[1]]
                    if j not in touched and abs(px - ex) < 20 and -14 < py + 16 - ey < 30:
                        touched = touched | {j}
                        charges, gained = min(cfg.cap, charges + 1), gained + 1
            if self.screw_dy and charges > 0 and launches > 0 and (i in cands or touch_frame):
                vx = (dxs[min(i, n - 1)] - dxs[min(i, n - 1) - 1]) if 0 < i < n else vx_end
                sdx = [vx * (k + 1) for k in range(len(self.screw_dy))]
                key = (int(px), int(py), round(vx, 3), charges - 1, launches - 1, touched)
                subs = self._flights.get(key)
                if subs is None:                   # the same launch is reached from many arcs: fly it once
                    subs = self._flights[key] = list(self.fly(px, py, sdx, self.screw_dy, charges - 1, launches - 1,
                                                              self.cfg.screw_frames, touched, False))
                for out in subs:
                    node, lx, ch, sp, ga, fr, my, tr = out
                    yield node, lx, ch, spent + sp + 1, gained + ga, i + 1 + fr, min(miny, my), trail + [(px, py, "S")] + tr
            prev_feet = feet
            i += 1
            if i > 600:
                return

    def walk_coil(self, node: tuple) -> int:
        """1 when Mario standing on `node` touches a Coil (the same box as in fly), else 0."""
        if not self.cfg.charges:
            return 0
        px, py = node[0] * 16, node[1] * 16 - 32
        for j in self._near.get(px >> 5, ()):
            if j[0] == "c":
                cx, cy = self.coils[j[1]]
                if abs(px - cx) < 14 and -8 < py + 16 - cy < 24:
                    return 1
        return 0

    # ------------------------------------------------------------------ edges
    def edges(self, node: tuple, charges: int) -> list[Edge]:
        key = (node, charges)
        if key in self._edges:
            return self._edges[key]
        c, r = node
        out: list[Edge] = []
        for d in (-1, 1):
            nb = (c + d, r)
            if nb in self.nodes:
                g = self.walk_coil(nb)                  # walking into a Coil takes it (it relights: no touched set)
                out.append(Edge(nb, min(self.cfg.cap, charges + g), 0, g, 7, None, "walk", []))
            for dr in (-1, 1):
                nb2 = (c + d, r + dr)
                if nb2 in self.nodes and "slope" in (self.at(c, r), self.at(*nb2)):
                    out.append(Edge(nb2, charges, 0, 0, 9, None, "walk", []))
        launches = self.cfg.max_launches if self.cfg.charges else 0
        x0, y0 = c * 16, r * 16 - 32
        for d in (-1, 1):
            edge = (c + d, r) not in self.nodes
            tx = x0 + (OVERHANG * d if edge else 0)
            for speed in SPEEDS:
                if self.runway(c, r, d) < self.cfg.runway_tiles[speed]:
                    continue
                for move in ("jump", "fall"):
                    if move == "fall" and not edge:
                        continue
                    dxs, dys, _ = self.arcs[(speed, move)]
                    best: dict = {}
                    for f in (FS if move == "jump" else [1.0]):
                        sx = [d * f * v for v in dxs]
                        for node2, lx, ch, sp, ga, fr, miny, trail in self.fly(tx, y0, sx, dys, charges, launches,
                                                                             0, frozenset(), True):
                            if node2 == node and sp == 0 and ch == charges:   # a hop that took a Coil counts
                                continue
                            k = (self.segment(*node2), node2[1], ch, sp)    # per landing platform
                            if k not in best or d * lx > d * best[k][1]:
                                best[k] = (node2, lx, fr, miny, trail, ga)
                    for ((a, b), _, ch, sp), (node2, lx, fr, miny, trail, ga) in best.items():
                        near = (a * 16 - OVERHANG) if d > 0 else (b * 16 + OVERHANG)
                        hm = int(d * (lx - near))
                        vm = int(node2[1] * 16 - 32 - miny)
                        out.append(Edge(node2, ch, sp, ga, fr, max(0, min(hm, vm)),
                                        f"{speed} {move} {'right' if d > 0 else 'left'}" + (f" +{sp} screw" if sp else ""),
                                        [(tx, y0)] + trail))
        self._edges[key] = out
        return out

    # ------------------------------------------------------------------ search
    def land_start(self, x: int, y: int) -> tuple | None:
        """The node Mario stands on (or falls onto) from the measured entrance."""
        c, r = (x + 8) >> 4, (y + 32) >> 4
        for rr in range(r, self.h):
            if (c, rr) in self.nodes:
                return (c, rr)
        return None

    def search(self, start: tuple, goals: set, mode: str = "safe"):
        """Dijkstra over (node, charges). mode safe: fewest Screws, then least risk, then time; risky: least time.
        Returns (path of (edge, state), seen states)."""
        s0 = (start, self.cfg.start_charges if self.cfg.charges else 0)
        dist = {s0: (0, 0, 0)}
        prev: dict = {}
        heap = [((0, 0, 0), s0)]
        seen = set()
        while heap:
            cost, st = heapq.heappop(heap)
            if st in seen:
                continue
            seen.add(st)
            if st[0] in goals:
                path = []
                while st in prev:
                    st, e = prev[st]
                    path.append((e, st))
                return list(reversed(path)), seen
            for e in self.edges(*st):
                risk = 0 if e.margin is None else max(0, 16 - e.margin)
                jump = 0 if e.kind == "walk" else JUMP_COST         # safe routes walk where they can
                step = (e.spent, risk, e.frames + jump) if mode == "safe" else (0, 0, e.frames)
                nc = tuple(a + b for a, b in zip(cost, step))
                ns = (e.dest, e.charges)
                if ns not in dist or nc < dist[ns]:
                    dist[ns] = nc
                    prev[ns] = (st, e)
                    heapq.heappush(heap, (nc, ns))
        return None, seen


def goal_floor(model: Model, col: int, row: int) -> int | None:
    """The row of solid floor under a goal tape at (col, row): the first row below the tape where Mario can stand
    in the tape's column and in both post columns (col - 1 .. col + 1). None when there is none: Mario touches
    the tape in the air and falls during the goal walk (Screw Lab M0-15, posts drawn over the floor)."""
    for r in range(row + 1, model.h):
        if all((c, r) in model.nodes for c in (col - 1, col, col + 1)):
            return r
        if any(model.at(c, r) in GROUND | BLOCK for c in (col - 1, col, col + 1)):
            return None                       # something in the way that is not a floor all across
    return None


def goals_from_sprites(model: Model, sprites: list[dict]) -> tuple[set, str]:
    """Goal nodes: past a goal tape's column (GoalTape.*) on the floor under the tape, else next to a keyhole,
    else none. A goal tape with no floor under it has no goal nodes (the level is unfinishable: Mario dies)."""
    for s in sprites:
        if str(s.get("spr", "")).startswith("GoalTape"):
            col, row = int(s["x"]), int(s.get("y", 0))
            floor = goal_floor(model, col, row)
            if floor is None:
                return set(), (f"goal tape at column {col}: NO solid floor under the goal posts (columns "
                               f"{col - 1}-{col + 1} below row {row}); Mario falls after the tape")
            return ({n for n in model.nodes if col <= n[0] <= col + 3 and n[1] == floor},
                    f"goal tape at column {col}, floor row {floor}")
    for s in sprites:
        if str(s.get("spr", "")) == "Keyhole":
            col, row = int(s["x"]), int(s["y"])
            return {n for n in model.nodes if abs(n[0] - col) <= 1 and 0 <= n[1] - row <= 3}, f"keyhole at {col},{row}"
    return set(), "no goal sprite"


def unreachable_runs(model: Model, reached: set) -> list[tuple[int, int, int]]:
    """(row, first col, last col) of standing-node runs never reached, longest first."""
    runs = []
    for r in range(model.h):
        c = 0
        while c < model.w:
            if (c, r) in model.nodes and (c, r) not in reached:
                a = c
                while (c + 1, r) in model.nodes and (c + 1, r) not in reached:
                    c += 1
                runs.append((r, a, c))
            c += 1
    return sorted(runs, key=lambda t: t[1] - t[2])


def summarize(path: list) -> list[dict]:
    """Route steps with consecutive walks merged."""
    steps: list[dict] = []
    for e, frm in path:
        if e.kind == "walk" and steps and steps[-1]["kind"] == "walk":
            steps[-1]["to"] = e.dest
            continue
        steps.append({"kind": e.kind, "from": frm[0], "to": e.dest, "margin": e.margin, "charges": e.charges,
                      "spent": e.spent, "gained": e.gained, "trail": e.trail})
    return steps


def budget(path: list, start_charges: int) -> dict:
    held = low = start_charges
    spent = gained = 0
    for e, _ in path:
        spent += e.spent
        gained += e.gained
        held = e.charges
        low = min(low, held)
    return {"spent": spent, "gained": gained, "ends_with": held, "lowest": low}
