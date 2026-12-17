"""SMW build pipeline (pack.toml [build] pipeline = "smw"). Facts and quirks: packs/smw/notes/INDEX.md.

Base stage (cached per tool pins in packs/smw/build/base/<key>/):
  vanilla -> Lunar Magic -ExpandROM 4MB -> asar SA-1 Pack sa1.asm -> LM export + import level 105 (LM hijacks).
Hack stage (hacks/<h>/build/), on a copy of the base, steps from hack.toml [smw] steps:
  art bg (gfx/bg.toml) + asar (our src/main.asm, -werror) -> exgfx (gfx sheets) -> levels (LM) -> pixi -> gps -> uberasm -> addmusick
  -> header checksum -> strip LM's 0x200 header -> build/<h>.sfc.
Each tool runs in a scratch copy of its folder (build/tools/<tool>/) with the hack's files overlaid, so .tools/
stays pristine. Logs: build/logs/<step>.log. Any non-zero exit fails the build.

Ledger (DESIGN.md "SMW pack"): our code lives in FREESPACE.md regions. The base must leave every `free` region
empty; our asar step may change bytes only inside regions; `free` regions must be fully RATS-tiled after it;
and no later tool may change a byte inside any region.
"""
from __future__ import annotations

import hashlib
import json
import os
import re
import shlex
import shutil
import subprocess
from pathlib import Path

from . import ledger
from .addr import mapper
from .errors import RfError
from .hack import Hack
from .pack import Pack
from .paths import ROOT, TOOLS_DIR, rel
from .tools import tool

PIPELINE_VERSION = 1                 # bump when the base stage changes: invalidates every cached base
BASE_FIXES = "base/sa1_fixes.asm"    # pack-owned fixes to the pinned SA-1 Pack code, applied after it (its hash is in the key)
HEADER = 0x200                       # Lunar Magic adds a copier header (SMW-006)
STEPS = ("asar", "exgfx", "levels", "pixi", "gps", "uberasm", "addmusick")
GFX_USERS = ("pixi", "gps", "uberasm")     # tools whose code may incsrc/incbin ../gfx/ (step exgfx output)
ANSI = re.compile(r"\x1b\[[0-9;?]*[A-Za-z]|\r")
LM_TIMEOUT = 120                     # LM falls back to a GUI dialog when it can't proceed: never wait forever
# Error markers, checked even when a tool exits 0 (CORE-027; the exit codes have been reliable, SMW-019).
# asar's error line, used by every tool that embeds asar (asar interface-cli.cpp:49, interface-lib.cpp:110);
# UberASM's abort (src UberASMTool/Program.cs Abort); AddmusicK's (AddmusicK.cpp:943, Music.cpp:2984);
# Lunar Magic's (SMW-019). GPS and PIXI print free-form errors and exit non-zero (gps main.cpp:72-75 exit(-1)).
ERROR_MARKERS = re.compile(r"\berror: \(E\d+\)|Some errors occured while running UberASM Tool|"
                           r"Compilation aborted|Requested operation failed")


# --------------------------------------------------------------------------------------------- tool plumbing

def build_cfg(pack: Pack) -> dict:
    return pack.raw.get("build", {})


def out_size(pack: Pack) -> int:
    return int(build_cfg(pack)["size"])


def to_pc(pack: Pack):
    return mapper(build_cfg(pack)["mapper"])[0]


def to_snes(pack: Pack):
    return mapper(build_cfg(pack)["mapper"])[1]


def tool_entry(pack: Pack, name: str) -> dict:
    for t in pack.raw.get("tool", []):
        if t["name"] == name:
            return t
    raise RfError(f"pack {pack.name}: no [[tool]] named {name}")


def tool_dir(pack: Pack, name: str) -> Path:
    d = TOOLS_DIR / pack.name / tool_entry(pack, name)["dir"]
    if not d.is_dir():
        raise RfError(f"{d} missing. Run `./rf tools {pack.name}` (downloads and verifies the pinned tools).")
    return d


def native_dir(pack: Pack, name: str) -> Path:
    d = TOOLS_DIR / pack.name / pack.raw["native"][name]["dir"]
    if not d.is_dir():
        raise RfError(f"{d} missing. Run `./rf tools {pack.name}`.")
    return d


