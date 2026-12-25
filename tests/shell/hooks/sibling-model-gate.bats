#!/usr/bin/env bats
# Tests for hooks/sibling-model-gate.sh — PreToolUse(Agent) deny of a sibling-plugin call whose
# `model` outranks the target's frontmatter model, resolved through the real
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

@test "opus on a sonnet sibling is denied with an audit row" {
  gate '{"subagent_type":"apple-developer:macos-developer","model":"opus","prompt":"x"}'
  assert_success
  assert_output --partial '"permissionDecision":"deny"'
  assert_output --partial "omit"
  run jq -e 'select(.action == "sibling_model_denied") | .subject == "apple-developer:macos-developer"
    and .metadata.model_requested == "opus" and .metadata.frontmatter_model == "sonnet"' \
    "$WD/.context/logs/audit.jsonl"
  assert_success
}

# _audit <action> <subject> <agent> <model> — append one auto-decision row to $WD's audit log.
_audit() {
  jq -nc --arg a "$1" --arg s "$2" --arg g "$3" --arg m "$4" \
    '{action: $a, subject: $s, metadata: {agent: $g, model_requested: $m}}' >> "$WD/.context/logs/audit.jsonl"
}

@test "an open decision-delegate dispatch passes, and closes with its resolved row" {
  local call='{"subagent_type":"apple-developer:macos-developer","model":"opus","prompt":"x"}'
  printf 'not json\n' > "$WD/.context/logs/audit.jsonl"
  _audit auto_decision_dispatched DV0 apple-developer:macos-developer opus
  _audit auto_decision_resolved AR0 "" ""
  gate "$call"
  assert_success
  assert_output ""
  _audit auto_decision_resolved DV0 "" ""
  gate "$call"
  assert_output --partial '"permissionDecision":"deny"'
}

@test "an open delegate dispatch exempts only its own agent and model" {
  _audit auto_decision_dispatched DV0 apple-developer:macos-developer opus
  gate '{"subagent_type":"apple-developer:macos-developer","model":"fable","prompt":"x"}'
  assert_output --partial '"permissionDecision":"deny"'
  : > "$WD/.context/logs/audit.jsonl"
  _audit auto_decision_dispatched DV0 apple-developer:ios-developer opus
  gate '{"subagent_type":"apple-developer:macos-developer","model":"opus","prompt":"x"}'
  assert_output --partial '"permissionDecision":"deny"'
}

@test "no model, the same model, and a corpflow agent pass" {
  gate '{"subagent_type":"apple-developer:macos-developer","prompt":"x"}'
  assert_output ""
  gate '{"subagent_type":"apple-developer:macos-developer","model":"sonnet","prompt":"x"}'
  assert_output ""
  gate '{"subagent_type":"corpflow:qa-engineer","model":"opus","prompt":"x"}'
  assert_output ""
}

@test "an unresolvable sibling or no ledger fails open" {
  gate '{"subagent_type":"android-developer:android-developer","model":"opus","prompt":"x"}'
  assert_output ""
  rm "$WD/.context/state.json"
  gate '{"subagent_type":"apple-developer:macos-developer","model":"opus","prompt":"x"}'
  assert_output ""
}

@test "plugin.json wires the hook on PreToolUse Agent" {
  run jq -e '.hooks.PreToolUse[] | select(.matcher | test("Agent"))
    | .hooks[] | select(.command | endswith("hooks/sibling-model-gate.sh"))' "$PLUGIN_ROOT/.claude-plugin/plugin.json"
  assert_success
}
