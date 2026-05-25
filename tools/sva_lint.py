#!/usr/bin/env python3
"""
SVA linter — style/correctness checks for concurrent SystemVerilog Assertions.

Rules
-----
SVA001  assert/assume/cover property must have a leading label
SVA002  assert property must have an `else $error/$fatal/$warning/$info` action
SVA003  property block must contain `disable iff (...)`
SVA004  unbounded liveness (`##[m:$]` or `s_eventually` / `eventually`)
SVA005  property declared but never asserted/assumed/covered in this file

Suppression
-----------
Inline (on the same line or the line immediately above):
    // sva-lint: ignore SVA003
    // sva-lint: ignore SVA003, SVA005

Whole file (anywhere in the file):
    // sva-lint: ignore-file SVA005

Usage
-----
    tools/sva_lint.py [--list-rules] [files...]

Exits nonzero if any findings remain after suppression.
"""

from __future__ import annotations

import argparse
import glob
import re
import sys
from dataclasses import dataclass


RULES = {
    "SVA001": "assert/assume/cover property must have a leading label",
    "SVA002": "assert property must have an `else $error/$fatal/...` action",
    "SVA003": "property block must include `disable iff (...)`",
    "SVA004": "unbounded liveness — use bounded ##[m:n] instead of ##[m:$] / s_eventually",
    "SVA005": "property declared but never asserted/assumed/covered in this file",
}


@dataclass
class Finding:
    file: str
    line: int
    rule: str
    msg: str

    def fmt(self) -> str:
        return f"{self.file}:{self.line}: {self.rule}: {self.msg}"


# ---------- pragmas (must run before comment stripping) ----------

_PRAGMA_FILE = re.compile(
    r"//\s*sva-lint:\s*ignore-file\s+([A-Z]+\d{3}(?:\s*,\s*[A-Z]+\d{3})*)",
    re.IGNORECASE,
)
_PRAGMA_LINE = re.compile(
    r"//\s*sva-lint:\s*ignore\s+([A-Z]+\d{3}(?:\s*,\s*[A-Z]+\d{3})*)",
    re.IGNORECASE,
)


def collect_pragmas(src: str):
    file_rules: set[str] = set()
    line_rules: dict[int, set[str]] = {}
    for lineno, line in enumerate(src.splitlines(), start=1):
        m = _PRAGMA_FILE.search(line)
        if m:
            for r in re.split(r"\s*,\s*", m.group(1)):
                file_rules.add(r.upper())
            continue  # ignore-file line cannot also carry a per-line ignore
        m = _PRAGMA_LINE.search(line)
        if m:
            for r in re.split(r"\s*,\s*", m.group(1)):
                line_rules.setdefault(lineno, set()).add(r.upper())
    return line_rules, file_rules


# ---------- comment stripping (preserves line count) ----------

def strip_comments(src: str) -> str:
    out: list[str] = []
    i, n = 0, len(src)
    in_block = False
    in_line = False
    while i < n:
        c = src[i]
        nxt = src[i + 1] if i + 1 < n else ""
        if in_block:
            if c == "*" and nxt == "/":
                out.append("  ")
                i += 2
                in_block = False
                continue
            out.append("\n" if c == "\n" else " ")
            i += 1
            continue
        if in_line:
            if c == "\n":
                out.append("\n")
                in_line = False
                i += 1
                continue
            out.append(" ")
            i += 1
            continue
        if c == "/" and nxt == "*":
            out.append("  ")
            i += 2
            in_block = True
            continue
        if c == "/" and nxt == "/":
            out.append("  ")
            i += 2
            in_line = True
            continue
        out.append(c)
        i += 1
    return "".join(out)


# ---------- parsing ----------

_RE_PROPERTY_START = re.compile(r"^\s*property\s+(\w+)\b")
_RE_ENDPROPERTY = re.compile(r"\bendproperty\b")
_RE_DISABLE_IFF = re.compile(r"\bdisable\s+iff\b")
_RE_UNBOUNDED_DELAY = re.compile(r"##\s*\[\s*\d+\s*:\s*\$\s*\]")
_RE_EVENTUALLY = re.compile(r"\b(s_eventually|eventually)\b")

# assert/assume/cover property — optional preceding `LABEL :`
_RE_STMT = re.compile(
    r"(?P<label>\b\w+\s*:\s*)?\b(?P<kind>assert|assume|cover)\s+property\s*\(",
    re.IGNORECASE,
)
_RE_LEADING_IDENT = re.compile(r"\s*(\w+)")
_RE_ELSE_ACTION = re.compile(r"\belse\b\s*(?:begin\b|\$\w+)")


def line_of(src: str, pos: int) -> int:
    return src.count("\n", 0, pos) + 1


def find_property_blocks(clean_lines: list[str]):
    """Yield (name, start_line, body_text)."""
    i = 0
    while i < len(clean_lines):
        m = _RE_PROPERTY_START.match(clean_lines[i])
        if not m:
            i += 1
            continue
        name = m.group(1)
        start = i + 1  # 1-indexed
        body: list[str] = [clean_lines[i]]
        j = i + 1
        while j < len(clean_lines):
            body.append(clean_lines[j])
            if _RE_ENDPROPERTY.search(clean_lines[j]):
                break
            j += 1
        yield (name, start, "\n".join(body))
        i = j + 1


