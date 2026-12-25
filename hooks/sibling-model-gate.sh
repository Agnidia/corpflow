#!/usr/bin/env bash
# PreToolUse(Agent) → deny a sibling-plugin call whose `model` outranks the target's own
# frontmatter `model:` (corpflow worktask plugin).
#
# A nested call runs on the target's frontmatter tier unless it passes `model`
# (skills/agent-coordination/SKILL.md § Effort on nested delegation). A DV stage that pinned an
# apple-developer implementer (frontmatter sonnet) to its own `opus` doubled the cost of the
# implementation work and gained nothing the stage contract asked for.
#
# Scope: only with a resolved .context/state.json; only a `<plugin>:<agent>` subagent_type
# whose plugin is not corpflow; only an explicit `model`. Equal or lower tiers pass. The
# target's frontmatter is read from the root resolve-sibling-root.sh prints. An unresolvable
# root, a missing agent file, a frontmatter with no `model:`, an unknown model name or a
# missing jq passes (fail open). A decision-delegate call passes too: its model is the operator's
# `CORPFLOW.md § Models` choice, proven by an open audit row (delegate_open). A deny writes a `sibling_model_denied` row to audit.jsonl,
# with the caller's `session_model` when the payload carries `model` (CC 2.1.345+).
#
# Exit: always 0; a deny is the PreToolUse JSON decision on stdout.
set -u

# The hook lives at <root>/hooks/, so its own path names the plugin root.
PLUGIN_ROOT="$(cd "$(dirname "$0")/.." 2> /dev/null && pwd -P)"

# rank <model> — 1 haiku, 2 sonnet, 3 opus, 4 fable; empty for an unknown name.
rank() {
  case "$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]')" in
    *haiku*) printf 1 ;;
    *sonnet*) printf 2 ;;
    *opus*) printf 3 ;;
    *fable*) printf 4 ;;
    *) printf '' ;;
  esac
}

# frontmatter_model <agent file> — the `model:` value of the leading frontmatter, else empty.
frontmatter_model() {
  awk 'NR == 1 && $0 != "---" { exit }
       NR > 1 && $0 == "---" { exit }
       NR > 1 && /^model:[ \t]*/ { sub(/^model:[ \t]*/, ""); gsub(/["\047 \t\r]/, ""); print; exit }' "$1" 2> /dev/null
}

# resolve_root <plugin> — the sibling's install root, else fails.
resolve_root() {
  bash "$PLUGIN_ROOT/skills/cross-plugin-handoff/scripts/resolve-sibling-root.sh" "$1" 2> /dev/null
}

# delegate_open <ctx> <subagent_type> <model> — rc 0 when an `auto_decision_dispatched` row names
# this exact agent and model and no later `auto_decision_resolved` row closes its subject.
delegate_open() {
  local log="$1/logs/audit.jsonl"
  [ -f "$log" ] && [ ! -L "$log" ] || return 1
  jq -nRe --arg a "$2" --arg m "$3" '
    reduce (inputs | fromjson? | objects) as $r ([];
      if $r.action == "auto_decision_dispatched" then . + [$r]
      elif $r.action == "auto_decision_resolved" then map(select(.subject != $r.subject))
      else . end)
    | any(.[]; .metadata.agent? == $a and .metadata.model_requested? == $m)' "$log" > /dev/null 2>&1
}

# decide <payload> <ctx> — the hook body, split out so --self-test drives it directly.
decide() {
  local payload="$1" ctx="$2" fields tool st want session plugin agent root file have rw rh now
  fields=$(printf '%s' "$payload" | jq -r '[.tool_name // "", .tool_input.subagent_type // "",
      .tool_input.model // "", (.model // "" | tostring)] | map(gsub("[\u001f\n]"; " ")) | join("\u001f")' 2> /dev/null) || return 0
  IFS=$'\037' read -r tool st want session <<< "$fields"
  case "$tool" in Agent | Task) ;; *) return 0 ;; esac
  [ -n "$want" ] || return 0
  case "$st" in corpflow:* | *[!A-Za-z0-9_.:-]* | "") return 0 ;; *:*) ;; *) return 0 ;; esac
  plugin="${st%%:*}" agent="${st#*:}"
  [ -n "$plugin" ] && [ -n "$agent" ] || return 0
  case "$agent" in *:* | .* | *..*) return 0 ;; esac
  root=$(resolve_root "$plugin") || return 0
  [ -n "$root" ] || return 0
  file="$root/agents/$agent.md"
  [ -f "$file" ] && [ ! -L "$file" ] || return 0
  have=$(frontmatter_model "$file")
  rw=$(rank "$want") rh=$(rank "$have")
  [ -n "$rw" ] && [ -n "$rh" ] || return 0
  [ "$rw" -gt "$rh" ] || return 0
  ! delegate_open "$ctx" "$st" "$want" || return 0

  jq -nc --arg reason "sibling-model-gate: $st runs on its frontmatter model '$have'; omit \`model\` (you passed '$want'). Effort follows the caller, the model does not (skills/agent-coordination/SKILL.md § Effort on nested delegation)." \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  if [ -d "$ctx/logs" ] && [ ! -L "$ctx/logs/audit.jsonl" ]; then
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    jq -nc --arg ts "$now" --arg subject "$st" --arg want "$want" --arg have "$have" --arg session "$session" \
      '{ts: $ts, actor: "hook:sibling-model-gate", action: "sibling_model_denied", subject: $subject,
        result: "denied", metadata: ({model_requested: $want, frontmatter_model: $have}
          + (if $session == "" then {} else {session_model: $session} end))}' \
      >> "$ctx/logs/audit.jsonl" 2> /dev/null
  fi
  return 0
}

