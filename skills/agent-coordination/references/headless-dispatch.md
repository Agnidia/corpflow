# Headless Dispatch — `claude agents` Flag Bridge

The contract mapping `task.metadata` to `claude -p --agent` CLI flags, for external orchestrators (CI runners, batch schedulers, the user's shell, and the corpflow orchestrator's own headless route) invoking a worktask stage outside the in-process `Agent()` path.

The corpflow orchestrator dispatches every stage in-process via `Agent({ subagent_type, model, effort, prompt })` by default; the other flags below are honoured only by a CLI dispatch. PL0 populates the fields anyway, so every dispatcher — in-process or CLI — reads one source of truth.

## Translation Table

| `task.metadata` key | CLI flag | Type | Honoured in-process? | Stage examples |
| --- | --- | --- | --- | --- |
| `agent` | `--agent <name>` | string | N/A (in-process uses `Agent({subagent_type})`) | overrides the session's `settings.json` `agent` default; e.g. force `corpflow:developer` for a one-shot run |
| `--all` (listing flag, not a `metadata` key) | `claude agents --all` | bool | N/A (listing only) | includes **completed** sessions in `claude agents [--json]` output; pair with `state` to tell `done` apart from `running`/`blocked` |

### Translation table — model & effort

#### Model assignment

| `task.metadata` key | CLI flag | Type | Honoured in-process? | Stage examples |
| --- | --- | --- | --- | --- |
| `model` | `--model <alias>` | string | **Yes** (passed to `Agent()`) | DV→`opus`; QA/FN→`sonnet` |

A managed `availableModels` allowlist also constrains subagent overrides, and `enforceAvailableModels` the Default model, so a requested id may silently resolve to another. Benchmark-parity snapshots use pinned ids (§ Alias note); audit rather than assume.

#### Effort tier assignment

| `task.metadata` key | CLI flag | Type | Honoured in-process? | Stage examples |
| --- | --- | --- | --- | --- |
| `effort` | `--effort <tier>` | `low\|medium\|high\|xhigh\|max` | **Yes** (`Agent` `effort`) | DV complex→`xhigh`; DR→`high`; FN→`medium`; RE→`low` |

`claude agents --effort` also accepts `ultracode`, which is not a plugin `metadata.effort` tier; the plugin enum stays `low/medium/high/xhigh/max`. In `/effort`, Ultracode is its own toggle (Tab, or `/effort ultracode [on|off]`) that does not force `xhigh` and stays on at any level, so an operator who has it on still runs the tier the stage passes. A managed or user `maxEffortLevel` caps effort on every provider — a tier pinned above the cap runs at the cap with no error.

#### Effort route and transport

The route decision lives in `skills/worktask/scripts/effort-route.sh` (architecture-1.md ADR-3). The default is in-process, with the tier on the `Agent` tool's `effort` parameter. This CLI surface is the opt-in: `CORPFLOW_HEADLESS_ROUTE=on` sends every non-haiku stage headless. `--effort` outranks the agent's own `effort:` frontmatter here too. `effort_transport` names the surface that applied the tier: `agent-param` (in-process, including the fallback after a headless `warn`), `dispatch-flag` (this CLI surface), `frontmatter` (no `effort` passed: an unstamped row) or `none` (haiku). `skills/worktask/references/workflow.md § Step C.0a` is the one canonical table.

### Translation table — permission, workspace & MCP

| `task.metadata` key | CLI flag | Type | Honoured in-process? | Stage examples |
| --- | --- | --- | --- | --- |
| `permission_mode` | `--permission-mode <mode>` | `default\|acceptEdits\|plan\|bypassPermissions` | **Yes — audited** (§ Permission-Mode Pinning) | SR/FN→`default`; DV under `--auto=[plan]`→`bypassPermissions`. The CLI's choices are `acceptEdits\|auto\|bypassPermissions\|manual\|dontAsk\|plan`, with no `default`: pass plugin `default` as `manual`. `auto` and `dontAsk` are CLI-only values, not plugin `metadata.permission_mode` tiers |
| `workspace_path` | `--cwd <path>` | string | N/A (in-process inherits parent cwd) | megatask tracks → per-issue worktree |
| `add_dirs` (array) | repeated `--add-dir <path>` | string[] | N/A | cross-repo work, monorepo siblings |
| `mcp_config_path` | `--mcp-config <path>` | string | N/A | scoped MCP set per dispatch |