def winpath(p: Path) -> str:
    """Wine maps the Unix root to drive Z:. PIXI resolves a Unix path relative to the ROM (SMW-009)."""
    return "Z:" + str(Path(p).resolve()).replace("/", "\\")


def wine_env(pack: Pack) -> dict:
    env = os.environ.copy()
    # mscoree/mshtml off: a fresh prefix would otherwise ask to install Mono/Gecko in a GUI dialog
    env.update(WINEPREFIX=str(TOOLS_DIR / pack.name / "wineprefix"), WINEDEBUG="-all",
               WINEDLLOVERRIDES="mscoree,mshtml=")
    return env


def run(step: str, cmd: list[str], log: Path, cwd: Path, env: dict | None = None, pty: bool = False,
        timeout: int = 300) -> str:
    """Run one tool; write its cleaned output to `log`; raise on a non-zero exit or a timeout."""
    if pty:     # PIXI and AddmusicK abort without a console (SMW-009, SMW-011); `script -e` passes the exit code through
        cmd = ["script", "-qec", shlex.join(cmd), "/dev/null"]
    log.parent.mkdir(parents=True, exist_ok=True)
    try:
        r = subprocess.run(cmd, cwd=cwd, env=env, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                           errors="replace", timeout=timeout)
        out, rc = ANSI.sub("", (r.stdout or "") + (r.stderr or "")), r.returncode
    except subprocess.TimeoutExpired as ex:
        out = ANSI.sub("", (ex.stdout or b"").decode(errors="replace") if isinstance(ex.stdout, bytes) else (ex.stdout or ""))
        out += f"\n[rf] timed out after {timeout}s (a tool waiting for a GUI dialog looks like this)\n"
        rc = -1
    with log.open("a") as f:
        f.write(f"$ {shlex.join(cmd)}\n{out}\n[rf] exit {rc}\n\n")
    marker = ERROR_MARKERS.search(out)
    if rc != 0 or marker:
        tail = "\n".join(out.strip().splitlines()[-12:])
        why = f"exit {rc}" if rc != 0 else f"exit 0 but printed {marker.group(0)!r}"
        raise RfError(f"{step} failed ({why}); full log: {rel(log)}\n{tail}")
    return out

def lunar_magic(pack: Pack, args: list[str], log: Path, cwd: Path) -> str:
    exe = tool_dir(pack, "lunar-magic") / tool_entry(pack, "lunar-magic")["exe"]
    return run("lunar-magic", ["wine", str(exe)] + args, log, cwd, env=wine_env(pack), timeout=LM_TIMEOUT)


# --------------------------------------------------------------------------------------------- base stage

def base_key(pack: Pack) -> str:
    fixes = pack.dir / BASE_FIXES
    pins = {"v": PIPELINE_VERSION, "crc32": pack.crc32, "tools": pack.raw.get("tool", []),
            "native": pack.raw.get("native", {}), "build": build_cfg(pack),
            "fixes": hashlib.sha256(fixes.read_bytes()).hexdigest() if fixes.exists() else None}
    return hashlib.sha256(json.dumps(pins, sort_keys=True).encode()).hexdigest()[:16]


def ensure_base(pack: Pack) -> Path:
    """The SA-1 base ROM (headered, base.smc) for this pack's tool pins; built once, then reused."""
    d = pack.dir / "build" / "base" / base_key(pack)
    if (d / "ok").exists():
        return d
    print(f"building the SMW SA-1 base (cached in {d.relative_to(ROOT)}) ...", flush=True)
    shutil.rmtree(d, ignore_errors=True)
    d.mkdir(parents=True)
    rom, logs = d / "base.smc", d / "logs"
    rom.write_bytes(pack.verify_rom())          # a copy in build/ (gitignored); the human's file is never touched
    lunar_magic(pack, ["-ExpandROM", winpath(rom), "4MB"], logs / "lm-expand.log", d)
    sa1 = tool_dir(pack, "sa1-pack") / tool_entry(pack, "sa1-pack")["exe"]
    # asar treats a `.smc` file as headered (asar libsmw.cpp openrom: header = extension is .smc).
    # Pinned community code: its deprecation warnings are not ours, so no -werror here.
    run("sa1-pack", [tool("asar"), str(sa1), str(rom)], logs / "sa1-pack.log", sa1.parent)
    fixes = pack.dir / BASE_FIXES
    if fixes.exists():                         # ours: -werror (CORE-008)
        run("sa1-fixes", [tool("asar"), "-werror", str(fixes), str(rom)], logs / "sa1-fixes.log", fixes.parent)
    mwl = d / "l105.mwl"                       # export + import one level: LM installs its own hijacks
    lunar_magic(pack, ["-ExportLevel", winpath(rom), winpath(mwl), "105"], logs / "lm-level.log", d)
    lunar_magic(pack, ["-ImportLevel", winpath(rom), winpath(mwl)], logs / "lm-level.log", d)
    data = rom.read_bytes()
    want = out_size(pack) + HEADER
    if len(data) != want:
        raise RfError(f"base ROM is {len(data)} bytes, expected {want} (LM expand + header)")
    if data[HEADER + 0x7FD5] != 0x23:          # map mode $23 = SA-1 (asar main.cpp:109)
        raise RfError(f"base ROM map mode is ${data[HEADER + 0x7FD5]:02X}, expected $23 (SA-1)")
    if not (d / "sysLMRestore" / "smwOrig.smc").exists():
        raise RfError("LM did not create sysLMRestore/smwOrig.smc (later LM steps need it)")
    (d / "ok").write_text(base_key(pack) + "\n")
    return d


