"""rf: the romforge command line. Run `./rf -h`."""
from __future__ import annotations

import argparse
import subprocess
import sys
from datetime import date, datetime
from pathlib import Path

from . import build as buildmod
from . import asmlint, funreport, gates, leak, scaffold, testrun
from .art import pipeline as art
from .errors import RfError
from .hack import all_hacks, load_hack
from .pack import load_pack
from .paths import LUA_DIR, ROMS_DIR, ROOT
from .tools import mesen


def cmd_rom_add(a):
    pack = load_pack(a.pack)
    src = Path(a.file).expanduser().resolve()
    pack.verify_rom(src)
    ROMS_DIR.mkdir(exist_ok=True)
    dst = pack.rom_path
    if dst.exists() or dst.is_symlink():
        dst.unlink()
    dst.symlink_to(src)
    print(f"{dst.relative_to(ROOT)} -> {src} (verified: {pack.title}, CRC32 {pack.crc32:08X})")


def cmd_vendor(a):
    pack = load_pack(a.pack)
    base = ROOT / "vendor" / pack.name
    base.mkdir(parents=True, exist_ok=True)
    for v in pack.vendor:
        d = base / v["name"]
        if not (d / ".git").exists():
            subprocess.run(["git", "clone", "--quiet", v["url"], str(d)], check=True)
        subprocess.run(["git", "-C", str(d), "checkout", "--quiet", v["commit"]], check=True)
        print(f"vendor/{pack.name}/{v['name']} @ {v['commit'][:10]}")


def cmd_tools(a):
    from . import toolkit
    toolkit.install(load_pack(a.pack))


def cmd_refdump(a):
    pack = load_pack(a.pack)
    script = pack.dir / "refdump.py"
    if not script.exists():
        raise RfError(f"pack {pack.name} has no refdump.py (leak check unavailable)")
    subprocess.run([sys.executable, str(script)], check=True)


def cmd_new(a):
    d = scaffold.new_hack(a.name, a.pack, a.title)
    print(f"created {d.relative_to(ROOT)}")
    if not a.no_check:
        cmd_check(argparse.Namespace(hack=a.name, strict=False))   # builds and boots the new hack
    print(f"next: run /pitch in Claude Code (hacks/{a.name}/design/)")


def cmd_build(a):
    h = load_hack(a.hack)
    if (h.dir / "gfx" / "sprites").exists():
        art.build(h)
    buildmod.build(h)


def cmd_patch(a):
    buildmod.patch(load_hack(a.hack))


def cmd_test(a):
    h = load_hack(a.hack)
    suites = a.suite or ([] if a.scripts else ["smoke"])
    ok = testrun.run(h, suites, a.scripts, a.strict)
    sys.exit(0 if ok else 1)


def run_leakcheck(h) -> bool:
    """gfx scene tests -> compare their VRAM/CGRAM dumps with the pack's vanilla reference."""
    ref = h.pack.dir / "build" / "ref"
    if not (ref / "tilehash.json").exists():
        cmd_refdump(argparse.Namespace(pack=h.pack.name))
    if not testrun.run(h, ["gfx"], []):
        raise RfError("gfx scene tests failed")
    ok, text = leak.run(h.build_dir / "test-results", ref)
    print(text)
    return ok


def cmd_leakcheck(a):
    sys.exit(0 if run_leakcheck(load_hack(a.hack)) else 1)


def cmd_check(a):
    """The gate before 'done': asm lint, build, art lint, ledger, tests (smoke + every suite listed in hack.toml)."""
    h = load_hack(a.hack)
    steps = []
    warning = gates.core001_warning(h.dir, h.raw.get("milestone"))   # a warning, never a failure
    if warning:
        print(warning)
    hits = asmlint.lint_hack(h.dir, h.pack.raw.get("asmlint", {}).get("banned", []))
    if hits:
        raise RfError("ASM lint (core/rf/asmlint.py; add `; asmlint-ok <why>` only for a false positive):\n"
                      + "\n".join(map(str, hits)))
    steps.append(f"asm lint ok ({len(asmlint.files(h.dir))} files)")
    if (h.dir / "gfx" / "sprites").exists():
        art.build(h)
        steps.append("art lint + build ok")
    buildmod.build(h)
    steps.append("build + ledger ok")
    suites = h.raw.get("check", {}).get("suites", ["smoke"])
    if not testrun.run(h, suites, [], a.strict):
        raise RfError("tests failed")
    steps.append(f"tests ok ({', '.join(suites)})")
    if h.raw.get("check", {}).get("leakcheck", False):
        if not run_leakcheck(h):
            raise RfError("vanilla graphics leaked")
        steps.append("leakcheck clean")
    print("\nCHECK OK: " + "; ".join(steps))
    if warning:
        print(warning)


