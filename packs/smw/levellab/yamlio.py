"""Level <-> YAML text. Schema: packs/smw/LEVELLAB.md. One object or sprite per line, ids/raw bytes in hex,
coordinates in 16x16 tiles from the level's top-left. Comments are allowed anywhere and ignored on load."""
from __future__ import annotations

import yaml

from . import mwl
from .fields import Hex

FORMAT = "levellab/0"
ORDER = ("header", "info", "layer1", "layer2", "sprites", "entrances", "exgfx", "exanimation", "palette", "mwl")


class _Flow(dict):
    """A mapping written on one line (objects, sprites, entrances)."""


class _Dumper(getattr(yaml, "CSafeDumper", yaml.SafeDumper)):   # libyaml when present: ~10x faster
    pass


_Dumper.add_representer(Hex, lambda d, v: d.represent_scalar("tag:yaml.org,2002:int", f"0x{int(v):0{v.width}X}"))
_Dumper.add_representer(_Flow, lambda d, v: d.represent_mapping("tag:yaml.org,2002:map", v.items(), flow_style=True))
_Dumper.add_representer(dict, lambda d, v: d.represent_mapping("tag:yaml.org,2002:map", v.items(), flow_style=False))


class _Loader(getattr(yaml, "CSafeLoader", yaml.SafeLoader)):
    pass


def _int(loader, node):
    """0x.. scalars load as Hex with their digit count, so load -> dumps writes them back the same way (ops)."""
    v = loader.construct_yaml_int(node)
    t = node.value.replace("_", "")
    return Hex(v, len(t) - 2) if t.lower().startswith("0x") and isinstance(v, int) else v


_Loader.add_constructor("tag:yaml.org,2002:int", _int)


def _flow_lists(d: dict) -> dict:
    out = {}
    for k, v in d.items():
        if isinstance(v, list) and v and isinstance(v[0], dict):
            v = [_Flow(e) for e in v]
        out[k] = v
    return out


def to_dict(lv: mwl.Level) -> dict:
    d = {"format": FORMAT, "level": Hex(lv.number, 3)}
    for k in ORDER:
        v = getattr(lv, k)
        d[k] = _flow_lists(v) if isinstance(v, dict) else v
    return d


def from_dict(d: dict) -> mwl.Level:
    if d.get("format") != FORMAT:
        raise ValueError(f"not a Level Lab file (format: {d.get('format')!r}, expected {FORMAT})")
    lv = mwl.Level(number=int(d["level"]))
    for k in ORDER:
        v = d.get(k) or {}
        setattr(lv, k, {kk: ([dict(e) for e in vv] if isinstance(vv, list) and vv and isinstance(vv[0], dict) else vv)
                        for kk, vv in v.items()})
    return lv


def dumps(lv: mwl.Level, source: str = "") -> str:
    l1 = len(lv.layer1.get("objects", []))
    note = (f"# Level Lab level {lv.number:03X}{(' from ' + source) if source else ''}. Schema: packs/smw/LEVELLAB.md\n"
            f"# mode {lv.header.get('mode', 0):02X} ({'vertical' if lv.vertical else 'horizontal'}), tileset "
            f"{lv.tileset}, {lv.header.get('last_screen', 0) + 1} screens, {l1} layer 1 objects, "
            f"{len(lv.sprites.get('list', []))} sprites. x/y are 16x16 tiles; names: levellab/names_gen.py\n")
    return note + yaml.dump(to_dict(lv), Dumper=_Dumper, sort_keys=False, width=200, allow_unicode=True)


def loads(text: str) -> mwl.Level:
    return from_dict(yaml.load(text, Loader=_Loader))


def mwl_to_yaml(b: bytes, sprite_sizes: bytes | None = None, source: str = "") -> str:
    return dumps(mwl.decode(b, sprite_sizes), source)


def yaml_to_mwl(text: str) -> bytes:
    return mwl.encode(loads(text))
