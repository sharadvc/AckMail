"""The actual call-record schema must preserve absent TTFT rather than invent one."""
from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
source=(root/'Sources/Boop/PerfTelemetry.swift').read_text()
schema=source[:source.index('/// Daily aggregated totals')]
driver='''
@main struct Main {
static func main() throws {
 let record = AICallRecord(id: UUID(), timestamp: Date(), engine: "fixture", model: "fixture", purpose: "test", isBackground: false, ttftMs: nil, totalMs: 900, tokensIn: 0, tokensOut: 0, toolCalls: 0, estimatedCostUSD: 0, promptBreakdown: nil, succeeded: true, error: nil)
 let encoded = try JSONEncoder().encode(record)
 let decoded = try JSONDecoder().decode(AICallRecord.self, from: encoded)
 precondition(decoded.ttftMs == nil && decoded.totalMs == 900)
 var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
 legacy["ttftMs"] = 12
 let restored = try JSONDecoder().decode(AICallRecord.self, from: JSONSerialization.data(withJSONObject: legacy))
 precondition(restored.ttftMs == 12)
 print("Absent TTFT stays nil; existing numeric records remain readable")
}
}
'''
with tempfile.TemporaryDirectory(prefix='ackai-ttft-') as directory:
 path=Path(directory); swift=path/'test.swift';swift.write_text(schema+driver)
 subprocess.run(['swiftc','-parse-as-library',str(swift),'-o',str(path/'test')],check=True,timeout=60)
 subprocess.run([str(path/'test')],check=True,timeout=10)
assert 'firstToken.firstMilliseconds ?? elapsedMs' not in (root/'Sources/Boop/Assistant.swift').read_text()
