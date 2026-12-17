#!/usr/bin/env bash
# @description task-quote.sh — copy a task's exact-output contract into the plan by script, and
#   check that the plan still holds it byte for byte. An LLM that retypes a contract drops the
#   bytes the contract exists for (a trailing space, a tab); a copied line range cannot.
#
#   Splice: the lines of <task-file> from the line containing --from through the first line at
#   or after it containing --to go, unchanged, into a fenced block under
#   `## exact-output-contract` in <plan>. An existing section is replaced; otherwise the section
#   goes after `## acceptance-criteria`, else at the end. The plan is rewritten atomically.
#   Check: the fenced block under `## exact-output-contract` must be a contiguous, byte-identical
#   run of lines in <task-file>. Any other fenced block of 2+ lines that matches task lines only
#   once trailing whitespace is ignored fails as retyped. So does a multi-line printf literal
#   outside the section with a line shaped like a contract line (letters and digits ignored):
#   a criterion that re-types an example keeps the example's bytes and loses the rule that
#   overrides them. A plan with neither prints `skip:`,
#   plus a stderr `warn:` when the task reads like an exact-output contract.
#
# Usage:
#   task-quote.sh <task-file> --from '<text>' --to '<text>' --into <plan>
#   task-quote.sh --check <plan> <task-file>
#   task-quote.sh --self-test | -h | --help
#
# @arg --from <text>  Fixed text that exactly one line of <task-file> contains: the first line.
# @arg --to <text>    Fixed text of the last line: the first line at or after --from with it.
# @arg --into <plan>  The plan to splice into.
# @arg --check        Check mode: <plan> then <task-file>.
#
# stdout: `quoted: <task-file> lines A-B -> <plan>`, `ok: …`, or `skip: …`.
# stderr on exit 1: the anchor problem, or the first differing line with spaces as `·` and tabs
#   as `→`, so a lost trailing space is visible.
#
# @exitcode 0  Spliced, or the check passed or skipped.
# @exitcode 1  An anchor is missing or not unique, or the quoted block differs from the task.
# @exitcode 2  Usage: a missing or unknown argument, or an unreadable file.
#
# Minimum shell: bash 3.2+ (macOS default); awk is POSIX (BSD and GNU).

set -u

SECTION='exact-output-contract'

usage() { sed -n '2,/^# Minimum shell/{s/^# \{0,1\}//;p;}' "$0"; }
die() { printf >&2 'task-quote: %s\n' "$2"; exit "$1"; }

# Prints "<start> <end>" for the anchors, or fails with the reason on stderr.
locate() {
  awk -v from="$2" -v to="$3" '
    index($0, from) { n++; if (n == 1) s = NR }
    s && !e && NR >= s && index($0, to) { e = NR }
    END {
      if (n == 0) { print "--from matches no line: " from > "/dev/stderr"; exit 1 }
      if (n > 1) { print "--from matches " n " lines; use more of the line: " from > "/dev/stderr"; exit 1 }
      if (!e) { print "--to matches no line at or after line " s ": " to > "/dev/stderr"; exit 1 }
      print s, e
    }' "$1"
}

# The body of the first fence under `## exact-output-contract`, one line per line.
contract_body() {
  awk -v want="## $SECTION" '
    !insec && $0 == want { insec = 1; next }
    insec && !infence && /^## / { exit }
    insec && !infence && /^```/ { match($0, /^`+/); fl = RLENGTH; infence = 1; next }
    insec && infence {
      if ($0 ~ /^`+[ \t]*$/) { match($0, /^`+/); if (RLENGTH == fl) exit }
      print
    }' "$1"
}

has_section() { grep -qx "## $SECTION" "$1"; }

