import SwiftUI
import AppKit
import Translation
import CryptoKit

/// Boop's light look: white canvas, a soft grey sidebar, one violet accent and a near-black ink for primary actions.
enum AppearanceTheme: String, CaseIterable, Identifiable {
    case system, light, dark, glass, lavender, rose, peach, cream, mint, sky, ocean, midnight, graphite, forest, plum, ember
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return "Follow System"
        case .light: return "Classic Light"
        case .dark: return "Classic Dark"
        case .glass: return "macOS Glass"
        case .lavender: return "Lavender"
        case .rose: return "Rose"
        case .peach: return "Peach"
        case .cream: return "Cream"
        case .mint: return "Mint"
        case .sky: return "Sky"
        case .ocean: return "Deep Ocean"
        case .midnight: return "Midnight"
        case .graphite: return "Graphite"
        case .forest: return "Forest"
        case .plum: return "Plum"
        case .ember: return "Ember"
        }
    }
    var isDark: Bool { [.dark, .ocean, .midnight, .graphite, .forest, .plum, .ember].contains(self) }
    var scheme: ColorScheme? { self == .system ? nil : (isDark ? .dark : .light) }
    // Canvas, sidebar, card, accent. Classic colors retain the original neutral look.
    var palette: (UInt32, UInt32, UInt32, UInt32) {
        switch self {
        case .system: return (0xFFFFFF, 0xF6F6F8, 0xF3F3F6, 0x6B4DFF)
        case .light: return (0xFFFFFF, 0xF8F8F8, 0xF6F6F6, 0x398FF2)
        case .glass: return (0xEAF0F7, 0xE3EAF2, 0xF4F7FB, 0x3978C5)
        case .dark: return (0x1C1C1C, 0x242424, 0x2E2E2E, 0xA690FF)
        case .lavender: return (0xFCFAFF, 0xF2ECFC, 0xF3EEFA, 0x7850CF)
        case .rose: return (0xFFFAFB, 0xFAEFF2, 0xF9EDF1, 0xC34C77)
        case .peach: return (0xFFFBF7, 0xFAEFE7, 0xFAF0E8, 0xB45F38)
        case .cream: return (0xFFFCF3, 0xF6F0DE, 0xF7F1E3, 0x95712C)
        case .mint: return (0xF8FCF9, 0xE8F4EC, 0xEDF6F0, 0x287C59)
        case .sky: return (0xF9FCFF, 0xEAF3FA, 0xEDF5FB, 0x316EAB)
        case .ocean: return (0x101D29, 0x152939, 0x1B3040, 0x7FC6EA)
        case .midnight: return (0x141727, 0x1B2034, 0x242A40, 0xAFA3FF)
        case .graphite: return (0x181A1E, 0x22252A, 0x2D3036, 0x9DB8D7)
        case .forest: return (0x14211C, 0x1B2C24, 0x25382E, 0x8AD3A9)
        case .plum: return (0x211923, 0x2C202E, 0x382A3B, 0xD6A8E6)
        case .ember: return (0x251A18, 0x32211D, 0x3D2A25, 0xF0A27D)
        }
    }
}

enum Theme {
    private static var current: AppearanceTheme { AppearanceTheme(rawValue: UserDefaults.standard.string(forKey: "appearanceTheme") ?? "system") ?? .system }
    static func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    private static func adaptive(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
    static var accent: Color { current == .system ? adaptive(NSColor(red: 0.42, green: 0.30, blue: 1, alpha: 1), NSColor(red: 0.65, green: 0.56, blue: 1, alpha: 1)) : color(current.palette.3) }
    /// Picks readable text for both dark and light theme accents.
    static var accentForeground: Color {
        guard current != .system else { return .white }
        let hex = current.palette.3
        func linear(_ byte: UInt32) -> Double {
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        let luminance = 0.2126 * linear((hex >> 16) & 255) + 0.7152 * linear((hex >> 8) & 255) + 0.0722 * linear(hex & 255)
        return luminance > 0.43 ? Color(red: 0.08, green: 0.09, blue: 0.11) : .white
    }
    static var isGlass: Bool { current == .glass }
    static let ink = Color(red: 0.11, green: 0.11, blue: 0.12)
    static let actionFill = Color(nsColor: .labelColor)
    static let actionText = Color(nsColor: .windowBackgroundColor)
    static var canvas: Color { current == .system ? adaptive(.white, NSColor(white: 0.11, alpha: 1)) : (isGlass ? adaptive(NSColor(white: 0.91, alpha: 0.30), NSColor(white: 0.10, alpha: 0.34)) : color(current.palette.0)) }
    static var sidebar: Color { current == .system ? adaptive(NSColor(white: 0.965, alpha: 1), NSColor(white: 0.14, alpha: 1)) : (isGlass ? adaptive(NSColor(white: 0.88, alpha: 0.36), NSColor(white: 0.08, alpha: 0.40)) : color(current.palette.1)) }
    static var surface: Color { current == .system ? adaptive(NSColor(white: 0.955, alpha: 1), NSColor(white: 0.18, alpha: 1)) : (isGlass ? adaptive(NSColor(white: 1, alpha: 0.48), NSColor(white: 1, alpha: 0.09)) : color(current.palette.2)) }
    static let selected = adaptive(NSColor.black.withAlphaComponent(0.055), NSColor.white.withAlphaComponent(0.12))
    static let stroke = adaptive(NSColor.black.withAlphaComponent(0.09), NSColor.white.withAlphaComponent(0.15))
    static let hairline = adaptive(NSColor.black.withAlphaComponent(0.07), NSColor.white.withAlphaComponent(0.10))
    static let secondary = Color(nsColor: .secondaryLabelColor)
    static func scheme(_ preference: String) -> ColorScheme? { (AppearanceTheme(rawValue: preference) ?? .system).scheme }
    static let warning = Color.orange
}

enum ListTab: String, Hashable { case all, primary, updates, promotions, unread }

// MARK: - Window

struct MainView: View {
    @ObservedObject var model: AppModel
    @AppStorage("appearanceTheme") private var appearanceTheme = "system"
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @AppStorage("boop.onboarding.completed") private var onboardingCompleted = false
    @AppStorage("ackmail.referenceDesignV1") private var referenceDesignV1 = false
    @AppStorage("ackmail.mailSidebarExpanded.v1") private var mailSidebarExpanded = false
    @State private var query = ""
    @State private var tab: ListTab = .all
    @State private var showOnboarding = false
    @AppStorage("ackmail.contactPhotosDefaultV1") private var contactPhotosDefaultV1 = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, query: $query, expanded: $mailSidebarExpanded)
                .frame(width: mailSidebarExpanded ? 260 : 60)
                .animation(.easeInOut(duration: 0.2), value: mailSidebarExpanded)
                .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline).frame(width: 1) }
            Group {
            if model.detail == .home {
                HomeView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity)
            } else if model.detail == .settings {
                // Settings takes the middle and right areas: sections in the list column, the pane beside them.
                SettingsView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity)
            } else if model.detail == .subscriptions {
                SubscriptionsView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity)
            } else if model.detail == .calendar {
                MailCalendarView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity)
            } else {
                HSplitView {
                    ListColumn(model: model, query: $query, tab: $tab)
                        .frame(minWidth: 325, idealWidth: 430, maxWidth: 480)
                    VStack(spacing: 0) {
                        WorkspaceTopBar(model: model, query: $query, tab: $tab)
                            .frame(height: 58)
                            .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        DetailColumn(model: model, isSearching: !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            .frame(minWidth: 430, idealWidth: 760, maxWidth: .infinity)
                            .layoutPriority(1)
                    }
                }
            }
            }
            .padding(.vertical, 0).padding(.trailing, 0)
        }
        .background(appearanceTheme == AppearanceTheme.glass.rawValue ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Theme.canvas))
        .overlay(alignment: .bottomTrailing) {
            if model.pendingSendID != nil || model.archiveUndoStatus != nil || model.actionNotice != nil || !model.workingMessageIDs.isEmpty {
                actionToast
                    .padding(.trailing, 26)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .id(appearanceTheme)
        .environment(\.locale, AppLanguage.locale(for: appLanguage))
        .environment(\.layoutDirection, (appLanguage == "ar" || (appLanguage == "system" && Locale.current.language.languageCode?.identifier == "ar")) ? .rightToLeft : .leftToRight)
        .preferredColorScheme(Theme.scheme(appearanceTheme))
        .sheet(isPresented: $showOnboarding) {
            OnboardingView(model: model, isPresented: $showOnboarding)
                .frame(width: 760, height: 560)
        }
        .sheet(isPresented: $model.commandPaletteOpen) {
            CommandPalette(model: model)
        }
        .onAppear {
            if !contactPhotosDefaultV1 {
                contactPhotosDefaultV1 = true
                UserDefaults.standard.set(true, forKey: "useContactPhotos")
                if !ContactPhotoStore.isAuthorized {
                    ContactPhotoStore.requestAccess { _, _ in
                        NotificationCenter.default.post(name: .ackmailContactsAccessChanged, object: nil)
                    }
                }
            }
            if !referenceDesignV1 { appearanceTheme = "light"; referenceDesignV1 = true }
            if model.accounts.isEmpty && !onboardingCompleted {
                showOnboarding = true
            }
        }
        .onChange(of: query) { _, value in
            model.resetSearch()
            if !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model.detail = .empty }
        }
        .onChange(of: model.filter) { _, _ in model.resetSearch() }
        .task(id: query + (model.filter?.uuidString ?? "")) {
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 350_000_000) }
            guard !Task.isCancelled else { return }
            await model.searchMail(query, account: model.filter)
        }
    }

    @ViewBuilder private var actionToast: some View {
        Group {
        if let status = model.archiveUndoStatus {
            HStack(spacing: 10) {
                Image(systemName: status.localizedCaseInsensitiveContains("trash") ? "trash.fill" : "archivebox.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accentForeground)
                    .frame(width: 28, height: 28)
                    .background(Theme.accent, in: Circle())
                Text(LocalizedStringKey(status))
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                if model.archiveUndoMessages != nil {
                    Button("Undo") { Task { await model.undoArchive() } }
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(Theme.selected, in: Capsule())
                        .buttonStyle(.plain)
                        .help("Restore the moved message")
                }
            }
        } else if model.pendingSendID != nil {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Sending shortly…").font(.system(size: 12.5, weight: .semibold))
                Button("Undo") { model.undoSend() }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Theme.selected, in: Capsule())
                    .buttonStyle(.plain)
            }
        } else if !model.workingMessageIDs.isEmpty {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Updating message…").font(.system(size: 12.5, weight: .semibold))
            }
        } else if let notice = model.actionNotice {
            Label(LocalizedStringKey(notice), systemImage: "checkmark.circle.fill")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.20, green: 0.65, blue: 0.42))
        }
        }
        .padding(10)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.stroke))
        .shadow(color: .black.opacity(0.12), radius: 14, y: 5)
        .accessibilityElement(children: .combine)
    }
}

