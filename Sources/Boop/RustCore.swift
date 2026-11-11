import Foundation
import Darwin

/// Optional native core. A missing or incompatible library leaves mail functional using Swift.
enum RustCore {
    private typealias FindLine = @convention(c) (UnsafePointer<UInt8>?, Int, Int) -> Int
    private typealias DecodeQP = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?) -> Int
    private typealias NewUIDs = @convention(c) (UnsafePointer<UInt32>?, Int, UInt32, Bool, UnsafeMutablePointer<UInt32>?) -> Int
    private final class Library {
        let handle: UnsafeMutableRawPointer
        let findLine: FindLine
        let newUIDs: NewUIDs
        let decodeQP: DecodeQP
        init?(path: String) {
            guard let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else { return nil }
            guard let line = dlsym(handle, "boop_find_crlf"), let uids = dlsym(handle, "boop_new_uids"), let qp = dlsym(handle, "boop_decode_qp") else {
                dlclose(handle); return nil
            }
            self.handle = handle
            findLine = unsafeBitCast(line, to: FindLine.self)
            newUIDs = unsafeBitCast(uids, to: NewUIDs.self)
            decodeQP = unsafeBitCast(qp, to: DecodeQP.self)
        }
        deinit { dlclose(handle) }
    }
    private static let library: Library? = {
        let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Frameworks/libboop_core.dylib").path
        return Library(path: bundled)
    }()
    static var isAvailable: Bool { library != nil }

    static func lineEnd(in bytes: [UInt8], scanned: Int) -> Int? {
        guard bytes.count >= 2 else { return nil }
        if let library {
            let index = bytes.withUnsafeBufferPointer { library.findLine($0.baseAddress, $0.count, max(0, scanned)) }
            return index >= 0 && index < bytes.count - 1 ? index : nil
        }
        var i = max(0, scanned - 1)
        while i < bytes.count - 1 {
            if bytes[i] == 13 && bytes[i + 1] == 10 { return i }
            i += 1
        }
        return nil
    }

    static func decodeQuotedPrintable(_ bytes: [UInt8]) -> Data? {
        guard let library else { return nil }
        guard !bytes.isEmpty else { return Data() }
        var output = [UInt8](repeating: 0, count: bytes.count)
        let count = bytes.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { library.decodeQP(input.baseAddress, input.count, $0.baseAddress) }
        }
        guard count >= 0 && count <= output.count else { return nil }
        return Data(output.prefix(count))
    }

    static func newUIDs(_ uids: [UInt32], known: UInt32?) -> Set<UInt32> {
        guard let library, !uids.isEmpty else { return Set(uids.filter { uid in known.map { uid > $0 } ?? true }) }
        var output = [UInt32](repeating: 0, count: uids.count)
        let count = uids.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { out in
                library.newUIDs(input.baseAddress, input.count, known ?? 0, known != nil, out.baseAddress)
            }
        }
        guard count >= 0 && count <= output.count else { return [] }
        return Set(output.prefix(count))
    }
}
