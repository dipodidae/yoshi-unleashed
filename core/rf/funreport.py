"""Fun report from a play session log (core/lua/recorder.lua -> build/play/session.jsonl).

The log is appended to by every emulator window (and power cycle) that runs the recorder, so it is split into
sessions: at a `{"session": ...}` header line, or, in logs older than the header, where the frame count `f` drops.
The latest session with any input is reported in detail; every session is listed with its input, so a window
left open with nobody playing (M0-19: 16 h on the title screen, input 0) cannot pass for the human's session."""
from __future__ import annotations

import json
import time
from collections import Counter
from pathlib import Path

from .errors import RfError

IDLE_SECONDS = 10       # this long without input reads as "stuck or confused" (or a break)


def sessions(rows: list[dict]) -> list[dict]:
    """[{"start": unix time or None, "rom": str or None, "rows": [...]}, ...] in log order, empty ones dropped."""
    out: list[dict] = []
    cur = None
    for r in rows:
        if "session" in r:
            cur = {"start": r["session"], "rom": r.get("rom"), "rows": []}
            out.append(cur)
            continue
        if cur is None or (cur["rows"] and r.get("f", 0) <= cur["rows"][-1].get("f", 0)):
            cur = {"start": r.get("t"), "rom": None, "rows": []}
            out.append(cur)
        cur["rows"].append(r)
    for s in out:
        if s["start"] is None and s["rows"]:
            s["start"] = s["rows"][0].get("t")
    return [s for s in out if s["rows"]]


def _when(t) -> str:
    return time.strftime("%Y-%m-%d %H:%M", time.localtime(t)) if t else "?"


def _dur(n: int) -> str:
    return f"{n // 3600} h {n // 60 % 60} min" if n >= 3600 else f"{n // 60} min {n % 60} s"


def report(log: Path) -> str:
    if not log.exists():
        raise RfError(f"{log} missing: play a session first (./rf play <hack>)")
    rows = [json.loads(l) for l in log.read_text().splitlines() if l.strip()]
    sess = sessions(rows)
    if not sess:
        raise RfError(f"{log} is empty")
    played = [s for s in sess if any(r.get("input", 0) for r in s["rows"])]
    out = ["# Fun report", ""]
    if len(sess) > 1:
        out.append(f"- sessions in the log: {len(sess)}")
        for s in sess:
            n = sum(r.get("input", 0) for r in s["rows"])
            out.append(f"  - {_when(s['start'])}, {_dur(len(s['rows']))}: " +
                       (f"input on {n} frames" if n else "no input at all (nobody played in this window)"))
    if not played:
        out += ["- no input in any session: nobody played (a window left open, e.g. on the title screen),",
                "  so there is nothing to report. Ask the human to play again."]
        return "\n".join(out)
    s = played[-1]
    r_ = s["rows"]
    secs = len(r_)
    out.append(f"- session: {_when(s['start'])}, {_dur(secs)} of play ({secs} samples, "
               f"input on {sum(r.get('input', 0) for r in r_)} frames)")
    if "room" in r_[0]:
        per = Counter(r["room"] for r in r_)
        out.append("- time per room (s): " + ", ".join(f"{k}: {v}" for k, v in per.most_common(10)))
    if "mode" in r_[0]:
        per = Counter(r["mode"] for r in r_)
        out.append("- time per mode (s, game mode in hex): " + ", ".join(f"${k:02X}: {v}" for k, v in per.most_common(10)))
    if "restart" in r_[0]:
        changes = sum(1 for a, b in zip(r_, r_[1:]) if b["restart"] != a["restart"])
        out.append(f"- restarts / deaths: {changes}")
    idle, run, start = [], 0, 0
    for i, r in enumerate(r_):
        if r.get("input", 0) == 0:
            run, start = run + 1, start if run else i
        else:
            if run >= IDLE_SECONDS:
                idle.append((start, run, r_[start].get("room", r_[start].get("mode"))))
            run = 0
    if run >= IDLE_SECONDS:
        idle.append((start, run, r_[start].get("room", r_[start].get("mode"))))
    key = "room" if "room" in r_[0] else "mode"
    out.append(f"- idle stretches >= {IDLE_SECONDS} s: {len(idle)}" +
               ("".join(f"\n  - at {s0 // 60}:{s0 % 60:02d} for {n} s" + (f" ({key} {f'${rm:02X}' if key == 'mode' else rm})" if rm is not None else "")
                        for s0, n, rm in idle[:10])))
    out += ["", "Read with the human's one-line verdict. Long idle in one room = unclear goal or too hard;",
            "many restarts in one room = a difficulty spike; very short rooms = maybe no challenge."]
    return "\n".join(out)
