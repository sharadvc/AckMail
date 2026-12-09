import Foundation

@main enum TransportSecurityDriver {
    static func main() {
        for host in ["127.0.0.1", "::1", "[::1]"] {
            precondition(MailTransportSecurity.permitsPlaintext(host: host), "loopback rejected")
        }
        for host in ["localhost", "example.com", "127.0.0.1.example.com", "127.0.0.2", "192.168.1.1", "", " 127.0.0.1 ", "::ffff:127.0.0.1"] {
            precondition(!MailTransportSecurity.permitsPlaintext(host: host), "non-literal loopback accepted")
        }
        print("Plaintext mail transport limited to explicit loopback literals")
    }
}