### Translation table — plugins, skip-permissions & settings

| `task.metadata` key | CLI flag | Type | Honoured in-process? | Stage examples |
| --- | --- | --- | --- | --- |
| `plugin_dir_overrides` (array) | repeated `--plugin-dir <path>` | string[] | N/A | local plugin development; a path may name a folder of plugins, and each child folder with a manifest loads |
| `dangerously_skip_permissions` | `--dangerously-skip-permissions` | bool | Advisory; orchestrator may refuse | CI batch only, with a deny-list in `settings.json` |
| `settings_path` | `--settings <path>` | string | N/A | provider / org config swap |

### Translation table — compaction and retry

The optional fields in `skills/worktask/references/contracts/ledger-streams.md § Compaction and retry controls` are enforced headless controls, not advisory hints.
`headless-dispatch.sh` accepts matching hyphenated arguments, such as `--auto-compact-window 200000` and `--retry-watchdog true`.
Explicit arguments override ledger values; otherwise the child inherits runtime defaults and its existing environment.
A configured compaction window also pins the child environment, so an inherited window cannot defeat the task setting.
Environment overrides apply only to the child, including a resumed child. No parent or sibling environment changes.

Pass the complete metadata object to `effort-route.sh --dispatch-controls`. Configured controls require `CORPFLOW_HEADLESS_ROUTE=on`, including haiku stages.
Configured controls forbid an in-process fallback. Codex routes without an equivalent transport must refuse before spawning.

#### Runtime compaction precedence

`autoCompactWindow` in agent frontmatter or `--agents` definitions accepts integer token counts from 100000 to 1000000.
An inherited positive `CLAUDE_CODE_AUTO_COMPACT_WINDOW` caps that frontmatter field: a lower frontmatter value wins, and a higher one is ignored. Fork agents ignore that field; do not substitute a fork for a configured stage.

### Advisory vs audited legend

"Advisory" = recorded on the task and read by external dispatchers, but the in-process `Agent()` tool has no equivalent parameter. "Audited" = the orchestrator writes an `audit.jsonl` line when the field is set, though it cannot enforce the mode on an `Agent()` child.

## Per-Stage Recommended Flag Sets

One canonical invocation; substitute the per-stage row plus concrete IDs from `task.metadata` at call time. `claude agents run` is not a subcommand and there is no top-level `--cwd` (§ Dispatch surface drift), so the real recipe `cd`s into the worktree first and dispatches through the top-level print-mode surface — re-derived and implemented in `skills/worktask/scripts/headless-dispatch.sh`, which validates every field against a closed allowlist before building this argv array. The tier is carried by `--effort` alone, and `WORKSPACE_ROOT` names the orchestrator's ledger root, never the worktree the child's cwd points at:

### Print-mode invocation

```bash
cd "$WORKTREE" && WORKSPACE_ROOT="$LEDGER_ROOT" \
  claude -p --agent "$AGENT" --model "$MODEL" --effort "$EFFORT" \
  --permission-mode "$MODE" --permission-prompts none \
  --output-format stream-json --verbose < "$PROMPT"
```

`--permission-prompts none` denies instead of hanging on anything that would otherwise prompt. Never `--bg` (it auto-commits and opens a draft PR, racing the FN gate) and never `--dangerously-skip-permissions`/`--allow-dangerously-skip-permissions` — `headless-dispatch.sh` has no code path that can add either.

### Permission cap and ledger inputs

`$MODE` is never applied verbatim: `headless-dispatch.sh --parent-mode <mode>` caps it at the orchestrator's own session mode (narrower of the two on a fixed order — a headless child can never run wider than the same stage would in-process), and PL/SR/FN/RE additionally never exceed `manual` regardless of that cap. An omitted `--parent-mode` defaults to `manual`, never "no cap"; an unrecognized one is refused (exit 2, nothing spawned) — failing closed, not silently defaulting. `--effort`/`--permission-mode`/`--workspace`/`--artifact` are all optional on the CLI: when left out, the script reads them itself from `<ledger-root>/.context/state.json`, so a caller dispatching through a shell string (the orchestrator's own `Bash` tool call, for one) need not carry those ledger values through it at all.

