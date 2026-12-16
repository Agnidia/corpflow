#!/usr/bin/env python3
"""Wrap fixed-name sections in XML tags: <output_format>, <rules>, <guardrails>, <decision_rules>,
<constraints>, <examples>. Convention: skills/shared/example-tags.md.

The tag sits directly under the heading and closes at the end of the section,
so heading-based tooling (section-lint, skill loading) is unchanged.
Idempotent. A rules-type section with nested headings is reported, not changed;
an output_format, examples or constraints section keeps its sub-parts inside one tag. A matching
heading inside a section already wrapped is left alone, so tags never nest.
The title match ignores a trailing "(...)" or " — ..." qualifier.

Usage: wrap-sections.py [--write | --check | --lint] [--verbose] [PATH ...]
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DEFAULT_PATHS = ["skills", "agents", "commands"]
SKIP_DIRS = ("references/", "templates/", "scripts/", "assets/", "tests/", "fixtures/")

SECTIONS = {
    "output format": "output_format",
    "rules": "rules",
    "guardrails": "guardrails",
    "decision rules": "decision_rules",
    "constraints": "constraints",
    "examples": "examples",
}
NESTABLE = {"output_format", "examples", "constraints"}
QUALIFIER_RE = re.compile(r"\s*(?:\(.*|[—–].*)$")
TAGS = set(SECTIONS.values())
HEADING_RE = re.compile(r"^(#{1,6})\s+(.*?)\s*#*\s*$")
FENCE_RE = re.compile(r"^ *(`{3,}|~{3,})")
_ALT = "|".join(sorted(TAGS))
OPEN_RE = re.compile(rf"^<({_ALT})>\s*$")
CLOSE_RE = re.compile(rf"^</({_ALT})>\s*$")
SKIP_BEGIN = re.compile(r"<!--\s*(shell-rules|dv-rules):begin")
SKIP_END = re.compile(r"<!--\s*(shell-rules|dv-rules):end")


def scan(lines):
    """Yield (index, level, title, in_skip) for each real heading (outside fences)."""
    fence = None
    skip = False
    for i, ln in enumerate(lines):
        if SKIP_BEGIN.search(ln):
            skip = True
        if SKIP_END.search(ln):
            skip = False
        fm = FENCE_RE.match(ln)
        if fm:
            if fence is None:
                fence = fm.group(1)
            elif fm.group(1)[0] == fence[0] and len(fm.group(1)) >= len(fence):
                fence = None
            continue
        if fence:
            continue
        hm = HEADING_RE.match(ln)
        if hm:
            yield i, len(hm.group(1)), hm.group(2), skip


def process(text: str, rel: str):
    lines = text.split("\n")
    heads = list(scan(lines))
    inserts = []  # (body_start, last, tag) applied bottom-up
    manual = []
    covered_until = -1
    for n, (i, level, title, in_skip) in enumerate(heads):
        tag = SECTIONS.get(QUALIFIER_RE.sub("", title.strip()).lower())
        if not tag or in_skip or i < covered_until:
            continue
        end = len(lines)
        nested = False
        for j, lvl2, _, _ in heads[n + 1:]:
            if lvl2 <= level:
                end = j
                break
            nested = True
        body_start = i + 1
        while body_start < end and lines[body_start].strip() == "":
            body_start += 1
        if body_start >= end:
            continue
        if OPEN_RE.match(lines[body_start]):
            covered_until = end
            continue
        if nested and tag not in NESTABLE:
            manual.append(f"{rel}:{i + 1}: '{title}' has nested headings")
            continue
        last = end - 1
        while last > body_start and (lines[last].strip() == "" or lines[last].strip() == "---"):
            last -= 1
        # Last line of the body must not sit inside an unclosed fence.
        inserts.append((body_start, last, tag))
        covered_until = end
    for body_start, last, tag in sorted(inserts, reverse=True):
        lines[last + 1:last + 1] = ["", f"</{tag}>"]
        lines[body_start:body_start] = [f"<{tag}>", ""]
    return "\n".join(lines), len(inserts), manual


def lint(text: str, rel: str):
    errs = []
    lines = text.split("\n")
    open_tag = None
    fence = None
    for n, ln in enumerate(lines, 1):
        fm = FENCE_RE.match(ln)
        if fm:
            if fence is None:
                fence = fm.group(1)
            elif fm.group(1)[0] == fence[0] and len(fm.group(1)) >= len(fence):
                fence = None
            continue
        if fence:
            continue
        o = OPEN_RE.match(ln)
        c = CLOSE_RE.match(ln)
        if o:
            t = o.group(1)
            if open_tag:
                errs.append(f"{rel}:{n}: <{t}> opened inside <{open_tag}>")
            prev = n - 2
            while prev >= 0 and lines[prev].strip() == "":
                prev -= 1
            if prev < 0 or not HEADING_RE.match(lines[prev]):
                errs.append(f"{rel}:{n}: <{t}> must sit directly under a heading")
            open_tag = t
        elif c:
            if open_tag != c.group(1):
                errs.append(f"{rel}:{n}: stray or mismatched </{c.group(1)}>")
            open_tag = None
    if open_tag:
        errs.append(f"{rel}: unclosed <{open_tag}>")
    return errs


def iter_files(paths):
    for p in paths:
        p = Path(p) if Path(p).is_absolute() else ROOT / p
        if p.is_dir():
            yield from sorted(p.rglob("*.md"))
        elif p.is_file():
            yield p


def main():
    ap = argparse.ArgumentParser()
    g = ap.add_mutually_exclusive_group()
    g.add_argument("--write", action="store_true")
    g.add_argument("--check", action="store_true")
    g.add_argument("--lint", action="store_true")
    ap.add_argument("--verbose", "-v", action="store_true")
    ap.add_argument("paths", nargs="*", default=DEFAULT_PATHS)
    a = ap.parse_args()
    changed = wrapped = 0
    errs, manual = [], []
    for f in iter_files(a.paths):
        rel = str(f.relative_to(ROOT)) if f.is_relative_to(ROOT) else str(f)
        if any(s in rel for s in SKIP_DIRS):
            continue
        text = f.read_text(encoding="utf-8")
        if a.lint:
            errs += lint(text, rel)
            continue
        new, w, m = process(text, rel)
        manual += m
        wrapped += w
        if new != text:
            changed += 1
            if a.verbose:
                print(f"  {rel}: {w} section(s)")
            if a.write:
                f.write_text(new, encoding="utf-8")
            else:
                print(f"needs section tags: {rel}")
    if a.lint:
        print("\n".join(errs))
        print(f"section-tags-lint: {'FAIL' if errs else 'OK'} ({len(errs)} errors)")
        sys.exit(1 if errs else 0)
    for m in manual:
        print(f"manual: {m}")
    print(f"files changed: {changed}, sections wrapped: {wrapped}, manual: {len(manual)}")
    if a.check and (changed or manual):
        sys.exit(1)


if __name__ == "__main__":
    main()
