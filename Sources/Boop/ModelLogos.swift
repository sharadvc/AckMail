import SwiftUI
import AppKit

/// One model the picker can offer. `value` is what the CLI is given. Empty means the tool's default.
struct ModelOption: Identifiable, Hashable {
    let engine: Assistant.Engine
    let value: String
    let name: String
    let version: String
    let note: String
    var id: String { "\(engine.rawValue)|\(value)" }

    private struct Catalog: Decodable { let models: [CodexModel] }
    private struct CodexModel: Decodable {
        struct Level: Decodable { let effort: String }
        let slug: String
        let displayName: String
        let description: String?
        let visibility: String?
        let supportedReasoningLevels: [Level]?
        enum CodingKeys: String, CodingKey {
            case slug, description, visibility
            case displayName = "display_name"
            case supportedReasoningLevels = "supported_reasoning_levels"
        }
    }

    private final class CachedCatalog: NSObject {
        let models: [CodexModel]
        init(_ models: [CodexModel]) { self.models = models }
    }
    private static let catalogCache = NSCache<NSString, CachedCatalog>()

    private static var codexModels: [CodexModel] {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex"
        let url = URL(fileURLWithPath: home).appendingPathComponent("models_cache.json")
        guard let metadata = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
              let size = metadata.fileSize, size <= 4 * 1024 * 1024 else { return [] }
        let key = "\(url.path)|\(metadata.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(size)" as NSString
        if let cached = catalogCache.object(forKey: key) { return cached.models }
        guard let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return [] }
        let models = catalog.models.filter { $0.visibility == "list" }
        catalogCache.countLimit = 4
        catalogCache.setObject(CachedCatalog(models), forKey: key)
        return models
    }

    static func codexEfforts(for model: String) -> [String] {
        guard let selected = codexModels.first(where: { $0.slug == model }) else { return ["low", "medium", "high", "xhigh"] }
        return selected.supportedReasoningLevels?.map(\.effort) ?? []
    }

    static func all(for e: Assistant.Engine, ollamaModels: [String] = [], geminiModels: [String] = []) -> [ModelOption] {
        switch e {
        case .claude:
            return [
                ModelOption(engine: e, value: "", name: "Default", version: "", note: "Claude Code’s own configured model"),
                ModelOption(engine: e, value: "claude-haiku-5-5", name: "Haiku", version: "5.5", note: "Fastest"),
                ModelOption(engine: e, value: "claude-sonnet-5-5", name: "Sonnet", version: "5.5", note: "Balanced"),
                ModelOption(engine: e, value: "claude-opus-5-5", name: "Opus", version: "5.5", note: "Most capable"),
                ModelOption(engine: e, value: "claude-fable-5-1", name: "Fable", version: "5.1", note: "Needs usage credits"),
            ]
        case .codex:
            return [ModelOption(engine: e, value: "", name: "Default", version: "", note: "Codex's own default")] + codexModels.map {
                ModelOption(engine: e, value: $0.slug, name: $0.displayName, version: "", note: $0.description ?? "")
            }
        case .gemini:
            return [ModelOption(engine: e, value: "", name: "Default", version: "", note: "Gemini CLI's own default")] + geminiModels.map {
                ModelOption(engine: e, value: $0, name: $0, version: "", note: "Availability depends on your Gemini account")
            }
        case .ollama:
            return ollamaModels.map {
                ModelOption(engine: e, value: $0, name: $0, version: "", note: "Installed locally · Ollama")
            }
        case .openAIAPI:
            return [ModelOption(engine: e, value: "gpt-6-astra", name: "GPT-6 Astra", version: "", note: "Powerful general-purpose model")]
        case .anthropicAPI:
            return [ModelOption(engine: e, value: "claude-haiku-5-5", name: "Haiku", version: "5.5", note: "Fastest"),
                    ModelOption(engine: e, value: "claude-sonnet-5-5", name: "Sonnet", version: "5.5", note: "Balanced"),
                    ModelOption(engine: e, value: "claude-opus-5-5", name: "Opus", version: "5.5", note: "Most capable")]
        case .geminiAPI:
            return [ModelOption(engine: e, value: "gemini-3.8-flash", name: "Gemini 3.8 Flash", version: "", note: "Fast, long-context model"),
                    ModelOption(engine: e, value: "gemini-3.1-pro-preview", name: "Gemini 3.1 Pro", version: "Preview", note: "Higher capability")]
        }
    }
}

