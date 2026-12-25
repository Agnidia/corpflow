#!/usr/bin/env bash
# PreToolUse(Agent) → run every agent on the model and effort the approved plan selected for it
# (corpflow worktask plugin). A call that carries another pair is corrected, never refused: a
# refused specialist call made DV do the specialist's work itself on its own, costlier model.
#
# Scope: only with a resolved .context/state.json. First match wins:
#   1. an open decision-delegate dispatch (delegate_open)  → unchanged
#   2. the agent of an in_progress ledger task             → that task's model/effort
#   3. a `plugin:agent` the calling task lists, or that the user or CORPFLOW.md § Models set
#                                                          → that pair
#   4. any other `plugin:agent`                            → `model` removed when it outranks the
#      target's frontmatter `model:`; an equal or lower one passes
# A corpflow agent that is no running task (a consult) is unchanged. So is a call that parallel
# tasks with different models could each have made, when its prompt names none or several of them.
# With no task running, only rule 4 applies.
#
# The correction is `updatedInput` with no permissionDecision, so permission rules and auto mode
# still judge the call. Each one writes a `model_selection_applied` row to audit.jsonl. An
# unresolvable plugin, an unknown model name or a missing jq passes (fail open).
#
# Exit: always 0.
set -u

# The hook lives at <root>/hooks/, so its own path names the plugin root.
PLUGIN_ROOT="$(cd "$(dirname "$0")/.." 2> /dev/null && pwd -P)"
_MML="$PLUGIN_ROOT/skills/worktask/scripts/model-matrix-lib.sh"
[ -r "$_MML" ] || exit 0
# shellcheck source=skills/worktask/scripts/model-matrix-lib.sh disable=SC1091  # sourced from a runtime path; lint runs without -x
. "$_MML"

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

