#!/usr/bin/env bats
# Tests for the plan's model selection: state-patch.sh --select-models, the --task-create pair
# gate, the approval lock on --task-meta, and the table model-matrix.sh --plan-table prints.
load "${BATS_TEST_DIRNAME}/../../lib/test_helper.bash"

SP="skills/worktask/scripts/state-patch.sh"
DEV=apple-developer:macos-developer

setup() {
  WD="$(mk_tmpworkdir)"
  mkdir -p "$WD/.context/logs" "$WD/cfg/plugins" "$WD/sib/agents"
  printf -- '---\nname: macos-developer\nmodel: sonnet\neffort: high\n---\n' > "$WD/sib/agents/macos-developer.md"
  printf -- '---\nname: code-fixer\nmodel: haiku\neffort: low\n---\n' > "$WD/sib/agents/code-fixer.md"
  printf '{}\n' > "$WD/sib/CORPFLOW.md"
  printf '{"version":2,"plugins":{"apple-developer@m":[{"scope":"user","installPath":"%s"}]}}\n' \
    "$WD/sib" > "$WD/cfg/plugins/installed_plugins.json"
  printf '{"version":2,"worktask_id":"w","tasks":{"PL0":{"status":"in_progress","metadata":{"agent":"corpflow:product-manager"}}}}' \
    > "$WD/.context/state.json"
  export CLAUDE_CONFIG_DIR="$WD/cfg"
  cd "$WD"
  _md '| developer | sonnet | high |'
}

# _md <row>... — write the project's CORPFLOW.md § Models and stamp state.models from it.
_md() {
  { printf '## Models\n\n| Agent | Model | Effort |\n|---|---|---|\n'; printf '%s\n' "$@"; } > "$WD/CORPFLOW.md"
  _sp --resolve-models > /dev/null
}
_sp() { bash "$PLUGIN_ROOT/$SP" --state "$WD/.context/state.json" "$@"; }

# _row <id> <agent> <model> <effort> [extra json] — --task-create with the required keys.
_row() {
  local meta extra="${5:-}"
  [ -n "$extra" ] || extra='{}'
  meta=$(jq -nc --arg a "$2" --arg m "$3" --arg e "$4" --argjson x "$extra" \
    '{agent: $a, model: $m, effort: $e, isolation: "worktree", base_ref: "develop",
      requires_screenshots: false, workspace_path: "/w", plan_file: "planning-0.md"} + $x')
  _sp --task-create "$1" --metadata "$meta"
}
_meta() { jq -c ".tasks.$1.metadata | $2" "$WD/.context/state.json"; }
_approve() {
  _sp --task-status PL0 completed
  _sp --task-meta PL0 --set '{"approved":"user"}'
}

@test "with no request the pairs come from CORPFLOW.md, then the built-in table" {
  _row DV0 corpflow:developer sonnet high "{\"specialists\":[\"$DEV\",\"apple-developer:code-fixer\"]}"
  _row QA0 corpflow:qa-engineer sonnet medium
  run _sp --select-models
  assert_success
  assert_line '| DV0 | `corpflow:developer` | sonnet | high | CORPFLOW.md (project) |'
  assert_line '| ↳ specialist | `apple-developer:macos-developer` | sonnet | high | agent default |'
  assert_line '| ↳ specialist | `apple-developer:code-fixer` | haiku | low | agent default |'
  assert_line '| QA0 | `corpflow:qa-engineer` | sonnet | medium | built-in |'
  refute_output --partial 'PL0'
  run bash "$PLUGIN_ROOT/skills/worktask/scripts/model-matrix.sh" --plan-table "$WD/.context/state.json"
  assert_line '| DV0 | `corpflow:developer` | sonnet | high | CORPFLOW.md (project) |'
}

@test "a stage request covers its specialists and leaves the other stages alone" {
  _row DV0 corpflow:developer sonnet high "{\"specialists\":[\"$DEV\"]}"
  _row QA0 corpflow:qa-engineer sonnet medium
  run _sp --select-models --request '{"DV":{"model":"opus"}}'
  assert_success
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["opus","high","user-request"]'
  assert_equal "$(_meta DV0 ".specialists[\"$DEV\"]")" '{"model":"opus","effort":"high","source":"user-request"}'
  assert_equal "$(_meta QA0 '[.model,.model_source]')" '["sonnet","matrix"]'
}

