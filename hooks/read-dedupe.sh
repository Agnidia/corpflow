#!/usr/bin/env bash
# PreToolUse(Read|Bash) → deny re-reading an unchanged file, a whole-file print of a stage
# document or the ledger, and a screenshot read by a stage that does not judge screenshots
# (corpflow worktask plugin).
#
# Every new token a stage reads is a cache write, the dearest input class, so a second copy
# of an unchanged stage document or plugin reference costs as much as the first and adds
# nothing. The hook keeps one ledger per agent (session_id + agent_id, so a subagent's first
# read is never someone else's repeat) and denies a read of the same file and the same range
# when the file's sha256 is unchanged. A changed file, another range, grep and
# `artifact-read.sh --section` pass.
#
# Scope: only with a resolved .context/state.json; only `.md` files under .context/ or under
# the plugin root. Project source is out of scope: DV changes it between reads.
# Bash: one simple `cat`, `head`, `tail` or `sed -n` on a literal path. Any other command,
# a missing jq or an unreadable payload passes (fail open).
#
# Ledger: <ctx>/logs/.read-ledger/<key>.tsv, rows `path<TAB>range<TAB>sha256<TAB>ts`.
# precompact-checkpoint.sh deletes the compacting agent's ledger: its earlier copies left the
# context with the compaction. A deny writes a `read_repeat_denied` row to audit.jsonl.
#
# Whole reads (skills/worktask/references/contracts/stage-inputs.md#required-inputs-handoff-protocol):
# a `cat` of `.context/<name>.md` (task-*.md, and complete-summary-*.md which ST reads whole by
# contract, excepted) or `.context/state.json` that is not piped
# onward is denied in any segment of a compound command (`cd x; cat a b; jq …`). Such output
# passes 30 KB, the CLI saves it under tool-results/, and the agent then Reads that file whole:
# one ledger print once cost 40-52 KB per stage. A Read under tool-results/ whose text holds a
# stage handoff block or the ledger is denied as the same read. Rows: `whole_read_denied`.
#
# Screenshots: TL, SR, DC, FN and ST cite the manifest and QA's verdicts; a Read of
# `.context/images/**.png` during those stages is denied. DV, DR and QA pass.
#
# Exit: always 0; a deny is the PreToolUse JSON decision on stdout.
set -u

# The hook lives at <root>/hooks/, so its own path names the plugin root.
PLUGIN_ROOT="$(cd "$(dirname "$0")/.." 2> /dev/null && pwd -P)"

