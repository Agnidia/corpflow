#!/usr/bin/env python3
"""Wrap code samples in behaviour-named XML tags.

<example_of_X>, <good_example_of_X>, <bad_example_of_X> surround a fenced
sample so a model reads the sample boundary and its intent unambiguously.
Idempotent: an already-wrapped fence is left alone. A yaml fence that holds a
`handoff:` block takes the fixed <handoff_template> tag. Convention:
skills/shared/example-tags.md.

Usage:
  wrap-examples.py [--write | --check | --lint | --retag | --apply-map FILE] [-v] [PATH ...]
  --retag      one-shot migration: re-derive kind and name of every wrapped sample
               (overwrites hand-picked names; apply --apply-map afterwards)
  --apply-map  FILE lines "path:old_tag=new_tag" rename tags by hand
PATH is a file or directory; default is skills/ agents/ commands/.
"""
import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
DEFAULT_PATHS = ["skills", "agents", "commands"]

FENCE_RE = re.compile(r"^(?P<indent> *)(?P<mark>`{3,}|~{3,})(?P<info>[^`]*)$")
TAG_NAME = r"(?:good_|bad_)?example_of_[a-z0-9_]+"
OPEN_TAG_RE = re.compile(rf"^ *<({TAG_NAME})>\s*$")
# A fence directly under one of these is already wrapped; they are not sample tags.
FIXED_OPEN_RE = re.compile(r"^ *<(example|handoff_template)>\s*$")
HANDOFF_RE = re.compile(r"^\s*handoff:\s*$", re.M)
CLOSE_TAG_RE = re.compile(rf"^ *</({TAG_NAME})>\s*$")
HEADING_RE = re.compile(r"^#{1,6}\s+(.*)$")

CODE_LANGS = {"swift", "objc", "objective-c", "metal", "c", "cpp", "xml", "plist", "yaml", "yml",
              "json", "jsonc", "python", "py", "kotlin", "javascript", "js", "typescript", "ts", "ruby"}
SHELL_LANGS = {"bash", "sh", "zsh", "shell", "jq"}
NON_CODE_LANGS = {"", "text", "markdown", "md", "diff", "console", "output", "csv", "mermaid"}
# agents/ and commands/ hold instructions and output templates; only
# these language fences are samples there.
STRICT_DIRS = ("agents/", "commands/")
STRICT_LANGS = {"swift", "objc", "objective-c", "metal", "xml", "javascript", "typescript", "python"}
# Skip reasons that need no action. Anything else fails --check.
ALLOWED_SKIPS = {"rule-block", "command", "output", "template", "consultant-json", "brief-canon"}
# brief-compose.sh and the PR body copy these files, or regions of them, byte for byte;
# a tag there would land in every stage brief or PR body.
SKIP_PATH_PARTS = ("/assets/", "/templates/", "/tests/", "/fixtures/", "/scripts/")
TPL_HEAD_RE = re.compile(r"^### #tpl-")
TPL_STOP_RE = re.compile(r"^###? ")

COMMENT = r"^\s*(?://+|#+|/\*+|\*|--)\s*"
BAD_LINE = re.compile(r"❌|" + COMMENT + r"(?:(?:DON'?T|DO NOT)\s*:|(?:AVOID)\b\s*(?:[:,]|$)|"
                      r"(?:BAD|WRONG|INCORRECT|ANTI-?PATTERN)\b)", re.I | re.M)
GOOD_LINE = re.compile(r"✅|" + COMMENT + r"(?:DO|GOOD|CORRECT|RIGHT)\s*(?::|$)", re.I | re.M)
BAD_LABEL = re.compile(r"❌|\bDON'?T\b|\bAnti-?pattern\b|\bInsecure\b|\bWrong\b|\bIncorrect\b|\bBad\b", re.I)
GOOD_LABEL = re.compile(r"✅|\bDO\b:|\bSecure\b|\bCorrect\b|\bGood\b|\bRight\b")
MARKER_TEXT = re.compile(r"^.*?(?:✅|❌|\b(?:DO|DON'?T|BAD|GOOD|WRONG|CORRECT|INCORRECT|AVOID|ANTI-?PATTERN)\b\s*[:—–-])",
                         re.I)