# --------------------------------------------------------------------------------------------- ledger

def rats_gaps(data: bytes, pc_start: int, pc_end: int) -> int | None:
    """First PC offset in [pc_start, pc_end] not covered by a chain of RATS tags, or None if fully tiled.
    Tag: "STAR", size-1 (16-bit), its complement; covers 8 + size bytes (asar libsmw.cpp WalkRatsTags)."""
    pos = pc_start
    while pos <= pc_end:
        t = data[pos:pos + 8]
        if len(t) < 8 or t[:4] != b"STAR" or (t[4] ^ t[6]) != 0xFF or (t[5] ^ t[7]) != 0xFF:
            return pos
        pos += 8 + (t[4] | t[5] << 8) + 1
    return None


def static_ledger(h: Hack) -> list[ledger.Region]:
    errors: list[str] = []
    regions = ledger.load(h.ledger, to_pc(h.pack), errors, out_size(h.pack))
    ledger.check_orgs(regions, sorted((h.dir / "src").rglob("*.asm")), to_pc(h.pack), errors)
    if not any(r.kind == "free" for r in regions):
        errors.append(f"{h.ledger.name}: no `free` row: SMW hacks reserve banks for their code (SMW-045)")
    if errors:
        raise RfError("freespace ledger check failed:\n  - " + "\n  - ".join(errors))
    return regions


def check_untouched(regions, before: bytes, after: bytes, step: str, snes) -> None:
    bad = []
    for r in regions:
        a, b = before[r.pc_start:r.pc_end + 1], after[r.pc_start:r.pc_end + 1]
        if a != b:
            i = next(i for i in range(len(a)) if a[i] != b[i])
            n = sum(x != y for x, y in zip(a, b))
            bad.append(f"{step} changed {n} byte(s) inside {r} (first at ${snes(r.pc_start + i):06X})")
    if bad:
        raise RfError("a tool wrote into our FREESPACE regions:\n  - " + "\n  - ".join(bad))


# --------------------------------------------------------------------------------------------- credits

CREDIT_DIRS = ("pixi", "gps", "uberasm", "music")
CREDIT_ROW = re.compile(r"^\|\s*`?([^|`]+?)`?\s*\|([^|]*)\|([^|]*)\|([^|]*)\|([^|]*)\|([^|]*)\|\s*$")


