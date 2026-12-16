---
name: code-comment-standard
---

# Code Documentation Standard

The binding rule for comments inside source files (inline `//` and `#`, doc `///`, `/** */` and
docstrings), in every language. DV writes to it, DR flags violations against it, DC aligns its
completion gate to it, and a compaction follows its procedure. Every rule below is a MUST or a MUST
NOT: none is a preference, and none is left to taste. No hook or script checks it; you apply it.

Scope: comments inside source files only. Documentation artifacts (README, ADRs, API reference,
DocC pages) must teach with examples and full rationale, and follow `agents/technical-writer.md`.

## The gate

The default is no comment. Before you write or keep a comment, answer one question:

> What does this comment tell a future reader that the code does not?

If the answer is "what the code does", do not write it. Try these first, in this order:

1. A better name for the variable, function or type.
2. A smaller function whose name states the step.
3. A type that carries the unit, range or invariant (`Duration`, a non-empty collection).

Write a comment only when none of these can carry the meaning. It then holds a keep-list item or a
role the name does not say, within the budgets below.

## Principle

A comment states the **contract** and the **non-obvious why**. It never states the **what**, which
the code already says, or the **history**, which git already keeps. Each fact has one home: a value
in the code or the asset catalog, a decision in an ADR, a change story in the PR. A comment that
copies a fact from its home drifts and then lies.

## Budgets

| Budget | Size | Allowed for |
|---|---|---|
| None | 0 lines | Any declaration whose name and signature already say what it does |
| Default | 1–3 lines; 1 is the norm | The role or contract of a type, function or non-obvious property |
| Contract block | Up to 8 summary lines, plus parameter, return and throw entries | Only content on the keep list. It may open with one role line; every other line is on the keep list |
| Inline `//` or `#` | 1 line | The why of one non-obvious literal, call order or workaround |
| Parameter, return, throw entries | 1 sentence each; 2 when the second holds a keep-list item | Only when the effect is not obvious from the signature |

A block over 3 lines is a finding unless every line after the role line is on the keep list. A
contract block over 8 summary lines is a finding: move the derivation to the ADR and keep its
reference.

## Rules

<rules>

### Keep list

These MUST stay when you write short or compact a comment. Never cut them:

1. The trust boundary and the threat it addresses (`Trust boundary: TB4`).
2. The fail-closed choice: what happens on bad, missing or refused input.
3. Known gaps: what the code does **not** protect against, and who owns that instead.
4. Ordering requirements: a call that must come first, middleware order, write-before-start.
5. Thread safety: the actor, lock or ownership contract, and every unchecked-`Sendable` or
   `unsafe` justification.
6. Log privacy: what is never logged, and why a value may be logged in clear.
7. Units, ranges and bounds that the type does not carry (`bytes`, `0.0–1.0`, `at most 255`).
8. ADR and decision references (`ADR 0035 D7`) and doc symbol links.
9. A usage sample only when the call order is itself the contract.

### Delete list: echo and noise

Each of these MUST be deleted. Each one is a review finding:

1. Name, type or value echo: `/// 16pt - Large body text` above `bodyLarge = 16`, `/** The label. */`
   above `label`, `# Max retries` above `MAX_RETRIES = 3`. A comment that mixes an echo with a role
   fact keeps only the role: `/// 26pt - Primary heading (H1)` becomes `/// Primary heading (H1).`
2. Enum-case or constant docs that repeat the case or constant name.
3. "Features:", "Usage:" and "Demonstrates:" lists, and layout descriptions, on views, components
   and helpers.
4. Commented-out code.
5. Step narration that restates the next line or block: `// Fetch the items`, `// Configure the
   view`, `// Loop over users`, `// Return the result`. A block that needs narration needs a smaller
   function with a clear name.

### Delete list: provenance and history

These MUST be deleted too:

6. History, change context and chat or agent context: "previously", "was", "now", "the fix is",
   "Updated to use …", "Changed to", "New:", "as requested", "as discussed", "per review",
   "per PR #n", "AI:", "Claude:", "agent:", and before/after narration. That record goes in the
   commit message and the PR.
7. Perishable measurements and current-state stamps: a measured timing, count or rate
   (`~20 min build`, `takes 3 s on CI`), and "currently", "for now", "today", "at the moment".
   State the durable fact instead: "the build is expensive", not "the build takes ~20 min". These
   words are a finding when they date the code or the project, not when they name a runtime state.
8. Caller or call-site lists. The compiler and "find usages" answer that.
9. Issue, ticket, `AC-n` and `REQ-n` IDs as provenance. Tag a function with an issue only where
   that issue changed its business logic.
### Delete list: design, audit and test noise

10. Design provenance: Figma board names, design-tool URLs, raw rgba or hex from a mockup.
11. Verification or audit logs, QA runbooks, and answers to review findings.
12. Any comment on a preview or story block: SwiftUI `#Preview`, Compose `@Preview`, a Storybook
    story, a snapshot fixture, a sample-data provider.