### Stage permission defaults

| Stage | `$AGENT` | `$MODE` |
| --- | --- | --- |
| **DV** | `corpflow:developer` | `bypassPermissions` |
| **DR** | `corpflow:technical-lead` | `acceptEdits` |
| **SR** | `corpflow:security-reviewer` | `default` |
| **QA** | `corpflow:qa-engineer` | `acceptEdits` |
| **FN** | `corpflow:project-manager` | `default` |
| **RE** | `corpflow:release-engineer` | `default` |
| **ST** | `corpflow:stakeholder` | `acceptEdits` |

A DV child gets bypass only from `--permission-mode`, never from saved consent. `claude agents` asks for bypass consent when the only saved consent is in `.claude/settings.local.json` or a `--settings` file, and a background session that ignores bypass shows a notice that stays.

### Model & effort defaults

`$MODEL` and `$EFFORT` come from `skills/worktask/references/stage-codes.md § Agent Model Matrix` (a two-hop join: § Primary Stages resolves the stage to its agent, the matrix resolves that agent to its pair; § Secure overrides under `--secure` or `--full` replaces the resolved pair outright, so it can also lower a pair `CORPFLOW.md` raised). Pass the model as the alias; the pinned ids in § Alias note are for benchmark-parity runs only. Override per task when `metadata.model` / `metadata.effort` are set. `benchmark/harness/benchmarklive/stage_table.py` mirrors those rows as the machine-checked SSOT; model rules (aliases, cost tiers, the effort ladder) stay in `skills/shared/model-selection.md`.

### Alias note

Benchmark-parity pins: `opus` → `claude-opus-5-6`, `sonnet` → `claude-sonnet-5-6`, the models the aliases resolve to today (`skills/shared/model-selection.md § Aliases`). They are ids rather than aliases because they match `STAGE_TABLE` in `benchmark/harness/benchmarklive/stage_table.py`, whose per-stage pins stamp every record's comparability era: an alias that moved under a run would change the model without changing the stamp. Moving them opens a new era that is not comparable to the stored baselines (`benchmark/README.md § Comparability eras`), so they move only with a benchmark re-baseline, never as a docs refresh. Everywhere else, including a production headless dispatch, pass the alias.

### Runner-side reliability

- The `stream-json` init event carries `mcp_server_errors` — the `--mcp-config` entries the validator skipped. A runner depending on a scoped MCP set (`metadata.mcp_config_path`) reads it at init rather than discovering the gap at the first `mcp__<server>__*` call. `claude mcp list` / `/mcp` report HTTP status and error text on failed connections.
- The same `system/init` event's `plugin_errors` entries carry `path` for a `--plugin-dir` that failed to load, so a runner passing several plugin dirs can name the one that is missing.
- With `--forward-subagent-text`, depth-2+ subagents appear in the stream keyed by their spawning Agent `tool_use` id, so per-stage token attribution sees nested Tier-2 work instead of folding it into the parent stage.

#### Runner-side reliability — partial responses & signals

- A turn dying on a mid-stream API error keeps the text `claude -p` already produced — salvage the partial work instead of treating the dispatch as empty. A mid-response API timeout does not fail the turn: `-p` sessions and subagents continue from the partial response, and a thinking-only response is retried.
- `-p` and SDK sessions honor SIGTERM even when a supervisor (`timeout`, systemd) sends SIGCONT with it.

#### Background-worker & env reliability

