# Resolver effort

Read when executing or checking resolver effort. Read linked modules only when their conditions apply.

Read these sections only when this procedure cites them.

###### Section lookup 1

[Closing Elicitation Sweep](sweep-boundaries.md#closing-elicitation-sweep)

<!-- canonical-body:start -->
## Resolver Effort Tier

How the decision delegate's model and effort are chosen and transported. It sits outside
§ Closing Elicitation Sweep because that section is strict with no rollout tiers, while effort
transport is advisory on one of its two surfaces.

### Why one configured pair, and why the same agent

One `decision-delegate` pair answers every auto-decided item, whichever stage raised it, so the operator controls the model and cost of unattended decisions in one place and can keep them on a model their plan includes (`skills/worktask/references/decision-delegation.md § Delegate model and effort`). The agent is still the emitting stage's own, because the answer needs its domain expertise.

Ladder, from `skills/shared/model-selection.md § Effort Levels`: `low < medium < high < xhigh < max`. The executable copy every consumer reads is `skills/worktask/scripts/effort-ladder.sh`; the bats suite asserts the two agree.

### The tier is a request, not a guarantee

`metadata.effort` is carried in-process by the `Agent` tool's `effort` parameter and on the opt-in headless surface by `claude -p --agent … --effort`. `skills/worktask/scripts/effort-route.sh` picks the surface: in-process by default, headless only when `CORPFLOW_HEADLESS_ROUTE=on`. A request is still not a guarantee: a managed `maxEffortLevel` can cap it, so the hook row decides what ran. The requested tier is recorded on every path and applied on the surface the route decision picked.

#### Transport audit

Every resolver audit row carries `effort_transport` saying which of the three transports it was (`agent-coordination/references/headless-dispatch.md § Translation table — model & effort`; `skills/worktask/references/workflow.md § Step C.0a`).

#### Recorded vs applied tiers

`effort_requested` keeps the resolved pair's tier. Under `frontmatter` (no `effort` passed: an unstamped row) `effort_resolved` comes from the hook row like `agent-param`. Under `agent-param` (in-process) and `dispatch-flag` (headless) `effort_resolved` is the tier the subagent's or child's own hook rows observed — `null` with `effort_resolved_reason: no_hook_rows` if none were (a row reading `"unknown"` observed nothing), never copied from the request. Don't reach a capped tier another way: substituting a different agent believed to run higher trades the domain expertise answering the question for a guess.

### The tier the model can actually carry

`xhigh` runs on Opus 5.6/5.5, Sonnet 5.6/5.5, Haiku 5.5 and Fable 5.x (the `opus`, `sonnet`, `haiku` and `fable` targets); a pinned id outside those runs it at the highest level it supports at or below, with no error (`model-selection.md § xhigh routing`). The delegate always carries one of those aliases: `model-matrix-lib.sh` rejects any other model in an override row.

One silent path remains and is read from the audit row: a managed or user `maxEffortLevel` below the requested tier runs the session at the cap with no error (`model-selection.md § Effort frontmatter and caps`). Resolvers therefore audit both `effort_requested` and `effort_resolved`, the same reason `dispatched_agents[].model_resolved` exists.
