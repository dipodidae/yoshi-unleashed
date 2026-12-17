"""Level patches: change a vanilla level without committing it (packs/smw/LEVELLAB.md "Level patches").

A patch file (`hacks/<h>/levels/patches/<name>.ops`) is a list of Level Lab ops and stamps. The build applies it
to the level exported from the human's own ROM, so the repo holds only our ops; the exported level and the
patched result stay under build/ (AGENTS.md "Legal"). Format, one statement per line, `#` starts a comment:

    level 0x106                          # the vanilla level to patch (exactly once, first)
    let COIL=Koopa.green.shellless       # $COIL in later lines is replaced by the value
    op header vertical_scroll=1          # any `./rf level op` (same k=v arguments)
    op place spr=$COIL extra=2 x=40 y=20
    stamp coil_ladder x=60 y=22 n=1      # any `./rf level stamp` (the hack's stamps win)

Every step runs the atomic, validated op it names; an error names the file and line.
"""
from __future__ import annotations

import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

from . import mwl, yamlio

PACK = Path(__file__).resolve().parents[1]
ROOT = PACK.parents[1]
CACHE = PACK / "build" / "vanilla"            # single vanilla exports when the full reference is not there
SUFFIX = ".ops"
_VAR = re.compile(r"\$([A-Z_][A-Z0-9_]*)")


class PatchError(ValueError):
    pass


@dataclass
class Step:
    line: int
    kind: str                 # "op" or "stamp"
    name: str                 # op name (place, delete, header, ...) or stamp name
    args: dict = field(default_factory=dict)


@dataclass
class Patch:
    level: int
    steps: list[Step]
    source: str = "<patch>"


def parse(text: str, source: str = "<patch>") -> Patch:
    from .cli import OPS, parse_kv
    level, steps, env = None, [], {}
    for n, raw in enumerate(text.splitlines(), 1):
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        where = f"{source}:{n}"
        missing = [v for v in _VAR.findall(line) if v not in env]
        if missing:
            raise PatchError(f"{where}: ${missing[0]} is not defined (let {missing[0]}=...)")
        line = _VAR.sub(lambda m: env[m.group(1)], line)
        word, *rest = line.split()
        if word == "level":
            if level is not None or steps or len(rest) != 1:
                raise PatchError(f"{where}: `level <hex>` comes once, before any op")
            level = int(rest[0], 16)
            if not 0 <= level <= 0x1FF:
                raise PatchError(f"{where}: level {rest[0]} outside 000-1FF")
        elif word == "let":
            m = re.fullmatch(r"([A-Z_][A-Z0-9_]*)=(\S+)", " ".join(rest))
            if not m:
                raise PatchError(f"{where}: let NAME=value (NAME in capitals, value without spaces)")
            env[m.group(1)] = m.group(2)
        elif word in ("op", "stamp"):
            if level is None:
                raise PatchError(f"{where}: `level <hex>` first")
            if not rest:
                raise PatchError(f"{where}: {word} needs a name")
            if word == "op" and rest[0] not in OPS:
                raise PatchError(f"{where}: unknown op {rest[0]!r}; ops: {', '.join(OPS)}")
            try:
                args = parse_kv(rest[1:])
            except ValueError as ex:
                raise PatchError(f"{where}: {ex}") from ex
            steps.append(Step(n, word, rest[0], args))
        else:
            raise PatchError(f"{where}: expected level, let, op or stamp, got {word!r}")
    if level is None:
        raise PatchError(f"{source}: no `level <hex>` line")
    return Patch(level, steps, source)


def apply(lv: mwl.Level, patch: Patch, hack: str | None = None) -> list[str]:
    """Run every step on lv (in place). Returns the ops' messages; raises PatchError naming the line."""
    from . import stamps
    from .cli import run_op
    if lv.number != patch.level:
        raise PatchError(f"{patch.source}: patches level {patch.level:03X}, got level {lv.number:03X}")
    out = []
    for s in patch.steps:
        try:
            if s.kind == "op":
                lines = run_op(lv, s.name, dict(s.args))
            else:
                lines = stamps.apply(lv, s.name, dict(s.args), hack)
        except KeyError as ex:
            raise PatchError(f"{patch.source}:{s.line}: {s.name}: missing {ex.args[0]}=") from ex
        except Exception as ex:                       # OpError, StampError, ValueError: all name the line
            raise PatchError(f"{patch.source}:{s.line}: {s.kind} {s.name}: {ex}") from ex
        unchanged = [ln for ln in lines if ln.startswith("unchanged")]
        if s.kind == "op" and s.name == "delete" and unchanged:
            raise PatchError(f"{patch.source}:{s.line}: delete matched nothing in vanilla {patch.level:03X} "
                             f"(a different ROM, or the op is wrong)")
        out += [f"{patch.source}:{s.line}: {ln}" for ln in lines]
    return out


def vanilla_mwl(level: int) -> bytes:
    """The vanilla level from the human's verified ROM: the full reference (`./rf level ref`) when present, else
    one Lunar Magic export cached in packs/smw/build/vanilla/ (both gitignored: Nintendo content)."""
    from . import guard, lm
    for d in (guard.REF, CACHE):
        f = d / f"level {level:03X}.mwl"
        if f.exists():
            return f.read_bytes()
    sys.path.insert(0, str(ROOT / "core"))
    from rf.pack import load_pack
    CACHE.mkdir(parents=True, exist_ok=True)
    rom = CACHE / "vanilla.smc"
    if not rom.exists():
        rom.write_bytes(load_pack("smw").verify_rom())
    lm.ensure_header(rom)
    tmp = CACHE / f"export {level:03X}.mwl"
    lm.export_level(rom, tmp, level)
    tmp.rename(CACHE / f"level {level:03X}.mwl")
    return (CACHE / f"level {level:03X}.mwl").read_bytes()


def hack_of(path: Path) -> str | None:
    """hacks/<h>/levels/patches/x.ops -> h (its stamps are searched first)."""
    parts = Path(path).resolve().parts
    return parts[parts.index("hacks") + 1] if "hacks" in parts else None


def build(path: Path, vanilla: bytes | None = None) -> tuple[mwl.Level, list[str]]:
    """Patch file -> the patched level (from the human's ROM unless `vanilla` MWL bytes are given)."""
    path = Path(path)
    p = parse(path.read_text(), path.name)
    lv = mwl.decode(vanilla if vanilla is not None else vanilla_mwl(p.level))
    return lv, apply(lv, p, hack_of(path))


def write_yaml(lv: mwl.Level, out: Path) -> Path:
    """The patched level as YAML, only ever under a build/ folder (it is mostly vanilla data)."""
    out = Path(out).resolve()
    if "build" not in out.parts:
        raise PatchError(f"refusing to write a patched (vanilla-derived) level outside a build/ folder: {out}")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(yamlio.dumps(lv, source=out.name))
    return out
