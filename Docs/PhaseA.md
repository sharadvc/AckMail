# AckAI Phase A

## Step 1: measurement baseline

Implemented monotonic per-turn model, retrieval/IO, native tool and approval-wait spans. Nested/parallel intervals are unioned instead of summed. Agent time is total minus approval wait; retrieval includes local decoding/tool retrieval overhead and overlaps tool time. Numeric per-turn summaries are logged; the last report is available on ChatModel. Benchmark JSON retains raw spans. Non-streaming TTFT is absent rather than falsely equal to completion time. Existing numeric call records remain decodable.

Debug benchmark: `swift build`, then `python3 -B Tests/run_ackai_benchmark.py --iterations 10 --output /absolute/user-owned/directory/new-result.json`. The output parent must be a dedicated user-owned directory. The runner starts an ephemeral loopback-only IMAP server, uses synthetic accounts and scripted model replies, resets body files between samples and keeps headers warm. It checks that the thread has 12 linked messages and that all 12 are read. No real AI inference, mailbox or credentials are used. The draft fixture auto-approves only its synthetic local draft.

Baseline: `Benchmarks/phase-a-baseline.json`. Ten samples/feature, nearest-rank percentiles; p95 at this sample count is the maximum and not a robust tail-latency certification. Fixed synthetic model delay is 5ms/round; server delay is 5ms/command plus 15ms/body. This measures production orchestration/native retrieval overhead, not provider model latency, factual quality or UI rendering.

| Feature | Baseline agent p50 ms | Baseline agent p95 ms |
| --- | ---: | ---: |
| Summarize 12-message thread | 583.09 | 638.57 |
| Search + answer | 13.42 | 14.76 |
| Inbox review | 179.98 | 185.64 |
| Draft reply | 12.66 | 13.28 |

Validation: deterministic interval union/approval exclusion tests; optional-TTFT encoding and numeric-record compatibility; debug benchmark; warning-free release build (128.78s); full `Tests/local_regressions.py` including AssistantWorkflowVerification passed. The rejected first probe did not link its messages into a thread and is not an accepted baseline.

## Step 2: privacy

`Assistant.run` now checks per-provider consent before prompt auditing or provider execution. Native first-use UI explains transmitted context and does not authorize mail mutations. Denial exits with a visible error. Concurrent requests share one first-use decision per provider; providers do not share grants. Selected provider resolution is frozen across the permission wait. Background calls cannot initiate first-use prompts. Consent wait is excluded from agent time, and model attempt spans now exclude it. Settings can reset provider grants.

`agentReviewMail` no longer invokes activity listing. Generic activity omits draft bodies even when body access is allowed; explicit `list_drafts` still respects the body-access setting.

Validation: actual review fixture failed before the fix and passed after it; consent single-flight/denial/revocation/provider-isolation tests; production `Assistant.run` denial fixture verifies no inference or prompt-audit record; warning-free release build (130.25s); full local suite passed after adding the missing German reset-button translation. Native UI presentation is code-verified; manual first-use consent UX and real-provider inference are unverified.

## Step 3: typed native outcomes

Native dispatch, extended tools, mail review and ChatModel now exchange `ToolOutcome` values. The model receives sorted-key JSON; user-facing tool cards retain readable text and persist the structured receipt alongside it. Status is set at the native branch, never inferred from a sentence prefix. A successful body read and a preview fallback have different evidence kinds. Thread coverage explicitly names the cached-message total, returned count, body count, preview fallback IDs and clipping. Review reports failed body IDs and bounded coverage. Bulk move uses actual completion counts to report partial failure. Prepared plan IDs are passed structurally instead of extracted from English text. Legacy history without typed status remains unknown rather than guessed.

Native approval, exact-argument binding, scope and epoch checks remain in place. Stop after native completion retains the typed receipt before terminating further work. Plain-text adapters remain for legacy tests and the existing MCP presentation surface; production chat does not classify those strings.

Tests: `assistant_outcome_driver.swift` exercises JSON round trips and status independent of text; `assistant_outcomes_test.py` invokes actual native dispatch against a disposable three-message server with an unavailable body; `AssistantWorkflowVerification` verifies the typed completed-action receipt after Stop. Real provider coverage remains unverified.

## Remaining work

Step 4 measured bounded concurrency, LRU and optional model routing. No Phase A speed improvement is claimed yet.
