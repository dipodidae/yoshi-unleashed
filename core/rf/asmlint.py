"""`./rf check` ASM lint over a hack's own asar code (src/, shared/, uberasm/, pixi/, gps/).

Rules (each enforces a lesson that was hit more than once):
- CORE-019: an immediate whose expression has a binary operator (`#$100-!n`, `#16*32`) needs `.b`/`.w`/`.l` on the
  opcode: asar sizes an unsized immediate by its literal's digits, not its value (asar manual "Opcode Length
  Specification").
- CORE-028: `a+b*c` without brackets around the product. asar defaults to `math pri off` = left-to-right math
  (asar manual "math pri"), so it means `(a+b)*c`. Write `a+(b*c)`.
- Banned calls from pack.toml `[[asmlint.banned]]` (SMW-066: `SpinJumpStars` on the SA-1 base).

A line whose comment contains `asmlint-ok` is skipped (say why in the same comment).
Files credited to a community author in CREDITS.md are not ours and are skipped.
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from pathlib import Path

DIRS = ("src", "shared", "uberasm", "pixi", "gps")
MARKER = "asmlint-ok"
FIXED_SIZE = {"rep", "sep", "brk", "cop", "wdm"}      # one-byte immediates whatever the operand looks like
OPCODE = re.compile(r"^\s*(?:\.?[A-Za-z_]\w*:\s*|[+-]+\s+)?([A-Za-z]{3})(\.[bwlBWL])?\s+#(.*)$")
OPERAND_END = re.compile(r"[\w$%')\]>.]")
ADD, MUL = set("+-"), set("*/%")


@dataclass
class Hit:
    path: Path
    line: int
    lesson: str
    text: str

    def __str__(self) -> str:
        return f"{self.path}:{self.line}: {self.lesson}: {self.text}"


def strip_comment(line: str) -> tuple[str, str]:
    """(code, comment) with string and char literals blanked in code, so `;` or `+` inside them don't count."""
    out, quote = [], None
    for i, c in enumerate(line):
        if quote:
            out.append(" " if c != quote else c)
            if c == quote:
                quote = None
        elif c in "\"'":
            # 'x' is a char literal; a lone ' is left alone
            if c == "'" and not (i + 2 < len(line) and line[i + 2] == "'"):
                out.append(c)
                continue
            quote = c
            out.append(c)
        elif c == ";":
            return "".join(out), line[i:]
        else:
            out.append(c)
    return "".join(out), ""


def operators(expr: str) -> list[tuple[int, str]]:
    """Binary operators in expr as (bracket depth, op); a sign after another operator or `(` is unary.
    Commas and ` : ` (asar's statement separator) start a new expression at depth -1 so they never pair up."""
    ops, depth, prev, i = [], 0, "", 0
    while i < len(expr):
        c = expr[i]
        if c in "([":
            depth += 1
            prev = c
        elif c in ")]":
            depth -= 1
            prev = c
        elif c == "," or (c == ":" and expr[i - 1:i] == " "):
            ops.append((-1, ","))
            prev = ""
        elif c in "<>" and expr[i + 1:i + 2] == c:
            ops.append((depth, c * 2))
            prev, i = c, i + 1
        elif c in ADD | MUL | set("&|^"):
            if OPERAND_END.match(prev or " "):
                ops.append((depth, c))
            prev = c
        elif not c.isspace():
            prev = c
        i += 1
    return ops


def unbracketed_product(expr: str) -> bool:
    """CORE-028: a `*`/`/`/`%` after a `+`/`-` at the same bracket depth of the same expression."""
    seen: set[int] = set()
    for depth, op in operators(expr):
        if op == ",":
            seen.clear()
            continue
        seen = {d for d in seen if d <= depth}       # a closed bracket ended the additions inside it
        if op in ADD:
            seen.add(depth)
        elif op in MUL and depth in seen:
            return True
    return False


def lint_line(code: str, banned: list[dict]) -> list[tuple[str, str]]:
    """[(lesson, message)] for one comment-stripped line."""
    hits = []
    m = OPCODE.match(code)
    if m and not m.group(2) and m.group(1).lower() not in FIXED_SIZE:
        if any(op != "," for _, op in operators(m.group(3))):
            hits.append(("CORE-019", f"computed immediate without .b/.w/.l: `{code.strip()}` "
                                     f"(write {m.group(1)}.b or {m.group(1)}.w)"))
    if unbracketed_product(code.split("#", 1)[-1] if m else code):
        hits.append(("CORE-028", f"unbracketed product, asar evaluates left to right: `{code.strip()}` "
                                 "(bracket it: a+(b*c))"))
    for b in banned:
        if b["re"].search(code):
            hits.append((b.get("lesson", "banned"), f"calls {b['call']}: {b.get('why', 'banned by pack.toml')}"))
    return hits


def compile_banned(rules: list[dict]) -> list[dict]:
    out = []
    for r in rules:
        addr = r["call"].lstrip("$").upper()
        names = [re.escape(n) for n in r.get("labels", [])]
        alts = [rf"\${addr}\b"] + [rf"(?<![\w.]){n}\b" for n in names]
        out.append({**r, "re": re.compile("|".join(alts), re.I)})
    return out


def lint_text(text: str, path: Path, banned: list[dict] = ()) -> list[Hit]:
    hits = []
    for n, line in enumerate(text.splitlines(), 1):
        code, comment = strip_comment(line)
        if MARKER in comment or not code.strip():
            continue
        hits += [Hit(path, n, lesson, msg) for lesson, msg in lint_line(code, list(banned))]
    return hits


def community_files(hack_dir: Path) -> set[str]:
    """Paths (file or folder/) in CREDITS.md whose Author is not `ours`."""
    f = hack_dir / "CREDITS.md"
    out = set()
    if f.exists():
        for row in f.read_text().splitlines():
            cells = [c.strip().strip("`") for c in row.strip().strip("|").split("|")]
            if len(cells) >= 3 and cells[0] and not set(cells[0]) <= set("-: ") and cells[0] != "Path" \
                    and cells[2].lower() != "ours":
                out.add(cells[0])
    return out


def files(hack_dir: Path) -> list[Path]:
    theirs = community_files(hack_dir)
    out = []
    for d in DIRS:
        for f in sorted((hack_dir / d).rglob("*.asm")) if (hack_dir / d).is_dir() else []:
            r = f.relative_to(hack_dir).as_posix()
            if not any(r == t or (t.endswith("/") and r.startswith(t)) for t in theirs):
                out.append(f)
    return out


def lint_hack(hack_dir: Path, banned_rules: list[dict] = ()) -> list[Hit]:
    banned = compile_banned(list(banned_rules))
    hits = []
    for f in files(hack_dir):
        hits += lint_text(f.read_text(errors="replace"), f.relative_to(hack_dir.parent.parent), banned)
    return hits
