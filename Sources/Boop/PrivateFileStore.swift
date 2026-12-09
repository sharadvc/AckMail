import Darwin
import Foundation
import os

struct StorageFailure: Error, LocalizedError, Equatable, Sendable {
    enum Area: String, Sendable { case mailOrganization, snoozedMail, assistantRules, accountSettings, offlineBody, searchIndex, sendQueue, backupRestore, moveReceipt, mailCache }
    let area: Area
    let code: Int
    init(_ area: Area, code: Int) { self.area = area; self.code = code }
    init(_ area: Area, error: Error) { self.init(area, code: (error as NSError).code) }
    var errorDescription: String? {
        let operation: String
        switch area {
        case .mailOrganization: operation = "Local mail labels and organization could not be saved or read."
        case .snoozedMail: operation = "Snoozed mail could not be saved. Your existing reminders were retained."
        case .assistantRules: operation = "Assistant rules could not be saved or read."
        case .accountSettings: operation = "Account settings could not be saved."
        case .offlineBody: operation = "An offline mail copy could not be saved or maintained."
        case .searchIndex: operation = "Local search storage needs attention. Cached-header search remains available."
        case .sendQueue: operation = "The send queue could not be saved. Check its status before retrying."
        case .backupRestore: operation = "Backup restore could not finish. The recovery copy was preserved."
        case .moveReceipt: operation = "Move recovery information could not be saved or cleaned up. Check both folders before retrying."
        case .mailCache: operation = "Saved local mail cache could not be read; AckMail will re-sync from your mail server."
        }
        return "\(operation) Storage error \(code). Check free disk space and permissions, then retry."
    }
}

enum StorageDiagnostics {
    private static let logger = Logger(subsystem: "com.sharad.boop", category: "storage")
    static func record(_ failure: StorageFailure) {
        logger.error("Storage failure area=\(failure.area.rawValue, privacy: .private) code=\(failure.code, privacy: .private)")
    }
}

/// Writes private app data atomically with owner-only directory and file permissions.
enum PrivateFileStore {
    static func syncDirectory(_ directory: URL) throws {
        // This fault is deliberately after rename so callers cannot mistake a
        // visible file for a durably committed generation.
        if let fault = getenv("BOOP_FAULT"), String(cString: fault) == "fail-directory-fsync" {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(EIO))
        }
        let descriptor = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        defer { Darwin.close(descriptor) }
        guard Darwin.fsync(descriptor) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }

    static func secureDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    }

    static func writeAtomically(_ data: Data, to destination: URL) throws {
        let directory = destination.deletingLastPathComponent()
        try secureDirectory(directory)
        let temporary = directory.appendingPathComponent(".private-\(UUID().uuidString).tmp")
        guard FileManager.default.createFile(
            atPath: temporary.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw MailError("Could not create a private data file.")
        }
        defer { try? FileManager.default.removeItem(at: temporary) }
        let handle = try FileHandle(forWritingTo: temporary)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
        } catch {
            try? handle.close()
            throw error
        }
        guard Darwin.rename(temporary.path, destination.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        try syncDirectory(directory)
    }
}
