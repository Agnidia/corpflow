# Cross-Session Messaging — SendMessage Reach, Authority & Delivery

Read when a stage messages a peer session: who `SendMessage` reaches, what a receiver refuses, and how to read a delivery result. Same-session subagent replies stay in `skills/agent-coordination/SKILL.md § Replies from a subagent land in the parent conversation`.

## Cross-session reach & SendMessage authority

`SendMessage` reaches sessions on other machines. `ListAgents` discovers them — labelling disconnected Remote Control rows `offline` and cloud rows `cloud` — and also lists live teammates and the session's own name (the `name` key), the address peers use. `crossSessionInbound` (holds messages into a bypassed-permissions session for approval) and `dialogExpiry` govern inbound traffic; an invalid `crossSessionInbound` value holds messages (user settings) or refuses them (managed settings) rather than being ignored. A message held by the receiving session's own permission-mode policy is not delivered: the sender's notice says so and names the holding session, and an SDK sender learns of it mid-turn. Log it as `result: "blocked"` with `metadata.reason: "held"` (§ Delivery is reported, so check it).

### Restricted sessions & dialog timeout

A `--restricted` session opens no messaging socket, so it is unreachable by design, not gone. A `CLAUDE_CODE_USER_DIALOG_TIMEOUT_MS` value with a unit suffix (`5m`) falls back to `dialogExpiry` instead of reading as milliseconds.

### Sessions without SendMessage & cloud restarts

A session launched without the `SendMessage` tool, as Claude Desktop launches some, is not told to message other sessions, so expect no outbound message from it. The same holds for a subagent or a resumed session when a host, a permission rule or a `--tools` list removed `SendMessage`: it is not told to continue or message subagents with it. A cloud session tells Claude about background agents that finished just before a worker restart, so a completion there survives the restart. After a restart it also names the stopped background agents Claude can resume by id.

### Subagent messaging fixes (CC 2.1.348–2.1.354)

Messaging an earlier subagent after `/branch`, or after a session was copied to another account, no longer fails with "No transcript found for agent ID" (CC 2.1.348). A subagent's result is no longer lost after another agent messages it on Bedrock, Vertex, Foundry or with telemetry off (2.1.352). A subagent can now stop the background agents it started (2.1.349). The `claude agents` reply box no longer closes on a re-sort and sends the rest of a reply to another session (2.1.354).

### Authority does not relay

Receivers refuse relayed permission requests, and auto mode blocks them outright — across machines as on one. A reattach may nudge a parked agent (re-prompt, supply an awaited answer) but never authorize: permission escalations and the PL gate stay operator-owned.

### Delivery is reported, so check it

A send can come back `refused`, `dropped` (full or rate-limited inbox), `oversized`, `burst_limited`, `queued` or `held` (waiting for a person's approval at the recipient), and `SendMessage`/`ListAgents` say when the session list was too long to enumerate fully — a "peer is gone" conclusion drawn then is unconfirmed, not established. `queued` means the target is an offline Remote Control session on another machine and delivery waits for it to reconnect: never re-send, or the message arrives twice. `held` has the same rule: approval at the named session releases the copy it holds. A held copy that nobody approves expires with a notice; after that notice, one re-send is safe. The recipient's "Always deliver" choice belongs to the operator. Long `ListAgents` results come in pages: follow `next_cursor` before you call a peer gone. A message lost because the target session ended before reading it also comes back with a notice. The peer is then gone, and that is confirmed. `claude -p` prints a stderr notice when a message from another session is held or dropped. Read-only IDE and desktop helper processes are no longer listed as peers. A subagent or teammate that receives a message mid-run keeps its earlier thinking and prompt cache on resume. A subagent resumed by a sibling's message follows the session's permission settings, so it may ask, or be refused where nobody can answer. A finished subagent still receives messages after its session moves to the background. In an agent team, a busy teammate or lead reads a message when its turn ends, and a lead with no teammate is addressed as `main`. A message to a running background agent arrives sooner: its running command moves to the background without being stopped. A background agent's later report that the harness refuses comes with a notice saying how to ask for it. Handle it per `skills/worktask/references/recovery-liveness.md § Reattach rows — a refused stage report`. Branch on the result per `skills/worktask/references/recovery-liveness.md § Reattach rows — the SendMessage has a result too`.

### notify_when_idle, availability & preview collapse

When awaiting one same-machine peer, prefer `SendMessage` with `notify_when_idle` over discovery polling.
It requests one idle notice, opt-in, on macOS/Linux.
Messaging supports every provider and host, including Bedrock/Vertex/Foundry, disabled telemetry, Windows, and rootless containers.
Never gate handoffs, dispatch flags, or reattach paths on provider or OS.

Put a handoff's verdict first: peer previews show `Message from @<sender>: <first line>`.
Delivery notices distinguish similar session names; expiry notices identify the terminal session responsible.

A `/rename` name stays the peer-visible address after a VS Code reload or a non-interactive `--resume`.
Ctrl+O lists messages still waiting for delivery, marked as waiting. ↑ does not recall a waiting message for a duplicate send.