GENERIC = {"", "example", "examples", "usage", "code", "pattern", "patterns", "ai_generated_pattern",
           "ai_generated_patterns", "ai_generated", "insecure", "secure", "wrong", "right", "bad", "good",
           "correct", "incorrect", "before", "after", "do", "dont", "swift", "sample", "controls", "toolbar",
           "sf_symbols", "layout", "setup", "implementation", "basic", "advanced", "overview", "example_code"}
NEG_LEAD = re.compile(r"^(?:do not|dont|don't|never|avoiding|avoid|prefer|using|use|instead of|instead|always|"
                      r"insecure|secure|correct|incorrect|wrong|right|good|bad|do|not|critical|warning|note|important|caution)\b[\s:—–,-]*", re.I)
NEG_NAME = re.compile(r"^(?:avoiding|avoid|never|dont|do_not|prefer|use|using|instead|always|not)_")
LEAD_STOP = {"a", "an", "the", "of", "for", "to", "and", "or", "that", "this", "these", "those", "which", "it"}
TRAIL_STOP = {"a", "an", "the", "of", "in", "on", "to", "with", "when", "and", "or", "for", "is", "are", "at",
              "by", "over", "from", "as", "not", "only", "but", "if", "that", "so", "through", "while",
              "instead", "into", "its", "it", "be", "this", "than", "then", "via", "same", "other", "own", "each",
              "every", "any", "all", "both", "such", "very", "more", "most", "much", "their", "there"}
MAX_WORDS = 8
SKIP_BEGIN = re.compile(r"<!--\s*(shell-rules|dv-rules):begin")
SKIP_END = re.compile(r"<!--\s*(shell-rules|dv-rules):end")
IDENT_RE = re.compile(r"\b(?:func|class|struct|enum|protocol|actor|extension|def|lane)\s+([A-Za-z_][A-Za-z0-9_]*)")


def words_of(text: str) -> list[str]:
    text = re.sub(r"[✅❌⚠️✓✗*_`]", " ", text)
    text = re.sub(r"\(.*?\)", " ", text)
    return re.findall(r"[a-z0-9]+", text.lower().replace("'", ""))


def slugify(text: str) -> str:
    """Turn a label into a snake_case phrase, cut at a clause boundary, never on a connective."""
    text = text.strip()
    while NEG_LEAD.match(text):
        text = NEG_LEAD.sub("", text, count=1).strip()
    clause = re.split(r"\s*[,;:—–]\s|\s-\s|\.\s", text, maxsplit=1)[0]
    words = words_of(clause)
    if len(words) < 2:
        words = words_of(text)
    while len(words) > 1 and words[0].isdigit():
        words.pop(0)
    words = words[:MAX_WORDS]
    while len(words) > 1 and words[0] in LEAD_STOP:
        words.pop(0)
    while len(words) > 1 and words[-1] in TRAIL_STOP:
        words.pop()
    return "_".join(words)


def clean_label(line: str) -> str:
    line = re.sub(r"^\s*(//|#|--|/\*+|\*)\s*", "", line.strip())
    line = re.sub(r"[✅❌]\s*", "", line)
    return line.strip(" *:`")


def heading_name(heading: str) -> str:
    h = re.sub(r"^(Anti-?Pattern\s*#?\d*|Pattern\s*#?\d*)\s*[—–:-]\s*", "", heading, flags=re.I)
    h = re.sub(r"^(?:step|part|phase)\s*\d+\s*[—–:.-]?\s*", "", h, flags=re.I)
    h = re.sub(r"^#?\d+[.)]?\s*", "", h)
    return slugify(h)


VERDICT_START = re.compile(r"^(?:bad|good|wrong|right|correct|incorrect|insecure|secure|don'?t|do|avoid|anti-?pattern)\b",
                           re.I)


