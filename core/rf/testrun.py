"""Run a hack's Lua tests headless in MesenCE (--testRunner). Ported from HUSH tools/run_test.py.

Each test gets a fresh isolated MesenCE home (Lua io/os allowed, settings never saved), zeroed RAM at
power-on unless `-- @ram` says otherwise (reproducible cold boots) and a forced SNES controller (without it emu.setInput does nothing).
The exit code comes from emu.stop(code); a timeout is a failure. Output lands in build/test-results/<test>/.

Script header tags (Lua comments, first 20 lines):
  -- @timeout <seconds>     default 60
  -- @baseline base         run the script twice: first on the pack's bare base ROM (SMW: the cached SA-1 base, no
                            hack; other packs: the vanilla ROM) with RF_BASELINE=record, then on the hack's ROM with
                            RF_BASELINE=compare; both get RF_BASELINE_DIR (build/test-results/<test>/baseline/) to
                            pass data between the runs. A failed base run fails the test. Each run's timeout is the tag's.
  -- @ram zeros|ones|random power-on state of WRAM, VRAM, CGRAM, OAM, SA-1 I-RAM and BW-RAM (default zeros). A console
                            does not zero RAM: zeroed RAM hid hardware bugs (screwloose M0-46), so boot/flow tests also
                            run with `ones` (deterministic). `random` is not reproducible (MesenCE seeds it from
                            std::random_device, Core/Shared/EmuSettings.cpp:19); use it for hunting, not as a gate.
                            The script sees the state as RF_RAM (AllZeros/AllOnes/Random).
Tests boot cold (AGENTS.md rule 8): there is deliberately no 'skip if a savestate is missing'.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import signal
import subprocess
import time
from dataclasses import dataclass, field
from pathlib import Path

from .errors import RfError
from .hack import Hack
from .paths import LUA_DIR, ROOT
from .tools import mesen

DEFAULT_TIMEOUT = 60
NOISE = re.compile(r"^\[(CPU|SA1)\] Uninitialized memory read: \$[0-9A-Fa-f]+$")
# Key path verified in MesenCE 2.2.1 UI/Config/Debugger/{DebugConfig,ScriptWindowConfig}.cs (HUSH run_test.py)
# Snes.RamPowerOnState: key seen in a MesenCE 2.2.1 settings.json it wrote itself (build/play-home). Its default
# "Random" makes the SMW SA-1 base hang at power-on in most boots (black screen, packs/smw/TODO.md); tests and
# play both boot with zeroed RAM so they agree.
SETTINGS = {"Debug": {"ScriptWindow": {"AllowIoOsAccess": True}}, "Snes": {"RamPowerOnState": "AllZeros"}}
# `-- @ram` values -> MesenCE RamState names (Core/Shared/SettingTypes.h:346-351).
RAM_STATES = {"zeros": "AllZeros", "ones": "AllOnes", "random": "Random"}


@dataclass
class Result:
    name: str
    status: str            # PASS FAIL TIMEOUT SKIP
    seconds: float = 0.0
    detail: str = ""
    out_dir: Path | None = None
    tags: dict = field(default_factory=dict)


def parse_tags(script: Path) -> dict:
    tags: dict = {}
    for line in script.read_text().splitlines()[:20]:
        m = re.match(r"^\s*--\s*@([\w-]+)\s*(.*?)\s*$", line)
        if m:
            tags[m.group(1)] = m.group(2) or True
    return tags


RF_TEST_CALL = re.compile(r"\brf\.test\s*\(")


def rf_test_calls(script: Path) -> list[int]:
    """Line numbers of `rf.test(` calls outside `--` comments. A second call replaces the first one's coroutine,
    so only the last test would run and nothing says so (CORE-031)."""
    return [i + 1 for i, line in enumerate(script.read_text().splitlines())
            if RF_TEST_CALL.search(line.split("--", 1)[0])]


def isolated_env(home: Path, extra_settings: dict | None = None) -> dict:
    """Environment for a MesenCE run with its own settings dir (tests: throwaway; play: persistent)."""
    mesen_home(home, extra_settings)
    env = os.environ.copy()
    env.update(HOME=str(home), XDG_CONFIG_HOME=str(home), XDG_DATA_HOME=str(home / "data"))
    return env


def lua_env(h: Hack, out_dir: Path, extra: dict | None = None) -> dict:
    b = h.pack.budget
    env = dict(
        RF_ROOT=str(ROOT), RF_LUA=str(LUA_DIR), RF_HACK_DIR=str(h.dir), RF_PACK_DIR=str(h.pack.dir), RF_OUT=str(out_dir),
        RF_BUDGET_START=str(b.get("frame_start", "")), RF_BUDGET_END=str(b.get("frame_end", "")),
    )
    env.update(extra or {})
    return env


def headless(cmd: list[str]) -> list[str]:
    """Tests and renders never open a window on the human's desktop: always run under xvfb-run when it exists,
    even if DISPLAY is set. MesenCE cannot run with no display at all (exit 255, SMW-078), so without
    xvfb-run the window shows; `sudo apt install xvfb` fixes it. RF_NO_XVFB=1 opts out (debugging)."""
    if os.environ.get("RF_NO_XVFB") or not shutil.which("xvfb-run"):
        return cmd
    return ["xvfb-run", "-a", "-s", "-screen 0 640x480x24"] + cmd


# SNES pad 1 for ./rf play, enforced on every launch (the human's request: the gamepad must always just work).
# Key codes: BaseGamepadIndex (0x1000) + pad*0x100 + button index from the buttonNames list in MesenCE
# Linux/LinuxKeyManager.cpp:16-27 (A=0 B=1 X=3 Y=4 L1=6 R1=7 Select=10 Start=11 X+=14 X-=15 Y+=16 Y-=17,
# D-pad Right=26 Left=27 Down=28 Up=29); index -> evdev code in Linux/LinuxGameController.cpp IsButtonPressed.
# Positional SNES layout on an XInput pad: SNES B = south (BTN_A), A = east (BTN_B), Y = west (BTN_X),
# X = north (BTN_Y). Mapping1 = D-pad, Mapping2 = left stick, same face buttons.
_PAD = 0x1000
_FACE = {"A": _PAD + 1, "B": _PAD + 0, "X": _PAD + 4, "Y": _PAD + 3, "L": _PAD + 6, "R": _PAD + 7,
         "Select": _PAD + 10, "Start": _PAD + 11}
PLAY_SETTINGS = {"Snes": {"Port1": {
    "Type": "SnesController",
    "Mapping1": {**_FACE, "Right": _PAD + 26, "Left": _PAD + 27, "Down": _PAD + 28, "Up": _PAD + 29},
    "Mapping2": {**_FACE, "Right": _PAD + 14, "Left": _PAD + 15, "Down": _PAD + 16, "Up": _PAD + 17},
}}}


def mesen_home(path: Path, extra: dict | None = None) -> Path:
    (path / "MesenCE").mkdir(parents=True, exist_ok=True)
    s = path / "MesenCE" / "settings.json"
    cur = json.loads(s.read_text(encoding="utf-8-sig")) if s.exists() else {}
    _merge(cur, SETTINGS)          # play-home persists, so enforce our keys on every run
    if extra:
        _merge(cur, extra)
    s.write_text(json.dumps(cur, indent=2))
    return path


def _merge(dst: dict, src: dict) -> None:
    for k, v in src.items():
        if isinstance(v, dict):
            _merge(dst.setdefault(k, {}), v)
        else:
            dst[k] = v


def run_script(rom: Path, script: Path, out_dir: Path, timeout: int, env: dict, cwd: Path,
               extra: list[str] | None = None) -> tuple[int, str, str, bool, float]:
    """One headless MesenCE run of `script` on `rom` with a throwaway home under out_dir (always via headless()).
    Returns (exit code, stdout without emulator noise, stderr, timed out, seconds). Used by tests and `./rf level render`."""
    home = Path(out_dir).resolve() / "home"     # a relative HOME makes MesenCE fall back to portable mode (CORE-010)
    ram = env.get("RF_RAM", "AllZeros")
    full = isolated_env(home, {"Snes": {"RamPowerOnState": ram}})
    full.update(env)
    cmd = headless([mesen()])
    cmd += ["--testRunner", "--doNotSaveSettings", "--enableStdout", f"--timeout={timeout}",
            f"--snes.ramPowerOnState={ram}", "--snes.port1.type=SnesController", *(extra or []),
            str(Path(script).resolve()), str(Path(rom).resolve())]
    t0 = time.monotonic()
    proc = subprocess.Popen(cmd, cwd=cwd, env=full, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            text=True, errors="replace", start_new_session=True)
    try:
        stdout, stderr = proc.communicate(timeout=timeout + 15)
        timed_out = False
    except subprocess.TimeoutExpired:
        os.killpg(proc.pid, signal.SIGKILL)
        stdout, stderr = proc.communicate()
        timed_out = True
    secs = time.monotonic() - t0
    keep = os.environ.get("RF_KEEP_NOISE")       # debugging: keep MesenCE's "Uninitialized memory read" lines
    stdout = "\n".join(ln for ln in (stdout or "").splitlines() if keep or not NOISE.match(ln)) + "\n"
    shutil.rmtree(home, ignore_errors=True)
    return proc.returncode, stdout, stderr or "", timed_out, secs


def baseline_rom(h: Hack) -> Path:
    """The ROM a `@baseline base` test records on: the hack's starting point without the hack."""
    if h.pack.name == "smw":
        from .smw import ensure_base
        return ensure_base(h.pack) / "base.smc"
    return h.pack.rom_path