def check_credits(hack_dir: Path) -> list[str]:
    """Every file in a subfolder of pixi/ gps/ uberasm/ music/ (sprites, blocks, level code, songs, samples)
    needs a CREDITS.md row whose Path is the file or a parent folder (ending in /). Top-level files there are
    the tools' config (list.txt, Addmusic_list.txt) and need none. Our own work: Author `ours`.
    A community row needs Source and Terms (DESIGN.md "SMW pack": Kit)."""
    f = hack_dir / "CREDITS.md"
    errors: list[str] = []
    rows = []
    if f.exists():
        for n, line in enumerate(f.read_text().splitlines(), 1):
            m = CREDIT_ROW.match(line)
            if not m or re.match(r"^\|\s*(Path|-)", line):
                continue
            path, res, author, version, source, terms = (x.strip() for x in m.groups())
            rows.append(path)
            if author.lower() != "ours" and not (source and terms):
                errors.append(f"CREDITS.md:{n}: community resource `{path}` needs Source and Terms")
    for d in CREDIT_DIRS:
        base = hack_dir / d
        if not base.is_dir():
            continue
        for p in sorted(base.rglob("*")):
            rel = p.relative_to(hack_dir).as_posix()
            if p.is_dir() or p.parent == base or p.name == ".gitkeep":
                continue
            if not any(rel == r or (r.endswith("/") and rel.startswith(r)) for r in rows):
                errors.append(f"{rel}: no CREDITS.md row (community resource: URL, author, version, terms; own work: Author `ours`)")
    if not f.exists() and errors:
        errors.insert(0, "CREDITS.md is missing")
    return errors


# --------------------------------------------------------------------------------------------- hack stage

def overlay(src: Path, dst: Path) -> None:
    """Copy the hack's files for a tool over the scratch copy of that tool (README/*.md are ours, skipped)."""
    if not src.is_dir():
        return
    for p in sorted(src.rglob("*")):
        if p.is_dir() or p.suffix == ".md" or p.name == ".gitkeep":
            continue
        out = dst / p.relative_to(src)
        out.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(p, out)


def scratch(pack: Pack, h: Hack, step: str, *sources: Path) -> Path:
    d = h.build_dir / "tools" / step
    shutil.rmtree(d, ignore_errors=True)
    for s in sources:
        shutil.copytree(s, d, dirs_exist_ok=True)
    overlay(h.dir / {"addmusick": "music"}.get(step, step), d)
    # hacks/<h>/shared/*.asm: defines shared by UberASM, PIXI and GPS code (one source of truth for RAM
    # addresses). Copied to build/tools/<tool>/shared/, so a file in <tool>/<sub>/ includes "../shared/x.asm".
    overlay(h.dir / "shared", d / "shared")
    # build/gfx/ from step `exgfx` (sheet .bin, palette .pal, tile defines .asm): "../gfx/<file>" likewise.
    overlay(h.build_dir / "gfx", d / "gfx")
    return d


def step_asar(h: Hack, rom: Path, log: Path) -> None:
    # Full-screen backgrounds (gfx/bg.toml, core/rf/art/bg.py) first: src/ incbins build/gfx/<screen>/ and this
    # step is the first one. It writes no ROM bytes.
    from .art import bg, player
    made = bg.build(h) + player.build(h)        # player: gfx/player.toml -> build/gfx/player/ (src/player/)
    cmd = [tool("asar"), "-werror", "--fix-checksum=off", "--symbols=wla",
           f"--symbols-path={h.build_dir / (h.name + '.sym')}", str(h.main_asm), str(rom)]
    out = run("asar", cmd, log, h.dir)
    if made:
        log.write_text("".join(f"art bg wrote {p.relative_to(ROOT)}\n" for p in made) + log.read_text())
    if re.search(r"\b(warning|error)\b", out, re.I):
        raise RfError(f"asar reported problems in our code; log: {log.relative_to(ROOT)}\n{out.strip()}")


def step_exgfx(h: Hack, rom: Path, log: Path) -> None:
    """Pack gfx/exgfx.toml sheets into build/gfx/ (core/rf/art/exgfx.py). The ROM is not touched here: the
    hack's own tool code incbins the sheets (SMW-079: why not LM ExGFX)."""
    from .art import exgfx
    paths = exgfx.build(h)
    log.write_text("".join(f"wrote {p.relative_to(ROOT)}\n" for p in paths) or "no gfx/exgfx.toml: nothing to pack\n")


