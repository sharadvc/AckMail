import Foundation
import SwiftUI

struct AssistantAccountScope: Codable, Equatable {
    let accountIDs: Set<UUID>?
    init(accountID: UUID?) { self.accountIDs = accountID.map { [$0] } }
    init(accountIDs: Set<UUID>?) { self.accountIDs = accountIDs }
    func allows(_ id: UUID) -> Bool { accountIDs?.contains(id) ?? true }

    private enum CodingKeys: String, CodingKey { case accountID, accountIDs }
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if values.contains(.accountIDs) { accountIDs = try values.decodeIfPresent(Set<UUID>.self, forKey: .accountIDs) }
        else { accountIDs = try values.decodeIfPresent(UUID.self, forKey: .accountID).map { [$0] } }
    }
    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encodeIfPresent(accountIDs, forKey: .accountIDs)
    }
}

struct AssistantScheduleRequest: Identifiable {
    let id = UUID()
    var accountID: UUID?
    var to: String
    var cc: String = ""
    var bcc: String = ""
    var subject: String
    var body: String
    var sendAt: Date
    let scope: AssistantAccountScope
    var requestedTime: Bool

    private static func validateRecipientList(_ raw: String, allowEmpty: Bool) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return allowEmpty ? nil : "Enter valid recipient addresses." }
        guard !raw.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
            return "Recipient addresses cannot contain line breaks."
        }
        let recipients = raw.split(whereSeparator: { ",;".contains($0) })
            .map { MIME.parseAddress(String($0)).addr }
            .filter { !$0.isEmpty }
        guard !recipients.isEmpty, recipients.count <= 100, recipients.allSatisfy({ MIME.emailAddresses($0) == [$0] }) else {
            return "Enter valid recipient addresses."
        }
        return nil
    }

    func validation(accounts: [Account], now: Date = Date()) -> String? {
        guard let accountID, scope.allows(accountID), accounts.contains(where: { $0.id == accountID }) else { return "Choose a connected sending account." }
        if let err = Self.validateRecipientList(to, allowEmpty: false) { return err }
        if let err = Self.validateRecipientList(cc, allowEmpty: true) { return err }
        if let err = Self.validateRecipientList(bcc, allowEmpty: true) { return err }
        guard !subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, subject.count <= 200,
              !subject.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return "Add a subject of up to 200 characters." }
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, body.count <= 50_000 else { return "Add a message of up to 50,000 characters." }
        guard sendAt.timeIntervalSince1970.isFinite, sendAt > now else { return "Choose a future date and time." }
        return nil
    }
    func arguments(accounts: [Account]) -> [String: Any]? {
        guard validation(accounts: accounts) == nil, let account = accounts.first(where: { $0.id == accountID }) else { return nil }
        var out: [String: Any] = ["account": account.email, "to": to, "subject": subject, "body": body, "scheduled_at": ISO8601DateFormatter().string(from: sendAt)]
        let cleanCC = cc.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanBCC = bcc.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanCC.isEmpty { out["cc"] = cleanCC }
        if !cleanBCC.isEmpty { out["bcc"] = cleanBCC }
        return out
    }
}