def is_explicit_label(label: str) -> bool:
    """A label that gives a verdict: bold, marked ✅/❌, or a short line that opens with one."""
    t = label.strip()
    if not t or len(t) >= 140:
        return False
    if t.startswith("**") or "✅" in t or "❌" in t:
        return True
    return len(t.split()) <= 6 and bool(VERDICT_START.match(t.lstrip("#-* ")))


def classify(fence_body: list[str], label: str) -> str:
    body = "\n".join(fence_body)
    has_bad = bool(BAD_LINE.search(body))
    has_good = bool(GOOD_LINE.search(body))
    if has_bad and has_good:
        return "example"
    if has_bad:
        return "bad_example"
    if has_good:
        return "good_example"
    if is_explicit_label(label):
        if BAD_LABEL.search(label):
            return "bad_example"
        if GOOD_LABEL.search(label):
            return "good_example"
    return "example"


def snake(ident: str) -> str:
    return "_".join(w.lower() for w in re.findall(r"[A-Z]?[a-z0-9]+|[A-Z]+(?![a-z])", ident))


def is_prose(label: str) -> bool:
    """A plain sentence before a fence names nothing; bold or short labels do."""
    t = label.strip()
    if re.match(r"^(?:[-*+]|\d+[.)])\s", t):
        return True
    return not t.startswith("**") and (len(t.split()) > 9 or ". " in t)


def derive_name(fence_body: list[str], label: str, heading: str) -> str:
    candidates = []
    for ln in fence_body:
        if re.match(COMMENT, ln) and MARKER_TEXT.search(ln):
            candidates.append(slugify(MARKER_TEXT.sub("", ln).strip(" */")))
            break
    if label and len(label) < 140 and not is_prose(label):
        stripped = re.sub(r"\*\*|[✅❌]", "", label).strip(" :")
        part = re.split(r"\s[—–]\s", stripped, maxsplit=1)
        candidates.append(slugify(clean_label(part[1] if len(part) == 2 else stripped)))
    candidates.append(heading_name(heading))
    usable = [c for c in candidates if c and c not in GENERIC]
    for c in usable:
        if len(c.split("_")) >= 2:
            return c
    ident = IDENT_RE.search("\n".join(fence_body))
    base = usable[0] if usable else heading_name(heading)
    if ident:
        extra = snake(ident.group(1))
        if base and extra not in base:
            return slugify(f"{base} {extra}".replace("_", " "))
        return extra or base or "sample"
    return base or "sample"


def unwrap(lines: list[str]):
    """Strip existing example tags; return (lines, {fence_start_index: old_tag})."""
    out, old_at, i = [], {}, 0
    while i < len(lines):
        m = OPEN_TAG_RE.match(lines[i])
        if m and i + 2 < len(lines) and lines[i + 1] == "" and FENCE_RE.match(lines[i + 2]):
            fm = FENCE_RE.match(lines[i + 2])
            close = re.compile(r"^ *" + re.escape(fm["mark"][0]) + "{" + str(len(fm["mark"])) + r",}\s*$")
            j = i + 3
            while j < len(lines) and not close.match(lines[j]):
                j += 1
            if j + 2 < len(lines) + 0 and lines[j + 1] == "" and lines[j + 2].strip() == f"</{m.group(1)}>":
                old_at[len(out)] = m.group(1)
                out.extend(lines[i + 2:j + 1])
                i = j + 3
                continue
        out.append(lines[i])
        i += 1
    return out, old_at


def eligibility(lang: str, kind: str, strict: bool, rel: str, in_skip: bool, in_tpl: bool = False):
    """Return (wrap?, reason). A reason outside ALLOWED_SKIPS makes --check fail."""
    if in_tpl:
        return False, "brief-canon"
    if in_skip:
        return False, "rule-block"
    if lang == "json" and rel.startswith("agents/"):
        return False, "consultant-json"
    if lang in SHELL_LANGS:
        return (kind != "example"), "command"
    if lang in NON_CODE_LANGS:
        return False, "template" if strict else "output"
    if lang in (STRICT_LANGS if strict else CODE_LANGS):
        return True, ""
    if strict and lang in CODE_LANGS:
        return False, "template"
    return False, "unclassified"