/// Compact navigation keeps every existing section available without occupying a mail column.
struct ReferenceRail: View {
    @ObservedObject var model: AppModel
    @AppStorage("ackmail.sidebarExpanded.v2") private var expanded = true
    @State private var showAccountsPopover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if expanded {
                HStack(spacing: 9) {
                    BrandLogo(size: 30).accessibilityLabel("AckMail")
                    Text("AckMail").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    sidebarToggle
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 5)
            } else {
                VStack(spacing: 5) {
                    BrandLogo(size: 30).accessibilityLabel("AckMail")
                    sidebarToggle
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.bottom, 5)
            }
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 8) {
                    if expanded { railSectionLabel("MENU") }
                    VStack(spacing: 4) {
                        rail("house", "Home", selected: model.detail == .home) { model.detail = .home }
                        rail("calendar", "Calendar", selected: model.detail == .calendar) { model.detail = .calendar }
                        rail("sparkles", "AckAI", selected: model.detail == .chat) { model.detail = .chat }
                    }

                    if expanded { railSectionLabel("MAIL") }
                    VStack(spacing: 4) {
                        ForEach(FolderRole.allCases.filter { model.roles(in: model.filter).contains($0) }) { role in
                            rail(role.symbol, role.title, selected: isMail && model.folder == role) { model.show(role) }
                        }
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 4)
                        rail("person.crop.circle.badge.checkmark", "Important", selected: model.detail == .important) { model.showPriority(.important) }
                        rail("tray.2", "Other", selected: model.detail == .otherMail) { model.showPriority(.other) }
                        rail("clock.arrow.circlepath", "Waiting for Reply", selected: model.detail == .waitingReplies) { model.openWaitingReplies() }
                        rail("clock", "Scheduled", selected: model.detail == .scheduled) { model.detail = .scheduled }
                        rail("moon.zzz", "Snoozed", selected: model.detail == .snoozed) { model.detail = .snoozed }
                        rail("envelope.badge", "Subscriptions", selected: model.detail == .subscriptions) { model.detail = .subscriptions }
                        Button { showAccountsPopover.toggle() } label: {
                            railLabel("person.crop.circle", "Accounts", selected: model.filter != nil)
                        }
                        .buttonStyle(SidebarRowStyle(selected: model.filter != nil))
                        .popover(isPresented: $showAccountsPopover, arrowEdge: .trailing) {
                            accountPicker
                        }
                        .help("Accounts and more")
                    }
                }
            }
            .scrollIndicators(.hidden)
            Spacer(minLength: 0)
            rail("gearshape", "Settings", selected: model.detail == .settings) { model.detail = .settings }
        }
        .padding(.horizontal, expanded ? 8 : 6).padding(.top, 14).padding(.bottom, 12)
        .frame(width: expanded ? 190 : 56).frame(maxHeight: .infinity)
        .background(Theme.sidebar.opacity(0.55))
        .clipped()
    }

    private var isMail: Bool {
        switch model.detail { case .empty, .message, .compose: return true; default: return false }
    }

    private var accountPicker: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Accounts").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.secondary).padding(.horizontal, 8).padding(.bottom, 3)
            Button {
                model.filter = nil
                showAccountsPopover = false
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "tray.full").frame(width: 20)
                    Text("All accounts").lineLimit(1)
                    Spacer(minLength: 0)
                    if model.filter == nil { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                }.font(.system(size: 12)).padding(.horizontal, 8).frame(height: 32)
            }.buttonStyle(.plain)
            ForEach(model.accounts) { account in
                Button {
                    model.filter = account.id
                    showAccountsPopover = false
                } label: {
                    HStack(spacing: 9) {
                        ProviderMark(preset: account.preset, size: 18).frame(width: 20)
                        Text(account.email).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if model.filter == account.id { Image(systemName: "checkmark").foregroundStyle(Theme.accent) }
                    }.font(.system(size: 12)).padding(.horizontal, 8).frame(height: 32)
                }.buttonStyle(.plain)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.vertical, 4)
            Button {
                model.detail = .addAccount
                showAccountsPopover = false
            } label: {
                Label("Add account", systemImage: "plus").font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).frame(height: 32)
            }.buttonStyle(.plain)
            Button {
                model.detail = .followUpReminders
                showAccountsPopover = false
            } label: {
                Label("Follow-up reminders", systemImage: "bell.badge").font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 8).frame(height: 32)
            }.buttonStyle(.plain)
        }
        .padding(10)
        .frame(width: 250)
        .background(Theme.canvas)
    }

    private var sidebarToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
        } label: {
            Image(systemName: expanded ? "sidebar.left" : "sidebar.right")
                .font(.system(size: 12, weight: .medium))
                .frame(width: 28, height: 28)
                .contentShape(RoundedRectangle(cornerRadius: 7))
        }
        .buttonStyle(SidebarRowStyle(selected: false))
        .help(expanded ? "Collapse sidebar" : "Expand sidebar")
        .accessibilityLabel(expanded ? "Collapse sidebar" : "Expand sidebar")
    }

    private func railIcon(_ symbol: String, selected: Bool) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            .foregroundStyle(selected ? Color.primary : Theme.secondary)
            .frame(width: 34, height: 34)
            .background(selected ? Theme.canvas : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(selected ? Theme.stroke : Color.clear))
    }

    private func railLabel(_ symbol: String, _ title: String, selected: Bool) -> some View {
        Group {
            if expanded {
                HStack(spacing: 10) {
                    railGlyph(symbol, title, selected: selected)
                        .frame(width: 20, height: 20)
                    Text(LocalizedStringKey(title)).font(.system(size: 12.5, weight: selected ? .medium : .regular))
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
            } else {
                railGlyph(symbol, title, selected: selected)
                    .frame(width: 34, height: 34)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .center)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    @ViewBuilder private func railGlyph(_ symbol: String, _ title: String, selected: Bool) -> some View {
        if title == "AckAI" {
            AckMascot(size: 20, mood: mascotMood)
        } else {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Theme.accent : Theme.secondary)
        }
    }

    private func railSectionLabel(_ title: String) -> some View {
        Text(LocalizedStringKey(title)).font(.system(size: 9, weight: .semibold)).tracking(0.5)
            .foregroundStyle(Theme.secondary).padding(.horizontal, 10).padding(.top, 4)
    }

    private func rail(_ symbol: String, _ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) { railLabel(symbol, title, selected: selected) }
            .buttonStyle(SidebarRowStyle(selected: selected)).help(Text(LocalizedStringKey(title))).accessibilityLabel(Text(LocalizedStringKey(title)))
    }

    private var mascotMood: MascotMood {
        if model.chat.busy { return .warm }
        let latestReply = model.chat.lines.last(where: { $0.role == .assistant })?.text ?? ""
        return MascotMood.forResponse(latestReply)
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @ObservedObject var model: AppModel
    @Binding var query: String
    @Binding var expanded: Bool
    @FocusState private var searchFocused: Bool
    @State private var navigationQuery = ""

    private var scope: UUID? { model.filter }
    private var browsingMailbox: Bool {
        guard query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        switch model.detail { case .empty, .message, .compose: return true; default: return false }
    }
    private var mailboxRoles: [FolderRole] { FolderRole.allCases.filter { model.roles(in: scope).contains($0) } }

    var body: some View {
        Group {
            if expanded { expandedSidebar }
            else { collapsedSidebar }
        }
        .frame(maxHeight: .infinity)
        .background(Theme.sidebar)
    }

    private var expandedSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                brand
                Spacer(minLength: 0)
                sidebarToggle
            }
            .padding(.horizontal, 12)
            .padding(.top, 14)
            search
                .padding(.horizontal, 12)
                .padding(.top, 12)
            Button {
                model.compose()
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "square.and.pencil").font(.system(size: 14, weight: .medium))
                    Text("Compose email").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Text("+").font(.system(size: 17, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 6).padding(.vertical, 3).background(Theme.accentForeground.opacity(0.13), in: Capsule())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 13).padding(.vertical, 10).foregroundStyle(.white)
            }
            .buttonStyle(ComposeActionStyle())
            .keyboardShortcut("n", modifiers: .command)
            .disabled(model.accounts.isEmpty)
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 7)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    sectionLabel("General")
                    if navigationMatches("Home") { navRow("Home", "house.fill", selected: model.detail == .home, count: 0) { model.detail = .home } }
                    if navigationMatches("Calendar") { navRow("Calendar", "calendar", selected: model.detail == .calendar, count: 0) { model.detail = .calendar } }
                    if navigationMatches("AckAI") { navRow("AckAI", "sparkles", selected: model.detail == .chat, count: 0) { model.detail = .chat } }
                    sectionLabel("Folders")
                    ForEach(mailboxRoles.filter { navigationMatches($0.title) }) { role in
                        navRow(role.title, role.symbol, selected: browsingMailbox && model.folder == role, count: role == .inbox ? model.unread(in: scope) : 0) {
                            model.show(role)
                        }
                    }
                    if model.roles(in: scope).contains(.inbox) {
                        if navigationMatches("Important") { navRow("Important", "person.crop.circle.badge.checkmark", selected: model.detail == .important, count: model.importantCount) {
                            model.showPriority(.important)
                        } }
                        if navigationMatches("Other") { navRow("Other", "tray.2", selected: model.detail == .otherMail, count: model.otherCount) {
                            model.showPriority(.other)
                        } }
                    }
                    if navigationMatches("Waiting for Reply") { navRow("Waiting for Reply", "clock.arrow.circlepath", selected: model.detail == .waitingReplies, count: model.waitingReplyCount) {
                        model.openWaitingReplies()
                    } }
                    if !model.accounts.isEmpty {
                        sectionLabel("More mail")
                        if navigationMatches("Scheduled") { navRow("Scheduled", "clock", selected: model.detail == .scheduled, count: model.scheduled.count) { model.detail = .scheduled } }
                        if navigationMatches("Snoozed") { navRow("Snoozed", "moon.zzz", selected: model.detail == .snoozed, count: model.snoozed.count) { model.detail = .snoozed } }
                        if navigationMatches("Subscriptions") { navRow("Subscriptions", "envelope.badge", selected: model.detail == .subscriptions, count: model.subscriptionCount) { model.detail = .subscriptions } }
                    }
                    if navigationMatches("Follow-up reminders") { navRow("Follow-up reminders", "bell.badge", selected: model.detail == .followUpReminders, count: model.followUpReminders.filter { $0.state == .ready && (model.filter == nil || $0.message.accountID == model.filter) }.count) { model.detail = .followUpReminders } }
                    if navigationMatches("Add account") { navRow("Add account", "plus.circle", selected: model.detail == .addAccount, count: 0) { model.detail = .addAccount } }
                }
                .padding(.horizontal, 8)
            }
            .scrollIndicators(.hidden)
            Spacer(minLength: 0)
            navRow("Settings", "gearshape", selected: model.detail == .settings, count: 0) { model.detail = .settings }
                .padding(.horizontal, 8).padding(.bottom, 5)
            HStack(spacing: 6) {
                Circle().fill(model.errors.isEmpty ? Color.green.opacity(0.75) : Theme.warning).frame(width: 6, height: 6)
                Text(model.errors.isEmpty
                     ? (model.updated.map { "Updated \($0.formatted(.relative(presentation: .named)))" } ?? "Syncing in background")
                     : "Connection needs attention")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
        }
        .padding(.bottom, 4)
    }

    private var collapsedSidebar: some View {
        VStack(spacing: 7) {
            brand
                .padding(.top, 11)
            sidebarToggle
            Button { model.compose() } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(model.accounts.isEmpty)
            .help("Compose email")
            .accessibilityLabel("Compose email")
            .keyboardShortcut("n", modifiers: .command)
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded = true }
                searchFocused = true
            } label: { compactGlyph("magnifyingglass") }
                .buttonStyle(.plain)
                .help("Search folders")
                .accessibilityLabel("Search folders")
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 2)
            ScrollView(.vertical) {
                VStack(spacing: 4) {
                    compactRow("Home", "house.fill", selected: model.detail == .home) { model.detail = .home }
                    compactRow("Calendar", "calendar", selected: model.detail == .calendar) { model.detail = .calendar }
                    compactRow("AckAI", "sparkles", selected: model.detail == .chat) { model.detail = .chat }
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 3)
                    ForEach(mailboxRoles) { role in
                        compactRow(role.title, role.symbol, selected: browsingMailbox && model.folder == role,
                                   count: role == .inbox ? model.unread(in: scope) : 0) { model.show(role) }
                    }
                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 3)
                    if model.roles(in: scope).contains(.inbox) {
                        compactRow("Important", "person.crop.circle.badge.checkmark", selected: model.detail == .important, count: model.importantCount) { model.showPriority(.important) }
                        compactRow("Other", "tray.2", selected: model.detail == .otherMail, count: model.otherCount) { model.showPriority(.other) }
                    }
                    compactRow("Waiting for Reply", "clock.arrow.circlepath", selected: model.detail == .waitingReplies, count: model.waitingReplyCount) { model.openWaitingReplies() }
                    if !model.accounts.isEmpty {
                        compactRow("Scheduled", "clock", selected: model.detail == .scheduled, count: model.scheduled.count) { model.detail = .scheduled }
                        compactRow("Snoozed", "moon.zzz", selected: model.detail == .snoozed, count: model.snoozed.count) { model.detail = .snoozed }
                        compactRow("Subscriptions", "envelope.badge", selected: model.detail == .subscriptions, count: model.subscriptionCount) { model.detail = .subscriptions }
                    }
                    compactRow("Follow-up reminders", "bell.badge", selected: model.detail == .followUpReminders,
                               count: model.followUpReminders.filter { $0.state == .ready && (scope == nil || $0.message.accountID == scope) }.count) { model.detail = .followUpReminders }
                    compactRow("Add account", "plus.circle", selected: model.detail == .addAccount) { model.detail = .addAccount }
                }
            }
            .scrollIndicators(.hidden)
            Spacer(minLength: 0)
            compactRow("Settings", "gearshape", selected: model.detail == .settings) { model.detail = .settings }
            Circle()
                .fill(model.errors.isEmpty ? Color.green.opacity(0.75) : Theme.warning)
                .frame(width: 6, height: 6)
                .padding(.bottom, 10)
                .help(syncStatusText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 7)
        .background(Theme.sidebar)
    }

    private var sidebarToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
        } label: {
            Image(systemName: expanded ? "sidebar.left" : "sidebar.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 34, height: 34)
                .background(Theme.canvas.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(expanded ? "Collapse sidebar" : "Expand sidebar")
        .accessibilityLabel(expanded ? "Collapse sidebar" : "Expand sidebar")
    }

    private func compactGlyph(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Theme.secondary)
            .frame(width: 38, height: 38)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func compactRow(_ title: String, _ symbol: String, selected: Bool, count: Int = 0,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if title == "AckAI" {
                    AckMascot(size: 21, mood: mascotMood).frame(width: 38, height: 38)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(selected ? Theme.accent : Theme.secondary)
                        .frame(width: 38, height: 38)
                }
            }
            .frame(maxWidth: .infinity)
            .background(selected ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(alignment: .topTrailing) {
                if count > 0 {
                    Circle().fill(Theme.accent).frame(width: 6, height: 6).padding(4)
                }
            }
        }
        .buttonStyle(.plain)
        .help(count > 0 ? "\(title) · \(count.formatted())" : title)
        .accessibilityLabel(count > 0 ? "\(title), \(count.formatted())" : title)
    }

    private var syncStatusText: String {
        model.errors.isEmpty
            ? (model.updated.map { "Updated \($0.formatted(.relative(presentation: .named)))" } ?? "Syncing in background")
            : "Connection needs attention"
    }

    private var mascotMood: MascotMood {
        if model.chat.busy { return .warm }
        let latestReply = model.chat.lines.last(where: { $0.role == .assistant })?.text ?? ""
        return MascotMood.forResponse(latestReply)
    }

    private var scopeTitle: String {
        if let id = scope, let a = model.account(id) { return a.email }
        return "All accounts"
    }

    private var selectedAccount: Account? {
        scope.flatMap { model.account($0) }
    }

    @State private var showAccountSwitcher = false

    private var brand: some View {
        Button {
            showAccountSwitcher.toggle()
        } label: {
            if expanded {
                HStack(spacing: 10) {
                    accountGlyph(size: 32)
                        .frame(width: 34, height: 34)
                        .background(Theme.canvas.opacity(0.8), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline.opacity(0.8)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedAccount.map { providerPreset(for: $0).title } ?? "All accounts")
                            .font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                        Text(selectedAccount?.email ?? allAccountsSubtitle)
                            .font(.system(size: 10.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "ellipsis.vertical")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 24, height: 30)
                }
                .padding(.horizontal, 9).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.canvas.opacity(0.72), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(Theme.hairline))
            } else {
                accountGlyph(size: 25)
                    .frame(width: 38, height: 38)
                    .background(Theme.canvas.opacity(0.72), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
            }
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showAccountSwitcher, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 4) {
                Button {
                    model.filter = nil
                    showAccountSwitcher = false
                } label: {
                    Label("All accounts", systemImage: model.filter == nil ? "checkmark.circle.fill" : "person.2")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(model.accounts) { account in
                    Button {
                        model.filter = account.id
                        showAccountSwitcher = false
                    } label: {
                        HStack(spacing: 8) {
                            ProviderMark(preset: providerPreset(for: account), size: 22)
                            Text(account.email).lineLimit(1)
                            Spacer()
                            if model.filter == account.id { Image(systemName: "checkmark") }
                        }
                    }
                }
                Divider()
                Button {
                    showAccountSwitcher = false
                    model.detail = .addAccount
                } label: { Label("Add account", systemImage: "plus") }
            }
            .buttonStyle(.plain)
            .padding(14)
            .frame(width: 250)
        }
        .help(scopeTitle)
        .accessibilityLabel(scopeTitle)
    }

    @ViewBuilder private func accountGlyph(size: CGFloat) -> some View {
        if let account = selectedAccount {
            ProviderMark(preset: providerPreset(for: account), size: size)
        } else {
            allAccountsGlyph(size: size)
        }
    }

    private var allAccountsSubtitle: String {
        let count = model.accounts.count
        return count == 1 ? "1 connected account" : "\(count) connected accounts"
    }

    @ViewBuilder private func allAccountsGlyph(size: CGFloat) -> some View {
        let accounts = Array(model.accounts.prefix(2))
        if accounts.isEmpty {
            Image(systemName: "person.2.fill")
                .font(.system(size: size * 0.68, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: size, height: size)
        } else if accounts.count == 1 {
            ProviderMark(preset: providerPreset(for: accounts[0]), size: size)
        } else {
            ZStack {
                ProviderMark(preset: providerPreset(for: accounts[0]), size: size * 0.68)
                    .offset(x: -size * 0.16, y: -size * 0.12)
                ProviderMark(preset: providerPreset(for: accounts[1]), size: size * 0.68)
                    .offset(x: size * 0.16, y: size * 0.12)
            }
            .frame(width: size, height: size)
        }
    }

    private func providerPreset(for account: Account) -> Preset {
        let domain = account.email.split(separator: "@").last?.lowercased() ?? ""
        if ["gmail.com", "googlemail.com"].contains(domain) { return .gmail }
        if ["outlook.com", "hotmail.com", "live.com", "msn.com"].contains(domain) { return .outlook }
        if ["icloud.com", "me.com", "mac.com"].contains(domain) { return .icloud }
        if domain == "yahoo.com" || domain.hasPrefix("yahoo.") { return .yahoo }
        if domain == "aol.com" { return .aol }
        if ["fastmail.com", "fastmail.fm"].contains(domain) { return .fastmail }
        if domain == "zoho.com" || domain.hasPrefix("zoho.") { return .zoho }
        if ["proton.me", "protonmail.com"].contains(domain) { return .proton }
        return account.preset
    }

    private var search: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            TextField("Search folders", text: $navigationQuery).textFieldStyle(.plain).font(.system(size: 12.5)).focused($searchFocused)
            if !navigationQuery.isEmpty {
                Button { navigationQuery = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear search")
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.canvas))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(searchFocused ? Theme.accent.opacity(0.7) : Theme.hairline))
        .help("Filter sidebar folders and sections")
    }

    private func navigationMatches(_ title: String) -> Bool {
        navigationQuery.isEmpty || title.localizedCaseInsensitiveContains(navigationQuery)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(LocalizedStringKey(text.uppercased()))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 14)
            .padding(.bottom, 4)
    }

    private func navRow(_ title: String, _ symbol: String, selected: Bool, count: Int, action: @escaping () -> Void) -> some View {
        rowChrome(selected: selected, action: action) {
            Group {
                if title == "AckAI" {
                    AckMascot(size: 19, mood: mascotMood)
                        .frame(width: 18, height: 18)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 13))
                        .foregroundStyle(selected ? Theme.accent : Theme.secondary)
                        .frame(width: 18)
                }
            }
            Text(LocalizedStringKey(title)).font(.system(size: 13, weight: selected ? .medium : .regular))
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 2)
            if count > 0 {
                Text(count.formatted()).font(.system(size: 11)).foregroundStyle(Theme.secondary).monospacedDigit()
            }
        }.help(title)
    }

    private func accountRow(_ a: Account) -> some View {
        let selected = scope == a.id
        return rowChrome(selected: selected, action: { model.filter = selected ? nil : a.id }) {
            ProviderMark(preset: a.preset, size: 18)
            Text(a.email).font(.system(size: 12.5)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 2)
            let unread = model.unseen[a.id] ?? 0
            if unread > 0 {
                Text(unread.formatted()).font(.system(size: 11)).foregroundStyle(Theme.secondary).monospacedDigit()
            }
        }
    }

    private func rowChrome<C: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder _ content: () -> C) -> some View {
        Button(action: action) {
            HStack(spacing: 10) { content() }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
        }
        .buttonStyle(SidebarRowStyle(selected: selected))
    }

    private var syncCard: some View {
        HStack(spacing: 10) {
            if model.loading || !model.backfilling.isEmpty {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: !model.errors.isEmpty ? "exclamationmark.icloud" : (!model.backfillErrors.isEmpty ? "arrow.triangle.2.circlepath.icloud" : "checkmark.icloud"))
                    .foregroundStyle(model.errors.isEmpty ? Theme.secondary : Theme.warning)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(!model.errors.isEmpty ? "Sync problem" : (!model.backfilling.isEmpty ? "Loading all mail…" : (!model.backfillErrors.isEmpty ? "Background sync retrying" : (model.loading ? "Syncing…" : "Up to date")))))
                    .font(.system(size: 12, weight: .medium))
                Text(model.errors.values.first ?? model.backfillStatus.values.first.map { "Loading \($0)" } ?? (!model.backfillErrors.isEmpty ? "Retrying automatically · details in Home" : nil) ?? model.updated.map { "Updated \($0.formatted(.relative(presentation: .named)))" } ?? "Not synced yet")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.canvas))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline))
    }
}