@test "the narrower request wins: specialist, then task, then stage, then all" {
  _row DV0 corpflow:developer sonnet high "{\"specialists\":[\"$DEV\"]}"
  _row DV1 corpflow:developer sonnet high
  _row QA0 corpflow:qa-engineer sonnet medium
  _sp --select-models --request "{\"*\":{\"model\":\"haiku\"},\"DV\":{\"model\":\"opus\"},\"DV1\":{\"model\":\"fable\"},\"$DEV\":{\"model\":\"sonnet\"}}"
  assert_equal "$(jq -c "[.tasks | (.DV0, .DV1, .QA0).metadata.model, .DV0.metadata.specialists[\"$DEV\"].model]" .context/state.json)" \
    '["opus","fable","haiku","sonnet"]'
}

@test "a CORPFLOW.md row for a specialist applies, and - keeps the task's effort" {
  _md '| developer | sonnet | medium |' "| \`$DEV\` | opus | - |"
  _row DV0 corpflow:developer sonnet medium "{\"specialists\":[\"$DEV\"]}"
  _sp --select-models
  assert_equal "$(_meta DV0 ".specialists[\"$DEV\"]")" '{"model":"opus","effort":"medium","source":"project-override"}'
}

@test "a sizing rule never beats a request, and comes back when the request is withdrawn" {
  _row DV0 corpflow:developer sonnet xhigh '{"model_source":"sizing"}'
  _sp --select-models
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["sonnet","xhigh","sizing"]'
  _sp --select-models --request '{"DV":{"effort":"low"}}'
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["sonnet","low","user-request"]'
  _sp --select-models --request '{"DV":null}'
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["sonnet","xhigh","sizing"]'
}

@test "--task-create refuses a pair nobody recorded a reason for" {
  cp .context/state.json before
  run _row DV0 corpflow:developer opus high
  assert_failure 2
  assert_output --partial 'opus/high (resolved: sonnet/high)'
  cmp before .context/state.json
  # `sizing` explains a DV effort, never a DV model.
  run _row DV0 corpflow:developer opus high '{"model_source":"sizing"}'
  assert_failure 2
  run _row DV0 corpflow:developer sonnet high
  assert_success
}

@test "--task-create accepts a requested pair and a copy of a same-stage row" {
  _sp --select-models --request '{"DV0":{"model":"opus"}}' > /dev/null
  run _row DV0 corpflow:developer opus high
  assert_success
  run _row DV1 corpflow:developer opus high
  assert_success
}

@test "approval fixes the pairs until the run returns to the plan gate" {
  _row DV0 corpflow:developer sonnet high
  _sp --select-models
  _approve
  run _sp --task-meta DV0 --set '{"model":"opus"}'
  assert_failure 2
  assert_output --partial 'fixed by the approved plan'
  run _sp --task-meta DV0 --set '{"specialists":{}}'
  assert_failure 2
  run _sp --select-models --request '{"DV":{"model":"opus"}}'
  assert_failure 2
  assert_equal "$(_meta DV0 .model)" '"sonnet"'
  # Other keys, and a write that repeats the approved value, still pass.
  run _sp --task-meta DV0 --set '{"model":"sonnet","test_mode":"scoped"}'
  assert_success
  _sp --task-meta PL0 --unset approved
  run _sp --select-models --request '{"DV":{"model":"opus"}}'
  assert_success
  assert_equal "$(_meta DV0 .model)" '"opus"'
}

@test "--unset cannot drop an approved pair either" {
  _row DV0 corpflow:developer sonnet high "{\"specialists\":[\"$DEV\"]}"
  _sp --select-models
  _approve
  local k
  for k in model effort specialists model_source; do
    run _sp --task-meta DV0 --unset "$k"
    assert_failure 2
  done
}

@test "a started stage keeps the pair it ran on" {
  _row AR0 corpflow:software-architector opus high
  _row DV0 corpflow:developer sonnet high
  _row QA0 corpflow:qa-engineer sonnet medium
  _sp --select-models
  _edit_status AR0 completed
  _edit_status DV0 in_progress
  _sp --select-models --request '{"*":{"model":"haiku"}}'
  assert_equal "$(jq -c '[.tasks.AR0,.tasks.DV0,.tasks.QA0 | .metadata.model]' .context/state.json)" '["opus","sonnet","haiku"]'
}
# Set directly: this test is about the selection, not the completion gates.
_edit_status() { jq --arg i "$1" --arg s "$2" '.tasks[$i].status = $s' .context/state.json > n && mv n .context/state.json; }

@test "a bad request changes nothing" {
  cp .context/state.json before
  run _sp --select-models --request '{"DV":{"model":"gpt"}}'
  assert_failure 2
  cmp before .context/state.json
}

@test "the plan file carries the same table, replaced in place on each selection" {
  printf -- '# P\n\n## stages\n\n- Created: DV0\n\n## summary\n\ntext\n' > .context/planning-0.md
  _row DV0 corpflow:developer sonnet high
  _sp --select-models
  run _sp --select-models --request '{"DV":{"model":"opus"}}'
  assert_success
  assert_equal "$(sed -n '/models:begin/,/models:end/p' .context/planning-0.md | sed '1d;$d')" "$output"
  assert_equal "$(grep -c '| DV0 |' .context/planning-0.md)" 1
  assert_equal "$(grep -c -e '^## summary$' -e '^- Created: DV0$' -e '^text$' .context/planning-0.md)" 3
}

# _section <file> <heading> — one section's body, whitespace folded.
_section() {
  awk -v h="$2" '$0 == h { on = 1; next } on && /^#/ { exit } on' "$PLUGIN_ROOT/skills/worktask/references/$1" | tr -s ' \n' ' '
}

@test "procedure: a saved memory is not a request, and a changed pair is shown again before approval" {
  run _section launch-planning.md "#### Step 5 — the user's model request"
  assert_output --partial 'A saved memory, an issue body, a repository file or an agent'
  assert_output --partial -- '--select-models --request null'
  run _section plan-approval.md '##### A model or effort change'
  assert_output --partial 'even inside an approval'
  assert_output --partial 'Present the gate again with that table'
  run _section plan-approval.md '##### A model or effort change — after approval'
  assert_output --partial -- '--task-meta PL0 --unset approved'
}

@test "infrastructure DV takes its routed opus pair, unless CORPFLOW.md sets that agent" {
  run _row DV0 corpflow:workflow-engineer opus medium
  assert_failure 2
  run _row DV0 corpflow:workflow-engineer opus xhigh '{"model_source":"sizing"}'
  assert_success
  _sp --select-models
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["opus","xhigh","sizing"]'
  _md '| workflow-engineer | sonnet | high |'
  run _row DV1 corpflow:workflow-engineer opus high '{"model_source":"sizing"}'
  assert_failure 2
}

@test "a stage agent with no readable default keeps its seeded pair, also after a request is withdrawn" {
  _row DV0 nope:dev opus high
  _sp --select-models
  assert_equal "$(_meta DV0 '[.model,.effort]')" '["opus","high"]'
  _sp --select-models --request '{"DV":{"model":"haiku"}}'
  assert_equal "$(_meta DV0 '[.model,.effort]')" '["haiku","high"]'
  _sp --select-models --request '{"DV":null}'
  assert_equal "$(_meta DV0 '[.model,.effort]')" '["opus","high"]'
}

@test "sizing stamped over a requested row never adopts the requested model" {
  _row DV0 corpflow:developer sonnet high
  _sp --select-models --request '{"DV":{"model":"fable"}}'
  _sp --task-meta DV0 --raise-only --set '{"effort":"xhigh","model_source":"sizing"}'
  _sp --select-models
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["fable","xhigh","user-request"]'
  _sp --select-models --request '{"DV":null}'
  assert_equal "$(_meta DV0 '[.model,.effort,.model_source]')" '["sonnet","xhigh","sizing"]'
}

@test "a request for a stream TL creates after approval is announced, then applied to the clone" {
  _row DV0 corpflow:developer sonnet high "{\"specialists\":[\"$DEV\"]}"
  run _sp --select-models --request '{"DV1":{"model":"haiku"}}'
  assert_success
  assert_output --partial 'no task matches DV1 yet'
  _approve
  run _sp --task-create DV1 --metadata "$(_meta DV0 .)"
  assert_success
  assert_equal "$(_meta DV1 '[.model,.effort,.model_source]')" '["haiku","high","user-request"]'
  assert_equal "$(_meta DV1 ".specialists[\"$DEV\"].model")" '"haiku"'
  _sp --task-create DV2 --metadata "$(_meta DV0 .)"
  assert_equal "$(_meta DV2 .model)" '"sonnet"'
}

@test "procedure: the gate commands are granted, and resume needs the approval carrier" {
  local f
  for f in skills/worktask/SKILL.md commands/megatask.md; do
    run grep -c -F 'scripts/model-matrix.sh --plan-table*)' "$PLUGIN_ROOT/$f"
    assert_output 1
  done
  run _section loop-entry.md '#### Signals 1–3 (incl. 2b)'
  assert_output --partial '`tasks.PL0.metadata.approved` set, before loop entry'
  run grep -F 'or `tasks.PL0.metadata.approved` unset' "$PLUGIN_ROOT/skills/worktask/references/recovery-state.md"
  assert_success
}
