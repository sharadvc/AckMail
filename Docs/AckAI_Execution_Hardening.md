# AckAI execution hardening

Goal: complete the AckAI audit findings without broadening a user's request or weakening native approval.

## Request, privacy and identity slice (validated)

- Remove substring-triggered automatic mail review. Tool planning still supports requested reviews.
- Keep filtered reviews restricted to server query results; apply requested smart labels.
- Route attachment reads through the same identity-checked loader as message reads.
- Exclude legacy, account-unscoped voice/contact memory from model prompts. Account-scoped memory requires a separate implementation.
- Clear live conversation/history and drain queued writes before deleting history.
- Apply local-search account scope before SQL limits.
- Limit each turn to 24 tool calls and 128 KB of accumulated transcript; stop between rounds after five minutes. In-flight tools and approval waits retain their existing cancellation behavior; this is not a hard whole-turn deadline.
- Require a system-calendar request before dispatching system-calendar tools.
- Remove the blanket claim that no action occurred after a later protocol failure.

Validation: release build passed without warnings; `Tests/local_regressions.py` passed, including `--featuretest`, `--modeltest` and `--reviewtest`. A direct predicate check failed before the fix and passed afterward. The review fixture seeds unrelated cached mail and verifies it is excluded; it also verifies cleared history cannot be restored by a later save.

## Execution budget and timing slice (validated)

`AssistantTurnBudget` checks monotonic time, call capacity, and context size without consuming capacity on refusal. `AssistantFirstTokenClock` records the first streamed token instead of total completion time. `Tests/assistant_execution_driver.swift` covers boundaries and first-token retention. The warning-free release build and full expanded local suite passed, now including phase 3/4/5 helper tests.

## Durable storage and tool-envelope slice (validated)

Rules now throw typed storage failures and publish only after atomic writes. Organization is migrated to an atomic JSON snapshot included in backups; failures roll back live values. Corrupt files are preserved. Native label failure/recovery is exercised in `--reviewtest`; focused storage scripts cover migration, reload and disk faults. The tool parser rejects prose/examples and partially malformed batches, including Unicode and literal closing tags inside JSON. The warning-free release build and full local suite passed.

## Native request policy and scripted workflows (validated)

Native exclusions are checked before approval/execution. Continuation requests retain the previous explicit constraints. Message/pin identities are frozen per turn, and narrow selected-message requests cannot expand to other targets. Prompt assembly no longer performs incidental FTS retrieval or discloses the last-opened body for unrelated requests. Declining an action ends the turn. Regeneration is answer-only and preserves prior action evidence; editing also preserves earlier results.

`--agentworkflowtest` exercises seven production-loop scenarios using synthetic model responses, a private SQLite/body/cache directory, disabled background mail and loopback-only account endpoints. It covers mutation refusal, no-read disclosure prevention, UI selection changes, quoted examples, decline, regeneration and subsequent scheduling. The model seam also covers scheduling helpers and context summaries, so these fixtures do not invoke a real AI provider. The first workflow failed before policy wiring. Release build passed without warnings and the full local regression suite passed.

## Deadlines and cancellation receipts (validated)

Each active request has a cancellation deadline, including model calls and native approval waits. Approved in-flight operations may finish safely; later batches do not start after cancellation. Completed native results are recorded before the stopping check, including direct native scheduling and resumed move plans. Stop does not undo completed effects or recall queued mail.

`--agentworkflowtest` now covers model timeout, approval timeout, cancelled native mutation entry and a deterministic Stop immediately after a real native draft operation. The latter failed before completion recording was moved ahead of the cancellation check. Debug workflows, warning-free release build and the full local suite passed.

## Snooze durability (validated)

Snooze, manual wake and automatic due-wake now commit their next snapshot before publishing live state or success. A failed write retains existing live reminders and reader state and exposes a typed storage error. Account-removal cleanup uses the same checked writer. No retry assumes that a failed directory fsync means the rename was not visible.

`Tests/assistant_snooze_storage_test.py` executes the production AppModel methods with isolated model stubs and the real atomic file writer. It failed before the change with “Failed snooze was published as successful”. It now covers failed snooze, durable reload, failed manual and due wake, and recovery. The release build passed without warnings (195.72 seconds), and the full local regression suite passed.

