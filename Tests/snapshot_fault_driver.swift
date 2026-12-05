import Darwin
import Foundation

struct MailError: Error { init(_ message: String) {} }

struct FaultStorage: SyncSnapshotStorage {
    let base = PrivateSyncSnapshotStorage()
    func write(_ data: Data, to url: URL) throws {
        if ProcessInfo.processInfo.environment["BOOP_FAULT"] == "fail-\(url.lastPathComponent)" {
            throw MailError("Injected write failure")
        }
        try base.write(data, to: url)
        if ProcessInfo.processInfo.environment["BOOP_FAULT"] == "after-\(url.lastPathComponent)" {
            kill(getpid(), SIGKILL)
        }
    }
    func removeLegacyIfPresent(_ url: URL) throws { try base.removeLegacyIfPresent(url) }
}

@main
struct Driver {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else { exit(2) }
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        // Refuse to operate anywhere other than the temporary test tree.
        let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path + "/"
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(parent),
              directory.lastPathComponent.hasPrefix("ackmail-snapshot-fault-") else { exit(2) }
        let urls = ["cache", "validity", "watermark"].map { directory.appendingPathComponent($0) }
        let old = Data("old".utf8), new = Data("new".utf8)
        for url in urls { try PrivateFileStore.writeAtomically(old, to: url) }
        SyncSnapshotPersistence.write(cache: new, validity: new, watermark: new,
            cacheURL: urls[0], legacyURL: directory.appendingPathComponent("legacy"),
            validityURL: urls[1], watermarkURL: urls[2], storage: FaultStorage())
    }
}

// Historical intentionally non-atomic baseline, never compiled into the app.
enum SyncSnapshotPersistence {
    static func write(cache: Data, validity: Data?, watermark: Data?,
                      cacheURL: URL, legacyURL: URL, validityURL: URL, watermarkURL: URL,
                      storage: SyncSnapshotStorage) {
        if (try? storage.write(cache, to: cacheURL)) != nil {
            try? storage.removeLegacyIfPresent(legacyURL)
        }
        if let validity { try? storage.write(validity, to: validityURL) }
        if let watermark { try? storage.write(watermark, to: watermarkURL) }
    }
}
