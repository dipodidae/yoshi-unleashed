"""Game packs: everything romforge knows about one vanilla ROM (packs/<name>/pack.toml)."""
from __future__ import annotations

import tomllib
import zlib
from dataclasses import dataclass, field
from pathlib import Path

from .addr import mapper
from .errors import RfError, RomError
from .paths import PACKS_DIR, ROMS_DIR

COPIER_HEADER = 512


@dataclass
class Pack:
    name: str
    title: str
    size: int
    crc32: int
    mapper: str
    dir: Path | None = None
    checksum_pc: int | None = None                   # PC offset of the 4 internal-header checksum bytes
    budget: dict = field(default_factory=dict)       # frame_start / frame_end exec addresses (budget.lua)
    vendor: list = field(default_factory=list)       # [{name, url, commit}]
    raw: dict = field(default_factory=dict)

    @property
    def rom_path(self) -> Path:
        return ROMS_DIR / f"{self.name}.sfc"

    def snes_to_pc(self, addr: int) -> int:
        return mapper(self.mapper)[0](addr)

    def pc_to_snes(self, pc: int) -> int:
        return mapper(self.mapper)[1](pc)

    def verify_rom(self, path: Path | None = None) -> bytes:
        """Return the ROM bytes if `path` is exactly this pack's vanilla ROM. Never modifies the file."""
        path = Path(path or self.rom_path)
        if not path.exists():
            raise RomError(
                f"{path} not found. Put your own {self.title} ROM there: `./rf rom add {self.name} <file>`."
            )
        data = path.read_bytes()
        if len(data) == self.size + COPIER_HEADER:
            raise RomError(
                f"{path} has a {COPIER_HEADER}-byte copier header ({len(data)} bytes). romforge will not strip it "
                f"for you: remove it yourself (`tail -c +513 in.smc > out.sfc`) and add the result."
            )
        if len(data) != self.size:
            raise RomError(f"{path} is {len(data)} bytes; {self.title} must be exactly {self.size} bytes.")
        crc = zlib.crc32(data) & 0xFFFFFFFF
        if crc != self.crc32:
            raise RomError(f"{path} CRC32 is {crc:08X}; expected {self.crc32:08X} ({self.title}).")
        return data


def load_pack(name: str, packs_dir: Path = PACKS_DIR) -> Pack:
    d = packs_dir / name
    f = d / "pack.toml"
    if not f.exists():
        known = sorted(p.name for p in packs_dir.iterdir() if (p / "pack.toml").exists()) if packs_dir.exists() else []
        raise RfError(f"unknown pack '{name}' (known: {', '.join(known) or 'none'})")
    t = tomllib.loads(f.read_text())
    rom = t["rom"]
    return Pack(
        name=t["name"], title=t["title"], size=int(rom["size"]), crc32=int(str(rom["crc32"]), 16),
        mapper=rom["mapper"], dir=d,
        checksum_pc=int(str(rom["checksum_pc"]), 16) if "checksum_pc" in rom else None, budget=t.get("budget", {}), vendor=t.get("vendor", []), raw=t,
    )
