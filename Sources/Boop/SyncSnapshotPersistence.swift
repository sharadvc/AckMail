import Foundation

/// The existing cache and sync metadata writes share this small seam so tests
/// can interrupt or fail individual writes without touching a user's files.
protocol SyncSnapshotStorage {
    func write(_ data: Data, to url: URL) throws
    func removeLegacyIfPresent(_ url: URL) throws
}

struct PrivateSyncSnapshotStorage: SyncSnapshotStorage {
    func write(_ data: Data, to url: URL) throws {
        try PrivateFileStore.writeAtomically(data, to: url)
    }

    func removeLegacyIfPresent(_ url: URL) throws {
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }
}