# canon <path> <cwd> — absolute physical path of an existing regular file, else fails.
canon() {
  local p="$1" d
  case "$p" in /*) ;; *) p="$2/$p" ;; esac
  [ -f "$p" ] || return 1
  d=$(cd "$(dirname "$p")" 2> /dev/null && pwd -P) || return 1
  printf '%s/%s' "$d" "$(basename "$p")"
}

# bash_target <command> — prints `<path>\t<range>` for the simple read forms, else fails.
# Shell metacharacters fail it: anything compound is not parsed, only allowed.
bash_target() {
  local cmd="$1" num='^[0-9]+$' w
  case "$cmd" in *[\|\;\&\<\>\$\`\(\)\{\}\*\?\[]* | *$'\n'*) return 1 ;; esac
  cmd=$(printf '%s' "$cmd" | tr -d "'\"")
  IFS=' ' read -r -a w <<< "$cmd"
  case "${w[0]:-}:${#w[@]}" in
    cat:2) printf '%s\twhole' "${w[1]}" ;;
    head:3 | tail:3)
      [[ "${w[1]}" =~ ^-[0-9]+$ ]] || return 1
      if [ "${w[0]}" = head ]; then printf '%s\tlines:1-%s' "${w[2]}" "${w[1]#-}"; else printf '%s\ttail:%s' "${w[2]}" "${w[1]#-}"; fi ;;
    head:4 | tail:4)
      [ "${w[1]}" = -n ] && [[ "${w[2]}" =~ $num ]] || return 1
      if [ "${w[0]}" = head ]; then printf '%s\tlines:1-%s' "${w[3]}" "${w[2]}"; else printf '%s\ttail:%s' "${w[3]}" "${w[2]}"; fi ;;
    sed:4)
      [ "${w[1]}" = -n ] || return 1
      if [[ "${w[2]}" =~ ^([0-9]+),([0-9]+)p$ ]]; then
        printf '%s\tlines:%s-%s' "${w[3]}" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
      elif [[ "${w[2]}" =~ ^([0-9]+)p$ ]]; then
        printf '%s\tlines:%s-%s' "${w[3]}" "${BASH_REMATCH[1]}" "${BASH_REMATCH[1]}"
      else return 1; fi ;;
    *) return 1 ;;
  esac
}

# whole_target <command> — prints the first `cat` argument that names a stage document or the
# ledger in a segment that is not piped onward and not a redirect; else fails. Text-only, so a
# `$W/.context/x.md` argument is caught without expanding the variable.
whole_target() {
  printf '%s\n' "$1" | awk '
    { gsub(/&&|\|\||;/, "\n"); n = split($0, seg, "\n")
      for (i = 1; i <= n; i++) {
        s = seg[i]
        if (s ~ /\|/ || s ~ /[<>]/) continue
        sub(/^[ \t({]+/, "", s)
        m = split(s, w, /[ \t]+/)
        if (w[1] != "cat") continue
        for (j = 2; j <= m; j++) {
          a = w[j]; gsub(/["\047)}]/, "", a)
          if (a ~ /^-/) continue
          if (a ~ /(^|\/)\.context\/(task|complete-summary)-[^\/]*\.md$/) continue
          if (a ~ /(^|\/)\.context\/[^\/]*\.md$/ || a ~ /(^|\/)\.context\/state\.json$/) { print a; found = 1; exit }
        }
      } }
    END { exit !found }'
}

# active_stage <ctx> — the single in-progress stage code, else empty.
active_stage() {
  jq -r '[(.tasks // {}) | to_entries[] | select(.value.status == "in_progress") | .key | sub("[0-9]+$"; "")]
    | unique | if length == 1 then .[0] else "" end' "$1/state.json" 2> /dev/null
}

# deny_whole <ctx> <kind> <subject> <reason> — the deny decision plus a `whole_read_denied` row.
deny_whole() {
  jq -nc --arg reason "$4" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  if [ -d "$1/logs" ] && [ ! -L "$1/logs/audit.jsonl" ]; then
    jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg subject "$3" --arg kind "$2" \
      '{ts: $ts, actor: "hook:read-dedupe", action: "whole_read_denied", subject: $subject, result: "denied",
        metadata: {kind: $kind}}' >> "$1/logs/audit.jsonl" 2> /dev/null
  fi
}

# decide <payload> <ctx> — the hook body, split out so --self-test drives it directly.
decide() {
  local payload="$1" ctx="$2" fields tool sid aid cwd fpath off lim cmd target path range
  local abs rel sha key ledger now prior lctx
  fields=$(printf '%s' "$payload" | jq -r '[.tool_name // "", .session_id // "nosession",
      .agent_id // "main", .cwd // "", .tool_input.file_path // "",
      (.tool_input.offset // "" | tostring), (.tool_input.limit // "" | tostring),
      .tool_input.command // ""] | map(gsub("[\u001f\n]"; " ")) | join("\u001f")' 2> /dev/null) || return 0
  # US, not TAB: a whitespace IFS merges the empty fields a Bash payload has.
  IFS=$'\037' read -r tool sid aid cwd fpath off lim cmd <<< "$fields"
  [ -n "$cwd" ] || cwd="$PWD"
  case "$tool" in
    Read)
      case "$fpath" in
        */tool-results/*)
          if [ -f "$fpath" ] && head -c 65536 "$fpath" 2> /dev/null | grep -qE '^(handoff:|[[:space:]]*"worktask_id":)'; then
            deny_whole "$ctx" persisted_output "$fpath" "read-dedupe: this saved output holds a whole stage document or the ledger. Do not read it whole: \`artifact-read.sh <file> --section <anchor>\` for one part, \`jq '<path>' .context/state.json\` for ledger facts."
          fi
          return 0 ;;
        *.png)
          case "$fpath" in */.context/images/* | .context/images/*) ;; *) return 0 ;; esac
          case "$(active_stage "$ctx")" in
            TL | SR | DC | FN | ST)
              deny_whole "$ctx" image "$fpath" "read-dedupe: this stage does not judge screenshots. Cite the manifest (\`screenshots-<TASK_ID>.md\`) and QA's \`testing-N.md § Visual Evidence\` verdicts instead." ;;
          esac
          return 0 ;;
      esac
      path="$fpath"
      if [ -z "$off" ] && [ -z "$lim" ]; then range=whole
      elif [ -n "$lim" ]; then range="lines:${off:-1}-$((${off:-1} + lim - 1))"
      else range="lines:${off}-"; fi ;;
    Bash)
      if target=$(whole_target "$cmd"); then
        case "$target" in
          *state.json) deny_whole "$ctx" ledger "$target" "read-dedupe: do not print the ledger whole. Query the fact you need: \`jq '<path>' .context/state.json\` (one task: \`jq '.tasks.<ID>'\`)." ;;
          *) deny_whole "$ctx" stage_doc "$target" "read-dedupe: do not print a stage document whole. Read its handoff, then one part: \`bash <plugin root>/skills/worktask/scripts/artifact-read.sh $target --section <anchor>\`. A pipe (\`| head\`, \`| grep\`) also passes." ;;
        esac
        return 0
      fi
      target=$(bash_target "$cmd") || return 0
      path="${target%%$'\t'*}" range="${target#*$'\t'}" ;;
    *) return 0 ;;
  esac
  abs=$(canon "$path" "$cwd") || return 0
  case "$abs" in *.md) ;; *) return 0 ;; esac
  lctx=$(cd "$ctx" 2> /dev/null && pwd -P) || return 0
  case "$abs" in
    "$lctx"/*) rel=".context/${abs#"$lctx"/}" ;;
    "$PLUGIN_ROOT"/*) rel="${abs#"$PLUGIN_ROOT"/}" ;;
    *) return 0 ;;
  esac
  sha=$(shasum -a 256 "$abs" 2> /dev/null | cut -d' ' -f1) || return 0
  [ -n "$sha" ] || return 0

  key=$(printf '%s.%s' "$sid" "$aid" | tr -c 'A-Za-z0-9_.-' '_')
  ledger="$ctx/logs/.read-ledger/$key.tsv"
  mkdir -p "$ctx/logs/.read-ledger" 2> /dev/null || return 0
  [ ! -L "$ctx/logs/.read-ledger" ] && [ ! -L "$ledger" ] || return 0
  now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  prior=""
  [ -f "$ledger" ] && prior=$(awk -F'\t' -v p="$abs" -v r="$range" '$1 == p && $2 == r { print $3 "\t" $4 }' "$ledger" | tail -1)

  if [ -n "$prior" ] && [ "${prior%%$'\t'*}" = "$sha" ]; then
    jq -nc --arg reason "read-dedupe: $rel ($range) was already read at ${prior#*$'\t'} in this session and has not changed. Use that copy, or \`artifact-read.sh <file> --section <anchor>\` for one part." \
      '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
    if [ ! -L "$ctx/logs/audit.jsonl" ]; then
      jq -nc --arg ts "$now" --arg subject "$rel" --arg range "$range" --arg first "${prior#*$'\t'}" \
        --arg agent "$aid" --arg key "$sid:$aid:$rel:$range:$now" \
        '{ts: $ts, actor: "hook:read-dedupe", action: "read_repeat_denied", subject: $subject, result: "denied",
          metadata: {range: $range, first_read_ts: $first, agent_id: $agent, dedupe_key: $key}}' \
        >> "$ctx/logs/audit.jsonl" 2> /dev/null
    fi
    return 0
  fi
  # First read, or the file changed: (re)record it, dropping the stale row for this range.
  if [ -n "$prior" ]; then
    awk -F'\t' -v p="$abs" -v r="$range" '!($1 == p && $2 == r)' "$ledger" > "$ledger.tmp" 2> /dev/null \
      && mv "$ledger.tmp" "$ledger"
  fi
  printf '%s\t%s\t%s\t%s\n' "$abs" "$range" "$sha" "$now" >> "$ledger"
  return 0
}

if [ "${1:-}" = --self-test ]; then
  command -v jq > /dev/null 2>&1 || { echo "read-dedupe: self-test SKIP (no jq)"; exit 0; }
  T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
  mkdir -p "$T/.context/logs" && printf '{}' > "$T/.context/state.json"
  printf '# Plan\n\n## A\n\nx\n' > "$T/.context/planning-0.md"
  printf 'code\n' > "$T/main.swift"
  pass=0
  # check <name> <expect deny|allow> <payload>
  check() {
    local out
    out=$(decide "$3" "$T/.context")
    case "$2:$out" in
      deny:*'"deny"'* | allow:) pass=$((pass + 1)) ;;
      *) echo "read-dedupe: self-test FAIL ($1: wanted $2, got '${out}') ($pass passed)"; exit 1 ;;
    esac
  }
  R() { printf '{"tool_name":"Read","session_id":"s1","agent_id":"%s","cwd":"%s","tool_input":{"file_path":"%s"%s}}' "$1" "$T" "$2" "${3:-}"; }
  B() { printf '{"tool_name":"Bash","session_id":"s1","cwd":"%s","tool_input":{"command":"%s"}}' "$T" "$1"; }
  check first-read allow "$(R a1 .context/planning-0.md)"
  check repeat-read deny "$(R a1 "$T/.context/planning-0.md")"
  check other-agent allow "$(R a2 .context/planning-0.md)"
  check other-range allow "$(R a1 .context/planning-0.md ',"offset":3,"limit":2')"
  check same-range deny "$(R a1 .context/planning-0.md ',"offset":3,"limit":2')"
  check sed-same-range allow "$(B "sed -n '3,4p' .context/planning-0.md")"
  check sed-repeat deny "$(B "sed -n 3,4p .context/planning-0.md")"
  check cat-whole deny "$(B "cat .context/planning-0.md")"
  check compound-cat deny "$(B "cd /x; ls .context; cat .context/state.json .context/planning-0.md && git log")"
  # shellcheck disable=SC2016 # the variable must reach the hook unexpanded
  check var-path-cat deny "$(B 'cat $W/.context/development-0.md')"
  check glob-cat deny "$(B "cat .context/testing-*.md")"
  check summary-cat allow "$(B "cat .context/complete-summary-*.md")"
  check task-cat allow "$(B "cat .context/task-0.md")"
  check redirect-cat allow "$(B "cat > .context/notes.md")"
  check manifest-cat allow "$(B "cat .context/images/run/screenshots-DV0.md")"
  printf -- '---\nhandoff:\n  stage: PL\n' > "$T/persist-doc.txt"; mkdir -p "$T/tool-results"; mv "$T/persist-doc.txt" "$T/tool-results/a.txt"
  printf 'Compiling\nBuild complete\n' > "$T/tool-results/b.txt"
  check persisted-doc deny "$(R a1 "$T/tool-results/a.txt")"
  check persisted-log allow "$(R a1 "$T/tool-results/b.txt")"
  mkdir -p "$T/.context/images/r" && printf 'x' > "$T/.context/images/r/a.png"
  printf '{"tasks":{"FN0":{"status":"in_progress"}}}' > "$T/.context/state.json"
  check png-fn deny "$(R a1 "$T/.context/images/r/a.png")"
  printf '{"tasks":{"QA0":{"status":"in_progress"}}}' > "$T/.context/state.json"
  check png-qa allow "$(R a1 "$T/.context/images/r/a.png")"
  printf '{}' > "$T/.context/state.json"
  check compound-cmd allow "$(B "cat .context/planning-0.md | head -3")"
  check source-file allow "$(R a1 main.swift)"
  check source-repeat allow "$(R a1 main.swift)"
  printf '\n## B\n' >> "$T/.context/planning-0.md"
  check changed-file allow "$(R a1 .context/planning-0.md)"
  check changed-repeat deny "$(R a1 .context/planning-0.md)"
  if ! grep -q '"action":"whole_read_denied"' "$T/.context/logs/audit.jsonl"; then
    echo "read-dedupe: self-test FAIL (no whole_read_denied audit row) ($pass passed)"; exit 1
  fi
  if ! grep -q '"action":"read_repeat_denied"' "$T/.context/logs/audit.jsonl"; then
    echo "read-dedupe: self-test FAIL (no read_repeat_denied audit row) ($pass passed)"; exit 1
  fi
  pass=$((pass + 1))
  echo "read-dedupe: self-test OK ($pass checks)"
  exit 0
fi

command -v jq > /dev/null 2>&1 || exit 0

_LIB="$(dirname "$0")/model-switch-lib.sh"
# shellcheck source=hooks/model-switch-lib.sh disable=SC1091  # sourced from a runtime path; lint runs without -x
[ -f "$_LIB" ] && . "$_LIB"
if command -v corpflow_context_root > /dev/null 2>&1; then
  CTX=$(corpflow_context_root)
else
  CTX=""
  if [ -n "${WORKSPACE_ROOT:-}" ] && [ -f "${WORKSPACE_ROOT}/.context/state.json" ]; then
    CTX="${WORKSPACE_ROOT}/.context"
  elif [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -f "${CLAUDE_PROJECT_DIR}/.context/state.json" ]; then
    CTX="${CLAUDE_PROJECT_DIR}/.context"
  fi
fi
[ -n "$CTX" ] && [ -f "$CTX/state.json" ] || exit 0

decide "$(cat)" "$CTX"
exit 0
