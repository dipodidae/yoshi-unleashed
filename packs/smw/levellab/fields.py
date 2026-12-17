"""Small codecs shared by the Level Lab modules: bitfields, compact hex blobs, hex ints for YAML."""
from __future__ import annotations

import re


class Hex(int):
    """An int that YAML writes as 0x.. (ids, raw bytes); reads back as a plain int."""

    width = 2

    def __new__(cls, v: int, width: int = 2):
        o = super().__new__(cls, v)
        o.width = width
        return o


def hx(v: int, width: int = 2) -> Hex:
    return Hex(v, width)


# A bitfield spec is a list of (name, high bit, low bit) over one byte (or a little-endian word). Bits no field
# covers are kept under "_rest" when nonzero, so decode -> encode is exact for any byte value.
def unpack_bits(value: int, spec, bits: int = 8, rest: str = "_rest") -> dict:
    out, covered = {}, 0
    for name, hi, lo in spec:
        mask = (1 << (hi - lo + 1)) - 1
        v = (value >> lo) & mask
        out[name] = bool(v) if hi == lo else v
        covered |= mask << lo
    left = value & ~covered & ((1 << bits) - 1)
    if left:
        out[rest] = hx(left)
    return out


def pack_bits(d: dict, spec, bits: int = 8, rest: str = "_rest") -> int:
    v = int(d.get(rest, 0))
    for name, hi, lo in spec:
        mask = (1 << (hi - lo + 1)) - 1
        x = int(d.get(name, 0))
        if x & ~mask:
            raise ValueError(f"{name}={x} does not fit in {hi - lo + 1} bits")
        v |= x << lo
    if v >> bits:
        raise ValueError(f"bitfield overflow: {v:#x}")
    return v


def blob(b: bytes) -> str:
    """Bytes as space-separated hex; runs of 4+ equal bytes as `XX*n` (e.g. padding `00*46`)."""
    toks, i = [], 0
    while i < len(b):
        j = i
        while j < len(b) and b[j] == b[i]:
            j += 1
        n = j - i
        if n >= 4:
            toks.append(f"{b[i]:02X}*{n}")
        else:
            toks += [f"{b[i]:02X}"] * n
        i = j
    return " ".join(toks)


def unblob(s) -> bytes:
    if s is None:
        return b""
    out = bytearray()
    for t in str(s).split():
        m = re.fullmatch(r"([0-9A-Fa-f]{2})\*(\d+)", t)
        if m:
            out += bytes([int(m.group(1), 16)]) * int(m.group(2))
        elif re.fullmatch(r"([0-9A-Fa-f]{2})+", t):
            out += bytes.fromhex(t)
        else:
            raise ValueError(f"bad hex token {t!r}")
    return bytes(out)


def words(b: bytes) -> list[int]:
    if len(b) % 2:
        raise ValueError("odd byte count for 16-bit words")
    return [b[i] | b[i + 1] << 8 for i in range(0, len(b), 2)]


def word_rows(ws: list[int], per_row: int = 16) -> list[str]:
    return [" ".join(f"{w:04X}" for w in ws[i:i + per_row]) for i in range(0, len(ws), per_row)]


def unword_rows(rows) -> bytes:
    out = bytearray()
    for r in rows or []:
        for t in str(r).split():
            w = int(t, 16)
            out += bytes([w & 0xFF, w >> 8])
    return bytes(out)