## Codex native-tool isolation (validated)

Codex now ignores user config and executable policy rules and disables shell, execution sessions, apps, plugins, hooks, agents, goals, browser/computer/image tools and web search. Unsupported switches fail closed; there is no weaker retry. Existing authentication remains managed by the CLI.

`Tests/assistant_cli_isolation_test.py` uses a disposable HOME/CODEX_HOME and loopback Responses endpoint, captures the installed CLI's actual request, and rejects every tool except its inert built-in `request_user_input`. The previous production arguments failed this check: they exposed exec_command, write_stdin, view_image, agents, goals and web_search. The new arguments pass with codex-cli 0.173.0 and deliberately invalid user config. No real AI request or credentials are used. The normal CLI fixture also requires the isolation switches. CLI upgrades must be rechecked; an absent installed Codex is explicitly reported as unverified by this optional runtime probe.

The release build passed without warnings (216.68 seconds) and the full local suite passed, including the actual loopback inventory probe. Claude custom hooks and managed policy remain a separate open verification item; Gemini ACP client-side permission denial is covered by the existing ACP fixture.

## Claude custom-hook isolation (validated)

Claude runs in safe mode with tools disabled, strict MCP configuration and explicit `disableAllHooks` settings. Unsupported switches fail closed. `Tests/assistant_claude_isolation_test.py` uses a disposable HOME/config, malicious SessionStart/UserPromptSubmit hooks and a loopback Anthropic endpoint. It verifies no tools are offered and hooks do not run, without real credentials. The prior argument contract failed before the change. The warning-free release build (220.30 seconds) and full local suite passed. Organization-managed CLI policy was not available to test and remains unverified.

## Context/privacy and release UI findings (validated)

Standard native approval cards now identify turns containing untrusted mail, attachments or tool output, without inserting raw body content into the card. Attribution is conservative, including failed reads. It does not grant authority. The adversarial workflow reads a sentinel mail body, proposes a draft, verifies the warning, declines it and verifies that execution ends.

Reducing body access cancels the active request and invalidates future model context. Conversations record their body-access provenance; old history remains viewable. Reopened/restored chats start fresh model context rather than reusing unverified UID targets. Mailbox generation invalidation cancels affected chat context, clears pins and clears an affected last-opened target. Workflow tests for privacy reduction and archived history failed before the fix and pass afterward.

Disconnected automatic-triage/pre-draft/daily-brief/autonomy controls are removed. Commitment extraction remains a local optional feature. Rule creation/listing explicitly describes saved templates, with no automatic application. Tool-card responses use neutral indicators instead of presenting every returned string as verified success. `Tests/assistant_settings_contract_test.py` failed before the UI correction and passes afterward.

Clean release build: 339.57 seconds, zero warnings. Full local suite passed, including 38 Python unittest cases plus headless Swift/standalone fixture checks. Rust: 3 passed. Disposable Dovecot: 26/26 across default, no-MOVE, neither MOVE/UIDPLUS and hidden-COPYUID variants. Containers and the dedicated VM were removed. See `Release_1.0.4_Verification.md` for the release evidence.

## Unfinished work, explicitly outside shipped capabilities

- Native outcomes still use text internally. Exact native receipts are retained, but a fully typed outcome/action-ledger migration is unfinished. Neutral response indicators avoid equating a returned string with success.
- Legacy account-unscoped relationship/style memory is excluded from prompts. Account-scoped replacement and its migration/deletion tests are not implemented.
- Automatic rule execution/background triage is unavailable. No unasked automation was enabled to hide the disconnected implementation.
- Dedicated star/unstar, reply-all, CC/BCC, original attachments on new sends and native undo tools are not added. Use existing native mail/composer controls.
- Live AI model reasoning, managed CLI policy and real-provider delivery/revocation remain unverified. Synthetic workflows and loopback CLIs do not certify those environments.

These items remain documented engineering debt and user-visible limitations; this report does not claim the entire expanded AckAI feature plan is complete. The 1.0.4 release ships the verified conservative fixes and records workarounds in `KNOWN_LIMITATIONS.md`.