def run_once(rom: Path, script: Path, out_dir: Path, timeout: int, env: dict, cwd: Path) -> tuple[str, str, float, str, str]:
    """One run (retried once after a startup crash, CORE-025): (status, detail, seconds, stdout, stderr)."""
    rc, stdout, stderr, timed_out, secs = run_script(rom, script, out_dir, timeout, env, cwd)
    retried = ""
    if startup_crash(rc, stdout, secs, timed_out):
        retried = f"retried after exit {rc} at startup (CORE-025)"
        rc, stdout, stderr, timed_out, secs2 = run_script(rom, script, out_dir, timeout, env, cwd)
        secs += secs2
    (out_dir / "stdout.txt").write_text(stdout)
    (out_dir / "stderr.txt").write_text(stderr)
    fail = next((ln for ln in stdout.splitlines() if ln.startswith("RF_RESULT: FAIL")), None)
    if timed_out or (rc == 255 and "RF_RESULT:" not in stdout):
        status, detail = "TIMEOUT", f"no emu.stop() within {timeout}s (a Lua syntax error also looks like this: check stderr)"
    elif rc == 0 and not fail:
        status, detail = "PASS", ""
    else:
        status = "FAIL"
        detail = (fail or f"exit code {rc}").replace("RF_RESULT: FAIL - ", "")
        if not fail and stderr.strip():
            detail += ": " + stderr.strip().splitlines()[-1]
    if retried:
        detail = f"{retried}; {detail}" if detail else retried
    return status, detail, secs, stdout, stderr


