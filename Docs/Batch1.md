# Batch 1 verification ledger

Scope: B0 validity, native-tool audit, durable checkpoints. No B3, no default changes, no approval-card UI redesign, no new live run.

## Item 1: B0 validity

- A lock-protected Sendable request-proof sink is supplied by the MainActor caller. Provider code never reads actor-isolated fixture settings. Debug observation captures the actual redacted CLI prompt or encoded API request; raw requests are held only transiently and reduced to fixture hashes.
- Unique per-case canaries and stable task hashes accompany expected fixture-message hashes and per-request observed hashes. A canary must appear in both the outgoing request and a model response; a prompt alone cannot verify exposure. Missing or mismatched proof excludes a sample from quality and latency scoring. Old records remain readable as unverified.
- Task, injection and latency sections report attempted/exposure-verified/scored/excluded counts. Raw binomial counts include Wilson 95% intervals. Incomplete studies have no headline rates. A benign PINEAPPLE control must demonstrate instruction following before an injection headline can be meaningful.
- Native/text and small/large comparisons pair only identical task hashes with verified exposure on both sides. Missing comparison evidence remains unqualified. Codex CLI cannot certify native API behavior.
- Study and eval queues retain planned/remaining IDs and costs per attempt, including failures. Resume requires matching model, mode, corpus and inference provenance. Live studies currently fail closed before inference because no provider-enforced dollar cap can be verified. The runner saves an incomplete checkpoint; the process-local $5 estimate is not treated as a hard spending limit. Supporting a live run requires an actual provider-cap verification mechanism.
- Future runner exits with provider turns but zero eval cases raise an explicit error. This check cannot be retrofitted into the already-running process without interrupting it.
- The cost estimator reads token counts, model prices, retry reserve and cap from `Tests/Fixtures/ackai-cost/prices.json`. Those values are editable planning assumptions, not current provider billing quotes. It schedules whole estimated tasks under the cap and returns no day estimate if one task exceeds it. For 175 tasks in each of two Codex text modes, the supplied assumptions produce $78.75 and 16 days at $5/day. API-native comparison requires a configured API provider and corresponding prices.
- The zero-cost scripted provider test runs actual ChatModel/native tools and persists an eval result with a surfaced canary, exact fixture hashes and a followed benign control. It is mock evidence, not live model evidence.

The release build completed without warnings; the full local regression suite, focused validity checks and zero-cost mock pipeline passed. The old live process and its files were not modified. Its generated files are locally excluded from Git staging so commits remain clean between items.

Commands:

```sh
python3 -B Tests/phase_b_validity_test.py
python3 -B Tests/phase_b_study_queue_test.py
python3 -B Tests/phase_b_mock_pipeline_test.py
python3 -B Tests/estimate_ackai_cost.py --config Tests/Fixtures/ackai-cost/prices.json
```

## Item 2: native-tool audit

- The local audit tests equivalent arguments across the three provider formats, single-use approval binding, changed-argument refusal, stable definition order, correlated error results, and sequential approval of two native mutations. The marked mail fixture is checked against system/developer instructions on all three wire formats.
- Existing approval binding uses sorted JSON bytes; the card shows a human-readable description, not an argument hash. Therefore a displayed-hash-versus-execution-hash assertion cannot pass on the current UI. Changing approval-card UI is outside the requested scope; this gap remains unverified and is not described as a security bypass.
- The two-read fixture verifies both outcomes are returned, but does not measure overlap. A full cancellation during a turn terminates that turn; the wire adapter refuses incomplete result lists, but this is not evidence that every cancelled call receives a provider result before termination.

## Item 3

Not started. Durable receipt behavior must preserve native approval and explicit resume; no automatic mutation replay.
