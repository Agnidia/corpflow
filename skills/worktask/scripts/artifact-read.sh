#!/usr/bin/env bash
# @description artifact-read.sh — the anchor-read every stage uses instead of a whole read
#   of a stage document or a plugin reference
#   (skills/context-compression/SKILL.md § Anchor-read). Prints only what is asked:
#     --handoff         the leading `---`…`---` frontmatter block (the `handoff:` YAML)
#     --section <a>     one H2–H4 section, from its heading to the next heading of the
#                       same or a higher level; repeat for more. <a> is the heading's
#                       GitHub slug (tags dropped, lowercase, only [a-z0-9_ -] kept, each
#                       space → `-`), its hyphen-squashed form, or an `<a id>` on the line,
#                       with or without a leading `#`: `#acceptance-criteria`,
#                       `test_mode--selection-breadth` and `closing-elicitation-sweep` resolve.
#                       With no exact match, a prefix of exactly one slug or id resolves to it.
#     --list            every H2–H4 heading as `<level> <slug> <lines>`, to pick sections.
#   With no selector it prints --handoff then --list: the cheap first look.
#   Headings inside ``` or ~~~ fences are not headings. Read-only.
#
# @arg <file>             The document to read (required, before or after the flags).
# @arg --handoff          Print the frontmatter block.
# @arg --section <anchor> Print one section (repeatable; printed in the order given).
# @arg --list             Print the heading list.
# @arg -h | --help        Print this header and exit 0.
# @arg --self-test        Run the built-in fixtures in a temp dir.
#
# @exitcode 0  Everything asked for was printed.
# @exitcode 1  A --section anchor matched no heading (the rest still printed; stderr
#              names the anchor and at most 10 near slugs or ids; --list prints all).
# @exitcode 2  Usage: no file, unknown flag, a flag missing its value, or file unreadable.
#
# Minimum shell: bash 3.2+ (macOS default); awk is POSIX (BSD and GNU).

set -u

usage() { sed -n '2,/^# Minimum shell/{s/^# \{0,1\}//;p;}' "$0"; }

# One awk pass per request. mode=list|handoff|section; want=<slug> for section.
scan() {
  awk -v mode="$1" -v want="${2:-}" '
    # GitHub slug: each space is a hyphen, so "a — b" is "a--b". squash() is the loose form.
    function slug(s) {
      s = tolower(s); gsub(/<[^>]*>/, "", s); gsub(/[^a-z0-9_ -]/, "", s); gsub(/^ +| +$/, "", s); gsub(/ /, "-", s)
      return s
    }
    function squash(s) { gsub(/-+/, "-", s); gsub(/^-|-$/, "", s); return s }
    function hit(line, s) {
      return s == want || squash(s) == squash(want) || index(line, "id=\"" want "\"") > 0
    }
    # Close every open heading at level >= l: its count is what --section would print.
    function close_from(l,   i) { for (i = 1; i <= n; i++) if (!len[i] && lv[i] >= l) len[i] = NR - st[i] }
    NR == 1 && /^---[ \t]*$/ { infm = 1; if (mode == "handoff") print; next }
    infm { if (mode == "handoff") print; if ($0 ~ /^---[ \t]*$/) infm = 0; next }
    /^[ \t]*(```|~~~)/ { fence = !fence }
    !fence && /^#{2,4}[ \t]/ {
      match($0, /^#+/); lvl = RLENGTH
      text = substr($0, lvl + 1); s = slug(text)
      if (mode == "list") { close_from(lvl); n++; sl[n] = s; lv[n] = lvl; st[n] = NR }
      if (mode == "section") {
        if (on && lvl <= onlvl) exit
        if (!on && hit($0, s)) { on = 1; onlvl = lvl; found = 1 }
      }
    }
    mode == "section" && on { print }
    END {
      if (mode == "list") {
        NR++; close_from(0)
        for (i = 1; i <= n; i++) printf "%s %s %d\n", lv[i], sl[i], len[i]
      }
      if (mode == "section" && !found) exit 1
    }' "$FILE"
}

# shellcheck disable=SC2016  # fixtures hold literal backticks, not expansions
self_test() {
  local t rc fail=0
  t=$(mktemp -d) || exit 2
  # shellcheck disable=SC2064  # expand now: $t is local and gone by EXIT time
  trap "rm -rf '$t'" EXIT
  printf '%s\n' '---' 'handoff:' '  verdict: ok' '---' '# Title' '## requirements' 'R1' \
    '### Sub Part' 'S1' '```' '## not a heading' '```' '## acceptance-criteria' 'AC1' \
    '## Closing Elicitation Sweep' 'C1' '#### `test_mode` — selection breadth' 'T1' \
    '## <a id="key-rules"></a> Key' 'K1' > "$t/doc.md"
  check() { # name expected-output expected-rc args...
    local name=$1 want=$2 wrc=$3 got; shift 3
    got=$("$0" "$@" 2>/dev/null); rc=$?
    if [ "$got" != "$want" ] || [ "$rc" -ne "$wrc" ]; then
      printf 'FAIL %s (rc=%s)\n--- got\n%s\n--- want\n%s\n' "$name" "$rc" "$got" "$want"; fail=1
    fi
  }
  check handoff "$(printf '%s\n' '---' 'handoff:' '  verdict: ok' '---')" 0 "$t/doc.md" --handoff
  check section-with-sub "$(printf '%s\n' '## requirements' 'R1' '### Sub Part' 'S1' '```' '## not a heading' '```')" \
    0 "$t/doc.md" --section requirements
  check hash-anchor "$(printf '%s\n' '## acceptance-criteria' 'AC1')" 0 "$t/doc.md" --section '#acceptance-criteria'
  check title-case "$(printf '%s\n' '## Closing Elicitation Sweep' 'C1' '#### `test_mode` — selection breadth' 'T1')" 0 "$t/doc.md" --section closing-elicitation-sweep
  check h3 "$(printf '%s\n' '### Sub Part' 'S1' '```' '## not a heading' '```')" 0 "$t/doc.md" --section sub-part
  check missing "" 1 "$t/doc.md" --section nope
  check prefix "$(printf '%s\n' '## acceptance-criteria' 'AC1')" 0 "$t/doc.md" --section acceptance
  check id-prefix "$(printf '%s\n' '## <a id="key-rules"></a> Key' 'K1')" 0 "$t/doc.md" --section key-r
  check ambiguous-prefix "" 1 "$t/doc.md" --section 'k'
  local err; err=$("$0" "$t/doc.md" --section zzz 2>&1 >/dev/null)
  case "$err" in *"anchors, --list prints all"*) ;; *) printf 'FAIL miss-message: %s\n' "$err"; fail=1 ;; esac
  check github-double-hyphen "$(printf '%s\n' '#### `test_mode` — selection breadth' 'T1')" 0 "$t/doc.md" --section 'test_mode--selection-breadth'
  check a-id "$(printf '%s\n' '## <a id="key-rules"></a> Key' 'K1')" 0 "$t/doc.md" --section key-rules
  check list "$(printf '%s\n' '2 requirements 7' '3 sub-part 5' '2 acceptance-criteria 2' '2 closing-elicitation-sweep 4' '4 test_mode--selection-breadth 2' '2 key 2')" \
    0 --list "$t/doc.md"
  check no-file "" 2 --section x
  check unreadable "" 2 "$t/none.md" --handoff
  [ "$fail" -eq 0 ] && echo "artifact-read self-test: OK"
  return "$fail"
}