struct SidebarRowStyle: ButtonStyle {
    let selected: Bool
    func makeBody(configuration: Configuration) -> some View {
        SidebarRowBody(configuration: configuration, selected: selected)
    }
}

private struct ComposeActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    private let blue = Color(red: 0.20, green: 0.58, blue: 0.96)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(LinearGradient(colors: [blue.opacity(hovering ? 0.92 : 1), blue.opacity(hovering ? 0.82 : 0.90)], startPoint: .topLeading, endPoint: .bottomTrailing))
            }
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white.opacity(0.24)))
            .shadow(color: blue.opacity(hovering ? 0.22 : 0.13), radius: hovering ? 8 : 4, y: 2)
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .onHover { hovering = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: hovering)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: configuration.isPressed)
    }
}

struct AccentActionStyle<S: Shape>: ButtonStyle {
    var shape: S
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        AccentActionBody(configuration: configuration, shape: shape, enabled: enabled)
    }
}

private struct AccentActionBody<S: Shape>: View {
    let configuration: ButtonStyle.Configuration
    let shape: S
    let enabled: Bool
    @State private var hovered = false

    var body: some View {
        configuration.label
            .background {
                shape.fill(LinearGradient(
                    colors: [Theme.accent.opacity(hovered ? 0.92 : 1), Theme.accent.opacity(hovered ? 0.78 : 0.84)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            }
            .overlay(shape.stroke(Theme.accentForeground.opacity(hovered ? 0.24 : 0.16), lineWidth: 1))
            .shadow(color: Theme.accent.opacity(enabled && hovered ? 0.24 : 0.14), radius: hovered ? 8 : 4, y: 2)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

struct CompactActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        CompactActionBody(configuration: configuration, enabled: enabled)
    }
}

struct PrimaryActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        PrimaryActionBody(configuration: configuration, enabled: enabled)
    }
}

private struct PrimaryActionBody: View {
    let configuration: ButtonStyle.Configuration
    let enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Theme.actionText)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Theme.actionFill.opacity(configuration.isPressed ? 0.75 : (hovered ? 0.88 : 1)),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.actionFill.opacity(hovered ? 0.18 : 0.08)))
            .shadow(color: .black.opacity(enabled && hovered ? 0.13 : 0.05), radius: hovered ? 7 : 3, y: 2)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.4)
            .onHover { hovered = $0 }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct CompactActionBody: View {
    let configuration: ButtonStyle.Configuration
    let enabled: Bool
    @State private var hovered = false
    var body: some View {
        configuration.label
            .foregroundStyle(Color.primary)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(configuration.isPressed ? Theme.selected : Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(hovered ? Theme.accent.opacity(0.45) : Theme.stroke))
            .shadow(color: .black.opacity(enabled && hovered ? 0.08 : 0), radius: 5, y: 2)
            .opacity(enabled ? 1 : 0.45)
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.08), value: hovered)
    }
}

