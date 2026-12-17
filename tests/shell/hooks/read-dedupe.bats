#!/usr/bin/env bats
# Tests for hooks/read-dedupe.sh — PreToolUse(Read|Bash) deny of a repeat read of an unchanged
# stage document or plugin file, per agent, and its reset by precompact-checkpoint.sh; deny of a
# whole stage-document or ledger print, of a saved output holding one, and of a screenshot read
# outside the judging stages.
load "${BATS_TEST_DIRNAME}/../../lib/test_helper.bash"

SCRIPT="hooks/read-dedupe.sh"

setup() {
  WD="$(mk_tmpworkdir)"
  mkdir -p "$WD/.context/logs"
  printf '%s' '{"run_index":0,"tasks":{}}' > "$WD/.context/state.json"
  printf '# Plan\n\n## A\n\nx\n' > "$WD/.context/planning-0.md"
}

# hook <agent_id> <tool_input json> [tool] — one PreToolUse call against $WD.
hook() {
  local payload
  payload=$(jq -nc --arg a "$1" --argjson in "$2" --arg t "${3:-Read}" --arg cwd "$WD" \
    '{tool_name: $t, session_id: "s1", agent_id: $a, cwd: $cwd, tool_input: $in}')
  run env CLAUDE_PROJECT_DIR="$WD" WORKSPACE_ROOT="$WD" bash -c "printf '%s' '$payload' | bash '$PLUGIN_ROOT/$SCRIPT'"
}

@test "self-test passes" {
  run bash "$PLUGIN_ROOT/$SCRIPT" --self-test
  assert_success
  assert_output --partial "self-test OK"
}

@test "first read passes; the same unchanged read by the same agent is denied with an audit row" {
  hook agt_a '{"file_path":".context/planning-0.md"}'
  assert_success
  assert_output ""
  hook agt_a '{"file_path":".context/planning-0.md"}'
  assert_success
  assert_output --partial '"permissionDecision":"deny"'
  assert_output --partial "artifact-read.sh"
  run jq -e 'select(.action == "read_repeat_denied") | .subject == ".context/planning-0.md" and .metadata.range == "whole"' \
    "$WD/.context/logs/audit.jsonl"
  assert_success
}

@test "another agent, another range or a changed file passes" {
  hook agt_a '{"file_path":".context/planning-0.md"}'
  hook agt_b '{"file_path":".context/planning-0.md"}'
  assert_output ""
  hook agt_a '{"file_path":".context/planning-0.md","offset":3,"limit":2}'
  assert_output ""
  printf 'more\n' >> "$WD/.context/planning-0.md"
  hook agt_a '{"file_path":".context/planning-0.md"}'
  assert_output ""
}

@test "bash: a sed repeat is denied; a pipeline and a project source file pass" {
  printf 'code\n' > "$WD/main.swift"
  hook main '{"command":"sed -n 1,3p .context/planning-0.md"}' Bash
  assert_output ""
  hook main '{"command":"sed -n 1,3p .context/planning-0.md"}' Bash
  assert_output --partial '"permissionDecision":"deny"'
  hook main '{"command":"cat .context/planning-0.md | head -3"}' Bash
  assert_output ""
  hook main '{"command":"cat main.swift"}' Bash
  hook main '{"command":"cat main.swift"}' Bash
  assert_output ""
}

@test "bash: a whole stage document or the ledger is denied on the first print, in any segment" {
  hook main '{"command":"cat .context/planning-0.md"}' Bash
  assert_output --partial '"permissionDecision":"deny"'
  assert_output --partial "artifact-read.sh"
  hook main '{"command":"cd /tmp; ls .context; cat .context/state.json; git log --oneline | head -5"}' Bash
  assert_output --partial '"permissionDecision":"deny"'
  assert_output --partial "jq"
  run jq -s -e 'map(select(.action == "whole_read_denied") | .metadata.kind) == ["stage_doc", "ledger"]' \
    "$WD/.context/logs/audit.jsonl"
  assert_success
}

@test "bash: the task copy, a redirect and a pipe pass" {
  hook main '{"command":"cat .context/task-0.md"}' Bash
  assert_output ""
  hook main '{"command":"cat > .context/notes.md"}' Bash
  assert_output ""
  hook main '{"command":"cat .context/state.json | jq .tasks"}' Bash
  assert_output ""
}

@test "read: a saved output holding a stage document is denied; a saved build log passes" {
  mkdir -p "$WD/tool-results"
  printf -- '---\nhandoff:\n  stage: PL\n' > "$WD/tool-results/doc.txt"
  printf 'Compiling\nBuild complete\n' > "$WD/tool-results/log.txt"
  hook agt_a "{\"file_path\":\"$WD/tool-results/doc.txt\"}"
  assert_output --partial '"permissionDecision":"deny"'
  hook agt_a "{\"file_path\":\"$WD/tool-results/log.txt\"}"
  assert_output ""
}

@test "read: a screenshot is denied in FN and passes in QA" {
  mkdir -p "$WD/.context/images/r" && printf 'x' > "$WD/.context/images/r/a.png"
  printf '%s' '{"tasks":{"FN0":{"status":"in_progress"}}}' > "$WD/.context/state.json"
  hook agt_a "{\"file_path\":\"$WD/.context/images/r/a.png\"}"
  assert_output --partial '"permissionDecision":"deny"'
  printf '%s' '{"tasks":{"QA0":{"status":"in_progress"}}}' > "$WD/.context/state.json"
  hook agt_a "{\"file_path\":\"$WD/.context/images/r/a.png\"}"
  assert_output ""
}

@test "no state.json: the hook passes and writes no ledger" {
  rm "$WD/.context/state.json"
  hook agt_a '{"file_path":".context/planning-0.md"}'
  hook agt_a '{"file_path":".context/planning-0.md"}'
  assert_success
  assert_output ""
  [ ! -e "$WD/.context/logs/.read-ledger" ]
}

@test "precompact clears only the compacting agent's ledger, so its next read passes" {
  hook agt_a '{"file_path":".context/planning-0.md"}'
  hook agt_b '{"file_path":".context/planning-0.md"}'
  run env CLAUDE_PROJECT_DIR="$WD" bash -c "printf '%s' '{\"session_id\":\"s1\",\"agent_id\":\"agt_a\"}' | bash '$PLUGIN_ROOT/hooks/precompact-checkpoint.sh'"
  assert_success
  hook agt_a '{"file_path":".context/planning-0.md"}'
  assert_output ""
  hook agt_b '{"file_path":".context/planning-0.md"}'
  assert_output --partial '"permissionDecision":"deny"'
}