Background sessions do not inherit another session's `ANTHROPIC_*` env; they preserve a shell-exported `ANTHROPIC_BASE_URL`, inherit the dispatching shell's `PATH`, honor `effortLevel` when forked through the daemon, and follow `CLAUDE_CODE_EXTRA_BODY`. `CLAUDE_CODE_WORKFLOW_SUBAGENT_MODEL` affects workflow agents only and needs no ledger field. `--setting-sources` (SDK `settingSources`) is forwarded to spawned sessions — teammates, `/bg`, `claude agents` sessions and `--worktree --tmux` — so a runner's restriction holds one level down. `claude --bg` in a directory that has not passed the workspace trust prompt asks for trust first and exits when not run interactively, so an unattended runner trusts the worktree before dispatching into it.

#### Fork subagents & auto-mode hand-back

With `CLAUDE_CODE_FORK_SUBAGENT=1`, a fork runs under its parent's permission mode (it cannot leave plan mode), and its own Agent call runs in the foreground, so the fork gets the child's result. Fork mode is on by default in print, SDK and IDE sessions; `CLAUDE_CODE_FORK_SUBAGENT=0` turns it off. Main-conversation subagents run in the background, and their own Agent calls default to the foreground, so keep waiting for completion evidence. Under `CLAUDE_CODE_FORK_SUBAGENT=0`, subagents in `-p` and SDK runs wait for their own subagents, and a background subagent plus those it waits for share one 10-minute wait. A runner raises `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS` for longer chains. SDK sessions end background commands, monitors and wakeups once the host is gone and no subagent runs, and stream-json adds `keep_alive` lines. The `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0` setting opts out. An auto-mode subagent ends as soon as it hands its report back. `CLAUDE_CODE_AUTO_MODE_MODEL` selects the client-side classifier model only, not the stage or server-side classifier model. A login-expiry warning fires before interruption, so a runner can re-auth ahead of the cut-off; gateway-auth jobs (`ANTHROPIC_AUTH_TOKEN` + `ANTHROPIC_BASE_URL`) survive daemon respawns.

#### Unattended-runner resilience

`CLAUDE_CODE_MAX_RETRIES` is capped at 15; for unattended batches set `CLAUDE_CODE_RETRY_WATCHDOG` instead — it raises the default retry count for non-capacity transient errors to 300 and lifts the cap. The streaming idle watchdog is on by default for all providers: a stream silent for 5 minutes aborts and retries (`CLAUDE_ENABLE_STREAM_WATCHDOG=0` disables). Transient 429s unrelated to the usage limit retry automatically with backoff for subscribers. One retry limit covers a whole model call, so with default settings a failing call sends at most 14 requests. Under `CLAUDE_CODE_RETRY_WATCHDOG`, a very long stream that keeps failing streams again and gives up after three timeouts. Watchdog limits bound retry waits, and overload backoff uses `CLAUDE_CODE_OVERLOADED_RETRY_MAX_DELAY_MS`: do not raise pipeline retry counts implicitly. Advisor flags and plugin-eval tool restrictions are operator-only controls with no task metadata.

#### Structured output & MCP auth

`--json-schema` structured output suits dispatch pipelines (schema-validation failures abort after 5 attempts). `structured_output` stays in the result when background work or another session's message starts a later turn, and when `--agent` names an agent with a `tools` list. A reply that the content filter stopped no longer reports success. When background work starts another turn, `--output-format json` puts the answers of the earlier turns in `earlier_results`, so a dispatcher that reads only `result` sees the last turn alone: read both. A connection drop after the structured output arrived does not exit non-zero. `--output-format json`/`stream-json` writes DEL, C1 and Unicode format characters as `\uXXXX` escapes; parsed values do not change. Authenticate MCP servers up front with `claude mcp login <name>` / `claude mcp logout <name>` (`--no-browser` completes over SSH). `claude agents --dangerously-skip-permissions` shows the bypass disclaimer and applies bypass mode to spawned agents.

#### Print-mode (`claude -p`) runners

