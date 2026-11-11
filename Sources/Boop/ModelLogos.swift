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

    private static var codexModels: [CodexModel] {
        let home = ProcessInfo.processInfo.environment["CODEX_HOME"] ?? NSHomeDirectory() + "/.codex"
        let url = URL(fileURLWithPath: home).appendingPathComponent("models_cache.json")
        guard let data = try? Data(contentsOf: url), let catalog = try? JSONDecoder().decode(Catalog.self, from: data) else { return [] }
        return catalog.models.filter { $0.visibility == "list" }
    }

    static func codexEfforts(for model: String) -> [String] {
        guard let selected = codexModels.first(where: { $0.slug == model }) else { return ["low", "medium", "high", "xhigh"] }
        return selected.supportedReasoningLevels?.map(\.effort) ?? []
    }

    static func all(for e: Assistant.Engine, ollamaModels: [String] = [], geminiModels: [String] = []) -> [ModelOption] {
        switch e {
        case .claude:
            return [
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
            if let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Providers"),
               let image = NSImage(contentsOf: url) { result[engine] = image }
        }
        return result
    }()

    var body: some View {
        if let image = Self.artwork[engine] {
            Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                .frame(width: size, height: size)
                .accessibilityLabel(engine.title)
        } else { switch engine {
        case .claude: sunburst
        case .anthropicAPI: sunburst
        case .codex: knot
        case .openAIAPI: knot
        case .gemini: star
        case .geminiAPI: star
        case .ollama: local
        } }
    }

    private var local: some View {
        Image(systemName: "cpu.fill")
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(Color(red: 0.32, green: 0.82, blue: 0.58))
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color(red: 0.08, green: 0.14, blue: 0.11)))
    }

    /// Anthropic-style sunburst: eight rounded rays on a cream tile.
    private var sunburst: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let r = sz.width * 0.36
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                var p = Path()
                p.move(to: CGPoint(x: c.x + cos(a) * sz.width * 0.07, y: c.y + sin(a) * sz.width * 0.07))
                p.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
                ctx.stroke(p, with: .color(Color(red: 0.85, green: 0.47, blue: 0.34)),
                           style: StrokeStyle(lineWidth: sz.width * 0.13, lineCap: .round))
            }
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color(red: 0.98, green: 0.96, blue: 0.93)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Color.black.opacity(0.08)))
    }

    /// OpenAI-style mark: a six-sided ring on a black tile.
    private var knot: some View {
        Canvas { ctx, sz in
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let r = sz.width * 0.30
            var p = Path()
            for i in 0..<6 {
                let a = Double(i) * .pi / 3 - .pi / 2
                let pt = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)
                i == 0 ? p.move(to: pt) : p.addLine(to: pt)
            }
            p.closeSubpath()
            ctx.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: sz.width * 0.09, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.black))
    }

    /// Gemini-style four-point star on a white tile.
    private var star: some View {
        Canvas { ctx, sz in
            let w = sz.width, h = sz.height
            var p = Path()
            p.move(to: CGPoint(x: w * 0.5, y: h * 0.12))
            p.addQuadCurve(to: CGPoint(x: w * 0.88, y: h * 0.5), control: CGPoint(x: w * 0.56, y: h * 0.44))
            p.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.88), control: CGPoint(x: w * 0.56, y: h * 0.56))
            p.addQuadCurve(to: CGPoint(x: w * 0.12, y: h * 0.5), control: CGPoint(x: w * 0.44, y: h * 0.56))
            p.addQuadCurve(to: CGPoint(x: w * 0.5, y: h * 0.12), control: CGPoint(x: w * 0.44, y: h * 0.44))
            ctx.fill(p, with: .linearGradient(Gradient(colors: [Color(red: 0.26, green: 0.52, blue: 0.96), Color(red: 0.61, green: 0.36, blue: 0.93)]),
                                             startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: w, y: h)))
        }
        .frame(width: size, height: size)
        .background(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(.white))
        .overlay(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Color.black.opacity(0.08)))
    }
}
