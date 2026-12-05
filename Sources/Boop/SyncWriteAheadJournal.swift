import Foundation

/// A complete pending snapshot. This journal is prepared before touching any
/// of the existing files and replayed in full before the files are read.
enum SyncWriteAheadJournal {
    struct Snapshot: Codable, Equatable {
        let cache: Data
        let validity: Data
        let watermark: Data
    }

    static func journalURL(in directory: URL) -> URL {
        directory.appendingPathComponent("sync-snapshot.pending")
    }

    static func commit(_ snapshot: Snapshot, in directory: URL,
                       storage: SyncSnapshotStorage) throws {
        let journal = journalURL(in: directory)
        // An unresolved previous transaction must be replayed, never replaced.
        try recover(in: directory, storage: storage)
        let data = try PropertyListEncoder().encode(snapshot)
        try storage.write(data, to: journal)
        try apply(snapshot, in: directory, storage: storage)
        try FileManager.default.removeItem(at: journal)
        try PrivateFileStore.syncDirectory(directory)
    }

    static func recover(in directory: URL, storage: SyncSnapshotStorage) throws {
        let journal = journalURL(in: directory)
        guard FileManager.default.fileExists(atPath: journal.path) else { return }
        let snapshot = try PropertyListDecoder().decode(Snapshot.self, from: Data(contentsOf: journal))
        try apply(snapshot, in: directory, storage: storage)
        try FileManager.default.removeItem(at: journal)
        try PrivateFileStore.syncDirectory(directory)
    }

    private static func apply(_ snapshot: Snapshot, in directory: URL,
                              storage: SyncSnapshotStorage) throws {
        try storage.write(snapshot.cache, to: directory.appendingPathComponent("cache.bin"))
        try storage.write(snapshot.validity, to: directory.appendingPathComponent("uid-validity.json"))
        try storage.write(snapshot.watermark, to: directory.appendingPathComponent("inbox-watermarks.json"))
    }
}