def level_files(h: Hack) -> Path | None:
    """levels/*.mwl, Level Lab levels/*.yaml encoded to .mwl (packs/smw/levellab, each carries its level number)
    and levels/patches/*.ops applied to the vanilla level from the human's ROM (levellab/patch.py), together in
    build/levels/ for one LM -ImportMultLevels; None when there are none. A patched level is also written as
    build/levels/patched/<name>.yaml (for `./rf level render/reach`): it is vanilla data and never leaves build/."""
    d = h.dir / "levels"
    mwls, yamls = sorted(d.glob("*.mwl")), sorted(d.glob("*.yaml"))
    patches = sorted((d / "patches").glob("*.ops")) if (d / "patches").is_dir() else []
    if not mwls and not yamls and not patches:
        return None
    out = h.build_dir / "levels"
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    for f in mwls:
        shutil.copyfile(f, out / f.name)
    if yamls or patches:
        import sys
        sys.path.insert(0, str(h.pack.dir))
        from levellab import mwl, patch, yamlio
        owner: dict[int, str] = {}
        for f in mwls:
            owner[mwl.decode(f.read_bytes()).number] = f"levels/{f.name}"
        for f in yamls:
            data = yamlio.yaml_to_mwl(f.read_text())
            owner.setdefault(mwl.decode(data).number, f"levels/{f.name}")
            (out / (f.stem + ".mwl")).write_bytes(data)
        for f in patches:
            try:
                lv, _ = patch.build(f)
            except patch.PatchError as ex:
                raise RfError(f"level patch: {ex}") from ex
            if lv.number in owner:
                raise RfError(f"levels/patches/{f.name} patches level {lv.number:03X}, which "
                              f"{owner[lv.number]} already replaces")
            owner[lv.number] = f"levels/patches/{f.name}"
            (out / f"patch_{f.stem}.mwl").write_bytes(mwl.encode(lv))
            patch.write_yaml(lv, out / "patched" / f"{f.stem}.yaml")
    return out


MAP16_MAGIC = b"LM16"
MAP16_FG = 0                         # section 0 of LM's all-Map16 file: FG tiles 0000-FFFF, 8 bytes each (measured)
MAP16_TILESET = 5                    # section 5: pages 0-1 per tileset, 0x1000 bytes each (measured, LM 3.71)
MAP16_TILESETS = 15


def load_map16_tiles(path: Path) -> dict[int, list[int] | dict]:
    """levels/map16.toml -> {tile number: [TL, BL, TR, BR] tile words}. Pages 2-3F only (0200-3FFF): pages 0-1
    are per tileset and vanilla's, and GPS blocks live from 0200 (gps144/README.txt; LM runs block code only
    for tiles >= 0200, SMW-034). A tile may instead say `like = [tileset, tile]` (+ `hflip = true`): it then
    looks like that page 0-1 tile of that tileset, read from LM's export of the build ROM at build time
    (patch_all_map16), so a block can wear a vanilla tile's look without any vanilla data in the repo."""
    import tomllib
    out: dict[int, list[int] | dict] = {}
    for t in tomllib.loads(path.read_text()).get("tile", []):
        n = int(t["id"])
        if not 0x200 <= n <= 0x3FFF:
            raise RfError(f"{path.name}: tile {t.get('name', n)}: id 0200-3FFF")
        if "like" in t:
            ts, tile = (int(v) for v in t["like"])
            if "tiles" in t or not 0 <= ts < MAP16_TILESETS or not 0 <= tile <= 0x1FF:
                raise RfError(f"{path.name}: tile {t.get('name', n)}: like = [tileset 0-14, tile 000-1FF], "
                              "no tiles")
            out[n] = {"like": (ts, tile), "hflip": bool(t.get("hflip", False))}
            continue
        words = [int(w) for w in t.get("tiles", [])]
        if len(words) != 4 or any(not 0 <= w <= 0xFFFF for w in words):
            raise RfError(f"{path.name}: tile {t.get('name', n)}: 4 tile words (TL, BL, TR, BR) or like = [...]")
        out[n] = words
    return out