`claude -p` with text or JSON output exits 1, not 0, when a skill or custom command cannot build its prompt (for example its `!` shell line fails), so a dispatcher treats that exit as a launch failure. In `-p` and piped runs, a `!` shell line in a skill or command that uses piped arguments beyond one plain word is left for Claude to run: pass trusted arguments in the prompt. `claude -p` prints a stderr warning when it continues although a managed hook could not run, timed out or returned invalid JSON. `CLAUDE_CODE_RESTORE_CONFIG_FROM_BACKUP` makes `claude -p` restore a damaged `~/.claude.json` from its newest good backup instead of exiting (operator-only). `claude -p` no longer exits before a background subagent reports back, stops background subagents and workflows after 10 minutes while a wakeup holds the run open, or stays open after the work ends. `--permission-prompts none` makes an unattended runner deny anything that would prompt instead of hanging, while the active permission mode decides the rest. It is a print-mode flag, not a `claude agents` flag and not a ledger field. `claude -p` waits for a Monitor the model armed to fire or time out before exiting. A `cd` persists across turns in non-interactive sessions. With `-p`, `--agents` takes the path to a JSON file as well as inline JSON, and allows an empty `prompt`. `--system-prompt` and `--append-system-prompt` accept their text and `-file` forms together, the file's text first. The first non-interactive turn waits up to 2s for connecting MCP servers named by `--allowedTools` or an `mcp_tool` hook, even with `CLAUDE_CODE_MCP_STARTUP_WAIT_MS=0`. Print and SDK sessions with no explicit permission mode get provider-dependent defaults, so always pass the ledger's capped mode. A plugin cannot keep a headless run going past `--max-turns`, Stop or ended input by spawning subagents. `permissions.denyInsteadOfPrompting` denies a call that would wait on a prompt, in terminal sessions, subagents and teammates. It is the in-process twin of `--permission-prompts none` and an operator setting, not a ledger field (`commands/megatask.md § R1 permission-prompt check`).

#### Print-mode runners — background time limit, `--bare` and the prompt tool

In unattended sessions (`-p`, Agent SDK, CI, cloud) a background Bash or PowerShell command stops at its `timeout` (default 30 min, max 2 h) and Claude is notified (interactive sessions have no limit). A long background job in a `-p` run therefore sets `timeout` explicitly, and a runner still stops any command that outlives its stage. `--bare` connects only the MCP servers named on the command line, sends no system reminders, starts no background tasks and skips hooks; never dispatch a stage with it, because the audit rows come from the child's hooks. `--permission-prompt-tool` receives a background subagent's permission request instead of auto-denying it.

#### Print-mode runners — exit waits, MCP start-up and overload backoff

A one-shot `claude -p` or Agent SDK run waits for a background command and a scheduled wakeup after the final result. A runner's exit therefore waits for those too, so bound them with `timeout`. The first turn does not wait for HTTP and SSE MCP servers to answer `resources/list`. A runner that keeps hitting 529 overloads can lengthen the retry backoff with `CLAUDE_CODE_OVERLOADED_RETRY_BASE_DELAY_MS`.

#### Print-mode runners — exit codes

- A `claude -p` that fails at startup exits 1 and prints the error. A non-zero exit whose log has no stream-json `init` event is `startup_failed`: the CLI refused a flag, settings file or MCP config before a session existed, so no tool ran. A missing agent prints `--agent '<id>' not found` and stays `agent_unresolved`.
- `claude -p` also exits 1 after `init` when a full disk or quota loses its transcript, when auto mode refuses actions because no safety check is available, and when `--resume` meets a deferred tool call whose MCP server is missing. A run where auto mode could not check an action ends with `is_error: true` and exit 1; `CLAUDE_CODE_DISABLE_UNCHECKED_ACTIONS_ERROR=1` is the operator's opt-out. The existing exit route classifies each; none is `startup_failed`.
- `claude -p` stops before it continues a session of another account or API key (rolling out). `--allow-account-switch` or `CLAUDE_CODE_DISABLE_ACCOUNT_DIALOG=1` lets it continue. Both are operator-only. A resume under the runner's own credentials never meets this stop.
- Text output says on stderr when a message from another session is held or dropped, and how to allow it.
- `headless-dispatch.sh` refuses a CLI below `MIN_CC_VERSION`, which equals the plugin minimum.
- `claude -p` JSON results carry `credential_expires_at`, and text output warns on stderr from 10 days before a stored claude.ai sign-in ends. `claude auth status` shows `loginExpiresAt`. These are operator signals, not ledger fields.
- `CLAUDE_CODE_DISABLE_NESTED_SESSION_ID=1` restores a shared session ID for a `claude -p` started inside a cloud or self-hosted runner session. It is runner-only.

