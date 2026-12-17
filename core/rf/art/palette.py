"""Palettes: an ordered list of named colours. Index 0 is always transparent ('.')."""
from __future__ import annotations

import tomllib
from dataclasses import dataclass, field
from pathlib import Path

TRANSPARENT = "."


def rgb_to_bgr15(r: int, g: int, b: int) -> int:
    """8-bit RGB -> SNES 15-bit colour word 0bbbbbgggggrrrrr (low 3 bits of each channel dropped)."""
    return (r >> 3) | ((g >> 3) << 5) | ((b >> 3) << 10)


def bgr15_to_rgb(w: int) -> tuple[int, int, int]:
    """Back to 8-bit for previews (5-bit value scaled to 0..255)."""
    return tuple(((w >> s) & 31) * 255 // 31 for s in (0, 5, 10))


def parse_hex(h: str) -> tuple[int, int, int]:
    h = h.lstrip("#")
    if len(h) != 6:
        raise ValueError(f"colour '{h}' must be #RRGGBB")
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


@dataclass
class Palette:
    name: str
    chars: list[str]                       # index i+1 -> chars[i]
    rgb: list[tuple[int, int, int]]
    roles: list[str]
    outline: dict[str, str] = field(default_factory=dict)   # fill char -> outline char ('default' key)
    backdrop: tuple[int, int, int] = (0, 0, 0)
    path: Path | None = None

    @classmethod
    def load(cls, path: Path) -> "Palette":
        t = tomllib.loads(Path(path).read_text())
        chars, rgb, roles = [], [], []
        for entry in t["colors"]:
            c, hx, role = (list(entry) + [""])[:3]
            if len(c) != 1 or c == TRANSPARENT:
                raise ValueError(f"{path}: palette char '{c}' must be one character and not '.'")
            if c in chars:
                raise ValueError(f"{path}: palette char '{c}' used twice")
            chars.append(c)
            rgb.append(parse_hex(hx))
            roles.append(role)
        return cls(t.get("name", Path(path).stem), chars, rgb, roles, dict(t.get("outline", {})),
                   parse_hex(t.get("backdrop", "#000000")), Path(path))

    def index(self, ch: str) -> int:
        if ch == TRANSPARENT:
            return 0
        try:
            return self.chars.index(ch) + 1
        except ValueError:
            raise KeyError(ch) from None

    def outline_index(self, fill_index: int) -> int | None:
        """Outline colour for pixels next to `fill_index` (per-colour map, then 'default'); None = no outline."""
        ch = self.chars[fill_index - 1]
        o = self.outline.get(ch, self.outline.get("default"))
        return self.index(o) if o else None

    def words(self) -> list[int]:
        return [rgb_to_bgr15(*self.backdrop)] + [rgb_to_bgr15(*c) for c in self.rgb]
