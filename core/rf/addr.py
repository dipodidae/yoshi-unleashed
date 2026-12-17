"""SNES address <-> ROM file offset. Only mappers whose mapping is verified are implemented.

LoROM: ported from HUSH tools/common.py (verified there against the ALttP ROM and vendor disassemblies).
SA-1 (`sa1rom`, default Super MMC banks 0,1,2,3): asar 1.91 `src/asar/libsmw.h:94-104` (snes->pc),
`:161-168` (pc->snes), `libsmw.cpp:10` (default blocks); SA-1 Pack `docs/memory-map-summary.html` ("LoROM banks":
$00-$1F = 1st MiB, $20-$3F = 2nd, $80-$9F = 3rd, $A0-$BF = 4th; "HiROM banks" $C0-$FF the same 4 MiB).
"""
from __future__ import annotations

from .errors import RfError


def lorom_to_pc(addr: int) -> int:
    bank, off = (addr >> 16) & 0xFF, addr & 0xFFFF
    if off < 0x8000:
        raise ValueError(f"${addr:06X} is not a LoROM ROM address (offset < $8000)")
    if bank in range(0x40, 0x70) or bank in range(0x7E, 0x80) or bank >= 0xFE:
        raise ValueError(f"${addr:06X} is outside LoROM ROM banks")
    return ((bank & 0x7F) * 0x8000) + (off - 0x8000)


def pc_to_lorom(pc: int) -> int:
    return (((pc // 0x8000) & 0x7F) << 16) | (0x8000 + pc % 0x8000)


SA1_BLOCKS = {0x00: 0, 0x20: 1, 0x80: 2, 0xA0: 3}     # LoROM bank group (bank & $E0) -> 1 MiB block


def sa1rom_to_pc(addr: int) -> int:
    bank, off = (addr >> 16) & 0xFF, addr & 0xFFFF
    if bank >= 0xC0:                                   # HiROM view: $C0-$CF block 0 ... $F0-$FF block 3
        return ((bank - 0xC0) << 16) | off
    if off < 0x8000 or (bank & 0xE0) not in SA1_BLOCKS:
        raise ValueError(f"${addr:06X} is not an SA-1 ROM address (LoROM $00-$3F/$80-$BF:8000-FFFF or $C0-$FF)")
    return (SA1_BLOCKS[bank & 0xE0] << 20) | ((bank & 0x1F) << 15) | (off - 0x8000)


def pc_to_sa1rom(pc: int) -> int:
    if not 0 <= pc < 0x400000:
        raise ValueError(f"PC 0x{pc:X} is beyond a 4 MiB SA-1 ROM")
    group = {v: k for k, v in SA1_BLOCKS.items()}[pc >> 20]
    return ((group | ((pc >> 15) & 0x1F)) << 16) | 0x8000 | (pc & 0x7FFF)


MAPPERS = {"lorom": (lorom_to_pc, pc_to_lorom), "sa1rom": (sa1rom_to_pc, pc_to_sa1rom)}


def mapper(name: str):
    """(snes_to_pc, pc_to_snes) for a mapper name; unknown mappers fail loudly instead of guessing."""
    try:
        return MAPPERS[name]
    except KeyError:
        raise RfError(
            f"mapper '{name}' is not implemented. Add it to core/rf/addr.py with a cited source "
            f"and a unit test (known: {', '.join(MAPPERS)})"
        ) from None
