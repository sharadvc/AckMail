import Foundation

/// Blocking line-oriented TCP/TLS connection (used by IMAP and SMTP). Run on a background thread.
final class Conn {
    // IMAP/SMTP lines are metadata, not message bodies. A broken or hostile
    // server must not be able to grow the line buffer indefinitely.
    private static let maximumLineBytes = 1 * 1024 * 1024
    // Large messages are supported, but each literal is independently bounded
    // to keep a server-controlled literal length from exhausting app memory.
    private static let maximumLiteralBytes = 64 * 1024 * 1024
    private let inp: InputStream
    private let out: OutputStream
    private let host: String
    private let insecure: Bool
    private let stateLock = NSLock()
    private var timeoutWorkItem: DispatchWorkItem?
    private var buf = [UInt8]()
    private var bufOffset = 0
    private var readTmp = [UInt8](repeating: 0, count: 65536)
    private var _timedOut = false
    private var _closed = false
    var timedOut: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return _timedOut
    }

    init(host: String, port: Int, implicitTLS: Bool, insecure: Bool, deadline: TimeInterval = 45) throws {
        let purpose = (port == 143 || port == 993) ? "IMAP mail" : ((port == 465 || port == 587 || port == 25) ? "SMTP mail" : "Mail server")
        let auditID = ConnectionAudit.begin(host: host, port: port, purpose: purpose)
        let auditStart = Date()
        var connected = false
        defer { ConnectionAudit.finish(auditID, succeeded: connected, duration: Date().timeIntervalSince(auditStart)) }
        var r: Unmanaged<CFReadStream>?
        var w: Unmanaged<CFWriteStream>?
        CFStreamCreatePairWithSocketToHost(nil, host as CFString, UInt32(port), &r, &w)
        guard let r, let w else { throw MailError("Could not open a connection to \(host)") }
        let cfR = r.takeRetainedValue(), cfW = w.takeRetainedValue()
        CFReadStreamSetProperty(cfR, CFStreamPropertyKey(rawValue: kCFStreamPropertyShouldCloseNativeSocket), kCFBooleanTrue)
        CFWriteStreamSetProperty(cfW, CFStreamPropertyKey(rawValue: kCFStreamPropertyShouldCloseNativeSocket), kCFBooleanTrue)
        inp = cfR as InputStream
        out = cfW as OutputStream
        self.host = host
        self.insecure = insecure
        if implicitTLS { enableTLS() }
        inp.open(); out.open()
        // Wait for the socket to connect with a tight 1ms poll so connection establishment is instantaneous.
        let start = Date()
        while inp.streamStatus == .opening || out.streamStatus == .opening || inp.streamStatus == .notOpen {
            if Date().timeIntervalSince(start) > 15 { close(); throw MailError("Timed out connecting to \(host):\(port).") }
            usleep(1_000)
        }
        if inp.streamStatus == .error || out.streamStatus == .error || inp.streamStatus == .closed {
            let why = inp.streamError?.localizedDescription ?? out.streamError?.localizedDescription ?? "connection refused"
            close()
            throw MailError("Couldn't connect to \(host):\(port) (\(why)).")
        }
        connected = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let alreadyClosed = self._closed
            if !alreadyClosed { self._timedOut = true }
            self.stateLock.unlock()
            if !alreadyClosed { self.close() }
        }
        stateLock.lock()
        timeoutWorkItem = work
        stateLock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + deadline, execute: work)
    }

    deinit {
        close()
    }

    func enableTLS() {
        let level = StreamSocketSecurityLevel.negotiatedSSL
        inp.setProperty(level, forKey: .socketSecurityLevelKey)
        out.setProperty(level, forKey: .socketSecurityLevelKey)
        let settings = TLSCertificatePolicy.settings(host: host, insecure: insecure)
        let key = Stream.PropertyKey(kCFStreamPropertySSLSettings as String)
        inp.setProperty(settings, forKey: key)
        out.setProperty(settings, forKey: key)
    }

    func close() {
        stateLock.lock()
        let alreadyClosed = _closed
        _closed = true
        let work = timeoutWorkItem
        timeoutWorkItem = nil
        stateLock.unlock()
        work?.cancel()
        if !alreadyClosed {
            inp.close(); out.close()
        }
    }

    private func fail(_ fallback: String) -> MailError {
        if timedOut { return MailError("The server took too long to respond.") }
        return MailError(inp.streamError?.localizedDescription ?? out.streamError?.localizedDescription ?? fallback)
    }

    private func fill() throws {
        let n = try readTmp.withUnsafeMutableBufferPointer { ptr in
            guard let address = ptr.baseAddress, !ptr.isEmpty else { throw MailError("The receive buffer is unavailable.") }
            return inp.read(address, maxLength: ptr.count)
        }
        if n <= 0 { throw fail("Connection closed by the server.") }
        buf.append(contentsOf: readTmp[0..<n])
    }

    func readLine() throws -> Data {
        var scanned = bufOffset
        while true {
            let count = buf.count
            var found: Int? = nil
            var i = max(bufOffset, scanned > 0 ? scanned - 1 : 0)
            while i < count - 1 {
                if buf[i] == 13 && buf[i + 1] == 10 {
                    found = i
                    break
                }
                i += 1
            }
            if let idx = found {
                guard idx - bufOffset <= Self.maximumLineBytes else {
                    throw MailError("The mail server sent an oversized protocol line.")
                }
                let line = Data(buf[bufOffset..<idx])
                bufOffset = idx + 2
                if bufOffset >= 32768 {
                    buf.removeSubrange(0..<bufOffset)
                    bufOffset = 0
                }
                return line
            }
            guard count - bufOffset <= Self.maximumLineBytes else {
                throw MailError("The mail server sent an oversized protocol line.")
            }
            scanned = count
            try fill()
        }
    }

    func readBytes(_ n: Int) throws -> Data {
        guard n >= 0, n <= Self.maximumLiteralBytes else {
            throw MailError("The mail server sent an oversized message section.")
        }
        while (buf.count - bufOffset) < n { try fill() }
        let end = bufOffset + n
        let d = Data(buf[bufOffset..<end])
        bufOffset = end
        if bufOffset >= 32768 {
            buf.removeSubrange(0..<bufOffset)
            bufOffset = 0
        }
        return d
    }

    func write(_ s: String) throws { try write(Data(s.utf8)) }

    func write(_ d: Data) throws {
        let bytes = [UInt8](d)
        var off = 0
        while off < bytes.count {
            let n = try bytes[off...].withUnsafeBufferPointer { ptr in
                guard let address = ptr.baseAddress, !ptr.isEmpty else { throw MailError("The send buffer is unavailable.") }
                return out.write(address, maxLength: ptr.count)
            }
            if n <= 0 { throw fail("Could not send data to the server.") }
            off += n
        }
    }
}