private struct SidebarRowBody: View {
    let configuration: ButtonStyle.Configuration
    let selected: Bool
    @State private var hovered = false
    var body: some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.13) : ((hovered || configuration.isPressed) ? Theme.selected : .clear))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Theme.accent.opacity(0.22) : .clear)
            }
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}

// MARK: - Message list

private struct WorkspaceTopBar: View {
    @ObservedObject var model: AppModel
    @Binding var query: String
    @Binding var tab: ListTab
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.secondary)
                TextField("Search anything…", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 13)).focused($searchFocused)
                    .onSubmit { searchFocused = false }
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary) }
                        .buttonStyle(.plain).help("Clear search")
                }
                Menu {
                    categoryItem("All categories", .all)
                    categoryItem("Primary", .primary)
                    categoryItem("Updates", .updates)
                    categoryItem("Promotions", .promotions)
                    categoryItem("Unread", .unread)
                } label: {
                    HStack(spacing: 6) {
                        Text(tab == .all ? "All categories" : tabTitle(tab))
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    }
                    .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.secondary)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            .padding(.leading, 13).padding(.trailing, 7).frame(height: 38)
            .background(Theme.surface.opacity(0.78), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(searchFocused ? Theme.accent.opacity(0.42) : Theme.hairline))

            Spacer(minLength: 8)
            Button { model.detail = .chat } label: {
                AckMascot(size: 23, mood: .warm)
                    .frame(width: 36, height: 36)
                    .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }.buttonStyle(.plain).help("Open AckAI").accessibilityLabel("Open AckAI")
            Button { Task { await model.refresh() } } label: {
                Image(systemName: model.loading ? "arrow.triangle.2.circlepath" : "arrow.clockwise")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.secondary)
                    .frame(width: 34, height: 34)
                    .background(Theme.surface.opacity(0.75), in: Circle())
            }.buttonStyle(.plain).disabled(model.loading).help("Sync mail")
        }
        .padding(.horizontal, 17)
        .background(Theme.canvas)
    }

    private func categoryItem(_ title: String, _ value: ListTab) -> some View {
        Button {
            tab = value
        } label: {
            if tab == value { Label(title, systemImage: "checkmark") } else { Text(title) }
        }
    }

    private func tabTitle(_ value: ListTab) -> String {
        switch value {
        case .all: return "All categories"
        case .primary: return "Primary"
        case .updates: return "Updates"
        case .promotions: return "Promos"
        case .unread: return "Unread"
        }
    }
}

private struct SegmentedMailTab: View {
    let title: String
    let selected: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.86)
                .foregroundStyle(selected ? Color.primary : Theme.secondary)
                .frame(maxWidth: .infinity, minHeight: 32)
                .padding(.horizontal, 4)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Theme.canvas : (hovered ? Theme.selected.opacity(0.72) : .clear))
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(selected ? Theme.accent.opacity(0.22) : .clear, lineWidth: 1)
                }
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        .accessibilityLabel("\(title) mail")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ListColumn: View {
    @ObservedObject var model: AppModel
    @Binding var query: String
    @Binding var tab: ListTab
    @State private var selecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var visibleRowLimit = 120
    @State private var selectedLabel: String?
    private var searchActive: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var searchPending: Bool { searchActive && (model.searching || model.searchStatus.isEmpty) }

    private var items: [MailMessage] {
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let source: [MailMessage]
        if searching { source = model.searchResults }
        else {
            switch model.detail {
            case .important: source = model.importantMessages
            case .otherMail: source = model.otherMessages
            case .waitingReplies: source = model.waitingReplies
            default: source = model.visible
            }
        }
        let available = source.filter { !model.isMoveHidden($0) }
        return available.filter { message in
            if let selectedLabel, !model.labels(for: message).contains(selectedLabel) { return false }
            switch tab {
            case .all: return true
            case .primary: return model.category(for: message) == .primary
            case .updates: return model.category(for: message) == .updates
            case .promotions: return model.category(for: message) == .promotions
            case .unread: return !message.isRead
            }
        }
    }

    private var listScopeKey: String {
        let category: String
        switch model.detail {
        case .important: category = "important"
        case .otherMail: category = "other"
        case .waitingReplies: category = "waiting"
        default: category = "mailbox"
        }
        return "\(category)|\(model.folder.rawValue)|\(model.filter?.uuidString ?? "all")|\(query)|\(tab.rawValue)|\(selectedLabel ?? "")"
    }

    var body: some View {
        let allItems = items
        let visibleItems = allItems.prefix(visibleRowLimit)
        let allSelected = !allItems.isEmpty && allItems.allSatisfy { selectedIDs.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            header(messageCount: allItems.count)
                .padding(.horizontal, 10)
                .padding(.top, 10)
            tabs
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 10)
            if selecting {
                HStack {
                    Text("\(selectedIDs.count) selected").font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    Spacer()
                    Button(allSelected ? "Deselect all" : "Select all") {
                        if allSelected {
                            selectedIDs.removeAll(keepingCapacity: true)
                        } else {
                            selectedIDs = Set(allItems.map(\.id))
                        }
                    }
                    .disabled(allItems.isEmpty || model.bulkWorking)
                    .help(allSelected ? "Clear the current selection" : "Select every message in this list")
                    Menu("Actions") {
                        Button("Mark read") { bulk(.read) }
                        Button("Archive") { bulk(.archive) }
                        Button("Move to Trash", role: .destructive) { bulk(.trash) }
                    }.disabled(selectedIDs.isEmpty || model.bulkWorking)
                }.font(.system(size: 11)).padding(.horizontal, 20).padding(.bottom, 8)
            }
            if searchActive, !model.searchStatus.isEmpty, (!allItems.isEmpty || !searchPending) {
                Text(model.searchStatus).font(.system(size: 10)).foregroundStyle(Theme.secondary)
                    .lineLimit(3)
                    .padding(.horizontal, 20).padding(.bottom, 6)
            }
            ForEach(banners, id: \.self) { text in
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.warning)
                    .lineLimit(2)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 6)
            }
            if allItems.isEmpty {
                ZStack { emptyState }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(visibleItems) { message in
                            HStack(spacing: 2) {
                                if selecting {
                                    Button {
                                        if selectedIDs.contains(message.id) { selectedIDs.remove(message.id) }
                                        else { selectedIDs.insert(message.id) }
                                    } label: {
                                        Image(systemName: selectedIDs.contains(message.id) ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(selectedIDs.contains(message.id) ? Theme.accent : Theme.secondary)
                                    }.buttonStyle(.plain).padding(.leading, 5).help("Select message")
                                }
                                MailRow(model: model, m: message, selected: model.detail == .message(message.id))
                                    .onAppear {
                                        if message.id == visibleItems.last?.id, visibleRowLimit < allItems.count {
                                            visibleRowLimit = min(allItems.count, visibleRowLimit + 120)
                                        }
                                    }
                            }
                        }
                        if visibleRowLimit < allItems.count {
                            Button {
                                visibleRowLimit = min(allItems.count, visibleRowLimit + 120)
                            } label: {
                                Label("Load 120 more · \((allItems.count - visibleRowLimit).formatted()) remaining", systemImage: "arrow.down")
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
                }
                .scrollIndicators(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.canvas)
        .onChange(of: listScopeKey) { _, _ in
            visibleRowLimit = 120
            selectedIDs.removeAll()
        }
        .onChange(of: model.mailOrganization.labels) { _, labels in
            if let selectedLabel, !labels.contains(selectedLabel) { self.selectedLabel = nil }
        }
    }

    private func header(messageCount: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 11) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(dayGreeting)
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.85)
                    Text(selectedLabel.map { "\(listTitle) · \($0)" } ?? listTitle)
                        .font(.system(size: 11.5)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 3)
                Text("\((searchActive ? model.searchResults.count : messageCount).formatted()) emails")
                    .font(.system(size: 10.5, weight: .medium)).foregroundStyle(Theme.secondary)
                    .lineLimit(1).fixedSize()
                Menu {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
                    Button(selecting ? "Done selecting" : "Select messages", systemImage: "checkmark.circle") { selecting.toggle(); selectedIDs.removeAll() }
                    if !model.mailOrganization.labels.isEmpty {
                        Menu("Filter by label") {
                            Button("All labels") { selectedLabel = nil }
                            ForEach(model.mailOrganization.labels, id: \.self) { label in
                                Button { selectedLabel = label } label: {
                                    if selectedLabel == label { Label(label, systemImage: "checkmark") } else { Text(label) }
                                }
                            }
                        }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.secondary)
                        .frame(width: 29, height: 29)
                        .background(Theme.surface.opacity(0.72), in: Circle())
                        .overlay(Circle().strokeBorder(Theme.hairline))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Message list actions")
            }
            if searchActive || model.folder != .inbox {
                Text(searchActive ? "\(model.searchResults.count.formatted()) search results" : "\(listTitle) · \(messageCount.formatted()) messages")
                    .font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 7).padding(.bottom, 3)
    }

    private var dayGreeting: String {
        let hour = Calendar.current.component(.hour, from: .now)
        if hour < 12 { return "Good morning" }
        if hour < 17 { return "Good afternoon" }
        return "Good evening"
    }

    private var listTitle: String {
        switch model.detail {
        case .important: return "Important"
        case .otherMail: return "Other"
        case .waitingReplies: return "Waiting for Reply"
        default: return model.folder.title
        }
    }

    private var tabs: some View {
        HStack(spacing: 7) {
            HStack(spacing: 2) {
                tabButton("All", .all)
                tabButton("Primary", .primary)
                tabButton("Updates", .updates)
                tabButton("Promos", .promotions)
            }
            .padding(3)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(Theme.surface.opacity(0.72), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.hairline))

            Button { selectTab(tab == .unread ? .all : .unread) } label: {
                Image(systemName: tab == .unread ? "envelope.badge.fill" : "envelope.badge")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(tab == .unread ? Theme.accent : Theme.secondary)
                    .frame(width: 38, height: 38)
                    .background(tab == .unread ? Theme.accent.opacity(0.12) : Theme.surface.opacity(0.72),
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(tab == .unread ? Theme.accent.opacity(0.28) : Theme.hairline))
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            }
            .buttonStyle(.plain)
            .help(tab == .unread ? "Show all mail" : "Show unread mail")
            .accessibilityLabel(tab == .unread ? "Show all mail" : "Unread mail")
            .accessibilityAddTraits(tab == .unread ? .isSelected : [])
        }
        .frame(maxWidth: .infinity)
    }

    private func selectTab(_ value: ListTab) {
        if model.folder == .archive && !searchActive { model.show(.inbox) }
        tab = value
    }

    private func bulk(_ action: AppModel.BulkAction) {
        let targets = items.filter { selectedIDs.contains($0.id) }
        Task { await model.performBulk(targets, action: action); selectedIDs.removeAll() }
    }

    private func tabButton(_ title: String, _ t: ListTab) -> some View {
        let selected = tab == t && (model.folder != .archive || searchActive)
        return SegmentedMailTab(title: title, selected: selected) { selectTab(t) }
    }

    private var banners: [String] {
        var out = model.accounts.compactMap { a in model.errors[a.id].map { "\(a.email): \($0)" } }
        if let e = model.actionError { out.append(e) }
        return out
    }

    @ViewBuilder private var emptyState: some View {
        if model.accounts.isEmpty {
            ContentUnavailableView {
                Label("No accounts", systemImage: "person.crop.circle.badge.plus")
            } description: {
                Text("Add a mailbox from the sidebar.")
            }
        } else if searchActive && searchPending {
            VStack(spacing: 12) {
                ProgressView().controlSize(.regular)
                Text("Searching your mail").font(.system(size: 13, weight: .semibold))
                Text(LocalizedStringKey(model.searchStatus.isEmpty ? "Checking your accounts…" : model.searchStatus))
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center).lineLimit(3)
            }.padding(20)
        } else if searchActive {
            if model.searchResults.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                ContentUnavailableView("No unread results", systemImage: "envelope.open", description: Text("Choose All Mail to see every match."))
            }
        } else if model.loading {
            ProgressView().controlSize(.small)
        } else {
            ContentUnavailableView {
                Label(emptyTabTitle, systemImage: model.folder.symbol)
            }
        }
    }

    private var emptyTabTitle: String {
        switch tab {
        case .all: return "Nothing here"
        case .primary: return "No Primary mail"
        case .updates: return "No Updates"
        case .promotions: return "No Promotions"
        case .unread: return "Nothing unread"
        }
    }
}

