from pathlib import Path
import subprocess,tempfile,re
root=Path(__file__).resolve().parents[1]
p=root/'Sources/Boop/AssistantToolRegistry.swift'
assert p.exists(), 'Missing single tool registry'
checks=r'''
assert(Set(AssistantToolRegistry.tools.map(\.name)).count == AssistantToolRegistry.tools.count)
assert(AssistantToolRegistry.validate("read_message",["id":"a","offset":0]))
assert(!AssistantToolRegistry.validate("read_message",["id":"a","offset":true]))
assert(!AssistantToolRegistry.validate("read_message",["id":"a","offset":0.5]))
assert(!AssistantToolRegistry.validate("read_message",["id":"a","grantApproval":true]))
assert(!AssistantToolRegistry.validate("read_message",[:]))
assert(!AssistantToolRegistry.validate("made_up",[:]))
assert(AssistantToolRegistry.validate("prepare_schedule",[:]))
for tool in AssistantToolRegistry.tools {
 for provider in AssistantNativeToolProtocol.Provider.allCases {
  assert(JSONSerialization.isValidJSONObject(tool.schema(for:provider)))
 }
 assert(!tool.label.isEmpty && !tool.guide.isEmpty)
}
let expected:Set<String> = EXPECTED
assert(expected == Set(AssistantToolRegistry.tools.map(\.name)))
print("Tool registry: complete inventory, generated provider schemas/labels/guide, required fields, strict numeric and unknown-field validation passed")
'''
# Compare the current execution inventory; no new permissions may appear.
s=(root/'Sources/Boop/AssistantCapabilities.swift').read_text().split('static let toolGuide')[0]
names=set(re.findall(r'"([a-z_]+)"',s))
checks=checks.replace('EXPECTED','['+','.join('"'+x+'"' for x in sorted(names))+']')
with tempfile.TemporaryDirectory() as directory:
 path=Path(directory)/'main.swift'
 path.write_text(p.read_text()+'\n'+(root/'Sources/Boop/AssistantNativeToolProtocol.swift').read_text()+'\n'+(root/'Sources/Boop/ToolOutcome.swift').read_text()+'\n'+checks)
 binary=Path(directory)/'test'
 subprocess.run(['swiftc',str(path),'-o',str(binary)],check=True)
 subprocess.run([str(binary)],check=True)
