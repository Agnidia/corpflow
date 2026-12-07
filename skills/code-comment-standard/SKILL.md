---
name: code-comment-standard
description: Use when writing, editing, reviewing or compacting source or doc comments in any context — worktask stages, direct edits, reviews, remediation. Binding rules: contract and non-obvious WHY only; keep and delete lists; self-check.
version: 0.2.0
---

# Code Comment Standard

> corpflow code-comment-standard (binding; no hook or gate checks it): comment the contract and the non-obvious WHY only. Budgets: nothing when the name says it; doc 1–3 lines; a contract block of up to 8 lines only for keep-list content; inline one line. Keep list, never cut: trust boundary, fail-closed choice, known gaps, ordering, thread safety, log privacy, units, ADR references. Delete list: name/type/value echo, "Features:"/"Usage:" lists, commented-out code, history, caller lists, AC-/REQ-/issue or design provenance, comments on previews. Derivations go to the ADR, § Decisions or the PR. Run the self-check before you finish.

For the budgets table, decision rules, compaction procedure, self-check and BEFORE→AFTER examples, read `skills/shared/code-documentation.md` (plugin root: `${CLAUDE_PLUGIN_ROOT}` if available, else resolve per `skills/shared/plugin-root-resolution.md`).
