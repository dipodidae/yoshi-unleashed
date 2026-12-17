"""Level Lab v1 edit ops on a decoded Level (`./rf level op`, `./rf level new`; packs/smw/LEVELLAB.md "Edit ops").

Every op is idempotent (running it twice changes nothing the second time), validates the level it leaves behind
(bounds, screen count, sprites per screen, and a full encode, so nibble ranges and vertical-level limits are checked
by the codec itself) and returns human-readable lines saying what changed. Ops never touch fields they were not
asked to change, so a YAML file stays round-trippable (yamlio.dumps -> loads -> dumps is stable).
"""
from __future__ import annotations

import copy
import functools

from . import mwl, objects, sprites
from .fields import blob, hx

MAX_SCREENS = 32            # last_screen is a 5-bit field (mwl.PRIMARY "LLLLL")
H_ROWS = 27                 # horizontal level height in tiles: $1B0 px (RAM.md `level_height`, LM horizontal_mode 0)
V_COLS = 32                 # vertical level width in tiles: two 16-tile halves (objects.py: 5-bit X field)
# Sprite slots per sprite memory setting: SpriteSlotMax (SMWDisX bank_02.asm:5182-5185, $02A773) + 1. The SA-1 base
# raises setting 8 from 7 to 20 slots (base ROM byte $02A77B = $13, read 2026-12-11).
SLOT_MAX = [0x09, 0x05, 0x07, 0x07, 0x07, 0x06, 0x07, 0x06, 0x13, 0x09, 0x08, 0x04, 0x07, 0x07, 0x07, 0x08,
            0x09, 0x05, 0x05]
# Vanilla main-entrance positions (SMWDisX bank_05.asm:7045-7051, used at :7303-7318): Y index -> px, X index -> px.
ENTRANCE_Y = [0x00, 0x30, 0x60, 0x80, 0xA0, 0xB0, 0xC0, 0xE0, 0x110, 0x130, 0x150, 0x160, 0x170, 0x190, 0x00, 0x00]
ENTRANCE_X = [0x10, 0x80, 0x00, 0xE0, 0x110, 0x170, 0x100, 0x1E0]


class OpError(ValueError):
    pass


# ---------------------------------------------------------------------------------------------- geometry

def size(lv: mwl.Level) -> tuple[int, int]:
    """(columns, rows) of the level in 16x16 tiles."""
    screens = int(lv.header.get("last_screen", 0)) + 1
    return (V_COLS, screens * 16) if lv.vertical else (screens * 16, H_ROWS)


def extent(e: dict) -> tuple[int, int]:
    """(w, h) in tiles an object entry covers at least (its settings sizes; 1x1 when it has none)."""
    if "w" in e and "obj" in e and e["obj"] == "LongLedge":
        return int(e["w"]), 1
    return int(e.get("w", 1)), int(e.get("h", 1))


def screen_of(lv: mwl.Level, x: int, y: int) -> int:
    return y // 16 if lv.vertical else x // 16


def _check_bounds(lv: mwl.Level, e: dict, what: str) -> None:
    cols, rows = size(lv)
    x, y = int(e["x"]), int(e["y"])
    w, h = extent(e) if "obj" in e else (1, 1)
    if x < 0 or y < 0 or x + w > cols or y + h > rows:
        raise OpError(f"{what} at ({x},{y}) size {w}x{h} is outside the level ({cols}x{rows} tiles, "
                      f"{int(lv.header.get('last_screen', 0)) + 1} screens)")


