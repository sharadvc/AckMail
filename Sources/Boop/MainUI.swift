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
        case .system: return (0xFFFFFF, 0xFAFAFB, 0xF4F5F7, 0x2B8BF2)
        case .light: return (0xFFFFFF, 0xFAFAFB, 0xF4F5F7, 0x2B8BF2)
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
    static var accent: Color { current == .system ? adaptive(NSColor(red: 0.17, green: 0.55, blue: 0.95, alpha: 1), NSColor(red: 0.35, green: 0.67, blue: 1.0, alpha: 1)) : color(current.palette.3) }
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
    static var sidebar: Color { current == .system ? adaptive(NSColor(red: 0.945, green: 0.957, blue: 0.976, alpha: 1), NSColor(red: 0.118, green: 0.125, blue: 0.145, alpha: 1)) : (isGlass ? adaptive(NSColor(white: 0.88, alpha: 0.36), NSColor(white: 0.08, alpha: 0.40)) : color(current.palette.1)) }
    static var surface: Color { current == .system ? adaptive(NSColor(white: 0.955, alpha: 1), NSColor(white: 0.18, alpha: 1)) : (isGlass ? adaptive(NSColor(white: 1, alpha: 0.48), NSColor(white: 1, alpha: 0.09)) : color(current.palette.2)) }
    static let selected = adaptive(NSColor.black.withAlphaComponent(0.055), NSColor.white.withAlphaComponent(0.12))
    static let stroke = adaptive(NSColor.black.withAlphaComponent(0.09), NSColor.white.withAlphaComponent(0.15))
    static let hairline = adaptive(NSColor.black.withAlphaComponent(0.07), NSColor.white.withAlphaComponent(0.10))
    static let secondary = Color(nsColor: .secondaryLabelColor)
    static func scheme(_ preference: String) -> ColorScheme? { (AppearanceTheme(rawValue: preference) ?? .system).scheme }
    static let warning = Color.orange
}

enum ListTab: String, Hashable { case all, primary, updates, promotions, unread }

/// FiloMail-style diagonal outline tag with a tiny 4-point sparkle accent.
struct SmartTagIcon: View {
    let color: Color
    var size: CGFloat = 14

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Image(systemName: "tag")
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(color)
            Image(systemName: "sparkle")
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(color)
                .offset(x: 2, y: -2)
        }
        .frame(width: size + 4, height: size + 4)
    }
}

// MARK: - Window

