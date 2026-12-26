#!/usr/bin/env bats
# Tests for hooks/sibling-model-gate.sh — PreToolUse(Agent) correction of a call to the model and
# effort the approved plan selected, with sibling frontmatter resolved through the real
# resolve-sibling-root.sh against a fixture config dir.
load "${BATS_TEST_DIRNAME}/../../lib/test_helper.bash"

SCRIPT="hooks/sibling-model-gate.sh"

setup() {
  WD="$(mk_tmpworkdir)"
  mkdir -p "$WD/.context/logs" "$WD/cfg/plugins" "$WD/sib/agents"
  printf '%s' '{"run_index":0,"tasks":{}}' > "$WD/.context/state.json"
  printf -- '---\nname: macos-developer\nmodel: sonnet\n---\nbody\n' > "$WD/sib/agents/macos-developer.md"
  printf '{}\n' > "$WD/sib/CORPFLOW.md"
  printf '{"version":2,"plugins":{"apple-developer@m":[{"scope":"user","installPath":"%s"}]}}\n' \
    "$WD/sib" > "$WD/cfg/plugins/installed_plugins.json"
}

# gate <tool_input json> [tool] — one PreToolUse call against $WD.
gate() {
  local payload
  payload=$(jq -nc --argjson in "$1" --arg t "${2:-Agent}" '{tool_name: $t, session_id: "s1", tool_input: $in}')
  run env CLAUDE_CONFIG_DIR="$WD/cfg" CLAUDE_PROJECT_DIR="$WD" WORKSPACE_ROOT="$WD" \
    bash -c "printf '%s' '$payload' | bash '$PLUGIN_ROOT/$SCRIPT'"
}

@test "self-test passes" {
  run bash "$PLUGIN_ROOT/$SCRIPT" --self-test
  assert_success
  assert_output --partial "self-test OK"
}

DEV=apple-developer:macos-developer

# _call <subagent_type> [model] [effort] [prompt] — one Agent tool_input.
_call() {
  jq -nc --arg s "$1" --arg m "${2:-}" --arg e "${3:-}" --arg p "${4:-x}" \
    '{subagent_type: $s, prompt: $p, description: "d"} + (if $m != "" then {model: $m} else {} end)
     + (if $e != "" then {effort: $e} else {} end)'
}

# _pair — "model/effort" of the corrected call in $output, `same` when the hook stayed silent.
_pair() {
  [ -n "$output" ] || { printf 'same'; return; }
  printf '%s' "$output" | jq -r '.hookSpecificOutput.updatedInput | "\(.model // "-")/\(.effort // "-")"'
}

# _edit <jq args>... — rewrite the ledger through jq.
_edit() {
  local st="$WD/.context/state.json"
  jq "$@" "$st" > "$st.n" && mv "$st.n" "$st"
}

# _task <id> <agent> <model> <effort> [specialists json] [status] — add one row to the ledger.
_task() {
  _edit --arg id "$1" --arg a "$2" --arg m "$3" --arg e "$4" --argjson sp "${5:-null}" --arg s "${6:-in_progress}" \
    '.tasks[$id] = {status: $s, metadata: ({agent: $a, model: $m, effort: $e, model_source: "user-override"}
      + (if $sp then {specialists: $sp} else {} end))}'
}

# _audit <action> <subject> <agent> <model> — append one auto-decision row to $WD's audit log.
_audit() {
  jq -nc --arg a "$1" --arg s "$2" --arg g "$3" --arg m "$4" \
    '{action: $a, subject: $s, metadata: {agent: $g, model_requested: $m}}' >> "$WD/.context/logs/audit.jsonl"
}

@test "an over-tier model is removed, every other field is kept, and no permission is granted" {
  gate "$(_call "$DEV" opus high)"
  assert_success
  assert_equal "$(_pair)" "-/high"
  assert_equal "$(printf '%s' "$output" | jq -c '.hookSpecificOutput | [.updatedInput.description, .updatedInput.prompt, has("permissionDecision")]')" \
    '["d","x",false]'
  assert_output --partial 'sibling-model-gate:'
  run jq -e 'select(.action == "model_selection_applied") | .subject == "apple-developer:macos-developer"
    and .metadata.model_requested == "opus" and .metadata.source == "agent-default"' "$WD/.context/logs/audit.jsonl"
  assert_success
}

@test "a specialist the task lists runs on its approved pair, whatever the caller passed" {
  _task DV0 corpflow:developer opus high '{"apple-developer:macos-developer":{"model":"opus","effort":"high","source":"user-request"}}'
  local m
  for m in "" sonnet haiku fable; do
    gate "$(_call "$DEV" "$m" low)"
    assert_equal "$(_pair)" "opus/high"
  done
  gate "$(_call "$DEV" opus high)"
  assert_output ""
}

@test "a user request for the stage covers a specialist the plan did not list" {
  _task DV0 corpflow:developer opus high
  _edit '.metadata.model_requests = {"DV": {"model": "opus"}}'
  gate "$(_call "$DEV")"
  assert_equal "$(_pair)" "opus/high"
}

@test "a CORPFLOW.md row sets an unlisted specialist, and a null effort follows the task" {
  _task DV0 corpflow:developer sonnet medium
  _edit '.models["apple-developer:macos-developer"] = {"model": "opus", "effort": null, "source": "user-override"}'
  gate "$(_call "$DEV" sonnet)"
  assert_equal "$(_pair)" "opus/medium"
}

@test "a stage agent runs on its task's pair, a sibling stage agent included" {
  _task DR0 corpflow:technical-lead opus medium
  _task DV0 "$DEV" opus high
  gate "$(_call corpflow:technical-lead sonnet high)"
  assert_equal "$(_pair)" "opus/medium"
  gate "$(_call "$DEV" opus high)"
  assert_output ""
}