def process(text: str, rel: str, verbose: bool, retag: bool = False):
    strict = rel.startswith(STRICT_DIRS)
    lines = text.split("\n")
    old_at: dict[int, str] = {}
    if retag:
        lines, old_at = unwrap(lines)
    out: list[str] = []
    used: dict[str, int] = {}
    heading = ""
    in_skip = False
    in_tpl = False
    i = 0
    wrapped = 0
    skips: list[tuple[int, str, str]] = []
    flags: list[str] = []
    changes: list[str] = []
    if not retag:
        for ln in lines:
            m = OPEN_TAG_RE.match(ln)
            if m:
                used[m.group(1)] = 1
    while i < len(lines):
        ln = lines[i]
        if SKIP_BEGIN.search(ln):
            in_skip = True
        if SKIP_END.search(ln):
            in_skip = False
        fm = FENCE_RE.match(ln)
        if not fm:
            hm = HEADING_RE.match(ln)
            if hm:
                heading = hm.group(1)
                if TPL_HEAD_RE.match(ln):
                    in_tpl = True
                elif TPL_STOP_RE.match(ln):
                    in_tpl = False
            out.append(ln)
            i += 1
            continue
        indent, mark, info = fm["indent"], fm["mark"], fm["info"].strip()
        j = i + 1
        close_re = re.compile(r"^ *" + re.escape(mark[0]) + "{" + str(len(mark)) + r",}\s*$")
        while j < len(lines) and not close_re.match(lines[j]):
            j += 1
        if j >= len(lines):  # unterminated fence: copy the rest untouched
            out.extend(lines[i:])
            break
        body = lines[i + 1:j]
        lang = info.split()[0].lower() if info else ""
        block = lines[i:j + 1]

        k = len(out) - 1
        while k >= 0 and out[k].strip() == "":
            k -= 1
        label = out[k] if k >= 0 else ""
        if CLOSE_TAG_RE.match(label) or HEADING_RE.match(label):
            label = ""
        already = bool(k >= 0 and (OPEN_TAG_RE.match(out[k]) or FIXED_OPEN_RE.match(out[k])))
        if already:
            out.extend(block)
            i = j + 1
            continue
        kind = classify(body, label)
        ok, reason = eligibility(lang, kind, strict, rel, in_skip, in_tpl)
        # A handoff block is a template in any directory, so it bypasses the strict-dir skip.
        is_handoff = (lang in {"yaml", "yml"} and not in_skip and not in_tpl
                      and bool(HANDOFF_RE.search("\n".join(body))))
        ok = ok or is_handoff
        if is_handoff:
            name, tag = "", "handoff_template"
        elif ok:
            name = derive_name(body, label, heading)
            base = f"{kind}_of_{name}"
            tag = base
            n = used.get(base, 0)
            if n:
                tag = f"{base}_{n + 1}"
            used[base] = n + 1
        if ok:
            if out and out[-1].strip() != "":
                out.append("")
            out.extend([f"{indent}<{tag}>", ""])
            out.extend(block)
            out.extend(["", f"{indent}</{tag}>"])
            if j + 1 < len(lines) and lines[j + 1].strip() != "":
                out.append("")
            wrapped += 1
            old = old_at.get(i)
            if old and not is_handoff:
                if old.split("_of_")[0] != tag.split("_of_")[0]:
                    changes.append(f"{rel}:{i + 1}: kind {old.split('_of_')[0]} -> {tag.split('_of_')[0]}")
                oname = old.split("_of_", 1)[1]
                if (len(name.split("_")) <= 2 or name in GENERIC or re.search(r"_\d+$", tag)
                        or NEG_NAME.match(oname)):
                    flags.append(f"{rel}:{i + 1}: {old} -> {tag}")
            if verbose:
                print(f"  {rel}:{i + 1}: <{tag}>")
        else:
            out.extend(block)
            skips.append((i + 1, lang, reason))
        i = j + 1
    return "\n".join(out), wrapped, skips, flags, changes


