import Darwin
import Foundation

struct MailError: Error { init(_ message: String) {} }

struct JournalFaultStorage: SyncSnapshotStorage {
    func write(_ data: Data, to url: URL) throws {
        let fault = ProcessInfo.processInfo.environment["BOOP_FAULT"] ?? ""
        if fault == "fail-" + url.lastPathComponent { throw MailError("injected") }
        try PrivateFileStore.writeAtomically(data, to: url)
        if fault == "after-" + url.lastPathComponent { kill(getpid(), SIGKILL) }
    }
    func removeLegacyIfPresent(_ url: URL) {}
}

@main struct Driver {
    static func main() throws {
        guard CommandLine.arguments.count == 3 else { exit(2) }
        let dir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true).resolvingSymlinksInPath().standardizedFileURL
        let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard dir.path.hasPrefix(parent), dir.lastPathComponent.hasPrefix("ackmail-journal-test-") else { exit(2) }
        let store = JournalFaultStorage()
        if CommandLine.arguments[1] == "recover" {
            try SyncWriteAheadJournal.recover(in: dir, storage: store)
        } else if CommandLine.arguments[1] == "commit" {
            let data = Data("new".utf8)
            try SyncWriteAheadJournal.commit(.init(cache: data, validity: data, watermark: data), in: dir, storage: store)
        } else { exit(2) }
    }
}
