from pathlib import Path
import subprocess,tempfile
root=Path(__file__).resolve().parents[1]
s=(root/'Sources/Boop/CodexBenchmarkUsage.swift').read_text().replace('#if DEBUG','').replace('#endif','')
checks=r'''
let collector = CodexBenchmarkUsage()
collector.ingest("{\"type\":\"item.completed\",\"usage\":{\"input_tokens\":999}}\n{\"type\":\"turn.completed\",\"usage\":{\"input_tokens\":100,\"cached_input_tokens\":80,\"output_tokens\":20}}")
assert(collector.snapshot?.input == 100 && collector.snapshot?.cachedInput == 80 && collector.snapshot?.output == 20)
collector.ingest("{broken}\n{\"type\":\"turn.completed\",\"usage\":{\"input_tokens\":-1,\"output_tokens\":5}}")
assert(collector.snapshot?.input == 100)
assert(CodexBenchmarkUsage().snapshot == nil)
print("Codex usage: numeric completion events only; absent, malformed and negative values excluded")
'''
with tempfile.TemporaryDirectory() as directory:
 p=Path(directory)/'main.swift';p.write_text(s+checks)
 binary=Path(directory)/'test'
 subprocess.run(['swiftc',str(p),'-o',str(binary)],check=True)
 subprocess.run([str(binary)],check=True)
