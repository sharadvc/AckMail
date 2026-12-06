# AckMail 1.0.4

Build 7. Apple Silicon, macOS 14 or later.

- Keep AckAI reviews within selected accounts and requested filters. Prevent incidental mail reads and preserve message identity when opening attachments.
- Enforce request exclusions, bounded turns and cancellation deadlines. Preserve completed action receipts when stopped or regenerated; declining an action ends the request.
- Save rules, organization and snooze changes before reporting completion. Preserve existing data and report storage failures.
- Isolate Codex native tools and configuration; disable Claude custom hooks and tools. Keep mail mutations behind AckMail's native approval.
- Warn when approval follows untrusted content. Start fresh model context after body-access reduction or mailbox reset, and when continuing archived chats.
- Remove disconnected automation settings and describe saved rules as templates. Generic tool responses use neutral indicators.

Read [installation](Install.md), [known limitations](KNOWN_LIMITATIONS.md) and the [audit evidence](AckAI_Execution_Hardening.md). The signed download is intentionally not notarized. Real-provider certification, managed CLI policy, VoiceOver acceptance and Instruments targets remain unverified. The expanded AckAI tools and typed outcome migration listed in known limitations are unfinished; this release does not claim those capabilities.