/// Provider artwork bundled with the app, with fallback artwork if a resource is missing.
struct EngineLogo: View {
    let engine: Assistant.Engine
    var size: CGFloat = 22

    private static let artwork: [Assistant.Engine: NSImage] = {
        var result: [Assistant.Engine: NSImage] = [:]
        for (engine, name) in [(Assistant.Engine.codex, "chatgpt"), (.openAIAPI, "chatgpt"), (.claude, "claude"), (.anthropicAPI, "claude"), (.gemini, "gemini"), (.geminiAPI, "gemini")] {
            if let url = Bundle.main.url(forResource: name + "-official", withExtension: "png", subdirectory: "Providers"),
               let image = NSImage(contentsOf: url) { result[engine] = image }
        }
        return result
    }()

    var body: some View {
        Group {
            if let image = Self.artwork[engine] {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit().padding(size * 0.10)
            } else {
                Image(systemName: engine.symbol).font(.system(size: size * 0.48, weight: .medium)).foregroundStyle(Theme.ink)
            }
        }
        .frame(width: size, height: size)
        .background(.white, in: RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(.black.opacity(0.07)))
        .accessibilityLabel(engine.title)
    }
}

enum AIWriteTone: String, CaseIterable, Identifiable {
    case friendly = "Friendly"
    case professional = "Professional"
    case concise = "Concise"
    case warm = "Warm"
    case direct = "Direct"
    case formal = "Formal"
    case casual = "Casual"
    case polite = "Polite"

    var id: String { rawValue }

    var guidance: String {
        switch self {
        case .friendly: return "warm, approachable, and conversational"
        case .professional: return "clear, polished, and business-appropriate"
        case .concise: return "brief, crisp, and straight to the point (2-4 short sentences)"
        case .warm: return "empathetic, appreciative, and encouraging"
        case .direct: return "clear, decisive, and action-oriented without filler"
        case .formal: return "respectful, structured, and formal"
        case .casual: return "relaxed, natural, and informal"
        case .polite: return "courteous, tactful, and considerate"
        }
    }

    static func guidance(for raw: String) -> String {
        (AIWriteTone(rawValue: raw) ?? .friendly).guidance
    }
}

enum AIOutputLanguage {
    static let all: [String] = [
        "English",
        "Auto (match email)",
        "Hindi",
        "Spanish",
        "French",
        "German",
        "Japanese",
        "Chinese (Simplified)",
        "Chinese (Traditional)",
        "Korean",
        "Portuguese",
        "Italian",
        "Dutch",
        "Arabic",
        "Russian",
        "Turkish",
        "Indonesian",
        "Vietnamese",
        "Bengali",
        "Tamil",
        "Telugu",
        "Marathi",
        "Gujarati"
    ]

    static func shortLabel(for language: String) -> String {
        language == "Auto (match email)" ? "Auto" : language
    }
}

/// Compact pill button + popover that lets the user choose any AI engine and specific model directly when writing mail.
struct AIModelPickerButton: View {
    @ObservedObject var model: AppModel
    var disabled: Bool = false
    @State private var showPicker = false
    @State private var automaticEngine: Assistant.Engine?
    @State private var ollamaModels: [String] = []
    @State private var geminiModels: [String] = []
    @State private var geminiNote = ""
    @State private var discovering = false

    private var activeEngine: Assistant.Engine? { model.aiEngine ?? automaticEngine }

    private func currentModel(_ e: Assistant.Engine) -> String {
        let configured = model.aiModels[e.rawValue] ?? ""
        return configured.isEmpty ? (e.model ?? "") : configured
    }

    private var pillLabel: String {
        guard let e = activeEngine else { return model.aiEngine?.title ?? "Auto AI" }
        let value = currentModel(e)
        if let option = ModelOption.all(for: e, ollamaModels: ollamaModels, geminiModels: geminiModels)
            .first(where: { $0.value == value }), !option.value.isEmpty {
            return option.version.isEmpty ? option.name : "\(option.name) \(option.version)"
        }
        return value.isEmpty ? e.title : value
    }

