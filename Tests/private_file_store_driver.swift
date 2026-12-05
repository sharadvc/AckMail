import Darwin
import Foundation
struct MailError: Error { init(_ value: String) {} }

@main enum FileStoreDriver {
    static func main() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ackmail-file-store-\(UUID().uuidString)")
        defer { unsetenv("BOOP_FAULT"); try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("fixture.bin")
        try PrivateFileStore.writeAtomically(Data("old".utf8), to: file)
        try PrivateFileStore.syncDirectory(directory)
        setenv("BOOP_FAULT", "fail-directory-fsync", 1)
        do {
            try PrivateFileStore.writeAtomically(Data("new".utf8), to: file)
            preconditionFailure("Directory sync failure was ignored")
        } catch {
            precondition((error as NSError).code == Int(EIO))
            let installed = try Data(contentsOf: file)
            precondition(installed == Data("new".utf8), "Fault must occur after rename")
        }
        unsetenv("BOOP_FAULT")
        try PrivateFileStore.writeAtomically(Data("durable".utf8), to: file)
        let permissions = (try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue
        precondition(permissions == 0o600)
        print("Atomic private write and post-rename directory-sync failure passed")
    }
}