def run_one(h: Hack, script: Path, timeout: int | None = None, env_extra: dict | None = None) -> Result:
    rel = script.resolve().relative_to((h.dir / "tests").resolve()) if script.resolve().is_relative_to(h.dir / "tests") else Path(script.name)
    name = str(rel.with_suffix("")).replace(os.sep, "_")
    tags = parse_tags(script)
    out_dir = h.build_dir / "test-results" / name
    shutil.rmtree(out_dir, ignore_errors=True)
    out_dir.mkdir(parents=True)
    calls = rf_test_calls(script)
    if len(calls) > 1:
        return Result(name, "FAIL", 0.0, f"rf.test called {len(calls)} times (lines {', '.join(map(str, calls))}): only "
                      "the last would run; one test per file (CORE-031)", out_dir, tags)
    tag = tags.get("timeout")
    timeout = timeout or (int(tag) if isinstance(tag, str) and tag.isdigit() else DEFAULT_TIMEOUT)
    extra, base_secs = dict(env_extra or {}), 0.0
    ram = tags.get("ram", "zeros")
    if ram not in RAM_STATES:
        return Result(name, "FAIL", 0.0, f"unknown @ram {ram!r} (only: {', '.join(RAM_STATES)})", out_dir, tags)
    extra["RF_RAM"] = RAM_STATES[ram]
    if "baseline" in tags:
        if tags["baseline"] != "base":
            return Result(name, "FAIL", 0.0, f"unknown @baseline {tags['baseline']!r} (only: base)", out_dir, tags)
        bdir = out_dir / "baseline"
        bdir.mkdir()
        benv = lua_env(h, bdir, {**extra, "RF_BASELINE": "record", "RF_BASELINE_DIR": str(bdir)})
        status, detail, base_secs, _, _ = run_once(baseline_rom(h), script, bdir, timeout, benv, h.dir)
        if status != "PASS":
            return Result(name, status, base_secs, f"base ROM run: {detail} (output in {bdir})", out_dir, tags)
        extra.update(RF_BASELINE="compare", RF_BASELINE_DIR=str(bdir))
    env = lua_env(h, out_dir, extra)
    status, detail, secs, _, _ = run_once(h.rom, script, out_dir, timeout, env, h.dir)
    return Result(name, status, secs + base_secs, detail, out_dir, tags)


