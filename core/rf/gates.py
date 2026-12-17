"""Process checks `./rf check` runs before building: warnings, never failures.

CORE-001 (play before you build): while a hack is at milestone M0 and its M0 feel gate has no 👍, its levels must
stay a debug room. "Beyond a debug room" is measured on `levels/`:
  - more than one level file (`*.yaml` Level Lab levels plus `*.mwl`), or
  - one Level Lab level longer than DEBUG_ROOM_SCREENS screens (`header.last_screen` + 1).
The gate counts as passed when the Status (last) cell of the `| M0-GATE |` row of `design/backlog.md` has 👍.
"""
from __future__ import annotations

import re
from pathlib import Path

DEBUG_ROOM_SCREENS = 8   # screw_lab (the M0 debug room) is 6; Coil Cliffs (a real level) is 15

_LAST_SCREEN = re.compile(r"^\s+last_screen:\s*(0x[0-9A-Fa-f]+|\d+)\s*$", re.M)


def m0_gate_passed(backlog: Path) -> bool:
    if not backlog.exists():
        return False
    for line in backlog.read_text().splitlines():
        if re.match(r"\|\s*M0-GATE\s*\|", line):
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            return "👍" in cells[-1]   # Status, the last cell: the Task cell itself says "👍/👎 + one line"
    return False


def level_screens(f: Path) -> int | None:
    """Screens of a Level Lab yaml (header.last_screen + 1, packs/smw/LEVELLAB.md); None when unknown (.mwl)."""
    if f.suffix != ".yaml":
        return None
    m = _LAST_SCREEN.search(f.read_text())
    return int(m.group(1), 0) + 1 if m else None


def beyond_debug_room(levels: Path) -> str | None:
    """Why levels/ is more than a debug room, or None."""
    files = sorted(list(levels.glob("*.yaml")) + list(levels.glob("*.mwl"))) if levels.is_dir() else []
    if len(files) > 1:
        return f"{len(files)} level files ({', '.join(f.name for f in files)})"
    for f in files:
        n = level_screens(f)
        if n is not None and n > DEBUG_ROOM_SCREENS:
            return f"{f.name} is {n} screens (> {DEBUG_ROOM_SCREENS})"
    return None


def core001_warning(hack_dir: Path, milestone: str | None) -> str | None:
    """One-line CORE-001 warning, or None."""
    if (milestone or "").upper() != "M0" or m0_gate_passed(hack_dir / "design" / "backlog.md"):
        return None
    why = beyond_debug_room(hack_dir / "levels")
    if why is None:
        return None
    return (f"WARNING CORE-001 (play before you build): milestone M0, M0-GATE has no 👍, but levels/ is past a "
            f"debug room: {why}")
