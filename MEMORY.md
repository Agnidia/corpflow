# corpflow Plugin Memory

Repository-tracked memory (lean rolling format). Narratives live in git history, `CHANGELOG.md`, and the CC band files indexed below. Release tooling reads the `Plugin version:` line; keep its format. Hard cap ~5KB; Release History keeps 12 rows.

## Version Tracking

- Plugin version: **4.3.0** (2026-12-25; `decision-delegate` row in `CORPFLOW.md § Models`.)
- Claude Code min required: **2.1.357** (5.6 defaults, `earlier_results`, `-p` prompt-build exit 1; `engines` enforces it)
- Claude Code latest integrated band: **2.1.345→2.1.357**

## CC Feature Band Index

Canonical band files live in the authoritative memory directory (`~/.claude/projects/<slug>/memory/`).

| Band | Canonical file | Plugin release |
|------|----------------|----------------|
| 2.1.345→2.1.357 | cc-features-2.1.345-357.md | v4.2.1 (Opus/Sonnet 5.6 repin, concurrency 64, empty-success promote fix; min CC → 2.1.357) |
| 2.1.323→2.1.341 | cc-features-2.1.323-341.md | v4.1.5 held (lost/expired/paged reattach rows, engines + optionalDependencies, compaction attribution; min CC → 2.1.341) |
| 2.1.317→2.1.322 | cc-features-2.1.317-322.md | v4.1.5 (refused-report row, backgrounded-test gate; min CC → 2.1.322) |
| 2.1.304→2.1.316 | cc-features-2.1.304-316.md | v4.1.4 held (startup_failed, effort_cap; min CC → 2.1.316) |
| 2.1.295→2.1.303 | cc-features-2.1.295-303.md (draft in .context/; sync pending) | v4.1.3 (dispatch controls, hook failure blocking; min CC → 2.1.303; 297/298 unpublished) |
| 2.1.293→2.1.294 | cc-features-2.1.293-294.md | v4.1.1 develop (Haiku 5.5 rates, DC repin; min CC → 2.1.294) |
| 2.1.285→2.1.292 | cc-features-2.1.285-292.md | v4.1.1 develop (in-process Agent effort, Task→Agent, held reattach; min CC → 2.1.292) |
| 2.1.281→2.1.284 | cc-features-2.1.281-284.md | v4.1.0 develop (Sonnet 5.5 repin, mid-pattern :* preflight; min CC → 2.1.284) |
| 2.1.271→2.1.280 | cc-features-2.1.271-280.md | v4.0.32 develop (Opus 5.5 default, TaskOutput removal; min CC → 2.1.280) |
| 2.1.252→2.1.270 | cc-features-2.1.252-270.md | v4.0.32 develop (queued reattach, SessionEnd timeout; min CC → 2.1.270) |
| 2.1.234→2.1.251 | cc-features-2.1.234-251.md | v4.0.27 (delivery-checked reattach, PreModelSwitch gate) |
| 2.1.221→2.1.233 | cc-features-2.1.221-233.md | v4.0.15 (Todo-tool removal → state ledger) |
| 2.1.216→2.1.220 | cc-features-2.1.216-220.md | v3.37.0 (nesting depth 3; Opus 5 default) |
| 2.1.210→2.1.215 | cc-features-2.1.210-215.md | v3.35.0 (MCP auto-background, spawn cap) |
| 2.1.203→2.1.209 | cc-features-2.1.203-209.md | v3.34.0 (background-agent/worktree stabilization) |
| 2.1.185→2.1.202 | cc-features-2.1.185-202.md | v3.30.0 (background-default dispatch, Sonnet 5) |
| 2.1.176→2.1.183 | cc-features-2.1.176-183.md | v3.24.0 (agent-teams API) |
| 2.1.171→2.1.175 | cc-features-2.1.171-175.md | v3.17.0 (nested sub-agents) |
| 2.1.166→2.1.170 | cc-features-2.1.166-170.md | v3.13.0 (Fable 5) |

> Rows before 2.1.166 are trimmed (see git history). Band files before 2.1.221 are missing from disk (likely the CC 2.1.228 memory-folder cleanup bug); rows kept as the record.

## Release History (last 12, newest first)

- 2026-12-25: v4.3.0 — `CORPFLOW.md § Models` row `decision-delegate` (default opus/xhigh) replaces the Fable delegate and the one-rung resolver bump; folds untagged 4.2.2 (haiku takes effort, `none` transport removed). MINOR: new setting, changed default.
- 2026-12-23: v4.2.1 — Claude Code 2.1.357 update (40 files, Opus/Sonnet 5.6 repin incl. benchmark, concurrency 64, promote-hook empty-success fix; min CC 2.1.357).
- 2026-12-10: v4.2.0 — samples, handoff blocks and 5 section types wrapped in XML tags (`skills/shared/example-tags.md`, `example-tags-lint.sh`); `<untrusted_input>` at 3 prompt sites; folds held 4.1.5. MINOR: repo-wide convention, 3 tools, fatal lint.
- 2026-12-10: v4.1.5 — Claude Code 2.1.341 update (22 files, lost/expired/paged reattach rows, engines + optionalDependencies; min CC 2.1.341; version held).
- 2026-11-10: v4.1.5 — Claude Code 2.1.322 update (27 files, refused-report row, backgrounded-test gate fix; min CC 2.1.322).
- 2026-11-02: v4.1.4 — Claude Code 2.1.316 update (startup_failed, effort_cap, unique-name resume; min CC 2.1.316; version held).
- 2026-11-01: v4.1.4 — hide Codex adapter skills from the Claude Code `/` menu (`user-invocable: false`).
- 2026-10-19: v4.1.3 — Claude Code 2.1.303 update (28 files, dispatch controls, hook enforcement; min CC 2.1.303).
- 2026-10-19: v4.1.3 — worktask orchestration, evidence validation, and sibling contract fixes.
- 2026-10-18: v4.1.2 — suite green (#483, #488), cli-fallback font fix, igrsoft→agnidia marketplace rename.
- 2026-10-08: v4.1.1 (develop) — Claude Code 2.1.294 update (17 files, min CC → 2.1.294, Haiku 5.5 rates, benchmark DC repin).
- 2026-10-06: v4.1.1 (develop) — Claude Code 2.1.292 update (75 files, min CC → 2.1.292, `agent-param` effort, headless opt-in, Task→Agent gate fix).