def validate(lv: mwl.Level, screens: set[int] | None = None) -> None:
    """Bounds of every object/sprite, sprites per screen (only `screens`, or all), and a full encode."""
    n = int(lv.header.get("last_screen", 0)) + 1
    if not 1 <= n <= MAX_SCREENS:
        raise OpError(f"{n} screens: a level has 1-{MAX_SCREENS}")
    for e in lv.layer1.get("objects", []):
        if "obj" in e:
            _check_bounds(lv, e, e["obj"])
        elif "exit" in e and int(e["exit"]) >= n:
            raise OpError(f"screen exit on screen {e['exit']}, the level has {n} screens")
    per: dict[int, int] = {}
    for s in lv.sprites.get("list", []):
        if "spr" in s:
            _check_bounds(lv, s, s["spr"])
            k = screen_of(lv, int(s["x"]), int(s["y"]))
            per[k] = per.get(k, 0) + 1
    mem = int(lv.sprites.get("header", {}).get("memory", 0))
    slots = SLOT_MAX[mem] + 1 if mem < len(SLOT_MAX) else 10
    for k, c in sorted(per.items()):
        if (screens is None or k in screens) and c > slots:
            raise OpError(f"screen {k} has {c} sprites; sprite memory {mem} gives {slots} slots "
                          f"(SMWDisX bank_02.asm:5182 SpriteSlotMax)")
    try:
        mwl.encode(lv)
    except ValueError as ex:
        raise OpError(f"the level would not encode: {ex}") from ex


# ---------------------------------------------------------------------------------------------- selection

def _objs(lv: mwl.Level) -> list[dict]:
    return lv.layer1.setdefault("objects", [])


def _sprs(lv: mwl.Level) -> list[dict]:
    return lv.sprites.setdefault("list", [])


def _kind(sel: dict) -> str:
    if "obj" in sel:
        return "obj"
    if "spr" in sel:
        return "spr"
    k = sel.get("kind")
    if k in ("obj", "spr"):
        return k
    raise OpError("say which list: obj=<name>, spr=<name> or kind=obj|spr")


def _matches(e: dict, sel: dict) -> bool:
    for k, v in sel.items():
        if k in ("kind", "i"):
            continue
        if k not in e:
            return False
        if (str(e[k]) if isinstance(v, str) else e[k]) != v:
            return False
    return True


def select(lv: mwl.Level, sel: dict) -> tuple[list[dict], list[int]]:
    """(the list, indexes of matching entries). `i=N` picks one entry by index; other keys must all match."""
    lst = _objs(lv) if _kind(sel) == "obj" else _sprs(lv)
    if "i" in sel:
        i = int(sel["i"])
        if not 0 <= i < len(lst):
            raise OpError(f"index {i} out of range (0-{len(lst) - 1})")
        return lst, [i] if _matches(lst[i], sel) else []
    return lst, [i for i, e in enumerate(lst) if ("obj" in e or "spr" in e) and _matches(e, sel)]


def describe(e: dict) -> str:
    return "{" + ", ".join(f"{k}: {v:#x}" if k in ("dest", "id", "tile", "size") else f"{k}: {v}" for k, v in e.items()) + "}"


# ---------------------------------------------------------------------------------------------- ops

def atomic(fn):
    """An op either succeeds or leaves the level exactly as it was (a failed validation rolls back)."""
    @functools.wraps(fn)
    def run(lv: mwl.Level, *a, **kw):
        saved = copy.deepcopy(lv.__dict__)
        try:
            return fn(lv, *a, **kw)
        except Exception:
            lv.__dict__.clear()
            lv.__dict__.update(saved)
            raise
    return run


def canonical(lv: mwl.Level, e: dict) -> dict:
    """The entry exactly as decoding the level would write it (key order, names, hex widths), so a placed entry
    and the same entry after save + load compare equal (idempotency) and the YAML does not change on reload."""
    if "obj" in e:
        b = objects.encode([e], lv.vertical, lv.tileset)
        return [d for d in objects.decode(b + b"\xff", lv.vertical, lv.tileset)[0] if "obj" in d][-1]
    b = sprites.encode({"new_system": True}, [e], lv.vertical)
    return [d for d in sprites.decode(b + b"\xff\xfe", lv.vertical)[1] if "spr" in d][-1]


@atomic
def place(lv: mwl.Level, entry: dict) -> list[str]:
    """Add an object (obj=..) or sprite (spr=..) unless an identical one is already there."""
    kind = _kind(entry)
    e = {k: v for k, v in entry.items() if k != "kind"}
    e = {**{k: e[k] for k in (kind,)}, "x": int(e["x"]), "y": int(e["y"]),
         **{k: v for k, v in e.items() if k not in (kind, "x", "y")}}
    if kind == "obj":
        objects.obj_key(str(e["obj"]), lv.tileset)      # unknown names fail here, with the codec's message
    else:
        sprites.sprite_id(str(e["spr"]))
    try:
        e = canonical(lv, e)
    except (ValueError, KeyError, IndexError) as ex:
        raise OpError(f"{describe(e)} does not encode: {ex}") from ex
    lst = _objs(lv) if kind == "obj" else _sprs(lv)
    if e in lst:
        return [f"unchanged: {describe(e)} already placed"]
    lst.append(e)
    validate(lv, {screen_of(lv, e["x"], e["y"])})
    return [f"placed {describe(e)}"]