13. A doc comment on a test function. The test name, or a display name such as Swift
    `@Test("…")` or JUnit `@DisplayName`, says what the test checks. A one-line why on a
    non-obvious fixture value stays.

### Numbers that stay

A number stays when it cannot go stale without notice. These sit with keep item 7:

- A dated snapshot: `as of 2026-08, the store caps uploads at 4 GB`. The date shows its age.
- A restated adjacent literal: `runs over 5 min (300 s)` beside `300`. It changes with the code.
- A platform or protocol constant: `the comment size limit of the host (about 64 KB)`.
- A target or budget: `Target: 15 min per shard`. It is policy, not a measurement.
- Cited evidence with a link to the measurement. The link dates it.

### Never touch, and how to write

**Move** code with its comments. When you move, rename or refactor code, keep its comments unless
the change makes them wrong. Never drop an inherited why because its code moved.

**Never touch** a section marker (`// MARK:`, `#region`) except an exact duplicate line, a lint or
format directive (`// swiftlint:`, `# noqa`, `// eslint-disable`, `#pragma`), a file header, a
conditional-compilation line, a shebang, or a `TODO`/`FIXME` with an owner or a ticket.

**Write** short sentences (at most 25 words) and keep the articles. Wrap at the file's existing
width. Use section markers only in files with three or more logical sections.

Write the reason as a clause with a connective: "because", "so that", "to avoid", "which means". Do
not join a clipped phrase to its reason with a dash or a colon: `// batch here — avoids N+1`
becomes `// Batch here to avoid one query per row.`

</rules>

## Decision rules

<decision_rules>

Decide each comment by its content, in this order. The first row that matches wins.

| The comment holds | Action |
|---|---|
| Nothing the code does not already say (it fails the gate) | Delete it |
| An item from the delete list | Delete it, or keep only its role fact |
| A keep-list item | Keep it, in the fewest lines that keep its meaning |
| A derivation, a rejected alternative or measurement data | Move it to the ADR, `§ Decisions` or the PR; keep one line and the reference |
| A role or contract the name does not say | Keep it within the default budget |
| Anything else | Delete it |

</decision_rules>

## Doc block shape

The budget does not depend on the grammar. DocC `///`, TSDoc/JSDoc `@param`, KDoc `@param`, a
Python docstring `Args:` and Doxygen `\param` all take one short sentence per entry, and omit it
when the signature already says it. DocC spells the shape:

<example_of_doc_block_shape>

```swift
/// Posts the announcement only while VoiceOver is running.
///
/// - Parameters:
///   - message: The message to announce.
///   - delay: Optional delay before announcing, so the announcement lands
///     after view transitions complete.
```

</example_of_doc_block_shape>

### Shell

Shell has no doc syntax. A script header holds one purpose line and the invocation contract
(prerequisites, exit behaviour, re-run safety); a one-line why sits above a non-obvious literal:

```bash
#!/usr/bin/env bash
# prune-artifacts deletes build artifacts older than the retention window.
#
# Requires: find, date. Exits non-zero when the artifact root is absent.
# Safe to re-run; deletion is idempotent.

# Retry twice because the artifact store returns 502 on a cold cache.
fetch_manifest() { curl --retry 2 -fsSL "$1"; }
```

## Where rationale goes

| Content | Home |
|---|---|
| A security or architecture decision, its alternatives, its derivation | The repo's ADR (`corpflow:arch-decision`) or threat model; the source keeps the reference |
| A change summary, migration scope, design link | The PR description |
| An approach decision, DV verification evidence, an answer to a DR/SR finding | `.context/development-N.md § Decisions`; the source keeps one line of why at most |
| `AC-n` / `REQ-n` traceability | The PR and `.context/` stage artifacts |
| A design source (Figma board, rgba or hex) | The design spec / `.context/designs` (`corpflow:design-specs`) |
| A colour or token value | The asset catalog or the design-token type |
| An operational procedure ("if QA measures X, raise Y") | A `docs/` runbook or the QA checklist |

## Compacting existing code

Use this procedure when asked to shorten, clean up or compact comments in existing files.

1. **Scope.** Read every file in scope. List each comment block of 6+ lines and each name or value
   echo. Skip file headers and test code unless the request names them.
2. **Pass 1, long blocks.** Apply the decision rules to every line. Cut each block to the default
   budget, or to a contract block when every remaining line is on the keep list.
3. **Pass 2, echoes.** In every file in scope, delete each comment from the delete list, of any
   length.
4. **Parallel work.** Split the files by area. Give each agent this standard, its file list and
   one reviewed before/after diff as the reference. Agents edit comments only and do not commit.

### Verify and review

