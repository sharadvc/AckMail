# AckMail 1.0.4 verification

Build 7. No real mailbox was used for these checks.

| Environment | Result | Evidence |
| --- | --- | --- |
| Clean local release build | PASS, 339.57 seconds, zero warnings | `swift package clean` then `swift build -c release` |
| Full local regression runner | PASS | `python3 -B Tests/local_regressions.py`; 38 Python unittest cases plus Swift headless/standalone fixtures |
| Adversarial AckAI workflows | PASS | `--agentworkflowtest`: exclusions, scope, decline, regeneration, deadlines, completed receipts, untrusted provenance, privacy reduction, archived history |
| Codex and Claude subprocess isolation | PASS, loopback only | `Tests/assistant_cli_isolation_test.py`, `Tests/assistant_claude_isolation_test.py` |
| Rust | 3 passed, zero failed | `cargo test --locked --manifest-path rust/boop-core/Cargo.toml` |
| Dovecot default | 6 passed | `Tests/dovecot_live_test.py --variant default` |
| Dovecot without MOVE | 6 passed | `--variant no-move` |
| Dovecot without MOVE/UIDPLUS | 6 passed, unsafe fallback refused | `--variant neither` |
| Dovecot COPYUID hidden | 8 passed; Message-ID fallback and ambiguous/missing identity refusal exercised | `--variant no-copyuid` |
| Real mail providers and live AI reasoning | UNVERIFIED | No real account mutation or external model inference performed |
| Managed CLI policy, VoiceOver, Instruments and Intel | UNVERIFIED | External acceptance remains required |

The dedicated Dovecot VM and test containers were removed. Runtime logs and per-case Dovecot JSON reports were generated under `/tmp/ackmail-1.0.4-*`; these files are local diagnostics, not release assets. The release packaging script independently verifies signatures, metadata, Rust loading, headless entry points, extracted ZIP integrity and checksum. The artifact test requires the embedded source revision to match the packaging checkout.

GitHub CI and published assets must be checked on the release commit. Local results above do not imply hosted CI or a real-provider certification. The final published status is available on the repository's Actions page and v1.0.4 release page.
