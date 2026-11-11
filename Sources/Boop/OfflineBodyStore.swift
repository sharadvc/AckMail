import CryptoKit
import Foundation

/// Keeps recently opened RFC822 messages on disk for offline reading. The store is local-only,
/// skips unusually large messages, and prunes the oldest cached messages at a fixed size cap.
enum OfflineBodyStore {
    private static let writeLock = NSLock()
    private static let memoryCache = NSCache<NSString, NSData>()
    private static let perMessageLimit = 12 * 1024 * 1024
    private static let totalLimit = 200 * 1024 * 1024

    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop/OfflineBodies", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    static func cacheKey(for messageID: String) -> String {
        let hex = Array("0123456789abcdef".utf8)
        var bytes = [UInt8](); bytes.reserveCapacity(68)
        for byte in SHA256.hash(data: Data(messageID.utf8)) {
            bytes.append(hex[Int(byte >> 4)]); bytes.append(hex[Int(byte & 15)])
        }
        bytes.append(contentsOf: ".eml".utf8)
        return String(decoding: bytes, as: UTF8.self)
    }

    static func cachedKeys() -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
    }

    private static func url(for messageID: String) -> URL {
        directory.appendingPathComponent(cacheKey(for: messageID))
    }

    static func read(_ messageID: String) -> Data? {
        let key = messageID as NSString
        if let cached = memoryCache.object(forKey: key) { return cached as Data }
        let file = url(for: messageID)
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        memoryCache.setObject(data as NSData, forKey: key)
        return data
    }

    static func contains(_ messageID: String) -> Bool {
        if memoryCache.object(forKey: messageID as NSString) != nil { return true }
        return FileManager.default.fileExists(atPath: url(for: messageID).path)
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

    static func write(_ data: Data, for messageID: String) {
        guard !data.isEmpty, data.count <= perMessageLimit else { return }
        memoryCache.setObject(data as NSData, forKey: messageID as NSString)
        writeLock.lock(); defer { writeLock.unlock() }
        let file = url(for: messageID)
        do {
            try data.write(to: file, options: .atomic)
            prune(except: file)
        } catch { }
    }

    private static func prune(except newest: URL) {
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
