#!/usr/bin/env bash
# example-tags-lint.sh — sample fences and fixed-name sections must sit in the XML tags
# skills/shared/example-tags.md defines.
#
# Usage:
#   example-tags-lint.sh               # lint agents/ commands/ skills/ of this repo
#   example-tags-lint.sh --self-test   # prove each rejection on inline fixtures
#
# Exit codes: 0 clean; 1 a malformed tag, a poor name, an unwrapped sample or an
# unwrapped section; 2 usage error or python3 missing.
#
# CI / repo-maintenance helper only — never read by agents at runtime.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
here="$root/skills/shared/scripts"

command -v python3 >/dev/null 2>&1 || { echo "example-tags-lint: python3 not found" >&2; exit 2; }

ex() { python3 -I "$here/wrap-examples.py" "$@"; }
sec() { python3 -I "$here/wrap-sections.py" "$@"; }

# Expect `accept` or `reject` from `<tool> <mode> <file>`; the last argument names the case.
expect() {
  local want="$1" tool="$2" mode="$3" file="$4" what="$5"
  if "$tool" "$mode" "$file" >/dev/null 2>&1; then
    [ "$want" = accept ] || { echo "example-tags-lint: self-test FAILED ($what accepted)"; exit 1; }
  else
    [ "$want" = reject ] || { echo "example-tags-lint: self-test FAILED ($what rejected)"; exit 1; }
  fi
}

self_test() {
  local t
  t="$(mktemp -d "${TMPDIR:-/tmp}/example-tags-XXXXXX")"
  # shellcheck disable=SC2064  # expand now: $t is local and gone by EXIT time
  trap "rm -rf '$t'" EXIT
  printf '<example_of_load_data>\n\n```swift\nlet x = 1\n```\n\n</example_of_load_data>\n' > "$t/ok.md"
  printf '<example_of_load_data>\n\n```swift\nlet x = 1\n```\n\n</bad_example_of_load_data>\n' > "$t/mismatch.md"
  printf '<example_of_avoid_x_y>\n\n```swift\nlet x = 1\n```\n\n</example_of_avoid_x_y>\n' > "$t/neg.md"
  printf '<example_of_sample>\n\n```swift\nlet x = 1\n```\n\n</example_of_sample>\n' > "$t/generic.md"
  printf '<example_of_loop>\n\n```swift\nlet x = 1\n```\n\n</example_of_loop>\n' > "$t/oneword.md"
  printf '<example_of_a4_detect_park>\n\n```swift\nlet x = 1\n```\n\n</example_of_a4_detect_park>\n' > "$t/step.md"
  printf '<example_of_load_data>\n\n```swift\n// BAD: blocks main\nlet d = 1\n```\n\n</example_of_load_data>\n' > "$t/kind.md"
  printf '<handoff_template>\n\n```yaml\nhandoff:\n  verdict: pass\n```\n\n</handoff_template>\n' > "$t/handoff.md"
  printf '1. Step\n\n    ```swift\n    let x = 1\n    ```\n' > "$t/indented.md"
  printf '## Rules\n\n<rules>\n\n- a\n\n</guardrails>\n' > "$t/secmismatch.md"
  printf '## Constraints (DO NOT)\n\n- a\n' > "$t/secopen.md"
  expect accept ex --lint "$t/ok.md" "valid sample"
  expect accept ex --lint "$t/handoff.md" "handoff template"
  expect reject ex --lint "$t/mismatch.md" "mismatched close tag"
  expect reject ex --lint "$t/neg.md" "negation-leading name"
  expect reject ex --lint "$t/generic.md" "generic name"
  expect reject ex --lint "$t/oneword.md" "one-word name"
  expect reject ex --lint "$t/step.md" "step-label name"
  expect reject ex --lint "$t/kind.md" "bad-marked sample with a neutral tag"
  expect reject ex --check "$t/indented.md" "indented unwrapped fence"
  expect reject sec --lint "$t/secmismatch.md" "section tag mismatch"
  expect reject sec --check "$t/secopen.md" "unwrapped constraints section"
  echo "example-tags-lint: self-test OK"
}

case "${1:-}" in
  --self-test) self_test; exit 0 ;;
  "") ;;
  *) echo "usage: example-tags-lint.sh [--self-test]" >&2; exit 2 ;;
esac

cd "$root"
ex --lint
sec --lint
sec --check >/dev/null || {
  echo "example-tags-lint: unwrapped sections; run: python3 skills/shared/scripts/wrap-sections.py --write"; exit 1; }
ex --check >/dev/null || {
  echo "example-tags-lint: unwrapped samples; run: python3 skills/shared/scripts/wrap-examples.py --write"; exit 1; }
