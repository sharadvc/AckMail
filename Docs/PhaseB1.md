# Phase B1: provider-native tools

Status: native API integration is implemented behind an off-by-default experiment. Mock HTTP workflows pass; live provider evaluation and the B0 comparison are unverified. B1 rollout gates are not met.

Implemented foundation:

- `AssistantToolRegistry.swift` declares the existing tool inventory, argument types, required fields, safety classification, display labels, generated guide text and OpenAI/Anthropic/Gemini schema shapes. The executor remains the authority for scope, semantic validation and native approvals.
- `AssistantNativeToolProtocol.swift` decodes bounded, validated native call batches and renders correlated `ToolOutcome` results. It preserves complete assistant blocks, including Gemini thought signatures. Unknown arguments/names are rejected by the supplied registry validator; this wire adapter grants no permission to execute.
- Provider turns marked incomplete/truncated are rejected. This had a failing test before the guard was added.

Integration under test:

- The registry now supplies the execution inventory, native schemas and experiment-mode planner guide and labels. The text-envelope CLI adapter uses registry validation only when the experiment is enabled.
- API mode retains provider-native conversation history and correlated typed outcomes; parallel read-only and serialized mutation paths use the existing native approval gates. Disabling the experiment stops the active turn. It currently uses the selected large model without token streaming.
- `native_tool_http_test.py` exercises 18 mock HTTP scenarios across OpenAI, Anthropic and Gemini: approved, declined, read-only mutation attempt, truncated output, parallel reads and Stop during approval. No real API provider was contacted. `native_tool_session_test.py` checks unresolved-call correlation and rejected proposal auditing.
- Live provider evaluation remains required. B0 quality and injection results were retracted because fixture bodies were not exposed, so neither non-inferior quality nor injection rate nor speed improvement can be claimed. Keep the experiment off by default.

Contract sources inspected on 2026-12-07:

- [OpenAI function calling](https://developers.openai.com/api/docs/guides/function-calling): response call IDs and function-call outputs.
- [Anthropic tool calls](https://platform.claude.com/docs/en/agents-and-tools/tool-use/handle-tool-calls): tool-use IDs and typed result blocks.
- [Gemini function calling](https://ai.google.dev/gemini-api/docs/function-calling): function response association and preservation of model content/signatures.

Local tests: `native_tool_protocol_test.py`, `native_tool_registry_test.py`. The current integration passed a debug build, warning-free release build (138.56 seconds), 18 mock HTTP workflows, and the full local regression suite. No live API-path quality, latency or cost improvement is established.
