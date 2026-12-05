import Foundation

/// The existing cache and sync metadata writes share this small seam so tests
/// can interrupt or fail individual writes without touching a user's files.
protocol SyncSnapshotStorage {
    func write(_ data: Data, to url: URL) throws
    func removeLegacyIfPresent(_ url: URL)
}

struct PrivateSyncSnapshotStorage: SyncSnapshotStorage {
    func write(_ data: Data, to url: URL) throws {
        try PrivateFileStore.writeAtomically(data, to: url)
    }

    func removeLegacyIfPresent(_ url: URL) {
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

enum SyncSnapshotPersistence {
    static func write(cache: Data, validity: Data?, watermark: Data?,
                      cacheURL: URL, legacyURL: URL, validityURL: URL, watermarkURL: URL,
                      storage: SyncSnapshotStorage) {
        if (try? storage.write(cache, to: cacheURL)) != nil {
            storage.removeLegacyIfPresent(legacyURL)
        }
        if let validity { try? storage.write(validity, to: validityURL) }
        if let watermark { try? storage.write(watermark, to: watermarkURL) }
    }
}
