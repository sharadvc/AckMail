from pathlib import Path
s=Path('Sources/Boop/AssistantBenchmark.swift').read_text()
assert 'BOOP_ACKAI_LIVE_BENCH' in s and 'count >= 30' in s
assert 'AIConsentStore.hasConsented(engine: engine)' in s
assert 'grantConsent' not in s
assert 'feature == "draft_reply"' in s and 'requestedID == seed.id' in s
assert 'if !live { completion =' in s
print('Live-mode opt-in, minimum N, consent and synthetic draft-only approval contracts passed')

assert "testingAllowedTools" in s
assert 'model.assistantInstructions = ""' in s

runner=Path('Tests/run_ackai_benchmark.py').read_text()
assert '["-ackmail.aiDailyCostCapUSD","5"] if live else []' in runner
evals=Path('Sources/Boop/AssistantLiveEvals.swift').read_text()
assert 'case .exceeded = AIUsageTracker.shared.checkBudget()' in evals
assert 'line?.tool == "set_follow_up_reminder"' in evals
assert 'Live evaluations require isolated stores and loopback accounts.' in evals
print('Live benchmark keeps the $5 process-local cap and refuses exhausted-budget evaluations')
