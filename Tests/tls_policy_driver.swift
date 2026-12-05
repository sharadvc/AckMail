import Foundation

@main enum TLSPolicyDriver {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        let root = try Data(contentsOf: directory.appendingPathComponent("ca.der"))
        let valid = try Data(contentsOf: directory.appendingPathComponent("valid.der"))
        let wrong = try Data(contentsOf: directory.appendingPathComponent("wrong.der"))
        let expired = try Data(contentsOf: directory.appendingPathComponent("expired.der"))
        precondition(TLSCertificatePolicy.evaluate(certificates: [valid], host: "localhost", anchors: [root]))
        precondition(!TLSCertificatePolicy.evaluate(certificates: [wrong], host: "localhost", anchors: [root]))
        precondition(!TLSCertificatePolicy.evaluate(certificates: [expired], host: "localhost", anchors: [root]))
        precondition(!TLSCertificatePolicy.evaluate(certificates: [root], host: "localhost"))
        print("Platform SSL policy rejects wrong host, expired leaf and untrusted self-signed certificate")
    }
}