@atomic
def delete(lv: mwl.Level, sel: dict) -> list[str]:
    lst, idx = select(lv, sel)
    if not idx:
        return ["unchanged: nothing matches " + describe(sel)]
    gone = [lst[i] for i in idx]
    for i in reversed(idx):
        del lst[i]
    return [f"deleted {describe(e)}" for e in gone]


@atomic
def move(lv: mwl.Level, sel: dict, dx: int = 0, dy: int = 0, to: tuple[int, int] | None = None) -> list[str]:
    """Move matching entries by (dx, dy), or to an absolute tile with to=(x, y) (then exactly one may match).
    Idempotent with `to`; with dx/dy it moves every time, like a shell `mv` by an offset would."""
    lst, idx = select(lv, sel)
    if not idx:
        return ["unchanged: nothing matches " + describe(sel)]
    if to is not None and len(idx) > 1:
        raise OpError(f"{len(idx)} entries match {describe(sel)}; add i=<index> or more keys to move one to a spot")
    out, touched = [], set()
    for i in idx:
        e = lst[i]
        nx, ny = (to if to is not None else (int(e["x"]) + dx, int(e["y"]) + dy))
        if (nx, ny) == (e["x"], e["y"]):
            out.append(f"unchanged: {describe(e)} is already at ({nx},{ny})")
            continue
        old = (e["x"], e["y"])
        e["x"], e["y"] = nx, ny
        touched.add(screen_of(lv, nx, ny))
        out.append(f"moved {e.get('obj') or e.get('spr')} ({old[0]},{old[1]}) -> ({nx},{ny})")
    validate(lv, touched)
    return out


@atomic
def fill(lv: mwl.Level, obj: str, x0: int, y0: int, x1: int, y1: int, **args) -> list[str]:
    """Cover the tile rectangle x0..x1, y0..y1 (inclusive) with `obj`, split into chunks of at most 16x16
    (the settings nibbles; objects.SETTINGS). Objects without w/h get one entry per tile."""
    kind, key = objects.obj_key(obj, lv.tileset)
    roles = objects.SETTINGS.get(key, ()) if kind == "std" else ()
    if x1 < x0 or y1 < y0:
        raise OpError("fill: need x0 <= x1 and y0 <= y1")
    out = []
    step_x = 16 if "w" in roles else 1
    step_y = 16 if "h" in roles else 1
    if kind == "std" and key == objects.LONG_LEDGE:
        step_x, step_y = 256, 1
    for y in range(y0, y1 + 1, step_y):
        for x in range(x0, x1 + 1, step_x):
            e = {"obj": obj, "x": x, "y": y, **args}
            if "h" in roles:
                e["h"] = min(step_y, y1 - y + 1)
            if "w" in roles or (kind == "std" and key == objects.LONG_LEDGE):
                e["w"] = min(step_x, x1 - x + 1)
            out += place(lv, e)
    return out


@atomic
def clear(lv: mwl.Level, x0: int, y0: int, x1: int, y1: int, what: str = "all") -> list[str]:
    """Delete every object and/or sprite whose anchor tile lies inside x0..x1, y0..y1 (inclusive).
    Screen exits and jumps are kept (use `exit` to change exits)."""
    if what not in ("all", "objects", "sprites"):
        raise OpError("clear: what=all|objects|sprites")
    out = []
    lists = ([("obj", _objs(lv))] if what in ("all", "objects") else []) + \
            ([("spr", _sprs(lv))] if what in ("all", "sprites") else [])
    for kind, lst in lists:
        keep = []
        for e in lst:
            if kind in e and x0 <= int(e["x"]) <= x1 and y0 <= int(e["y"]) <= y1:
                out.append(f"cleared {describe(e)}")
            else:
                keep.append(e)
        lst[:] = keep
    return out or [f"unchanged: nothing anchored in ({x0},{y0})-({x1},{y1})"]


