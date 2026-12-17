"""Lunar Magic 3.71 command line under Wine: export/import .mwl levels.

Invocations (SMW-020, SMW-072; arg order from LunarHelper Program.cs, MaddyThorson/LunarHelper):
  -ExportLevel      <rom> <out.mwl> <level hex>
  -ImportLevel      <rom> <in.mwl> [<dest level hex>]
  -ExportMultLevels <rom> <dir\\prefix>      (only exports levels LM has saved: 0 on a vanilla ROM)
  -ImportMultLevels <rom> <dir>

LM adds a 0x200 copier header to a headerless ROM on the first run (SMW-006), so only ever hand it a work
copy under packs/smw/build/, never roms/.
"""
from __future__ import annotations

import os
import re
import subprocess
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
LM_EXE = ROOT / ".tools" / "smw" / "lm371" / "x64" / "Lunar Magic.exe"
WINEPREFIX = ROOT / ".tools" / "smw" / "wineprefix"
HEADER = 0x200
VANILLA_LEVELS = range(0x200)   # level numbers 000-1FF (pointer tables hold 0x200 entries, Level_Data_Format)


class LMError(RuntimeError):
    pass


def wine_path(p: Path) -> str:
    """Absolute Windows path on Wine's Z: drive (PIXI notes: Unix paths resolve relative to the ROM)."""
    return "Z:" + str(Path(p).resolve()).replace("/", "\\")


def run(*args: str, cwd: Path | None = None, timeout: int = 60) -> str:
    if not LM_EXE.exists():
        raise LMError(f"{LM_EXE} missing: run `make setup` (pack.toml [[tool]] lunar-magic)")
    env = dict(os.environ, WINEPREFIX=str(WINEPREFIX), WINEDEBUG="-all")
    try:
        r = subprocess.run(["wine", str(LM_EXE), *args], cwd=cwd, env=env, capture_output=True, text=True,
                           timeout=timeout, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired as ex:
        out = ex.stdout.decode(errors="replace") if isinstance(ex.stdout, bytes) else (ex.stdout or "")
        if "Restore System" in out:   # LM sits in a file dialog; run() already killed it
            raise LMError(f"Lunar Magic {args[0]} wants the original ROM: call ensure_restore() first. {out.strip()}")
        raise
    out = (r.stdout or "") + (r.stderr or "")
    if r.returncode != 0:
        raise LMError(f"Lunar Magic {args[0]} failed ({r.returncode}): {out.strip()}")
    return out


def ensure_restore(rom: Path, vanilla: bytes) -> None:
    """LM's restore system needs <rom dir>/sysLMRestore/smwOrig.smc (the headered vanilla ROM) before it changes
    a ROM it did not create there itself; without it LM opens a file browser and hangs (SMW-074)."""
    d = Path(rom).resolve().parent / "sysLMRestore"
    orig = d / "smwOrig.smc"
    if not orig.exists():
        d.mkdir(exist_ok=True)
        orig.write_bytes(bytes(HEADER) + vanilla if len(vanilla) % 0x8000 == 0 else vanilla)


def ensure_header(rom: Path) -> None:
    """Add LM's 0x200 header ourselves so parallel LM runs never race to rewrite the ROM."""
    data = Path(rom).read_bytes()
    if len(data) % 0x8000 == 0:
        Path(rom).write_bytes(bytes(HEADER) + data)


def export_level(rom: Path, out: Path, level: int) -> Path:
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    msg = run("-ExportLevel", wine_path(rom), wine_path(out), f"{level:X}")
    if not out.exists():
        raise LMError(f"no {out} after -ExportLevel {level:X}: {msg.strip()}")
    return out


def import_level(rom: Path, mwl: Path, level: int | None = None) -> str:
    args = ["-ImportLevel", wine_path(rom), wine_path(mwl)]
    if level is not None:
        args.append(f"{level:X}")
    msg = run(*args)
    if re.search(r"error|fail|invalid", msg, re.I):
        raise LMError(f"-ImportLevel {mwl}: {msg.strip()}")
    return msg


def export_all(rom: Path, outdir: Path, levels=VANILLA_LEVELS, jobs: int = 8) -> list[Path]:
    """Every level to <outdir>/level <hex>.mwl, one -ExportLevel per level (-ExportMultLevels skips unsaved ones)."""
    ensure_header(rom)
    outdir = Path(outdir)

    def one(n: int) -> Path:
        out = outdir / f"level {n:03X}.mwl"
        try:
            return export_level(rom, out, n)
        except subprocess.TimeoutExpired:   # seen once: an LM process hung after writing (parallel first start)
            return export_level(rom, out, n)

    with ThreadPoolExecutor(max_workers=jobs) as ex:
        return list(ex.map(one, levels))


def export_mult(rom: Path, prefix: Path) -> str:
    return run("-ExportMultLevels", wine_path(rom), wine_path(prefix))


def import_mult(rom: Path, folder: Path) -> str:
    return run("-ImportMultLevels", wine_path(rom), wine_path(folder))
