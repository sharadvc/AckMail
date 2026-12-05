import CryptoKit
import Foundation

/// Keeps recently opened RFC822 messages on disk for offline reading. The store is local-only,
/// skips unusually large messages, and prunes the oldest cached messages at a fixed size cap.
enum OfflineBodyStore {
    private static let writeLock = NSLock()
    private static let memoryCache: NSCache<NSString, NSData> = {
        let cache = NSCache<NSString, NSData>()
        cache.countLimit = 48
        cache.totalCostLimit = 32 * 1024 * 1024
        return cache
    }()
    private static var _lastFailure: StorageFailure?
    static var lastFailure: StorageFailure? {
        writeLock.lock(); defer { writeLock.unlock() }
        return _lastFailure
    }
    private static func recordFailureLocked(_ error: Error) {
        let failure = StorageFailure(.offlineBody, error: error)
        _lastFailure = failure
        StorageDiagnostics.record(failure)
    }
    private static var removedAccounts = Set<UUID>()
    private static let perMessageLimit = 12 * 1024 * 1024
    private static let totalLimit = 200 * 1024 * 1024

    private static func memoryKey(_ messageID: String, accountID: UUID) -> NSString {
        "\(accountID.uuidString)|\(messageID)" as NSString
    }

    static var testingRootDirectory: URL?
    private static var rootDirectory: URL {
        testingRootDirectory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop/OfflineBodies", isDirectory: true)
    }

    // Older releases used a global message-ID hash, which could not be erased
    // reliably when one account was removed. These are disposable offline
    // copies, so discard the unscoped cache once and scope all future data by account.
    private static let removeLegacyUnscopedCache: Void = {
        let root = rootDirectory
        do { try PrivateFileStore.secureDirectory(root) } catch { recordFailureLocked(error) }
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for file in files where file.lastPathComponent.range(of: #"^[0-9a-f]{64}\.eml$"#, options: .regularExpression) != nil {
            do { try FileManager.default.removeItem(at: file) } catch { recordFailureLocked(error) }
        }
    }()

    private static func directory(for accountID: UUID) -> URL {
        _ = removeLegacyUnscopedCache
        let directory = rootDirectory.appendingPathComponent(accountID.uuidString, isDirectory: true)
        do { try PrivateFileStore.secureDirectory(directory) } catch { recordFailureLocked(error) }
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
        let key = memoryKey(messageID, accountID: accountID)
        if let cached = memoryCache.object(forKey: key) { return cached as Data }
        let file = url(for: messageID, accountID: accountID)
        guard let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        memoryCache.setObject(data as NSData, forKey: key, cost: data.count)
        return data
    }

    static func contains(_ messageID: String, accountID: UUID) -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        guard !removedAccounts.contains(accountID) else { return false }
        if memoryCache.object(forKey: memoryKey(messageID, accountID: accountID)) != nil { return true }
        return FileManager.default.fileExists(atPath: url(for: messageID, accountID: accountID).path)
    }

    static func remove(accountID: UUID) throws {
        writeLock.lock(); defer { writeLock.unlock() }
        removedAccounts.insert(accountID)
        memoryCache.removeAllObjects()
        let path = directory(for: accountID)
        if FileManager.default.fileExists(atPath: path.path) {
            do { try FileManager.default.removeItem(at: path) }
            catch { recordFailureLocked(error); throw StorageFailure(.offlineBody, error: error) }
        }
    }

    static func invalidate(messageIDs: Set<String>, accountID: UUID) throws {
        writeLock.lock(); defer { writeLock.unlock() }
        for id in messageIDs {
            memoryCache.removeObject(forKey: memoryKey(id, accountID: accountID))
            do { try FileManager.default.removeItem(at: url(for: id, accountID: accountID)) }
            catch let error as CocoaError where error.code == .fileNoSuchFile {}
        }
    }

    /// An IMAP UID can be reused after a mailbox reset. Never serve a cached body
    /// under a different message's identifier when a Message-ID is available.
    static func matches(_ raw: Data, expectedMessageID: String) -> Bool {
        guard !expectedMessageID.isEmpty else { return true }
        let head = MIME.split(Data(raw.prefix(64 * 1024))).head
        guard let actual = MIME.headers(head)["message-id"]?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return actual.caseInsensitiveCompare(expectedMessageID.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }

    static func write(_ data: Data, for messageID: String, accountID: UUID) throws {
        guard !data.isEmpty, data.count <= perMessageLimit else { return }
        writeLock.lock(); defer { writeLock.unlock() }
        guard !removedAccounts.contains(accountID) else { return }
        let file = url(for: messageID, accountID: accountID)
        do {
            try PrivateFileStore.writeAtomically(data, to: file)
            try prune(in: directory(for: accountID), except: file)
            memoryCache.setObject(data as NSData, forKey: memoryKey(messageID, accountID: accountID), cost: data.count)
            _lastFailure = nil
        } catch {
            recordFailureLocked(error)
            throw StorageFailure(.offlineBody, error: error)
        }
    }

    private static func prune(in directory: URL, except newest: URL) throws {
        let files = try FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey]
        )
        let records = try files.compactMap { file -> (URL, Date, Int)? in
            let values = try file.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
            guard let date = values.contentModificationDate, let size = values.fileSize else { return nil }
            return (file, date, size)
        }
        var total = records.reduce(0) { $0 + $1.2 }
        for record in records.sorted(by: { $0.1 < $1.1 }) where total > totalLimit {
            guard record.0 != newest else { continue }
            try FileManager.default.removeItem(at: record.0)
            total -= record.2
        }
    }
}
