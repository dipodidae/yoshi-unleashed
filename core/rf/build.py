"""Build a hack: verify ROM -> copy -> ledger (static) -> asar -werror -> checksum -> ledger (ROM diff) -> BPS."""
from __future__ import annotations

import re
import shutil
import subprocess
import time
from pathlib import Path

from .errors import RfError
from .hack import Hack
from .ledger import check as ledger_check
from .paths import ROOT, rel
from .tools import tool


def asm_files(h: Hack):
    return sorted((h.dir / "src").rglob("*.asm")) + sorted(h.build_dir.glob("*_gen.asm"))


def check_ledger(h: Hack, with_rom: bool) -> str:
    pk = h.pack
    vanilla = built = None
    if with_rom:
        vanilla, built = pk.verify_rom(), h.rom.read_bytes()
        cs = pk.checksum_pc
        if cs is not None:            # the header checksum is rewritten by every build: not a hack byte
            built = built[:cs] + vanilla[cs:cs + 4] + built[cs + 4:]
    errors, changed = ledger_check(h.ledger, asm_files(h), pk.snes_to_pc, vanilla, built, pk.pc_to_snes)
    if errors:
        raise RfError("freespace ledger check failed:\n  - " + "\n  - ".join(errors))
    return f"ledger ok ({changed} changed bytes diffed)" if with_rom else "ledger ok (static)"


def fix_checksum(h: Hack) -> None:
    """Internal header checksum for power-of-two ROM sizes: sum of all bytes & $FFFF, with the
    4 checksum bytes counted as complement $FFFF + checksum $0000 (ported from HUSH tools/build.py)."""
    cs = h.pack.checksum_pc
    if cs is None:
        return
    data = bytearray(h.rom.read_bytes())
    if len(data) & (len(data) - 1):
        raise RfError(f"checksum fix-up only handles power-of-two ROM sizes (got {len(data)})")
    data[cs:cs + 4] = b"\xff\xff\x00\x00"
    s = sum(data) & 0xFFFF
    c = s ^ 0xFFFF
    data[cs:cs + 4] = bytes((c & 0xFF, c >> 8, s & 0xFF, s >> 8))
    h.rom.write_bytes(bytes(data))


# Build stamp (CORE-027): build/build-ok is deleted when a build starts and written only when it succeeds, holding
# the start time. `./rf test` refuses a ROM without it, or with a source file changed after that start.
STAMP = "build-ok"
# Never part of the ROM: folders of the hack that no build step reads, and markdown (asar never includes it,
# smw.overlay() skips it; FREESPACE.md/CREDITS.md feed checks, not bytes).
NOT_SOURCE_DIRS = {"build", "tests", "telemetry", "dist", "design", "spikes"}


def stamp_path(h: Hack) -> Path:
    return h.build_dir / STAMP


def newest_source(h: Hack) -> tuple[float, Path | None]:
    newest, which = 0.0, None
    for p in h.dir.rglob("*"):
        rel = p.relative_to(h.dir)
        if rel.parts[0] in NOT_SOURCE_DIRS or p.suffix == ".md" or not p.is_file():
            continue
        m = p.stat().st_mtime
        if m > newest:
            newest, which = m, p
    return newest, which


def stale_reason(h: Hack) -> str | None:
    """Why build/<h>.sfc must not be tested, or None when it is the product of a successful build of the
    current sources."""
    if not h.rom.exists():
        return f"{rel(h.rom)} missing: run ./rf build {h.name}"
    st = stamp_path(h)
    if not st.exists():
        return (f"the last ./rf build {h.name} failed or never finished ({rel(st)} missing), so "
                f"{h.rom.name} is an old ROM: fix the build first")
    try:
        started = float(st.read_text().split()[0])
    except (ValueError, IndexError):
        return f"{rel(st)} unreadable: run ./rf build {h.name}"
    newest, which = newest_source(h)
    if which is not None and newest > started:
        return f"{which.relative_to(h.dir)} changed after the last build: run ./rf build {h.name}"
    return None


def build(h: Hack, defines: dict[str, str] | None = None) -> None:
    """Build, keeping build/build-ok in step: gone while building or after a failure, written on success."""
    started = time.time()
    stamp_path(h).unlink(missing_ok=True)
    _build(h, defines)
    stamp_path(h).write_text(f"{started}\n")


def _build(h: Hack, defines: dict[str, str] | None = None) -> None:
    if h.pack.raw.get("build", {}).get("pipeline") == "smw":   # community toolchain pipeline (core/rf/smw.py)
        from . import smw
        smw.build(h)
        return
    h.pack.verify_rom()
    if not h.main_asm.exists():
        raise RfError(f"{h.main_asm} missing")
    print(check_ledger(h, with_rom=False))
    h.build_dir.mkdir(exist_ok=True)
    shutil.copyfile(h.pack.rom_path, h.rom)
    cmd = [tool("asar"), "-werror", "--fix-checksum=off", "--symbols=wla",
           f"--symbols-path={h.build_dir / (h.name + '.sym')}"]
    cmd += [f"-D{k}={v}" for k, v in (defines or {}).items()]
    cmd += [str(h.main_asm), str(h.rom)]
    r = subprocess.run(cmd, cwd=h.dir, capture_output=True, text=True)
    out = (r.stdout or "") + (r.stderr or "")
    if out.strip():
        print(out.rstrip())
    if r.returncode != 0 or re.search(r"\b(warning|error)\b", out, re.I):
        h.rom.unlink(missing_ok=True)
        raise RfError(f"asar reported problems (exit {r.returncode}); {h.rom.name} removed")
    fix_checksum(h)
    print(check_ledger(h, with_rom=True))
    print(f"built {h.rom.relative_to(ROOT)}")


def patch(h: Hack) -> None:
    build(h)
    vanilla = h.pack.rom_path
    if h.rom.read_bytes() == vanilla.read_bytes():
        h.bps.unlink(missing_ok=True)      # never leave a patch that no longer matches the build
        print("build is identical to vanilla: nothing to patch (old patch removed)")
        return
    h.bps.parent.mkdir(exist_ok=True)
    h.bps.unlink(missing_ok=True)
    r = subprocess.run([tool("flips"), "--create", "--bps", str(vanilla), str(h.rom), str(h.bps)],
                       capture_output=True, text=True)
    if r.returncode != 0 or not h.bps.exists():
        raise RfError(f"flips failed (exit {r.returncode}): {r.stdout}{r.stderr}")
    print(f"wrote {h.bps.relative_to(ROOT)} ({h.bps.stat().st_size} bytes)")
