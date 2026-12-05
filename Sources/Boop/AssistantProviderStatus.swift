import Foundation
import SwiftUI

struct AssistantProviderNotice {
    enum Kind { case limit, authentication, connection, context, timeout, diagnostics, other }
    let kind: Kind
    let message: String
    let reset: String?
    static func isFailureResponse(_ text: String) -> Bool {
        let edgeCharacters = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "⚠️"))
        let value = text.trimmingCharacters(in: edgeCharacters).lowercased()
        return Assistant.isRunTranscript(text) || ["you've hit your limit", "you’ve hit your limit", "usage limit reached", "individual quota reached", "quota reached", "error:", "rate limit exceeded"].contains(where: value.hasPrefix)
    }
    static func parse(_ raw: String) -> AssistantProviderNotice {
        let value = raw.lowercased()
        let limited = ["usage limit", "rate limit", "rate_limit", "limit reached", "limit has been reached", "quota exceeded", "quota reached", "insufficient_quota", "resource_exhausted", "too many requests", "http 429", "you've hit your limit", "you’ve hit your limit"].contains(where: value.contains)
        let reset: String? = {
            let pattern = #"(?im)\b(?:resets?(?: (?:at|on|in))?|try again (?:at|in)|retry after)\s+([a-z0-9 :,./+()–\-]{1,90})"#
            guard limited, let regex = try? NSRegularExpression(pattern: pattern), let match = regex.firstMatch(in: raw, range: NSRange(raw.startIndex..., in: raw)), let range = Range(match.range, in: raw) else { return nil }
            return String(raw[range]).components(separatedBy: ". ").first?.trimmingCharacters(in: .whitespacesAndNewlines)
        }()
        if limited { return .init(kind: .limit, message: "This AI provider’s limit has been reached. " + (reset.map { "Provider reports: \($0). " } ?? "The provider hasn’t supplied a reset time. ") + "You can wait or choose another connected AI.", reset: reset) }
        if ["unauthorized", "invalid api key", "authentication", "not logged in", "sign in", "http 401"].contains(where: value.contains) { return .init(kind: .authentication, message: "Your AI connection needs attention. Sign in to the provider again or check its key in Settings → AI Assistant.", reset: nil) }
        if SummaryBudget.isContextFailure(raw) { return .init(kind: .context, message: "This request exceeds the model’s context window. Try fewer messages or a model with a larger context.", reset: nil) }
        if value.contains("timed out") || value.contains("timeout") { return .init(kind: .timeout, message: "Your AI took too long to respond. Try a shorter request or another model.", reset: nil) }
        if ["connection", "network", "offline", "http 50", "overloaded", "unavailable"].contains(where: value.contains) { return .init(kind: .connection, message: "The AI provider couldn’t be reached or is temporarily busy. Check your connection and try again shortly.", reset: nil) }
        if Assistant.isRunTranscript(raw) || value.contains("diagnostic output") || value.contains("run diagnostics") || value.contains("final response") { return .init(kind: .diagnostics, message: "The AI returned diagnostic output instead of an answer. AckAI kept it out of your chat. Please retry or choose another model.", reset: nil) }
        if value.contains("no ai provider") || value.contains("not installed") || value.contains("could not be found") { return .init(kind: .other, message: "Connect an AI provider in Settings → AI Assistant to continue.", reset: nil) }
        return .init(kind: .other, message: "The AI couldn’t complete this response. Please retry or check the selected provider in Settings → AI Assistant.", reset: nil)
    }
}

@MainActor
final class AssistantProviderStatus: ObservableObject {
    static let shared = AssistantProviderStatus()
    struct State { let notice: AssistantProviderNotice?; let checked: Date }
    @Published private(set) var states: [Assistant.Engine: State] = [:]
    @Published private(set) var quotas: [Assistant.Engine: AssistantQuotaReader.Reading] = [:]
    @Published private(set) var quotaChecked: [Assistant.Engine: Date] = [:]
    private var nextCheck: [Assistant.Engine: Date] = [:]
    private var fetching = false
    func refreshQuotas(force: Bool = false) async {
        guard !fetching else { return }; fetching = true
        defer { fetching = false }
        for engine in [Assistant.Engine.codex, .claude] {
            if let next = nextCheck[engine], next > Date() { continue }
            let reading = await AssistantQuotaReader.fetch(engine)
            quotas[engine] = reading; quotaChecked[engine] = Date()
            nextCheck[engine] = Date().addingTimeInterval(reading.retryAfter ?? 300)
        }
    }
    func record(_ engine: Assistant.Engine, notice: AssistantProviderNotice?) { states[engine] = State(notice: notice, checked: Date()) }
}

struct AssistantLimitStrip: View {
    @ObservedObject private var status = AssistantProviderStatus.shared
    @State private var expanded = false
    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing: 10) {
                ForEach([Assistant.Engine.claude, .codex, .gemini]) { engine in
                    let limited = status.states[engine]?.notice?.kind == .limit
                    VStack(alignment: .leading, spacing: 3) {
                        Text(engine == .claude ? "Claude" : engine == .gemini ? "Gemini" : "Codex").font(.system(size: 9, weight: .medium))
                        let fraction = status.quotas[engine]?.windows.first.map { $0.usedPercent / 100 }
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.secondary.opacity(0.15))
                            if let fraction { Capsule().fill(fraction >= 0.9 ? Theme.warning : Theme.accent).frame(width: max(1, 36 * fraction)) }
                            else if limited { Capsule().fill(Theme.warning) }
                        }.frame(width: 36, height: 3)
                    }.foregroundStyle(Theme.secondary)
                }
            }
        }.buttonStyle(.plain).help("AI provider limits · open for reported status").accessibilityLabel("AI provider limits")
        .task {
            while !Task.isCancelled {
                await status.refreshQuotas()
                do { try await Task.sleep(nanoseconds: 300_000_000_000) } catch { break }
            }
        }
        .popover(isPresented: $expanded) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Your AI connections").font(.system(size: 15, weight: .semibold))
                Text("Live Codex and Claude account windows, read from their existing sign-ins. Gray means unavailable; readings refresh every five minutes.").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                ForEach(Assistant.Engine.allCases) { engine in
                    HStack(alignment: .top, spacing: 9) {
                        EngineLogo(engine: engine, size: 22)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(engine.title).font(.system(size: 12, weight: .semibold))
                            if let quota = status.quotas[engine] {
                                ForEach(quota.windows) { window in
                                    Text("\(window.id): \(Int(window.usedPercent))% used" + (window.reset.map { " · resets " + $0.formatted(date: .abbreviated, time: .shortened) } ?? " · reset not reported"))
                                        .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                                }
                                Text(AppLanguage.text(quota.message)).font(.system(size: 10)).foregroundStyle(Theme.secondary)
                                if let checked = status.quotaChecked[engine] { Text("Checked " + checked.formatted(date: .omitted, time: .shortened)).font(.system(size: 10)).foregroundStyle(Theme.secondary) }
                            }
                            Text(AppLanguage.text(status.states[engine]?.notice?.message ?? (status.quotas[engine] == nil ? "Usage and reset time not reported." : ""))).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            if let state = status.states[engine] { Text("Last response: \(state.checked.formatted(date: .omitted, time: .shortened))").font(.system(size: 10)).foregroundStyle(Theme.secondary) }
                        }
                    }
                }
            }.padding(18).frame(width: 350).background(Theme.canvas)
        }
    }
}