    var body: some View {
        Button {
            showPicker.toggle()
        } label: {
            HStack(spacing: 5) {
                if let e = activeEngine {
                    EngineLogo(engine: e, size: 14)
                } else {
                    Image(systemName: "cpu")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                Text(pillLabel)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.82))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help("Choose AI engine & model")
        .task {
            automaticEngine = (try? await AppModel.background { Assistant.preferred }) ?? nil
        }
        .popover(isPresented: $showPicker, arrowEdge: .top) {
            popoverContent
                .task { await discoverDynamicModels() }
        }
    }

    private var popoverContent: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("ENGINE")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.secondary)
                .padding(.horizontal, 10)
                .padding(.top, 6)

            pickerRow(
                logo: AnyView(
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 24, height: 24)
                        .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                ),
                title: "Automatic",
                subtitle: automaticEngine.map { "Uses \($0.title)" } ?? "Uses first available AI tool",
                selected: model.aiEngine == nil
            ) {
                model.aiEngine = nil
            }

            ForEach(Assistant.selectable) { e in
                pickerRow(
                    logo: AnyView(EngineLogo(engine: e, size: 24)),
                    title: e.title,
                    subtitle: Assistant.canRun(e) ? "Ready" : (e.isAPI ? "Add API key in Settings" : "Not installed"),
                    selected: model.aiEngine == e
                ) {
                    model.aiEngine = e
                    if e == .ollama, let first = ollamaModels.first, (model.aiModels[e.rawValue] ?? "").isEmpty {
                        model.aiModels[e.rawValue] = first
                    }
                    Task { await discoverDynamicModels() }
                }
            }

            if let e = activeEngine {
                Divider().padding(.vertical, 4)
                Text("MODEL · \(e.title.uppercased())")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 10)
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(ModelOption.all(for: e, ollamaModels: ollamaModels, geminiModels: geminiModels)) { option in
                            pickerRow(
                                logo: AnyView(EngineLogo(engine: e, size: 22)),
                                title: option.version.isEmpty ? option.name : "\(option.name) \(option.version)",
                                subtitle: option.note.isEmpty ? nil : option.note,
                                selected: currentModel(e) == option.value
                            ) {
                                model.aiModels[e.rawValue] = option.value
                                if e == .codex && !model.codexEffort.isEmpty && !ModelOption.codexEfforts(for: option.value).contains(model.codexEffort) {
                                    model.codexEffort = ""
                                }
                                showPicker = false
                            }
                        }
                        if e == .ollama && ollamaModels.isEmpty {
                            HStack(spacing: 8) {
                                if discovering { ProgressView().controlSize(.small) }
                                Text(discovering ? "Finding Ollama models…" : "No local Ollama models found.")
                                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if e == .gemini {
                            VStack(alignment: .leading, spacing: 6) {
                                if discovering { ProgressView("Finding Gemini models…").controlSize(.small) }
                                else if !geminiNote.isEmpty {
                                    Text(geminiNote).font(.system(size: 10)).foregroundStyle(Theme.secondary)
                                }
                                TextField("Custom Gemini model ID", text: Binding(
                                    get: { model.aiModels[e.rawValue] ?? "" },
                                    set: { model.aiModels[e.rawValue] = $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                        }
                    }
                }
                .frame(maxHeight: 220)

                if e == .codex {
                    Divider().padding(.vertical, 4)
                    Picker("Reasoning effort", selection: $model.codexEffort) {
                        Text("Model default").tag("")
                        ForEach(ModelOption.codexEfforts(for: currentModel(.codex)), id: \.self) { effort in
                            Text(effort.capitalized).tag(effort)
                        }
                    }
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                }
            }
        }
        .padding(8)
        .frame(width: 300)
    }

    private func pickerRow(logo: AnyView, title: String, subtitle: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                logo
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Color.primary)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 10.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Theme.selected : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @MainActor
    private func discoverDynamicModels() async {
        guard !discovering else { return }
        discovering = true
        defer { discovering = false }
        if activeEngine == .ollama && Assistant.path(for: .ollama) != nil {
            ollamaModels = await Assistant.discoverOllamaModels()
        } else if activeEngine == .gemini && Assistant.path(for: .gemini) != nil {
            let res = await Assistant.discoverGeminiModels()
            geminiModels = res.models
            geminiNote = res.note
        }
    }
}
