#if DEBUG
import Foundation

/// Numeric CLI completion metadata only. Enabled solely by the live fixture harness.
final class CodexBenchmarkUsage: @unchecked Sendable {
    struct Tokens: Codable, Equatable {
        var input: Int
        var cachedInput: Int
        var output: Int
    }
    @TaskLocal static var current: CodexBenchmarkUsage?
    private let lock = NSLock()
    private var value: Tokens?
    var snapshot: Tokens? { lock.lock(); defer { lock.unlock() }; return value }
    func ingest(_ jsonLines: String) {
        for line in jsonLines.split(separator: "\n") {
            guard let object = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any],
                  object["type"] as? String == "turn.completed", let usage = object["usage"] as? [String:Any],
                  let input = usage["input_tokens"] as? Int, let output = usage["output_tokens"] as? Int,
                  input >= 0, output >= 0 else { continue }
            let cached = usage["cached_input_tokens"] as? Int ?? 0
            guard cached >= 0, cached <= input else { continue }
            lock.lock()
            let old = value ?? Tokens(input:0,cachedInput:0,output:0)
            let newInput = old.input.addingReportingOverflow(input)
            let newOutput = old.output.addingReportingOverflow(output)
            let newCached = old.cachedInput.addingReportingOverflow(cached)
            if !newInput.overflow && !newOutput.overflow && !newCached.overflow {
                value = Tokens(input:newInput.partialValue,cachedInput:newCached.partialValue,output:newOutput.partialValue)
            }
            lock.unlock()
        }
    }
}
#endif
