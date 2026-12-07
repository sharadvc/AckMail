"""Exercise the production tool parser without starting the app or invoking tools."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
agent = (root/'Sources/Boop/Agent.swift').read_text()
parser = agent[agent.index('    private static let toolOpenRegex'):agent.index('    static func describe(_ c: Call)')]
registry = (root/'Sources/Boop/AssistantCapabilities.swift').read_text().split('@MainActor')[0]
source = '\n'.join((root/'Sources/Boop'/name).read_text() for name in ['AssistantToolRegistry.swift','AssistantNativeToolProtocol.swift','ToolOutcome.swift']) + registry + '''
enum ParserFixture {
    struct Call { let name: String; let raw: String; let args: [String: Any] }
    static let supportedToolNames = AssistantCapabilities.all
''' + parser + '''
}
@main struct ParserTests {
    static func main() {
        UserDefaults.standard.setVolatileDomain(["ackmail.aiNativeTools":false],forName:UserDefaults.argumentDomain)
        let valid = #"<tool name="read_message">{"id":"fixture", "body":"literal </tool> 💌 {nested} "}</tool>"#
        precondition(ParserFixture.parseTools(valid).count == 1)
        precondition(ParserFixture.parseTools(valid + "\\n" + valid).count == 2)
        for input in ["Here is an example: " + valid, "`" + valid + "`", valid + " explanation", valid + #"<tool name="unknown">{}</tool>"#, valid + #"<tool name="mark_read">{broken}</tool>"#] {
            guard ParserFixture.parseTools(input).isEmpty else { print("FAIL: mixed example/malformed output became an executable tool batch"); exit(1) }
        }
        UserDefaults.standard.setVolatileDomain(["ackmail.aiNativeTools":true],forName:UserDefaults.argumentDomain)
        precondition(ParserFixture.parseTools(valid).isEmpty) // body is not a read_message argument
        precondition(ParserFixture.parseTools(#"<tool name="read_message">{"id":"fixture"}</tool>"#).count == 1)
        precondition(ParserFixture.parseTools(#"<tool name="read_message">{"id":"fixture","offset":true}</tool>"#).isEmpty)
        print("Tool parser accepts only complete tool-only envelopes; examples and partial batches refused")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='ackmail-tool-parser-') as directory:
    path = Path(directory)
    fixture = path/'parser.swift'
    fixture.write_text(source)
    binary = path/'test'
    subprocess.run(['swiftc', '-parse-as-library', str(fixture), '-o', str(binary)], check=True, timeout=60)
    subprocess.run([str(binary)], check=True, timeout=10)
