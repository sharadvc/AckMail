# AckMail 1.0.1

Fixes HTTP streaming completion handling on older macOS versions. The reader processes URLSession data callbacks directly, bounds response and line sizes, preserves redirect refusal, and serializes cancellation and total-deadline completion. The regression fixture now emits framed SSE with its content type, covering early completion, trickling deadlines, output limits and cancellation.

Apple Silicon, macOS 14+. Apple Development signed, intentionally not notarized. See [installation](Install.md) and [known limitations](KNOWN_LIMITATIONS.md). Real-provider certification and human VoiceOver acceptance remain unverified.