5. **Verify.** Every check MUST pass before the commit:
   - The diff is comment-only: every changed line is a comment or blank.
   - The project's formatter or linter passes. An empty block may need its placeholder comment
     (`// Tapped`); a formatter such as SwiftFormat `emptyBraces` fails without it.
   - The project builds.
6. **Review for over-cut.** Read each area's diff against the keep list. Restore every keep-list
   item a compaction removed. A lost known gap or ordering reason is a defect, not a saving.

## Self-check before you finish

Run this over every comment you wrote, kept or changed. Do not finish until each answer is "no":

1. Does it repeat the name, the type, the value or the body?
2. Does it narrate a step, or record change, chat or agent context?
3. Does it hold a measurement or a word ("currently", "for now") that will go stale?
4. Is it over 3 lines with a line, other than the opening role line, that is not on the keep list?
5. Is it a contract block over 8 summary lines?
6. Did a cut remove a trust boundary, fail-closed rule, known gap, ordering reason or thread-safety
   justification?
7. Does the diff change a line that is not a comment, when the task was to change comments only?

## Density

The rules above decide every comment by its content; there is no percentage target and no automated
check. A file that is about half prose almost always breaks the delete list or the default budget,
so the self-check finds it.

Match the file. Do not add a comment to a declaration only because its neighbours have one, and do
not cut a keep-list comment because its neighbours are bare.

## Examples

<examples>

### Contract block, compacted

Nine lines restate the decode path; four keep the trust boundary,
the default and the fail-closed rule. Before:

<example_of_compacted_contract_doc_comment>

```swift
/// Publishes the policy a provider starts with (ADR 0027 D2), the content filter and the
/// DNS proxy alike.
///
/// Trust boundary: TB4. The saved configuration is written by the app, but the
/// document still passes the bounded `SchemaCodec` decode and snapshot validation.
/// Only an absent document starts ``baseline``, an audit policy that allows every
/// flow, so turning a provider on before any policy exists never cuts the Mac off the
/// network. A document that is present but refused publishes nothing: the empty
/// store denies every flow, so a broken policy never switches enforcement off.
```

</example_of_compacted_contract_doc_comment>

### Contract block, after

<example_of_contract_block_2>

```swift
/// Publishes the start policy a provider begins with (ADR 0027 D2).
///
/// Trust boundary: TB4. The document still passes the bounded decode and snapshot validation. An
/// absent document starts ``baseline`` (audit, allows all), so enabling a provider before any policy
/// never cuts the network. A refused document publishes nothing: the empty store denies every flow.
```

</example_of_contract_block_2>

### Agent boilerplate, removed

A generated function body carries change context, step narration and a stamp. Before:

<example_of_agent_boilerplate>

```swift
func loadFeed() async throws -> [Post] {
    // Updated to use async/await instead of completion handlers
    // Fetch the posts from the API
    let posts = try await client.fetchPosts()
    // Filter out hidden posts (currently only drafts are hidden)
    let visible = posts.filter { !$0.isHidden }
    // Return the visible posts
    return visible
}
```

</example_of_agent_boilerplate>

After:

<example_of_agent_boilerplate_2>

```swift
func loadFeed() async throws -> [Post] {
    let posts = try await client.fetchPosts()
    return posts.filter { !$0.isHidden }
}
```

</example_of_agent_boilerplate_2>

The change context goes to the commit message. The step lines repeat the code. "Currently only
drafts" goes stale; if callers rely on what `isHidden` covers, that contract belongs on `isHidden`.

### Echo, deleted, and over-cut, repaired

The value and the name already say it: `/// 16pt - Large body text` above
`static let bodyLarge: CGFloat = 16` goes, and the declaration stays bare.

A compaction cut "These limits do not bound a client that sends slowly:
the reverse proxy still owns per-client limits and read timeouts" down to "The reverse proxy still
owns per-client limits". The known gap is on the keep list, so the full sentence comes back.

### Essay, cut

A ~35-line `///` on a navigation helper, with restart narrative, resolution order
and an issue tag, becomes:

<example_of_essay_doc_comment_cut_down>

```swift
/// Opens the skin map for a persisted analysis without running a camera
/// session, reconstruction, or network call.
/// - Parameter analysisID: The persisted analysis to display.
func openPersistedSkinMap(analysisID: AnalysisID) { … }
```

</example_of_essay_doc_comment_cut_down>

The why-narrative moves to the PR and `development-N.md § Decisions`; the issue tag goes, because
it is provenance, not a logic change.

### Other grammars

The same shape, the same fix:

- **TSDoc**: `useCartTotal (added in PR #812, refactored from the old getTotal helper)` plus
  `@param items The cart items.` becomes `/** Total in minor units; excludes shipping, quoted
  per-address at checkout. */`.
- **Shell**: 4 lines citing `DR-3 / AC-6`, the reviewer exchange and the staging measurement
  above `MAX_RETRIES=3` become `# Stop at 3 because later retries never recovered and only widened
  the partial-upload window.`

</examples>