## Live Session Discovery

`claude agents --json` returns a JSON array of currently live Claude sessions — poll it to discover what is already running, complementing the dispatch table above, which covers how to start something. Canonical orchestrator shell-out, scoped to one worktask track:

```bash
claude agents --json | jq -r --arg track "$TRACK_ID" '
  .[] | select(.metadata.worktask_track == $track) | .agent_id'
```

### Usage patterns

- **Resume pre-check** — before respawning a subagent during resume, query live sessions; if any `agent_id` from `.context/state.json.facts.dispatched_agents[]` still appears, reattach via `SendMessage` instead of re-delegating (`skills/worktask/references/recovery-procedure.md § Resume Procedure` step 0).
- **Parallel track health** — `claude agents --json | jq '[.[] | select(.tag=="corpflow-track")] | length'` should equal the orchestrator-derived `parallel_tracks`. Less = stalled track.
- **Status-line integration** — drives tmux / status-bar widgets showing the active stage without polluting `.context/`.

The JSON schema is not formally versioned — guard every read with defensive jq (`.parent_agent_id // "none"`); see § Schema Versioning Watch.

### Schema Versioning Watch

#### Recorded baseline (CC 2.1.169)

Array of objects with these observed top-level fields:

- Required: `session_id` (string), `agent_type` (string), `agent_id` (string), `started_at` (ISO-8601 string)
- Optional: `parent_agent_id` (string), `cwd` (string), `tag` (string), `metadata` (object), `waitingFor` (string — what a live session is blocked on, e.g. `approval`/`input`; empty/null = busy mid-work), `id` (string — stable session identifier), `state` (string — lifecycle phase, e.g. `running`/`blocked`/`done`)

Rows also render a `done/total` progress count in the human-readable (non-`--json`) listing.

#### `--all` semantics

`claude agents [--json] --all` includes completed sessions (otherwise filtered out); blocked and just-dispatched sessions are always listed. With `state`, a resume scan can tell a `blocked` agent (reattach via `SendMessage`) from a genuinely absent one (re-delegate) (`skills/worktask/references/recovery-procedure.md § Resume Procedure` step 0).

#### "Needs input" status axis

Sessions parked on a sandbox approval, an MCP elicitation/input request, or a managed-settings prompt report as "Needs input" rather than busy/"Working". The exact JSON field/value is unconfirmed (possibly a new `waitingFor` value, possibly a separate flag); until a watch run pins it, treat any such session as parked on us (same bucket as `waitingFor: approval/input`), never as busy. These parks are operator-owned (`skills/worktask/references/resume.md § Live-agent rows`). The watch run that pins the field updates this entry.

#### Defensive-read rule for optional fields

`waitingFor`, `id` and `state` are read defensively (`.waitingFor // empty`, `.id // ""`, `.state // ""`); additive optional fields do not bump min CC (§ If the baseline shifts covers only required, renamed or type-changed fields). The resume loop branches directly on `{agent_id, state, waitingFor}`.

#### Watch protocol for future /cc-update runs

In any cc-update whose CC version delta touches the `claude agents` CLI surface, the prompt-engineer runs `claude agents --json | jq 'first | keys'`, diffs the key list against the recorded baseline and the observed drift below, and surfaces any drift as a Q for the operator.

#### Observed drift — interactive rows