struct MailRow: View {
    @ObservedObject var model: AppModel
    let m: MailMessage
    let selected: Bool
    @State private var hovering = false

    private var account: Account? { model.account(m.accountID) }

    var body: some View {
        Button { model.open(m) } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    MailAvatar(name: m.sender, email: m.fromAddr, size: 34)
                    if let account {
                        ProviderMark(preset: account.preset, size: 13)
                            .background(Theme.canvas, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.canvas, lineWidth: 1))
                            .offset(x: 3, y: 3)
                    }
                }
                .frame(width: 37, height: 37)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(m.sender)
                            .font(.system(size: 12.5, weight: m.isRead ? .medium : .semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(shortDate(m.date))
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                            .fixedSize()
                    }
                    HStack(spacing: 5) {
                        if !m.isRead { Circle().fill(Color.teal).frame(width: 5, height: 5).accessibilityLabel("Unread") }
                        Text(m.subject.isEmpty ? "(No subject)" : m.subject)
                            .font(.system(size: 13, weight: m.isRead ? .regular : .semibold))
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !m.preview.isEmpty {
                        Text(m.preview).font(.system(size: 11.5)).foregroundStyle(Theme.secondary)
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if !model.labels(for: m).isEmpty {
                        HStack(spacing: 4) {
                            ForEach(Array(model.labels(for: m).prefix(2)), id: \.self) { label in
                                Text(label).font(.system(size: 9, weight: .medium))
                                    .lineLimit(1).padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Theme.accent.opacity(0.14), in: Capsule())
                            }
                        }.foregroundStyle(Theme.accent)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(selected ? Theme.selected.opacity(0.7) : (hovering ? Theme.selected.opacity(0.4) : Color.clear))
            )
            .overlay(alignment: .bottom) {
                Rectangle().fill(Theme.hairline).frame(height: 1).padding(.leading, 39)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .contextMenu {
            MailOrganizationActions(model: model, message: m)
            Divider()
            Button(m.isRead ? "Mark as Unread" : "Mark as Read") { model.toggleRead(m) }
            Button("Reply") { model.open(m); model.compose(reply: m) }
            Menu("Snooze") {
                Button("For one hour") { model.snooze(m, until: Date().addingTimeInterval(3600)) }
                Button("Until tomorrow") { model.snooze(m, until: Date().addingTimeInterval(86400)) }
            }
            Divider()
            Button("Archive") { model.move(m, to: .archive) }
            Button("Move to Junk") { model.move(m, to: .junk) }
            if m.role != .trash {
                Button("Move to Trash", role: .destructive) { model.move(m, to: .trash) }
            }
        }
    }
}

private struct MailOrganizationActions: View {
    @ObservedObject var model: AppModel
    let message: MailMessage
    var body: some View {
        Menu("Category") {
            Button("Automatic") { model.setCategory(nil, for: message) }
            ForEach(MailCategory.allCases, id: \.self) { category in
                Button { model.setCategory(category, for: message) } label: {
                    if model.category(for: message) == category { Label(category.title, systemImage: "checkmark") }
                    else { Text(category.title) }
                }
            }
        }
        Menu("Labels") {
            ForEach(model.mailOrganization.labels, id: \.self) { label in
                Button { model.toggleLabel(label, for: message) } label: {
                    if model.labels(for: message).contains(label) { Label(label, systemImage: "checkmark") } else { Text(label) }
                }
            }
            if !model.mailOrganization.labels.isEmpty { Divider() }
            Button("New label…") { createLabel() }
            if !model.mailOrganization.labels.isEmpty {
                Menu("Delete label") {
                    ForEach(model.mailOrganization.labels, id: \.self) { label in
                        Button(label, role: .destructive) { confirmDelete(label) }
                    }
                }
            }
        }
    }
    private func createLabel() {
        let alert = NSAlert()
        alert.messageText = "New label"
        alert.informativeText = "Labels are stored on this Mac and included in AckMail backups."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Label name"
        alert.accessoryView = field
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        model.addLabel(field.stringValue)
        let name = String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        if let label = model.mailOrganization.labels.first(where: { $0.localizedCaseInsensitiveCompare(name) == .orderedSame }),
           !model.labels(for: message).contains(label) { model.toggleLabel(label, for: message) }
    }
    private func confirmDelete(_ label: String) {
        let alert = NSAlert()
        alert.messageText = "Delete label “\(label)” ?"
        alert.informativeText = "This removes the label from all messages on this Mac."
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn { model.deleteLabel(label) }
    }
}

struct MailAvatar: View {
    let name: String
    var email: String? = nil
    var size: CGFloat = 32
    @AppStorage("useContactPhotos") private var useContactPhotos = true
    @AppStorage("useGravatarPhotos") private var useGravatarPhotos = false
    @State private var contactImage: NSImage?

    var body: some View {
        ZStack {
            if useContactPhotos, let contactImage {
                Image(nsImage: contactImage).resizable().scaledToFill()
            } else {
                Text(String(name.first.map(String.init) ?? "?").uppercased())
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Tint.pick(name))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .onAppear(perform: loadContactImage)
        .onChange(of: email) { _, _ in contactImage = nil; loadContactImage() }
        .onChange(of: useContactPhotos) { _, _ in contactImage = nil; loadContactImage() }
        .onChange(of: useGravatarPhotos) { _, _ in contactImage = nil; loadContactImage() }
        .onReceive(NotificationCenter.default.publisher(for: .ackmailContactsAccessChanged)) { _ in contactImage = nil; loadContactImage() }
    }

    private func loadContactImage() {
        guard useContactPhotos, let email, !email.isEmpty else { contactImage = nil; return }
        ContactPhotoStore.shared.image(for: email, allowGravatar: useGravatarPhotos) { [self] img in
            // Only set if this email is still current (avoid races)
            if self.email == email { self.contactImage = img }
        }
    }
}

// MARK: - Detail pane: reader, compose, add account, settings

struct DetailColumn: View {
    @ObservedObject var model: AppModel
    var isSearching = false

    var body: some View {
        Group {
            switch model.detail {
            case .empty:
                emptyDetail
            case .message(let id):
                if let m = model.message(id) { ReaderPane(model: model, m: m).id(m.id) } else { emptyDetail }
            case .compose:
                ComposeView(model: model)
            case .addAccount:
                AddAccountView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            case .home:
                emptyDetail
            case .scheduled:
                ScheduledView(model: model)
            case .snoozed:
                SnoozedView(model: model)
            case .followUpReminders:
                FollowUpRemindersView(model: model)
            case .subscriptions:
                SubscriptionsView(model: model)
            case .calendar:
                MailCalendarView(model: model)
            case .important, .otherMail:
                emptyDetail
            case .waitingReplies:
                ContentUnavailableView("Select a conversation", systemImage: "arrowshape.turn.up.left.badge.clock",
                                       description: Text("Threads without a newer reply appear in the list after \(model.followUpDays) days."))
            case .chat:
                ChatView(chat: model.chat, model: model)
            case .settings:
                SettingsView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas)
    }

    private var emptyDetail: some View {
        Group {
            if isSearching {
                ContentUnavailableView("Select a search result", systemImage: "magnifyingglass", description: Text("Choose a message from the results to read it here."))
            } else {
                ContentUnavailableView("Select a message", systemImage: "envelope.open",
                                       description: Text("Choose an email from the list to read it here."))
            }
        }
    }
}

struct ReaderPane: View {
    @ObservedObject var model: AppModel
    let m: MailMessage
    @State private var reply = ""
    @State private var replyAttachments: [OutgoingAttachment] = []
    @StateObject private var richReply = RichReplyController()
    @State private var replying = false
    @State private var replyError: String?
    @State private var replyBoxVisible = false
    @State private var aiNote: String?
    @State private var aiBusy = false
    @State private var showTranslation = false
    @State private var translationText = ""
    @State private var translationHTML: String?
    @State private var translationTarget = ""
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @State private var showTrashConfirmation = false
    @State private var showDiscardReplyConfirmation = false
    @State private var showLinkEditor = false
    @State private var showReplyEmoji = false
    @State private var replyLink = ""
    private var replySignature: String { MailSignature.forAccount(m.accountID) }

    private var account: Account? { model.account(m.accountID) }

    private var translationLanguage: String {
        if appLanguage != "system", appLanguage != "en" { return appLanguage }
        let preferred = Locale.preferredLanguages.first?.split(separator: "-").first.map(String.init) ?? "en"
        return preferred == "en" ? "" : preferred
    }

    var body: some View {
        readerContent
        .alert("Add link", isPresented: $showLinkEditor) {
            TextField("https://example.com", text: $replyLink)
            Button("Add") {
                do { try richReply.insertLink(replyLink); replyLink = "" }
                catch { replyError = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Add a link to the selected text.") }
        .confirmationDialog("Discard this reply?", isPresented: $showDiscardReplyConfirmation, titleVisibility: .visible) {
            Button("Discard reply", role: .destructive) { reply = ""; replyAttachments = []; richReply.savedText = nil; closeReplyBox() }
            Button("Cancel", role: .cancel) { }
        }
        .confirmationDialog("Move this message to Trash?", isPresented: $showTrashConfirmation, titleVisibility: .visible) {
            Button("Move to Trash", role: .destructive) { model.move(m, to: .trash) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("“\(m.subject.isEmpty ? "This message" : m.subject)” will be moved to Trash.")
        }
    }

    private var readerContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            readerToolbar
                .padding(.horizontal, 18)
                .frame(height: 48)
                .overlay(alignment: .bottom) { Rectangle().fill(Theme.hairline).frame(height: 1) }
            header
                .padding(.horizontal, 24)
                .padding(.top, 17)
                .padding(.bottom, 12)
            let chronologicalThread = model.threadMessages(for: m)
            let classicThread = MailThreadStyle.isClassic(for: m.accountID)
            let thread = classicThread ? Array(chronologicalThread.reversed()) : chronologicalThread
            if thread.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        Text(classicThread ? "Classic" : "Conversation").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.secondary)
                        ForEach(thread) { message in
                            Button { model.open(message) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(message.sender).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                                    Text(message.date.map { shortDate($0) } ?? "Unknown date")
                                        .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(message.id == m.id ? Theme.accent.opacity(0.14) : Theme.surface,
                                            in: RoundedRectangle(cornerRadius: 8))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(message.id == m.id ? Theme.accent.opacity(0.4) : Theme.stroke))
                            }.buttonStyle(.plain).disabled(message.id == m.id)
                        }
                    }.padding(.horizontal, 22).padding(.bottom, 10)
                }.fixedSize(horizontal: false, vertical: true)
            }
            if let aiNote {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "sparkles").foregroundStyle(Theme.accent)
                    Text(aiNote).font(.system(size: 12)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    Button { self.aiNote = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.secondary) }
                        .buttonStyle(.plain)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.accent.opacity(0.08)))
                .padding(.horizontal, 22)
                .padding(.bottom, 10)
            }
            messagePane


        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: replyBoxVisible)
    }

    private var readerToolbar: some View {
        let thread = MailThreadStyle.isClassic(for: m.accountID)
            ? Array(model.threadMessages(for: m).reversed())
            : model.threadMessages(for: m)
        let current = thread.firstIndex(where: { $0.id == m.id }) ?? 0
        return HStack(spacing: 5) {
            readerIcon("Back to messages", "arrow.left") { model.detail = .empty }
            Rectangle().fill(Theme.hairline).frame(width: 1, height: 19).padding(.horizontal, 5)
            readerIcon("Move to Trash", "trash") { showTrashConfirmation = true }
            readerIcon("Archive", "archivebox") { model.move(m, to: .archive) }
            readerIcon("Report as Junk", "exclamationmark.octagon") { model.move(m, to: .junk) }
            Menu {
                MailOrganizationActions(model: model, message: m)
                Divider()
                Button(m.isRead ? "Mark as Unread" : "Mark as Read", systemImage: "envelope.badge") { model.toggleRead(m) }
                Button("Snooze", systemImage: "moon.zzz") { model.snooze(m, until: Date().addingTimeInterval(3600)) }
                Divider()
                Button("Summarize with AckAI", systemImage: "sparkles") { summarize() }
                Button("Draft a reply with AckAI", systemImage: "wand.and.stars") { aiReply() }
                if #available(macOS 15.0, *) {
                    Button(showTranslation ? "Show original" : "Translate email", systemImage: "translate") { translateMessage() }
                        .disabled(!hasBodyText || aiBusy)
                }
            } label: {
                    Image(systemName: "ellipsis.vertical")
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.secondary)
                    .frame(width: 30, height: 30)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More message actions")
            Spacer(minLength: 8)
            Button { if current > 0 { model.open(thread[current - 1]) } } label: {
                Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                    .frame(width: 25, height: 28)
            }.buttonStyle(ReaderToolButtonStyle()).disabled(current == 0).help("Previous message in conversation")
            Text("\(current + 1) of \(max(thread.count, 1))")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.secondary).monospacedDigit()
                .fixedSize()
            Button { if current + 1 < thread.count { model.open(thread[current + 1]) } } label: {
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                    .frame(width: 25, height: 28)
            }.buttonStyle(ReaderToolButtonStyle()).disabled(current + 1 >= thread.count).help("Next message in conversation")
        }
    }

    private func readerIcon(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
        }.buttonStyle(ReaderToolButtonStyle()).help(title).accessibilityLabel(title)
    }

    private var messagePane: some View {
        GeometryReader { geometry in
            let width = replyBoxVisible ? min(360, max(220, geometry.size.width - 36)) : 100
            let height = replyBoxVisible ? min(420, max(260, geometry.size.height - 36)) : 38
            let shape = RoundedRectangle(cornerRadius: replyBoxVisible ? 20 : 19, style: .continuous)
            ZStack(alignment: .bottomTrailing) {
                bodyArea.frame(maxWidth: .infinity, maxHeight: .infinity)
                ZStack {
                    if replyBoxVisible {
                        replyBar.transition(.opacity)
                    } else {
                        Button { revealReplyBox() } label: {
                            Label("Reply", systemImage: "arrowshape.turn.up.left.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Reply").accessibilityLabel("Reply to this email")
                        .transition(.opacity)
                    }
                }
                .frame(width: width, height: height, alignment: .bottomTrailing)
                .background(shape.fill(replyBoxVisible ? Theme.canvas : Theme.accent))
                .clipShape(shape)
                .overlay(shape.strokeBorder(replyBoxVisible ? Theme.stroke : Color.white.opacity(0.22)))
                .shadow(color: .black.opacity(replyBoxVisible ? 0.12 : 0.18), radius: 12, y: 4)
                .padding(.trailing, 18).padding(.bottom, 18)
                .zIndex(2)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var actions: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 5) {
                Button { toggleReplyBox() } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                    .keyboardShortcut("r", modifiers: .command).help("Reply")
                Button {
                    Task {
                        do { try await model.composeReplyAll(m) }
                        catch { model.actionError = "Could not prepare reply all: \(error.localizedDescription)" }
                    }
                } label: { Label("Reply All", systemImage: "arrowshape.turn.up.left.2") }
                    .help("Reply to all recipients")
                Button { model.compose(forward: m) } label: { Label("Forward", systemImage: "arrowshape.turn.up.right") }
                    .keyboardShortcut("f", modifiers: [.command, .shift]).help("Forward")
                Divider().frame(height: 18).padding(.horizontal, 3)
                actionButton("Summarize with AI", "sparkles") { summarize() }.disabled(aiBusy)
                actionButton("Draft reply with AI", "wand.and.stars") { aiReply() }.disabled(aiBusy)
                if #available(macOS 15.0, *) {
                    actionButton(showTranslation ? "Show Original" : "Translate Email", "translate") { translateMessage() }
                        .disabled(!hasBodyText || aiBusy)
                }
                if let signInURL = magicSignInURL {
                    actionButton("Open sign-in link", "person.badge.key") { confirmMagicSignInLink(signInURL) }
                }
                if model.waitingReplies.contains(where: { $0.id == m.id }) || m.role == .sent {
                    Menu {
                        if model.waitingReplies.contains(where: { $0.id == m.id }) {
                            Button("Write follow-up", systemImage: "arrowshape.turn.up.left.badge.clock") { model.composeFollowUp(m) }
                        }
                        if m.role == .sent {
                            Menu("Remind me if there is no reply") {
                                Button("In 1 day") { model.setFollowUpReminder(m, after: 86_400) }
                                Button("In 3 days") { model.setFollowUpReminder(m, after: 3 * 86_400) }
                                Button("In 1 week") { model.setFollowUpReminder(m, after: 7 * 86_400) }
                            }
                        }
                    } label: { Image(systemName: "ellipsis").frame(width: 22) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More email actions")
                }
                if model.workingMessageIDs.contains(m.id) || aiBusy { ProgressView().controlSize(.small) }
            }
            .font(.system(size: 11, weight: .medium)).buttonStyle(.bordered).controlSize(.small)
        }.scrollIndicators(.hidden).fixedSize(horizontal: false, vertical: true)
    }

    private var hasBodyText: Bool {
        guard let body = model.body else { return false }
        return !(body.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) ||
            !(body.html?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private var magicSignInURL: URL? {
        guard let body = model.body else { return nil }
        let text = body.text ?? MIME.stripTags(body.html ?? "")
        return MailMagicLink.detect(subject: m.subject, text: text, html: body.html ?? "")
    }

    private func confirmMagicSignInLink(_ url: URL) {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow else { return }
        let trackingKeys: Set<String> = ["gclid", "fbclid", "dclid", "msclkid", "mc_cid", "mc_eid"]
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        if var copy = components {
            let filtered = (copy.queryItems ?? []).filter {
                !trackingKeys.contains($0.name.lowercased()) && !$0.name.lowercased().hasPrefix("utm_")
            }
            copy.queryItems = filtered
            components = copy
        }
        let safeURL = components?.url ?? url
        let alert = NSAlert()
        alert.messageText = "Open this sign-in link?"
        alert.informativeText = "Sign-in links can grant access to your account. Only continue if you trust the sender.\n\nDestination: \(safeURL.host ?? "Unknown site")"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open Link")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { NSWorkspace.shared.open(safeURL) }
        }
    }

    private func prepareBodyText() async throws -> String {
        guard let body = model.body else { throw MailError("The message is still loading.") }
        let plain = body.text
        let html = body.html
        let text = try await AppModel.background {
            if let plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return plain }
            return MIME.stripTags(html ?? "")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MailError("This message has no text to process.")
        }
        return text
    }

    private func summarize() {
        guard hasBodyText else { aiNote = "The message is still loading."; return }
        aiBusy = true; aiNote = "Summarizing… Longer emails may take a little longer."
        Task {
            do {
                let text = try await prepareBodyText()
                aiNote = try await model.aiSummarize(m, bodyText: text)
            } catch { aiNote = error.localizedDescription }
            aiBusy = false
        }
    }

    private func translateMessage() {
        if showTranslation { showTranslation = false; return }
        translationTarget = translationLanguage
        aiBusy = true; aiNote = "Preparing message for translation…"
        Task {
            do {
                let text = try await prepareBodyText()
                translationText = text
                translationHTML = model.body?.html
                aiNote = nil; showTranslation = true
            } catch { aiNote = error.localizedDescription }
            aiBusy = false
        }
    }

    private func aiReply() {
        revealReplyBox()
        guard hasBodyText else { aiNote = "The message is still loading."; return }
        aiBusy = true; replyError = nil
        Task {
            do {
                let text = try await prepareBodyText()
                let generated = try await model.aiReply(to: m, bodyText: text, instruction: "")
                reply = MailSignature.preserving(from: reply, replacement: generated, signature: replySignature)
                richReply.focus()
            } catch { replyError = error.localizedDescription }
            aiBusy = false
        }
    }

    private func toggleReplyBox() {
        if replyBoxVisible {
            closeReplyBox()
        } else {
            revealReplyBox()
        }
    }

    private func revealReplyBox() {
        let initial = reply.isEmpty ? MailSignature.initial(replySignature) : ""
        if !initial.isEmpty { reply = initial }
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { replyBoxVisible = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { richReply.focus(atStart: !initial.isEmpty) }
    }

    private func actionButton(_ title: String, _ symbol: String, role: ButtonRole? = nil, _ run: @escaping () -> Void) -> some View {
        Button(role: role, action: run) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(ReaderToolButtonStyle())
        .help(title).accessibilityLabel(title)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(m.subject.isEmpty ? "(No subject)" : m.subject)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .textSelection(.enabled).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                Text(m.date?.formatted(date: .abbreviated, time: .shortened) ?? "")
                    .font(.system(size: 11)).foregroundStyle(Theme.secondary).fixedSize()
            }
            HStack(alignment: .center, spacing: 10) {
                MailAvatar(name: m.sender, email: m.fromAddr, size: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(m.sender).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    HStack(spacing: 5) {
                        Text(m.fromAddr).font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(1)
                        if let account { Text("·").foregroundStyle(Theme.secondary); ProviderMark(preset: account.preset, size: 13) }
                    }
                }
                Spacer(minLength: 5)
                Button { model.toggleRead(m) } label: {
                    Image(systemName: m.isRead ? "envelope.open" : "envelope.badge")
                        .font(.system(size: 13, weight: .medium)).frame(width: 30, height: 30)
                }.buttonStyle(ReaderToolButtonStyle()).help(m.isRead ? "Mark unread" : "Mark read")
                Menu {
                    Button("Reply", systemImage: "arrowshape.turn.up.left") { toggleReplyBox() }
                    Button("Reply All", systemImage: "arrowshape.turn.up.left.2") {
                        Task { do { try await model.composeReplyAll(m) } catch { model.actionError = "Could not prepare reply all: \(error.localizedDescription)" } }
                    }
                    Button("Forward", systemImage: "arrowshape.turn.up.right") { model.compose(forward: m) }
                } label: {
                    Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).frame(width: 30, height: 30)
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().buttonStyle(ReaderToolButtonStyle()).help("More sender actions")
            }
            if let warning = MailSenderSafety.warning(senderName: m.sender, address: m.fromAddr) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill").foregroundStyle(Theme.warning)
                    Text(warning).font(.system(size: 11, weight: .medium)).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Report as Spam") { model.move(m, to: .junk) }.buttonStyle(.borderless)
                    Button("Block Sender") {
                        MailSenderBlocklist.add(m.fromAddr)
                        model.move(m, to: .junk)
                    }.buttonStyle(.borderless)
                }
                .padding(10)
                .background(Theme.warning.opacity(0.09), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.warning.opacity(0.24)))
            }
            actions
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
    }

    @ViewBuilder private var bodyArea: some View {
        if model.bodyLoading {
            pendingBody(error: nil)
        } else if let e = model.bodyError {
            pendingBody(error: e)
        } else if let b = model.body {
            VStack(spacing: 0) {
                if showTranslation {
                    if #available(macOS 15.0, *) {
                        EmailTranslationView(text: translationText, html: translationHTML, allowImages: model.allowImages, targetLanguage: $translationTarget) { showTranslation = false }
                    } else {
                        ContentUnavailableView("Translation unavailable", systemImage: "translate", description: Text("Email translation requires macOS 15 or later."))
                    }
                } else {
                if b.html != nil {
                    HStack {
                        Spacer()
                        Toggle("Load remote images", isOn: $model.allowImages)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 11))
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 6)
                }
                if let html = b.html {
                    HTMLView(
                        html: html,
                        allowImages: model.allowImages,
                        onReportSpam: { model.move(m, to: .junk) },
                        onBlockSender: {
                            MailSenderBlocklist.add(m.fromAddr)
                            model.move(m, to: .junk)
                        }
                    )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .padding(.horizontal, 18)
                        .padding(.bottom, 8)
                } else {
                    ScrollView {
                        Text(b.text ?? "(empty message)")
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 22)
                            .padding(.bottom, 12)
                    }
                }
                }
                if !b.attachments.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Attachments").font(.system(size: 12, weight: .semibold))
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(b.attachments) { attachment in
                                    Button {
                                        let panel = NSSavePanel()
                                        panel.nameFieldStringValue = URL(fileURLWithPath: attachment.name).lastPathComponent
                                        if panel.runModal() == .OK, let url = panel.url {
                                            do { try attachment.data.write(to: url, options: .atomic) }
                                            catch { model.actionError = "Could not save attachment: \(error.localizedDescription)" }
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "doc.fill").font(.system(size: 18)).foregroundStyle(Theme.accent)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(attachment.name).lineLimit(1).font(.system(size: 11, weight: .medium))
                                                Text("\(ByteCountFormatter.string(fromByteCount: Int64(attachment.data.count), countStyle: .file))  ·  Download")
                                                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                                            }
                                        }.padding(9).frame(minWidth: 150, alignment: .leading)
                                            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8))
                                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.stroke))
                                    }.buttonStyle(.plain).help("Save attachment")
                                }
                            }
                        }.fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 22).padding(.bottom, 8)
                }
            }
        }
    }

    private func pendingBody(error: String?) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 9) {
                    if error == nil { ProgressView().controlSize(.small) }
                    else { Image(systemName: "exclamationmark.circle").foregroundStyle(Theme.warning) }
                    Text(LocalizedStringKey(error == nil ? "Opening message…" : "Couldn’t load the full message"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 0)
                    if error != nil {
                        Button("Try again") { model.open(m) }.buttonStyle(.bordered)
                    }
                }
                .foregroundStyle(Theme.secondary)
                if let error {
                    Text(error).font(.system(size: 11)).foregroundStyle(Theme.secondary).textSelection(.enabled)
                }
                if !m.preview.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("MESSAGE PREVIEW")
                            .font(.system(size: 10, weight: .semibold)).tracking(0.7).foregroundStyle(Theme.secondary)
                        Text(m.preview)
                            .font(.system(size: 13)).lineSpacing(4).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke))
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var replyBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                MailAvatar(name: m.sender, email: m.fromAddr, size: 22)
                Text("Replying to").foregroundStyle(Theme.secondary)
                Text(m.sender).fontWeight(.semibold).lineLimit(1)
                Spacer(minLength: 4)
                Button(action: closeReplyBox) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 24, height: 24)
                        .background(Theme.canvas.opacity(0.7), in: Circle())
                }
                .buttonStyle(.plain).help("Close reply").accessibilityLabel("Close reply")
            }
            .font(.system(size: 11))
            ZStack(alignment: .topLeading) {
                RichReplyEditor(text: $reply, controller: richReply)
                    .frame(maxWidth: .infinity, minHeight: richReply.contentHeight, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                GeometryReader { geometry in
                    if let point = richReply.selectionPoint, !richReply.showFormatting {
                        formattingToolbar
                            .position(x: min(max(point.x + 4, 80), max(80, geometry.size.width - 80)),
                                      y: min(max(point.y + 22, 18), max(18, geometry.size.height - 18)))
                            .zIndex(1)
                    }
                }.allowsHitTesting(richReply.selectionPoint != nil && !richReply.showFormatting)
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if richReply.showFormatting { formattingToolbar.frame(maxWidth: .infinity, alignment: .leading) }
            AttachmentChips(attachments: $replyAttachments)
            if let replyError {
                Text(replyError).font(.system(size: 11)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider().overlay(Theme.hairline)
            HStack(spacing: 16) {
                Button { richReply.showFormatting.toggle() } label: { Text("Aa").font(.system(size: 14)).frame(width: 26, height: 26) }
                    .buttonStyle(ReaderToolButtonStyle()).help("Formatting").accessibilityLabel("Show formatting")
                Button { addReplyAttachment() } label: { Image(systemName: "paperclip").frame(width: 26, height: 26) }
                    .buttonStyle(ReaderToolButtonStyle()).help("Attach files").accessibilityLabel("Attach files")
                Button { addReplyAttachment(imagesOnly: true) } label: { Image(systemName: "photo").frame(width: 26, height: 26) }
                    .buttonStyle(ReaderToolButtonStyle()).help("Attach an image").accessibilityLabel("Attach an image")
                Button { replyLink = ""; showLinkEditor = true } label: { Image(systemName: "link").frame(width: 26, height: 26) }
                    .buttonStyle(ReaderToolButtonStyle()).help("Add link to selected text").accessibilityLabel("Add link")
                Button { showReplyEmoji.toggle() } label: { Image(systemName: "face.smiling").frame(width: 26, height: 26) }
                    .buttonStyle(ReaderToolButtonStyle()).help("Insert emoji").accessibilityLabel("Insert emoji")
                    .popover(isPresented: $showReplyEmoji, arrowEdge: .top) {
                        EmojiPicker { emoji in richReply.insertEmoji(emoji); showReplyEmoji = false }
                    }
                Spacer(minLength: 0)
                Menu {
                    Button("Add signature") { addReplySignature() }
                    Button("Discard reply", role: .destructive) { showDiscardReplyConfirmation = true }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More reply options")
            }.font(.system(size: 14)).foregroundStyle(Theme.secondary).padding(.vertical, 3)
            HStack {
                Text("⌘ Return to send").font(.system(size: 10)).foregroundStyle(Theme.secondary)
                Spacer(minLength: 4)
                if replying { ProgressView().controlSize(.small) }
                HStack(spacing: 0) {
                    Button(action: sendReply) { Label("Send", systemImage: "paperplane.fill") }
                        .keyboardShortcut(.return, modifiers: .command).disabled(sendDisabled)
                    Divider().frame(height: 18).overlay(Color.white.opacity(0.4)).padding(.horizontal, 7)
                    Menu {
                        Button("In 1 hour") { scheduleReply(at: Date().addingTimeInterval(3600)) }
                        Button("Tomorrow at 9:00") { scheduleReply(at: ComposeView.tomorrowMorning()) }
                        Button("Monday at 9:00") { scheduleReply(at: ComposeView.nextMonday()) }
                    } label: { Image(systemName: "chevron.down") }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                        .help("Schedule reply").disabled(sendDisabled)
                }
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(Capsule().fill(sendDisabled ? Theme.secondary.opacity(0.45) : Theme.accent))
                .buttonStyle(.plain)
            }

        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var formattingToolbar: some View {
        HStack(spacing: 2) {
            formatButton("Bold", "bold", "bold")
            formatButton("Italic", "italic", "italic")
            formatButton("Underline", "underline", "underline")
            formatButton("Strikethrough", "strikethrough", "strike")
        }.padding(3).background(Theme.canvas, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.stroke))
            .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
    }

    private func addReplySignature() {
        let signature = replySignature.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !signature.isEmpty else {
            replyError = "Add a signature in Settings → General first."
            return
        }
        let next = MailSignature.adding(to: reply, signature: signature)
        guard next != reply else { replyError = "This signature is already in the reply."; return }
        let suffix = String(next.dropFirst(reply.count))
        if next.hasPrefix(reply), let updated = richReply.appendText(suffix) { reply = updated }
        else { reply = next }
        replyError = nil
        richReply.focus(atStart: next.hasPrefix("\n\n") && reply.trimmingCharacters(in: .whitespacesAndNewlines) == signature)
    }

    private func addReplyAttachment(imagesOnly: Bool = false) {
        do {
            try AttachmentPicker.add(to: &replyAttachments, kind: imagesOnly ? .images : .files)
            replyError = nil
        } catch { replyError = "Could not attach file: \(error.localizedDescription)" }
    }

    private func scheduleReply(at date: Date) {
        guard let recipient = MIME.emailAddresses(m.fromAddr).first else { replyError = "This message has no valid reply address."; return }
        do {
            let html = try richReply.html()
            var draft = Draft()
            draft.accountID = m.accountID; draft.to = recipient
            draft.subject = m.subject.lowercased().hasPrefix("re:") ? m.subject : "Re: \(m.subject)"
            draft.inReplyTo = m.messageID; draft.body = reply; draft.html = html; draft.attachments = replyAttachments
            if let error = model.enqueue(draft, at: date) { replyError = error; return }
            reply = ""; replyAttachments = []; richReply.savedText = nil
            closeReplyBox(); model.showActionNotice("Reply scheduled")
        } catch { replyError = "Could not schedule reply: \(error.localizedDescription)" }
    }

    private func formatButton(_ title: String, _ icon: String, _ action: String) -> some View {
        Button { richReply.format(action) } label: {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28)
        }.buttonStyle(ReaderToolButtonStyle()).help(title).accessibilityLabel(title)
    }

    private func closeReplyBox() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { replyBoxVisible = false }
    }

    private var sendDisabled: Bool {
        replying || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendReply() {
        let text = reply
        let html: String
        do { html = try richReply.html() }
        catch { replyError = "Could not prepare formatted reply: \(error.localizedDescription)"; return }
        replying = true
        replyError = nil
        Task {
            do {
                try await model.quickReply(m, text: text, attachments: replyAttachments, html: html)
                reply = ""
                replyAttachments = []
                withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) { replyBoxVisible = false }
                model.showActionNotice("Reply sent")
            } catch {
                replyError = error.localizedDescription
            }
            replying = false
        }
    }
}

@available(macOS 15.0, *)
private struct EmailTranslationView: View {
    let text: String
    let html: String?
    let allowImages: Bool
    @Binding var targetLanguage: String
    let onShowOriginal: () -> Void
    @State private var translatedHTML: String?
    @State private var translatedText: String?
    @State private var translationError: String?
    @State private var isTranslating = true
    @AppStorage("ackmail.translationTerms") private var translationTerms = ""

    private let languages = ["es", "fr", "de", "it", "nl", "pt", "tr", "ru", "ar", "zh-Hans", "zh-Hant", "ja", "ko", "vi", "id", "hi"]

    var body: some View {
        Group {
            if #available(macOS 26.4, *) {
                translationContent
                    .translationTask(
                        source: nil,
                        target: Locale.Language(identifier: targetLanguage.isEmpty ? "en" : targetLanguage),
                        preferredStrategy: .highFidelity
                    ) { session in
                        await performTranslation(using: session)
                    }
            } else {
                translationContent
                    .translationTask(source: nil, target: Locale.Language(identifier: targetLanguage.isEmpty ? "en" : targetLanguage)) { session in
                        await performTranslation(using: session)
                    }
            }
        }
        .onChange(of: targetLanguage) { _, _ in
            translatedHTML = nil
            translatedText = nil
            translationError = nil
            isTranslating = true
        }
    }

    private var translationContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Translated email", systemImage: "translate").font(.headline)
                Spacer()
                Picker("Translate to", selection: $targetLanguage) {
                    Text("Choose language").tag("")
                    ForEach(languages, id: \.self) { code in
                        Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                    }
                }
                .labelsHidden().frame(width: 150)
                Button("Show Original", action: onShowOriginal)
                    .accessibilityLabel("Show original email")
            }
            Divider()
            if targetLanguage.isEmpty {
                ContentUnavailableView("Choose a language", systemImage: "translate", description: Text("This choice only affects this email, not AckMail’s interface language."))
            } else if let translatedHTML {
                HTMLView(html: translatedHTML, allowImages: allowImages)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(minHeight: 280)
            } else if let translatedText {
                ScrollView { Text(translatedText).font(.system(size: 13)).foregroundStyle(.primary).textSelection(.enabled).lineSpacing(5).frame(maxWidth: .infinity, alignment: .leading) }
            } else if let translationError {
                ContentUnavailableView("Could not translate this email", systemImage: "exclamationmark.triangle", description: Text(translationError))
            } else {
                ProgressView("Translating on this Mac…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(20)
    }

    private func performTranslation(using session: TranslationSession) async {
        guard !targetLanguage.isEmpty else { isTranslating = false; return }
        translatedHTML = nil
        translatedText = nil
        translationError = nil
        isTranslating = true
        do {
            if let html, !html.isEmpty {
                let output = try await translateHTML(html, using: session)
                if output.isEmpty { translatedText = try await session.translate(text).targetText }
                else { translatedHTML = output }
            } else {
                translatedText = try await session.translate(text).targetText
            }
        } catch {
            translationError = error.localizedDescription
        }
        isTranslating = false
    }

    private func translateHTML(_ source: String, using session: TranslationSession) async throws -> String {
        let pattern = #"(?is)<(p|h[1-6]|li|td|th|blockquote)(\b[^>]*)>((?:(?!<(?:p|h[1-6]|li|td|th|blockquote)\b).)*?)</\1\s*>"#
        let regex = try NSRegularExpression(pattern: pattern)
        let nsSource = source as NSString
        let sourceRange = NSRange(location: 0, length: nsSource.length)
        let matches = regex.matches(in: source, range: sourceRange)
        // Translate readable block content as a sentence so the local translator has context.
        // Keep other visible text too: many newsletter CTAs and labels live in standalone links
        // or table fragments rather than paragraphs.
        var candidates: [(NSRange, String)] = matches.compactMap { match in
            guard match.numberOfRanges > 3 else { return nil }
            let range = match.range(at: 3)
            let plain = normalizedVisibleText(nsSource.substring(with: range))
            guard shouldTranslate(plain) else { return nil }
            return (range, plain)
        }

        let coveredBlockRanges = candidates.map(\.0)
        let excludedRanges = try ["(?is)<(script|style|head|title)\\b[^>]*>.*?</\\1\\s*>"]
            .map { try NSRegularExpression(pattern: $0) }
            .flatMap { $0.matches(in: source, range: sourceRange).map(\.range) }

        func isCovered(_ range: NSRange, by ranges: [NSRange]) -> Bool {
            ranges.contains { NSLocationInRange(range.location, $0) || NSIntersectionRange(range, $0).length > 0 }
        }

        // Translate standalone anchors without changing their href or surrounding email markup.
        let anchorRegex = try NSRegularExpression(pattern: #"(?is)<a\b[^>]*>(.*?)</a\s*>"#)
        for match in anchorRegex.matches(in: source, range: sourceRange) {
            let innerRange = match.range(at: 1)
            guard !isCovered(innerRange, by: coveredBlockRanges + excludedRanges) else { continue }
            let plain = normalizedVisibleText(nsSource.substring(with: innerRange))
            guard shouldTranslate(plain) else { continue }
            candidates.append((innerRange, plain))
        }

        // Catch short visible labels and CTA text outside the common block tags.
        let textNodeRegex = try NSRegularExpression(pattern: #"(?s)>([^<>]+)<"#)
        for match in textNodeRegex.matches(in: source, range: sourceRange) {
            let range = match.range(at: 1)
            guard !isCovered(range, by: coveredBlockRanges + excludedRanges) else { continue }
            let plain = normalizedVisibleText(nsSource.substring(with: range))
            guard shouldTranslate(plain) else { continue }
            candidates.append((range, plain))
        }
        candidates.sort { $0.0.location < $1.0.location }
        var nonOverlapping: [(NSRange, String)] = []
        for candidate in candidates where nonOverlapping.last.map({ NSIntersectionRange($0.0, candidate.0).length == 0 }) ?? true {
            nonOverlapping.append(candidate)
        }
        candidates = nonOverlapping
        guard !candidates.isEmpty else { return "" }
        var translated = [String](repeating: "", count: candidates.count)
        var pending: [(index: Int, source: String, protected: ProtectedTranslationText)] = []
        for index in candidates.indices {
            let protected = protectForTranslation(candidates[index].1)
            let key = TranslationMemory.key(source: protected.source, target: targetLanguage, glossary: translationTerms)
            if let cached = TranslationMemory.value(for: key) {
                translated[index] = cached
            } else {
                pending.append((index, protected.source, protected))
            }
        }

        // Keep each request at a meaningful paragraph or section. The system batch API
        // processes the requests independently, so splitting content into tiny labels
        // lowers translation quality for newsletters and marketing emails.
        for start in stride(from: 0, to: pending.count, by: 12) {
            let end = min(start + 12, pending.count)
            let batch = pending[start..<end].map { item in
                TranslationSession.Request(sourceText: item.source, clientIdentifier: String(item.index))
            }
            for response in try await session.translations(from: batch) {
                guard let id = response.clientIdentifier.flatMap(Int.init), translated.indices.contains(id),
                      let item = pending.first(where: { $0.index == id }) else { continue }
                let restored = item.protected.restore(response.targetText)
                let result = passesQualityChecks(source: candidates[id].1, translation: restored) ? restored : candidates[id].1
                translated[id] = result
                TranslationMemory.store(result, for: TranslationMemory.key(source: item.source, target: targetLanguage, glossary: translationTerms))
            }
        }
        var result = source
        for index in candidates.indices.reversed() {
            guard let range = Range(candidates[index].0, in: result) else { continue }
            let replacement = translated[index].isEmpty ? candidates[index].1 : translated[index]
            result.replaceSubrange(range, with: htmlEscape(replacement))
        }
        return result
    }

    private func normalizedVisibleText(_ value: String) -> String {
        MIME.stripTags(value)
            .replacingOccurrences(of: "&nbsp;", with: " ", options: .caseInsensitive)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func shouldTranslate(_ value: String) -> Bool {
        guard value.count > 1, value.rangeOfCharacter(from: .letters) != nil else { return false }
        // Avoid feeding addresses, URLs, and tracking tokens to the translator.
        guard !value.contains("@"), value.range(of: #"https?://|www\."#, options: .regularExpression) == nil else { return false }
        return true
    }

    private struct ProtectedTranslationText {
        let source: String
        let replacements: [String: String]

        func restore(_ value: String) -> String {
            replacements.reduce(value) { result, item in
                result.replacingOccurrences(of: item.key, with: item.value)
            }
        }
    }

    /// Preserve the pieces that are never language: addresses, URLs, amounts,
    /// tracking codes, and user-supplied terminology. A custom term may be written
    /// as `source = preferred wording`; a plain term is retained unchanged.
    private func protectForTranslation(_ value: String) -> ProtectedTranslationText {
        var result = value
        var replacements: [String: String] = [:]
        var sequence = 0
        func protect(_ phrase: String, replacement: String? = nil) {
            guard !phrase.isEmpty else { return }
            let token = "⟦ACKTERM\(sequence)⟧"
            sequence += 1
            result = result.replacingOccurrences(of: phrase, with: token, options: [.caseInsensitive], range: nil)
            replacements[token] = replacement ?? phrase
        }

        let patterns = [
            #"(?i)\b[\w.+-]+@[\w.-]+\.[A-Z]{2,}\b"#,
            #"(?i)\b(?:https?://|www\.)[^\s<>]+"#,
            #"(?<!\w)(?:[$€£₹]\s?\d[\d,]*(?:\.\d+)?|\d[\d,]*(?:\.\d+)?\s?%)(?!\w)"#,
            #"\b[A-Z]{2,}[A-Z0-9_-]{3,}\b"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let nsResult = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: nsResult.length)).reversed()
            for match in matches { protect(nsResult.substring(with: match.range)) }
        }

        // Run named terms last. The earlier pattern pass is deliberately first so a
        // token can never itself be mistaken for a tracking code and re-protected.
        translationTerms
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            .forEach { line in
                let pieces = line.components(separatedBy: "=").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                guard let source = pieces.first, !source.isEmpty else { return }
                protect(source, replacement: pieces.count > 1 && !pieces[1].isEmpty ? pieces[1] : source)
            }

        // Common product and standards terms should remain stable unless the person
        // explicitly overrides them in their glossary.
        ["AckMail", "Apple", "Gmail", "Google", "Microsoft", "Outlook", "iCloud", "PayPal", "WhatsApp", "Instagram", "YouTube", "GLP-1", "NAD+", "NMN", "OAuth", "API", "PDF", "CSV"].forEach { protect($0) }
        return ProtectedTranslationText(source: result, replacements: replacements)
    }

    private func passesQualityChecks(source: String, translation: String) -> Bool {
        let trimmed = translation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= min(2, source.count), trimmed.count < max(source.count * 8, 240) else { return false }
        // A surviving placeholder means the translation engine altered it; showing the
        // source is safer than exposing a mail with lost amounts or links.
        return trimmed.range(of: #"⟦ACKTERM\d+⟧"#, options: .regularExpression) == nil
    }

    private func htmlEscape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }
}

/// A device-local memory avoids a second machine-translation pass for identical
/// content. It makes recurring newsletters both faster and terminologically stable.
private enum TranslationMemory {
    private static let prefix = "ackmail.translation.memory."

    static func key(source: String, target: String, glossary: String) -> String {
        let input = "\(target)|\(glossary)|\(source)"
        let digest = SHA256.hash(data: Data(input.utf8))
        return prefix + digest.map { String(format: "%02x", $0) }.joined()
    }

    static func value(for key: String) -> String? {
        UserDefaults.standard.string(forKey: key)
    }

    static func store(_ translation: String, for key: String) {
        UserDefaults.standard.set(translation, forKey: key)
    }
}

struct ReaderToolButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        ReaderToolButtonBody(configuration: configuration, enabled: enabled)
    }
}

private struct ReaderToolButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let enabled: Bool
    @State private var hovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(configuration.role == .destructive && hovered ? Color.red : (hovered || configuration.isPressed ? Theme.accent : Theme.secondary))
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(configuration.isPressed ? Theme.accent.opacity(0.2) : (hovered ? Theme.accent.opacity(0.1) : .clear))
            )
            .opacity(enabled ? 1 : 0.35)
            .contentShape(RoundedRectangle(cornerRadius: 8))
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}
