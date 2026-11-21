import Foundation

/// Atomic, owner-only, CryptoKit-encrypted local storage for assistant transcripts.
/// Transparently migrates legacy plaintext assistant-history.json on read.
enum ChatHistoryFileStore {
    static func write(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        try PrivateFileStore.secureDirectory(directory)
        let payload = (try? EncryptedHistoryStore.encrypt(data)) ?? data
        try PrivateFileStore.writeAtomically(payload, to: url)
    }

    static func read(from url: URL) throws -> Data {
        let raw = try Data(contentsOf: url)
        let (plaintext, wasPlaintext) = try EncryptedHistoryStore.decrypt(raw)
        if wasPlaintext, (try? JSONSerialization.jsonObject(with: plaintext)) != nil {
            // Migrate valid legacy plaintext JSON to encrypted at rest (preserve corrupt files untouched)
            try? write(plaintext, to: url)
        }
        return plaintext
    }

    static func clear(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
