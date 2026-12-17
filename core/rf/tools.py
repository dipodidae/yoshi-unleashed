"""External tools: env override RF_<NAME>, then .tools/bin, then PATH."""
from __future__ import annotations

import os
import shutil

from .errors import RfError
from .paths import TOOLS_DIR


def tool(name: str) -> str:
    env = os.environ.get(f"RF_{name.upper()}")
    if env:
        return env
    local = TOOLS_DIR / "bin" / name
    if local.exists():
        return str(local)
    found = shutil.which(name)
    if found:
        return found
    raise RfError(f"{name} not found. Run `make setup` (or set RF_{name.upper()}).")


def mesen() -> str:
    p = os.environ.get("RF_MESEN") or str(TOOLS_DIR / "mesen" / "Mesen")
    if not os.path.exists(p):
        raise RfError(f"MesenCE not found at {p}. Run `make setup` (or set RF_MESEN).")
    return p