def cmd_play(a):
    """Launch the GUI with the fun recorder. Settings persist in build/play-home (set your controller once)."""
    h = load_hack(a.hack)
    if buildmod.stale_reason(h):
        buildmod.build(h)
    out = h.build_dir / "play"
    out.mkdir(parents=True, exist_ok=True)
    env = testrun.isolated_env(h.build_dir / "play-home", testrun.PLAY_SETTINGS)
    env.update(testrun.lua_env(h, out))
    print(f"playing {h.rom.name}; recorder -> {out / 'session.jsonl'}. Close the emulator when done, then ./rf report {h.name}")
    subprocess.run([mesen(), str(LUA_DIR / "recorder.lua"), str(h.rom)], env=env, cwd=h.dir)


def cmd_report(a):
    h = load_hack(a.hack)
    text = funreport.report(h.build_dir / "play" / "session.jsonl")
    print(text)
    if a.save:
        d = h.dir / "telemetry"
        d.mkdir(exist_ok=True)
        p = d / f"fun_{datetime.now():%Y%m%d_%H%M}.md"
        p.write_text(text + "\n")
        print(f"saved {p.relative_to(ROOT)}")


def cmd_spike(a):
    """A spike runs in its own worktree (../romforge-spike-<hack>-<topic>) so main stays untouched."""
    h = load_hack(a.hack)
    branch = f"spike/{h.name}-{a.name}"
    wt = ROOT.parent / f"{ROOT.name}-spike-{h.name}-{a.name}"
    subprocess.run(["git", "worktree", "add", "-b", branch, str(wt)], cwd=ROOT, check=True)
    d = wt / "hacks" / h.name / "spikes"
    d.mkdir(exist_ok=True)
    note = d / f"{a.name}.md"
    if not note.exists():
        note.write_text(f"""# Spike: {a.name}

- Question: <the one risky thing this spike answers>
- Timebox: 1 day (started {date.today()})
- Budget to meet: avg logic < __% of a frame, max < __%, lag frames = 0 in the worst-case scene
- Scene: tests/spikes/{a.name}.lua (copy tests/smoke/budget.lua, set up the worst case)

## Result
- RF_BUDGET line:
- Verdict: PASS (write the spec) / FAIL (drop or rethink)
""")
    print(f"worktree {wt} on branch {branch}; fill in {note.relative_to(wt)} there.\n"
          f"Spike code is never merged: copy only the note (and a spec change) back to main.\n"
          f"./rf links .venv, .tools, vendor and roms/ from this checkout on its first run there (CORE-023).")


def cmd_art(a):
    h = load_hack(a.hack)
    if a.action == "lint":
        e = art.lint_all(h)
        print("\n".join(e) if e else "art lint ok")
        sys.exit(1 if e else 0)
    if a.action == "build":
        for p in art.build(h):
            print(f"wrote {p.relative_to(ROOT)}")
    elif a.action == "import":
        for p, written in art.import_pngs(h, a.names or None):
            print(f"{'wrote' if written else 'unchanged'} {p.relative_to(ROOT)}")
    elif a.action == "sheet":
        print(f"review sheet: {art.review_sheet(h, a.names or None)}  (Read it, judge against gfx/style.md)")
    elif a.action == "gallery":
        print(f"gallery: {art.gallery(h)}")
    elif a.action == "locked":
        print("\n".join(sorted(art.locked(h))) or "(nothing locked)")
    elif a.action == "exgfx":
        from .art import exgfx
        for p in exgfx.build(h) or []:
            print(f"wrote {p.relative_to(ROOT)}")
    elif a.action == "bg":
        from .art import bg
        for p in bg.build(h) or []:
            print(f"wrote {p.relative_to(ROOT)}")
    elif a.action == "player":
        from .art import player
        if a.doc:
            print(player.doc_table(h))
            return
        for p in player.build(h) or []:
            print(f"wrote {p.relative_to(ROOT)}")
        print(f"preview: {player.preview(h)}  (every pose slot per form; unmapped slots show their test block)")
        from .art import player_ow
        print(f"preview: {player_ow.preview(h, player.config(h))}  (the overworld slots; '=' = follows a drawn slot)")


def cmd_level(a):
    """Level Lab (packs/smw/LEVELLAB.md): the smw pack owns the code, this only hands the arguments over."""
    from .paths import PACKS_DIR
    sys.path.insert(0, str(PACKS_DIR / "smw"))
    from levellab.cli import main as level_main
    sys.exit(level_main(a.args))


def cmd_lessons(a):
    """Knowledge: stats (default), lint, next <PREFIX>, archive [entry=ID ...] (notes/inbox/README.md)."""
    try:
        from . import lessons
    except ImportError:
        raise RfError("./rf lessons works only in romforge itself (this tree has no lessons)") from None
    if a.action == "stats":
        print(lessons.stats())
    elif a.action == "lint":
        errs = lessons.lint()
        print("\n".join(errs) if errs else f"lessons ok ({len(lessons.load_lessons())} lessons)")
        if errs:
            raise RfError(f"{len(errs)} lesson problem(s)")
    elif a.action == "next":
        if len(a.args) != 1:
            raise RfError("usage: ./rf lessons next SMW|ALTTP|CORE")
        print(lessons.next_id(a.args[0].upper()))
    elif a.action == "archive":
        bad = [x for x in a.args if "=" not in x]
        if bad:
            raise RfError(f"expected entry=ID, got {bad}")
        done = lessons.archive(dict(x.split("=", 1) for x in a.args))
        print(f"archived {len(done)} entr{'y' if len(done) == 1 else 'ies'} into notes/log.tsv")


