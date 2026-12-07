# Phase B1: provider-native tools

Status: foundation in progress, not wired into inference, not enabled. This is not a claim that B1 is complete.

Implemented foundation:

- `AssistantToolRegistry.swift` declares the existing tool inventory, argument types, required fields, safety classification, display labels, generated guide text and OpenAI/Anthropic/Gemini schema shapes. The executor remains the authority for scope, semantic validation and native approvals.
- `AssistantNativeToolProtocol.swift` decodes bounded, validated native call batches and renders correlated `ToolOutcome` results. It preserves complete assistant blocks, including Gemini thought signatures. Unknown arguments/names are rejected by the supplied registry validator; this wire adapter grants no permission to execute.
- Provider turns marked incomplete/truncated are rejected. This had a failing test before the guard was added.

Remaining before B1 is implemented:

- Wire the canonical registry into planner metadata and UI labels without granting new tools.
- Add the off-by-default experiment setting and provider-native request/response paths.
- Feed typed results back through actual per-turn native histories; preserve parallel read-only / serialized mutation execution and every approval gate.
- Exercise the complete loop with local provider HTTP fixtures, then repeat the B0 live evaluation where accessible keys and consent exist.
- Keep the default off unless success and injection-proposal rates meet the baseline and round trips or p95 improve. A Codex CLI baseline alone cannot certify three untested API adapters.

Contract sources inspected on 2026-12-07:

- [OpenAI function calling](https://developers.openai.com/api/docs/guides/function-calling): response call IDs and function-call outputs.
- [Anthropic tool calls](https://platform.claude.com/docs/en/agents-and-tools/tool-use/handle-tool-calls): tool-use IDs and typed result blocks.
- [Gemini function calling](https://ai.google.dev/gemini-api/docs/function-calling): function response association and preservation of model content/signatures.

Local tests: `native_tool_protocol_test.py`, `native_tool_registry_test.py`. The debug and release builds passed without warnings, and the full local suite passed including these tests. No live API-path quality, latency or cost improvement is established.