@atomic
def set_header(lv: mwl.Level, **kv) -> list[str]:
    """Set primary header fields (lv.header) or secondary header fields (info.secondary) by name."""
    out = []
    sec = lv.info.setdefault("secondary", {})
    for k, v in kv.items():
        if k == "screens":
            k, v = "last_screen", int(v) - 1
        target = lv.header if k in lv.header or any(k == f[0] for spec in mwl.PRIMARY for f in spec) else (
            sec if k in sec or any(k == f[0] for spec in mwl.SECONDARY.values() for f in spec) else None)
        if target is None:
            raise OpError(f"unknown header field {k!r} (primary: mwl.PRIMARY, secondary: mwl.SECONDARY)")
        old = target.get(k)
        v = type(old)(v) if isinstance(old, bool) else v
        if old == v:
            out.append(f"unchanged: {k} = {v}")
            continue
        target[k] = v
        out.append(f"{k}: {old} -> {v}")
    validate(lv)
    return out


@atomic
def set_exit(lv: mwl.Level, screen: int, dest: int, secondary: bool = False, water: bool = False) -> list[str]:
    """The screen exit of `screen` (pipes/doors on that screen lead to `dest`): replaced if present."""
    objs = _objs(lv)
    new = {"exit": screen, "dest": hx(dest, 3), "secondary": bool(secondary), "lm": False,
           "water_or_midway": bool(water)}
    for i, e in enumerate(objs):
        if e.get("exit") == screen:
            if e == new:
                return [f"unchanged: {describe(e)}"]
            objs[i] = new
            validate(lv)
            return [f"exit screen {screen}: {describe(e)} -> {describe(new)}"]
    objs.append(new)
    validate(lv)
    return [f"added {describe(new)}"]


@atomic
def set_entrance(lv: mwl.Level, id: int, **fields) -> list[str]:
    """Secondary entrance `id` (pipes/doors elsewhere can land here): fields per mwl.ENTRANCE, replaced if present.
    x/y/screen are the raw LDF fields (x 0-7 and y 0-15 index positions inside the screen)."""
    lst = lv.entrances.setdefault("list", [])
    base = {"id": hx(id, 3), "bg": 0, "fg": 0, "y": 0, "x": 0, "screen": 0, "slippery": False,
            "position_method2": False, "x_hi": 0, "dest_hi": bool(lv.number >> 8 & 1), "action": 0,
            "exit_to_overworld": False, "offset_hi": False, "y_hi": 0, "relative": False, "face_left": False,
            "water": False}
    known = {f[0] for spec in mwl.ENTRANCE.values() for f in spec}
    bad = set(fields) - known
    if bad:
        raise OpError(f"unknown entrance field(s) {', '.join(sorted(bad))} (mwl.ENTRANCE)")
    for i, e in enumerate(lst):
        if int(e.get("id", -1)) == id:
            new = {**e, **fields}
            if new == e:
                return [f"unchanged: entrance {id:03X}"]
            lst[i] = new
            validate(lv)
            return [f"entrance {id:03X}: " + ", ".join(f"{k} {e.get(k)} -> {v}" for k, v in fields.items()
                                                      if e.get(k) != v)]
    lst.append({**base, **fields})
    validate(lv)
    return [f"added entrance {id:03X} {describe(fields)}"]


