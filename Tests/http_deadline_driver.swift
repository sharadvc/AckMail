import Foundation

@main enum HTTPDeadlineDriver {
    static func main() async throws {
        guard CommandLine.arguments.count == 3, let url = URL(string: CommandLine.arguments[2]) else { exit(2) }
        let mode = CommandLine.arguments[1]
        if mode == "output" {
            var output = BoundedTextOutput(maximumBytes: 8)
            try output.append("éééé")
            do { try output.append("x"); preconditionFailure("Output cap ignored UTF-8 size") }
            catch HTTPTransferError.outputTooLarge { precondition(output.text == "éééé") }
            print("UTF-8 output cap passed")
            return
        }
        if mode == "cancel" {
            let task = Task {
                try await BoundedHTTPTransfer.read(URLRequest(url: url), timeout: 3, onLine: { _ in true })
            }
            try await Task.sleep(nanoseconds: 50_000_000)
            task.cancel()
            do { _ = try await task.value; preconditionFailure("Cancellation ignored") }
            catch is CancellationError { }
            print("Streaming cancellation passed")
            return
        }
        let started = Date()
        do {
            let (_, response) = try await BoundedHTTPTransfer.read(URLRequest(url: url), timeout: mode == "deadline" ? 0.2 : 3,
                maximumBytes: 4096, maximumLineBytes: 128, onLine: mode == "response" ? nil : { _ in mode != "done" })
            if mode == "redirect" {
                precondition((response as? HTTPURLResponse)?.statusCode == 307)
            } else { precondition(mode == "success" || mode == "done", "Unbounded response accepted") }
        } catch {
            switch mode {
            case "line": guard case HTTPTransferError.lineTooLarge = error else { throw error }
            case "response": guard case HTTPTransferError.responseTooLarge = error else { throw error }
            case "deadline":
                precondition((error as NSError).code == NSURLErrorTimedOut)
                precondition(Date().timeIntervalSince(started) < 2, "Total deadline reset by trickle")
            default: throw error
            }
        }
        print("Bounded HTTP fixture passed")
    }
}