if [ "${1:-}" = --self-test ]; then
  command -v jq > /dev/null 2>&1 || { echo "sibling-model-gate: self-test SKIP (no jq)"; exit 0; }
  T=$(mktemp -d) && trap 'rm -rf "$T"' EXIT
  mkdir -p "$T/.context/logs" "$T/sib/agents"
  printf '{}' > "$T/.context/state.json"
  printf -- '---\nname: dev\nmodel: sonnet\n---\nbody\n' > "$T/sib/agents/dev.md"
  printf -- '---\nname: bare\n---\nbody\n' > "$T/sib/agents/bare.md"
  # The resolver is exercised by its own self-test; here a fixed root stands in for it.
  resolve_root() { [ "$1" = sib ] && printf '%s' "$T/sib"; }
  pass=0
  check() {
    local out
    out=$(decide "$3" "$T/.context")
    case "$2:$out" in
      deny:*'"deny"'* | allow:) pass=$((pass + 1)) ;;
      *) echo "sibling-model-gate: self-test FAIL ($1: wanted $2, got '${out}') ($pass passed)"; exit 1 ;;
    esac
  }
  A() { printf '{"tool_name":"Agent","tool_input":{"subagent_type":"%s"%s,"prompt":"x"}}' "$1" "${2:+,\"model\":\"$2\"}"; }
  check over-tier deny "$(A sib:dev opus)"
  check full-id-over-tier deny "$(A sib:dev claude-opus-5-5)"
  check omitted allow "$(A sib:dev)"
  check equal allow "$(A sib:dev sonnet)"
  check lower allow "$(A sib:dev haiku)"
  check corpflow allow "$(A corpflow:qa-engineer opus)"
  check no-frontmatter-model allow "$(A sib:bare opus)"
  check unknown-plugin allow "$(A other:dev opus)"
  check missing-agent allow "$(A sib:nope opus)"
  check traversal allow "$(A 'sib:../dev' opus)"
  check other-tool allow '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
  if ! grep -q '"action":"sibling_model_denied"' "$T/.context/logs/audit.jsonl"; then
    echo "sibling-model-gate: self-test FAIL (no sibling_model_denied audit row) ($pass passed)"; exit 1
  fi
  pass=$((pass + 1))
  check session-model-carried deny \
    '{"tool_name":"Agent","model":"claude-opus-5-6","tool_input":{"subagent_type":"sib:dev","model":"opus","prompt":"x"}}'
  if ! tail -n 1 "$T/.context/logs/audit.jsonl" | jq -e '.metadata.session_model == "claude-opus-5-6"' > /dev/null; then
    echo "sibling-model-gate: self-test FAIL (deny row lacks session_model) ($pass passed)"; exit 1
  fi
  if grep -q '"session_model"' <(head -n 1 "$T/.context/logs/audit.jsonl"); then
    echo "sibling-model-gate: self-test FAIL (session_model set without a payload model) ($pass passed)"; exit 1
  fi
  pass=$((pass + 1))
  echo "sibling-model-gate: self-test OK ($pass checks)"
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
