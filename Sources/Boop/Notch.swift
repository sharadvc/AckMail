import AppKit
import SwiftUI
import Combine
import UniformTypeIdentifiers

final class NotchPanel: NSPanel {
    var replyAcceptsKeyboard = false
    var onPreviewFocusLost: (() -> Void)?
    var onEscape: (() -> Void)?
    override func resignKey() { super.resignKey(); onPreviewFocusLost?() }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
    override var canBecomeKey: Bool { replyAcceptsKeyboard }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class NotchState: ObservableObject {
    @Published var expanded = false
    @Published var notification: NotchNotification?
    @Published var replying = false
    @Published var sending = false
    @Published var previewing = false
    @Published var previewLoading = false
    @Published var previewContent: MailPreviewContent?
    @Published var previewError: String?
}

struct NotchNotification {
    let message: MailMessage?
    let sender: String
    let subject: String
    let code: String?
}

enum VerificationCode {
    static func extract(from text: String) -> String? {
        let keyword = #"(?:verification|security|one[ -]?time|log[ -]?in|sign[ -]?in|authentication|otp|passcode|code)"#
        let pattern = #"(?i)\b"# + keyword + #"\b[^0-9]{0,48}(?<![A-Za-z0-9])([0-9]{4,8})(?![A-Za-z0-9])|(?<![A-Za-z0-9])([0-9]{4,8})(?![A-Za-z0-9])[^0-9]{0,48}\b"# + keyword + #"\b"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        for match in regex.matches(in: text, range: range) {
            for index in 1...2 {
                guard let codeRange = Range(match.range(at: index), in: text) else { continue }
                let code = String(text[codeRange])
                if code.count == 4, let year = Int(code), (1900...2099).contains(year) { continue }
                return code
            }
        }
        return nil
    }
}

@MainActor
final class NotchController {
    private let model: AppModel
    private let state = NotchState()
    private var panel: NotchPanel?
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()
    /// Auto-hide: once the panel is open and the cursor is not on it, it closes at this time.
    private var hideAt = Date.distantFuture
    /// The cursor has been on the open panel since it opened, so it stays until the cursor leaves.
    private var hovered = false
    private var notificationDismiss: DispatchWorkItem?
    private var queuedNotification: NotchNotification?
    private var previewTask: Task<Void, Never>?
    private var previewGeneration: UUID?
    /// Keep the notch drop-down and menu-bar popover from occupying the same screen area.
    var onExpand: (() -> Void)?

    static let expandedSize = CGSize(width: 380, height: 300)
    static let notificationDuration: TimeInterval = 8
    /// How long an opened panel stays up if the cursor never reaches it (the user has seen it by then).
    static let autoHideDelay: TimeInterval = 6
    /// How long the panel stays after the cursor leaves it.
    static let leaveDelay: TimeInterval = 1.5

