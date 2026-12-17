#!/usr/bin/env bats
# tests/shell/worktask/artifact-read.bats
# Target: skills/worktask/scripts/artifact-read.sh (anchor-read of stage documents).
load "${BATS_TEST_DIRNAME}/../../lib/test_helper.bash"

AR="skills/worktask/scripts/artifact-read.sh"

setup() {
  T="$(mktemp -d)"
  printf '%s\n' '---' 'handoff:' '  verdict: ok' '---' '## requirements' 'R1' \
    '### Detail' 'D1' '## acceptance-criteria' 'AC1' '```' '## fenced' '```' \
    '## Closing Elicitation Sweep' 'C1' > "$T/planning-0.md"
}

teardown() { rm -rf "$T"; }

@test "self-test: every fixture passes" {
  run bash "$PLUGIN_ROOT/$AR" --self-test
  assert_success
  assert_output --partial "self-test: OK"
}

@test "no selector prints the handoff and the heading list, not the body" {
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md"
  assert_success
  assert_output --partial "verdict: ok"
  assert_output --partial "2 acceptance-criteria"
  refute_output --partial "AC1"
}

@test "sections print in the order given and keep their sub-headings" {
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md" --section '#acceptance-criteria' --section requirements
  assert_success
  assert_line --index 0 "## acceptance-criteria"
  assert_output --partial "### Detail"
  refute_output --partial "Closing"
}

@test "a fenced ## line neither ends a section nor counts as a heading" {
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md" --section acceptance-criteria
  assert_success
  assert_output --partial "## fenced"
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md" --list
  refute_output --partial "fenced"
}

@test "a title-case heading resolves by its slug" {
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md" --section closing-elicitation-sweep
  assert_success
  assert_output --partial "C1"
}

@test "a missing anchor exits 1 and lists the slugs the file has" {
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md" --section nope --section requirements
  assert_failure 1
  assert_output --partial "R1"
  assert_output --partial "no section 'nope'"
  assert_output --partial "acceptance-criteria"
}

@test "usage errors exit 2" {
  run bash "$PLUGIN_ROOT/$AR" --section x
  assert_failure 2
  run bash "$PLUGIN_ROOT/$AR" "$T/planning-0.md" --bogus
  assert_failure 2
  run bash "$PLUGIN_ROOT/$AR" "$T/absent.md"
  assert_failure 2
}