def patch_all_map16(data: bytes, tiles: dict[int, list[int] | dict]) -> bytes:
    """Write tiles into an all-Map16 file LM exported (`-ExportAllMap16`). Layout measured on LM 3.71's export:
    "LM16" magic; dword at 0x10 = offset of a table of (offset, size) dword pairs; pair 0 = FG tiles 0000-FFFF
    at 8 bytes per tile (4 words TL, BL, TR, BR; pages 0-1 are zero there), pair 5 = the per-tileset pages 0-1
    (15 tilesets x 0x200 tiles x 8 bytes; measured: tileset 1's 015D is a castle stone, tileset 0's a grass
    tile). Only our 8-byte entries change, so LM imports back exactly what it exported plus ours. A `like` tile
    copies the 4 words of that tileset's tile (an `hflip` mirrors the 16x16: TL<->TR, BL<->BR, h bit toggled)."""
    import struct
    if data[:4] != MAP16_MAGIC:
        raise RfError("all.map16 export: not an LM16 file")
    table = struct.unpack_from("<I", data, 0x10)[0]
    off, size = struct.unpack_from("<2I", data, table + 8 * MAP16_FG)
    out = bytearray(data)
    for n, words in tiles.items():
        if n * 8 + 8 > size:
            raise RfError(f"all.map16 export: tile {n:04X} outside the FG section")
        if isinstance(words, dict):
            (ts, tile), toff, tsize = words["like"], *struct.unpack_from("<2I", data, table + 8 * MAP16_TILESET)
            if tsize != MAP16_TILESETS * 0x1000 or toff + tsize > len(data):
                raise RfError(f"all.map16 export: per-tileset section is {tsize:#x} bytes, not 15 x 0x1000")
            tl, bl, tr, br = struct.unpack_from("<4H", data, toff + ts * 0x1000 + tile * 8)
            words = [tr ^ 0x4000, br ^ 0x4000, tl ^ 0x4000, bl ^ 0x4000] if words["hflip"] else [tl, bl, tr, br]
        struct.pack_into("<4H", out, off + n * 8, *words)
    return bytes(out)


def step_levels(h: Hack, rom: Path, log: Path) -> None:
    d = h.dir / "levels"
    lv = level_files(h)
    if lv is not None:
        lunar_magic(h.pack, ["-ImportMultLevels", winpath(rom), winpath(lv) + "\\"], log, rom.parent)
    if (d / "all.map16").exists():
        lunar_magic(h.pack, ["-ImportAllMap16", winpath(rom), winpath(d / "all.map16")], log, rom.parent)
    elif (d / "map16.toml").exists():
        # our tiles only: export LM's all-Map16 from this build's ROM (vanilla tables stay in build/), patch our
        # entries, import it back. A committed all.map16 would carry vanilla Map16 data.
        tiles = load_map16_tiles(d / "map16.toml")
        exp = h.build_dir / "levels" / "all.map16"
        exp.parent.mkdir(parents=True, exist_ok=True)
        exp.unlink(missing_ok=True)
        elog = log.with_name("levels-map16.log")
        lunar_magic(h.pack, ["-ExportAllMap16", winpath(rom), winpath(exp)], elog, rom.parent)
        exp.write_bytes(patch_all_map16(exp.read_bytes(), tiles))
        lunar_magic(h.pack, ["-ImportAllMap16", winpath(rom), winpath(exp)], elog, rom.parent)
    if not log.exists():
        log.write_text("no levels/*.mwl, levels/*.yaml or levels/all.map16: nothing to import\n")
    import sys
    sys.path.insert(0, str(h.pack.dir))
    from levellab import lint                   # warnings only: the level builds, it just plays wrong (SMW-042)
    for w in lint.lint_hack(h.dir, h.build_dir / "levels" / "patched"):
        print(f"  Level Lab warning: {w}")


def step_pixi(h: Hack, rom: Path, log: Path) -> None:
    d = scratch(h.pack, h, "pixi", tool_dir(h.pack, "pixi"))
    flags = list(h.raw.get("smw", {}).get("pixi_flags", []))
    run("pixi", ["wine", "pixi.exe", "--script-mode", *flags, "-l", winpath(d / "list.txt"), winpath(rom)],
        log, d, env=wine_env(h.pack), pty=True)


def step_gps(h: Hack, rom: Path, log: Path) -> None:
    d = scratch(h.pack, h, "gps", tool_dir(h.pack, "gps"))
    flags = list(h.raw.get("smw", {}).get("gps_flags", []))
    run("gps", ["wine", "gps.exe", *flags, "-l", winpath(d / "list.txt"), winpath(rom)], log, d, env=wine_env(h.pack))


def step_uberasm(h: Hack, rom: Path, log: Path) -> None:
    # stock folders (level/ gamemode/ library/ other/ asm/) + the native .NET build on top (SMW-012)
    d = scratch(h.pack, h, "uberasm", tool_dir(h.pack, "uberasm"), native_dir(h.pack, "uberasm"))
    run("uberasm", ["./UberASMTool", "list.txt", str(rom)], log, d)


SFX_LINE = re.compile(r"^([0-9A-Fa-f]{1,2})\s+([*?]?)(.+?)\s*$")


