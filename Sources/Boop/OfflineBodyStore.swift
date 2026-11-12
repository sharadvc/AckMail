import CryptoKit
import Foundation

/// Keeps recently opened RFC822 messages on disk for offline reading. The store is local-only,
/// skips unusually large messages, and prunes the oldest cached messages at a fixed size cap.
enum OfflineBodyStore {
    private static let writeLock = NSLock()
    private static let memoryCache = NSCache<NSString, NSData>()
    private static var removedAccounts = Set<UUID>()
    private static let perMessageLimit = 12 * 1024 * 1024
    private static let totalLimit = 200 * 1024 * 1024

    private static var rootDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop/OfflineBodies", isDirectory: true)
    }

    // Older releases used a global message-ID hash, which could not be erased
    // reliably when one account was removed. These are disposable offline
    // copies, so discard the unscoped cache once and scope all future data by account.
    private static let removeLegacyUnscopedCache: Void = {
        let root = rootDirectory
        try? PrivateFileStore.secureDirectory(root)
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for file in files where file.lastPathComponent.range(of: #"^[0-9a-f]{64}\.eml$"#, options: .regularExpression) != nil {
            try? FileManager.default.removeItem(at: file)
        }
    }()

    private static func directory(for accountID: UUID) -> URL {
        _ = removeLegacyUnscopedCache
        let directory = rootDirectory.appendingPathComponent(accountID.uuidString, isDirectory: true)
        try? PrivateFileStore.secureDirectory(directory)
        return directory
    }

    static func cacheKey(for messageID: String, accountID: UUID) -> String {
        let hex = Array("0123456789abcdef".utf8)
        var bytes = [UInt8](); bytes.reserveCapacity(68)
        for byte in SHA256.hash(data: Data("\(accountID.uuidString)|\(messageID)".utf8)) {
            bytes.append(hex[Int(byte >> 4)]); bytes.append(hex[Int(byte & 15)])
        }
        bytes.append(contentsOf: ".eml".utf8)
        return String(decoding: bytes, as: UTF8.self)
    }

    static func cachedKeys(accountID: UUID) -> Set<String> {
        writeLock.lock(); defer { writeLock.unlock() }
        guard !removedAccounts.contains(accountID) else { return [] }
        return Set((try? FileManager.default.contentsOfDirectory(atPath: directory(for: accountID).path)) ?? [])
    }

    private static func url(for messageID: String, accountID: UUID) -> URL {
        directory(for: accountID).appendingPathComponent(cacheKey(for: messageID, accountID: accountID))
    }

    static func read(_ messageID: String, accountID: UUID) -> Data? {
        writeLock.lock(); defer { writeLock.unlock() }
        guard !removedAccounts.contains(accountID) else { return nil }
        let key = messageID as NSString
        if let cached = memoryCache.object(forKey: key) { return cached as Data }
        let file = url(for: messageID, accountID: accountID)
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        memoryCache.setObject(data as NSData, forKey: key)
        return data
    }

    static func contains(_ messageID: String, accountID: UUID) -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        guard !removedAccounts.contains(accountID) else { return false }
        if memoryCache.object(forKey: messageID as NSString) != nil { return true }
        return FileManager.default.fileExists(atPath: url(for: messageID, accountID: accountID).path)
    }

    static func remove(accountID: UUID) {
        writeLock.lock(); defer { writeLock.unlock() }
        removedAccounts.insert(accountID)
        memoryCache.removeAllObjects()
        try? FileManager.default.removeItem(at: directory(for: accountID))
    }

    /// An IMAP UID can be reused after a mailbox reset. Never serve a cached body
    /// under a different message's identifier when a Message-ID is available.
    static func matches(_ raw: Data, expectedMessageID: String) -> Bool {
        guard !expectedMessageID.isEmpty else { return true }
        let head = String(decoding: raw.prefix(4096), as: UTF8.self)
        guard let range = head.range(of: "message-id:", options: .caseInsensitive) else { return true }
        let rest = head[range.upperBound...].trimmingCharacters(in: .whitespaces)
        let line = rest.components(separatedBy: "\r\n").first ?? rest.components(separatedBy: "\n").first ?? ""
        return line.caseInsensitiveCompare(expectedMessageID) == .orderedSame || line.contains(expectedMessageID)
    }

    static func write(_ data: Data, for messageID: String, accountID: UUID) {
        guard !data.isEmpty, data.count <= perMessageLimit else { return }
        writeLock.lock(); defer { writeLock.unlock() }
        guard !removedAccounts.contains(accountID) else { return }
        memoryCache.setObject(data as NSData, forKey: messageID as NSString)
        let file = url(for: messageID, accountID: accountID)
        do {
            try PrivateFileStore.writeAtomically(data, to: file)
            prune(in: directory(for: accountID), except: file)
        } catch { }
    }

    private static func prune(in directory: URL, except newest: URL) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        ) else { return }
        let records = files.compactMap { file -> (URL, Date, Int)? in
            guard let values = try? file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
                  let date = values.contentModificationDate, let size = values.fileSize else { return nil }
            return (file, date, size)
        }
        var total = records.reduce(0) { $0 + $1.2 }
        for record in records.sorted(by: { $0.1 < $1.1 }) where total > totalLimit {
            guard record.0 != newest else { continue }
            try? FileManager.default.removeItem(at: record.0)
            total -= record.2
        }
    }
}
