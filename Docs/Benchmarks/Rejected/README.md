# Incomplete live trials

These are not accepted baselines and must not be combined with final results.

- `phase-b0-codex-initial-interrupted.progress.json`: interrupted after discovering private fixture setters could temporarily persist preferences. The process exited through normal cleanup; a failing-then-passing isolation test now covers the setters.
- `phase-b0-codex-provider-busy.progress.json`: four successful thread turns, then one provider-busy failure. No completed latency or quality baseline. The replacement harness retains failures and permits bounded retries.
- Corresponding environment files identify the debug binary and corpus used. Neither trial has provider-reported token metadata; tokens and cost are heuristic estimates.

- `invalid-exposure-*`: a completed but invalid quality/injection study. The latency loop used account removal to clear fixture bodies, which tombstoned subsequent writes. Eval bodies and injection instructions were not reliably exposed to the model. Do not use its task success or injection proposal rates. Latency measurements remain separately recorded with their provenance and limitations.