def find_balanced_close(src: str, open_pos: int) -> int:
    """Given index of '(' in src, return index just past the matching ')'."""
    depth = 1
    i = open_pos + 1
    while i < len(src) and depth > 0:
        c = src[i]
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
        i += 1
    return i


# ---------- per-file lint ----------

def lint_file(path: str) -> list[Finding]:
    try:
        raw = open(path, "r", encoding="utf-8", errors="replace").read()
    except OSError as e:
        return [Finding(path, 0, "SVA000", f"could not read file: {e}")]

    line_rules, file_rules = collect_pragmas(raw)
    clean = strip_comments(raw)
    clean_lines = clean.splitlines()

    findings: list[Finding] = []

    def emit(line: int, rule: str, msg: str):
        if rule in file_rules:
            return
        if rule in line_rules.get(line, set()):
            return
        if rule in line_rules.get(line - 1, set()):
            return
        findings.append(Finding(path, line, rule, msg))

    # SVA003 / SVA004: scan property blocks
    declared_properties: dict[str, int] = {}
    for name, start, body in find_property_blocks(clean_lines):
        declared_properties[name] = start
        if not _RE_DISABLE_IFF.search(body):
            emit(start, "SVA003", f"property `{name}` has no `disable iff` clause")
        if _RE_UNBOUNDED_DELAY.search(body):
            emit(start, "SVA004",
                 f"property `{name}` uses unbounded delay `##[m:$]`")
        if _RE_EVENTUALLY.search(body):
            emit(start, "SVA004",
                 f"property `{name}` uses `s_eventually`/`eventually` — prefer bounded `##[m:n]`")

    # SVA001 / SVA002 / SVA005: scan assert/assume/cover property statements
    used: set[str] = set()
    for m in _RE_STMT.finditer(clean):
        stmt_start_pos = m.start()
        line = line_of(clean, stmt_start_pos)
        kind = m.group("kind").lower()
        label = m.group("label")

        # SVA001 — label required
        if not label:
            emit(line, "SVA001",
                 f"`{kind} property` has no leading label (prefix with `NAME:`)")

        # locate the matching ')'
        open_paren = m.end() - 1  # m matches up through '('
        close_paren = find_balanced_close(clean, open_paren)

        # body inside (...)
        inner = clean[open_paren + 1:close_paren - 1]

        # SVA004 also applies to inline expressions in assert/cover/assume
        if _RE_UNBOUNDED_DELAY.search(inner):
            emit(line, "SVA004",
                 f"inline `{kind} property` uses unbounded delay `##[m:$]`")
        if _RE_EVENTUALLY.search(inner):
            emit(line, "SVA004",
                 f"inline `{kind} property` uses `s_eventually`/`eventually`")

        # tail = text between ')' and the next ';'
        semi = clean.find(";", close_paren)
        tail = clean[close_paren:semi if semi != -1 else len(clean)]

        # SVA002 — asserts need an else action
        if kind == "assert":
            if not _RE_ELSE_ACTION.search(tail):
                emit(line, "SVA002",
                     "`assert property` lacks `else $error/$fatal/...` action")

        # SVA005 — track named property references.
        # Skip inline clocked-property forms whose argument starts with `@`.
        if not inner.lstrip().startswith("@"):
            ref = _RE_LEADING_IDENT.match(inner)
            if ref:
                used.add(ref.group(1))

    for name, start in declared_properties.items():
        if name not in used:
            emit(start, "SVA005",
                 f"property `{name}` declared but never asserted/assumed/covered")

    return findings


# ---------- CLI ----------

def expand_args(patterns: list[str]) -> list[str]:
    out: list[str] = []
    for p in patterns:
        if any(c in p for c in "*?["):
            out.extend(sorted(glob.glob(p, recursive=True)))
        else:
            out.append(p)
    return out


def main() -> int:
    ap = argparse.ArgumentParser(description="SVA linter")
    ap.add_argument("files", nargs="*", help="SV files or globs to lint")
    ap.add_argument("--list-rules", action="store_true",
                    help="Print rule IDs and descriptions, then exit")
    args = ap.parse_args()

    if args.list_rules:
        for rule, desc in RULES.items():
            print(f"  {rule}  {desc}")
        return 0

    if not args.files:
        ap.error("no files specified")

    files = expand_args(args.files)
    if not files:
        print("error: no files matched", file=sys.stderr)
        return 2

    all_findings: list[Finding] = []
    for f in files:
        all_findings.extend(lint_file(f))

    all_findings.sort(key=lambda x: (x.file, x.line, x.rule))
    for f in all_findings:
        print(f.fmt())

    if all_findings:
        print(f"\n{len(all_findings)} finding(s) across {len(files)} file(s).",
              file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
