"""./rf new <name> --pack <pack>: core/template/hack + packs/<pack>/template -> hacks/<name>."""
from __future__ import annotations

import re
import shutil
from datetime import date
from pathlib import Path

from .errors import RfError
from .pack import load_pack
from .paths import CORE, HACKS_DIR

NAME = re.compile(r"^[a-z][a-z0-9_]{1,30}$")


def _copy(src: Path, dst: Path, subs: dict[str, str]) -> None:
    for p in sorted(src.rglob("*")):
        rel = p.relative_to(src)
        out = dst / str(rel).replace("__name__", subs["name"])
        if p.is_dir():
            out.mkdir(parents=True, exist_ok=True)
            continue
        out.parent.mkdir(parents=True, exist_ok=True)
        try:
            text = p.read_text()
        except UnicodeDecodeError:
            shutil.copyfile(p, out)
            continue
        for k, v in subs.items():
            text = text.replace("{{" + k + "}}", v)
        out.write_text(text)


def new_hack(name: str, pack_name: str, title: str | None = None) -> Path:
    if not NAME.match(name):
        raise RfError(f"hack name '{name}' must be lowercase letters, digits, underscores (2-31 chars)")
    pack = load_pack(pack_name)
    dst = HACKS_DIR / name
    if dst.exists():
        raise RfError(f"{dst} already exists")
    subs = {"name": name, "title": title or name.replace("_", " ").title(), "pack": pack.name,
            "pack_title": pack.title, "date": date.today().isoformat()}
    _copy(CORE / "template" / "hack", dst, subs)
    if pack.dir and (pack.dir / "template").exists():
        _copy(pack.dir / "template", dst, subs)
    return dst