# selected_pair <state> <subagent_type> <caller agent_type> <prompt> <default json>
# {model, effort, source, task} for the call, `ambiguous`, or empty when nothing selects a pair.
selected_pair() {
  jq -c --arg st "$2" --arg caller "$3" --arg prompt "$4" --argjson d "$5" "$MODEL_PICK_JQ"'
    def named: map(select(.id as $i | $prompt | test("(^|[^A-Za-z0-9])" + $i + "([^A-Za-z0-9]|$)")));
    # Parallel tasks that agree need no tie-break; ones that differ need the prompt to name one.
    # Tasks that differ only in effort still settle the model.
    def settle: if (map({model, effort}) | unique | length) <= 1 then .[0]
      else named as $n | if ($n | length) == 1 then $n[0]
        elif (map(.model) | unique | length) == 1 then .[0] + {id: null, effort: null}
        else "ambiguous" end end;
    [(.tasks // {}) | to_entries[] | select(.value.status == "in_progress")
        | {id: .key, stage: .key[0:2]} + (.value.metadata // {} | {agent, model, effort, model_source, specialists})] as $run
    # Between runs neither the last request nor CORPFLOW.md governs an ad-hoc call.
    | (if ($run | length) > 0 then .metadata.model_requests // {} else {} end) as $reqs
    | [$run[] | select(.agent == $st)] as $own
    | if ($own | length) > 0 then
        [$own[] | {id, model, effort, source: (.model_source // "ledger")}] | settle
      elif $d == null or (($run | length) == 0 and $d.source != "agent-default") then empty
      else
        ([$run[] | select($caller != "" and .agent == $caller)]) as $mine
        | (if ($mine | length) > 0 then $mine else $run end) as $c
        | (if ($c | length) > 0 then $c else [{id: null, agent: null, stage: null}] end)
        | [.[] | . as $t | {id} + (($t.specialists | objects | .[$st])
            // specialist_pair($reqs; ($t | map_values(. // "")); $st; $d)
            | if $t.id == null and $d.effort == null then .effort = null else . end)
            + {listed: (($t.specialists | objects | has($st)) // false)}]
        | settle
      end
    | if type == "object" then . + {task: .id} | del(.id) else . end
    ' "$1" 2> /dev/null
}

# decide <payload> <ctx> — the hook body, split out so --self-test drives it directly.
decide() {
  local payload="$1" ctx="$2" fields st want eff caller session d='null' pair out now
  fields=$(printf '%s' "$payload" | jq -r 'select(.tool_name == "Agent" or .tool_name == "Task")
      | [.tool_input.subagent_type // "", .tool_input.model // "", .tool_input.effort // "",
         .agent_type // "", (.model // "" | tostring)] | map(tostring | gsub("[\u001f\n]"; " ")) | join("\u001f")' 2> /dev/null) || return 0
  IFS=$'\037' read -r st want eff caller session <<< "$fields"
  case "$st" in *[!A-Za-z0-9_.:-]* | "" | *..*) return 0 ;; *:*) ;; *) return 0 ;; esac
  [ -z "$want" ] || ! delegate_open "$ctx" "$st" "$want" || return 0
  if is_sibling_agent "$st"; then d=$(model_default_json "$st" "$ctx/state.json") || return 0; fi
  pair=$(selected_pair "$ctx/state.json" "$st" "$caller" \
    "$(printf '%s' "$payload" | jq -r '.tool_input.prompt // ""' 2> /dev/null)" "$d")
  case "$pair" in '' | null | '"ambiguous"') return 0 ;; esac

  # The approved pair, bounded by what this account can run: Fable without credits falls back to
  # opus and effort to the cached cap, as the orchestrator's own dispatch does (dispatch-agent.md § Step 5f).
  out=$(printf '%s' "$payload" | jq -c --argjson p "$pair" --arg rw "$(rank "$want")" \
    --arg rm "$(rank "$(printf '%s' "$pair" | jq -r '.model // ""')")" \
    --argjson caps "$(jq -c '.facts.capabilities // {} | objects' "$ctx/state.json" 2> /dev/null || printf '{}')" '
    ["low", "medium", "high", "xhigh", "max"] as $ladder
    | .tool_input as $in
    | ($p.source == "agent-default" and ($p.listed | not)) as $loose
    | (if $p.model == "fable" and $caps.fable_dispatch == "credit_blocked" then "opus" else $p.model end) as $m
    | (if $loose then
         if $rw != "" and $rm != "" and ($rw | tonumber) > ($rm | tonumber) then $in | del(.model) else $in end
       elif $m == null or ($m == $p.model and $rw != "" and $rw == $rm) then $in
       elif $m != $p.model and (($in.model // "") | test("opus")) then $in
       else $in + {model: $m} end) as $a
    | ($caps.effort_cap[$m // ""]? // "max") as $cap
    | (if $loose or $p.effort == null then null
       elif ($ladder | index($p.effort)) > ($ladder | index($cap) // 4) then $cap else $p.effort end) as $e
    | (if $e == null or $in.effort == $e then $a else $a + {effort: $e} end) as $new
    | select($new != $in)
    | def show: "\(.model // "its own model")/\(.effort // "its own effort")";
      {hookSpecificOutput: {hookEventName: "PreToolUse", updatedInput: $new,
        additionalContext: ("sibling-model-gate: \($in.subagent_type) runs on \($new | show), not \($in | show). Source: \($p.source)\(if $p.task then ", task \($p.task)" else "" end). The approved plan and CORPFLOW.md § Models decide this, not the brief; do not repeat the call or do the work inline.")}}') || return 0
  [ -n "$out" ] || return 0
  printf '%s\n' "$out"
  if [ -d "$ctx/logs" ] && [ ! -L "$ctx/logs/audit.jsonl" ]; then
    now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
    printf '%s' "$out" | jq -c --arg ts "$now" --arg st "$st" --arg want "$want" --arg eff "$eff" \
      --arg session "$session" --argjson p "$pair" '.hookSpecificOutput.updatedInput as $n
      | {ts: $ts, actor: "hook:sibling-model-gate", action: "model_selection_applied", subject: $st,
         result: "ok", task_id: ($p.task // "none"),
         metadata: ({model_requested: $want, effort_requested: $eff, model_applied: ($n.model // "frontmatter"),
           effort_applied: ($n.effort // "frontmatter"), source: $p.source}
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
  sibling_root() { [ "$1" = sib ] && printf '%s' "$T/sib"; }
  pass=0
  # check <name> <expected "model/effort" of the corrected call, or `same`> <payload>
  check() {
    local out got=same
    out=$(decide "$3" "$T/.context")
    [ -z "$out" ] || got=$(printf '%s' "$out" | jq -r '.hookSpecificOutput.updatedInput | "\(.model // "-")/\(.effort // "-")"')
    [ "$got" = "$2" ] || { echo "sibling-model-gate: self-test FAIL ($1: wanted $2, got ${got}) ($pass passed)"; exit 1; }
    pass=$((pass + 1))
  }
  A() { printf '{"tool_name":"Agent","model":"claude-opus-5-6","tool_input":{"subagent_type":"%s"%s,"prompt":"x"}}' "$1" "${2:+,\"model\":\"$2\"}"; }
  check over-tier -/- "$(A sib:dev opus)"
  check full-id-over-tier -/- "$(A sib:dev claude-opus-5-5)"
  check omitted same "$(A sib:dev)"
  check equal same "$(A sib:dev sonnet)"
  check lower same "$(A sib:dev haiku)"
  check corpflow-consult same "$(A corpflow:other-agent opus)"
  check no-frontmatter-model same "$(A sib:bare opus)"
  check unknown-plugin same "$(A other:dev opus)"
  check missing-agent same "$(A sib:nope opus)"
  check traversal same "$(A 'sib:../dev' opus)"
  check other-tool same '{"tool_name":"Bash","tool_input":{"command":"ls"}}'
  if ! head -n 1 "$T/.context/logs/audit.jsonl" | jq -e '.action == "model_selection_applied"
    and .metadata.session_model == "claude-opus-5-6"' > /dev/null; then
    echo "sibling-model-gate: self-test FAIL (audit row) ($pass passed)"; exit 1
  fi
  pass=$((pass + 1))
  printf '{"tasks":{"DV0":{"status":"in_progress","metadata":{"agent":"corpflow:stage-agent","model":"opus","effort":"high","specialists":{"sib:dev":{"model":"opus","effort":"high","source":"user-request"}}}}}}' > "$T/.context/state.json"
  check listed-specialist opus/high "$(A sib:dev)"
  check stage-task opus/high "$(A corpflow:stage-agent sonnet)"
  echo "sibling-model-gate: self-test OK ($pass checks)"
  exit 0
fi

command -v jq > /dev/null 2>&1 || exit 0

PAYLOAD=$(cat)
_LIB="$(dirname "$0")/model-switch-lib.sh"
# shellcheck source=hooks/model-switch-lib.sh disable=SC1091  # sourced from a runtime path; lint runs without -x
[ -f "$_LIB" ] && . "$_LIB"
if command -v corpflow_context_root > /dev/null 2>&1; then
  # Without the bind, a /megatask track started from the main checkout finds no ledger.
  corpflow_bind_payload "$PAYLOAD"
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

decide "$PAYLOAD" "$CTX"
exit 0
