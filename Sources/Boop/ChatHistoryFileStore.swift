import Foundation

/// Atomic, owner-only, CryptoKit-encrypted local storage for assistant transcripts.
/// Transparently migrates legacy plaintext assistant-history.json on read.
enum ChatHistoryFileStore {
    static func write(_ data: Data, to url: URL, overrideKeyData: Data? = nil) throws {
        let directory = url.deletingLastPathComponent()
        try PrivateFileStore.secureDirectory(directory)
        let payload = try EncryptedHistoryStore.encrypt(data, overrideKeyData: overrideKeyData)
        try PrivateFileStore.writeAtomically(payload, to: url)
    }

    static func read(from url: URL, overrideKeyData: Data? = nil) throws -> Data {
        let raw = try Data(contentsOf: url)
        let (plaintext, wasPlaintext) = try EncryptedHistoryStore.decrypt(raw, overrideKeyData: overrideKeyData)
        if wasPlaintext, (try? JSONSerialization.jsonObject(with: plaintext)) != nil {
            // Surface migration errors so the caller does not report successful
            // encrypted history while the old plaintext remains on disk.
            try write(plaintext, to: url, overrideKeyData: overrideKeyData)
        }
        return plaintext
    }

    static func clear(at url: URL) {
        try? FileManager.default.removeItem(at: url)
    }
}