def name_errors(tag: str) -> list[str]:
    errs = []
    name = tag.split("_of_", 1)[1]
    ws = name.split("_")
    if NEG_NAME.match(name):
        errs.append("name starts with a negation or instruction word")
    if len(ws) > 1 and ws[-1] in TRAIL_STOP:
        errs.append("name ends on a connective")
    if len(ws) > MAX_WORDS:
        errs.append(f"name has more than {MAX_WORDS} words")
    if name in GENERIC:
        errs.append("name is generic")
    if len(ws) < 2:
        errs.append("name has fewer than 2 words")
    if re.fullmatch(r"(?:part|step|section|example)_\d+", name):
        errs.append("name is a bare ordinal")
    if ws[0].isdigit():
        errs.append("name starts with a number")
    if re.match(r"[a-z][0-9]?_", name) or re.search(r"(?:^|_)steps?_[0-9]", name):
        errs.append("name is a step label")
    return errs


def lint_file(text: str, rel: str) -> list[str]:
    """Format errors: unbalanced tags, nesting, duplicate or poor names, kind/marker mismatch."""
    errs = []
    stack = []
    seen = set()
    lines = text.split("\n")
    in_fence = None
    for n, ln in enumerate(lines, 1):
        fm = FENCE_RE.match(ln)
        if in_fence:
            if fm and fm["mark"][0] == in_fence[0] and len(fm["mark"]) >= len(in_fence) and not fm["info"].strip():
                in_fence = None
            continue
        if fm:
            in_fence = fm["mark"]
            continue
        fx = FIXED_OPEN_RE.match(ln) or re.match(r"^ *</(example|handoff_template)>\s*$", ln)
        if fx:
            tag = fx.group(1)
            if ln.lstrip().startswith("</"):
                if not stack or stack[-1][0] != tag:
                    errs.append(f"{rel}:{n}: stray or mismatched </{tag}>")
                else:
                    stack.pop()
            else:
                if stack:
                    errs.append(f"{rel}:{n}: nested <{tag}> inside <{stack[-1][0]}>")
                stack.append((tag, n))
            continue
        m = OPEN_TAG_RE.match(ln)
        if m:
            tag = m.group(1)
            if stack:
                errs.append(f"{rel}:{n}: nested <{tag}> inside <{stack[-1][0]}>")
            if tag in seen:
                errs.append(f"{rel}:{n}: duplicate tag <{tag}>")
            seen.add(tag)
            errs += [f"{rel}:{n}: <{tag}>: {e}" for e in name_errors(tag)]
            if n >= 2 and lines[n - 2].strip() != "":
                errs.append(f"{rel}:{n}: <{tag}> needs a blank line before it")
            stack.append((tag, n))
            if n + 1 < len(lines) and lines[n] == "" and n + 1 < len(lines) and FENCE_RE.match(lines[n + 1]):
                mk = FENCE_RE.match(lines[n + 1])["mark"]
                end = n + 2
                while end < len(lines) and not re.match(r"^ *" + re.escape(mk[0]) + "{" + str(len(mk)) + r",}\s*$", lines[end]):
                    end += 1
                body_kind = classify(lines[n + 1:end][1:], "")
                kind = tag.split("_of_")[0]
                prev = n - 2
                while prev >= 0 and lines[prev].strip() == "":
                    prev -= 1
                label = lines[prev] if prev >= 0 and not HEADING_RE.match(lines[prev]) else ""
                if kind != "example" and body_kind == "example" and not is_explicit_label(label):
                    errs.append(f"{rel}:{n}: <{tag}> rests on prose; mark the sample or use example_of_")
                if body_kind == "bad_example" and kind != "bad_example":
                    errs.append(f"{rel}:{n}: <{tag}> holds a bad-marked sample; use bad_example_of_")
                if body_kind == "good_example" and kind == "bad_example":
                    errs.append(f"{rel}:{n}: <{tag}> holds a good-marked sample")
            continue
        c = CLOSE_TAG_RE.match(ln)
        if c:
            if not stack or stack[-1][0] != c.group(1):
                errs.append(f"{rel}:{n}: stray or mismatched </{c.group(1)}>")
            else:
                stack.pop()
            if n < len(lines) and lines[n].strip() != "":
                errs.append(f"{rel}:{n}: </{c.group(1)}> needs a blank line after it")
    for name, n in stack:
        errs.append(f"{rel}:{n}: unclosed <{name}>")
    return errs