def hack_sfx(h: Hack, listed: str) -> list[tuple[str, int, str]]:
    """(port, id, file) for every SFX file in the hack's music/1DF9 and music/1DFC. A file missing from
    `Addmusic_sound effects.txt` is an error: AddmusicK would silently leave it out (AddmusicK.cpp loadSFXList
    only opens listed files)."""
    ids: dict[tuple[str, str], int] = {}
    port = None
    for line in listed.splitlines():
        s = line.strip()
        if s in ("SFX1DF9:", "SFX1DFC:"):
            port = s[3:7]
        elif port and (m := SFX_LINE.match(s)) and not m.group(2):
            ids[(port, m.group(3))] = int(m.group(1), 16)
    out, missing = [], []
    for port in ("1DF9", "1DFC"):
        for p in sorted((h.dir / "music" / port).glob("*.txt")):
            if (port, p.name) in ids:
                out.append((port, ids[(port, p.name)], p.name))
            else:
                missing.append(f"music/{port}/{p.name}")
    if missing:
        raise RfError("SFX files not listed in music/Addmusic_sound effects.txt (AddmusicK skips them):\n  - "
                      + "\n  - ".join(missing))
    return sorted(out)


def render_sfx_wavs(h: Hack, d: Path, sfx: list[tuple[str, int, str]], log: Path) -> None:
    """Turn AddmusicK's per-SFX SPC dumps (-dumpsfx, SPCs/<port>/<name>.spc) into WAVs a human can play, with
    ffmpeg's libgme SPC demuxer when this ffmpeg has it. Optional: no ffmpeg/libgme just means no WAVs."""
    out = h.build_dir / "sfx"
    shutil.rmtree(out, ignore_errors=True)
    ffmpeg = shutil.which("ffmpeg")
    has_gme = bool(ffmpeg) and "libgme" in subprocess.run([ffmpeg, "-hide_banner", "-formats"], capture_output=True,
                                                          text=True).stdout
    lines = []
    for port, n, name in sfx:
        spc = d / "SPCs" / port / (Path(name).stem + ".spc")
        line = f"[rf] hack SFX {port} ${n:02X} {name} ({'SPC dumped' if spc.exists() else 'NO SPC DUMP'})"
        if spc.exists() and has_gme:
            out.mkdir(parents=True, exist_ok=True)
            wav = out / f"{port}_{n:02X}_{Path(name).stem.replace(' ', '_')}.wav"
            r = subprocess.run([ffmpeg, "-hide_banner", "-loglevel", "error", "-y", "-t", "2", "-i", str(spc),
                                "-ac", "1", str(wav)], capture_output=True, text=True)
            line += f" -> {wav.relative_to(ROOT)}" if r.returncode == 0 else f" (ffmpeg failed: {r.stderr.strip()})"
        lines.append(line)
    if sfx and not has_gme:
        lines.append("[rf] no ffmpeg with libgme: SFX WAVs not rendered")
    with log.open("a") as f:
        f.write("\n".join(lines) + "\n")
    for line in lines:
        print(line.replace("[rf] ", "  "))


def step_addmusick(h: Hack, rom: Path, log: Path) -> None:
    src = tool_dir(h.pack, "addmusick") / Path(tool_entry(h.pack, "addmusick")["exe"]).parent
    d = scratch(h.pack, h, "addmusick", src)
    sfx = hack_sfx(h, (d / "Addmusic_sound effects.txt").read_text(errors="replace"))
    flags = ["-noblock"]
    if sfx:     # -dumpsfx writes SPCs/1DF9/*.spc and SPCs/1DFC/*.spc, silently nothing if the folders are missing
        flags.append("-dumpsfx")
        for port in ("1DF9", "1DFC"):
            (d / "SPCs" / port).mkdir(parents=True, exist_ok=True)
    run("addmusick", ["wine", "AddmusicK.exe", *flags, winpath(rom)], log, d, env=wine_env(h.pack), pty=True)
    if sfx:
        render_sfx_wavs(h, d, sfx, log)


STEP_FUNCS = {"asar": step_asar, "exgfx": step_exgfx, "levels": step_levels, "pixi": step_pixi, "gps": step_gps,
              "uberasm": step_uberasm, "addmusick": step_addmusick}


