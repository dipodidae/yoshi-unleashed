"""Pattern stamps: parameterised chunks of original level content (`./rf level stamp`; LEVELLAB.md "Stamps").

A stamp is a YAML file in packs/smw/levellab/stamps/ or a hack's levels/stamps/ (a hack stamp with the same name
wins). Format:

    doc: one line shown by `./rf level stamp --list`
    params: {x: null, y: 24, w: 3}          # null = required; every value may be overridden with k=v
    place:                                  # entries handed to ops.place, in order
      - {obj: LongLedge, x: "=x", y: "=y", w: "=w"}
      - {spr: "=spr", x: "=x + 2*i", y: "=y - 1", each: {i: "=n"}}     # repeat with i = 0 .. n-1
      - {tile: "=gate", x: "=x", y: "=y", w: "=w", if: "=w > 0"}     # a Map16 tile row (any page, see tile_entry)

A string starting with "=" is an expression over the params (+ - * / // % **, comparisons, and/or/not,
min max abs round int; names only, no attributes or calls of anything else). A value that evaluates to None
is left out of the entry (e.g. `extra: "=extra or None"`). Placement goes through ops.place,
so stamps are idempotent and validated like any op, and the whole stamp rolls back if one entry fails.
"""
from __future__ import annotations

import ast
import copy
import operator
from pathlib import Path

import yaml

from . import mwl, ops

PACK_STAMPS = Path(__file__).resolve().parent / "stamps"
ROOT = Path(__file__).resolve().parents[3]

_BIN = {ast.Add: operator.add, ast.Sub: operator.sub, ast.Mult: operator.mul, ast.Div: operator.truediv,
        ast.FloorDiv: operator.floordiv, ast.Mod: operator.mod, ast.Pow: operator.pow}
_CMP = {ast.Lt: operator.lt, ast.LtE: operator.le, ast.Gt: operator.gt, ast.GtE: operator.ge, ast.Eq: operator.eq,
        ast.NotEq: operator.ne}
_FUNCS = {"min": min, "max": max, "abs": abs, "round": round, "int": int}


class StampError(ValueError):
    pass


def evaluate(expr: str, env: dict):
    """Safe arithmetic over `env` (no attribute access, no calls except _FUNCS)."""
    def ev(n):
        if isinstance(n, ast.Expression):
            return ev(n.body)
        if isinstance(n, ast.Constant) and (n.value is None or isinstance(n.value, (int, float, str, bool))):
            return n.value
        if isinstance(n, ast.Name):
            if n.id in env:
                return env[n.id]
            raise StampError(f"unknown name {n.id!r} in {expr!r} (params: {', '.join(sorted(env))})")
        if isinstance(n, ast.BinOp) and type(n.op) in _BIN:
            return _BIN[type(n.op)](ev(n.left), ev(n.right))
        if isinstance(n, ast.UnaryOp) and isinstance(n.op, (ast.USub, ast.UAdd, ast.Not)):
            v = ev(n.operand)
            return -v if isinstance(n.op, ast.USub) else (+v if isinstance(n.op, ast.UAdd) else not v)
        if isinstance(n, ast.BoolOp):
            v = ev(n.values[0])
            for nxt in n.values[1:]:          # Python semantics: `extra or None` gives extra or None
                if (isinstance(n.op, ast.And) and not v) or (isinstance(n.op, ast.Or) and v):
                    return v
                v = ev(nxt)
            return v
        if isinstance(n, ast.Compare) and all(type(o) in _CMP for o in n.ops):
            left = ev(n.left)
            for o, c in zip(n.ops, n.comparators):
                right = ev(c)
                if not _CMP[type(o)](left, right):
                    return False
                left = right
            return True
        if isinstance(n, ast.IfExp):
            return ev(n.body) if ev(n.test) else ev(n.orelse)
        if isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in _FUNCS and not n.keywords:
            return _FUNCS[n.func.id](*[ev(a) for a in n.args])
        raise StampError(f"not allowed in a stamp expression: {ast.dump(n)[:60]} ({expr!r})")
    try:
        return ev(ast.parse(expr, mode="eval"))
    except SyntaxError as ex:
        raise StampError(f"bad expression {expr!r}: {ex.msg}") from ex


