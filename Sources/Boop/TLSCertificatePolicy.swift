import Foundation
import Security

enum TLSCertificatePolicy {
    static func settings(host: String, insecure: Bool) -> NSDictionary {
        [
            kCFStreamSSLPeerName as String: host,
            kCFStreamSSLValidatesCertificateChain as String: !insecure,
        ]
    }

    /// Exercises the platform SSL policy with isolated anchors, without changing Keychain trust.
    static func evaluate(certificates: [Data], host: String, anchors: [Data]? = nil) -> Bool {
        let chain = certificates.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
        guard chain.count == certificates.count, !chain.isEmpty else { return false }
        var trust: SecTrust?
        guard SecTrustCreateWithCertificates(chain as CFArray, SecPolicyCreateSSL(true, host as CFString), &trust) == errSecSuccess,
              let trust else { return false }
        if let anchors {
            let roots = anchors.compactMap { SecCertificateCreateWithData(nil, $0 as CFData) }
            guard roots.count == anchors.count,
                  SecTrustSetAnchorCertificates(trust, roots as CFArray) == errSecSuccess,
                  SecTrustSetAnchorCertificatesOnly(trust, true) == errSecSuccess else { return false }
        }
        return SecTrustEvaluateWithError(trust, nil)
    }
}