enum ScheduleDrafting {
    static func needsDraft(_ args: [String: Any]) -> Bool {
        ["to", "subject", "body"].contains { (args[$0] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    static func merging(_ original: [String: Any], response: String, allowedRecipients: Set<String>) -> [String: Any] {
        guard let fields = extractJSONObject(from: response) else { return original }
        var result = original
        for key in ["to", "subject", "body", "scheduled_at"] {
            guard (original[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let value = fields[key] as? String, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            if key == "to" {
                let addresses = MIME.emailAddresses(value)
                guard !addresses.isEmpty, addresses.allSatisfy({ allowedRecipients.contains($0.lowercased()) }) else { continue }
            }
            if key == "scheduled_at" {
                guard original["minutes_from_now"] == nil, ISO8601DateFormatter().date(from: value) != nil else { continue }
            }
            result[key] = value
        }
        return result
    }

    private static func extractJSONObject(from text: String) -> [String: Any]? {
        var idx = text.startIndex
        while idx < text.endIndex {
            if text[idx] == "{" {
                var depth = 0
                var inString = false
                var escaped = false
                var cursor = idx
                while cursor < text.endIndex {
                    let ch = text[cursor]
                    if inString {
                        if escaped { escaped = false }
                        else if ch == "\\" { escaped = true }
                        else if ch == "\"" { inString = false }
                    } else {
                        if ch == "\"" { inString = true }
                        else if ch == "{" { depth += 1 }
                        else if ch == "}" {
                            depth -= 1
                            if depth == 0 {
                                let slice = String(text[idx...cursor])
                                if let data = slice.data(using: .utf8),
                                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                                    return obj
                                }
                                break
                            }
                        }
                    }
                    cursor = text.index(after: cursor)
                }
            }
            idx = text.index(after: idx)
        }
        return nil
    }
}

struct AssistantScheduleForm: View {
    @ObservedObject var model: AppModel
    @State var request: AssistantScheduleRequest
    let resolve: (AssistantScheduleRequest?) -> Void
    @State private var editing = false
    @State private var customTime = false
    @State private var instruction = ""
    @State private var drafting = false
    @State private var draftNotice: String?
    private var eligible: [Account] { model.accounts.filter { request.scope.allows($0.id) } }
    private var needsContent: Bool { request.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || request.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(systemName: "paperplane.fill").font(.system(size: 22)).foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44).background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Ready when you are").font(.system(size: 20, weight: .semibold))
                    Text("Review once. AckAI handles the rest.").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
                Spacer()
                Button { resolve(nil) } label: { Image(systemName: "xmark").padding(8) }.buttonStyle(.plain).accessibilityLabel("Cancel scheduling")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if needsContent || editing {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(needsContent ? "What would you like to send?" : "Refine with AckAI").font(.system(size: 13, weight: .semibold))
                            TextField("e.g. Ask Alex to review the proposal tomorrow at 9", text: $instruction, axis: .vertical).lineLimit(2...4)
                                .textFieldStyle(.roundedBorder).disabled(drafting)
                            HStack {
                                Text("One instruction fills in the draft and requested time.").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                Spacer()
                                Button { generateDraft() } label: {
                                    if drafting { ProgressView().controlSize(.small) } else { Label("Prepare email", systemImage: "sparkles") }
                                }.disabled(drafting || instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }
                            if let draftNotice { Text(draftNotice).font(.system(size: 11)).foregroundStyle(Theme.secondary) }
                        }.padding(14).background(Theme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 13) {
                        if eligible.count > 1 || request.accountID == nil || editing {
                            Picker("From", selection: $request.accountID) {
                                Text("Choose account").tag(UUID?.none)
                                ForEach(eligible) { account in Text(account.email).tag(Optional(account.id)) }
                            }
                        } else if let sender = eligible.first(where: { $0.id == request.accountID }) {
                            Label(sender.email, systemImage: "person.crop.circle").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        }
                        if request.to.isEmpty || editing {
                            LabeledContent("To") { TextField("Recipient email", text: $request.to).textContentType(.emailAddress) }
                            LabeledContent("Cc") { TextField("Optional", text: $request.cc).textContentType(.emailAddress) }
                            LabeledContent("Bcc") { TextField("Optional", text: $request.bcc).textContentType(.emailAddress) }
                        } else {
                            Label(request.to, systemImage: "arrow.up.right").font(.system(size: 12, weight: .medium)).textSelection(.enabled)
                            if !request.cc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Label("Cc: \(request.cc)", systemImage: "person.2").font(.system(size: 11.5)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                            }
                            if !request.bcc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Label("Bcc: \(request.bcc)", systemImage: "eye.slash").font(.system(size: 11.5)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                            }
                        }
                        Divider()
                        if editing {
                            TextField("Subject", text: $request.subject).font(.system(size: 15, weight: .semibold))
                            TextEditor(text: $request.body).font(.system(size: 13)).scrollContentBackground(.hidden).frame(minHeight: 140)
                        } else {
                            Text(request.subject.isEmpty ? "AckAI will prepare the subject" : request.subject).font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(request.subject.isEmpty ? Theme.secondary : Color.primary)
                            Text(request.body.isEmpty ? "Describe the message above to prepare your email." : request.body)
                                .font(.system(size: 13)).foregroundStyle(request.body.isEmpty ? Theme.secondary : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        }
                        Button(editing ? "Done editing" : "Edit email") { editing.toggle() }.font(.system(size: 11, weight: .medium)).buttonStyle(.plain).foregroundStyle(Theme.accent)
                    }.textFieldStyle(.roundedBorder).padding(16)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            Label(request.requestedTime ? "Send at" : "Suggested send time", systemImage: "clock").font(.system(size: 12, weight: .semibold))
                            Spacer()
                            Text(request.sendAt.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 12, weight: .medium))
                        }
                        HStack(spacing: 8) {
                            Button("In 1 hour") { choose(Date().addingTimeInterval(3600)) }
                            Button("Tomorrow, 9 AM") {
                                if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()),
                                   let date = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) { choose(date) }
                            }
                            Button("Choose time…") { customTime.toggle() }
                        }.buttonStyle(.bordered).controlSize(.small)
                        if customTime {
                            DatePicker("Date & time", selection: $request.sendAt, displayedComponents: [.date, .hourAndMinute])
                                .datePickerStyle(.field).onChange(of: request.sendAt) { request.requestedTime = true }
                        }
                        Text("\(TimeZone.current.identifier) · Keep AckMail open and your Mac awake and online. Sending may be delayed if unavailable.").font(.system(size: 10.5)).foregroundStyle(Theme.secondary)
                    }.padding(14).background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }.frame(maxHeight: 480)
            if let error = request.validation(accounts: model.accounts), !needsContent { Text(AppLanguage.text(error)).font(.system(size: 11)).foregroundStyle(Theme.warning) }
            HStack {
                Button("Cancel") { resolve(nil) }.buttonStyle(.bordered)
                Spacer()
                Button("Confirm schedule") { resolve(request) }.buttonStyle(PrimaryActionStyle())
                    .disabled(drafting || request.validation(accounts: model.accounts) != nil)
            }
        }.padding(22).frame(width: 560).fixedSize(horizontal: false, vertical: true).background(Theme.canvas)
    }
    private func choose(_ date: Date) { request.sendAt = date; request.requestedTime = true; customTime = false }
    private func generateDraft() {
        drafting = true; draftNotice = nil
        let original: [String: Any] = ["to": request.to]
        let details = "Current subject: \(request.subject)\nCurrent message: \(request.body)\nUser instruction: \(instruction)"
        Task { @MainActor in
            let result = await model.chat.completeSchedule(original, instruction: details)
            if let to = result["to"] as? String { request.to = to }
            if let subject = result["subject"] as? String { request.subject = subject }
            if let body = result["body"] as? String { request.body = body }
            if let time = result["scheduled_at"] as? String, let date = ISO8601DateFormatter().date(from: time) { choose(date) }
            drafting = false
            draftNotice = model.chat.scheduleDraftError ?? (needsContent ? "AckAI needs a clearer message purpose. Add one detail above, or use Edit email." : "Draft prepared. Review the message and confirm.")
        }
    }
}

/// Bounded reads keep long emails available without overrunning the model's context window.
enum AssistantBodyPage {
    static func render(_ text: String, offset raw: Double?) -> String {
        let offset = raw.flatMap { $0.isFinite && $0 >= 0 && $0 <= Double(text.count) ? Int($0) : nil } ?? 0
        let page = String(text.dropFirst(offset).prefix(8_000))
        let end = offset + page.count
        return "Body characters \(offset)–\(end) of \(text.count)." + (end < text.count ? " Read again with offset \(end) for the rest." : " End of message.") + "\n" + page
    }
}
