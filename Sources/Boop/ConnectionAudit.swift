import Foundation
import SwiftUI

struct ConnectionAuditEntry: Codable, Identifiable {
    var id: UUID
    var date: Date
    var host: String
    var port: Int
    var purpose: String
    var result: String
    var duration: TimeInterval?
}

/// Stores connection metadata only: no mail text, addresses, tokens, or URL paths.
enum ConnectionAudit {
    private static let key = "ackmail.connectionAudit.v1"
    private static let lock = NSLock()

    static func entries() -> [ConnectionAuditEntry] {
        lock.lock(); defer { lock.unlock() }
        guard let data = UserDefaults.standard.data(forKey: key),
              let values = try? JSONDecoder().decode([ConnectionAuditEntry].self, from: data) else { return [] }
        return values.sorted { $0.date > $1.date }
    }

    @discardableResult
    static func begin(host: String, port: Int, purpose: String) -> UUID {
        let id = UUID()
        mutate { values in
            values.append(ConnectionAuditEntry(id: id, date: Date(), host: safeHost(host), port: port,
                                                purpose: purpose, result: "Connecting", duration: nil))
        }
        return id
    }

    static func finish(_ id: UUID, succeeded: Bool, duration: TimeInterval? = nil) {
        mutate { values in
            guard let index = values.firstIndex(where: { $0.id == id }) else { return }
            values[index].result = succeeded ? "Connected" : "Failed"
            values[index].duration = duration
        }
    }

    static func record(host: String, port: Int, purpose: String, succeeded: Bool) {
        mutate { values in
            values.append(ConnectionAuditEntry(id: UUID(), date: Date(), host: safeHost(host), port: port,
                                                purpose: purpose, result: succeeded ? "Completed" : "Failed", duration: nil))
        }
    }

    static func clear() {
        lock.lock(); UserDefaults.standard.removeObject(forKey: key); lock.unlock()
    }

    private static func safeHost(_ host: String) -> String {
        String(host.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(253))
    }

    private static func mutate(_ update: (inout [ConnectionAuditEntry]) -> Void) {
        lock.lock(); defer { lock.unlock() }
        let data = UserDefaults.standard.data(forKey: key)
        var values = data.flatMap { try? JSONDecoder().decode([ConnectionAuditEntry].self, from: $0) } ?? []
        update(&values)
        if values.count > 500 { values.removeFirst(values.count - 500) }
        if let encoded = try? JSONEncoder().encode(values) { UserDefaults.standard.set(encoded, forKey: key) }
    }
}

struct ConnectionAuditView: View {
    @State private var entries: [ConnectionAuditEntry] = []
    @State private var loading = true
    @State private var visibleCount = 50
    @State private var loadID = UUID()

    private func reload() {
        loading = true
        let id = UUID()
        loadID = id
        Task {
            let snapshot = await Task.detached(priority: .utility) { ConnectionAudit.entries() }.value
            guard loadID == id else { return }
            entries = snapshot
            loading = false
        }
    }

    var body: some View {
        Form {
            Section("Connection history") {
                Text("AckMail records its direct network connections to mail servers and services. It stores host, port, purpose, time, and result only—not message contents, email addresses, or credentials. AI providers launched as separate command-line apps are outside this log.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Refresh") { reload() }.disabled(loading)
                    Button("Clear history", role: .destructive) {
                        loadID = UUID()
                        ConnectionAudit.clear()
                        entries = []
                        loading = false
                    }
                    Spacer()
                    Text("Last 500 connections").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                if loading {
                    ProgressView("Loading connections…")
                } else if entries.isEmpty {
                    ContentUnavailableView("No connections yet", systemImage: "network", description: Text("Connections will appear here when AckMail syncs or contacts a service."))
                } else {
                    ForEach(Array(entries.prefix(visibleCount))) { entry in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: entry.result == "Failed" ? "exclamationmark.circle.fill" : "network")
                                .foregroundStyle(entry.result == "Failed" ? Theme.warning : Theme.accent)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(entry.host).font(.system(size: 13, weight: .semibold)).textSelection(.enabled)
                                    Spacer()
                                    Text(entry.result).font(.system(size: 11, weight: .medium)).foregroundStyle(entry.result == "Failed" ? Theme.warning : Theme.secondary)
                                }
                                Text("\(entry.purpose) · port \(entry.port) · \(entry.date.formatted(date: .abbreviated, time: .standard))")
                                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            }
                        }.padding(.vertical, 4)
                    }
                    if visibleCount < entries.count {
                        Button("Show more") { visibleCount += 50 }
                    }
                }
            } header: { Text("Recent") }
        }
        .formStyle(.grouped)
        .onAppear { reload() }
    }
}
