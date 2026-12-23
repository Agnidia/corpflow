# FN pre-PR check details

Read by the FN validator battery in `agents/project-manager.md § FN Stage` when a check blocks or
warns, when FN needs the issue number, when a `visual_evidence_degraded` row is present, and when
a pipeline defect repeats. A clean FN run does not need
this file.

## `base-sanity` specifics

- **Blocks** when the PR file count is over 3x the ledger's **and** over 20 files larger — the
  signature of a base this work never forked from. `continuity` cannot see this: a stacked branch
  still contains its base.
- **Git evidence caps the ledger**: with a fork candidate other than the base, the count compared
  is min(ledger, committed since the candidate + dirty). A candidate that IS the base warns
  `fork_confirms_base` and exits 0.
- **Degrades, never false-blocks**: no `jq`, no work tree, an unresolved, unresolvable or
  fork-point-inferred base, empty `facts.files_modified`, unreadable diff — each warns with its own
  `base_sanity` result token and exits 0. `ahead > 25` warns.
- **One sanctioned downgrade**: `FN_BASE_SANITY_OVERRIDE` set to anything but empty/`0`/`false`/`no`
  turns the fail arm into a warning and writes a `base_sanity` `result: "override"` row naming both
  counts. No second bypass path exists.

## `pr-body` specifics

- **Sanitises the body in place** via `publish-pl-issue.sh`'s own `sanitise_body` rules, so no
  working-folder path reaches a published PR. Pre-sanitise snapshot:
  `.context/logs/pr-body-<run_index>.presanitise.md`.
- Requires a `Test plan` heading (ATX, any level, case-insensitive).
- On a `requires_screenshots` run, requires the CURRENT run index's `visual_evidence_pr_emitted`
  row and — when it reports `result: "ok"` — a `## Visual evidence` section. A `skipped` row
  legitimately produced nothing, so no section is required.
- **Reads back** via `pr-body-lint.sh` (warn-only): local-path leaks including inside code spans,
  an empty `Visual evidence` section, non-https image refs, missing sections. Warnings never
  change the verdict — report them, do not act on them.

## Issue resolution (ranked, first match wins)

1. `state.json` → `.metadata.github_issue_url`, trailing integer of `/issues/<N>` (written by
   `publish-pl-issue.sh` on the run that CREATED the issue — NOT `facts.github_issue_url`).
2. `.context/gh-issue.json` → `.url` (trailing integer) or `.number`, the run-independent
   context ↔ issue anchor. **Authoritative on a follow-up run**, where `state.json` was re-seeded
   and no longer carries the URL (`skills/gh-issue-dedup`).
3. PL0 task `metadata.github_issue_number` (megatask per-issue mode).
4. Branch parse `<type>/<NNN>-<slug>`, or the first `#NNN` in `git log --oneline -n 5`.

## Degraded visual evidence — report it

`visual_evidence_pr_emitted` reports `ok` whether or not an image embedded, so it cannot tell you
the reader got nothing. The signal for that is a separate `visual_evidence_degraded` row carrying
`captured`, `embedded`, `reason`. Whenever present, state it in the FN summary — e.g.
`⚠ 6 captures taken, 0 reached the PR (reason=probe_timeout)`. Never report success while the
evidence is invisible; `probe_timeout`/`token_invalid` is resolved by exporting
`GH_SESSION_TOKEN`.

## Recurring-defect escalation

A pre-existing pipeline-infrastructure defect reproducing 3+ times inside one worktask is a
standing hazard, not a deferral: file it high-priority / next-sprint, and record the reproduction
count and the stages that hit it in the issue body — the count is the priority signal.
