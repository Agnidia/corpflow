#!/usr/bin/env bats
# tests/shell/worktask/task-quote.bats
# Target: skills/worktask/scripts/task-quote.sh (byte-exact contract splice and check) and its
# PL gate in skills/worktask/scripts/handoff-harness.sh --validate-frontmatter.
load "${BATS_TEST_DIRNAME}/../../lib/test_helper.bash"

TQ="skills/worktask/scripts/task-quote.sh"

setup() {
  T="$(mktemp -d)"
  printf '%s\n' 'TASK: build it' 'CONTRACT — graded:' ' 0 | 1 ' '---+---' \
    '- every row has one trailing space, as shown' 'end' > "$T/task.md"
  printf '%s\n' '# Plan' '' '## acceptance-criteria' '' '- AC-1' '' '## summary' '' 'done' > "$T/plan.md"
}

teardown() { rm -rf "$T"; }

@test "self-test: every fixture passes" {
  run bash "$PLUGIN_ROOT/$TQ" --self-test
  assert_success
  assert_output --partial "0 failed"
}

@test "splice: the rule and the example land together, trailing space kept, and the check passes" {
  run bash "$PLUGIN_ROOT/$TQ" "$T/task.md" --from 'CONTRACT' --to 'as shown' --into "$T/plan.md"
  assert_success
  assert_output --partial "lines 2-5"
  run grep -cx -e ' 0 | 1 ' -e '- every row has one trailing space, as shown' "$T/plan.md"
  assert_output "2"
  run bash "$PLUGIN_ROOT/$TQ" --check "$T/plan.md" "$T/task.md"
  assert_success
  assert_output --partial "ok:"
}

@test "anchors: a missing --from and an ambiguous --from exit 1 and leave the plan unchanged" {
  cp "$T/plan.md" "$T/before.md"
  run bash "$PLUGIN_ROOT/$TQ" "$T/task.md" --from 'NOPE' --to 'end' --into "$T/plan.md"
  assert_failure 1
  run bash "$PLUGIN_ROOT/$TQ" "$T/task.md" --from ' ' --to 'end' --into "$T/plan.md"
  assert_failure 1
  run cmp "$T/before.md" "$T/plan.md"
  assert_success
}

@test "check: one dropped trailing space fails and is shown with visible spaces" {
  bash "$PLUGIN_ROOT/$TQ" "$T/task.md" --from 'CONTRACT' --to 'as shown' --into "$T/plan.md"
  sed 's/^ 0 | 1 $/ 0 | 1/' "$T/plan.md" > "$T/bad.md"
  run bash "$PLUGIN_ROOT/$TQ" --check "$T/bad.md" "$T/task.md"
  assert_failure 1
  assert_output --partial "[·0·|·1·]"
}

@test "check: a retyped block outside the section fails; no block at all skips with a warning" {
  printf '%s\n' '# P' '' '```' ' 0 | 1' '---+---' '```' > "$T/retyped.md"
  run bash "$PLUGIN_ROOT/$TQ" --check "$T/retyped.md" "$T/task.md"
  assert_failure 1
  printf '%s\n' '# P' > "$T/none.md"
  run bash "$PLUGIN_ROOT/$TQ" --check "$T/none.md" "$T/task.md"
  assert_success
  assert_output --partial "warn:"
  assert_output --partial "skip:"
}

@test "handoff gate: a PL plan drifting from the seeded task copy fails --validate-frontmatter" {
  mkdir -p "$T/.context"
  cp "$T/task.md" "$T/.context/task-0.md"
  printf '%s\n' '{"metadata":{"task_file":".context/task-0.md"}}' > "$T/.context/state.json"
  printf '%s\n' '---' 'handoff:' '  stage: PL' '---' '## acceptance-criteria' '' '```' ' 0 | 1' '---+---' '```' \
    > "$T/.context/planning-0.md"
  run bash "$PLUGIN_ROOT/skills/worktask/scripts/handoff-harness.sh" \
    --validate-frontmatter "$T/.context/planning-0.md"
  assert_failure
  assert_output --partial "task-quote.sh --check"
}
