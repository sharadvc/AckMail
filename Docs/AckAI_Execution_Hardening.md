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

## Remaining audit work

- Connect untrusted-read attribution to approvals and test adversarial workflows. Verify that provider CLIs cannot expose unrelated local tools or inherited MCP configuration.
- Replace string outcomes with typed results and a per-turn action ledger.
- Resolve disconnected automation/autonomy/background settings without advertising nonfunctional behavior.
- Account-scoped relationship memory, including migration/deletion tests.
- Missing task tools: star/unstar, reply-all, CC/BCC, attachments on new sends, and native undo.
- End-to-end scripted model evaluation of partial completion, refusal, cancellation, regeneration, and retry.
- Run final release build and full local suite at committed HEAD; inspect diff and prepare for push.

Real AI service behavior and real-provider delivery are unverified. Tests must use local fixtures or disposable accounts only.
