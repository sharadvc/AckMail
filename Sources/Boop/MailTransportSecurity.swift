enum MailTransportSecurity {
    /// Numeric loopback only: names can be redirected by DNS or hosts configuration.
    static func permitsPlaintext(host: String) -> Bool {
        ["127.0.0.1", "::1", "[::1]"].contains(host.lowercased())
    }
}
