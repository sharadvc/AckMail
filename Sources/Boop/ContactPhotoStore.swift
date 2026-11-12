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
    private var contactCache: [String: NSImage] = [:]
    private var contactMisses = Set<String>()
    // NSCache auto-evicts under memory pressure; use it for network-fetched images.
    private let gravatarCache = NSCache<NSString, NSImage>()
    private var gravatarMisses = Set<String>()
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

    static var isAuthorized: Bool {
        CNContactStore.authorizationStatus(for: .contacts) == .authorized
    }

    static func requestAccess(_ completion: @escaping (Bool, String?) -> Void) {
        let store = CNContactStore()
        store.requestAccess(for: .contacts) { granted, error in
            DispatchQueue.main.async { completion(granted, error?.localizedDescription) }
        }
    }

    func image(for email: String, allowGravatar: Bool, completion: @escaping (NSImage?) -> Void) {
        let key = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !key.isEmpty else { completion(nil); return }

        // 1. Fast path: check contact cache
        lock.lock()
        if let image = contactCache[key] { lock.unlock(); completion(image); return }
        lock.unlock()

        // 2. Try Contacts if authorized
        if Self.isAuthorized {
            contactQueue.async { [weak self] in
                guard let self else { return }
                self.lock.lock()
                // Double-check after acquiring lock
                if let image = self.contactCache[key] { self.lock.unlock(); completion(image); return }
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
                if let image { self.contactCache[key] = image; self.lock.unlock(); DispatchQueue.main.async { completion(image) } }
                else {
                    self.contactMisses.insert(key)
                    self.lock.unlock()
                    if allowGravatar { self.fetchGravatar(key: key, completion: completion) }
                    else { DispatchQueue.main.async { completion(nil) } }
                }
            }
        } else {
            if allowGravatar { fetchGravatar(key: key, completion: completion) }
            else { completion(nil) }
        }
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

        let url = URL(string: "https://www.gravatar.com/avatar/\(hash)?s=80&d=404")!
        let task = gravatarSession.dataTask(with: url) { [weak self] data, response, _ in
            guard let self else { return }
            let http = response as? HTTPURLResponse
            ConnectionAudit.record(host: url.host ?? "www.gravatar.com", port: url.port ?? 443,
                                   purpose: "Sender photo lookup", succeeded: http?.statusCode == 200)
            let image: NSImage?
            if let http, http.statusCode == 200, let data, let img = NSImage(data: data) {
                image = img
            } else {
                image = nil
            }
            self.lock.lock()
            if let image { self.gravatarCache.setObject(image, forKey: hash as NSString) }
            else { self.gravatarMisses.insert(hash) }
            let callbacks = self.gravatarInflight.removeValue(forKey: hash) ?? []
            self.lock.unlock()
            DispatchQueue.main.async { callbacks.forEach { $0(image) } }
        }
        task.resume()
    }
}