    init(model: AppModel) {
        self.model = model
        model.$notchEnabled.sink { [weak self] on in
            DispatchQueue.main.async { on ? self?.show() : self?.hide() }
        }.store(in: &bag)
        model.$peek.compactMap { $0 }.sink { [weak self] message in self?.showNotification(for: message) }.store(in: &bag)
        model.$unseen.sink { [weak self] _ in DispatchQueue.main.async { self?.layoutCollapsed() } }.store(in: &bag)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.sessionDidResignActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.dismissPeek() }.store(in: &bag)
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.state.previewing { self.panel?.setFrame(self.frame(for: self.previewSize), display: true) }
                else { self.layoutCollapsed() }
            }
        }
    }

    /// Frame of Boop's menu bar icon in screen coordinates, set by AppDelegate.
    var anchor: () -> NSRect? = { nil }

    // MARK: geometry
    /// The screen that owns Boop's menu bar icon (main screen as fallback).
    private var screen: NSScreen {
        if let a = anchor(), let s = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: a.midX, y: a.midY)) }) { return s }
        return NSScreen.main ?? NSScreen.screens[0]
    }
    /// Apple: on Macs with a camera housing, auxiliaryTopLeftArea and auxiliaryTopRightArea are the
    /// menu bar regions left and right of the housing. The notch is the gap between them.
    private var notchRect: NSRect? {
        let s = screen
        guard s.safeAreaInsets.top > 0, let l = s.auxiliaryTopLeftArea, let r = s.auxiliaryTopRightArea else { return nil }
        return NSRect(x: l.maxX, y: s.frame.maxY - s.safeAreaInsets.top, width: r.minX - l.maxX, height: s.safeAreaInsets.top)
    }
    var notchHeight: CGFloat { notchRect?.height ?? NSStatusBar.system.thickness }
    var notchWidth: CGFloat { notchRect?.width ?? 0 }
    private var collapsedSize: CGSize {
        // Non-notch Macs: no collapsed pill. The panel only drops down for new-mail peeks.
        guard notchRect != nil else { return CGSize(width: 0, height: notchHeight) }
        return CGSize(width: notchWidth + (model.totalUnread > 0 ? 90 : 0), height: notchHeight)
    }
    /// Always centred at the top of the screen: hugging the camera housing on notch Macs,
    /// or floating as a sleek pill right at top-center below the menu bar on non-notch displays.
    private func frame(for size: CGSize) -> NSRect {
        let s = screen, vis = s.visibleFrame
        let centerX = notchRect?.midX ?? s.frame.midX
        let x = centerX - size.width / 2
        let top = notchRect != nil ? s.frame.maxY : (vis.maxY - 6)
        let clampedX = min(max(x, vis.minX + 8), vis.maxX - size.width - 8)
        return NSRect(x: clampedX, y: top - size.height, width: size.width, height: size.height)
    }

    // MARK: lifecycle
    func show() {
        guard panel == nil else { return }
        let p = NotchPanel(contentRect: frame(for: collapsedSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = notchRect == nil   // floating popover on non-notch Macs; the notch needs no shadow
        p.hidesOnDeactivate = false
        p.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        p.isMovable = false
        p.onPreviewFocusLost = { [weak self] in
            guard let self, self.state.previewing else { return }
            self.dismissNotification()
        }
        p.onEscape = { [weak self] in
            guard let self, self.state.previewing else { return }
            self.dismissNotification()
        }
        let host = NSHostingView(rootView: NotchView(model: model, state: state, controller: self))
        host.autoresizingMask = [.width, .height]
        p.contentView = host
        panel = p
        layoutCollapsed()
        startPollingIfNeeded()
    }

    func hide() {
        clearPreview()
        notificationDismiss?.cancel(); notificationDismiss = nil
        timer?.invalidate(); timer = nil
        panel?.orderOut(nil); panel = nil
        state.expanded = false
        state.notification = nil
        state.replying = false
        state.sending = false
        queuedNotification = nil
    }

    private func layoutCollapsed() {
        guard let p = panel, !state.expanded, state.notification == nil else { return }
        let size = collapsedSize
        if size.width == 0 { p.orderOut(nil); return }
        p.setFrame(frame(for: size), display: true)
        p.orderFrontRegardless()
    }

    // MARK: interaction
    private func poll() {
        guard panel != nil else { return }
        guard state.notification == nil else { return }
        let m = NSEvent.mouseLocation
        if state.expanded {
            let hot = frame(for: Self.expandedSize).insetBy(dx: -12, dy: -12)
            if hot.contains(m) {
                hovered = true
                hideAt = .distantFuture          // reading: keep it open
            } else if hovered {
                hovered = false
                hideAt = Date().addingTimeInterval(Self.leaveDelay)
            } else if Date() >= hideAt {
                collapse()
            }
        } else {
            // No hardware notch: never open on hover (the zone would overlap menu bar icons). Only new-mail peeks.
            guard notchRect != nil else { return }
            var hot = frame(for: CGSize(width: max(collapsedSize.width, notchWidth), height: notchHeight)).insetBy(dx: -2, dy: 0)
            hot.size.height += 6
            if hot.contains(m) { expand() }
        }
    }

    func expand() {
        guard !state.replying, !state.sending, !state.previewing else { return }
        guard let p = panel, !state.expanded else { return }
        notificationDismiss?.cancel(); notificationDismiss = nil
        state.notification = nil
        onExpand?()
        p.setFrame(frame(for: Self.expandedSize), display: true)
        p.orderFrontRegardless()
        startPollingIfNeeded()
        hovered = false
        hideAt = Date().addingTimeInterval(Self.autoHideDelay)
        state.expanded = true
    }

    private func collapse() {
        guard state.expanded else { return }
        state.expanded = false
        model.peek = nil
        hovered = false
        hideAt = .distantFuture
        if notchRect == nil { timer?.invalidate(); timer = nil }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { self?.layoutCollapsed() }
        }
    }

    private func startPollingIfNeeded() {
        // A hardware notch needs hover polling while collapsed. On other Macs,
        // poll only during the temporary expanded drop-down instead of waking
        // the app 14 times a second for an invisible panel.
        guard timer == nil, notchRect != nil || state.expanded else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    /// Close only the transient drop-down while leaving its setting enabled for future arrivals.
    func dismissPeek() {
        if state.notification != nil { dismissNotification() }
        else if state.expanded { collapse() }
    }

    /// Toggle the panel without disabling future new-mail notifications.
    func toggleFromKeyboard() {
        if state.previewing { dismissNotification(); return }
        if model.notchEnabled && state.expanded {
            collapse()
            return
        }
        if !model.notchEnabled {
            model.notchEnabled = true
            DispatchQueue.main.async { [weak self] in self?.expand() }
        } else {
            expand()
        }
    }

    private func showNotification(for message: MailMessage) {
        let code = VerificationCode.extract(from: message.subject + "\n" + message.preview)
        showNotification(NotchNotification(message: message, sender: message.sender, subject: message.subject, code: code))
    }

    private func showNotification(_ notification: NotchNotification) {
        guard model.notchEnabled else { return }
        let event = AckMailBridgeEvent(version: 1, id: UUID().uuidString, sender: String(notification.sender.prefix(160)), subject: String(notification.subject.prefix(240)), created: .now)
        if !state.replying, !state.sending, !state.previewing, let data = try? JSONEncoder().encode(event), AckMailBridgeProtocol.send(data) {
            dismissPeek()
            return
        }
        if state.replying || state.sending || state.previewing {
            queuedNotification = notification
            return
        }
        if panel == nil { show() }
        guard let panel else { return }
        notificationDismiss?.cancel()
        onExpand?()
        state.expanded = false
        hovered = false
        state.notification = notification
        let height: CGFloat = (notchRect == nil ? 0 : notchHeight) + 78
        panel.setFrame(frame(for: CGSize(width: 380, height: height)), display: true, animate: true)
        panel.orderFrontRegardless()
        let work = DispatchWorkItem { [weak self] in self?.dismissNotification() }
        notificationDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.notificationDuration, execute: work)
    }

    private func dismissNotification() {
        guard !state.sending else { return }
        clearPreview()
        notificationDismiss?.cancel(); notificationDismiss = nil
        state.notification = nil
        state.replying = false
        panel?.resignKey()
        panel?.replyAcceptsKeyboard = false
        model.peek = nil
        if notchRect == nil { timer?.invalidate(); timer = nil }
        if let next = queuedNotification {
            queuedNotification = nil
            showNotification(next)
            return
        }
        layoutCollapsed()
    }

    private var previewSize: CGSize {
        CGSize(width: min(480, screen.visibleFrame.width - 16),
               height: min(460 + (notchRect == nil ? 0 : notchHeight), screen.visibleFrame.height - 24))
    }

    private func clearPreview() {
        previewGeneration = nil
        previewTask?.cancel(); previewTask = nil
        state.previewing = false
        state.previewLoading = false
        state.previewContent = nil
        state.previewError = nil
    }

    /// Reading is deliberate; no hover-open, app activation, or read-flag mutation.
    func beginNotificationPreview() {
        guard let message = state.notification?.message, !state.replying, !state.sending, let panel else { return }
        notificationDismiss?.cancel(); notificationDismiss = nil
        clearPreview()
        let generation = UUID()
        previewGeneration = generation
        state.previewing = true
        state.previewLoading = true
        panel.replyAcceptsKeyboard = true
        panel.setFrame(frame(for: previewSize), display: true, animate: true)
        panel.makeKeyAndOrderFront(nil)
        previewTask = Task { [weak self] in
            guard let self else { return }
            do {
                let content = try await model.notificationPreview(for: message)
                guard !Task.isCancelled, previewGeneration == generation,
                      state.previewing, state.notification?.message?.id == message.id else { return }
                state.previewContent = content
                state.previewLoading = false
            } catch {
                guard !Task.isCancelled, previewGeneration == generation, state.previewing else { return }
                state.previewError = error.localizedDescription
                state.previewLoading = false
            }
        }
    }

    func previewMessage(_ message: MailMessage) {
        guard !state.replying, !state.sending, !state.previewing else { return }
        if panel == nil { show() }
        notificationDismiss?.cancel(); notificationDismiss = nil
        state.expanded = false
        state.notification = NotchNotification(message: message, sender: message.sender, subject: message.subject, code: nil)
        beginNotificationPreview()
    }

    func backToNotification() {
        guard state.previewing else { return }
        clearPreview()
        panel?.resignKey()
        panel?.replyAcceptsKeyboard = false
        let height: CGFloat = (notchRect == nil ? 0 : notchHeight) + 78
        panel?.setFrame(frame(for: CGSize(width: 380, height: height)), display: true, animate: true)
        let work = DispatchWorkItem { [weak self] in self?.dismissNotification() }
        notificationDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.notificationDuration, execute: work)
    }

    func beginNotificationReply() {
        guard state.notification?.message != nil, let panel else { return }
        clearPreview()
        notificationDismiss?.cancel(); notificationDismiss = nil
        state.replying = true
        panel.replyAcceptsKeyboard = true
        let height = (notchRect == nil ? 0 : notchHeight) + 225
        panel.setFrame(frame(for: CGSize(width: 380, height: height)), display: true, animate: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func closeNotificationReply() { dismissNotification() }

    func notificationReplySent() {
        state.sending = false
        let work = DispatchWorkItem { [weak self] in self?.dismissNotification() }
        notificationDismiss = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    func testNotification() {
        showNotification(NotchNotification(message: nil, sender: "AckMail", subject: "This is a test notification", code: "123456"))
    }

    func archiveUsedCodeMessage(_ message: MailMessage) {
        model.move(message, to: .archive)
    }

    func snoozeFromNotification(_ message: MailMessage, until: Date) {
        model.snooze(message, until: until)
        dismissNotification()
    }

    func openMain(_ m: MailMessage? = nil) {
        if let m { model.open(m) }
        if state.notification != nil { dismissNotification() }
        else { collapse() }
        model.onOpenMain?()
    }
}

/// Shared palette: flat colours, used for avatars and account tags.
enum Tint {
    static let all: [Color] = [
        Color(red: 0.92, green: 0.33, blue: 0.31), Color(red: 0.26, green: 0.62, blue: 0.93),
        Color(red: 0.36, green: 0.76, blue: 0.47), Color(red: 0.96, green: 0.62, blue: 0.25),
        Color(red: 0.62, green: 0.45, blue: 0.93), Color(red: 0.93, green: 0.42, blue: 0.62),
        Color(red: 0.31, green: 0.72, blue: 0.72), Color(red: 0.68, green: 0.52, blue: 0.40),
    ]
    /// Same input always gets the same colour across launches.
    static func pick(_ key: String) -> Color { all[key.unicodeScalars.reduce(0) { $0 &+ Int($1.value) } % all.count] }
}

struct NotchView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var state: NotchState
    let controller: NotchController
    @State private var hoveredID: String?
    @AppStorage("notchQuickReply") private var quickReplyEnabled = true
    @AppStorage("autoArchiveVerificationCodes") private var autoArchiveVerificationCodes = true
    @AppStorage("ackmail.appLanguage") private var appLanguage = "system"
    @State private var replyText = ""
    @State private var replyError: String?
    @State private var replySent = false
    @State private var dropTargeted = false
    @FocusState private var replyFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Notch Macs get black flush with the hardware notch. Other Macs get a dark floating panel.
    private var onNotch: Bool { controller.notchWidth > 0 }

    var body: some View {
        let expanded = state.expanded
        VStack(spacing: 0) {
            if onNotch { notchBar }
            if let notification = state.notification {
                notificationCard(notification)
                    .id(notification.message?.id ?? "test-notification")
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if expanded {
                panel.transition(.opacity.combined(with: .scale(scale: 0.97, anchor: .top)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .modifier(Chrome(onNotch: onNotch, expanded: expanded || state.notification != nil))
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color(red: 0.60, green: 0.48, blue: 1), style: StrokeStyle(lineWidth: 2, dash: [7, 4]))
                    .padding(5)
                    .overlay(alignment: .bottom) {
                        Text("Drop to compose")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Color(red: 0.35, green: 0.20, blue: 0.74), in: Capsule())
                            .padding(.bottom, 10)
                    }
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted, perform: acceptDroppedFiles)
        .preferredColorScheme(.dark)
        .environment(\.locale, AppLanguage.locale(for: appLanguage))
        .environment(\.layoutDirection, (appLanguage == "ar" || (appLanguage == "system" && Locale.current.language.languageCode?.identifier == "ar")) ? .rightToLeft : .leftToRight)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: expanded)
        .animation(.easeOut(duration: 0.2), value: state.notification != nil)
    }

    private func notificationCard(_ notification: NotchNotification) -> some View {
        VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 10) {
            Button { controller.openMain(notification.message) } label: {
                HStack(spacing: 11) {
                Group {
                    if let message = notification.message {
                        MailAvatar(name: notification.sender, email: message.fromAddr, size: 40)
                    } else {
                        BrandLogo(size: 36)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(notification.sender).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(notification.subject.isEmpty ? "(No subject)" : notification.subject)
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.67)).lineLimit(1)
                }
                Spacer(minLength: 4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(notification.message == nil ? "Open AckMail" : "Open this email")
            if notification.message != nil, !state.replying {
                Button {
                    if state.previewing { controller.backToNotification() }
                    else { controller.beginNotificationPreview() }
                } label: {
                    Image(systemName: state.previewing ? "chevron.up" : "eye")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 28, height: 30)
                        .background(Color.white.opacity(state.previewing ? 0.2 : 0.1), in: Circle())
                }
                .buttonStyle(.plain)
                .help(state.previewing ? "Back to notification" : "Preview mail without marking it read")
                .accessibilityLabel(state.previewing ? "Back to notification" : "Preview mail without marking it read")
            }
            if let code = notification.code {
                NotchCodeButton(code: code) {
                    if autoArchiveVerificationCodes, let message = notification.message {
                        controller.archiveUsedCodeMessage(message)
                    }
                }
                    .id(code + (notification.message?.id ?? "sample"))
            }
            if let message = notification.message, notification.code == nil, !state.replying {
                Menu {
                    Button("For 1 hour") { controller.snoozeFromNotification(message, until: Date().addingTimeInterval(3_600)) }
                    Button("Until tomorrow") {
                        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86_400)
                        let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
                        controller.snoozeFromNotification(message, until: morning)
                    }
                } label: {
                    Image(systemName: "clock")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.1), in: Circle())
                }
                .menuStyle(.borderlessButton)
                .help("Snooze this email")
                .accessibilityLabel("Snooze this email")
            }
            if quickReplyEnabled, notification.code == nil, notification.message != nil, !state.replying {
                Button {
                    replyText = ""; replyError = nil; replySent = false
                    controller.beginNotificationReply()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { replyFocused = true }
                } label: {
                    Image(systemName: "arrowshape.turn.up.left.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.1), in: Circle())
                }.buttonStyle(.plain).help("Reply to this email").accessibilityLabel("Reply to this email")
            }
        }
        .frame(height: 60)
        if state.previewing, let message = notification.message {
            mailPreview(message)
        }
        if state.replying, let message = notification.message {
            if replySent {
                Label("Reply sent", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.green)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)))
            } else {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $replyText)
                        .font(.system(size: 12)).scrollContentBackground(.hidden)
                        .focused($replyFocused).disabled(state.sending)
                        .frame(height: 68).padding(5)
                        .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    if replyText.isEmpty {
                        Text("Write a reply…").font(.system(size: 12)).foregroundStyle(.white.opacity(0.42))
                            .padding(.top, 7).padding(.leading, 10).allowsHitTesting(false)
                    }
                }
                if let replyError { Text(replyError).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(2) }
                HStack {
                    Button("Close") { controller.closeNotificationReply() }.disabled(state.sending)
                    Spacer()
                    Button {
                        let text = replyText
                        replyError = nil
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { state.sending = true }
                        Task {
                            do {
                                try await model.quickReply(message, text: text)
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { replySent = true }
                                controller.notificationReplySent()
                            } catch {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { state.sending = false }
                                replyError = "Could not confirm delivery. Check Sent before retrying: \(error.localizedDescription)"
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if state.sending { ProgressView().controlSize(.small) }
                            else { Image(systemName: "paperplane.fill") }
                            Text(LocalizedStringKey(state.sending ? "Sending…" : "Send reply"))
                        }
                    }
                    .disabled(state.sending || replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }.font(.system(size: 11, weight: .medium))
            }
        }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func mailPreview(_ message: MailMessage) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider().overlay(Color.white.opacity(0.1))
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: message.subject.isEmpty ? "(No subject)" : message.subject)
                        .font(.system(size: 15, weight: .semibold)).lineLimit(3)
                        .textSelection(.enabled)
                    Text(verbatim: message.fromAddr)
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                        .textSelection(.enabled)
                }
                Spacer(minLength: 8)
                Button { controller.dismissPeek() } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(Color.white.opacity(0.08), in: Circle())
                }.buttonStyle(.plain).help("Close preview").accessibilityLabel("Close preview")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if state.previewLoading {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Loading message…").font(.system(size: 12)).foregroundStyle(.secondary)
                        }.padding(.vertical, 16)
                    } else if let error = state.previewError {
                        Text(verbatim: error).font(.system(size: 12)).foregroundStyle(.orange)
                        Button("Try again") { controller.beginNotificationPreview() }.font(.system(size: 12))
                    } else if let content = state.previewContent {
                        Text(verbatim: content.text.isEmpty ? AppLanguage.text("This message has no readable text.") : content.text)
                            .font(.system(size: 12.5)).lineSpacing(4)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if content.truncated {
                            Text("Long message: open in AckMail to read the rest.")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        if content.attachmentCount > 0 {
                            Label("Attachments available in AckMail", systemImage: "paperclip")
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            Divider().overlay(Color.white.opacity(0.1))
            HStack {
                Text("Doesn’t mark as read").font(.system(size: 10)).foregroundStyle(.secondary)
                Spacer()
                Button("Open in AckMail") { controller.openMain(message) }
                    .font(.system(size: 11, weight: .semibold))
            }
        }.padding(.bottom, 4)
    }

    // MARK: notch bar (the row that sits in the menu bar)
    private var notchBar: some View {
        HStack(spacing: 0) {
            Image(systemName: "envelope.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
            Color.clear.frame(width: controller.notchWidth)
            HStack {
                Spacer(minLength: 0)
                if model.totalUnread > 0 {
                    Text("\(model.totalUnread)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 1)
                        .background(.white.opacity(0.92), in: Capsule())
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.trailing, 14)
        }
        .frame(height: controller.notchHeight)
    }

    // MARK: expanded panel
    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            content
            footer
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Inbox").font(.system(size: 17, weight: .bold))
                Text(model.totalUnread == 0 ? "All caught up" : "\(model.totalUnread) unread")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            IconButton(symbol: "arrow.clockwise", help: "Refresh") { Task { await model.refresh() } }
            IconButton(symbol: "square.and.pencil", help: "Compose") { model.compose(); controller.openMain() }
                .disabled(model.accounts.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.top, onNotch ? 12 : 14)
        .padding(.bottom, 10)
    }

    @ViewBuilder private var content: some View {
        let peek = model.peek.flatMap { model.message($0.id) ?? $0 }
        let items = Array(((peek.map { [$0] } ?? []) + model.popoverUnread.filter { $0.id != peek?.id }).prefix(4))
        if model.accounts.isEmpty {
            emptyState(symbol: "person.crop.circle.badge.plus", title: "No accounts yet", detail: "Add one in AckMail to see mail here.")
        } else if items.isEmpty {
            emptyState(symbol: "checkmark.circle", title: "All caught up", detail: nil)
        } else {
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(items) { row($0) }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func emptyState(symbol: String, title: String, detail: String?) -> some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(LocalizedStringKey(title)).font(.system(size: 13, weight: .medium))
            if let detail { Text(LocalizedStringKey(detail)).font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private func row(_ m: MailMessage) -> some View {
        let hovered = hoveredID == m.id
        let account = model.account(m.accountID)
        return HStack(spacing: 0) {
        Button { controller.openMain(m) } label: {
            HStack(alignment: .top, spacing: 10) {
                Avatar(name: m.sender)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(m.sender)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 6)
                        Text(shortDate(m.date))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    HStack(spacing: 6) {
                        if let account { AccountTag(title: account.preset.title, key: account.email) }
                        Text(m.subject)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.9))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hovered ? Color.white.opacity(0.08) : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        Button { controller.previewMessage(m) } label: {
            Image(systemName: "eye").font(.system(size: 12))
                .foregroundStyle(.secondary).frame(width: 28, height: 32)
        }
        .buttonStyle(.plain)
        .help("Preview mail without marking it read")
        .accessibilityLabel("Preview email from \(m.sender)")
        }
        .onHover { inside in
            if inside { hoveredID = m.id } else if hoveredID == m.id { hoveredID = nil }
        }
        .animation(.easeOut(duration: 0.12), value: hovered)
    }

    private var footer: some View {
        HStack {
            Button { controller.openMain() } label: {
                Label("Open Inbox", systemImage: "tray.full")
                    .font(.system(size: 12, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            Spacer()
            Label("Drop files to compose", systemImage: "paperclip")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) }
    }

    private func acceptDroppedFiles(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let lock = NSLock()
        var loaded: [URL] = []
        var remaining = providers.count
        for provider in providers {
            let _ = provider.loadObject(ofClass: URL.self) { object, _ in
                if let url = object, url.isFileURL {
                    lock.lock(); loaded.append(url); lock.unlock()
                }
                lock.lock(); remaining -= 1
                let done = remaining == 0
                let files = done ? loaded : []
                lock.unlock()
                guard done else { return }
                DispatchQueue.main.async {
                    guard !files.isEmpty else { return }
                    model.compose()
                    model.onOpenMain?()
                    for url in files {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        do {
                            let bytes = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? AttachmentPolicy.maxBytes + 1
                            try AttachmentPolicy.validateSizes(model.draft.attachments.map { $0.data.count } + [bytes])
                            let attachment = OutgoingAttachment(name: url.lastPathComponent, data: try Data(contentsOf: url))
                            let proposed = model.draft.attachments + [attachment]
                            try AttachmentPolicy.validate(proposed)
                            model.draft.attachments = proposed
                            model.draftError = nil
                        } catch { model.draftError = error.localizedDescription }
                    }
                }
            }
        }
        return true
    }
}

private struct NotchCodeButton: View {
    let code: String
    var onCopy: () -> Void = {}
    @State private var hovered = false
    @State private var copied = false

    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            if NSPasteboard.general.setString(code, forType: .string) { copied = true; onCopy() }
        } label: {
            HStack(spacing: 9) {
                Text(code)
                    .font(.system(size: 19, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 30, height: 30)
                    .background(Color.white.opacity(hovered ? 0.22 : 0.14), in: Circle())
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.14), value: hovered)
        .help("Copy verification code")
        .accessibilityLabel(copied ? "Code copied" : "Copy verification code \(code)")
    }
}

/// Background and corner shape: black, flush with the notch, on notched Macs; dark panel elsewhere.
private struct Chrome: ViewModifier {
    let onNotch: Bool
    let expanded: Bool
    func body(content: Content) -> some View {
        if onNotch {
            content.background(
                Color.black,
                in: UnevenRoundedRectangle(bottomLeadingRadius: expanded ? 22 : 10, bottomTrailingRadius: expanded ? 22 : 10, style: .continuous)
            )
        } else {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            content
                .background(Color(white: 0.035), in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
                .clipShape(shape)
        }
    }
}

/// Flat coloured initial circle with an unread dot, as in Bloop's list.
private struct Avatar: View {
    let name: String
    var body: some View {
        let initial = String(name.first.map(String.init) ?? "?").uppercased()
        Text(initial)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 32, height: 32)
            .background(Tint.pick(name), in: Circle())
            .overlay(alignment: .topLeading) {
                Circle().fill(Color(red: 0.26, green: 0.52, blue: 1.0))
                    .frame(width: 9, height: 9)
                    .overlay(Circle().stroke(Color(white: 0.11), lineWidth: 2))
                    .offset(x: -3, y: -2)
            }
    }
}

/// Small coloured label naming the account, like Bloop's "Clients" tag.
struct AccountTag: View {
    let title: String
    let key: String
    var body: some View {
        let c = Tint.pick(key)
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(c)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(c.opacity(0.18), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

/// Round header button, matching the toolbar icons in Bloop.
struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(hovering && enabled ? 0.16 : 0.08)))
                .opacity(enabled ? 1 : 0.35)
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
    }
}
