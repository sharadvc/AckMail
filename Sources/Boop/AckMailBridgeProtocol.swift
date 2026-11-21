import Foundation
import Darwin

enum AckMailBridgeProtocol {
    static var directory: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/NotchKit-MailBridge", isDirectory: true) }
    static var path: String { directory.appendingPathComponent("alert.sock").path }
    static func address() -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in bytes.withUnsafeBytes { buffer.copyBytes(from: $0) } }
        return address
    }
    static func send(_ data: Data) -> Bool {
        guard data.count <= 4096, var address = address() else { return false }
        var info = stat()
        guard lstat(directory.path, &info) == 0, info.st_uid == getuid(), (info.st_mode & S_IFMT) == S_IFDIR, (info.st_mode & 0o077) == 0 else { return false }
        let fd = socket(AF_UNIX, SOCK_DGRAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let sent = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { destination in
                data.withUnsafeBytes { sendto(fd, $0.baseAddress, $0.count, 0, destination, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
        }
        return sent == data.count
    }
}
struct AckMailBridgeEvent: Codable {
    let version: Int
    let id: String
    let sender: String
    let subject: String
    let created: Date
    var isValid: Bool { version == 1 && !id.isEmpty && id.utf8.count <= 256 && sender.count <= 160 && subject.count <= 240 && abs(created.timeIntervalSinceNow) < 60 }
}
