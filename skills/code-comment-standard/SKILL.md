---
name: code-comment-standard
description: Use ALWAYS before writing or editing a source or doc comment, in any language or context (worktask stages, direct edits, reviews, compaction). Binding rules: a write-time gate (no comment by default), keep and delete lists, self-check.
version: 0.2.0
---

# Code Comment Standard

> corpflow code-comment-standard (binding; no hook checks it). Gate: no comment by default; write one only when it tells the reader what the code cannot, after trying a better name, a smaller function or a type. State only the contract and the non-obvious WHY. Budgets: doc 1–3 lines; a contract block up to 8 lines for keep-list content only; inline one line. Keep list, never cut: trust boundary, fail-closed choice, known gaps, ordering, thread safety, log privacy, units, ADR refs. Delete list: echo, step narration, feature lists, commented-out code, history, chat or agent context, stale stamps ("currently"), caller lists, AC-/REQ-/issue or design provenance, comments on previews and test doc comments. Keep comments when code moves. Derivations go to the ADR or the PR. Run the self-check.

For the full rules and examples, read `skills/shared/code-documentation.md` (plugin root: `${CLAUDE_PLUGIN_ROOT}`, else per `skills/shared/plugin-root-resolution.md`).