def _value(v, env):
    if isinstance(v, str) and v.startswith("="):
        r = evaluate(v[1:], env)
        return int(round(r)) if isinstance(r, float) else r
    return v


def tile_entry(x: int, y: int, tile: int, w: int = 1, h: int = 1) -> dict:
    """A w x h block of one Map16 tile. Pages 0-1: LM object 22/23 (Level_Data_Format "Object 22/23":
    HHHHWWWW, bbbbbbbb); pages 2-3F (GPS blocks): LM object 27, single-tile form (LDF "Object 27/29":
    HHHHWWWW 00BBBBBB bbbbbbbb). Sizes are stored minus one, like standard objects."""
    if not (1 <= w <= 16 and 1 <= h <= 16 and 0 <= tile < 0x4000):
        raise StampError(f"tile {tile:#x} {w}x{h}: tile 0-3FFF, w/h 1-16")
    size = (h - 1) << 4 | (w - 1)
    if tile < 0x200:
        return {"obj": "Map16Page1" if tile >> 8 else "Map16Page0", "x": x, "y": y, "tile": tile, "size": size}
    return {"obj": "Map16", "x": x, "y": y, "data": f"{size:02X} {tile >> 8:02X} {tile & 0xFF:02X}"}


def search_dirs(hack: str | None) -> list[Path]:
    dirs = []
    if hack:
        dirs.append(ROOT / "hacks" / hack / "levels" / "stamps")
    return dirs + [PACK_STAMPS]


def available(hack: str | None = None) -> dict[str, Path]:
    out: dict[str, Path] = {}
    for d in reversed(search_dirs(hack)):          # pack first, the hack's stamps override
        for f in sorted(d.glob("*.yaml")) if d.is_dir() else []:
            out[f.stem] = f
    return out


def load(name: str, hack: str | None = None) -> dict:
    stamps = available(hack)
    if name not in stamps:
        raise StampError(f"no stamp {name!r}; known: {', '.join(sorted(stamps))}")
    d = yaml.safe_load(stamps[name].read_text()) or {}
    if not isinstance(d.get("place"), list):
        raise StampError(f"{stamps[name]}: needs a `place:` list")
    d["_file"] = stamps[name]
    return d


def expand(stamp: dict, args: dict) -> list[dict]:
    """The entries a stamp places for these args (no level needed)."""
    params = dict(stamp.get("params") or {})
    unknown = set(args) - set(params)
    if unknown:
        raise StampError(f"unknown param(s) {', '.join(sorted(unknown))}; params: {params}")
    env = {**params, **args}
    missing = [k for k, v in env.items() if v is None]
    if missing:
        raise StampError(f"missing param(s): {', '.join(missing)}")
    for k, v in list(env.items()):                  # params may refer to earlier params
        env[k] = _value(v, env)
    out = []
    for item in stamp["place"]:
        item = dict(item)
        each = item.pop("each", None) or {}
        cond = item.pop("if", None)
        (var, count), = each.items() if each else (("_", 1),)
        for i in range(int(_value(count, env))):
            e = {**env, var: i}
            if cond is not None and not _value(cond, e):
                continue
            entry = {k: _value(v, e) for k, v in item.items()}
            entry = {k: v for k, v in entry.items() if v is not None}     # None = leave the key out
            if "tile" in entry and "obj" not in entry:
                entry = tile_entry(entry["x"], entry["y"], int(entry["tile"]), int(entry.get("w", 1)),
                                   int(entry.get("h", 1)))
            out.append(entry)
    return out


def apply(lv: mwl.Level, name: str, args: dict, hack: str | None = None) -> list[str]:
    """Place a stamp into the level: all of it or (on any error) none of it."""
    entries = expand(load(name, hack), args)
    saved = copy.deepcopy(lv.__dict__)
    lines = []
    try:
        for e in entries:
            lines += ops.place(lv, e)
    except Exception:
        lv.__dict__.clear()
        lv.__dict__.update(saved)
        raise
    return lines