def cmd_export(a):
    """Public mirror of one hack (core/rf/export.py; romforge-only, not part of the mirror)."""
    try:
        from . import export
    except ImportError:
        raise RfError("./rf export works only in romforge itself") from None
    export.run(load_hack(a.hack), Path(a.out_dir), force=a.force, allow_dirty=a.allow_dirty)


def cmd_list(a):
    for n in all_hacks():
        h = load_hack(n)
        print(f"{n:20} pack={h.pack.name:8} {h.title}")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="rf", description="romforge: SNES ROM hacks with agents")
    sub = ap.add_subparsers(dest="cmd", required=True)

    def add(name, fn, help_):
        p = sub.add_parser(name, help=help_)
        p.set_defaults(fn=fn)
        return p

    p = add("rom", None, "manage vanilla ROMs (roms/, gitignored)")
    rs = p.add_subparsers(dest="rom_cmd", required=True)
    q = rs.add_parser("add", help="verify a ROM and link it as roms/<pack>.sfc")
    q.add_argument("pack"); q.add_argument("file"); q.set_defaults(fn=cmd_rom_add)
    add("vendor", cmd_vendor, "clone the pack's reference disassemblies (pinned) into vendor/<pack>/").add_argument("pack")
    add("tools", cmd_tools, "download (pinned, sha256-checked) and build the pack's community tools into .tools/<pack>/").add_argument("pack")
    add("refdump", cmd_refdump, "extract the pack's vanilla graphics reference for the leak check").add_argument("pack")
    p = add("new", cmd_new, "create hacks/<name> from the core + pack templates")
    p.add_argument("name"); p.add_argument("--pack", required=True); p.add_argument("--title")
    p.add_argument("--no-check", action="store_true", help="only copy the templates")
    add("list", cmd_list, "list hacks")
    for name, fn, h in (("build", cmd_build, "art build + asar + ledger"), ("patch", cmd_patch, "build, then dist/<name>.bps"),
                        ("leakcheck", cmd_leakcheck, "scan tests/gfx scenes for vanilla tiles/palettes"),
                        ("play", cmd_play, "play in the GUI with the fun recorder on")):
        add(name, fn, h).add_argument("hack")
    p = add("check", cmd_check, "asm lint + build + art lint + ledger + tests (the gate before done)")
    p.add_argument("hack"); p.add_argument("--strict", action="store_true")
    p = add("test", cmd_test, "run Lua tests headless")
    p.add_argument("hack"); p.add_argument("scripts", nargs="*"); p.add_argument("--suite", action="append")
    p.add_argument("--strict", action="store_true", help="SKIP counts as failure")
    p = add("report", cmd_report, "fun report from the last play session")
    p.add_argument("hack"); p.add_argument("--save", action="store_true", help="write telemetry/fun_<time>.md")
    p = add("spike", cmd_spike, "start a timeboxed spike branch with a budget note")
    p.add_argument("hack"); p.add_argument("name")
    p = add("art", cmd_art, "art pipeline: import | lint | build | sheet | gallery | locked | exgfx | bg | player")
    p.add_argument("action", choices=["import", "lint", "build", "sheet", "gallery", "locked", "exgfx", "bg", "player"])
    p.add_argument("hack")
    p.add_argument("--doc", action="store_true", help="player: print the slot tables for gfx/PLAYER.md")
    p.add_argument("names", nargs="*")

    p = add("lessons", cmd_lessons, "knowledge: stats | lint | next <PREFIX> | archive [entry=ID ...]")
    p.add_argument("action", nargs="?", default="stats", choices=["stats", "lint", "next", "archive"])
    p.add_argument("args", nargs="*")

    p = add("export", cmd_export, "write the public mirror of a hack (hacks/<hack>/export.toml) into <out_dir>")
    p.add_argument("hack"); p.add_argument("out_dir")
    p.add_argument("--force", action="store_true", help="replace the content of a non-empty <out_dir> (keeps .git)")
    p.add_argument("--allow-dirty", action="store_true", help="export uncommitted changes too")

    p = sub.add_parser("level", add_help=False, help="smw Level Lab: export | import | decode | encode | ref | check | render")
    p.set_defaults(fn=cmd_level); p.add_argument("args", nargs=argparse.REMAINDER)
    argv = sys.argv[1:] if argv is None else argv
    if argv[:1] == ["level"]:   # Level Lab parses its own arguments, -h included
        cmd_level(argparse.Namespace(args=argv[1:]))

    a = ap.parse_args(argv)
    # line-buffered stdout: piped, Python block-buffers it, so the final `ERROR:` (stderr) printed before the
    # step lines and a failed build looked like it carried on (CORE-027)
    sys.stdout.reconfigure(line_buffering=True)
    try:
        a.fn(a)
    except (RfError, subprocess.CalledProcessError) as ex:
        print(f"ERROR: {ex}", file=sys.stderr)
        return 1
    return 0
