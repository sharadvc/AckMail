from pathlib import Path
s=Path('Sources/Boop/AssistantBenchmark.swift').read_text()
assert 'BOOP_ACKAI_LIVE_BENCH' in s and 'count >= 30' in s
run=s[s.index('static func run(count:'):]
assert run.index('no provider-enforced spending cap can currently be verified') < run.index('AIConsentStore.hasConsented(engine: engine)')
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

# A missing provider-enforced cap must stop before the app or fixture server starts.
import json, os, subprocess, tempfile
with tempfile.TemporaryDirectory() as directory:
 output=Path(directory)/'study.json'
 result=subprocess.run(['python3','-B','Tests/run_ackai_benchmark.py','--iterations','30','--output',str(output)],
                       env=dict(os.environ,BOOP_ACKAI_LIVE_BENCH='1',BOOP_ACKAI_BENCH_ENGINE='codex'),capture_output=True,text=True)
 queue=json.loads(output.with_suffix('.json.study-queue.json').read_text())
 assert result.returncode != 0 and 'provider-enforced' in result.stderr
 assert queue['status'].startswith('incomplete (0/') and queue['headlineRates'] is None
 assert not output.exists()
print('Live run fails closed without a verifiable provider-enforced cap and saves an incomplete checkpoint')
