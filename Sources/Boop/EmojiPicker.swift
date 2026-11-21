import SwiftUI

enum EmojiInsertion {
    static func replacingSelection(in text: String, range: NSRange?, with emoji: String) -> (text: String, caret: Int) {
        let current = text as NSString
        let selection = range ?? NSRange(location: current.length, length: 0)
        let location = min(max(0, selection.location), current.length)
        let safeRange = NSRange(location: location, length: min(max(0, selection.length), current.length - location))
        return (current.replacingCharacters(in: safeRange, with: emoji), location + (emoji as NSString).length)
    }
}

/// An in-app picker for Unicode emoji. No network service is involved.
struct EmojiPicker: View {
    var onSelect: (String) -> Void
    @State private var query = ""
    @State private var category = 1
    @AppStorage("ackmail.recentEmoji") private var recent = ""

    private struct Group {
        let title: String
        let symbol: String
        let items: String
        var emoji: [String] {
            var seen = Set<String>()
            return items.split(separator: " ").map(String.init).filter { seen.insert($0).inserted }
        }
    }

    private static let groups: [Group] = [
        Group(title: "Smileys", symbol: "face.smiling", items: "😀 😃 😄 😁 😆 😅 😂 🤣 😊 😇 🙂 🙃 😉 😌 😍 🥰 😘 😗 😙 😚 😋 😛 😜 🤪 😝 🤑 🤗 🤭 🫢 🫣 🤔 🫡 🤐 🤨 😐 😑 😶 🫥 😏 😒 🙄 😬 😮‍💨 🤥 😌 😔 😪 🤤 😴 😷 🤒 🤕 🤢 🤮 🤧 🥵 🥶 🥴 😵 🤯 🤠 🥳 😎 🤓 🧐 😕 🙁 ☹️ 😮 😯 😲 😳 🥺 🥹 😦 😧 😨 😰 😥 😢 😭 😱 😖 😣 😞 😓 😩 😫 🥱 😤 😡 😠 🤬 😈 👻 💀 🤖 💩"),
        Group(title: "People", symbol: "hand.thumbsup", items: "👋 🤚 🖐️ ✋ 🖖 👌 🤌 🤏 ✌️ 🤞 🫰 🤟 🤘 🤙 👈 👉 👆 🖕 👇 ☝️ 👍 👎 ✊ 👊 🤛 🤜 👏 🙌 🫶 👐 🤲 🤝 🙏 ✍️ 💅 💪 🦾 🦿 🦵 🦶 👂 👃 🧠 👀 👁️ 👅 👄 🫂 👤 👥 🧑 👩 👨 🧒 👶 👵 👴 🧑‍💻 👩‍💻 👨‍💻 🧑‍🎓 👩‍🎓 🧑‍🚀"),
        Group(title: "Nature", symbol: "leaf", items: "🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🐔 🐧 🐦 🐤 🦆 🦉 🦋 🐝 🐞 🐢 🐬 🐳 🦄 🐙 🌸 💐 🌹 🌻 🌼 🌷 🌱 🌿 🍀 🌵 🌴 🌳 🍁 🍂 🍃 🍄 🌍 🌎 🌏 🌙 ☀️ ⭐ 🌟 ✨ ⚡ 🔥 🌈 ☁️ 🌧️ ❄️"),
        Group(title: "Food", symbol: "fork.knife", items: "🍎 🍊 🍋 🍌 🍉 🍇 🍓 🫐 🍒 🍑 🥭 🍍 🥑 🍅 🥕 🌽 🥦 🍄 🥐 🍞 🥖 🧀 🥚 🥞 🧇 🍕 🍔 🍟 🌭 🌮 🌯 🥗 🍝 🍜 🍣 🍛 🍱 🍩 🍪 🎂 🍰 🍫 🍬 🍿 ☕ 🍵 🧋 🥤 🍺 🍷 🥂"),
        Group(title: "Travel", symbol: "airplane", items: "🚗 🚕 🚌 🚎 🏎️ 🚑 🚒 🚲 🛴 🚂 🚆 🚇 🚀 ✈️ 🛫 🛬 🚁 🚢 ⛵ 🗺️ 🧭 🏠 🏡 🏢 🏬 🏥 🏫 🏰 🗼 🗽 🏖️ 🏝️ 🏔️ ⛺ 🌅 🌄 🌇 🌃"),
        Group(title: "Objects", symbol: "lightbulb", items: "⌚ 📱 💻 ⌨️ 🖥️ 🖨️ 🖱️ 💾 💿 📷 📹 🎥 📞 📺 📻 🎙️ 🔋 🔌 💡 🔦 🕯️ 📚 📖 📝 ✏️ 🖊️ 📎 📌 📍 📅 📆 🗓️ 📁 📂 📎 ✉️ 📧 📨 📩 📤 📥 📦 🔒 🔑 🔨 🛠️ ⚙️ 🧰 🧲 🧪 🩺 💊 🎁 🎈 🎉 🎊 🏆 🥇 🎯 🎨 🎵 🎶 🎧"),
        Group(title: "Symbols", symbol: "heart", items: "❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 ❤️‍🩹 ❣️ 💕 💞 💓 💗 💖 💘 💝 💯 ✅ ☑️ ✔️ ❌ ❎ ➕ ➖ ➗ ✖️ ❗ ❓ ‼️ ⁉️ 💬 💭 💤 ♻️ ⚠️ 🚫 🔴 🟠 🟡 🟢 🔵 🟣 ⚫ ⚪ 🟤 🟩 🟦 ⭐ 🌟 ✨ 🔔")
    ]

