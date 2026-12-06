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

## Remaining audit work

- Native request policy covering intent, exclusions, targets, and external data. Protocol correction must not turn quoted examples or honest refusals into extra mail reads.
- Connect untrusted-read attribution to approvals and test adversarial workflows.
- Replace string outcomes with typed results and a per-turn action ledger.
- Resolve disconnected automation/autonomy/background settings without advertising nonfunctional behavior.
- Account-scoped relationship memory, including migration/deletion tests.
- Accurate first-token timing and bounded whole-turn cancellation.
- Missing task tools: star/unstar, reply-all, CC/BCC, attachments on new sends, and native undo.
- End-to-end scripted model evaluation of partial completion, refusal, cancellation, regeneration, and retry.
- Run final release build and full local suite at committed HEAD; inspect diff and prepare for push.

Real AI service behavior and real-provider delivery are unverified. Tests must use local fixtures or disposable accounts only.
