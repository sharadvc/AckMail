import AppKit
import Carbon.HIToolbox
import SwiftUI
import Combine
import Network
import UserNotifications

@MainActor
final class MailNotificationCenter: NSObject, @preconcurrency UNUserNotificationCenterDelegate {
    static let shared = MailNotificationCenter()
    static let enabledKey = "osNotificationsEnabled"
    private weak var model: AppModel?
    private var openMain: (() -> Void)?
    private var configured = false

    static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    func configure(model: AppModel, openMain: @escaping () -> Void) {
        self.model = model
        self.openMain = openMain
        guard Self.isAvailable, !configured else { return }
        configured = true
        UNUserNotificationCenter.current().delegate = self
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        guard Self.isAvailable else { return .notDetermined }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus
    }

    func requestAuthorization() async -> Bool {
        guard Self.isAvailable else { return false }
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func deliver(message: MailMessage) {
        guard Self.isAvailable, UserDefaults.standard.bool(forKey: Self.enabledKey) else { return }
        let content = UNMutableNotificationContent()
        content.title = message.sender.isEmpty ? message.fromAddr : message.sender
        content.subtitle = message.subject.isEmpty ? "(No subject)" : message.subject
        let snippet = message.preview.trimmingCharacters(in: .whitespacesAndNewlines)
        if !snippet.isEmpty { content.body = String(snippet.prefix(180)) }
        content.sound = .default
        content.userInfo = ["messageID": message.id]
        let req = UNNotificationRequest(identifier: "ackmail-\(message.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req) { _ in }
    }

    func deliverTestAlert() async -> String {
        guard Self.isAvailable else { return "Available when running the installed AckMail.app bundle." }
        let granted = await requestAuthorization()
        guard granted else { return "Notifications are blocked in macOS System Settings → Notifications → AckMail." }
        let content = UNMutableNotificationContent()
        content.title = "AckMail"
        content.subtitle = "Notification Center alerts are active"
        content.body = "New mail alerts will appear here and open directly in AckMail."
        content.sound = .default
        let req = UNNotificationRequest(identifier: "ackmail-test-\(UUID().uuidString)", content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(req)
            return "Test notification sent."
        } catch {
            return error.localizedDescription
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        openMain?()
        if let id = response.notification.request.content.userInfo["messageID"] as? String,
           let model,
           let message = model.message(withID: id) {
            model.open(message)
        }
    }
}

private final class MenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private static let minimumWindowSize = NSSize(width: 900, height: 560)
    let model: AppModel
    private var restoreError: String?
    override init() {
        do { try BackupRestore.applyPending() }
        catch {
            let failure = (error as? StorageFailure) ?? StorageFailure(.backupRestore, error: error)
            StorageDiagnostics.record(failure)
            restoreError = failure.localizedDescription
        }
        model = AppModel()
        super.init()
    }
    var item: NSStatusItem?
    var window: NSWindow?
    var notch: NotchController?
    private var menuPanel: MenuBarPanel?
    private var menuGlobalClickMonitor: Any?
    private var menuLocalClickMonitor: Any?
    var hotKey: HotKey?
    var bag = Set<AnyCancellable>()
    private var accountShortcutMonitor: Any?
    private var titlebarZoomMonitor: Any?
    private var savedUnzoomedFrame: NSRect?
    private var didPrepareForLaunch = false
    private let networkMonitor = NWPathMonitor()
    private var networkFingerprint: String?
    private var wakeObserver: Any?


    func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize {
        NSSize(
            width: max(frameSize.width, Self.minimumWindowSize.width),
            height: max(frameSize.height, Self.minimumWindowSize.height)
        )
    }

    func windowWillUseStandardFrame(_ sender: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        sender.screen?.visibleFrame ?? newFrame
    }

    private func toggleMaximizeWindow(_ w: NSWindow) {
        guard !w.styleMask.contains(.fullScreen),
              let visible = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        let frame = w.frame
        let isAlreadyMaximized = abs(frame.minX - visible.minX) <= 2
            && abs(frame.minY - visible.minY) <= 2
            && abs(frame.width - visible.width) <= 2
            && abs(frame.height - visible.height) <= 2
        if isAlreadyMaximized, var restore = savedUnzoomedFrame {
            restore.size.width = max(restore.size.width, Self.minimumWindowSize.width)
            restore.size.height = max(restore.size.height, Self.minimumWindowSize.height)
            savedUnzoomedFrame = nil
            w.setFrame(restore, display: true, animate: true)
        } else {
            savedUnzoomedFrame = frame
            w.setFrame(visible, display: true, animate: true)
        }
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        PerfTelemetry.shared.startHitchMonitorIfRequested()
        prepareForLaunch()
        show()
        if let restoreError {
            let alert = NSAlert()
            alert.messageText = "Backup could not be restored"
            alert.informativeText = restoreError
            alert.runModal()
        }
    }

    func prepareForLaunch() {
        guard !didPrepareForLaunch else { return }
        didPrepareForLaunch = true
        installMainMenu()
        NotificationCenter.default.publisher(for: AppLanguage.didChange)
            .sink { [weak self] _ in self?.installMainMenu() }.store(in: &bag)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item?.button?.target = self
        item?.button?.action = #selector(toggle)
        item?.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // A normal resizable window, so every section can be made bigger or smaller.
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1280, height: 800),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "AckMail"
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.titlebarSeparatorStyle = .none
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let hosting = NSHostingController(rootView: MainView(model: model))
        hosting.sizingOptions = []
        w.contentViewController = hosting
        // Set minSize/contentMinSize AFTER attaching contentViewController because AppKit
        // overwrites them from the hosting controller's intrinsic size (0x0 with sizingOptions=[]).
        w.contentMinSize = Self.minimumWindowSize
        w.minSize = Self.minimumWindowSize
        w.delegate = self
        if !w.setFrameUsingName("AckMailMain") { w.center() }
        if w.frame.width < Self.minimumWindowSize.width || w.frame.height < Self.minimumWindowSize.height {
            var frame = w.frame
            frame.size.width = max(frame.size.width, Self.minimumWindowSize.width)
            frame.size.height = max(frame.size.height, Self.minimumWindowSize.height)
            w.setFrame(frame, display: false)
        }
        w.setFrameAutosaveName("AckMailMain")
        window = w

        model.onOpenMain = { [weak self] in self?.show() }
        MailNotificationCenter.shared.configure(model: model) { [weak self] in self?.show() }
        model.$peek
            .compactMap { $0 }
            .sink { message in
                MailNotificationCenter.shared.deliver(message: message)
            }
            .store(in: &bag)
        let n = NotchController(model: model)
        model.onTestNotch = { [weak n] in n?.testNotification() }
        n.anchor = { [weak self] in self?.item?.button?.window?.frame }
        n.onExpand = { [weak self] in self?.closeMenuPopover() }
        notch = n
        // ⌥⌘N: show or hide the notch from anywhere.
        hotKey = HotKey(keyCode: UInt32(kVK_ANSI_N), modifiers: UInt32(cmdKey | optionKey)) { [weak self] in
            self?.notch?.toggleFromKeyboard()
        }
        accountShortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
               event.keyCode == UInt16(kVK_ANSI_K), let self {
                self.model.commandPaletteOpen = true
                return nil
            }
            if event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
               event.keyCode == UInt16(kVK_ANSI_Z), let self, self.model.pendingSendID != nil,
               !(NSApp.keyWindow?.firstResponder is NSTextView), !(NSApp.keyWindow?.firstResponder is NSTextField) {
                self.model.undoSend()
                return nil
            }
            guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command,
                  let self,
                  !(NSApp.keyWindow?.firstResponder is NSTextView),
                  !(NSApp.keyWindow?.firstResponder is NSTextField) else { return event }
            let slotByKeyCode: [UInt16: Int] = [18: 0, 19: 1, 20: 2, 21: 3, 23: 4, 22: 5, 26: 6, 28: 7, 25: 8]
            guard let slot = slotByKeyCode[event.keyCode], self.model.accounts.indices.contains(slot) else { return event }
            self.model.filter = self.model.accounts[slot].id
            self.model.show(.inbox)
            return nil
        }
        titlebarZoomMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            guard let self, let w = self.window, event.window === w, event.clickCount == 2,
                  !w.styleMask.contains(.fullScreen) else { return event }
            let loc = event.locationInWindow
            let inUpperStrip = loc.y >= w.frame.height - 44 && loc.x >= 76
            guard inUpperStrip else { return event }
            var hit: NSView? = w.contentView?.hitTest(loc)
            while let view = hit {
                if view is NSControl || view is NSTextView { return event }
                hit = view.superview
            }
            self.toggleMaximizeWindow(w)
            return nil
        }
        model.$unseen.sink { [weak self] _ in DispatchQueue.main.async { self?.updateIcon() } }.store(in: &bag)
        updateIcon()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.model.catchUpAfterInterruption() }
        }
        networkMonitor.pathUpdateHandler = { [weak self] path in
            let fingerprint = "\(path.status)|" + path.availableInterfaces.filter { path.usesInterfaceType($0.type) }.map(\.name).sorted().joined(separator: ",")
            let connected = path.status == .satisfied
            Task { @MainActor in
                guard let self else { return }
                let previous = self.networkFingerprint
                self.networkFingerprint = fingerprint
                self.model.setNetworkAvailability(connected)
                if connected, let previous, previous != fingerprint { await self.model.catchUpAfterInterruption() }
            }
        }
        networkMonitor.start(queue: DispatchQueue(label: "com.sharad.boop.connectivity", qos: .utility))
        show()
    }

    @objc private func checkForUpdates() {
        guard let url = ReleaseLinks.releases else { NSSound.beep(); return }
        NSWorkspace.shared.open(url)
    }

    private func installMainMenu() {
        let localized = AppLanguage.text
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "AckMail")
        let settings = appMenu.addItem(withTitle: localized("Settings") + "…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        let updates = appMenu.addItem(withTitle: localized("Check for updates") + "…", action: #selector(checkForUpdates), keyEquivalent: "")
        updates.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: localized("Hide AckMail"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: localized("Hide Others"), action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: localized("Show All"), action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: localized("Quit AckMail"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: localized("File"))
        let compose = fileMenu.addItem(withTitle: localized("New Message"), action: #selector(statusCompose), keyEquivalent: "n")
        compose.target = self
        fileMenu.addItem(withTitle: localized("Close Window"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: localized("Edit"))
        edit.addItem(withTitle: localized("Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: localized("Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: localized("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: localized("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: localized("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: localized("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.flushComposerDraft()
        networkMonitor.cancel()
        if let wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver) }
        if let accountShortcutMonitor { NSEvent.removeMonitor(accountShortcutMonitor) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { show() }
        return true
    }

    func updateIcon() {
        let n = model.totalUnread
        NSApp.dockTile.badgeLabel = n > 0 ? n.formatted() : nil
        let img = NSImage(systemSymbolName: n > 0 ? "envelope.badge.fill" : "envelope", accessibilityDescription: "AckMail")
        img?.isTemplate = true
        item?.button?.image = img
        item?.button?.title = n > 0 ? " \(n)" : ""
    }

    @objc func toggle() {
        guard let button = item?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu(from: button)
            return
        }
        if menuPanel?.isVisible == true { closeMenuPopover() }
        else { openMenuPopover(from: button) }
    }

    private func showStatusMenu(from button: NSStatusBarButton) {
        closeMenuPopover()
        let menu = NSMenu()
        menu.addItem(withTitle: AppLanguage.text("Open AckMail"), action: #selector(statusOpen), keyEquivalent: "")
        menu.addItem(withTitle: AppLanguage.text("Compose…"), action: #selector(statusCompose), keyEquivalent: "n")
        menu.addItem(withTitle: AppLanguage.text("Sync Now"), action: #selector(statusSync), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: AppLanguage.text(model.notchEnabled ? "Hide Notch" : "Show Notch"), action: #selector(statusToggleNotch), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: AppLanguage.text("Quit AckMail"), action: #selector(statusQuit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
    }

    @objc private func statusOpen() { show() }
    @objc private func statusCompose() { model.composeNew(); show() }
    @objc private func openSettings() { model.detail = .settings; show() }
    @objc private func statusSync() { Task { await model.refresh() } }
    @objc private func statusToggleNotch() { notch?.toggleFromKeyboard() }
    @objc private func statusQuit() { NSApp.terminate(nil) }

    private func openMenuPopover(from button: NSStatusBarButton) {
        closeMenuPopover()
        notch?.dismissPeek()
        let screen = button.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let screenHeight = screen.visibleFrame.height
        let panelSize = CGSize(width: 340, height: MenuPopover.preferredHeight(model: model, screenHeight: screenHeight))
        let frame = menuPanelFrame(for: button, size: panelSize, screen: screen)
        let panel = MenuBarPanel(contentRect: frame,
                                 styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isFloatingPanel = true
        // NSPanel defaults to hiding as soon as its app deactivates. This is a
        // non-activating panel, so opening it from another app can immediately
        // count as deactivation. Dismiss explicitly on outside clicks instead.
        panel.hidesOnDeactivate = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isMovable = false
        panel.contentViewController = NSHostingController(rootView: MenuPopover(
            model: model,
            screenHeight: screenHeight,
            openMain: { [weak self] in
                self?.closeMenuPopover()
                self?.show()
            },
            dismiss: { [weak self] in self?.closeMenuPopover() },
            onComposerExpanded: { [weak self] expanded in self?.resizeMenuPopover(composerExpanded: expanded) }
        ))
        menuPanel = panel
        installMenuPopoverClickMonitors()
        panel.makeKeyAndOrderFront(nil)
        Task { await model.refresh() }
    }

    private func installMenuPopoverClickMonitors() {
        let clickMask: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        menuGlobalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: clickMask) { [weak self] event in
            let point = Self.screenPoint(for: event)
            DispatchQueue.main.async { self?.dismissMenuPopoverIfClickedOutside(at: point) }
        }
        menuLocalClickMonitor = NSEvent.addLocalMonitorForEvents(matching: clickMask) { [weak self] event in
            let point = Self.screenPoint(for: event)
            DispatchQueue.main.async { self?.dismissMenuPopoverIfClickedOutside(at: point) }
            return event
        }
    }

    private static func screenPoint(for event: NSEvent) -> NSPoint {
        guard let window = event.window else { return NSEvent.mouseLocation }
        return window.convertPoint(toScreen: event.locationInWindow)
    }

    private func dismissMenuPopoverIfClickedOutside(at point: NSPoint) {
        guard let panel = menuPanel, panel.isVisible, !panel.frame.contains(point) else { return }
        if let button = item?.button, let window = button.window {
            let buttonRect = button.convert(button.bounds, to: nil)
            if window.convertToScreen(buttonRect).contains(point) { return }
        }
        closeMenuPopover()
    }

    private func menuPanelFrame(for button: NSStatusBarButton, size: CGSize, screen: NSScreen) -> NSRect {
        let buttonRect = button.convert(button.bounds, to: nil)
        let anchor = button.window?.convertToScreen(buttonRect)
            ?? NSRect(x: screen.frame.midX, y: screen.frame.maxY - 24, width: 24, height: 24)
        let visible = screen.visibleFrame.insetBy(dx: 8, dy: 8)
        let x = min(max(anchor.midX - size.width / 2, visible.minX), visible.maxX - size.width)
        let y = min(max(anchor.minY - size.height - 4, visible.minY), visible.maxY - size.height)
        return NSRect(origin: NSPoint(x: x, y: y), size: size)
    }

    private func resizeMenuPopover(composerExpanded: Bool) {
        guard let panel = menuPanel, let button = item?.button else { return }
        let screen = button.window?.screen ?? NSScreen.main ?? NSScreen.screens[0]
        let size = CGSize(width: 340, height: MenuPopover.preferredHeight(
            model: model, screenHeight: screen.visibleFrame.height, composerExpanded: composerExpanded
        ))
        panel.setFrame(menuPanelFrame(for: button, size: size, screen: screen), display: true, animate: true)
    }

    private func closeMenuPopover() {
        if let menuGlobalClickMonitor { NSEvent.removeMonitor(menuGlobalClickMonitor) }
        if let menuLocalClickMonitor { NSEvent.removeMonitor(menuLocalClickMonitor) }
        menuGlobalClickMonitor = nil
        menuLocalClickMonitor = nil
        menuPanel?.orderOut(nil)
        menuPanel = nil
    }

    func show() {
        guard let w = window else { return }
        NSApp.activate(ignoringOtherApps: true)
        w.orderFrontRegardless()
        w.makeKeyAndOrderFront(nil)
        Task { await model.refresh() }
    }
}

@main
enum Main {
    @MainActor private static var mcpServer: MCPServer?
    // NSApplication.delegate is weak; retain it through the run loop in release builds.
    @MainActor private static var appDelegate: AppDelegate?

    static func main() {
        if CommandLine.arguments.contains("--bench") {
            Task { @MainActor in
                do { try await AppModel.runSyntheticBenchmark(); exit(0) }
                catch { print("Benchmark failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--backuptest") {
            MainActor.assumeIsolated {
                do { try BackupRestore.selfTest(); print("Backup validation and restore OK") }
                catch { print("Backup test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            return
        }
        if CommandLine.arguments.contains("--selftest") { SelfTest.run(); return }
        if CommandLine.arguments.contains("--labeldump") { LabelDump.run(); return }
        if CommandLine.arguments.contains("--perftest") {
            do { try PerfTelemetry.selfTest(); print("PerfTelemetry & AIUsageTracker OK") }
            catch { print("Perf test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--ftstest") {
            do { try LocalSearchIndex.selfTest() }
            catch { print("FTS test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--phase2test") {
            do { try Assistant.phase2SelfTest() }
            catch { print("Phase 2 test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--phase3test") {
            do { try ProactiveInboxEngine.selfTest() }
            catch { print("Phase 3 test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--phase4test") {
            do { try AutonomyEngineTests.selfTest() }
            catch { print("Phase 4 test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--phase5test") {
            do { try VoiceAndMemoryStore.selfTest() }
            catch { print("Phase 5 test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--phase6test") {
            do { try AttachmentsAndCalendarTests.selfTest() }
            catch { print("Phase 6 test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--phase7test") {
            do { try SecurityHardeningTests.selfTest() }
            catch { print("Phase 7 test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--richreplytest") {
            do { try RichReplyLayoutTest.run() } catch { print("Reply test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            return
        }
        if CommandLine.arguments.contains("--featuretest") { SelfTest.featureTest(); return }
        if CommandLine.arguments.contains("--summarytest") {
            Task { @MainActor in await SelfTest.summaryTest(); exit(0) }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--queuetest") {
            Task { @MainActor in await SelfTest.queueTest(); exit(0) }
            dispatchMain()
        }
        #if DEBUG
        if CommandLine.arguments.contains("--ackai-eval-selftest") {
            Task { @MainActor in
                do { try await AssistantLiveEvals.selfTest(); exit(0) }
                catch { print("Eval pipeline failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if let index = CommandLine.arguments.firstIndex(of: "--ackai-provider-consent") {
            guard CommandLine.arguments.count > index + 1,
                  let engine = Assistant.Engine(rawValue: CommandLine.arguments[index + 1]) else { print("A valid provider is required."); exit(2) }
            AIConsentStore.grantConsent(for: engine)
            print("Explicit provider consent saved for \(engine.rawValue)"); return
        }
        if CommandLine.arguments.contains("--ackai-live-status") { AssistantBenchmark.liveStatus(); return }
        if let index = CommandLine.arguments.firstIndex(where: { ["--ackai-bench", "--ackai-search-bench"].contains($0) }) {
            guard CommandLine.arguments.count > index + 3 else { print("Usage: --ackai-bench N PORT OUTPUT.json"); exit(2) }
            let count = Int(CommandLine.arguments[index + 1]) ?? 0
            let port = Int(CommandLine.arguments[index + 2]) ?? 0
            let output = URL(fileURLWithPath: CommandLine.arguments[index + 3])
            Task { @MainActor in
                do {
                    if CommandLine.arguments[index] == "--ackai-search-bench" { try await AssistantBenchmark.search(count: count, port: port, output: output) }
                    else { try await AssistantBenchmark.run(count: count, port: port, output: output) }
                    exit(0)
                }
                catch { print("Benchmark failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        #endif
        if let index = CommandLine.arguments.firstIndex(of: "--assistantoutcometest") {
            guard CommandLine.arguments.count > index + 1, let port = Int(CommandLine.arguments[index + 1]) else { exit(2) }
            Task { @MainActor in
                do { try await AssistantOutcomeVerification.run(port: port); exit(0) }
                catch { print("Outcome fixture failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if let index = CommandLine.arguments.firstIndex(of:"--nativetooltest") {
            guard CommandLine.arguments.count > index + 1, let port = Int(CommandLine.arguments[index + 1]), (1024...65535).contains(port) else { exit(2) }
            Task { @MainActor in
                do { try await AssistantNativeWorkflowVerification.run(port:port); exit(0) }
                catch { print("Native workflow test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--agentworkflowtest") {
            Task { @MainActor in
                do { try await AssistantWorkflowVerification.run(); exit(0) }
                catch { print("Agent workflow fixture failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--reviewtest") {
            Task { @MainActor in await SelfTest.reviewTest(); exit(0) }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--modeltest") {
            Task { @MainActor in await SelfTest.modelTest(); exit(0) }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--historytest") { MainActor.assumeIsolated { SelfTest.historyTest() }; return }
        if CommandLine.arguments.contains("--chatcancellationtest") {
            Task { @MainActor in
                do { try await ChatModel.cancellationSelfTest(); exit(0) }
                catch { print("Cancellation test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if let index = CommandLine.arguments.firstIndex(of: "--oauthtimeouttest"), CommandLine.arguments.count > index + 1 {
            do { try OAuth.testPost(CommandLine.arguments[index + 1], timeout: 0.3); print("OAuth timeout unexpectedly succeeded"); exit(1) }
            catch {
                guard error.localizedDescription.localizedCaseInsensitiveContains("timed out") else { print("OAuth timeout test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
                print("OAuth request timeout is bounded")
                exit(0)
            }
        }
        if let index = CommandLine.arguments.firstIndex(where: { $0 == "--oauthredirecttest" || $0 == "--oauthrevokedtest" }),
           CommandLine.arguments.count > index + 1 {
            let expected = CommandLine.arguments[index] == "--oauthrevokedtest" ? "Reconnect this account in Settings." : "HTTP 307"
            do { try OAuth.testPost(CommandLine.arguments[index + 1]); print("OAuth request unexpectedly succeeded"); exit(1) }
            catch {
                guard error.localizedDescription.contains(expected) else { print("OAuth test returned an unexpected error"); exit(1) }
                print("OAuth returned expected diagnostic: \(expected)")
                exit(0)
            }
        }
        if let index = CommandLine.arguments.firstIndex(of: "--clitest"), CommandLine.arguments.count > index + 1 {
            let executable = CommandLine.arguments[index + 1]
            Task {
                do { try await SelfTest.cliCancellationTest(executable: executable); exit(0) }
                catch { print("CLI test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if let index = CommandLine.arguments.firstIndex(of: "--acptest"), CommandLine.arguments.count > index + 1 {
            let executable = CommandLine.arguments[index + 1]
            Task {
                do { try await SelfTest.acpTest(executable: executable); exit(0) }
                catch { print("ACP test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--geminilivetest") {
            Task {
                do {
                    guard let executable = Assistant.path(for: .gemini) else { throw MailError("Gemini ACP is not installed.") }
                    let reply = try await GeminiACPClient.shared.runPrompt(
                        "Reply with exactly ACKMAIL_TEST and nothing else.", model: nil, timeout: 45,
                        executable: executable, environment: ProcessInfo.processInfo.environment, onToken: nil)
                    if AssistantProviderNotice.isFailureResponse(reply) { throw MailError(AssistantProviderNotice.parse(reply).message) }
                    guard reply.trimmingCharacters(in: .whitespacesAndNewlines) == "ACKMAIL_TEST" else { throw MailError("Unexpected response to the synthetic prompt.") }
                    GeminiACPClient.shared.shutdown()
                    print("Live Gemini ACP synthetic prompt OK")
                    exit(0)
                } catch { print("Live Gemini ACP test failed: \(PrivacySafeDiagnostic.error(error))"); exit(1) }
            }
            dispatchMain()
        }
        if CommandLine.arguments.contains("--geminimodeltest") {
            Task {
                let result = await Assistant.discoverGeminiModels()
                print("Gemini models: \(result.models.joined(separator: ", "))")
                print(result.note)
                exit(0)
            }
            dispatchMain()
        }
        if let index = CommandLine.arguments.firstIndex(of: "--phase0b-model-test"), CommandLine.arguments.count > index + 4 {
            let values = Array(CommandLine.arguments[(index + 1)...])
            Task { @MainActor in await SelfTest.phase0bModelTest(values); exit(0) }
            dispatchMain()
        }
        if let index = CommandLine.arguments.firstIndex(of: "--phase0b-capability-test"), CommandLine.arguments.count > index + 1,
           let port = Int(CommandLine.arguments[index + 1]) {
            SelfTest.phase0bCapabilityTest(port: port); return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--phase0b-old-flag"), CommandLine.arguments.count > index + 2,
           let port = Int(CommandLine.arguments[index + 1]), let count = UInt32(CommandLine.arguments[index + 2]) {
            SelfTest.phase0bOldFlag(port: port, count: count); return
        }
        if CommandLine.arguments.contains("--idletest") { SelfTest.idleTest(); return }
        if CommandLine.arguments.contains("--backfillbench") { SelfTest.backfillBenchmark(); return }
        if CommandLine.arguments.contains("--backfilltest") { SelfTest.backfillTest(); return }
        if CommandLine.arguments.contains("--coretest") { SelfTest.coreTest(); return }
        if CommandLine.arguments.contains("--synctest") { SelfTest.syncTest(); return }
        if CommandLine.arguments.contains("--mcp") {
            MCPWriteAccessPolicy.restrictLaunchPreferences()
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            MainActor.assumeIsolated {
                mcpServer = MCPServer()
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { mcpServer?.start() }
            }
            app.run()
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let d = MainActor.assumeIsolated { AppDelegate() }
        appDelegate = d
        app.delegate = d
        MainActor.assumeIsolated { d.prepareForLaunch() }
        DispatchQueue.main.async { d.show() }
        app.run()
    }
}