    private static let searchIndex: [(emoji: String, name: String)] = {
        var seen = Set<String>()
        return groups.flatMap(\.emoji).filter { seen.insert($0).inserted }.map {
            let name = ($0.applyingTransform(.toUnicodeName, reverse: false) ?? "").lowercased()
            let aliases = ["heart": "दिल प्यार हृदय", "smil": "मुस्कान खुशी", "laugh": "हँसी हंसना", "cry": "रोना आँसू", "thumbs up": "अच्छा पसंद", "hand": "हाथ", "flower": "फूल", "sun": "सूरज", "moon": "चाँद", "star": "तारा", "fire": "आग", "cake": "केक", "coffee": "कॉफ़ी", "cat": "बिल्ली", "dog": "कुत्ता", "mail": "ईमेल", "envelope": "लिफाफा", "check mark": "सही"].filter { name.contains($0.key) }.map(\.value).joined(separator: " ")
            return (emoji: $0, name: name + " " + aliases)
        }
    }()

    private var items: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if term.isEmpty { return category == 0 ? recent.split(separator: " ").map(String.init) : Self.groups[category - 1].emoji }
        return Self.searchIndex.filter { $0.emoji.contains(term) || $0.name.contains(term) }.map(\.emoji)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.secondary)
                TextField("Search emoji", text: $query).textFieldStyle(.plain)
            }.padding(8).background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            HStack(spacing: 2) {
                categoryButton("Recent", "clock", 0)
                ForEach(Array(Self.groups.enumerated()), id: \.offset) { index, group in
                    categoryButton(group.title, group.symbol, index + 1)
                }
            }
            if items.isEmpty {
                Text(LocalizedStringKey(query.isEmpty && category == 0 ? "Recently used emoji appear here." : "No emoji found."))
                    .font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 8), spacing: 3) {
                        ForEach(items, id: \.self) { emoji in
                            Button { choose(emoji) } label: { Text(emoji).font(.system(size: 22)).frame(width: 34, height: 34).contentShape(Rectangle()) }
                                .buttonStyle(SidebarRowStyle(selected: false)).help(emoji.applyingTransform(.toUnicodeName, reverse: false) ?? emoji)
                        }
                    }
                }
            }
        }.padding(12).frame(width: 320, height: 290).background(Theme.canvas)
    }

    private func categoryButton(_ title: String, _ symbol: String, _ index: Int) -> some View {
        Button { category = index; query = "" } label: {
            Image(systemName: symbol).font(.system(size: 13)).frame(maxWidth: .infinity).frame(height: 30)
                .foregroundStyle(category == index ? Theme.accent : Theme.secondary)
        }.buttonStyle(SidebarRowStyle(selected: category == index)).help(Text(LocalizedStringKey(title))).accessibilityLabel(Text(LocalizedStringKey(title)))
    }

    private func choose(_ emoji: String) {
        let existing = recent.split(separator: " ").map(String.init).filter { $0 != emoji }
        recent = ([emoji] + existing).prefix(32).joined(separator: " ")
        onSelect(emoji)
    }
}
