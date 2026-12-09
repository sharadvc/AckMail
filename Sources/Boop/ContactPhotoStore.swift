import AppKit
import Contacts
import CryptoKit
import Foundation

extension Notification.Name {
    static let ackmailContactsAccessChanged = Notification.Name("ackmailContactsAccessChanged")
}

/// Looks up sender images first from local Contacts, then from Gravatar.
/// Gravatar fetches are cached in memory; no email addresses are logged or persisted beyond the in-process cache.
final class ContactPhotoStore {
    static let shared = ContactPhotoStore()
    private let lock = NSLock()
    private let contactCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 300
        return c
    }()
    private var contactMisses = Set<String>()
    // NSCache auto-evicts under memory pressure; use it for network-fetched images.
    private let gravatarCache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 300
        return c
    }()
    private var gravatarMisses = Set<String>()
    private static let maxMissEntries = 5_000
    private var gravatarInflight: [String: [(NSImage?) -> Void]] = [:]
    private let contactQueue = DispatchQueue(label: "com.sharad.boop.contact-photos", qos: .utility)
    private let gravatarQueue = DispatchQueue(label: "com.sharad.boop.gravatar", qos: .utility)
    private lazy var gravatarSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 15
        config.httpAdditionalHeaders = ["Accept": "image/*"]
        return URLSession(configuration: config)
    }()

    private static let authLock = NSLock()
    private static var cachedAuthorized: Bool?

    static var isAuthorized: Bool {
        authLock.lock()
        if let cached = cachedAuthorized {
            authLock.unlock()
            return cached
        }
        authLock.unlock()
        let status = CNContactStore.authorizationStatus(for: .contacts) == .authorized
        authLock.lock()
        cachedAuthorized = status
        authLock.unlock()
        return status
    }

    static func refreshAuthorizationCache() {
        let status = CNContactStore.authorizationStatus(for: .contacts) == .authorized
        authLock.lock()
        cachedAuthorized = status
        authLock.unlock()
    }

    static func requestAccess(_ completion: @escaping (Bool, String?) -> Void) {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { granted, error in
            authLock.lock()
            cachedAuthorized = granted
            authLock.unlock()
            DispatchQueue.main.async { completion(granted, error?.localizedDescription) }
        }
    }

    func cachedImage(for email: String, allowGravatar: Bool) -> NSImage? {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return nil }
        lock.lock()
        if let image = contactCache.object(forKey: key as NSString) { lock.unlock(); return image }
        if allowGravatar {
            let hash = gravatarHash(key)
            if let img = gravatarCache.object(forKey: hash as NSString) { lock.unlock(); return img }
        }
        lock.unlock()
        return nil
    }

    func image(for email: String, allowGravatar: Bool, completion: @escaping (NSImage?) -> Void) {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { return }

        // 1. Fast path: check in-memory contact cache & misses without touching any queue
        lock.lock()
        if let image = contactCache.object(forKey: key as NSString) { lock.unlock(); completion(image); return }
        let knownContactMiss = contactMisses.contains(key)
        lock.unlock()

        // 2. Try Contacts if authorized and not already known to miss
        if Self.isAuthorized && !knownContactMiss {
            contactQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                if let image = self.contactCache.object(forKey: key as NSString) {
                    self.lock.unlock()
                    DispatchQueue.main.async { completion(image) }
                    return
                }
                if self.contactMisses.contains(key) {
                    self.lock.unlock()
                    if allowGravatar { self.fetchGravatar(key: key, completion: completion) }
                    else { DispatchQueue.main.async { completion(nil) } }
                    return
                }
                self.lock.unlock()

                let contactStore = CNContactStore()
                let keys: [CNKeyDescriptor] = [CNContactThumbnailImageDataKey as CNKeyDescriptor, CNContactImageDataKey as CNKeyDescriptor]
                let contact = (try? contactStore.unifiedContacts(
                    matching: CNContact.predicateForContacts(matchingEmailAddress: key), keysToFetch: keys
                ))?.first
                let data = contact?.thumbnailImageData ?? contact?.imageData
                let image = data.flatMap(NSImage.init(data:))
                self.lock.lock()
                if let image {
                    self.contactCache.setObject(image, forKey: key as NSString)
                    self.lock.unlock()
                    DispatchQueue.main.async { completion(image) }
                } else {
                    if self.contactMisses.count >= Self.maxMissEntries { self.contactMisses.removeAll(keepingCapacity: false) }
                    self.contactMisses.insert(key)
                    self.lock.unlock()
                    if allowGravatar { self.fetchGravatar(key: key, completion: completion) }
                    else { DispatchQueue.main.async { completion(nil) } }
                }
            }
        } else if allowGravatar {
            fetchGravatar(key: key, completion: completion)
        } else {
            DispatchQueue.main.async { completion(nil) }
        }
    }

    /// Fetch only Gravatar: callers have already decided whether to consult Contacts.
    func gravatarImage(for email: String, completion: @escaping (NSImage?) -> Void) {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { completion(nil); return }
        fetchGravatar(key: key, completion: completion)
    }

    private func gravatarHash(_ email: String) -> String {
        let digest = Insecure.MD5.hash(data: Data(email.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func fetchGravatar(key: String, completion: @escaping (NSImage?) -> Void) {
        let hash = gravatarHash(key)
        lock.lock()
        // Check cache
        if let cached = gravatarCache.object(forKey: hash as NSString) { lock.unlock(); DispatchQueue.main.async { completion(cached) }; return }
        if gravatarMisses.contains(hash) { lock.unlock(); DispatchQueue.main.async { completion(nil) }; return }
        // Coalesce simultaneous requests for same email
        if gravatarInflight[hash] != nil {
            gravatarInflight[hash]?.append(completion)
            lock.unlock()
            return
        }
        gravatarInflight[hash] = [completion]
        lock.unlock()

        guard let url = URL(string: "https://www.gravatar.com/avatar/\(hash)?s=80&d=404") else {
            lock.lock()
            let callbacks = gravatarInflight.removeValue(forKey: hash) ?? []
            lock.unlock()
            DispatchQueue.main.async { callbacks.forEach { $0(nil) } }
            return
        }
        let task = gravatarSession.dataTask(with: url) { [weak self] data, response, _ in
            guard let self else { return }
            let http = response as? HTTPURLResponse
            ConnectionAudit.record(host: url.host ?? "www.gravatar.com", port: url.port ?? 443,
                                   purpose: "Sender photo lookup", succeeded: http?.statusCode == 200)
            let image: NSImage?
            if let http, http.statusCode == 200, let data, data.count <= 512 * 1024,
               AttachmentPolicy.isImage(data), let img = NSImage(data: data) {
                image = img
            } else {
                image = nil
            }
            self.lock.lock()
            if let image { self.gravatarCache.setObject(image, forKey: hash as NSString) }
            else {
                if self.gravatarMisses.count >= Self.maxMissEntries { self.gravatarMisses.removeAll(keepingCapacity: false) }
                self.gravatarMisses.insert(hash)
            }
            let callbacks = self.gravatarInflight.removeValue(forKey: hash) ?? []
            self.lock.unlock()
            DispatchQueue.main.async { callbacks.forEach { $0(image) } }
        }
        task.resume()
    }
}


// MARK: - Brand logos (keyless)

/// Resolves a sender's company logo from its domain using keyless public icon services, trying each in order:
/// Google's favicon service (404 on miss), DuckDuckGo's icon service, then the site's own apple-touch-icon.
/// Results are cached in memory and on disk (misses for 7 days) so scrolling never re-fetches.
final class BrandLogoStore {
    static let shared = BrandLogoStore()
    private let lock = NSLock()
    private let memory: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 400
        return c
    }()
    private var misses: [String: Date] = [:]
    private var inflight: [String: [(NSImage?) -> Void]] = [:]
    private let ioQueue = DispatchQueue(label: "com.sharad.boop.brand-logos", qos: .utility)
    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.timeoutIntervalForResource = 12
        config.httpMaximumConnectionsPerHost = 6
        config.httpAdditionalHeaders = ["Accept": "image/*", "User-Agent": "AckMail"]
        return URLSession(configuration: config)
    }()
    private lazy var directory: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("AckMail/logos", isDirectory: true)
        try? PrivateFileStore.secureDirectory(base)
        return base
    }()

    static let freeMailDomains: Set<String> = [
        "gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "live.com", "msn.com", "yahoo.com", "yahoo.co.in",
        "yahoo.co.uk", "ymail.com", "icloud.com", "me.com", "mac.com", "aol.com", "proton.me", "protonmail.com",
        "pm.me", "qq.com", "163.com", "126.com", "yandex.com", "gmx.com", "gmx.net", "zoho.com", "fastmail.com",
        "rediffmail.com", "mail.com", "hey.com", "tutanota.com"
    ]
    private static let twoLevelSuffixes: Set<String> = [
        "co.in", "co.uk", "com.au", "co.jp", "bank.in", "gov.in", "org.in", "net.in", "ac.in", "com.br", "co.za",
        "com.sg", "com.cn", "co.nz", "org.uk", "ac.uk", "gov.uk", "com.mx", "co.kr", "com.tr", "com.hk"
    ]

    private static let domainAliases: [String: String] = [
        "kotak.bank.in": "kotak.com",
        "kotakalert.bank.in": "kotak.com",
        "sbi.bank.in": "sbi.co.in",
        "axis.bank.in": "axisbank.com",
        "hdfcbank.net": "hdfcbank.com",
        "zerodha.net": "zerodha.com",
        "reportsmailer.zerodha.net": "zerodha.com",
        "googlemail.com": "google.com",
        "nipponindia.email": "mf.nipponindiaim.com",
        "consumerlabmail.com": "consumerlab.com",
        "tldrnewsletter.com": "tldr.tech"
    ]

    /// Only DNS names are accepted from message headers. Reject URL syntax,
    /// IP literals and malformed labels before constructing a request or cache path.
    static func isValidLogoDomain(_ host: String) -> Bool {
        guard !host.isEmpty, host.utf8.count <= 253 else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, let tld = labels.last, tld.count >= 2,
              (tld.lowercased().hasPrefix("xn--") || tld.unicodeScalars.allSatisfy({ (65...90).contains($0.value) || (97...122).contains($0.value) })) else { return false }
        return labels.allSatisfy { label in
            guard !label.isEmpty, label.utf8.count <= 63,
                  label.first != "-", label.last != "-" else { return false }
            return label.unicodeScalars.allSatisfy {
                (65...90).contains($0.value) || (97...122).contains($0.value) ||
                (48...57).contains($0.value) || $0.value == 45
            }
        }
    }

    /// Registrable domain: "mail.beehiiv.com" → "beehiiv.com", "communications.sbi.bank.in" → "sbi.co.in".
    static func registrableDomain(fromEmail email: String) -> String? {
        guard let at = email.lastIndex(of: "@") else { return nil }
        let host = email[email.index(after: at)...].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "<> \t\n"))
        guard isValidLogoDomain(host) else { return nil }
        if let mapped = domainAliases[host] { return mapped }
        let labels = host.split(separator: ".").map(String.init)
        guard labels.count >= 2 else { return nil }
        let lastTwo = labels.suffix(2).joined(separator: ".")
        let reg = (labels.count >= 3 && twoLevelSuffixes.contains(lastTwo))
            ? labels.suffix(3).joined(separator: ".")
            : lastTwo
        return domainAliases[reg] ?? reg
    }
    static func isFreeMail(_ domain: String) -> Bool { freeMailDomains.contains(domain) }

    func cachedImage(forDomain domain: String) -> NSImage? {
        memory.object(forKey: domain as NSString)
    }

    func image(forDomain domain: String, completion: @escaping (NSImage?) -> Void) {
        guard Self.isValidLogoDomain(domain) else { completion(nil); return }
        if let hit = memory.object(forKey: domain as NSString) { completion(hit); return }
        lock.lock()
        if let missed = misses[domain], Date().timeIntervalSince(missed) < 3600 { lock.unlock(); completion(nil); return }
        if inflight[domain] != nil { inflight[domain]?.append(completion); lock.unlock(); return }
        inflight[domain] = [completion]
        lock.unlock()

        ioQueue.async { [weak self] in
            guard let self else { return }
            let file = self.directory.appendingPathComponent(domain.replacingOccurrences(of: "/", with: "_"))
            let missFile = file.appendingPathExtension("miss")
            if let data = try? Data(contentsOf: file), let image = NSImage(data: data) {
                self.finish(domain, image); return
            }
            if let attrs = try? FileManager.default.attributesOfItem(atPath: missFile.path),
               let date = attrs[.modificationDate] as? Date, Date().timeIntervalSince(date) < 7 * 86_400 {
                self.finish(domain, nil); return
            }
            let candidates = [
                "https://t1.gstatic.com/faviconV2?client=SOCIAL&type=FAVICON&fallback_opts=TYPE,SIZE,URL&url=https://\(domain)&size=128",
                "https://www.google.com/s2/favicons?domain=\(domain)&sz=128",
                "https://icons.duckduckgo.com/ip3/\(domain).ico"
            ].compactMap(URL.init(string:))
            self.fetch(candidates[...], domain: domain) { image, data in
                if let image, let data {
                    try? PrivateFileStore.writeAtomically(data, to: file)
                    self.finish(domain, image)
                } else {
                    try? PrivateFileStore.writeAtomically(Data(), to: missFile)
                    self.finish(domain, nil)
                }
            }
        }
    }

    private func fetch(_ urls: ArraySlice<URL>, domain: String, done: @escaping (NSImage?, Data?) -> Void) {
        guard let url = urls.first else { done(nil, nil); return }
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let self else { return }
            let http = response as? HTTPURLResponse
            ConnectionAudit.record(host: url.host ?? "", port: 443, purpose: "Sender logo lookup", succeeded: http?.statusCode == 200)
            if let http, http.statusCode == 200, let data, data.count > 120, data.count <= 512 * 1024,
               AttachmentPolicy.isImage(data), let image = NSImage(data: data),
               image.size.width >= 16, image.size.height >= 16 {
                done(image, data)
            } else {
                self.fetch(urls.dropFirst(), domain: domain, done: done)
            }
        }.resume()
    }

    private func finish(_ domain: String, _ image: NSImage?) {
        lock.lock()
        if let image { memory.setObject(image, forKey: domain as NSString) } else { misses[domain] = Date() }
        let callbacks = inflight.removeValue(forKey: domain) ?? []
        lock.unlock()
        DispatchQueue.main.async { callbacks.forEach { $0(image) } }
    }
}
