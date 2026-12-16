#!/usr/bin/env bats
# tests/shell/skills/example-tags-lint.bats
# Target: skills/shared/scripts/example-tags-lint.sh and the two wrappers it drives.
# Convention: skills/shared/example-tags.md.
load "${BATS_TEST_DIRNAME}/../../lib/test_helper.bash"

LINT="skills/shared/scripts/example-tags-lint.sh"
WRAP_EX="skills/shared/scripts/wrap-examples.py"
WRAP_SEC="skills/shared/scripts/wrap-sections.py"

@test "self-test: every rejection case is proven" {
  run bash "$PLUGIN_ROOT/$LINT" --self-test
  assert_success
  assert_output --partial "self-test OK"
}

@test "repo: every sample and section in agents/ commands/ skills/ is tagged" {
  run bash "$PLUGIN_ROOT/$LINT"
  assert_success
  assert_output --partial "example-tags-lint: OK"
  assert_output --partial "section-tags-lint: OK"
}

@test "usage: an unknown argument exits 2" {
  run bash "$PLUGIN_ROOT/$LINT" --bogus
  [ "$status" -eq 2 ]
}

@test "wrap-examples: --write tags a code sample, and a second run changes nothing" {
  local wd; wd="$(mk_tmpworkdir)"
  printf '## Load the store\n\n```swift\nlet store = Store()\n```\n' > "$wd/s.md"
  run python3 -I "$PLUGIN_ROOT/$WRAP_EX" --write "$wd/s.md"
  assert_success
  grep -q '^<example_of_load_the_store>$' "$wd/s.md" || fail "no tag: $(cat "$wd/s.md")"
  cp "$wd/s.md" "$wd/before.md"
  run python3 -I "$PLUGIN_ROOT/$WRAP_EX" --write "$wd/s.md"
  assert_success
  cmp -s "$wd/s.md" "$wd/before.md" || fail "second --write changed the file"
}

@test "wrap-examples: a yaml handoff block takes <handoff_template>" {
  local wd; wd="$(mk_tmpworkdir)"
  printf '## The block\n\n```yaml\n---\nhandoff:\n  verdict: pass\n---\n```\n' > "$wd/h.md"
  run python3 -I "$PLUGIN_ROOT/$WRAP_EX" --write "$wd/h.md"
  assert_success
  grep -q '^<handoff_template>$' "$wd/h.md" || fail "no handoff tag: $(cat "$wd/h.md")"
}

@test "wrap-examples: shell commands and #tpl- blocks stay unwrapped" {
  local wd; wd="$(mk_tmpworkdir)"
  printf '## Run\n\n```bash\nmake test\n```\n\n### #tpl-dv — DV\n\n```yaml\nhandoff:\n  verdict: pass\n```\n' > "$wd/k.md"
  run python3 -I "$PLUGIN_ROOT/$WRAP_EX" --write "$wd/k.md"
  assert_success
  ! grep -q '^<' "$wd/k.md" || fail "a tag landed: $(cat "$wd/k.md")"
}

@test "wrap-sections: a qualified Constraints heading is wrapped, Example Interactions is not" {
  local wd; wd="$(mk_tmpworkdir)"
  printf '## Constraints (DO NOT)\n\n- a\n\n### Sub\n\n- b\n\n## Example Interactions\n\n- "x"\n' > "$wd/c.md"
  run python3 -I "$PLUGIN_ROOT/$WRAP_SEC" --write "$wd/c.md"
  assert_success
  grep -q '^<constraints>$' "$wd/c.md" || fail "no constraints tag"
  [ "$(grep -c '^</constraints>$' "$wd/c.md")" -eq 1 ] || fail "constraints not closed once"
  ! grep -q '^<examples>$' "$wd/c.md" || fail "Example Interactions was wrapped"
}