struct MainView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("appearanceTheme") private var appearanceTheme = "system"
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @AppStorage("boop.onboarding.completed") private var onboardingCompleted = false
    @AppStorage("ackmail.referenceDesignV1") private var referenceDesignV1 = false
    @AppStorage("ackmail.sidebarExpanded.filo") private var mailSidebarExpanded = true
    @AppStorage("ackmail.chatCollapseMailList") private var chatCollapseMailList = false
    @AppStorage("ackmail.listColumnWidth") private var listColumnWidth: Double = 320
    @State private var query = ""
    @State private var tab: ListTab = .all
    @State private var showOnboarding = false
    @State private var dragStartListWidth: Double?
    @AppStorage("ackmail.contactPhotosDefaultV1") private var contactPhotosDefaultV1 = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(model: model, query: $query, expanded: $mailSidebarExpanded)
                .frame(width: mailSidebarExpanded ? 236 : 62)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: mailSidebarExpanded)
                .overlay(alignment: .trailing) { Rectangle().fill(Theme.hairline.opacity(0.65)).frame(width: 1) }
            Group {
            if model.detail == .settings {
                // Settings takes the middle and right areas: sections in the list column, the pane beside them.
                SettingsView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity, maxHeight: .infinity)
            } else if model.detail == .subscriptions {
                SubscriptionsView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity, maxHeight: .infinity)
            } else if model.detail == .calendar {
                MailCalendarView(model: model)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity, maxHeight: .infinity)
            } else if model.detail == .empty {
                ListColumn(model: model, query: $query, tab: $tab, wide: true)
                    .frame(minWidth: 560, idealWidth: 900, maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let hideMailList = model.detail == .chat && chatCollapseMailList
                HStack(spacing: 0) {
                    if !hideMailList {
                        ListColumn(model: model, query: $query, tab: $tab, wide: false)
                            .frame(width: max(288, min(420, listColumnWidth)))
                            .frame(maxHeight: .infinity)
                        Rectangle()
                            .fill(Theme.hairline.opacity(0.75))
                            .frame(width: 1)
                            .overlay {
                                Color.clear
                                    .frame(width: 9)
                                    .contentShape(Rectangle())
                                    .onHover { inside in
                                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                                    }
                                    .gesture(
                                        DragGesture(minimumDistance: 1)
                                            .onChanged { value in
                                                if dragStartListWidth == nil { dragStartListWidth = listColumnWidth }
                                                let base = dragStartListWidth ?? listColumnWidth
                                                listColumnWidth = max(288, min(420, base + value.translation.width))
                                            }
                                            .onEnded { _ in dragStartListWidth = nil }
                                    )
                            }
                    }
                    DetailColumn(model: model, isSearching: !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, mailListCollapsed: $chatCollapseMailList)
                        .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
                        .layoutPriority(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: hideMailList)
            }
            }
            .padding(.vertical, 0).padding(.trailing, 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(appearanceTheme == AppearanceTheme.glass.rawValue ? AnyShapeStyle(.regularMaterial) : AnyShapeStyle(Theme.canvas))
        .overlay(alignment: .bottomTrailing) {
            if model.pendingSendID != nil || model.archiveUndoStatus != nil || model.actionNotice != nil || !model.workingMessageIDs.isEmpty {
                actionToast
                    .padding(.trailing, 26)
                    .padding(.bottom, 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let warning = model.storageWarning {
                Text(warning).font(.caption).foregroundStyle(Theme.warning)
                    .padding(8).frame(maxWidth: .infinity).background(Theme.sidebar)
            }
            if model.accounts.contains(where: { $0.insecureTLS }) {
                Button { model.detail = .settings } label: {
                    Label("Certificate validation is disabled for an account. Review Settings → Accounts.", systemImage: "lock.slash")
                        .font(.caption).foregroundStyle(Theme.warning).padding(8)
                        .frame(maxWidth: .infinity)
                }.buttonStyle(.plain).background(Theme.sidebar)
            }
        }
        .id(appearanceTheme)
        .environment(\.locale, AppLanguage.locale(for: appLanguage))
        .environment(\.layoutDirection, (appLanguage == "ar" || (appLanguage == "system" && Locale.current.language.languageCode?.identifier == "ar")) ? .rightToLeft : .leftToRight)
        .preferredColorScheme(Theme.scheme(appearanceTheme))
        .sheet(isPresented: $showOnboarding) {
            OnboardingView(model: model, isPresented: $showOnboarding)
                .frame(width: 820, height: 640)
        }
        .sheet(isPresented: $model.commandPaletteOpen) {
            CommandPalette(model: model)
        }
        .onAppear {
            if !contactPhotosDefaultV1 {
                contactPhotosDefaultV1 = true
                // Contacts permission is requested only after an explicit user choice.
            }
            if !referenceDesignV1 { appearanceTheme = "light"; referenceDesignV1 = true }
            if !onboardingCompleted {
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
                        if account.insecureTLS {
                            Image(systemName: "lock.slash").foregroundStyle(Theme.warning)
                                .accessibilityLabel("Certificate validation disabled")
                        }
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
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(SidebarRowStyle(selected: false))
        .help(expanded ? "Collapse sidebar" : "Expand sidebar")
        .accessibilityLabel(expanded ? "Collapse sidebar" : "Expand sidebar")
    }

    private func railIcon(_ symbol: String, selected: Bool) -> some View {
        Image(systemName: symbol).font(.system(size: 14, weight: .medium))
            .foregroundStyle(selected ? Color.primary : Theme.secondary)
            .frame(width: 34, height: 34)
            .background(selected ? Theme.canvas : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(selected ? Theme.stroke : Color.clear))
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
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @ObservedObject var model: AppModel
    @Binding var query: String
    @Binding var expanded: Bool
    @FocusState private var searchFocused: Bool
    @State private var navigationQuery = ""
    @State private var composeHover = false
    @State private var showMoreFolders = false
    @State private var expandedAccountID: UUID?
    @State private var viewsSectionExpanded = true
    @State private var labelsSectionExpanded = true
    @State private var accountsSectionExpanded = true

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
            // Top brand header (clears macOS traffic lights)
            HStack(spacing: 9) {
                BrandLogo(size: 24)
                Text("AckMail")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.primary)
                Spacer(minLength: 4)
                sidebarToggle
            }
            .padding(.horizontal, 14)
            .padding(.top, 34)
            .padding(.bottom, 12)

            composeButton

            Divider()
                .opacity(0.45)
                .padding(.horizontal, 14)
                .padding(.bottom, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    inboxRow
                    ackAIRow
                    navRow("Sent", "paperplane", selected: browsingMailbox && model.activeSmartLabel == nil && model.folder == .sent, count: 0) {
                        query = ""
                        model.show(.sent)
                    }
                    navRow("Snoozed", "clock", selected: model.detail == .snoozed, count: model.snoozed.count) {
                        model.activeSmartLabel = nil
                        model.detail = .snoozed
                    }
                    navRow("Drafts", "square.and.pencil", selected: browsingMailbox && model.activeSmartLabel == nil && model.folder == .drafts, count: model.folderCount(.drafts, in: scope)) {
                        query = ""
                        model.show(.drafts)
                    }
                    navRow("Archive", "archivebox", selected: browsingMailbox && model.activeSmartLabel == nil && model.folder == .archive, count: 0) {
                        query = ""
                        model.show(.archive)
                    }

                    collapsibleSection("Views", expanded: $viewsSectionExpanded)
                    if viewsSectionExpanded {
                        navRow("To-do", "checklist", selected: model.detail == .followUpReminders, count: toDoCount) {
                            model.activeSmartLabel = nil
                            model.detail = .followUpReminders
                        }
                        navRow("Scheduled", "calendar.badge.clock", selected: model.detail == .scheduled, count: model.scheduled.count) {
                            model.activeSmartLabel = nil
                            model.detail = .scheduled
                        }
                        navRow("Subscriptions", "envelope.badge", selected: model.detail == .subscriptions, count: model.subscriptionCount) {
                            model.activeSmartLabel = nil
                            model.detail = .subscriptions
                        }
                        navRow("Spam", "exclamationmark.circle", selected: browsingMailbox && model.activeSmartLabel == nil && model.folder == .junk, count: 0) {
                            query = ""
                            model.show(.junk)
                        }
                        navRow("Trash", "trash", selected: browsingMailbox && model.activeSmartLabel == nil && model.folder == .trash, count: 0) {
                            query = ""
                            model.show(.trash)
                        }
                    }

                    collapsibleSection("Labels", expanded: $labelsSectionExpanded)
                    if labelsSectionExpanded {
                        ForEach(SmartLabel.allCases) { label in
                            smartLabelRow(
                                label.title,
                                color: Theme.color(label.colorHex),
                                selected: browsingMailbox && model.activeSmartLabel == label,
                                count: model.smartLabelCount(label, in: scope)
                            ) {
                                query = ""
                                model.showSmartLabel(label)
                            }
                        }
                    }

                    collapsibleSection("Accounts", expanded: $accountsSectionExpanded)
                    if accountsSectionExpanded {
                        if !model.accounts.isEmpty {
                            ForEach(model.accounts) { account in
                                accountRow(account)
                                if expandedAccountID == account.id {
                                    accountFolderTree(account)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                }
                            }
                        } else {
                            demoAccountRow("Gmail", .gmail, 2)
                            demoAccountRow("Outlook", .outlook, 6)
                            demoAccountRow("iCloud", .icloud, 0)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.hidden)

            // Pinned bottom segmented switcher (Email | Calendar) + profile/account bar
            VStack(spacing: 10) {
                modeSwitcher
                brand
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
    }

    private var modeSwitcher: some View {
        let isCalendar = model.detail == .calendar
        return HStack(spacing: 3) {
            modeSegment("Email", active: !isCalendar) {
                if model.detail == .calendar {
                    model.activeSmartLabel = nil
                    model.show(.inbox)
                }
            }
            modeSegment("Calendar", active: isCalendar) {
                model.activeSmartLabel = nil
                model.detail = .calendar
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
    }

    private func modeSegment(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
                .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? Color.primary : Theme.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .background {
                    if active {
                        RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                            .fill(Theme.canvas)
                            .shadow(color: Color.black.opacity(0.07), radius: 3, y: 1)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 8.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.16), value: active)
    }

    private func collapsibleSection(_ title: String, expanded: Binding<Bool>) -> some View {
        VStack(spacing: 0) {
            Divider()
                .opacity(0.45)
                .padding(.horizontal, 4)
                .padding(.top, 10)
                .padding(.bottom, 6)
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expanded.wrappedValue.toggle() }
            } label: {
                HStack {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary.opacity(0.85))
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.secondary.opacity(0.75))
                        .rotationEffect(.degrees(expanded.wrappedValue ? 0 : -90))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private func accountFolderTree(_ account: Account) -> some View {
        let unread = model.unseen[account.id] ?? 0
        return VStack(alignment: .leading, spacing: 1) {
            Button {
                query = ""
                model.filter = account.id
                model.show(.inbox)
            } label: {
                HStack(spacing: 8) {
                    MailAvatar(name: account.email, email: account.email, size: 17)
                    Text(account.email)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 2)
                    if unread > 0 {
                        Text(unread.formatted())
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.secondary.opacity(0.85))
                            .monospacedDigit()
                    }
                }
                .padding(.leading, 22)
                .padding(.trailing, 10)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            nestedFolderRow("All Mail", "tray.full", selected: browsingMailbox && model.filter == account.id && model.folder == .inbox && model.activeSmartLabel == nil) {
                query = ""; model.filter = account.id; model.show(.inbox)
            }
            nestedFolderRow("Starred", "star", selected: model.detail == .important && model.filter == account.id) {
                query = ""; model.filter = account.id; model.showPriority(.important)
            }
            nestedFolderRow("Snoozed", "clock", selected: model.detail == .snoozed && model.filter == account.id, count: model.snoozed.values.filter { $0.message.accountID == account.id }.count) {
                model.filter = account.id; model.activeSmartLabel = nil; model.detail = .snoozed
            }
            nestedFolderRow("Scheduled", "paperplane.circle", selected: model.detail == .scheduled && model.filter == account.id, count: model.scheduled.filter { $0.accountID == account.id }.count) {
                model.filter = account.id; model.activeSmartLabel = nil; model.detail = .scheduled
            }
            nestedFolderRow("Draft", "doc.text", selected: browsingMailbox && model.filter == account.id && model.folder == .drafts) {
                query = ""; model.filter = account.id; model.show(.drafts)
            }
            nestedFolderRow("Sent", "paperplane", selected: browsingMailbox && model.filter == account.id && model.folder == .sent) {
                query = ""; model.filter = account.id; model.show(.sent)
            }
            nestedFolderRow("Archive", "archivebox", selected: browsingMailbox && model.filter == account.id && model.folder == .archive) {
                query = ""; model.filter = account.id; model.show(.archive)
            }
            nestedFolderRow("Spam", "exclamationmark.circle", selected: browsingMailbox && model.filter == account.id && model.folder == .junk) {
                query = ""; model.filter = account.id; model.show(.junk)
            }
            nestedFolderRow("Trash", "trash", selected: browsingMailbox && model.filter == account.id && model.folder == .trash) {
                query = ""; model.filter = account.id; model.show(.trash)
            }

            Menu {
                Button("Calendar", systemImage: "calendar") { model.activeSmartLabel = nil; model.detail = .calendar }
                Button("Subscriptions", systemImage: "envelope.badge") { model.activeSmartLabel = nil; model.detail = .subscriptions }
                Button("Waiting for Reply", systemImage: "clock.arrow.circlepath") { model.filter = account.id; model.openWaitingReplies() }
            } label: {
                Text("More")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(Theme.secondary)
                    .padding(.leading, 22)
                    .padding(.vertical, 5)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
        }
        .padding(.bottom, 4)
    }

    private func nestedFolderRow(_ title: String, _ symbol: String, selected: Bool, count: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(selected ? Theme.accent : Color.primary.opacity(0.72))
                    .frame(width: 16)
                Text(LocalizedStringKey(title))
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.accent : Color.primary.opacity(0.88))
                    .lineLimit(1)
                Spacer(minLength: 2)
                if count > 0 {
                    Text(count.formatted())
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary.opacity(0.85))
                        .monospacedDigit()
                }
            }
            .padding(.leading, 22)
            .padding(.trailing, 10)
            .padding(.vertical, 5.5)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(selected ? Theme.selected : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var inboxRow: some View {
        let selected = browsingMailbox && model.activeSmartLabel == nil && model.folder == .inbox
        let unread = model.unread(in: scope)
        return rowChrome(selected: selected, action: {
            query = ""
            model.show(.inbox)
        }) {
            Image(systemName: selected ? "tray.fill" : "tray")
                .font(.system(size: 14.5, weight: .regular))
                .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.68))
                .frame(width: 20)
            Text(LocalizedStringKey("Inbox"))
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.88))
                .lineLimit(1)
            Spacer(minLength: 4)
            if unread > 0 {
                sidebarBadge(unread.formatted(), selected: selected)
            }
        }
        .help("Inbox")
    }

    private func smartLabelRow(_ title: String, color: Color, selected: Bool = false, count: Int, action: @escaping () -> Void) -> some View {
        rowChrome(selected: selected, action: action) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .frame(width: 20)
            Text(LocalizedStringKey(title))
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.88))
                .lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 {
                sidebarBadge(count.formatted(), selected: selected)
            }
        }
        .help(Text(LocalizedStringKey(title)))
    }

    private var composeButton: some View {
        let topBlue = Color(red: 0.22, green: 0.40, blue: 1.00)
        let bottomBlue = Color(red: 0.14, green: 0.30, blue: 0.92)
        return Button { model.composeNew() } label: {
            HStack(spacing: 8) {
                CarvedPencilIcon(size: 15)
                Text("Compose")
                    .font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(
                LinearGradient(
                    colors: [topBlue.opacity(composeHover ? 0.94 : 1), bottomBlue.opacity(composeHover ? 0.94 : 1)],
                    startPoint: .top,
                    endPoint: .bottom
                ),
                in: Capsule()
            )
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
            .shadow(color: bottomBlue.opacity(composeHover ? 0.36 : 0.24), radius: composeHover ? 10 : 6, y: 3)
        }
        .buttonStyle(.plain)
        .onHover { composeHover = $0 }
        .animation(.easeOut(duration: 0.14), value: composeHover)
        .keyboardShortcut("n", modifiers: .command)
        .disabled(model.accounts.isEmpty)
        .opacity(model.accounts.isEmpty ? 0.5 : 1)
        .help("Compose a new message (⌘N)")
        .accessibilityLabel("Compose")
        .padding(.horizontal, 14)
        .padding(.bottom, 12)
    }

    private func demoAccountRow(_ title: String, _ preset: Preset, _ count: Int) -> some View {
        rowChrome(selected: false, action: { model.detail = .addAccount }) {
            ProviderMark(preset: preset, size: 19)
            Text(title).font(.system(size: 13, weight: .regular))
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            Spacer(minLength: 2)
            if count > 0 {
                Text(count.formatted()).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.secondary).monospacedDigit()
            }
        }
    }

    private var toDoCount: Int {
        model.followUpReminders.filter { $0.state == .ready && (scope == nil || $0.message.accountID == scope) }.count
    }

    private var ackAIRow: some View {
        let selected = model.detail == .chat
        return rowChrome(selected: selected, action: {
            model.activeSmartLabel = nil
            model.detail = .chat
        }) {
            AckMascot(size: 19, mood: mascotMood)
                .frame(width: 20, height: 20)
            Text("AckAI")
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.88))
                .lineLimit(1)
            Spacer(minLength: 4)
            if model.chat.busy {
                ProgressView().controlSize(.mini)
            }
        }
        .help("Ask AckAI about your mail")
    }

    private var bottomNav: some View {
        HStack(spacing: 2) {
            compactIcon("Calendar", "calendar", selected: model.detail == .calendar) { model.detail = .calendar }
            compactIcon("Settings", "gearshape", selected: model.detail == .settings) { model.detail = .settings }
            Spacer(minLength: 0)
            syncStatusIndicator
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 7)
    }

    @ViewBuilder
    private var syncStatusIndicator: some View {
        if model.connectionNeedsAttention {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.warning)
                .help(syncStatusText).accessibilityLabel(syncStatusText)
        } else if model.loading || !model.backfilling.isEmpty {
            ProgressView().controlSize(.mini).help(syncStatusText).accessibilityLabel(syncStatusText)
        } else {
            Circle().fill(model.hasVerifiedConnections ? Color.green.opacity(0.75) : Theme.secondary)
                .frame(width: 7, height: 7).help(syncStatusText).accessibilityLabel(syncStatusText)
        }
    }

    private func compactIcon(_ title: String, _ symbol: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(selected ? Theme.accent : Theme.secondary)
                .frame(width: 27, height: 26)
                .background(selected ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey(title)))
        .accessibilityLabel(Text(LocalizedStringKey(title)))
    }

    private var collapsedSidebar: some View {
        VStack(spacing: 6) {
            sidebarToggle
                .padding(.top, 11)

            Button { model.composeNew() } label: {
                CarvedPencilIcon(size: 15)
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(
                        LinearGradient(
                            colors: [Color(red: 0.22, green: 0.40, blue: 1.00), Color(red: 0.14, green: 0.30, blue: 0.92)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        in: Circle()
                    )
                    .shadow(color: Color(red: 0.14, green: 0.30, blue: 0.92).opacity(composeHover ? 0.35 : 0.22), radius: composeHover ? 8 : 4, y: 2)
            }
            .buttonStyle(.plain)
            .onHover { composeHover = $0 }
            .animation(.easeOut(duration: 0.14), value: composeHover)
            .disabled(model.accounts.isEmpty)
            .opacity(model.accounts.isEmpty ? 0.5 : 1)
            .help("Compose a new message (⌘N)")
            .accessibilityLabel("Compose")
            .keyboardShortcut("n", modifiers: .command)
            .padding(.top, 2)

            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 3)

            ScrollView(.vertical) {
                VStack(spacing: 4) {
                    compactRow("AckAI", "sparkles", selected: model.detail == .chat) {
                        model.activeSmartLabel = nil
                        model.detail = .chat
                    }
                    compactRow("Inbox", (browsingMailbox && model.activeSmartLabel == nil && model.folder == .inbox) ? "tray.fill" : "tray",
                               selected: browsingMailbox && model.activeSmartLabel == nil && model.folder == .inbox,
                               count: model.unread(in: scope)) {
                        query = ""
                        model.show(.inbox)
                    }
                    compactRow("To-do", "checklist", selected: model.detail == .followUpReminders, count: toDoCount) {
                        model.activeSmartLabel = nil
                        model.detail = .followUpReminders
                    }
                    compactRow("Calendar", "calendar", selected: model.detail == .calendar) {
                        model.activeSmartLabel = nil
                        model.detail = .calendar
                    }

                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 3)
                    compactRow("Scheduled", "clock", selected: model.detail == .scheduled, count: model.scheduled.count) {
                        model.activeSmartLabel = nil
                        model.detail = .scheduled
                    }
                    compactRow("Snoozed", "moon.zzz", selected: model.detail == .snoozed, count: model.snoozed.count) {
                        model.activeSmartLabel = nil
                        model.detail = .snoozed
                    }
                    compactRow("Subscriptions", "envelope.badge", selected: model.detail == .subscriptions, count: model.subscriptionCount) {
                        model.activeSmartLabel = nil
                        model.detail = .subscriptions
                    }

                    if !model.accounts.isEmpty {
                        Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 3)
                        ForEach(model.accounts) { a in
                            let selected = scope == a.id
                            let unread = model.unread(in: a.id)
                            Button { selectAccount(a.id) } label: {
                                ProviderMark(preset: providerPreset(for: a), size: 20)
                                    .frame(width: 38, height: 36)
                                    .frame(maxWidth: .infinity)
                                    .background(selected ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .overlay(alignment: .topTrailing) {
                                        if unread > 0 {
                                            Circle().fill(Theme.accent).frame(width: 6, height: 6).padding(4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .help(unread > 0 ? "\(a.email) · \(unread.formatted()) unread" : a.email)
                            .accessibilityLabel(a.email)
                        }
                    }

                    Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 10).padding(.vertical, 3)
                    ForEach(SmartLabel.allCases) { label in
                        let selected = browsingMailbox && model.activeSmartLabel == label
                        let count = model.smartLabelCount(label, in: scope)
                        Button {
                            query = ""
                            model.showSmartLabel(label)
                        } label: {
                            SmartTagIcon(color: Theme.color(label.colorHex), size: 14)
                                .frame(width: 38, height: 36)
                                .frame(maxWidth: .infinity)
                                .background(selected ? Theme.selected : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(count > 0 ? "\(label.title) · \(count.formatted())" : label.title)
                        .accessibilityLabel(label.title)
                    }
                }
            }
            .scrollIndicators(.hidden)

            Spacer(minLength: 0)

            brand
                .padding(.top, 2)
            compactRow("Settings", "gearshape", selected: model.detail == .settings) {
                model.activeSmartLabel = nil
                model.detail = .settings
            }
            syncStatusIndicator
                .padding(.bottom, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 7)
        .background(Theme.sidebar)
    }

    private var sidebarToggle: some View {
        ReaderHoverIconButton(
            title: expanded ? "Collapse sidebar" : "Expand sidebar",
            symbol: expanded ? "sidebar.left" : "sidebar.right"
        ) {
            withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
        }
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
        .help(Text(count > 0 ? "\(AppLanguage.text(title)) · \(count.formatted())" : AppLanguage.text(title)))
        .accessibilityLabel(count > 0 ? "\(title), \(count.formatted())" : title)
    }

    private var syncStatusText: String {
        model.connectionSummary + (model.updated.map { " · " + AppLanguage.format("Updated %@", $0.formatted(.relative(presentation: .named).locale(AppLanguage.locale(for: appLanguage)))) } ?? "")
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
    @State private var brandHovered = false
    @State private var settingsHovered = false

    private var brand: some View {
        let activeAccount = selectedAccount
        return HStack(spacing: 4) {
            Button {
                showAccountSwitcher.toggle()
            } label: {
                if expanded {
                    HStack(spacing: 9) {
                        ZStack(alignment: .bottomTrailing) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color(red: 0.87, green: 0.86, blue: 0.98), Color(red: 0.82, green: 0.90, blue: 0.99)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                Text(userInitials)
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(Color(red: 0.25, green: 0.30, blue: 0.56))
                            }
                            .frame(width: 32, height: 32)
                            .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1))
                            .shadow(color: Color.black.opacity(0.05), radius: 2, y: 1)

                            if let activeAccount {
                                ProviderMark(preset: providerPreset(for: activeAccount), size: 11)
                                    .frame(width: 15, height: 15)
                                    .background(Theme.canvas, in: Circle())
                                    .overlay(Circle().strokeBorder(Theme.hairline.opacity(0.75), lineWidth: 0.75))
                                    .shadow(color: Color.black.opacity(0.10), radius: 2, y: 0.5)
                                    .offset(x: 2, y: 2)
                            }
                        }

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(activeAccount == nil ? "All accounts" : userName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Color.primary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Text(activeAccount?.email ?? "\(model.accounts.count) connected")
                                .font(.system(size: 11, weight: .regular))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        Spacer(minLength: 2)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Theme.secondary.opacity(0.8))
                            .padding(.trailing, 2)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                } else {
                    ZStack(alignment: .bottomTrailing) {
                        ZStack {
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.87, green: 0.86, blue: 0.98), Color(red: 0.82, green: 0.90, blue: 0.99)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            Text(userInitials)
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color(red: 0.25, green: 0.30, blue: 0.56))
                        }
                        .frame(width: 32, height: 32)
                        if let activeAccount {
                            ProviderMark(preset: providerPreset(for: activeAccount), size: 10.5)
                                .frame(width: 14, height: 14)
                                .background(Theme.canvas, in: Circle())
                                .overlay(Circle().strokeBorder(Theme.hairline.opacity(0.75), lineWidth: 0.75))
                                .offset(x: 2, y: 2)
                        }
                    }
                }
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showAccountSwitcher, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("ACCOUNTS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.secondary.opacity(0.8))
                        .padding(.horizontal, 10)
                        .padding(.top, 4)
                        .padding(.bottom, 2)
                    Button {
                        showAccountSwitcher = false
                        model.filter = nil
                        if !browsingMailbox {
                            model.show(.inbox)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            HStack(spacing: -5) {
                                ForEach(Array(model.accounts.prefix(3))) { acc in
                                    ProviderMark(preset: providerPreset(for: acc), size: 13)
                                        .frame(width: 18, height: 18)
                                        .background(Theme.canvas, in: Circle())
                                        .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 0.75))
                                }
                            }
                            .frame(minWidth: 22, alignment: .leading)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("All accounts")
                                    .font(.system(size: 12.5, weight: model.filter == nil ? .semibold : .medium))
                                    .foregroundStyle(Color.primary)
                                Text("\(model.accounts.count) connected")
                                    .font(.system(size: 10))
                                    .foregroundStyle(Theme.secondary)
                            }
                            Spacer()
                            if model.filter == nil {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 13))
                                    .foregroundStyle(Theme.accent)
                            }
                        }
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(model.filter == nil ? Theme.accent.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    ForEach(model.accounts) { account in
                        let isSelected = model.filter == account.id
                        let unread = model.unseen[account.id] ?? 0
                        Button {
                            showAccountSwitcher = false
                            model.filter = account.id
                            model.show(.inbox)
                        } label: {
                            HStack(spacing: 10) {
                                ProviderMark(preset: providerPreset(for: account), size: 20)
                                    .frame(width: 24, height: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(accountDisplayName(for: account))
                                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                        .foregroundStyle(Color.primary)
                                        .lineLimit(1)
                                    Text(account.email)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Theme.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer(minLength: 6)
                                if unread > 0 {
                                    Text(unread.formatted())
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(Theme.accent)
                                        .monospacedDigit()
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Theme.accent.opacity(0.11), in: Capsule())
                                }
                                if isSelected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundStyle(Theme.accent)
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(isSelected ? Theme.accent.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            .contentShape(Rectangle())
                        }
                    }
                    Divider().padding(.vertical, 4)
                    Button {
                        showAccountSwitcher = false
                        model.activeSmartLabel = nil
                        model.detail = .settings
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                            .font(.system(size: 12.5))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                    Button {
                        showAccountSwitcher = false
                        model.activeSmartLabel = nil
                        model.detail = .addAccount
                    } label: {
                        Label("Add another account", systemImage: "plus.circle")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.accent)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .padding(10)
                .frame(width: 268)
            }
            .help(scopeTitle)
            .accessibilityLabel(scopeTitle)
        }
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(expanded && brandHovered ? Color.primary.opacity(0.05) : Color.clear)
        )
        .onHover { brandHovered = $0 }
        .animation(.easeOut(duration: 0.14), value: brandHovered)
    }

    private func accountDisplayName(for account: Account) -> String {
        let prefix = account.email.split(separator: "@").first.map(String.init) ?? account.preset.title
        let cleaned = prefix.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: CharacterSet.decimalDigits.union(.whitespaces))
        return (cleaned.isEmpty ? prefix : cleaned).capitalized
    }

    private var userName: String {
        if let account = selectedAccount ?? model.accounts.first {
            let prefix = account.email.split(separator: "@").first.map(String.init) ?? "AckMail"
            let cleaned = prefix.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: CharacterSet.decimalDigits.union(.whitespaces))
            return (cleaned.isEmpty ? prefix : cleaned).capitalized
        }
        return "AckMail"
    }

    private var userSubtitle: String {
        if let account = selectedAccount {
            return account.email
        }
        return model.accounts.isEmpty ? "AckMail Plus" : allAccountsSubtitle
    }

    private var userInitials: String {
        let name = userName
        let parts = name.split(separator: " ").filter { !$0.isEmpty }
        if parts.count >= 2, let f = parts.first?.first, let l = parts.last?.first {
            return "\(f)\(l)".uppercased()
        }
        return String(name.prefix(2)).uppercased()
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
        return count == 1 ? "1 account" : "\(count) accounts"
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
        navigationQuery.isEmpty || title.localizedCaseInsensitiveContains(navigationQuery) || AppLanguage.text(title).localizedCaseInsensitiveContains(navigationQuery)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(LocalizedStringKey(text.uppercased()))
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.secondary.opacity(0.70))
            .tracking(0.9)
            .padding(.horizontal, 11)
            .padding(.top, 20)
            .padding(.bottom, 5)
    }

    private func sidebarBadge(_ text: String, selected: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(Color.primary.opacity(selected ? 0.78 : 0.65))
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(selected ? Color.primary.opacity(0.045) : Color.primary.opacity(0.065))
            )
            .overlay {
                if selected {
                    Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                }
            }
    }

    private func navRow(_ title: String, _ symbol: String, selected: Bool, count: Int, extraSuffix: String = "", action: @escaping () -> Void) -> some View {
        rowChrome(selected: selected, action: action) {
            Group {
                if title == "AckAI" {
                    AckMascot(size: 19, mood: mascotMood)
                        .frame(width: 20, height: 20)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 14.5, weight: .regular))
                        .foregroundStyle(selected ? Color.primary : Color.primary.opacity(0.68))
                        .frame(width: 20)
                }
            }
            Text(LocalizedStringKey(title))
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.88))
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            if count > 0 || !extraSuffix.isEmpty {
                let badgeText = count > 0 ? "\(count.formatted())\(extraSuffix.isEmpty ? "" : " " + extraSuffix)" : extraSuffix
                sidebarBadge(badgeText, selected: selected)
            }
        }.help(Text(LocalizedStringKey(title)))
    }

    private func selectAccount(_ accountID: UUID?) {
        query = ""
        withAnimation(.easeInOut(duration: 0.18)) {
            if let accountID {
                expandedAccountID = (expandedAccountID == accountID && model.filter == accountID) ? nil : accountID
            } else {
                expandedAccountID = nil
            }
        }
        model.filter = accountID
        model.show(.inbox)
    }

    private func accountRow(_ a: Account) -> some View {
        let selected = scope == a.id
        return rowChrome(selected: selected, action: { selectAccount(a.id) }) {
            ProviderMark(preset: providerPreset(for: a), size: 18)
                .frame(width: 20)
            Text(accountLabel(a))
                .font(.system(size: 13.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(Color.primary.opacity(selected ? 1 : 0.88))
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            let unread = model.unseen[a.id] ?? 0
            if unread > 0 {
                sidebarBadge(unread.formatted(), selected: selected)
            }
        }
        .help(a.email)
    }

    /// Shows the provider name, or the clean local-part username when two accounts share a provider
    /// so sidebar labels stay readable instead of middle-truncating to "kuma...ail.com".
    private func accountLabel(_ a: Account) -> String {
        let title = providerPreset(for: a).title
        let sameProvider = model.accounts.filter { providerPreset(for: $0).title == title }.count
        if sameProvider > 1 {
            return a.email.split(separator: "@").first.map(String.init) ?? a.email
        }
        return AppLanguage.text(title)
    }

    private func rowChrome<C: View>(selected: Bool, action: @escaping () -> Void, @ViewBuilder _ content: () -> C) -> some View {
        Button(action: action) {
            HStack(spacing: 10) { content() }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .contentShape(Capsule())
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
                Text(model.errors.values.first ?? model.backfillStatus.values.first.map { "Loading \($0)" } ?? (!model.backfillErrors.isEmpty ? "Retrying automatically · check account settings" : nil) ?? model.updated.map { AppLanguage.format("Updated %@", $0.formatted(.relative(presentation: .named).locale(AppLanguage.locale(for: appLanguage)))) } ?? "Not synced yet")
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

/// Classic carved wooden pencil icon with whittled collar, faceted barrel groove, and nib tip.
private struct CarvedPencilIcon: View {
    let size: CGFloat
    var body: some View {
        Canvas { ctx, s in
            let w = s.width
            let h = s.height
            let strokeStyle = StrokeStyle(lineWidth: max(1.25, w * 0.085), lineCap: .round, lineJoin: .round)

            // Outer carved pencil silhouette (angled 45° top-right to bottom-left)
            var outline = Path()
            outline.move(to: CGPoint(x: w * 0.14, y: h * 0.86)) // sharp nib tip
            outline.addLine(to: CGPoint(x: w * 0.23, y: h * 0.56)) // upper whittled shoulder
            outline.addLine(to: CGPoint(x: w * 0.69, y: h * 0.10)) // top-right upper corner
            outline.addQuadCurve(
                to: CGPoint(x: w * 0.90, y: h * 0.31),
                control: CGPoint(x: w * 0.87, y: h * 0.13)
            ) // carved rounded pommel/end
            outline.addLine(to: CGPoint(x: w * 0.44, y: h * 0.77)) // lower whittled shoulder
            outline.closeSubpath()
            ctx.stroke(outline, with: .foreground, style: strokeStyle)

            // Whittled zigzag collar where wood meets painted barrel
            var collar = Path()
            collar.move(to: CGPoint(x: w * 0.23, y: h * 0.56))
            collar.addLine(to: CGPoint(x: w * 0.32, y: h * 0.62))
            collar.addLine(to: CGPoint(x: w * 0.35, y: h * 0.68))
            collar.addLine(to: CGPoint(x: w * 0.44, y: h * 0.77))
            ctx.stroke(collar, with: .foreground, style: StrokeStyle(lineWidth: max(1.0, w * 0.07), lineCap: .round, lineJoin: .round))

            // Carved ferrule ring near the top
            var ring = Path()
            ring.move(to: CGPoint(x: w * 0.60, y: h * 0.19))
            ring.addLine(to: CGPoint(x: w * 0.81, y: h * 0.40))
            ctx.stroke(ring, with: .foreground, style: StrokeStyle(lineWidth: max(1.0, w * 0.07), lineCap: .round))

            // Central carved facet ridge along the shaft
            var facet = Path()
            facet.move(to: CGPoint(x: w * 0.34, y: h * 0.66))
            facet.addLine(to: CGPoint(x: w * 0.70, y: h * 0.30))
            ctx.stroke(facet, with: .foreground, style: StrokeStyle(lineWidth: max(0.9, w * 0.06), lineCap: .round))

            // Solid graphite tip
            var tip = Path()
            tip.move(to: CGPoint(x: w * 0.14, y: h * 0.86))
            tip.addLine(to: CGPoint(x: w * 0.18, y: h * 0.73))
            tip.addLine(to: CGPoint(x: w * 0.27, y: h * 0.82))
            tip.closeSubpath()
            ctx.fill(tip, with: .foreground)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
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
                Capsule()
                    .fill(selected ? Theme.canvas : ((hovered || configuration.isPressed) ? Color.primary.opacity(0.05) : .clear))
                    .shadow(color: selected ? Color.black.opacity(0.055) : .clear, radius: 5, y: 1.5)
            }
            .overlay {
                if selected {
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.05), lineWidth: 0.75)
                }
            }
            .animation(.easeOut(duration: 0.12), value: hovered)
            .animation(.easeOut(duration: 0.16), value: selected)
            .onHover { hovered = $0 }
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
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.secondary).frame(width: 24, height: 24).contentShape(Rectangle()) }
                        .buttonStyle(.plain).help("Clear search").accessibilityLabel("Clear search").help("Clear search")
                }
                Menu {
                    categoryItem("All categories", .all)
                    categoryItem("Primary", .primary)
                    categoryItem("Updates", .updates)
                    categoryItem("Promotions", .promotions)
                    categoryItem("Unread", .unread)
                } label: {
                    HStack(spacing: 6) {
                        Text(LocalizedStringKey(tab == .all ? "All categories" : tabTitle(tab)))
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
            }.buttonStyle(.plain).disabled(model.loading).help("Sync mail").accessibilityLabel("Sync mail")
        }
        .padding(.horizontal, 17)
        .background(Theme.canvas)
    }

    private func categoryItem(_ title: String, _ value: ListTab) -> some View {
        Button {
            tab = value
        } label: {
            if tab == value { Label(LocalizedStringKey(title), systemImage: "checkmark") } else { Text(LocalizedStringKey(title)) }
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
    var wide: Bool = false
    @State private var selecting = false
    @State private var selectedIDs: Set<String> = []
    @State private var visibleRowLimit = 60
    @State private var selectedLabel: String?
    @State private var smartLabelUnreadOnly = false
    private enum FlatListRow: Identifiable {
        case header(title: String, isFirst: Bool)
        case message(MailMessage, SmartLabel?)

        var id: String {
            switch self {
            case .header(let title, _): return "hdr:\(title)"
            case .message(let m, _): return m.id
            }
        }
    }

    @State private var cachedItems: [MailMessage] = []
    @State private var cachedRows: [FlatListRow] = []
    @State private var cachedLastVisibleID: String?
    @State private var cachedDataKey = ""
    @State private var cachedVisibleCount = 0
    private var searchActive: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var searchPending: Bool { searchActive && (model.searching || model.searchStatus.isEmpty) }

    private func computeItems() -> [MailMessage] {
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if searching {
            return model.searchResults.filter { message in
                guard !model.isMoveHidden(message) else { return false }
                if let selectedLabel, !model.labels(for: message).contains(selectedLabel) { return false }
                return true
            }
        }
        if let smartLabel = model.activeSmartLabel {
            let source = model.smartLabelMessages(smartLabel)
            if selectedLabel == nil && !smartLabelUnreadOnly { return source }
            return source.filter { message in
                if let selectedLabel, !model.labels(for: message).contains(selectedLabel) { return false }
                return smartLabelUnreadOnly ? !message.isRead : true
            }
        }
        // Fast path: use background-precomputed Inbox category buckets (zero 47k-item scan on MainActor!)
        if model.folder == .inbox,
           model.detail != .important, model.detail != .otherMail, model.detail != .waitingReplies,
           selectedLabel == nil {
            switch tab {
            case .primary: return model.inboxMessages(for: .primary)
            case .updates: return model.inboxMessages(for: .updates)
            case .promotions: return model.inboxMessages(for: .promotions)
            case .all: return model.visible
            case .unread: return model.visible.filter { !$0.isRead }
            }
        }
        let source: [MailMessage]
        switch model.detail {
        case .important: source = model.importantMessages
        case .otherMail: source = model.otherMessages
        case .waitingReplies: source = model.waitingReplies
        default: source = model.visible
        }
        return source.filter { message in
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

    private func refreshCachedList() {
        let interval = PerfTelemetry.shared.beginInterval("ListRegroup")
        defer { PerfTelemetry.shared.endInterval("ListRegroup", interval) }
        let dataKey = listDataKey
        if dataKey == cachedDataKey, visibleRowLimit > cachedVisibleCount, cachedVisibleCount < cachedItems.count {
            let end = min(visibleRowLimit, cachedItems.count)
            let additions = Self.buildFlatRows(Array(cachedItems[cachedVisibleCount..<end]), model: model, wide: wide)
            let existingHeaders = Set(cachedRows.compactMap { row -> String? in
                if case .header(let title, _) = row { return title }; return nil
            })
            let lastHeader = cachedRows.reversed().compactMap { row -> String? in
                if case .header(let title, _) = row { return title }; return nil
            }.first
            let newHeaders = additions.compactMap { row -> String? in
                if case .header(let title, _) = row { return title }; return nil
            }
            if !newHeaders.enumerated().contains(where: { index, title in
                existingHeaders.contains(title) && !(index == 0 && title == lastHeader)
            }) {
                var rows = cachedRows
                for row in additions {
                    if case .header(let title, _) = row {
                        if title != lastHeader { rows.append(.header(title: title, isFirst: false)) }
                    } else { rows.append(row) }
                }
                cachedRows = rows
                cachedVisibleCount = end
                cachedLastVisibleID = cachedItems[end - 1].id
                return
            }
        }
        let all = computeItems()
        let visible = Array(all.prefix(visibleRowLimit))
        cachedItems = all
        cachedRows = Self.buildFlatRows(visible, model: model, wide: wide)
        cachedLastVisibleID = visible.last?.id
        cachedVisibleCount = visible.count
        cachedDataKey = dataKey
    }

    private static func buildFlatRows(_ visible: [MailMessage], model: AppModel, wide: Bool) -> [FlatListRow] {
        let groups = dayGroups(visible)
        var flat: [FlatListRow] = []
        flat.reserveCapacity(visible.count + groups.count)
        for (index, group) in groups.enumerated() {
            flat.append(.header(title: group.title, isFirst: index == 0))
            for message in group.messages {
                let tag = wide ? model.firstSmartLabel(for: message) : nil
                flat.append(.message(message, tag))
            }
        }
        return flat
    }

    static func benchmarkFlatRows(_ all: [MailMessage], limit: Int, model: AppModel) -> Int {
        buildFlatRows(Array(all.prefix(limit)), model: model, wide: true).count
    }

    private var listScopeKey: String {
        let category: String
        if let smartLabel = model.activeSmartLabel {
            category = "smart:\(smartLabel.rawValue):\(smartLabelUnreadOnly ? "unread" : "all")"
        } else {
            switch model.detail {
            case .important: category = "important"
            case .otherMail: category = "other"
            case .waitingReplies: category = "waiting"
            default: category = "mailbox"
            }
        }
        return "\(category)|\(model.folder.rawValue)|\(model.filter?.uuidString ?? "all")|\(query)|\(tab.rawValue)|\(selectedLabel ?? "")"
    }

    private var listDataKey: String {
        "\(listScopeKey)|\(model.listDataRevision)|\(model.messages.count)|\(model.searchResults.count)|\(model.pendingMoveIDs.count)|\(model.snoozed.count)"
    }
    private var listRefreshKey: String { "\(listDataKey)|\(visibleRowLimit)" }

    var body: some View {
        let allItems = cachedItems
        let flatRows = cachedRows
        let allSelected = selecting && !allItems.isEmpty && allItems.allSatisfy { selectedIDs.contains($0.id) }
        VStack(alignment: .leading, spacing: 0) {
            if wide {
                HStack(spacing: 10) {
                    searchBar
                        .frame(maxWidth: 340)
                    Menu {
                        Picker("Tab", selection: $tab) {
                            Text("Important").tag(ListTab.primary)
                            Text("Updates").tag(ListTab.updates)
                            Text("Promotions").tag(ListTab.promotions)
                            Text("All Mail").tag(ListTab.all)
                            Text("Unread").tag(ListTab.unread)
                        }
                        Divider()
                        Button(selecting ? "Done Selecting" : "Select Messages") {
                            selecting.toggle()
                            if !selecting { selectedIDs.removeAll() }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.75))
                            .frame(width: 34, height: 34)
                            .background(Theme.canvas, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                            .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Filter mail")
                    .accessibilityLabel("Filter mail")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 22)
                .padding(.top, 14)
                .padding(.bottom, 12)

                Text(wideHeading)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 8)
            } else {
                searchBar
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
                    .padding(.bottom, 12)
                tabs
            }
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
                HStack(spacing: 7) {
                    if model.searching {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    Text(model.searchStatus)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                    if let detail = model.searchErrorDetail {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.warning)
                            .help(detail)
                    }
                    Spacer(minLength: 4)
                    Button("Clear") { query = "" }
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.top, 8)
                .padding(.bottom, 4)
            }
            if !banners.isEmpty {
                SyncIssueChip(model: model, issues: banners)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
            }
            if let actionError = model.actionError {
                Text(actionError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.warning)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
            }
            if allItems.isEmpty {
                ZStack { emptyState }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(flatRows) { row in
                            switch row {
                            case .header(let title, let isFirst):
                                Text(title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(Theme.secondary.opacity(0.85))
                                    .padding(.horizontal, 12)
                                    .padding(.top, isFirst ? 10 : 18)
                                    .padding(.bottom, 6)
                            case .message(let message, let smartLabel):
                                HStack(spacing: 2) {
                                    if selecting {
                                        Button {
                                            if selectedIDs.contains(message.id) { selectedIDs.remove(message.id) }
                                            else { selectedIDs.insert(message.id) }
                                        } label: {
                                            Image(systemName: selectedIDs.contains(message.id) ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(selectedIDs.contains(message.id) ? Theme.accent : Theme.secondary)
                                        }.buttonStyle(.plain).padding(.leading, 5).help("Select message").accessibilityLabel(selectedIDs.contains(message.id) ? "Deselect message" : "Select message")
                                    }
                                    if wide {
                                        WideMailRow(model: model, m: message, smartLabel: smartLabel, selected: model.detail == .message(message.id))
                                            .equatable()
                                            .onAppear {
                                                if message.id == cachedLastVisibleID, visibleRowLimit < allItems.count {
                                                    visibleRowLimit = min(allItems.count, visibleRowLimit + 80)
                                                }
                                            }
                                    } else {
                                        MailRow(model: model, m: message, selected: model.detail == .message(message.id))
                                            .equatable()
                                            .onAppear {
                                                if message.id == cachedLastVisibleID, visibleRowLimit < allItems.count {
                                                    visibleRowLimit = min(allItems.count, visibleRowLimit + 80)
                                                }
                                            }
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
                    .padding(.horizontal, wide ? 16 : 8)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.automatic)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.canvas)
        .onAppear { refreshCachedList() }
        .onChange(of: listScopeKey) { _, _ in
            visibleRowLimit = 60
            selectedIDs.removeAll()
        }
        .onChange(of: listRefreshKey) { _, _ in
            refreshCachedList()
        }
        .onChange(of: model.mailOrganization.labels) { _, labels in
            if let selectedLabel, !labels.contains(selectedLabel) { self.selectedLabel = nil }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: model.loading ? "arrow.triangle.2.circlepath" : "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.75))
                    .frame(width: 34, height: 34)
                    .background(Theme.canvas, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.hairline, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.03), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .disabled(model.loading)
            .help("Refresh mail")
            .accessibilityLabel("Refresh mail")

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                TextField("Search mail", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Clear search")
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Theme.surface, in: Capsule())
        }
    }

    private static func dayGroups(_ items: [MailMessage]) -> [(title: String, messages: [MailMessage])] {
        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        let startOfYesterday = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday.addingTimeInterval(-86_400)
        let todayTS = startOfToday.timeIntervalSinceReferenceDate
        let yesterdayTS = startOfYesterday.timeIntervalSinceReferenceDate
        let currentYear = calendar.component(.year, from: now)
        let todayLabel = AppLanguage.text("Today")
        let yesterdayLabel = AppLanguage.text("Yesterday")
        let olderLabel = AppLanguage.text("Older")

        var order: [String] = []
        var bucketIndex: [String: Int] = [:]
        var groups: [(title: String, messages: [MailMessage])] = []
        var dayTitleCache: [TimeInterval: String] = [:]
        // Fast path for date-sorted lists: consecutive messages usually fall in the same day window.
        var cachedDayStart: TimeInterval = .greatestFiniteMagnitude
        var cachedDayEnd: TimeInterval = -.greatestFiniteMagnitude
        var cachedDayTitle = ""

        for message in items {
            let key: String
            if let date = message.date {
                let ts = date.timeIntervalSinceReferenceDate
                if ts >= todayTS {
                    key = todayLabel
                } else if ts >= yesterdayTS {
                    key = yesterdayLabel
                } else if ts >= cachedDayStart && ts < cachedDayEnd {
                    key = cachedDayTitle
                } else {
                    let dayStartDate = calendar.startOfDay(for: date)
                    let dayStart = dayStartDate.timeIntervalSinceReferenceDate
                    let dayEnd = (calendar.date(byAdding: .day, value: 1, to: dayStartDate) ?? dayStartDate.addingTimeInterval(86_400)).timeIntervalSinceReferenceDate
                    let title: String
                    if let existing = dayTitleCache[dayStart] {
                        title = existing
                    } else {
                        if calendar.component(.year, from: dayStartDate) == currentYear {
                            title = dayStartDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
                        } else {
                            title = dayStartDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day().year())
                        }
                        dayTitleCache[dayStart] = title
                    }
                    cachedDayStart = dayStart
                    cachedDayEnd = dayEnd
                    cachedDayTitle = title
                    key = title
                }
            } else {
                key = olderLabel
            }
            if let idx = bucketIndex[key] {
                groups[idx].messages.append(message)
            } else {
                bucketIndex[key] = groups.count
                order.append(key)
                groups.append((key, [message]))
            }
        }
        return groups
    }

    private var wideHeading: String {
        if let smart = model.activeSmartLabel { return smart.title }
        if let filter = model.filter, let acc = model.account(filter) {
            return acc.preset.title
        }
        return model.folder.title
    }

    private var listTitle: String {
        switch model.detail {
        case .important: return "Important"
        case .otherMail: return "Other"
        case .waitingReplies: return "Waiting for Reply"
        default: return model.folder.title
        }
    }

    @ViewBuilder private var tabs: some View {
        if !searchActive, let smartLabel = model.activeSmartLabel {
            let labelColor = Theme.color(smartLabel.colorHex)
            let total = model.smartLabelCount(smartLabel, in: model.filter)
            let unread = model.smartLabelUnreadCount(smartLabel, in: model.filter)
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    HStack(spacing: 6) {
                        SmartTagIcon(color: labelColor, size: 13)
                        Text(LocalizedStringKey(smartLabel.title))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                    }
                    .padding(.bottom, 7)

                    smartFilterPill("All (\(total))", selected: !smartLabelUnreadOnly, accent: labelColor) {
                        smartLabelUnreadOnly = false
                    }
                    smartFilterPill("Unread (\(unread))", selected: smartLabelUnreadOnly, accent: labelColor) {
                        smartLabelUnreadOnly = true
                    }
                    Spacer(minLength: 0)
                    listMenu
                        .opacity(0.45)
                        .padding(.bottom, 5)
                }
                .padding(.horizontal, 14)
                Rectangle().fill(Theme.hairline.opacity(0.8)).frame(height: 1)
            }
        } else {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    tabButton("All", .all)
                    tabButton("Primary", .primary)
                    tabButton("Updates", .updates)
                    tabButton("Promotions", .promotions)
                    Spacer(minLength: 4)
                    listMenu
                        .opacity(0.45)
                }
                .padding(.horizontal, 14)
                Rectangle().fill(Theme.hairline.opacity(0.8)).frame(height: 1)
            }
        }
    }

    private func smartFilterPill(_ title: String, selected: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Text(title)
                    .font(.system(size: 12, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.primary : Theme.secondary)
                    .lineLimit(1)
                Rectangle()
                    .fill(selected ? accent : Color.clear)
                    .frame(height: 2)
                    .cornerRadius(1)
            }
            .animation(.easeOut(duration: 0.14), value: selected)
        }
        .buttonStyle(.plain)
    }

    private var listMenu: some View {
        Menu {
            Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.refresh() } }
            Button(selecting ? "Done selecting" : "Select messages", systemImage: "checkmark.circle") {
                selecting.toggle(); selectedIDs.removeAll()
            }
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
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.secondary)
                .frame(width: 22, height: 24)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Message list actions").accessibilityLabel("Message list actions")
    }

    private func selectTab(_ value: ListTab) {
        if model.folder == .archive && !searchActive { model.show(.inbox) }
        tab = value
    }

    private func bulk(_ action: AppModel.BulkAction) {
        let targets = cachedItems.filter { selectedIDs.contains($0.id) }
        Task { await model.performBulk(targets, action: action); selectedIDs.removeAll() }
    }

    private func tabButton(_ title: String, _ t: ListTab) -> some View {
        let selected = tab == t
        return Button { selectTab(t) } label: {
            VStack(spacing: 7) {
                Text(LocalizedStringKey(title))
                    .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(selected ? Color.primary : Theme.secondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Rectangle()
                    .fill(selected ? Theme.accent : Color.clear)
                    .frame(height: 2)
                    .cornerRadius(1)
            }
            .animation(.easeOut(duration: 0.14), value: selected)
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityLabel(Text(LocalizedStringKey(title)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var banners: [String] {
        model.accounts.filter { model.filter == nil || model.filter == $0.id }
            .compactMap { a in model.errors[a.id].map { "\(a.email): \($0)" } }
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
            VStack(spacing: 12) {
                ProgressView().controlSize(.regular)
                Text("Syncing your mailbox").font(.system(size: 13, weight: .semibold))
                let progress = model.accounts
                    .filter { model.filter == nil || model.filter == $0.id }
                    .compactMap { model.syncProgress[$0.id] }
                    .first ?? "Checking for messages…"
                Text(progress)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .padding(20)
        } else if !model.networkOnline {
            ContentUnavailableView {
                Label("You’re offline", systemImage: "wifi.slash")
            } description: {
                Text("Cached mail stays readable while offline. Reconnect to sync new messages.")
            }
        } else if !banners.isEmpty {
            ContentUnavailableView {
                Label("Couldn’t load this folder", systemImage: "exclamationmark.triangle")
            } description: {
                Text(banners[0])
            } actions: {
                Button("Retry Sync") {
                    Task { await model.refresh(accountID: model.filter) }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let smartLabel = model.activeSmartLabel {
            ContentUnavailableView {
                Label(smartLabelUnreadOnly ? "No unread \(smartLabel.title)" : "No \(smartLabel.title) mail", systemImage: "tag")
            } description: {
                Text(smartLabel.subtitle)
            }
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

struct MailRow: View, Equatable {
    let model: AppModel
    let m: MailMessage
    let selected: Bool
    @State private var hovering = false

    static func == (lhs: MailRow, rhs: MailRow) -> Bool {
        lhs.selected == rhs.selected
            && lhs.m.id == rhs.m.id
            && lhs.m.isRead == rhs.m.isRead
            && lhs.m.subject == rhs.m.subject
            && lhs.m.sender == rhs.m.sender
            && lhs.m.date == rhs.m.date
            && lhs.m.preview == rhs.m.preview
    }

    private var account: Account? { model.account(m.accountID) }

    var body: some View {
        let snippet = m.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (m.preview.isEmpty ? "(No subject)" : m.preview)
            : m.subject
        Button { model.open(m) } label: {
            HStack(alignment: .top, spacing: 11) {
                MailAvatar(name: m.sender, email: m.fromAddr, size: 32)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        if !m.isRead {
                            Circle().fill(Theme.accent).frame(width: 5.5, height: 5.5).accessibilityLabel("Unread")
                        }
                        Text(m.sender.isEmpty ? m.fromAddr : m.sender)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(shortDate(m.date))
                            .font(.system(size: 11, weight: .regular).monospacedDigit())
                            .foregroundStyle(Theme.secondary.opacity(0.9))
                            .lineLimit(1)
                            .fixedSize()
                    }
                    Text(snippet)
                        .font(.system(size: 12, weight: m.isRead ? .regular : .medium))
                        .foregroundStyle(Color.primary.opacity(m.isRead ? 0.68 : 0.86))
                        .lineLimit(2)
                        .lineSpacing(1.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? Theme.selected : (hovering ? Theme.selected.opacity(0.45) : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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

private struct WideMailRow: View, Equatable {
    let model: AppModel
    let m: MailMessage
    let smartLabel: SmartLabel?
    let selected: Bool
    @State private var hovering = false

    static func == (lhs: WideMailRow, rhs: WideMailRow) -> Bool {
        lhs.selected == rhs.selected
            && lhs.smartLabel == rhs.smartLabel
            && lhs.m.id == rhs.m.id
            && lhs.m.isRead == rhs.m.isRead
            && lhs.m.subject == rhs.m.subject
            && lhs.m.sender == rhs.m.sender
            && lhs.m.date == rhs.m.date
            && lhs.m.providerFlagged == rhs.m.providerFlagged
    }

    var body: some View {
        let snippet = m.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (m.preview.isEmpty ? "(No subject)" : m.preview)
            : m.subject
        let isStarred = m.providerFlagged == true
        Button { model.open(m) } label: {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    MailAvatar(name: m.sender, email: m.fromAddr, size: 30)

                    Text(m.sender.isEmpty ? m.fromAddr : m.sender)
                        .font(.system(size: 13, weight: m.isRead ? .regular : .semibold))
                        .foregroundStyle(m.isRead ? Theme.secondary : Color.primary)
                        .lineLimit(1)
                        .frame(width: 165, alignment: .leading)

                    Text(snippet)
                        .font(.system(size: 13, weight: m.isRead ? .regular : .semibold))
                        .foregroundStyle(m.isRead ? Theme.secondary : Color.primary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if let smartLabel {
                        let tint = Theme.color(smartLabel.colorHex)
                        Text(smartLabel.title)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(tint)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(tint.opacity(0.11), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .fixedSize()
                    }

                    if isStarred {
                        Image(systemName: "star.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(Color(red: 0.96, green: 0.76, blue: 0.16))
                    }

                    Text(shortDate(m.date))
                        .font(.system(size: 11.5, weight: .regular).monospacedDigit())
                        .foregroundStyle(Theme.secondary.opacity(0.9))
                        .lineLimit(1)
                        .frame(minWidth: 58, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(selected ? Theme.selected : (hovering ? Theme.selected.opacity(0.55) : Color.clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

                if !selected && !hovering {
                    Rectangle()
                        .fill(Theme.hairline.opacity(0.55))
                        .frame(height: 1)
                        .padding(.leading, 54)
                        .padding(.trailing, 12)
                }
            }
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
    let model: AppModel
    let message: MailMessage
    var body: some View {
        Menu("Importance") {
            Text(model.importanceReason(for: message) ?? "No strong importance signal. You can mark it yourself.")
            Button("Mark as Important") { model.setImportance(true, for: message) }
            Button("Not Important") { model.setImportance(false, for: message) }
            Button("Use Automatic Importance") { model.setImportance(nil, for: message) }
        }
        Menu("Category") {
            Text(model.categoryReason(for: message))
            Button("Automatic") { model.setCategory(nil, for: message) }
            ForEach(MailCategory.allCases, id: \.self) { category in
                Button { model.setCategory(category, for: message) } label: {
                    if model.category(for: message) == category { Label(category.title, systemImage: "checkmark") }
                    else { Text(LocalizedStringKey(category.title)) }
                }
            }
        }
        Menu("Smart Labels") {
            let matched = model.smartLabels(for: message)
            ForEach(SmartLabel.allCases) { label in
                Button {
                    model.toggleLabel(label.title, for: message)
                } label: {
                    if matched.contains(label) {
                        Label(label.title, systemImage: "checkmark")
                    } else {
                        Text(label.title)
                    }
                }
            }
            if let first = matched.first, let reason = model.smartLabelReason(for: message, label: first) {
                Divider()
                Text(reason)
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

@MainActor
private final class AvatarPreferences: ObservableObject {
    static let shared = AvatarPreferences()
    @Published private(set) var useContactPhotos: Bool
    @Published private(set) var useGravatarPhotos: Bool
    @Published private(set) var useBrandLogos: Bool
    private var observer: NSObjectProtocol?

    private init() {
        let d = UserDefaults.standard
        useContactPhotos = d.object(forKey: "useContactPhotos") as? Bool ?? true
        useGravatarPhotos = d.object(forKey: "useGravatarPhotos") as? Bool ?? true
        useBrandLogos = d.object(forKey: "useBrandLogos") as? Bool ?? true
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncFromDefaults() }
        }
    }

    private func syncFromDefaults() {
        let d = UserDefaults.standard
        let nextContact = d.object(forKey: "useContactPhotos") as? Bool ?? true
        let nextGravatar = d.object(forKey: "useGravatarPhotos") as? Bool ?? true
        let nextBrand = d.object(forKey: "useBrandLogos") as? Bool ?? true
        if nextContact != useContactPhotos { useContactPhotos = nextContact }
        if nextGravatar != useGravatarPhotos { useGravatarPhotos = nextGravatar }
        if nextBrand != useBrandLogos { useBrandLogos = nextBrand }
    }
}

/// Identifies the latest avatar lookup so old asynchronous results cannot
/// override changed privacy settings or start additional remote lookups.
struct AvatarLoadRevision {
    private var value: UInt = 0
    mutating func begin() -> UInt { value &+= 1; return value }
    func isCurrent(_ revision: UInt) -> Bool { revision == value }
}

struct MailAvatar: View {
    let name: String
    var email: String? = nil
    var size: CGFloat = 32
    @ObservedObject private var prefs = AvatarPreferences.shared
    @State private var contactImage: NSImage?
    @State private var isLogo = false
    @State private var loadRevision = AvatarLoadRevision()
    private var useContactPhotos: Bool { prefs.useContactPhotos }
    private var useGravatarPhotos: Bool { prefs.useGravatarPhotos }
    private var useBrandLogos: Bool { prefs.useBrandLogos }

    private var initials: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if let email, !email.isEmpty {
                return String(email.prefix(2)).uppercased()
            }
            return "?"
        }
        let parts = trimmed.split(separator: " ").filter { !$0.isEmpty }
        if parts.count >= 2, let f = parts.first?.first, let l = parts.last?.first {
            return "\(f)\(l)".uppercased()
        }
        return String(trimmed.prefix(2)).uppercased()
    }

    private static let palettes: [(Color, Color)] = [
        (Color(red: 0.89, green: 0.87, blue: 0.97), Color(red: 0.34, green: 0.30, blue: 0.58)), // soft lavender (MT in reference)
        (Color(red: 0.86, green: 0.93, blue: 0.99), Color(red: 0.16, green: 0.42, blue: 0.72)), // sky blue
        (Color(red: 0.87, green: 0.95, blue: 0.89), Color(red: 0.18, green: 0.49, blue: 0.30)), // mint green
        (Color(red: 0.99, green: 0.92, blue: 0.85), Color(red: 0.65, green: 0.38, blue: 0.14)), // warm peach
        (Color(red: 0.98, green: 0.88, blue: 0.92), Color(red: 0.64, green: 0.24, blue: 0.42)), // soft rose
        (Color(red: 0.87, green: 0.95, blue: 0.95), Color(red: 0.14, green: 0.48, blue: 0.48))  // soft teal
    ]

    private var avatarPalette: (bg: Color, fg: Color) {
        let key = (email.flatMap { $0.isEmpty ? nil : $0 } ?? name).lowercased()
        let hash = key.unicodeScalars.reduce(0) { ($0 &* 31) &+ Int($1.value) }
        let idx = Int(UInt(bitPattern: hash) % UInt(Self.palettes.count))
        let pair = Self.palettes[idx]
        return (pair.0, pair.1)
    }

    var body: some View {
        ZStack {
            if let contactImage, isLogo {
                Color.white
                Image(nsImage: contactImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(size * 0.14)
            } else if useContactPhotos, let contactImage {
                Image(nsImage: contactImage).resizable().scaledToFill()
            } else {
                Text(initials)
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(avatarPalette.fg)
                    .frame(width: size, height: size)
                    .background(avatarPalette.bg)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.black.opacity(isLogo ? 0.06 : 0), lineWidth: 0.5))
        .onAppear(perform: loadContactImage)
        .onChange(of: email) { _, _ in contactImage = nil; isLogo = false; loadContactImage() }
        .onChange(of: useBrandLogos) { _, _ in contactImage = nil; isLogo = false; loadContactImage() }
        .onChange(of: useContactPhotos) { _, _ in contactImage = nil; loadContactImage() }
        .onChange(of: useGravatarPhotos) { _, _ in contactImage = nil; loadContactImage() }
        .onReceive(NotificationCenter.default.publisher(for: .ackmailContactsAccessChanged)) { _ in
            ContactPhotoStore.refreshAuthorizationCache()
            contactImage = nil
            loadContactImage()
        }
    }

    private func loadContactImage() {
        let revision = loadRevision.begin()
        guard let email, !email.isEmpty else {
            if contactImage != nil { contactImage = nil }
            return
        }
        let domain = BrandLogoStore.registrableDomain(fromEmail: email)
        let brandCapable = useBrandLogos && domain.map { !BrandLogoStore.isFreeMail($0) } == true
        // Fast synchronous paths (no queue hops while scrolling).
        if useContactPhotos, let cached = ContactPhotoStore.shared.cachedImage(for: email, allowGravatar: !brandCapable && useGravatarPhotos) {
            isLogo = false
            if contactImage !== cached { contactImage = cached }
            return
        }
        if brandCapable, let domain, let logo = BrandLogoStore.shared.cachedImage(forDomain: domain) {
            isLogo = true
            if contactImage !== logo { contactImage = logo }
            return
        }
        let wantsContact = useContactPhotos && ContactPhotoStore.isAuthorized
        let current = email
        // Chain: Contacts → brand logo (company senders) → Gravatar.
        func gravatarStep() {
            guard self.loadRevision.isCurrent(revision), self.email == current, self.useGravatarPhotos else { return }
            ContactPhotoStore.shared.gravatarImage(for: current) { img in
                guard self.loadRevision.isCurrent(revision), self.email == current, self.useGravatarPhotos else { return }
                if let img { self.isLogo = false; self.contactImage = img }
            }
        }
        func logoStep() {
            guard self.loadRevision.isCurrent(revision), self.email == current else { return }
            guard brandCapable, self.useBrandLogos, let domain else { gravatarStep(); return }
            BrandLogoStore.shared.image(forDomain: domain) { img in
                guard self.loadRevision.isCurrent(revision), self.email == current, self.useBrandLogos else { return }
                if let img { self.isLogo = true; self.contactImage = img } else { gravatarStep() }
            }
        }
        if wantsContact {
            ContactPhotoStore.shared.image(for: current, allowGravatar: false) { img in
                guard self.loadRevision.isCurrent(revision), self.email == current, self.useContactPhotos else { return }
                if let img { self.isLogo = false; self.contactImage = img } else { logoStep() }
            }
        } else {
            logoStep()
        }
    }
}

// MARK: - Detail pane: reader, compose, add account, settings

struct DetailColumn: View {
    @ObservedObject var model: AppModel
    var isSearching = false
    @Binding var mailListCollapsed: Bool

    var body: some View {
        Group {
            switch model.detail {
            case .empty:
                emptyDetail
            case .message(let id):
                if let m = model.message(id) { ReaderPane(model: model, m: m) } else { emptyDetail }
            case .compose:
                ComposeView(model: model)
            case .addAccount:
                AddAccountView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
                ChatView(chat: model.chat, model: model, mailListCollapsed: $mailListCollapsed)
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

private struct ReaderHoverIconButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(hovered ? Color.primary : Color.primary.opacity(0.68))
                .frame(width: 28, height: 28)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(hovered ? Theme.selected : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if reduceMotion { hovered = inside }
            else { withAnimation(.easeOut(duration: 0.12)) { hovered = inside } }
        }
        .help(Text(LocalizedStringKey(title)))
        .accessibilityLabel(Text(LocalizedStringKey(title)))
    }
}

private struct ReaderHoverMenuLabel: View {
    let symbol: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 13.5, weight: .medium))
            .foregroundStyle(hovered ? Color.primary : Color.primary.opacity(0.68))
            .frame(width: 28, height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovered ? Theme.selected : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onHover { inside in
                if reduceMotion { hovered = inside }
                else { withAnimation(.easeOut(duration: 0.12)) { hovered = inside } }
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
    @State private var aiReplyPrompt = ""
    @AppStorage("ackmail.aiReplyTone") private var replyTone = AIWriteTone.friendly.rawValue
    @AppStorage("ackmail.aiReplyLanguage") private var replyLanguage = "English"
    @State private var copiedMeetLink = false
    @State private var completedTaskIDs: Set<String> = []
    @State private var cachedMeetURL: URL?
    @State private var cachedCalendarEvent: MailCalendarEvent?
    @State private var readerCalendarAdded = false
    @State private var readerCalendarRSVP: CalendarReplyStatus?
    @State private var readerCalendarBusy = false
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
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 8)
            ZStack {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .padding(.horizontal, 26)
                        .padding(.top, 2)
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
                                                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(message.id == m.id ? Theme.accent.opacity(0.4) : Theme.stroke))
                                    }.buttonStyle(.plain).disabled(message.id == m.id)
                                }
                            }.padding(.horizontal, 26).padding(.bottom, 10)
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                    if let aiNote {
                        summaryCard(aiNote)
                            .padding(.horizontal, 26)
                            .padding(.bottom, 12)
                    }
                    if !relatedTasks.isEmpty {
                        tasksCard(relatedTasks)
                            .padding(.horizontal, 26)
                            .padding(.bottom, 12)
                    }
                    if cachedCalendarEvent != nil || cachedMeetURL != nil {
                        meetingInviteCard(event: cachedCalendarEvent, url: cachedMeetURL)
                            .padding(.horizontal, 26)
                            .padding(.bottom, 12)
                    }
                    messagePane
                }

                if replyBoxVisible {
                    GeometryReader { geometry in
                        let width = min(460, max(320, geometry.size.width - 36))
                        let height = min(500, max(320, geometry.size.height - 32))
                        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
                        ZStack(alignment: .bottomTrailing) {
                            Color.black.opacity(0.001)
                                .contentShape(Rectangle())
                                .onTapGesture { closeReplyBox() }
                            replyBar
                                .frame(width: width, height: height)
                                .background(shape.fill(Theme.canvas))
                                .clipShape(shape)
                                .overlay(shape.strokeBorder(Theme.stroke, lineWidth: 1))
                                .shadow(color: .black.opacity(0.14), radius: 22, y: 8)
                                .padding(.trailing, 18)
                                .padding(.bottom, 16)
                        }
                        .frame(width: geometry.size.width, height: geometry.size.height)
                    }
                    .zIndex(10)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: replyBoxVisible)
        .onExitCommand {
            if replyBoxVisible { closeReplyBox() }
        }
        .onChange(of: m.id) { _, _ in
            reply = ""
            replyAttachments = []
            richReply.savedText = nil
            replyError = nil
            replyBoxVisible = false
            aiNote = nil
            aiBusy = false
            showTranslation = false
            translationText = ""
            translationHTML = nil
            cachedMeetURL = nil
            cachedCalendarEvent = nil
            readerCalendarAdded = false
            readerCalendarRSVP = nil
            readerCalendarBusy = false
            completedTaskIDs = []
            aiReplyPrompt = ""
        }
        .task(id: "\(m.id)|\(model.body?.text?.utf8.count ?? 0)|\(model.body?.html?.utf8.count ?? 0)|\(model.body?.calendars.count ?? 0)|\(model.body?.attachments.count ?? 0)") {
            guard let parsed = model.body else {
                cachedMeetURL = nil
                cachedCalendarEvent = nil
                return
            }
            let text = parsed.text ?? ""
            let html = parsed.html ?? ""
            let currentMessage = m
            let extracted = (try? await AppModel.background(qos: .utility) { () -> (URL?, MailCalendarEvent?) in
                let calEvent = MailCalendarIndex.events(inParsed: parsed, message: currentMessage).first
                let url = (!text.isEmpty || !html.isEmpty) ? Self.extractMeetURL(text: text, html: html) : nil
                return (url, calEvent)
            }) ?? (nil, nil)
            if !Task.isCancelled {
                cachedMeetURL = extracted.0
                cachedCalendarEvent = extracted.1
            }
        }
    }

    private var readerToolbar: some View {
        HStack(spacing: 6) {
            readerIcon("Back", "chevron.left.2") { model.detail = .empty }

            HStack(spacing: 2) {
                Button { toggleReplyBox() } label: {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(replyBoxVisible ? Theme.accent : Color.primary.opacity(0.68))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .help(replyBoxVisible ? "Close reply" : "Reply")
                .accessibilityLabel(replyBoxVisible ? "Close reply" : "Reply")
                readerIcon("Forward", "arrowshape.turn.up.right") { model.compose(forward: m) }
            }
            .padding(.horizontal, 4)
            .background(Theme.surface, in: Capsule())

            Menu {
                let matchedSmart = model.smartLabels(for: m)
                ForEach(SmartLabel.allCases) { label in
                    Button {
                        model.toggleLabel(label.title, for: m)
                    } label: {
                        if matchedSmart.contains(label) { Label(label.title, systemImage: "checkmark") } else { Text(label.title) }
                    }
                }
                if !model.mailOrganization.labels.isEmpty {
                    Divider()
                    ForEach(model.mailOrganization.labels, id: \.self) { label in
                        Button { model.toggleLabel(label, for: m) } label: {
                            if model.labels(for: m).contains(label) { Label(label, systemImage: "checkmark") } else { Text(label) }
                        }
                    }
                }
            } label: {
                SmartTagIcon(color: Theme.accent, size: 13.5)
                    .frame(width: 28, height: 28)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Labels")

            Button {
                model.setImportance(!model.isImportant(m), for: m)
            } label: {
                Image(systemName: model.isImportant(m) ? "star.fill" : "star")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(model.isImportant(m) ? Color.orange : Color.primary.opacity(0.68))
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .help(model.isImportant(m) ? "Starred" : "Star")

            readerIcon("Archive", "archivebox") { model.move(m, to: .archive) }

            Menu {
                Button("For 1 hour") { model.snooze(m, until: Date().addingTimeInterval(3600)) }
                Button("Until tomorrow") { model.snooze(m, until: Date().addingTimeInterval(86400)) }
                Button("Until next week") { model.snooze(m, until: Date().addingTimeInterval(7 * 86400)) }
            } label: {
                ReaderHoverMenuLabel(symbol: "clock")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Snooze").accessibilityLabel("Snooze")

            readerIcon("Move to Trash", "trash") { model.move(m, to: .trash) }

            Menu {
                Button(m.isRead ? "Mark as unread" : "Mark as read", systemImage: "envelope") { model.toggleRead(m) }
                Menu("Move to folder") {
                    ForEach(FolderRole.allCases.filter { $0 != .inbox }, id: \.self) { role in
                        Button(role.title) { model.move(m, to: role) }
                    }
                }
                Button("Report Spam", systemImage: "exclamationmark.circle") { model.move(m, to: .junk) }
                Divider()
                MailOrganizationActions(model: model, message: m)
                Divider()
                Button("Summarize with AckAI", systemImage: "sparkles") { summarize() }
                Button("Draft a reply with AckAI", systemImage: "wand.and.stars") { aiReply() }
                if #available(macOS 15.0, *) {
                    Button(showTranslation ? "Show original" : "Translate email", systemImage: "translate") { translateMessage() }
                        .disabled(!hasBodyText || aiBusy)
                }
            } label: {
                ReaderHoverMenuLabel(symbol: "ellipsis")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More message actions").accessibilityLabel("More message actions")

            Spacer(minLength: 4)

            Menu {
                Button("Summarize this email", systemImage: "sparkles") { summarize() }
                Button("Draft reply with AI", systemImage: "wand.and.stars") { aiReply() }
                Divider()
                Button("Open AckAI Assistant", systemImage: "bubble.left.and.sparkles") { model.detail = .chat }
            } label: {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 34, height: 34)
                    .background(Theme.canvas, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.accent.opacity(0.18), lineWidth: 1))
                    .shadow(color: Theme.accent.opacity(0.24), radius: 8, y: 1)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("AckAI")
            .accessibilityLabel("AckAI actions")
        }
    }

    private func readerIcon(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        ReaderHoverIconButton(title: title, symbol: symbol, action: action)
    }

    private var messagePane: some View {
        ZStack(alignment: .bottomLeading) {
            bodyArea
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            HStack(spacing: 10) {
                Button {
                    toggleReplyBox()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrowshape.turn.up.left")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(replyBoxVisible ? Theme.accent : Color.primary.opacity(0.75))
                        Text("Reply")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(replyBoxVisible ? Theme.accent : Color.primary)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 8)
                    .background(Theme.canvas, in: Capsule())
                    .overlay(Capsule().stroke(replyBoxVisible ? Theme.accent.opacity(0.45) : Theme.stroke, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.04), radius: 5, y: 2)
                }
                .buttonStyle(.plain)

                Button {
                    model.compose(forward: m)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrowshape.turn.up.right")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Color.primary.opacity(0.75))
                        Text("Forward")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Color.primary)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 8)
                    .background(Theme.canvas, in: Capsule())
                    .overlay(Capsule().stroke(Theme.stroke, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.04), radius: 5, y: 2)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                    } label: { ReaderHoverMenuLabel(symbol: "ellipsis") }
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
        guard let scheme = safeURL.scheme?.lowercased(), (scheme == "https" || scheme == "http"),
              let host = safeURL.host, !host.isEmpty,
              safeURL.user == nil, safeURL.password == nil else { return }
        let alert = NSAlert()
        alert.messageText = "Open this sign-in link?"
        alert.informativeText = "Sign-in links can grant access to your account. Only continue if you trust the sender.\n\nDestination: \(host)"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open Link")
        alert.addButton(withTitle: "Cancel")
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn { NSWorkspace.shared.open(safeURL) }
        }
    }

    private func prepareBodyText() async throws -> String {
        guard let body = model.body else { throw MailError("The message is still loading.") }
        let plain = body.text
        let html = body.html
        let text = try await AppModel.background {
            if let plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let beginning = plain.prefix(1000).lowercased()
                if beginning.contains("<html") || beginning.contains("<!doctype html") { return MIME.stripTags(plain) }
                return plain
            }
            return MIME.stripTags(html ?? "")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw MailError("This message has no text to process.")
        }
        return text
    }

    private func summarize() {
        guard hasBodyText else { aiNote = AppLanguage.text("The message is still loading."); return }
        aiBusy = true; aiNote = AppLanguage.text("Summarizing…")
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
        aiBusy = true; aiNote = AppLanguage.text("Preparing message for translation…")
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

    private var currentReplyBodyWithoutSignature: String {
        let trimmedReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let sig = replySignature.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sig.isEmpty else { return trimmedReply }
        if trimmedReply == sig { return "" }
        if trimmedReply.hasSuffix(sig) {
            return String(trimmedReply.dropLast(sig.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return trimmedReply
    }

    private func aiReply(instruction: String = "", reviseExisting: Bool = false) {
        revealReplyBox()
        guard hasBodyText else { replyError = AppLanguage.text("The message is still loading."); return }
        guard Assistant.canRun(model.aiEngine) else {
            replyError = model.aiEngine?.isAPI == true
                ? "Add an API key for \((model.aiEngine?.title ?? "selected provider")) in Settings → AI Assistant, or pick another model."
                : "No AI engine ready. Pick a model below or configure one in Settings → AI Assistant."
            return
        }
        aiBusy = true; replyError = nil
        let tone = replyTone
        let language = replyLanguage
        let existingDraft = reviseExisting ? currentReplyBodyWithoutSignature : ""
        Task {
            do {
                let text = try await prepareBodyText()
                let raw = try await model.aiReply(
                    to: m,
                    bodyText: text,
                    instruction: instruction,
                    tone: tone,
                    outputLanguage: language,
                    currentDraft: existingDraft
                )
                let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                reply = MailSignature.preserving(from: reply, replacement: cleaned, signature: replySignature)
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
        .help(Text(LocalizedStringKey(title))).accessibilityLabel(Text(LocalizedStringKey(title)))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(m.subject.isEmpty ? "(No subject)" : m.subject)
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(Color.primary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                if model.isImportant(m) {
                    Text("Important")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(red: 0.30, green: 0.42, blue: 0.58))
                        .padding(.horizontal, 8).padding(.vertical, 3.5)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .fixedSize()
                }
                Spacer(minLength: 0)
            }

            let tags = headerTagBadges
            if !tags.isEmpty {
                HStack(spacing: 6) {
                    ForEach(tags) { tag in
                        Button {
                            if let smart = tag.smartLabel {
                                model.showSmartLabel(smart)
                            }
                        } label: {
                            Text(tag.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(tag.color)
                                .padding(.horizontal, 8).padding(.vertical, 3)
                                .background(tag.color.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help(tag.reason ?? tag.title)
                    }
                    Spacer()
                }
            }

            HStack(alignment: .center, spacing: 11) {
                MailAvatar(name: m.sender, email: m.fromAddr, size: 36)
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(m.sender.isEmpty ? m.fromAddr : m.sender)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(Color.primary)
                            .lineLimit(1)
                        if let domain = senderOrgDomain {
                            Text("· \(domain)")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.secondary)
                                .lineLimit(1)
                        }
                    }
                    Text("To: \(recipientDisplay)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(shortDate(m.date))
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize()
                Button { toggleReplyBox() } label: {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(replyBoxVisible ? Theme.accent : Theme.secondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.plain)
                .help(replyBoxVisible ? "Close reply" : "Reply")
                Menu {
                    Button("Reply", systemImage: "arrowshape.turn.up.left") { revealReplyBox() }
                    Button("Forward", systemImage: "arrowshape.turn.up.right") { model.compose(forward: m) }
                    Divider()
                    Button("Summarize with AckAI", systemImage: "sparkles") { summarize() }
                    Button("Draft reply with AckAI", systemImage: "wand.and.stars") { aiReply() }
                    if #available(macOS 15.0, *) {
                        Button(showTranslation ? "Show original" : "Translate email", systemImage: "translate") { translateMessage() }
                            .disabled(!hasBodyText || aiBusy)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 26, height: 26)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
            .padding(.top, 4)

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
        }
    }

    private struct HeaderTagBadge: Identifiable {
        let id: String
        let title: String
        let color: Color
        let smartLabel: SmartLabel?
        let reason: String?
    }

    private var headerTagBadges: [HeaderTagBadge] {
        var badges: [HeaderTagBadge] = []
        let smart = model.smartLabels(for: m)
        for label in smart {
            badges.append(HeaderTagBadge(
                id: "smart:\(label.rawValue)",
                title: label.title,
                color: Theme.color(label.colorHex),
                smartLabel: label,
                reason: model.smartLabelReason(for: m, label: label)
            ))
        }
        let smartTitles = Set(smart.map { $0.title.lowercased() })
        for custom in model.labels(for: m) where !smartTitles.contains(custom.lowercased()) {
            badges.append(HeaderTagBadge(id: "custom:\(custom)", title: custom, color: Theme.accent, smartLabel: nil, reason: nil))
        }
        if badges.isEmpty {
            switch model.category(for: m) {
            case .primary:
                badges.append(HeaderTagBadge(id: "cat:work", title: "Work", color: Theme.accent, smartLabel: nil, reason: nil))
            case .updates:
                badges.append(HeaderTagBadge(id: "cat:updates", title: "Updates", color: Theme.color(SmartLabel.updates.colorHex), smartLabel: .updates, reason: nil))
            case .promotions:
                badges.append(HeaderTagBadge(id: "cat:promotions", title: "Promotions", color: Theme.secondary, smartLabel: nil, reason: nil))
            }
        }
        return Array(badges.prefix(4))
    }

    private var recipientDisplay: String {
        if let account {
            let prefix = account.email.split(separator: "@").first.map(String.init) ?? ""
            let cleaned = prefix.replacingOccurrences(of: ".", with: " ").replacingOccurrences(of: "_", with: " ").capitalized
            return cleaned.isEmpty ? account.email : "\(cleaned) · \(account.email)"
        }
        return "Me"
    }

    private var senderOrgDomain: String? {
        guard let addr = MIME.emailAddresses(m.fromAddr).first,
              let host = addr.split(separator: "@").last?.lowercased() else { return nil }
        let generic: Set<String> = ["gmail.com", "googlemail.com", "outlook.com", "hotmail.com", "icloud.com", "yahoo.com", "me.com", "live.com"]
        guard !generic.contains(host) else { return nil }
        let root = host.split(separator: ".").first.map(String.init) ?? ""
        return root.isEmpty ? nil : root.capitalized
    }

    private static func isVerifiedMeetingURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.user == nil, url.password == nil,
              let host = url.host?.lowercased() else { return false }
        return host == "meet.google.com"
            || host == "zoom.us" || host.hasSuffix(".zoom.us")
            || host == "teams.microsoft.com" || host == "teams.live.com"
    }

    private static func extractMeetURL(text: String, html: String) -> URL? {
        let haystack = text + "\n" + html
        guard haystack.contains("meet.google.com") || haystack.contains("zoom.us") || haystack.contains("teams.microsoft.com") || haystack.contains("teams.live.com") else {
            return nil
        }
        let patterns = [
            #"https://meet\.google\.com/[a-z0-9-]+"#,
            #"https://(?:[a-z0-9-]+\.)*zoom\.us/j/[0-9A-Za-z?=&_-]+"#,
            #"https://teams\.(?:microsoft|live)\.com/l/meetup-join/[^\s"'<>]+"#
        ]
        for pattern in patterns {
            if let range = haystack.range(of: pattern, options: .regularExpression),
               let url = URL(string: String(haystack[range])),
               isVerifiedMeetingURL(url) {
                return url
            }
        }
        return nil
    }

    private struct ReaderTaskItem: Identifiable {
        let id: String
        let title: String
        let dueLabel: String
        let suggestedDone: Bool
    }

    private var relatedTasks: [ReaderTaskItem] {
        let matching = model.followUpReminders.filter { $0.message.id == m.id }
        return matching.map { reminder in
            let label = reminder.message.subject.isEmpty ? "Follow up on message" : "Follow up: \(reminder.message.subject)"
            let due = reminder.due.formatted(date: .abbreviated, time: .shortened)
            return ReaderTaskItem(id: reminder.id, title: label, dueLabel: due, suggestedDone: reminder.state == .ready)
        }
    }

    private func summaryCard(_ note: String) -> some View {
        let blocks = SummaryBudget.parseBlocks(note)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text("Summary")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Spacer()
                Button { self.aiNote = nil } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Dismiss")
                .accessibilityLabel("Dismiss")
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                    switch block.kind {
                    case .heading:
                        Text(summaryAttributedString(block.spans, isHeading: true))
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(Color.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, index == 0 ? 0 : 7)
                    case .paragraph:
                        Text(summaryAttributedString(block.spans, isHeading: false))
                            .font(.system(size: 13))
                            .lineSpacing(3.5)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    case .bullet:
                        HStack(alignment: .top, spacing: 8) {
                            Text("•")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.accent.opacity(0.75))
                            Text(summaryAttributedString(block.spans, isHeading: false))
                                .font(.system(size: 13))
                                .lineSpacing(3.5)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.accent.opacity(0.095))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.16), lineWidth: 1)
        )
    }

    private func summaryAttributedString(_ spans: [SummaryBudget.SummaryBlock.Span], isHeading: Bool) -> AttributedString {
        var result = AttributedString()
        for span in spans {
            var part = AttributedString(span.text)
            if isHeading {
                part.font = .system(size: 13, weight: .bold)
                part.foregroundColor = Color.primary
            } else if span.bold {
                part.font = .system(size: 13, weight: .semibold)
                part.foregroundColor = Color.primary
            } else {
                part.font = .system(size: 13, weight: .regular)
                part.foregroundColor = Color.primary.opacity(0.86)
            }
            result.append(part)
        }
        return result
    }

    private func tasksCard(_ tasks: [ReaderTaskItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                let done = completedTaskIDs.contains(task.id)
                HStack(alignment: .top, spacing: 11) {
                    Button {
                        if done { completedTaskIDs.remove(task.id) } else { completedTaskIDs.insert(task.id) }
                    } label: {
                        Image(systemName: done ? "checkmark.square.fill" : "square")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundStyle(done ? Theme.accent : Theme.secondary.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            if done {
                                Image(systemName: "flag")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.pink.opacity(0.75))
                            }
                            Text(task.title)
                                .font(.system(size: 13, weight: .medium))
                                .strikethrough(done)
                                .foregroundStyle(done ? Theme.secondary : Color.primary)
                        }
                        HStack(spacing: 5) {
                            Image(systemName: "clock")
                                .font(.system(size: 11))
                            Text(task.dueLabel)
                                .font(.system(size: 11.5))
                        }
                        .foregroundStyle(Theme.secondary)
                        if task.suggestedDone {
                            Text("Suggested Done")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color(red: 0.22, green: 0.56, blue: 0.28))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Color(red: 0.87, green: 0.96, blue: 0.88), in: Capsule())
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)

                if index < tasks.count - 1 {
                    Rectangle()
                        .fill(Theme.accent.opacity(0.12))
                        .frame(height: 1)
                        .padding(.horizontal, 16)
                }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Theme.accent.opacity(0.105))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: Theme.accent.opacity(0.11), radius: 10, y: 2)
    }

    private func meetingInviteCard(event: MailCalendarEvent?, url: URL?) -> some View {
        let host = url?.host?.lowercased() ?? ""
        let isZoom = host == "zoom.us" || host.hasSuffix(".zoom.us")
        let isTeams = host == "teams.microsoft.com" || host == "teams.live.com"
        let providerLabel: String = {
            if url != nil { return isZoom ? "Zoom Meeting" : (isTeams ? "Microsoft Teams" : "Google Meet") }
            if event?.kind == .billReminder { return "Bill Reminder" }
            if event?.kind == .event { return "Calendar Event" }
            return event?.recurring == true ? "Recurring Invitation" : "Calendar Invitation"
        }()
        let joinLabel = isZoom ? "Join Zoom" : (isTeams ? "Join Teams" : "Join Google Meet")
        let badgeDate = event?.start ?? m.date
        let dayNum = badgeDate.map { String(Calendar.current.component(.day, from: $0)) } ?? "31"
        let cardTitle = event.flatMap { $0.title.isEmpty ? nil : $0.title } ?? (m.subject.isEmpty ? "Meeting invitation" : m.subject)
        let ownAddrs = Set(model.accounts.flatMap { acc in
            MIME.emailAddresses(acc.email) + MailAliasStore.aliases(for: acc.id).flatMap { MIME.emailAddresses($0.address) }
        }.map { $0.lowercased() })
        let activeRSVP = readerCalendarRSVP ?? event?.myStatus(ownAddresses: ownAddrs)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                VStack(spacing: 0) {
                    Rectangle().fill(Color(red: 0.24, green: 0.52, blue: 0.96)).frame(height: 5)
                    Text(dayNum)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(red: 0.24, green: 0.52, blue: 0.96))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.white)
                }
                .frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Color(red: 0.24, green: 0.52, blue: 0.96).opacity(0.45), lineWidth: 1))
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(providerLabel)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(Theme.accent)
                        if let activeRSVP {
                            Text(activeRSVP.badgeLabel)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(activeRSVP == .accepted ? Color(red: 0.20, green: 0.65, blue: 0.42) : (activeRSVP == .tentative ? Theme.warning : Color.red))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Theme.surface, in: Capsule())
                        }
                    }
                    Text(cardTitle)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.primary)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 5) {
                if let event {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("When").font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 64, alignment: .leading)
                        if event.allDay {
                            Text("\(event.start.formatted(date: .abbreviated, time: .omitted)) · All day")
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.primary)
                        } else if let end = event.end, end > event.start {
                            Text("\(event.start.formatted(date: .abbreviated, time: .shortened)) – \(end.formatted(date: .omitted, time: .shortened))")
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.primary)
                        } else {
                            Text(event.start.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.primary)
                        }
                    }
                    if !event.location.isEmpty {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("Where").font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 64, alignment: .leading)
                            Text(event.location).font(.system(size: 12)).foregroundStyle(Color.primary).lineLimit(1)
                        }
                    }
                } else if let date = m.date {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("Sent").font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 64, alignment: .leading)
                        Text(date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 12)).foregroundStyle(Color.primary)
                    }
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Organizer").font(.system(size: 12)).foregroundStyle(Theme.secondary).frame(width: 64, alignment: .leading)
                    Text("\(event?.organizerDisplay ?? m.sender) · \(m.fromAddr)").font(.system(size: 12)).foregroundStyle(Color.primary).lineLimit(1)
                }
            }

            HStack(spacing: 8) {
                if let event {
                    Button {
                        readerCalendarBusy = true
                        Task {
                            defer { readerCalendarBusy = false }
                            do {
                                try await CalendarIntegration.shared.add(event)
                                readerCalendarAdded = true
                                model.showActionNotice("Added to Calendar")
                            } catch { model.actionError = error.localizedDescription }
                        }
                    } label: {
                        Label(readerCalendarAdded ? "Added" : "Add to Calendar", systemImage: readerCalendarAdded ? "calendar.badge.checkmark" : "calendar.badge.plus")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(Theme.canvas, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    .disabled(readerCalendarBusy || readerCalendarAdded)

                    if model.canRespondToInvitation(event) {
                        Menu {
                            Button("Accept") { sendReaderRSVP(event, status: .accepted) }
                            Button("Maybe") { sendReaderRSVP(event, status: .tentative) }
                            Button("Decline", role: .destructive) { sendReaderRSVP(event, status: .declined) }
                        } label: {
                            Label(activeRSVP?.badgeLabel ?? "RSVP", systemImage: "checkmark.circle")
                                .font(.system(size: 12, weight: .medium))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Theme.canvas, in: Capsule())
                                .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                                .foregroundStyle(Color.primary)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        .disabled(readerCalendarBusy)
                    }
                } else if !host.isEmpty {
                    Text(host)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let url {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.absoluteString, forType: .string)
                        copiedMeetLink = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.8))
                            copiedMeetLink = false
                        }
                    } label: {
                        Text(copiedMeetLink ? "Copied" : "Copy link")
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(Theme.canvas, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                            .foregroundStyle(Color.primary)
                    }
                    .buttonStyle(.plain)
                    Button {
                        guard Self.isVerifiedMeetingURL(url) else { return }
                        NSWorkspace.shared.open(url)
                    } label: {
                        Text(joinLabel)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Theme.accent.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .shadow(color: Color.black.opacity(0.035), radius: 8, y: 2)
    }

    private func sendReaderRSVP(_ event: MailCalendarEvent, status: CalendarReplyStatus) {
        readerCalendarBusy = true
        Task {
            defer { readerCalendarBusy = false }
            do {
                try await model.respondToInvitation(event, status: status)
                readerCalendarRSVP = status
            } catch {
                model.actionError = "Could not send RSVP: \(error.localizedDescription)"
            }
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
                                    let safeName = AttachmentPolicy.sanitizedFilename(attachment.name)
                                    let isExecutable = AttachmentPolicy.isPotentiallyExecutable(safeName)
                                    Button {
                                        if isExecutable {
                                            let warning = NSAlert()
                                            warning.alertStyle = .critical
                                            warning.messageText = "Save executable or script attachment?"
                                            warning.informativeText = "“\(safeName)” can run code or install software if opened. Only save it if you trust the sender."
                                            warning.addButton(withTitle: "Save Anyway")
                                            warning.addButton(withTitle: "Cancel")
                                            warning.buttons[0].keyEquivalent = ""
                                            warning.buttons[1].keyEquivalent = "\r"
                                            guard warning.runModal() == .alertFirstButtonReturn else { return }
                                        }
                                        let panel = NSSavePanel()
                                        panel.nameFieldStringValue = safeName
                                        if panel.runModal() == .OK, let url = panel.url {
                                            do {
                                                try attachment.data.write(to: url, options: .atomic)
                                                AttachmentPolicy.applyQuarantine(to: url)
                                            }
                                            catch { model.actionError = "Could not save attachment: \(error.localizedDescription)" }
                                        }
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: isExecutable ? "exclamationmark.triangle.fill" : "doc.fill")
                                                .font(.system(size: 18))
                                                .foregroundStyle(isExecutable ? Theme.warning : Theme.accent)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(safeName).lineLimit(1).font(.system(size: 11, weight: .medium))
                                                Text("\(ByteCountFormatter.string(fromByteCount: Int64(attachment.data.count), countStyle: .file))  ·  Download")
                                                    .font(.system(size: 10)).foregroundStyle(Theme.secondary)
                                            }
                                        }.padding(9).frame(minWidth: 150, alignment: .leading)
                                            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.stroke))
                                    }.buttonStyle(.plain).help("Save attachment").accessibilityLabel("Save attachment \(safeName)")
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
        let replyAddress = MIME.emailAddresses(m.fromAddr).first ?? m.fromAddr
        let replySubject = m.subject.lowercased().hasPrefix("re:") ? m.subject : "Re: \(m.subject)"
        return VStack(alignment: .leading, spacing: 0) {
            // Top bar: reply recipient + ellipsis + blue split Send capsule (matches reference Image 2)
            HStack(spacing: 8) {
                Image(systemName: "arrowshape.turn.up.left")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.secondary)
                Text(replyAddress)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color(red: 0.34, green: 0.50, blue: 0.72))
                    .lineLimit(1)
                Spacer(minLength: 6)
                Menu {
                    Button("Add link", systemImage: "link") { replyLink = ""; showLinkEditor = true }
                    Button("Attach image", systemImage: "photo") { addReplyAttachment(imagesOnly: true) }
                    Button("Insert emoji", systemImage: "face.smiling") { showReplyEmoji.toggle() }
                    Divider()
                    Button("Close reply", systemImage: "xmark") { closeReplyBox() }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(width: 28, height: 28)
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .popover(isPresented: $showReplyEmoji, arrowEdge: .bottom) {
                    EmojiPicker { emoji in richReply.insertEmoji(emoji); showReplyEmoji = false }
                }

                HStack(spacing: 0) {
                    Button(action: sendReply) {
                        HStack(spacing: 5) {
                            if replying { ProgressView().controlSize(.mini).tint(.white) }
                            Text("Send")
                        }
                    }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(sendDisabled)
                    .padding(.leading, 14)
                    .padding(.trailing, 8)
                    .padding(.vertical, 7)

                    Rectangle().fill(Theme.accentForeground.opacity(0.32)).frame(width: 1, height: 14)

                    Menu {
                        Text("Keep AckMail open and your Mac awake and online.")
                        Divider()
                        Button("In 1 hour") { scheduleReply(at: Date().addingTimeInterval(3600)) }
                        Button("Tomorrow at 9:00") { scheduleReply(at: ComposeView.tomorrowMorning()) }
                        Button("Monday at 9:00") { scheduleReply(at: ComposeView.nextMonday()) }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.leading, 7)
                            .padding(.trailing, 11)
                            .padding(.vertical, 7)
                    }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                    .help("Schedule reply").accessibilityLabel("Schedule reply").disabled(sendDisabled)
                }
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Theme.accentForeground)
                .background(Capsule().fill(sendDisabled ? Theme.accent.opacity(0.45) : Theme.accent))
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 10)

            // From row
            HStack(spacing: 6) {
                Text("From").foregroundStyle(Theme.secondary)
                Text(recipientDisplay).foregroundStyle(Color.primary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 16)

            // Subject row
            HStack(spacing: 6) {
                Text("Subject").foregroundStyle(Theme.secondary)
                Text(replySubject).foregroundStyle(Color.primary).lineLimit(1)
                Spacer(minLength: 0)
            }
            .font(.system(size: 12))
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            Rectangle().fill(Theme.hairline).frame(height: 1).padding(.horizontal, 16)

            // Body editor
            ZStack(alignment: .topLeading) {
                RichReplyEditor(text: $reply, controller: richReply)
                    .frame(maxWidth: .infinity, minHeight: richReply.contentHeight, maxHeight: .infinity, alignment: .topLeading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                GeometryReader { geometry in
                    if let point = richReply.selectionPoint, !richReply.showFormatting {
                        formattingToolbar
                            .position(x: min(max(point.x + 4, 80), max(80, geometry.size.width - 80)),
                                      y: min(max(point.y + 22, 18), max(18, geometry.size.height - 18)))
                            .zIndex(1)
                    }
                }.allowsHitTesting(richReply.selectionPoint != nil && !richReply.showFormatting)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            if richReply.showFormatting {
                formattingToolbar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
            }

            AttachmentChips(attachments: $replyAttachments)
                .padding(.horizontal, 16)

            if let replyError {
                Text(replyError).font(.system(size: 11)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }

            // Quoted original message preview
            if !m.preview.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Theme.stroke)
                        .frame(width: 2.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(m.sender) · \(shortDate(m.date))")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Theme.secondary)
                            .lineLimit(1)
                        Text(m.preview)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Theme.secondary.opacity(0.85))
                            .lineLimit(2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)
            }

            // Tone, output language & AI model controls
            HStack(spacing: 8) {
                Menu {
                    ForEach(AIWriteTone.allCases) { tone in
                        Button {
                            replyTone = tone.rawValue
                            if !currentReplyBodyWithoutSignature.isEmpty {
                                aiReply(instruction: aiReplyPrompt, reviseExisting: true)
                            }
                        } label: {
                            if replyTone == tone.rawValue { Label(tone.rawValue, systemImage: "checkmark") }
                            else { Text(tone.rawValue) }
                        }
                    }
                    Divider()
                    Button("Draft reply in \(replyTone) tone", systemImage: "sparkles") {
                        aiReply(instruction: aiReplyPrompt, reviseExisting: !currentReplyBodyWithoutSignature.isEmpty)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "paintbrush.pointed")
                            .font(.system(size: 11, weight: .medium))
                        Text(replyTone)
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(Color.primary.opacity(0.86))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(aiBusy)
                .help("Choose reply tone")

                Menu {
                    ForEach(AIOutputLanguage.all, id: \.self) { lang in
                        Button {
                            replyLanguage = lang
                            if !currentReplyBodyWithoutSignature.isEmpty {
                                aiReply(instruction: aiReplyPrompt, reviseExisting: true)
                            }
                        } label: {
                            if replyLanguage == lang { Label(lang, systemImage: "checkmark") }
                            else { Text(lang) }
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .medium))
                        Text("Output: \(AIOutputLanguage.shortLabel(for: replyLanguage))")
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.primary.opacity(0.82))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .disabled(aiBusy)
                .help("Choose output language")

                AIModelPickerButton(model: model, disabled: aiBusy)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)

            // Bottom AI input + formatting / attach / signature / trash tools
            HStack(spacing: 10) {
                HStack(spacing: 7) {
                    if aiBusy {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }
                    TextField("Write with AI…", text: $aiReplyPrompt)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .disabled(aiBusy)
                        .onSubmit {
                            let prompt = aiReplyPrompt
                            aiReplyPrompt = ""
                            aiReply(instruction: prompt, reviseExisting: !currentReplyBodyWithoutSignature.isEmpty)
                        }
                    Button {
                        let prompt = aiReplyPrompt
                        aiReplyPrompt = ""
                        aiReply(instruction: prompt, reviseExisting: !currentReplyBodyWithoutSignature.isEmpty)
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(aiBusy ? Theme.secondary.opacity(0.4) : Theme.accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(aiBusy)
                    .help("Generate reply with AI")
                }
                .padding(.leading, 11)
                .padding(.trailing, 7)
                .frame(height: 32)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                Button { richReply.showFormatting.toggle() } label: {
                    Text("Aa").font(.system(size: 13.5, weight: .medium)).frame(width: 26, height: 26)
                }
                .buttonStyle(ReaderToolButtonStyle()).help("Formatting").accessibilityLabel("Show formatting")

                Button { addReplyAttachment() } label: {
                    Image(systemName: "paperclip").font(.system(size: 13.5)).frame(width: 26, height: 26)
                }
                .buttonStyle(ReaderToolButtonStyle()).help("Attach files").accessibilityLabel("Attach files")

                Button { addReplySignature() } label: {
                    Image(systemName: "signature").font(.system(size: 13.5)).frame(width: 26, height: 26)
                }
                .buttonStyle(ReaderToolButtonStyle()).help("Add signature").accessibilityLabel("Add signature")

                Button { showDiscardReplyConfirmation = true } label: {
                    Image(systemName: "trash").font(.system(size: 13.5)).frame(width: 26, height: 26)
                }
                .buttonStyle(ReaderToolButtonStyle()).help("Discard reply").accessibilityLabel("Discard reply")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var formattingToolbar: some View {
        HStack(spacing: 2) {
            formatButton("Bold", "bold", "bold")
            formatButton("Italic", "italic", "italic")
            formatButton("Underline", "underline", "underline")
            formatButton("Strikethrough", "strikethrough", "strike")
        }.padding(3).background(Theme.canvas, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Theme.stroke))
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
        }.buttonStyle(ReaderToolButtonStyle()).help(Text(LocalizedStringKey(title))).accessibilityLabel(Text(LocalizedStringKey(title)))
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
            #if compiler(>=6.3)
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
            #else
            translationContent
                .translationTask(source: nil, target: Locale.Language(identifier: targetLanguage.isEmpty ? "en" : targetLanguage)) { session in
                    await performTranslation(using: session)
                }
            #endif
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
        let language = targetLanguage
        translationError = nil
        let source = (html.flatMap { $0.isEmpty ? nil : "html-v3|" + $0 } ?? "plain-v3|" + text)
        let key = TranslationMemory.key(source: source, target: language, glossary: translationTerms)
        if let cached = TranslationMemory.value(for: key), !Task.isCancelled {
            if html?.isEmpty == false { translatedHTML = cached } else { translatedText = cached }
            isTranslating = false; return
        }
        translatedHTML = nil; translatedText = nil; isTranslating = true
        do {
            if let html, !html.isEmpty {
                let output = try await translateHTML(html, using: session, target: language)
                try Task.checkCancellation()
                guard targetLanguage == language else { return }
                if output.isEmpty { translatedText = try await session.translate(text).targetText }
                else { translatedHTML = output; TranslationMemory.store(output, for: key) }
            } else {
                let result = try await session.translate(text).targetText
                try Task.checkCancellation()
                guard targetLanguage == language else { return }
                translatedText = result; TranslationMemory.store(result, for: key)
            }
        } catch { if !Task.isCancelled && targetLanguage == language { translationError = error.localizedDescription } }
        if targetLanguage == language { isTranslating = false }
    }

    private static let blockTagRegex = try? NSRegularExpression(pattern: #"(?is)<(p|h[1-6]|li|td|th|blockquote)(\b[^>]*)>((?:(?!<(?:p|h[1-6]|li|td|th|blockquote)\b).)*?)</\1\s*>"#)
    private static let excludedTagRegex = try? NSRegularExpression(pattern: "(?is)<(script|style|head|title)\\b[^>]*>.*?</\\1\\s*>")
    private static let anchorTagRegex = try? NSRegularExpression(pattern: #"(?is)<a\b[^>]*>(.*?)</a\s*>"#)
    private static let textNodeRegex = try? NSRegularExpression(pattern: #"(?s)>([^<>]+)<"#)
    private static let protectRegexes: [NSRegularExpression] = [
        #"(?i)\b[\w.+-]+@[\w.-]+\.[A-Z]{2,}\b"#,
        #"(?i)\b(?:https?://|www\.)[^\s<>]+"#,
        #"(?<!\w)(?:[$€£₹]\s?\d[\d,]*(?:\.\d+)?|\d[\d,]*(?:\.\d+)?\s?%)(?!\w)"#,
        #"\b[A-Z]{2,}[A-Z0-9_-]{3,}\b"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    private func translateHTML(_ source: String, using session: TranslationSession, target: String) async throws -> String {
        guard let regex = Self.blockTagRegex else { return "" }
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
        let excludedRanges = Self.excludedTagRegex?.matches(in: source, range: sourceRange).map(\.range) ?? []

        func isCovered(_ range: NSRange, by ranges: [NSRange]) -> Bool {
            ranges.contains { NSLocationInRange(range.location, $0) || NSIntersectionRange(range, $0).length > 0 }
        }

        // Translate standalone anchors without changing their href or surrounding email markup.
        if let anchorRegex = Self.anchorTagRegex {
            for match in anchorRegex.matches(in: source, range: sourceRange) {
                let innerRange = match.range(at: 1)
                guard !isCovered(innerRange, by: coveredBlockRanges + excludedRanges) else { continue }
                let plain = normalizedVisibleText(nsSource.substring(with: innerRange))
                guard shouldTranslate(plain) else { continue }
                candidates.append((innerRange, plain))
            }
        }

        // Catch short visible labels and CTA text outside the common block tags.
        if let textNodeRegex = Self.textNodeRegex {
            for match in textNodeRegex.matches(in: source, range: sourceRange) {
                let range = match.range(at: 1)
                guard !isCovered(range, by: coveredBlockRanges + excludedRanges) else { continue }
                let plain = normalizedVisibleText(nsSource.substring(with: range))
                guard shouldTranslate(plain) else { continue }
                candidates.append((range, plain))
            }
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
            let key = TranslationMemory.key(source: protected.source, target: target, glossary: translationTerms)
            if let cached = TranslationMemory.value(for: key) {
                translated[index] = cached
            } else {
                pending.append((index, protected.source, protected))
            }
        }

        // Keep each request at a meaningful paragraph or section. The system batch API
        // processes the requests independently, so splitting content into tiny labels
        // lowers translation quality for newsletters and marketing emails.
        for start in stride(from: 0, to: pending.count, by: 40) {
            try Task.checkCancellation()
            let end = min(start + 40, pending.count)
            let batch = pending[start..<end].map { item in
                TranslationSession.Request(sourceText: item.source, clientIdentifier: String(item.index))
            }
            for response in try await session.translations(from: batch) {
                guard let id = response.clientIdentifier.flatMap(Int.init), translated.indices.contains(id),
                      let item = pending.first(where: { $0.index == id }) else { continue }
                let restored = item.protected.restore(response.targetText)
                let result = passesQualityChecks(source: candidates[id].1, translation: restored) ? restored : candidates[id].1
                translated[id] = result
                if result != candidates[id].1 { TranslationMemory.store(result, for: TranslationMemory.key(source: item.source, target: target, glossary: translationTerms)) }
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
            let token = "⟦ackterm\(sequence)⟧"
            sequence += 1
            result = result.replacingOccurrences(of: phrase, with: token, options: [.caseInsensitive], range: nil)
            replacements[token] = replacement ?? phrase
        }

        for regex in Self.protectRegexes {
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
        return trimmed.range(of: #"⟦ackterm\d+⟧"#, options: .regularExpression) == nil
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
        guard translation.utf8.count <= 250_000 else { return }
        let indexKey = "ackmail.translation.memory.index"
        var keys = UserDefaults.standard.stringArray(forKey: indexKey) ?? []
        keys.removeAll { $0 == key }; keys.append(key)
        while keys.count > 300 { UserDefaults.standard.removeObject(forKey: keys.removeFirst()) }
        UserDefaults.standard.set(translation, forKey: key)
        UserDefaults.standard.set(keys, forKey: indexKey)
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
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .onHover { hovered = $0 }
            .animation(.easeOut(duration: 0.12), value: hovered)
    }
}


/// Compact, non-alarming replacement for raw orange error text in the mail list.
/// Details live in a popover so the list stays clean.
private struct SyncIssueChip: View {
    @ObservedObject var model: AppModel
    let issues: [String]
    @State private var showDetails = false

    private var friendly: String {
        let joined = issues.joined(separator: " ").lowercased()
        if joined.contains("socket") || joined.contains("network") || joined.contains("offline") || joined.contains("timed out") || joined.contains("not connected") {
            return "Connection issue · retrying"
        }
        if joined.contains("sign-in") || joined.contains("auth") || joined.contains("password") || joined.contains("credential") {
            return "Sign-in needs attention"
        }
        return issues.count == 1 ? "Sync issue" : "\(issues.count) sync issues"
    }

    var body: some View {
        Button { showDetails.toggle() } label: {
            HStack(spacing: 7) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.warning)
                Text(LocalizedStringKey(friendly))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("Details")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Theme.warning.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.warning.opacity(0.22)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sync issue details")
        .popover(isPresented: $showDetails, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Sync issues").font(.system(size: 13, weight: .semibold))
                ForEach(issues, id: \.self) { issue in
                    Text(issue)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.secondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    Spacer()
                    Button("Retry now") {
                        showDetails = false
                        Task { await model.refresh() }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .frame(width: 300)
        }
    }
}
