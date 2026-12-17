"""ROM space ledger (a hack's src/FREESPACE.md). Ported from HUSH tools/check_freespace.py.

Static: rows parse and do not overlap; every `org` is a literal address inside a region;
automatic allocation (freecode/freedata/freespace/autoclean/prot) is banned.
ROM diff: every byte that differs between vanilla and the build lies inside regions
(a changed run may span several adjacent regions).
"""
from __future__ import annotations

import re
from pathlib import Path
from typing import Callable

ROW = re.compile(
    r"^\|\s*\$([0-9A-Fa-f]{6})\s*\|\s*\$([0-9A-Fa-f]{6})\s*\|\s*(free|hook)\s*\|\s*([^|]*?)\s*\|\s*([^|]*?)\s*\|\s*$"
)
ORG = re.compile(r"^\s*(?:[A-Za-z_][\w.]*:\s*)?org\s+(\S+)", re.IGNORECASE)
BANNED = re.compile(r"^\s*(freecode|freedata|freespace|autoclean|prot)\b", re.IGNORECASE)
LITERAL = re.compile(r"^\$([0-9A-Fa-f]{6})$")


class Region:
    def __init__(self, start: int, end: int, kind: str, owner: str, purpose: str, to_pc: Callable[[int], int]):
        self.start, self.end, self.kind, self.owner, self.purpose = start, end, kind, owner, purpose
        self.pc_start, self.pc_end = to_pc(start), to_pc(end)

    def __repr__(self) -> str:
        return f"${self.start:06X}-${self.end:06X} ({self.kind}, {self.owner})"


def load(ledger: Path, to_pc, errors: list[str], rom_size: int | None = None) -> list[Region]:
    if not ledger.exists():
        errors.append(f"{ledger} is missing")
        return []
    regions: list[Region] = []
    for n, line in enumerate(ledger.read_text().splitlines(), 1):
        if not line.startswith("|") or re.match(r"^\|\s*(Start|-)", line):
            continue
        m = ROW.match(line)
        if not m:
            errors.append(f"{ledger.name}:{n}: unparseable row (need | $BBAAAA | $BBAAAA | free/hook | file | purpose |)")
            continue
        try:
            r = Region(int(m.group(1), 16), int(m.group(2), 16), m.group(3), m.group(4), m.group(5), to_pc)
        except ValueError as ex:
            errors.append(f"{ledger.name}:{n}: {ex}")
            continue
        if r.pc_end < r.pc_start:
            errors.append(f"{ledger.name}:{n}: end before start: {r}")
        elif rom_size is not None and r.pc_end >= rom_size:
            errors.append(f"{ledger.name}:{n}: region beyond the {rom_size}-byte ROM: {r}")
        else:
            regions.append(r)
    ordered = sorted(regions, key=lambda r: r.pc_start)
    for a, b in zip(ordered, ordered[1:]):
        if b.pc_start <= a.pc_end:
            errors.append(f"{ledger.name}: regions overlap: {a} and {b}")
    return regions


def find(regions: list[Region], pc: int) -> Region | None:
    return next((r for r in regions if r.pc_start <= pc <= r.pc_end), None)


def check_orgs(regions, asm_files: list[Path], to_pc, errors: list[str]) -> int:
    count = 0
    for path in asm_files:
        for n, raw in enumerate(path.read_text().splitlines(), 1):
            line = raw.split(";", 1)[0]
            where = f"{path.name}:{n}"
            if BANNED.match(line):
                errors.append(f"{where}: automatic allocation is banned ({line.strip()}); use `org` + a ledger row")
                continue
            m = ORG.match(line)
            if not m:
                continue
            count += 1
            lit = LITERAL.match(m.group(1).strip())
            if not lit:
                errors.append(f"{where}: `org {m.group(1)}` must be a literal $BBAAAA address so it can be checked")
                continue
            addr = int(lit.group(1), 16)
            try:
                pc = to_pc(addr)
            except ValueError as ex:
                errors.append(f"{where}: {ex}")
                continue
            if find(regions, pc) is None:
                errors.append(f"{where}: `org ${addr:06X}` is outside every region in FREESPACE.md")
    return count


def check_diff(regions, vanilla: bytes, built: bytes, pc_to_snes, errors: list[str]) -> int:
    if len(built) != len(vanilla):
        errors.append(f"built ROM is {len(built)} bytes; vanilla is {len(vanilla)}. ROM expansion needs a spec + ledger change")
    n = min(len(vanilla), len(built))
    changed = reported = 0
    i = 0
    while i < n:
        if vanilla[i] == built[i]:
            i += 1
            continue
        j = i
        while j < n and vanilla[j] != built[j]:
            j += 1
        changed += j - i
        pos, bad = i, None
        while pos < j:
            r = find(regions, pos)
            if r is None:
                bad = pos
                break
            pos = r.pc_end + 1
        if bad is not None:
            if reported < 10:
                errors.append(
                    f"ROM bytes ${pc_to_snes(i):06X}-${pc_to_snes(j - 1):06X} ({j - i} bytes) changed outside any "
                    f"FREESPACE.md region (first uncovered byte ${pc_to_snes(bad):06X})"
                )
            reported += 1
        i = j
    if reported > 10:
        errors.append(f"... and {reported - 10} more out-of-ledger runs")
    return changed


def check(ledger: Path, asm_files: list[Path], to_pc, vanilla: bytes | None = None, built: bytes | None = None,
          pc_to_snes=None) -> tuple[list[str], int]:
    """Returns (errors, changed_bytes). Empty errors = clean. pc_to_snes is needed only for the ROM diff."""
    errors: list[str] = []
    regions = load(ledger, to_pc, errors, len(vanilla) if vanilla else None)
    check_orgs(regions, asm_files, to_pc, errors)
    changed = 0
    if vanilla is not None and built is not None:
        if pc_to_snes is None:
            raise ValueError("ledger.check: pc_to_snes is required with a ROM diff")
        changed = check_diff(regions, vanilla, built, pc_to_snes, errors)
    return errors, changed
