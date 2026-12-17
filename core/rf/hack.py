"""A hack: hacks/<name>/hack.toml names its pack; everything else lives in the folder."""
from __future__ import annotations

import tomllib
from dataclasses import dataclass
from pathlib import Path

from .errors import RfError
from .pack import Pack, load_pack
from .paths import HACKS_DIR


@dataclass
class Hack:
    name: str
    title: str
    dir: Path
    pack: Pack
    raw: dict

    @property
    def build_dir(self) -> Path:
        return self.dir / "build"

    @property
    def rom(self) -> Path:
        return self.build_dir / f"{self.name}.sfc"

    @property
    def bps(self) -> Path:
        return self.dir / "dist" / f"{self.name}.bps"

    @property
    def main_asm(self) -> Path:
        return self.dir / self.raw.get("build", {}).get("main", "src/main.asm")

    @property
    def ledger(self) -> Path:
        return self.dir / "src" / "FREESPACE.md"


def all_hacks() -> list[str]:
    return sorted(p.name for p in HACKS_DIR.iterdir() if (p / "hack.toml").exists()) if HACKS_DIR.exists() else []


def load_hack(name: str) -> Hack:
    d = HACKS_DIR / name
    f = d / "hack.toml"
    if not f.exists():
        raise RfError(f"unknown hack '{name}' (known: {', '.join(all_hacks()) or 'none'}). Create one: ./rf new <name> --pack <pack>")
    t = tomllib.loads(f.read_text())
    return Hack(t["name"], t.get("title", t["name"]), d, load_pack(t["pack"]), t)