Interactive rows diverge from the baseline. As last probed (CC 2.1.341; unchanged since 2.1.318) they carry exactly `{pid, cwd, kind: "interactive", startedAt, sessionId, name, status}`: camelCase `sessionId`, `startedAt` as an epoch-millis number, a `kind` discriminator, `name` (the readable session name — also the `SendMessage`/`/rename` address, and the key a session's own name reuses), `status` (e.g. `"busy"`), and no `agent_id`, `id`, `state` or `waitingFor`. The resume identity chain `agent_id // id // sessionId` tolerates the missing ids.

#### Open: dispatched-agent and teammate rows

Unconfirmed whether rows with `kind` ≠ `interactive` keep the snake_case baseline, and what `kind` a teammate row carries: no such row was live at any probe. Release notes say live teammates appear in `ListAgents`/`claude agents --json` and the pre-warmed idle worker stays hidden until a task claims it. Until pinned: (a) coalesce both spellings in every read (§ Defensive jq pattern); (b) filter by `kind` before matching resume rows; (c) expect the resume pre-check to degrade safely to "absent → re-delegate" when fields read null.

#### Dispatch surface drift

`claude agents run` is not a subcommand — `claude agents run --help` prints `claude agents` usage. `claude agents` honors flags typed before `agents`. Top-level `claude` accepts `--bg`, `--model`, `--effort`, `--permission-mode`, `--add-dir`, `--plugin-dir`, `--settings` and `--mcp-config` but no `--cwd`, so an external dispatcher must `cd` into the worktree first. Re-derived: `claude -p --agent <plugin:agent> --model <m> --effort <tier> --permission-mode <mode> --permission-prompts none` (§ Per-Stage Recommended Flag Sets; `skills/worktask/scripts/headless-dispatch.sh`).

#### Defensive jq pattern

Canonical for any plugin code reading this output:

```jq
.[] | {
  session:    (.session_id // .sessionId // "unknown"),   # camelCase on interactive rows
  kind:       (.kind // "agent"),                          # "interactive" rows are NOT dispatched agents — filter before matching
  parent:     (.parent_agent_id // .parentAgentId // "none"),
  tag:        (.tag // "untagged"),
  waiting_for: (.waitingFor // ""),  # "" = busy mid-work; "approval"/"input" = parked on us
  state:       (.state // "")        # "running"/"blocked"/"done"
}
```

#### If the baseline shifts

On a baseline shift (new required field, renamed field, type change), the next cc-update bumps the min CC version and adds a migration note to the relevant `cc-features-<from>-<to>.md` band file.

#### Child tool grants: `--tools`, MCP denials & WebSearch

`--tools` listing `Grep`/`Glob` wires up dedicated native search tools rather than shelling out — relevant only to a runner hand-building the `--tools` set; the in-process `Agent()` path inherits agent-frontmatter `tools:` unchanged. A subagent's `disallowedTools` honors MCP server-level specs (`mcp__server`, `mcp__*`), so a cross-plugin dispatch can deny a whole server to a child. `WebSearch` works inside subagents (~200 calls/session, `CLAUDE_CODE_MAX_WEB_SEARCHES_PER_SESSION` tunes it). Auth-capable MCP servers hide auth-stub tools from headless / SDK runs. A subagent or `--agent` run whose own tool list leaves out a built-in tool is not told the tool is off for the whole session, so the child sees its narrowed grant as its own.

## Session Lifecycle CLI (attach / logs / stop / respawn / rm)

`claude stop`, `attach`, `logs`, `respawn` and `rm` accept the full session ID that `/status` shows. An error for an outdated background session names `claude respawn`, the command that restarts it. `claude attach <id|name>` attaches a terminal to a running background session; part of the session name works in place of the id for `attach` and `logs`. `/resume` and `claude --resume <id>` open a session that is running in the background, and `claude --resume <id> "prompt"` sends the prompt as its next turn. `logs`, `stop` (alias `kill`), `respawn` and `rm` complete the surface (`claude --help`); options placed before the subcommand do not start a new session. `logs`, `stop`, `kill` and `rm` do not sign the operator out when the login has expired or is about to.

### Operator tools vs orchestrator reattach

These are operator tools for human debugging. The orchestrator's reattach path stays `SendMessage` (`skills/worktask/references/resume.md`).

### Resume and cleanup behavior

`claude --resume <session-id> --bg` continues that session under its own ID when nothing is running it, so a recorded `dispatched_agents[]` id stays valid; when a copy starts instead, the CLI announces it. A background session whose machine was off shows as stopped at its real end and asks before resuming. `claude agents`/`claude rm` delete a session whose worktree branch was merged locally but not pushed. `claude respawn <id>` reports a missing session before it starts the service, and the service error suggests `claude daemon stop --any`. A background session that crashes between turns restarts while it is attached, pinned, or has a scheduled task or wake-up; exit messages say how to resume it. A stopped `claude agents` service can end running sessions after about one minute (macOS and Linux without an installed service).

## Permission-Mode Pinning (in-process)

When the orchestrator reads `task.metadata.permission_mode === "default"` for a stage, it does not propagate `--dangerously-skip-permissions` or any equivalent shorthand into descendant `Agent()` calls or nested `Bash` invocations for that stage, and it appends one `audit.jsonl` line:

<example_of_permission_mode_pinning>

```json
{
  "ts": "<ISO-8601 UTC>",
  "actor": "orchestrator",
  "action": "permission_mode_pinned",
  "subject": "<task_id>",
  "result": "ok",
  "metadata": { "stage": "<code>", "mode": "default" }
}
```

</example_of_permission_mode_pinning>

Subagents inherit the parent session's permission mode, so pinning is about not widening the inherited mode — the audit line records that the boundary held. Apart from `model` and `effort`, every other flag above is advisory in-process and takes effect only on a CLI dispatch.

### Subagent `permissionMode: auto`

A subagent definition with `permissionMode: auto` does not enter auto mode when auto is unavailable — off in settings, tripped by the circuit breaker, or not supported by the model. It runs in the inherited mode instead.

## External-Dispatch Audit Hook

A headless runner invoking a stage from the CLI appends one line to the same worktask's `.context/logs/audit.jsonl`:

<example_of_external_dispatch_audit_hook>

```json
{
  "ts": "<ISO-8601 UTC>",
  "actor": "external:<runner-name>",
  "action": "external_dispatch",
  "subject": "<task_id>",
  "result": "ok",
  "task_id": "<task_id>",
  "metadata": {
    "invoker": "<ci|cron|user-shell>",
    "agent": "<plugin:agent>",
    "flags": ["--model=…", "--effort=…", "--permission-mode=…", "--cwd=…"]
  }
}
```

</example_of_external_dispatch_audit_hook>

Without it the post-worktask audit cannot tell in-process delegation from CLI dispatch, which matters for cost attribution, security review and reproducibility.

## Anti-Patterns

- Passing `--dangerously-skip-permissions` from an interactive session — it is for headless CI runs that already carry a deny-list (`permissions.deny`, `autoMode.hard_deny`) in `settings.json`; interactively, let the permission UI handle prompts.
- Pointing `--cwd` and `task.metadata.workspace_path` at different paths — resolve one canonical worktree directory and pass it consistently.
- Setting `dangerously_skip_permissions: true` on PL/SR/FN tasks: human review is the point of a gated stage. PL0 should reject such metadata at validation time.
- Treating CLI flags as a replacement for agent-frontmatter `tools:` restrictions — flags configure the session, frontmatter restricts the agent; both apply.

### FN-gate race

Background agents launched from `claude agents` auto commit, push and open a draft PR when they finish code work in a worktree, instead of stopping to ask. For gated worktasks, scope headless DV dispatches to implementation only (no push-capable permission mode or credentials) so commit/push/PR stays with the FN stage behind `fn_gate`. Megatask lanes stamp per-issue `fn_gate: "bypass"`, so lane auto-PR is by design there.

## Background Shell Dispatch

Two ways to spawn background shell work without occupying a foreground agent turn, besides a CLI agent dispatch. Choose by whether you need agent reasoning (an agent dispatch) or just a shell side-effect.

- **`! <command>`** — inside a running session, prefixing a shell command with `!` (e.g. `! swift build 2>&1 | tail -20`) runs it in a background shell and delivers stdout/stderr into session context on completion. Unlike a `Bash` tool call it does not block the turn.
- **`claude --bg --exec '<command>'`** — from outside a session, a one-shot background command that exits on completion, e.g. `claude --bg --exec 'cd "$WORKTREE" && swift build > .context/build.log 2>&1'`. For CI/cron jobs needing Claude's tool environment but no interactive agent; combine with `--model` or `--permission-mode`, and `cd` inside the command since there is no `--cwd`.
