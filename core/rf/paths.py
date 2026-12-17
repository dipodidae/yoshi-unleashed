"""Repository layout. Every path the tools use is derived from here."""
from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CORE = ROOT / "core"
LUA_DIR = CORE / "lua"
PACKS_DIR = ROOT / "packs"
HACKS_DIR = ROOT / "hacks"
ROMS_DIR = ROOT / "roms"
TOOLS_DIR = ROOT / ".tools"


def rel(p: Path) -> str:
    """`p` relative to the repo root when it is inside it (messages), else as given."""
    p = Path(p)
    return str(p.resolve().relative_to(ROOT)) if p.resolve().is_relative_to(ROOT) else str(p)