splice() {
  local task=$1 from=$2 to=$3 plan=$4 range s e fence tmp
  range=$(locate "$task" "$from" "$to") || exit 1
  s=${range% *}
  e=${range#* }
  # A fence one backtick longer than any run inside the quote, never shorter than four.
  fence=$(sed -n "${s},${e}p" "$task" | awk '
    { while (match($0, /`+/)) { if (RLENGTH > m) m = RLENGTH; $0 = substr($0, RSTART + RLENGTH) } }
    END { n = (m >= 3 ? m + 1 : 4); for (i = 0; i < n; i++) printf "`" }')
  tmp="$plan.tq.$$.tmp"
  (set -C && : > "$tmp") 2> /dev/null || die 1 "cannot create $tmp"
  # shellcheck disable=SC2064 # expand now: the trap must name this temp file
  trap "rm -f -- '$tmp'" EXIT
  {
    awk -v want="## $SECTION" -v task="$task" -v s="$s" -v e="$e" -v fence="$fence" '
      function emit(   line, i) {
        print "## exact-output-contract"
        print ""
        print "Quoted byte for byte from the task (lines " s "-" e ") by `task-quote.sh`. Do not edit;"
        print "acceptance criteria refer here instead of repeating these bytes."
        print ""
        print fence "text"
        i = 0
        while ((getline line < task) > 0) { i++; if (i >= s && i <= e) print line; if (i > e) break }
        close(task)
        print fence
        print ""
        done = 1
        after = 0
      }
      /^```|^~~~/ { infence = !infence }
      !infence && $0 == want { skip = 1; emit(); next }
      skip && !infence && /^## / { skip = 0 }
      skip { next }
      !infence && after && /^## / { emit(); after = 0 }
      !infence && $0 == "## acceptance-criteria" && !done { after = 1 }
      { print }
      END { if (!done) { print ""; emit() } }' "$plan"
  } > "$tmp" || die 1 "cannot write $tmp"
  mv -f -- "$tmp" "$plan" || die 1 "cannot replace $plan"
  trap - EXIT
  printf 'quoted: %s lines %s-%s -> %s\n' "$task" "$s" "$e" "$plan"
}

# Any fenced block of 2+ lines that matches a run of task lines once trailing whitespace is
# ignored, but not byte for byte, is a retyped contract: print the first difference, return 1.
retyped() {
  awk -v planf="$1" '
    function vis(s) { gsub(/ /, "·", s); gsub(/\t/, "→", s); return s }
    function rtrim(s) { sub(/[ \t]+$/, "", s); return s }
    function judge(   i, j, k) {
      if (nb < 2) return
      for (i = 1; i + nb - 1 <= nt; i++) {
        for (j = 1; j <= nb && rtrim(t[i + j - 1]) == rtrim(b[j]); j++) ;
        if (j <= nb) continue
        for (k = 1; k <= nb && t[i + k - 1] == b[k]; k++) ;
        if (k > nb) return
        printf "plan line %d retypes task line %d with different bytes:\n", start + k, i + k - 1 > "/dev/stderr"
        print "  task: [" vis(t[i + k - 1]) "]" > "/dev/stderr"
        print "  plan: [" vis(b[k]) "]" > "/dev/stderr"
        bad = 1
        return
      }
    }
    { t[++nt] = $0 }
    END {
      while ((getline l < planf) > 0) {
        pn++
        if (!inf && l ~ /^(```|~~~)/) { inf = 1; nb = 0; start = pn; match(l, /^(`+|~+)/); fl = substr(l, 1, RLENGTH); continue }
        if (inf && index(l, fl) == 1 && l ~ /^(`+|~+)[ \t]*$/) { inf = 0; judge(); continue }
        if (inf) b[++nb] = l
      }
      exit bad
    }' "$2"
}

# A multi-line printf literal outside the section whose line has a contract line's shape (each
# letter and digit read as `a`, trailing blanks dropped) re-types the contract: return 1.
inline_retyped() {
  awk -v want="## $SECTION" -v bodyf="$2" '
    function shape(x) { sub(/[ \t]+$/, "", x); gsub(/[A-Za-z0-9]/, "a", x); return x }
    BEGIN { while ((getline l < bodyf) > 0) if (l ~ /[^A-Za-z0-9 \t]/ && length(l) >= 5) c[shape(l)] = l }
    $0 == want { insec = 1; next }
    insec && /^## / { insec = 0 }
    insec { next }
    {
      rest = $0
      while (match(rest, /printf +(\047[^\047]*\047|"[^"]*")/)) {
        lit = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
        sub(/^printf +./, "", lit); lit = substr(lit, 1, length(lit) - 1)
        n = split(lit, piece, /\\n/)
        if (n < 3) continue
        for (i = 1; i <= n; i++) if ((shape(piece[i]) in c) && length(piece[i]) >= 5) {
          printf "plan line %d re-types the contract line [%s] in a printf.\n", NR, c[shape(piece[i])] > "/dev/stderr"
          print "  Cite #exact-output-contract and name the rule that applies; DV builds the expected bytes." > "/dev/stderr"
          exit 1
        }
      }
    }' "$1"
}

check() {
  local plan=$1 task=$2 body
  retyped "$plan" "$task" || return 1
  if ! has_section "$plan"; then
    # An omitted rule leaves nothing to diff, so a contract-shaped task without the section warns.
    if grep -qiE 'byte[- ]for[- ]byte|verbatim|exact(ly)?[- ]output|implement exactly|graded' "$task"; then
      printf >&2 'warn: the task reads like an exact-output contract; quote it with task-quote.sh\n'
    fi
    printf 'skip: %s has no ## %s and retypes no task block\n' "$plan" "$SECTION"
    return 0
  fi
  body=$(mktemp "${TMPDIR:-/tmp}/task-quote.XXXXXX") || die 1 "cannot create a temp file"
  contract_body "$plan" > "$body"
  inline_retyped "$plan" "$body" || { rm -f -- "$body"; return 1; }
  awk -v bodyf="$body" '
    function vis(s) { gsub(/ /, "·", s); gsub(/\t/, "→", s); return s }
    function rtrim(s) { sub(/[ \t]+$/, "", s); return s }
    BEGIN { while ((getline l < bodyf) > 0) b[++nb] = l }
    { t[NR] = $0 }
    END {
      if (nb == 0) { print "the ## exact-output-contract block is empty" > "/dev/stderr"; exit 1 }
      for (i = 1; i + nb - 1 <= NR; i++) {
        for (j = 1; j <= nb && t[i + j - 1] == b[j]; j++) ;
        if (j > nb) { print "ok: lines " i "-" (i + nb - 1) " of the task match byte for byte"; exit 0 }
      }
      # No exact run: align on the first line, loosely, and show the first difference.
      for (i = 1; i <= NR; i++) if (rtrim(t[i]) == rtrim(b[1])) break
      if (i > NR) { print "block line 1 is not in the task: [" vis(b[1]) "]" > "/dev/stderr"; exit 1 }
      for (j = 1; j <= nb; j++) if (t[i + j - 1] != b[j]) break
      print "block line " j " differs from task line " (i + j - 1) ":" > "/dev/stderr"
      print "  task:  [" vis(t[i + j - 1]) "]" > "/dev/stderr"
      print "  block: [" vis(b[j]) "]" > "/dev/stderr"
      exit 1
    }' "$task"
  local rc=$?
  rm -f -- "$body"
  return $rc
}

# shellcheck disable=SC2329,SC2016 # helpers run through t(); fixtures hold literal backticks
self_test() {
  local d pass=0 fail=0 me=$0
  d=$(mktemp -d "${TMPDIR:-/tmp}/task-quote-st.XXXXXX") || return 1
  # shellcheck disable=SC2064 # expand now: remove this run's directory
  trap "rm -rf -- '$d'" RETURN
  t() {
    local name=$1
    shift
    if "$@" > /dev/null 2>&1; then pass=$((pass + 1)); else fail=$((fail + 1)); printf 'FAIL %s\n' "$name"; fi
  }
  not() { ! "$@"; }
  q() { bash "$me" "$@"; }
  before_summary() { awk '/^## exact-output-contract/{a=NR} /^## summary/{b=NR} END{exit !(a && b && a < b)}' "$1"; }
  one_section() { [ "$(grep -cx '## exact-output-contract' "$1")" = 1 ]; }
  shows_lost_space() { q --check "$1" "$2" 2>&1 | grep -q 'task: *\[·0·|·1·\]'; }
  skips() { q --check "$1" "$2" | grep -q '^skip:'; }

  printf 'TASK: build it\nCONTRACT:\n 0 | 1 \n---+---\n- rows keep one trailing space, as shown\nend\n' > "$d/task.md"
  printf '# Plan\n\n## acceptance-criteria\n\n- AC-1\n\n## summary\n\ndone\n' > "$d/plan.md"
  t "splice exits 0" q "$d/task.md" --from CONTRACT: --to 'as shown' --into "$d/plan.md"
  t "section sits before summary" before_summary "$d/plan.md"
  t "trailing space survives" grep -qx ' 0 | 1 ' "$d/plan.md"
  t "check passes on the splice" q --check "$d/plan.md" "$d/task.md"
  t "re-splice exits 0" q "$d/task.md" --from CONTRACT: --to 'as shown' --into "$d/plan.md"
  t "re-splice keeps one section" one_section "$d/plan.md"
  sed 's/^ 0 | 1 $/ 0 | 1/' "$d/plan.md" > "$d/bad.md"
  t "check exits 1 on a dropped trailing space" not q --check "$d/bad.md" "$d/task.md"
  t "the difference shows the lost space" shows_lost_space "$d/bad.md" "$d/task.md"
  cp "$d/plan.md" "$d/inline.md"
  cat >> "$d/inline.md" << 'EOF'
- AC-9 Verify: `diff <("$B") <(printf ' X | O \n---+---\nend\n')`
EOF
  t "a printf re-typing contract rows fails" not q --check "$d/inline.md" "$d/task.md"
  cp "$d/plan.md" "$d/oneline.md"
  cat >> "$d/oneline.md" << 'EOF'
- AC-9 Verify: `printf 'ok\n'`
EOF
  t "an unrelated printf passes" q --check "$d/oneline.md" "$d/task.md"
  t "missing anchor exits 1" not q "$d/task.md" --from NOPE --to end --into "$d/plan.md"
  t "ambiguous --from exits 1" not q "$d/task.md" --from ' ' --to end --into "$d/plan.md"
  printf '# P\n\n```\n 0 | 1\n---+---\n```\n' > "$d/retyped.md"
  t "a retyped block without the section fails" not q --check "$d/retyped.md" "$d/task.md"
  printf '# P\n\n```\n 0 | 1 \n---+---\n```\n' > "$d/copied.md"
  t "a byte-exact block without the section passes" q --check "$d/copied.md" "$d/task.md"
  printf '# P\n' > "$d/none.md"
  t "no section skips" skips "$d/none.md" "$d/task.md"
  printf 'x ```` y\n' > "$d/tick.md"
  printf '# P\n' > "$d/tp.md"
  t "splice with inner backticks" q "$d/tick.md" --from x --to y --into "$d/tp.md"
  t "fence outgrows inner backticks" grep -qx '`````text' "$d/tp.md"
  t "check passes with inner backticks" q --check "$d/tp.md" "$d/tick.md"
  printf 'task-quote self-test: %s passed, %s failed\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

main() {
  local task="" from="" to="" plan="" have_from="" have_to=""
  case ${1:-} in
    -h | --help) usage; exit 0 ;;
    --self-test) self_test; exit $? ;;
    --check)
      [ $# -eq 3 ] || die 2 "--check takes <plan> <task-file> (see --help)"
      [ -r "$2" ] || die 2 "cannot read $2"
      [ -r "$3" ] || die 2 "cannot read $3"
      check "$2" "$3"
      exit $?
      ;;
    '' | -*) die 2 "first argument is the task file (see --help)" ;;
  esac
  task=$1
  shift
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die 2 "missing value for $1"
    case $1 in
      --from) from=$2; have_from=1 ;;
      --to) to=$2; have_to=1 ;;
      --into) plan=$2 ;;
      *) die 2 "unknown argument: $1" ;;
    esac
    shift 2
  done
  [ -n "$have_from" ] && [ -n "$from" ] || die 2 "--from is required and non-empty"
  [ -n "$have_to" ] && [ -n "$to" ] || die 2 "--to is required and non-empty"
  [ -n "$plan" ] || die 2 "--into is required"
  [ -r "$task" ] || die 2 "cannot read $task"
  [ -f "$plan" ] && [ -w "$plan" ] || die 2 "cannot write $plan"
  splice "$task" "$from" "$to" "$plan"
}

main "$@"