@test "a consult to an agent whose own task is not running is unchanged" {
  _task TL0 corpflow:team-lead sonnet medium
  _task DR0 corpflow:technical-lead opus medium null pending
  gate "$(_call corpflow:technical-lead haiku)"
  assert_output ""
}

@test "parallel tasks with different pairs need the prompt to name one" {
  _task DV0 corpflow:developer opus high
  _task DV1 corpflow:developer sonnet low
  gate "$(_call corpflow:developer haiku low "do the work")"
  assert_output ""
  gate "$(_call corpflow:developer haiku low "stage DV, task DV1: go")"
  assert_equal "$(_pair)" "sonnet/low"
  gate "$(_call corpflow:developer haiku low "DV10 is not a task here")"
  assert_output ""
}

@test "the account limits still bound the approved pair" {
  _task DV0 corpflow:developer fable max
  _edit '.facts.capabilities = {"fable_dispatch": "credit_blocked", "effort_cap": {"opus": "xhigh"}}'
  gate "$(_call corpflow:developer opus xhigh)"
  assert_output ""
  gate "$(_call corpflow:developer sonnet low)"
  assert_equal "$(_pair)" "opus/xhigh"
}

@test "an open decision-delegate dispatch passes, and closes with its resolved row" {
  printf 'not json\n' > "$WD/.context/logs/audit.jsonl"
  _audit auto_decision_dispatched DV0 "$DEV" opus
  _audit auto_decision_resolved AR0 "" ""
  gate "$(_call "$DEV" opus)"
  assert_success
  assert_output ""
  gate "$(_call "$DEV" fable)"
  assert_equal "$(_pair)" "-/-"
  _audit auto_decision_resolved DV0 "" ""
  gate "$(_call "$DEV" opus)"
  assert_equal "$(_pair)" "-/-"
}

@test "no model, the same model, and a corpflow agent pass" {
  gate "$(_call "$DEV")"
  assert_output ""
  gate "$(_call "$DEV" sonnet)"
  assert_output ""
  gate "$(_call corpflow:qa-engineer opus)"
  assert_output ""
}

@test "a /megatask track dispatched from the main checkout finds its own ledger" {
  command -v git > /dev/null || skip "git required"
  local wt="$WD/.worktrees/b/62" payload
  git -C "$WD" init -q && git -C "$WD" -c user.name=t -c user.email=t@t commit -q --allow-empty -m x
  git -C "$WD" worktree add -q "$wt" -b t62
  mkdir -p "$wt/.context/logs"
  printf '{}\n' > "$wt/workspace.json"
  mv "$WD/.context/state.json" "$wt/.context/state.json"
  printf '{"type":"user","message":{"role":"user","content":"WORKSPACE_ROOT=%s"}}\n' "$wt" > "$WD/t.jsonl"
  payload=$(jq -nc --argjson in "$(_call "$DEV" opus)" --arg tp "$WD/t.jsonl" --arg cwd "$WD" \
    '{tool_name: "Agent", cwd: $cwd, transcript_path: $tp, tool_input: $in}')
  cd "$WD"
  run env -u WORKSPACE_ROOT CLAUDE_CONFIG_DIR="$WD/cfg" CLAUDE_PROJECT_DIR="$WD" \
    bash -c "printf '%s' '$payload' | bash '$PLUGIN_ROOT/$SCRIPT'"
  assert_equal "$(_pair)" "-/-"
}

@test "between runs an old request or CORPFLOW.md row does not touch an ad-hoc call" {
  _task DV0 corpflow:developer opus high null completed
  _edit '.metadata.model_requests = {"*": {"model": "opus"}}'
  gate "$(_call "$DEV" haiku)"
  assert_output ""
  gate "$(_call "$DEV" opus)"
  assert_equal "$(_pair)" "-/-"
  _edit '.models["apple-developer:macos-developer"] = {"model": "opus", "effort": null, "source": "user-override"}'
  gate "$(_call "$DEV" opus)"
  assert_output ""
}

@test "parallel tasks that differ only in effort still settle the model" {
  _task DV0 corpflow:developer opus high
  _task DV1 corpflow:developer opus xhigh
  gate "$(_call "$DEV" opus)"
  assert_equal "$(_pair)" "-/-"
  gate "$(_call corpflow:developer sonnet low)"
  assert_equal "$(_pair)" "opus/low"
}

@test "a frontmatter model the Agent tool would refuse is never injected" {
  local f; f=$(find "$WD" -name macos-developer.md | head -1)
  _task DV0 corpflow:developer opus high
  _edit '.metadata.model_requests = {"DV": {"effort": "max"}}'
  sed 's/^model:.*/model: inherit/' "$f" > "$f.n" && mv "$f.n" "$f"
  gate "$(_call "$DEV")"
  assert_equal "$(_pair)" "-/max"
  sed 's/^model:.*/model: claude-sonnet-5-6/' "$f" > "$f.n" && mv "$f.n" "$f"
  gate "$(_call "$DEV")"
  assert_equal "$(_pair)" "sonnet/max"
}

@test "an unresolvable sibling or no ledger fails open" {
  gate "$(_call android-developer:android-developer opus)"
  assert_output ""
  rm "$WD/.context/state.json"
  # From $WD: the root ladder ends at the cwd's checkout, which may hold a ledger of its own.
  cd "$WD"
  gate "$(_call "$DEV" opus)"
  assert_output ""
}

@test "plugin.json wires the hook on PreToolUse Agent" {
  run jq -e '.hooks.PreToolUse[] | select(.matcher | test("Agent"))
    | .hooks[] | select(.command | endswith("hooks/sibling-model-gate.sh"))' "$PLUGIN_ROOT/.claude-plugin/plugin.json"
  assert_success
}