def apply_map(path: Path, mapping: dict[str, str]) -> int:
    text = path.read_text(encoding="utf-8")
    new = text
    for old, newtag in mapping.items():
        new = new.replace(f"<{old}>", f"<{newtag}>").replace(f"</{old}>", f"</{newtag}>")
    if new != text:
        path.write_text(new, encoding="utf-8")
        return 1
    return 0


def iter_files(paths):
    for p in paths:
        p = (ROOT / p) if not Path(p).is_absolute() else Path(p)
        if p.is_dir():
            yield from sorted(p.rglob("*.md"))
        elif p.is_file():
            yield p


def main():
    ap = argparse.ArgumentParser()
    mode = ap.add_mutually_exclusive_group()
    mode.add_argument("--write", action="store_true")
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--lint", action="store_true", help="validate existing tags only")
    mode.add_argument("--retag", action="store_true", help="re-derive kind and name of wrapped samples")
    mode.add_argument("--apply-map", metavar="FILE", help="rename tags: lines 'path:old_tag=new_tag'")
    ap.add_argument("--verbose", "-v", action="store_true")
    ap.add_argument("paths", nargs="*", default=DEFAULT_PATHS)
    args = ap.parse_args()

    if args.apply_map:
        per_file: dict[str, dict[str, str]] = {}
        for ln in Path(args.apply_map).read_text(encoding="utf-8").splitlines():
            if not ln.strip() or ln.startswith("#"):
                continue
            path, rest = ln.split(":", 1)
            old, new = rest.split("=", 1)
            per_file.setdefault(path, {})[old.strip()] = new.strip()
        n = sum(apply_map(ROOT / p, m) for p, m in per_file.items())
        print(f"files renamed: {n}")
        return

    total_w = total_s = changed = 0
    lint_errs: list[str] = []
    unclassified: list[str] = []
    all_flags: list[str] = []
    all_changes: list[str] = []
    for f in iter_files(args.paths):
        rel = str(f.relative_to(ROOT)) if f.is_relative_to(ROOT) else str(f)
        if any(part in f"/{rel}" for part in SKIP_PATH_PARTS) and f.is_relative_to(ROOT):
            continue
        text = f.read_text(encoding="utf-8")
        if args.lint:
            lint_errs.extend(lint_file(text, rel))
            continue
        new, w, skips, flags, changes = process(text, rel, args.verbose, retag=args.retag)
        total_w += w
        total_s += len(skips)
        all_flags += flags
        all_changes += changes
        for line, lang, reason in skips:
            if reason not in ALLOWED_SKIPS:
                unclassified.append(f"{rel}:{line}: unclassified fence ({lang or 'no language'})")
            elif args.verbose and args.check:
                print(f"  skip {rel}:{line}: {reason}")
        if new != text:
            changed += 1
            if args.write or args.retag:
                f.write_text(new, encoding="utf-8")
            elif args.check:
                print(f"needs wrapping: {rel} ({w} blocks)")
    if args.lint:
        for e in lint_errs:
            print(e)
        print(f"example-tags-lint: {'FAIL' if lint_errs else 'OK'} ({len(lint_errs)} errors)")
        sys.exit(1 if lint_errs else 0)
    for u in unclassified:
        print(u)
    if args.retag:
        for c in all_changes:
            print(f"kind: {c}")
        for fl in all_flags:
            print(f"flag: {fl}")
    print(f"files changed: {changed}, blocks wrapped: {total_w}, fences left as-is: {total_s}, "
          f"unclassified: {len(unclassified)}")
    if args.check and (changed or unclassified):
        sys.exit(1)


if __name__ == "__main__":
    main()