@atomic
def set_main_entrance(lv: mwl.Level, x: int, y: int) -> list[str]:
    """Main entrance at player position (x px, y px; feet at y + 32) through the vanilla tables
    (SMWDisX bank_05.asm:7303-7318): y one of ENTRANCE_Y, x = screen * 256 + one of ENTRANCE_X[0:4].
    LM's free-position method (position_method2) is not modelled; `./rf level render` measures where Mario starts."""
    if y not in ENTRANCE_Y[:14]:
        raise OpError(f"main entrance y={y}: vanilla positions are {sorted(set(ENTRANCE_Y))} (feet = y + 32)")
    if x < 0 or x % 256 not in ENTRANCE_X[:4]:
        raise OpError(f"main entrance x={x}: must be screen * 256 + one of {ENTRANCE_X[:4]}")
    return set_header(lv, entrance_y=ENTRANCE_Y.index(y), entrance_x=ENTRANCE_X.index(x % 256),
                      entrance_screen=x // 256)


@atomic
def set_background(lv: mwl.Level, stock: int) -> list[str]:
    """Layer 2 = a stock background tilemap the ROM already holds, by its address (e.g. 0xFFD900, the hills
    behind levels 104/105). Lunar Magic imports an MWL's BG tilemap from the address in layer 2 section header
    bytes 4-6 and ignores the tilemap words (SMW-041: the hills appeared with an
    all-0000 tilemap); with address 0 no BG is loaded at all. The words stay all 0000 (no copied data)."""
    if not 0 <= stock <= 0xFFFFFF:
        raise OpError(f"background stock={stock:#x}: a 24-bit SNES address")
    head = blob(bytes([0x0C, 0, 0, 0, stock & 0xFF, stock >> 8 & 0xFF, stock >> 16 & 0xFF, 0]))
    new = {"section_header": head, "bg_tilemap": [" ".join(["0000"] * 16)] * 64}
    if lv.layer2 == new:
        return [f"unchanged: background {stock:06X}"]
    lv.layer2 = new
    return [f"background: stock tilemap at ${stock:06X}"]


# ---------------------------------------------------------------------------------------------- new level

MODES = {"horizontal": 0x00, "vertical": 0x07}   # mode 00 horizontal (105), 07 vertical (objects.VERTICAL_MODES)


def new_level(number: int, mode: str = "horizontal", screens: int = 4, tileset: int = 0,
              sprite_gfx: int = 0, music: int = 0, back_area_color: int = 2) -> mwl.Level:
    """An empty, original level: no objects, no sprites, no layer 2 background, the vanilla palette and graphics
    (header indices only, no copied data). Main entrance: x 16, feet on row 24 (vanilla tables, y index 11)."""
    if mode not in MODES:
        raise OpError(f"--mode {mode}: one of {', '.join(MODES)}")
    if not 1 <= screens <= MAX_SCREENS:
        raise OpError(f"--screens {screens}: 1-{MAX_SCREENS}")
    lv = mwl.Level(number=number)
    lv.mwl = {"lm_version": hx(0x0371, 4), "flags": "00*4", "comment": "Level Lab".ljust(48)}
    lv.header = {"bg_palette": 0, "last_screen": screens - 1, "back_area_color": back_area_color,
                 "mode": MODES[mode], "layer3_priority": False, "music": music, "sprite_gfx": sprite_gfx,
                 "timer": 2, "sprite_palette": 0, "fg_palette": 0, "item_memory": 0, "vertical_scroll": 0,
                 "fg_bg_gfx": tileset}
    sec = {name: (False if hi == lo else 0) for spec in mwl.SECONDARY.values() for name, hi, lo in spec}
    sec.update(entrance_y=11, entrance_fg=2, entrance_bg=2, bg_height=26, auto_screens=True)
    if mode == "vertical":
        sec.update(entrance_y=11, vertical_position=True)
    mid = {name: (False if hi == lo else 0) for spec in mwl.MIDWAY for name, hi, lo in spec}
    lv.info = {"secondary": sec, "midway": mid, "unused": "00 00 00", "padding": "00*46"}
    lv.layer1 = {"section_header": "00*8", "objects": []}
    lv.layer2 = {"section_header": "00*8", "primary_header": "00*5", "objects": []}
    lv.sprites = {"section_header": "00*8", "header": {"buoyancy": False, "no_layer2_interaction": False,
                                                        "new_system": False, "memory": 0}, "list": []}
    lv.palette = {"section_header": "00*8", "colors": ["0000"]}
    lv.entrances = {"section_header": "00*8", "list": []}
    lv.exanimation = {"section_header": "00*8", "data": ""}
    lv.exgfx = {slot: hx(0x007F, 4) for slot in mwl.EXGFX_SLOTS}
    lv.exgfx.update(SP4=hx(0xFFFF, 4), LG4=hx(0x002B, 4), LG3=hx(0x002A, 4), LG2=hx(0x0029, 4), LG1=hx(0x0028, 4))
    validate(lv)
    return lv
