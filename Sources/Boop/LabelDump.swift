import Foundation

/// Developer diagnostic: `AckMail --labeldump` prints how cached inbox mail is sorted into Smart Labels.
enum LabelDump {
    static func run() {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Boop/cache.json")
        guard let data = try? Data(contentsOf: url),
              let cache = try? JSONDecoder().decode([UUID: [String: [UInt32: MailMessage]]].self, from: data) else {
            print("could not read cache"); return
        }
        var inbox: [MailMessage] = []
        for (_, boxes) in cache { for (_, byUID) in boxes { for m in byUID.values where m.role == .inbox { inbox.append(m) } } }
        inbox.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        print("inbox messages: \(inbox.count)")
        var buckets: [String: [MailMessage]] = [:]
        var none = 0
        for m in inbox {
            let labels = MailClassification.smartLabels(for: m)
            if labels.isEmpty { none += 1; buckets["(none)", default: []].append(m) }
            for l in labels { buckets[l.title, default: []].append(m) }
        }
        for (k, v) in buckets.sorted(by: { $0.key < $1.key }) {
            print("\n=== \(k): \(v.count) ===")
            for m in v.prefix(k == "(none)" ? 40 : 30) {
                print("  [\(m.fromAddr)] \(m.sender) | \(m.subject.prefix(70))")
            }
        }
        print("\nunlabeled: \(none)")
    }
}