def steps_of(h: Hack) -> list[str]:
    steps = list(h.raw.get("smw", {}).get("steps", STEPS))
    bad = [s for s in steps if s not in STEPS]
    if bad or len(set(steps)) != len(steps):
        raise RfError(f"hack.toml [smw] steps: unknown or repeated {bad or steps} (known: {', '.join(STEPS)})")
    if "asar" in steps and steps[0] != "asar":
        raise RfError("hack.toml [smw] steps: `asar` must come first (the ledger snapshots our code before the tools run)")
    if "exgfx" in steps and any(steps.index(t) < steps.index("exgfx") for t in GFX_USERS if t in steps):
        raise RfError(f"hack.toml [smw] steps: `exgfx` must come before {', '.join(GFX_USERS)} (they include its output)")
    return steps


def checksum_fixed(data: bytes, cs: int) -> bytes:
    """Sum of all bytes & $FFFF with the 4 checksum bytes counted as $FF,$FF,$00,$00, as asar does for
    power-of-two sizes (asar libsmw.cpp:486-524: checksum at $00FFDE, complement at $00FFDC)."""
    d = bytearray(data)
    if len(d) & (len(d) - 1):
        raise RfError(f"checksum fix-up only handles power-of-two ROM sizes (got {len(d)})")
    d[cs:cs + 4] = b"\xff\xff\x00\x00"
    s = sum(d) & 0xFFFF
    c = s ^ 0xFFFF
    d[cs:cs + 4] = bytes((c & 0xFF, c >> 8, s & 0xFF, s >> 8))
    return bytes(d)


def build(h: Hack) -> None:
    pk = h.pack
    pk.verify_rom()
    if not h.main_asm.exists():
        raise RfError(f"{h.main_asm} missing")
    steps = steps_of(h)
    regions = static_ledger(h)
    print("ledger ok (static)")
    errors = check_credits(h.dir)
    if errors:
        raise RfError("credits check failed:\n  - " + "\n  - ".join(errors))
    base = ensure_base(pk)
    snes = to_snes(pk)
    for sub in ("work", "tools", "logs"):
        shutil.rmtree(h.build_dir / sub, ignore_errors=True)
    work, logs = h.build_dir / "work", h.build_dir / "logs"
    (work / "sysLMRestore").mkdir(parents=True)
    logs.mkdir()
    # LM needs the original ROM next to the work ROM for some commands, else it opens a file dialog (SMW-018)
    shutil.copyfile(base / "sysLMRestore" / "smwOrig.smc", work / "sysLMRestore" / "smwOrig.smc")
    rom = work / f"{h.name}.smc"                    # .smc: asar and the tools treat it as headered
    shutil.copyfile(base / "base.smc", rom)
    before = rom.read_bytes()[HEADER:]
    for r in regions:
        if r.kind == "free" and any(before[r.pc_start:r.pc_end + 1]):
            raise RfError(f"the base ROM already uses {r}: pick other banks (SMW-045..049, packs/smw/notes/build.md)")
    ours = before
    for step in steps:
        STEP_FUNCS[step](h, rom, logs / f"{step}.log")
        now = rom.read_bytes()[HEADER:]
        if len(now) != out_size(pk):
            raise RfError(f"{step} changed the ROM size to {len(now)} bytes (expected {out_size(pk)})")
        if step == "asar":
            errs: list[str] = []
            changed = ledger.check_diff(regions, before, now, snes, errs)
            for r in regions:
                gap = rats_gaps(now, r.pc_start, r.pc_end) if r.kind == "free" else None
                if gap is not None:
                    errs.append(f"{r} is not fully RATS-protected from ${snes(gap):06X} (tools would use it): "
                                f"start every reserved bank with the tag from src/rats.asm")
            if errs:
                raise RfError("freespace ledger check failed:\n  - " + "\n  - ".join(errs))
            print(f"asar ok ({changed} bytes of ours, all inside FREESPACE.md)")
            ours = now
        else:
            check_untouched(regions, ours, now, step, snes)
            print(f"{step} ok")
    cs = int(str(build_cfg(pk)["checksum_pc"]), 16)
    h.rom.write_bytes(checksum_fixed(rom.read_bytes()[HEADER:], cs))
    print(f"built {h.rom.relative_to(ROOT)} ({out_size(pk) // 0x100000} MiB SA-1, headerless; logs in "
          f"{logs.relative_to(ROOT)})")
