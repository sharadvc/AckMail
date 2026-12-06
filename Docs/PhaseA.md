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

`agentReviewMail` no longer invokes activity listing. Generic activity omits draft bodies even when body access is allowed; explicit `list_drafts` still respects the body-access setting. A final native request-policy guard also refuses model-proposed generic activity for unrelated inbox summaries or negated activity requests. Explicit app/mail/AckMail activity requests remain allowed; narrower listings retain their existing scope/privacy gates. The conservative phrase gate recognizes English activity wording and the explicit tool name; ambiguous or differently worded requests may be refused rather than disclosed. Ask “Show my app activity” or request a narrower listing as a workaround.

Validation: actual review fixture failed before the fix and passed after it; consent single-flight/denial/revocation/provider-isolation tests; production `Assistant.run` denial fixture verifies no inference or prompt-audit record; warning-free release build (130.25s); full local suite passed after adding the missing German reset-button translation. Native UI presentation is code-verified; manual first-use consent UX and real-provider inference are unverified.

## Step 3: typed native outcomes

Native dispatch, extended tools, mail review and ChatModel now exchange `ToolOutcome` values. The model receives sorted-key JSON; user-facing tool cards retain readable text and persist the structured receipt alongside it. Status is set at the native branch, never inferred from a sentence prefix. A successful body read and a preview fallback have different evidence kinds. Thread coverage explicitly names the cached-message total, returned count, body count, preview fallback IDs and clipping. Review reports failed body IDs and bounded coverage. Bulk move uses actual completion counts to report partial failure. Prepared plan IDs are passed structurally instead of extracted from English text. Legacy history without typed status remains unknown rather than guessed.

Native approval, exact-argument binding, scope and epoch checks remain in place. Stop after native completion retains the typed receipt before terminating further work. Plain-text adapters remain for legacy tests and the existing MCP presentation surface; production chat does not classify those strings.

Tests: `assistant_outcome_driver.swift` exercises JSON round trips and status independent of text; `assistant_outcomes_test.py` invokes actual native dispatch against a disposable three-message server with an unavailable body; `AssistantWorkflowVerification` verifies the typed completed-action receipt after Stop. Real provider coverage remains unverified.

Step 3 validation: warning-free release build (154.95s); full local regressions passed, including AssistantWorkflowVerification. The localization audit initially misclassified `agentRunText` as a SwiftUI `Text` constructor; its identifier boundary is now tested. The separate serial native-search fixture (`phase-a-search-baseline.json`) verifies 48 unique headers across two accounts and two folders before any search concurrency change.

## Step 4: measured concurrency, cache and optional routing

Thread bodies and server account/folder queries now run in batches of at most four child jobs per handler, preserving ordered assembly and explicit failures. Independent read-only tool calls already used bounded batches; that path now carries typed outcomes/evidence. Folder discovery and attachment verification within each folder remain sequential. No mutation tools are parallelized. Native tests cover a failed folder and exclude an unselected account. A new large-body fixture failed with `status=success, truncated=true`; clipped body pages now report `partial`. Queue and bulk-move receipts include known native affected IDs. PDF password wait is excluded from agent time.

The 64-entry summary cache now evicts the least recently used entry. `assistant_cache_routing_driver.swift` exercises refresh-on-hit, eviction, replacement and zero capacity. In a deterministic 64-key churn workload, 63 reused-key misses with clear-all become 0 with LRU. This measures retained cache hits, not cloud response latency.

The Model Routing setting is **off by default**. When enabled, planning/read-only rounds use the configured small tier. A malformed tool envelope or explicit `<escalate/>` confidence signal causes a sticky large-tier escalation for the rest of the turn. A round after a mutation uses the large tier. APIs retain their existing small defaults; CLI providers use the selected model unless a small model ID is configured. CLI argument tests prove the small override reaches the isolated process; existing isolation arguments and native approvals are unchanged. Deterministic workflow tests cover both escalation paths, continued small read-only rounds, and approval plus large synthesis after an unsent draft. These tests establish control flow, not real-model answer quality, so they do not justify enabling routing by default.

### Before/after measurements

Same loopback server, debug build, 10 samples/feature, scripted 5ms model rounds, cold bodies/warm headers. Values are agent p50 / p95 milliseconds; approval wait is excluded. Baseline and after JSON files retain raw samples/spans. Multi-account search uses two accounts × two folders × twelve headers and verifies 48 unique results. The original four-task baseline precedes privacy/typing changes; the extra search baseline follows typing and precedes parallel search. Small differences in unaffected features are noise, not optimization claims.

| Task | Baseline p50 / p95 ms | After p50 / p95 ms | Delta p50 / p95 |
| --- | ---: | ---: | ---: |
| Summarize 12-message thread | 583.09 / 638.57 | 209.60 / 213.58 | -64.1% / -66.6% |
| Search + answer (local FTS) | 13.42 / 14.76 | 12.49 / 13.71 | -6.9% / -7.1% (noise) |
| Inbox review | 179.98 / 185.64 | 179.56 / 183.65 | -0.2% / -1.1% (unchanged) |
| Draft reply | 12.66 / 13.28 | 12.73 / 13.03 | +0.6% / -1.9% (unchanged) |
| Two-account/two-folder server search | 154.06 / 157.02 | 54.96 / 56.62 | -64.3% / -63.9% |
| Summary-cache repeated-key misses | 63 | 0 | 63 avoided misses; latency unmeasured |
| Small-model routing | Unmeasured | Unmeasured | No speed/quality claim; default off |

Artifacts: `Benchmarks/phase-a-after.json`, `Benchmarks/phase-a-search-baseline.json`, `Benchmarks/phase-a-search-after.json`. Reproduce the extra search workload with `python3 -B Tests/run_ackai_search_benchmark.py --iterations 10 --output /absolute/user-owned/directory/new-search.json`. Baseline is measured before the implementation; reproducing it requires the serial code at the step-3 commit. Never overwrite accepted results.

Validation: warning-free release build (129.66s) and full `Tests/local_regressions.py` passed with the new native outcome/search fixtures, small-tier workflow cases, CLI argument override tests and cache/routing policy tests. Native approvals remain required.

Final activity-request follow-up: `assistant_request_policy_driver.swift` failed before the native guard because an unrelated inbox summary could retrieve generic activity. Native workflow tests now verify refusal for unrelated and negated requests and success for an explicit activity request. The final release build was warning-free (108.05s); a fresh full `Tests/local_regressions.py` run against that binary passed, including AssistantWorkflowVerification. No source changed during that final run.

### Unmeasured and Phase B

Real-provider TTFT/completion latency, small-model factual quality, production network variability, manual consent/settings UX, UI render latency, and cloud cost changes remain unmeasured. No real mailbox or AI service was used. Phase A does not add provider-native function schemas, durable resumable workflows or automatic background actions.

Proposed Phase B order: (1) provider-native tool schemas with the same native validation and approval boundary plus provider contract/eval fixtures; (2) durable workflow checkpoints and idempotent receipts before resuming multi-step mutations; (3) wire dormant proactive features individually behind explicit consent, scope/budgets and evaluations. No new automatic execution is enabled here.