# MesenCE sometimes aborts right after launch when several start at once (CORE-025: exit -6/-7 in ~0.3 s, no
# output, a different test each time; a rerun passes). Such a run never reached the Lua script.
STARTUP_CRASH_CODES = (-6, -7)
STARTUP_CRASH_SECONDS = 1.5


def startup_crash(rc: int, stdout: str, secs: float, timed_out: bool) -> bool:
    script_ran = any(ln.startswith(("RF_", "[rf]")) for ln in stdout.splitlines())
    return rc in STARTUP_CRASH_CODES and secs < STARTUP_CRASH_SECONDS and not timed_out and not script_ran


def collect(h: Hack, suites: list[str]) -> list[Path]:
    out = []
    for s in suites:
        d = h.dir / "tests" / s
        out += sorted(d.glob("*.lua")) if d.is_dir() else []
    return out


def table(results: list[Result]) -> str:
    if not results:
        return "no tests"
    w = max(len(r.name) for r in results)
    lines = [f"{'TEST'.ljust(w)}  STATUS     TIME  DETAIL"]
    lines += [f"{r.name.ljust(w)}  {r.status:8} {r.seconds:5.1f}s  {r.detail}" for r in results]
    counts = {s: sum(r.status == s for r in results) for s in ("PASS", "FAIL", "TIMEOUT", "SKIP")}
    lines += ["", "  ".join(f"{k}={v}" for k, v in counts.items())]
    return "\n".join(lines)


def resolve_script(h: Hack, s: str) -> Path:
    """A script argument as given (absolute or relative to the current directory), else relative to the hack
    folder or its tests/ folder (CORE-027: relative paths used to fail inside MesenCE's cwd)."""
    p = Path(s).expanduser()
    for cand in (p, h.dir / p, h.dir / "tests" / p):
        if cand.is_file():
            return cand.resolve()
    raise RfError(f"test script {s} not found (tried it as given, under hacks/{h.name}/ and hacks/{h.name}/tests/)")


def run(h: Hack, suites: list[str], scripts: list[str], strict: bool = False) -> bool:
    from .build import stale_reason
    why = stale_reason(h)
    if why:
        raise RfError(f"not testing: {why}")
    files = [resolve_script(h, s) for s in scripts] + collect(h, suites)
    if not files:
        print(f"no tests in {', '.join(suites)}")
        return True
    results = []
    for f in files:
        print(f"running {f.name} ...", flush=True)
        r = run_one(h, f)
        results.append(r)
        if r.status in ("FAIL", "TIMEOUT") or len(files) == 1:
            for fn in ("stdout.txt", "stderr.txt"):
                t = (r.out_dir / fn).read_text() if r.out_dir and (r.out_dir / fn).exists() else ""
                if t.strip():
                    print(f"--- {fn} ---\n{t.rstrip()}\n---")
    print()
    print(table(results))
    bad = [r for r in results if r.status in ("FAIL", "TIMEOUT") or (strict and r.status == "SKIP")]
    return not bad
