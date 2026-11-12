import Foundation

/// Atomic, owner-only local storage for assistant transcripts.
enum ChatHistoryFileStore {
    static func write(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try PrivateFileStore.secureDirectory(directory)
        try PrivateFileStore.writeAtomically(data, to: url)
    }
}