FILE="" ; HANDOFF=0 ; LIST=0 ; SECTIONS=()
while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --self-test) self_test; exit $? ;;
    --handoff) HANDOFF=1 ;;
    --list) LIST=1 ;;
    --section)
      [ $# -ge 2 ] || { echo "artifact-read: --section needs an anchor" >&2; exit 2; }
      SECTIONS+=("$2"); shift ;;
    -*) echo "artifact-read: unknown flag $1" >&2; exit 2 ;;
    *) [ -z "$FILE" ] || { echo "artifact-read: one file only" >&2; exit 2; }; FILE=$1 ;;
  esac
  shift
done
[ -n "$FILE" ] || { echo "artifact-read: no file given (see --help)" >&2; exit 2; }
[ -r "$FILE" ] && [ -f "$FILE" ] || { echo "artifact-read: cannot read $FILE" >&2; exit 2; }

if [ "$HANDOFF" -eq 0 ] && [ "$LIST" -eq 0 ] && [ "${#SECTIONS[@]}" -eq 0 ]; then
  HANDOFF=1; LIST=1
fi

rc=0
[ "$HANDOFF" -eq 1 ] && scan handoff
[ "$LIST" -eq 1 ] && scan list
# anchors — every heading slug and every `<a id>` on a heading line, one a line.
anchors() {
  scan list | awk '{print $2}'
  awk '/^[ \t]*(```|~~~)/ { f = !f } !f && /^#{2,4}[ \t]/' "$FILE" | grep -o 'id="[^"]*"' | sed 's/^id="//; s/"$//'
}

for a in ${SECTIONS[@]+"${SECTIONS[@]}"}; do
  want=$(printf '%s' "${a#\#}" | tr '[:upper:]' '[:lower:]' | sed -e 's/[^a-z0-9_ -]//g' -e 's/^ *//;s/ *$//' -e 's/ /-/g')
  scan section "$want" && continue
  # A unique prefix stands in for a long slug: `requires_screenshots` for
  # `requires_screenshots--dv-screenshot-capture-gate-required`.
  pre=$(anchors | awk -v w="$want" 'w != "" && index($0, w) == 1' | sort -u)
  if [ -n "$pre" ] && [ "$(printf '%s\n' "$pre" | wc -l)" -eq 1 ] && scan section "$pre"; then
    continue
  fi
  all=$(anchors | sort -u)
  near=$(printf '%s\n' "$all" | awk -v w="$want" 'w != "" && index($0, w)' | head -10 | paste -sd, -)
  [ -n "$near" ] || near=$(printf '%s\n' "$all" | head -10 | paste -sd, -)
  echo "artifact-read: $FILE: no section '$a' (near: ${near:-none}; $(printf '%s\n' "$all" | grep -c .) anchors, --list prints all)" >&2
  rc=1
done
exit "$rc"
