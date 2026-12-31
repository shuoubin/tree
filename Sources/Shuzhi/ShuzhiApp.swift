import AppKit
import SwiftUI
import Combine
import ShuzhiCore

@MainActor
private enum AppRuntime {
    static var delegate: AppDelegate?
}

@main
struct ShuzhiApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        AppRuntime.delegate = delegate
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let store: AppStore
    let commands = AppCommands()
    private let notifications = NotificationService.shared

    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var topTabController: TopTabController?
    private var statusVisibilityReady = false
    /// True when the full text status item got evicted behind the MacBook notch,
    /// so we shrink `NSStatusItem` to icon-only before falling back to `TopTabPanel`.
    private var statusItemAutoCompacted = false
    private var lastRenderedStatusTitle: String?
    private var lastRenderedStatusPaused: Bool?
    private var lastRenderedStatusToolTip: String?
    private var statusWatchdogTimer: Timer?
    private var cancellables = Set<AnyCancellable>()
    private var timerActivity: NSObjectProtocol?
    private var terminationConfirmed = false
    private var launchWithoutWindow = false

    override init() {
        let arguments = ProcessInfo.processInfo.arguments
        launchWithoutWindow = arguments.contains("--no-window")

        if let index = arguments.firstIndex(of: "--db-name"), index + 1 < arguments.count {
            store = AppStore(storage: PostgresStore(databaseName: arguments[index + 1]))
        } else {
            store = AppStore(storage: PostgresStore())
        }
        super.init()
    }

    // MARK: Lifecycle

    func applicationWillFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        let desired: NSApplication.ActivationPolicy = store.settings.showDockIcon ? .regular : .accessory
        NSApp.setActivationPolicy(desired)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        setupPopover()
        topTabController = TopTabController(store: store, commands: commands)

        commands.openMainWindow = { [weak self] in
            self?.showMainWindow()
        }
        commands.quitApp = {
            NSApp.terminate(nil)
        }
        commands.togglePopoverFromTopTab = { [weak self] in
            guard let self else { return }
            self.togglePopover(anchor: self.topTabController?.anchorView)
        }

        setupStoreObservation()
        setupSystemChromeObservers()
        setupNotifications()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleNotificationTap),
            name: .shuzhiNotificationTapped,
            object: nil
        )

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.refreshChrome()
            if !self.launchWithoutWindow {
                self.showMainWindow()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.statusVisibilityReady = true
                self?.updateTopTabVisibility(forceReposition: true)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        notifications.refreshAuthorizationStatus()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !terminationConfirmed,
              store.timer.phase == .focus,
              store.timer.endDate != nil else {
            return .terminateNow
        }

        let alert = NSAlert()
        alert.messageText = "这一枝还在生长"
        alert.informativeText = "现在退出，这一轮专注不会被记录。要带着它继续生长吗？"
        alert.addButton(withTitle: "继续专注")
        alert.addButton(withTitle: "仍然退出")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertSecondButtonReturn {
            terminationConfirmed = true
            return .terminateNow
        }
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        statusWatchdogTimer?.invalidate()
        statusWatchdogTimer = nil
        notifications.cancelPending()
        if let activity = timerActivity {
            ProcessInfo.processInfo.endActivity(activity)
            timerActivity = nil
        }
        store.saveNow()
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    // MARK: Menu bar item

    private func setupStatusItem() {
        if let existing = statusItem {
            NSStatusBar.system.removeStatusItem(existing)
            statusItem = nil
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.isVisible = true
        if let button = item.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
            button.imageHugsTitle = true
            button.toolTip = "树枝"
            button.image = makeStatusTreeImage()
        }
        statusItem = item
        lastRenderedStatusTitle = nil
        lastRenderedStatusPaused = nil
        lastRenderedStatusToolTip = nil
        refreshStatusItem(force: true)
    }

    private func makeStatusTreeImage() -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold)
        let image = NSImage(systemSymbolName: "tree", accessibilityDescription: "树枝")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func refreshStatusItem(force: Bool = false) {
        if statusItem == nil || statusItem?.button == nil {
            setupStatusItem()
            return
        }
        guard let item = statusItem, let button = item.button else { return }

        if !item.isVisible {
            item.isVisible = true
        }
        if button.image == nil {
            button.image = makeStatusTreeImage()
        }

        let rawTitle = statusTitle()
        if rawTitle.isEmpty && statusItemAutoCompacted {
            statusItemAutoCompacted = false
        }
        let title = statusItemAutoCompacted ? "" : rawTitle
        let isPaused = store.timer.isPaused
        let tip = statusToolTip()

        if force || title != lastRenderedStatusTitle || isPaused != lastRenderedStatusPaused {
            lastRenderedStatusTitle = title
            lastRenderedStatusPaused = isPaused
            button.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            if title.isEmpty {
                button.title = ""
            } else {
                let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
                let color: NSColor = isPaused ? .secondaryLabelColor : .labelColor
                button.attributedTitle = NSAttributedString(
                    string: title,
                    attributes: [.font: font, .foregroundColor: color]
                )
            }
        }

        if force || tip != lastRenderedStatusToolTip {
            lastRenderedStatusToolTip = tip
            button.toolTip = tip
        }
    }

    private func statusTitle() -> String {
        let settings = store.settings
        let timer = store.timer
        var parts: [String] = []

        switch timer.phase {
        case .idle:
            let todayMins = store.todayFocusSeconds / 60
            // Keep idle status item compact (icon-only) when 0 minutes today so
            // notched MacBook menu bars don't unnecessarily evict the icon.
            if settings.showTodayInMenuBar && todayMins > 0 {
                parts.append("今日 \(todayMins) 分")
            }

        case .focus:
            if settings.showTimerInMenuBar {
                let clock = formatClock(store.displaySeconds)
                parts.append(timer.isPaused ? "已暂停 \(clock)" : clock)
            } else if timer.isPaused {
                parts.append("已暂停")
            }
            if settings.showTaskInMenuBar, let taskTitle = timer.taskTitle, !taskTitle.isEmpty {
                parts.append(clampText(taskTitle, limit: 8))
            }
            if parts.isEmpty {
                parts.append(timer.isPaused ? "已暂停" : "专注中")
            }

        case .shortBreak, .longBreak:
            let label = timer.phase == .longBreak ? "长休息" : "休息"
            if settings.showTimerInMenuBar {
                let clock = formatClock(store.displaySeconds)
                if timer.isPaused {
                    parts.append("已暂停 \(clock)")
                } else if timer.breakReady {
                    parts.append("\(label) \(clock)")
                } else {
                    parts.append("\(label) \(clock)")
                }
            } else {
                parts.append(label)
            }
        }

        return parts.joined(separator: " · ")
    }

    private func statusToolTip() -> String {
        let timer = store.timer
        switch timer.phase {
        case .idle:
            return "树枝 · 今天的专注从一枚种子开始"
        case .focus:
            let state = timer.isPaused ? "已暂停" : "专注中"
            let name = timer.taskTitle.map { " · \($0)" } ?? ""
            return "树枝 · \(state)\(name) · 剩 \(formatClock(store.displaySeconds))"
        case .shortBreak, .longBreak:
            let label = timer.phase == .longBreak ? "长休息" : "休息"
            let state = timer.breakReady ? "准备开始" : (timer.isPaused ? "已暂停" : label)
            return "树枝 · \(state) · 剩 \(formatClock(store.displaySeconds))"
        }
    }

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showStatusMenu()
        } else {
            togglePopover()
        }
    }

    private func showStatusMenu() {
        guard let statusItem, let button = statusItem.button else { return }
        if popover?.isShown == true {
            popover?.performClose(nil)
        }

        let menu = NSMenu()
        menu.autoenablesItems = false

        let openItem = NSMenuItem(title: "打开树枝", action: #selector(menuOpenMain(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(menuOpenSettings(_:)), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let timerItem = NSMenuItem(title: statusMenuTimerTitle(), action: #selector(menuToggleTimer(_:)), keyEquivalent: "")
        timerItem.target = self
        timerItem.isEnabled = statusMenuTimerEnabled()
        menu.addItem(timerItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出树枝", action: #selector(menuQuit(_:)), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    private func statusMenuTimerTitle() -> String {
        let timer = store.timer
        switch timer.phase {
        case .idle:
            if let task = store.selectedTask, !task.isCompleted {
                return "开始专注 · \(clampText(task.title, limit: 10))"
            }
            return "开始专注（先添加任务）"
        case .focus:
            return timer.endDate != nil ? "暂停专注" : "继续专注"
        case .shortBreak, .longBreak:
            if timer.breakReady { return "开始休息" }
            return timer.endDate != nil ? "暂停休息" : "继续休息"
        }
    }

    private func statusMenuTimerEnabled() -> Bool {
        if store.timer.phase == .idle {
            guard let task = store.selectedTask else { return false }
            return !task.isCompleted
        }
        return true
    }

    @objc private func menuOpenMain(_ sender: Any?) {
        commands.showMain(.today)
    }

    @objc private func menuOpenSettings(_ sender: Any?) {
        commands.showMain(.settings)
    }

    @objc private func menuToggleTimer(_ sender: Any?) {
        let timer = store.timer
        if timer.phase == .idle {
            if let task = store.selectedTask, !task.isCompleted {
                _ = store.startFocus(taskID: task.id)
            }
        } else {
            store.togglePause()
        }
    }

    @objc private func menuQuit(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    // MARK: Popover

    private func setupPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = NSSize(width: 372, height: 620)
        let host = NSHostingController(
            rootView: MenuBarView()
                .environmentObject(store)
                .environmentObject(commands)
        )
        host.view.frame = NSRect(x: 0, y: 0, width: 372, height: 620)
        popover.contentViewController = host
        self.popover = popover
    }

    private func togglePopover(anchor: NSView? = nil) {
        guard let popover else { return }
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        guard let view = anchor ?? statusItem?.button else { return }
        // Activating an app normally brings its windows forward. If the main
        // window is currently covered by another app, take it out of the
        // window list for now so clicking the menu bar entry shows only the
        // popover — never the covered main window. It can still be reopened
        // from the popover's window button, the Dock icon, or the app menu.
        if !NSApp.isActive,
           let main = mainWindow,
           main.isVisible,
           !main.isMiniaturized {
            main.orderOut(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    // MARK: Main window

    private static let mainWindowMinSize = NSSize(width: 760, height: 520)
    private static let mainWindowDefaultSize = NSSize(width: 1080, height: 720)

    private func makeMainWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.mainWindowDefaultSize),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "树枝"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.collectionBehavior = [.fullScreenPrimary]
        window.backgroundColor = NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(hex: isDark ? 0x141915 : 0xF6F3EA)
        }
        window.delegate = self

        let host = NSHostingView(
            rootView: MainView()
                .environmentObject(store)
                .environmentObject(commands)
        )
        // Prevent SwiftUI ScrollView / ideal content sizes from overriding
        // NSWindow's minSize or expanding the window off-screen.
        host.sizingOptions = []
        window.contentView = host
        window.minSize = Self.mainWindowMinSize
        window.contentMinSize = Self.mainWindowMinSize

        window.setFrameAutosaveName("ShuzhiMainWindow")
        if !window.setFrameUsingName("ShuzhiMainWindow") {
            window.center()
        }
        clampWindowFrameToVisibleScreen(window)
        return window
    }

    private func showMainWindow() {
        popover?.performClose(nil)
        if mainWindow == nil {
            mainWindow = makeMainWindow()
        }
        if let mainWindow, !mainWindow.styleMask.contains(.fullScreen) {
            clampWindowFrameToVisibleScreen(mainWindow)
        }
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        mainWindow?.deminiaturize(nil)
        mainWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if let mainWindow, !mainWindow.styleMask.contains(.fullScreen) {
            clampWindowFrameToVisibleScreen(mainWindow)
        }
        recoverMenuBarEntryAfterEnvironmentChange()
    }

    /// Ensures a restored window frame never exceeds the current screen's
    /// visible area or hides its resize edges below the Dock / off-screen.
    private func clampWindowFrameToVisibleScreen(_ window: NSWindow) {
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        guard visible.width > 100, visible.height > 100 else { return }

        var frame = window.frame
        let original = frame
        let maxW = visible.width
        let maxH = visible.height
        let minW = min(Self.mainWindowMinSize.width, maxW)
        let minH = min(Self.mainWindowMinSize.height, maxH)

        // If a previous session saved an oversized height/width (e.g. taller
        // than the display), shrink back to a comfortable default margin so
        // all four edges and corners are immediately reachable with the mouse.
        if frame.height > maxH {
            frame.size.height = min(Self.mainWindowDefaultSize.height, max(minH, maxH - 48))
        }
        if frame.width > maxW {
            frame.size.width = min(Self.mainWindowDefaultSize.width, max(minW, maxW - 48))
        }

        frame.size.width = min(max(frame.size.width, minW), maxW)
        frame.size.height = min(max(frame.size.height, minH), maxH)
        frame.origin.x = min(max(frame.origin.x, visible.minX), visible.maxX - frame.size.width)
        frame.origin.y = min(max(frame.origin.y, visible.minY), visible.maxY - frame.size.height)

        if frame != original {
            window.setFrame(frame, display: window.isVisible)
            window.saveFrame(usingName: "ShuzhiMainWindow")
        }
    }

    // MARK: Store observation / chrome

    private func setupStoreObservation() {
        store.eventHandler = { [weak self] event in
            self?.handleStoreEvent(event)
        }

        store.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshChrome()
                }
            }
            .store(in: &cancellables)
    }

    private func refreshChrome() {
        refreshStatusItem()
        applyActivationPolicyIfNeeded()
        updateTopTabVisibility()
        updateTimerActivity()
    }

    /// Prevents macOS App Nap from throttling the countdown while focus or
    /// break is actively running in the background.
    private func updateTimerActivity() {
        if store.timer.isRunning {
            if timerActivity == nil {
                timerActivity = ProcessInfo.processInfo.beginActivity(
                    options: [.userInitiatedAllowingIdleSystemSleep],
                    reason: "树枝专注与休息倒计时"
                )
            }
        } else if let activity = timerActivity {
            ProcessInfo.processInfo.endActivity(activity)
            timerActivity = nil
        }
    }

    // MARK: System sleep/wake, display, space & frontmost-app observers

    private func setupSystemChromeObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            wsCenter.addObserver(
                self,
                selector: #selector(handleSystemChromeWake(_:)),
                name: name,
                object: nil
            )
        }

        wsCenter.addObserver(
            self,
            selector: #selector(handleActiveSpaceChanged(_:)),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )

        wsCenter.addObserver(
            self,
            selector: #selector(handleFrontmostAppChanged(_:)),
            name: NSWorkspace.didActivateApplicationNotification,
            object: nil
        )

        // Sub-second lightweight check (<0.8ms) so entering/exiting in-window
        // video fullscreen or menu-bar auto-hide hides/restores the top entry immediately.
        let watchdog = Timer(timeInterval: 0.8, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.ensureStatusItemHealthy()
                self.updateTopTabVisibility(forceReposition: false)
            }
        }
        RunLoop.main.add(watchdog, forMode: .common)
        statusWatchdogTimer = watchdog
    }

    @objc private func handleSystemChromeWake(_ notification: Notification) {
        recoverMenuBarEntryAfterEnvironmentChange()
    }

    @objc private func handleActiveSpaceChanged(_ notification: Notification) {
        updateTopTabVisibility(forceReposition: true)
        for delay in [0.15, 0.45, 0.9] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.updateTopTabVisibility(forceReposition: true)
            }
        }
    }

    @objc private func handleFrontmostAppChanged(_ notification: Notification) {
        topTabController?.refreshLayoutMode(popoverOpen: popover?.isShown == true, force: true)
        updateTopTabVisibility(forceReposition: false)
    }

    private func recoverMenuBarEntryAfterEnvironmentChange() {
        statusItemAutoCompacted = false
        ensureStatusItemHealthy(recreateIfDetached: true)
        refreshStatusItem(force: true)
        updateTopTabVisibility(forceReposition: true)

        // Re-verify after WindowServer finishes re-laying out the menu bar post-wake.
        for delay in [0.35, 1.2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.ensureStatusItemHealthy(recreateIfDetached: true)
                self.refreshStatusItem(force: true)
                self.updateTopTabVisibility(forceReposition: true)
            }
        }
    }

    private func ensureStatusItemHealthy(recreateIfDetached: Bool = false) {
        if statusItem == nil || statusItem?.button == nil {
            setupStatusItem()
            return
        }
        if statusItem?.isVisible == false {
            statusItem?.isVisible = true
        }
        if recreateIfDetached, statusItem?.button?.window == nil {
            setupStatusItem()
        }
    }

    // MARK: Fallback when the system hides the status item

    private func isStatusItemActuallyVisible() -> Bool {
        guard let item = statusItem, item.isVisible,
              let button = item.button,
              let window = button.window else { return false }
        guard window.isVisible, window.frame.width >= 8 else { return false }
        // macOS marks status item windows pushed under the camera notch or
        // clipped out of the menu bar as non-visible in `occlusionState`.
        if !window.occlusionState.contains(.visible) {
            return false
        }
        guard let screen = window.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return false
        }
        guard window.frame.intersects(screen.frame) else { return false }

        // On notched MacBooks (`auxiliaryTopRightArea` non-nil), status items are
        // ONLY visible when they sit completely to the right of the camera housing.
        if let rightArea = screen.auxiliaryTopRightArea, rightArea.width > 0 {
            return window.frame.minX >= rightArea.minX - 2 && window.frame.maxX <= rightArea.maxX + 4
        }

        return window.frame.minX >= screen.frame.minX && window.frame.maxX <= screen.frame.maxX + 4
    }

    private func updateTopTabVisibility(forceReposition: Bool = false) {
        guard statusVisibilityReady else { return }

        // Hide the fallback menu-bar overlay whenever watching fullscreen video
        // (Fullscreen Space / borderless fullscreen) or when the system menu bar is auto-hidden.
        if let screen = NSScreen.main ?? NSScreen.screens.first,
           TopTabController.isFullscreenOrMenuBarHidden(on: screen) {
            topTabController?.updateVisibility(false)
            return
        }

        let visible = isStatusItemActuallyVisible()

        // Stage 1 self-rescue: if our status item was evicted ONLY because its text
        // ("今日 XX 分" / countdown) made it too wide for the right menu bar, shrink
        // it to the 26pt tree icon first so it can stay in the native right status bar!
        if !visible && !statusItemAutoCompacted && !statusTitle().isEmpty {
            statusItemAutoCompacted = true
            refreshStatusItem(force: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.updateTopTabVisibility(forceReposition: forceReposition)
            }
            return
        }

        let hidden = !visible
        if commands.statusItemHidden != hidden {
            commands.statusItemHidden = hidden
        }
        let shouldShow = hidden && store.settings.showTopTabWhenMenuBarFull
        topTabController?.updateVisibility(shouldShow, forceReposition: forceReposition)
        if shouldShow {
            topTabController?.refreshLayoutMode(popoverOpen: popover?.isShown == true)
        }
        if ProcessInfo.processInfo.environment["SHUZHI_DEBUG_STATUS"] != nil {
            let frame = statusItem?.button?.window?.frame ?? .zero
            fputs("[status] hidden=\(hidden) compacted=\(statusItemAutoCompacted) topTab=\(shouldShow) frame=\(frame)\n", stderr)
        }
    }

    private func applyActivationPolicyIfNeeded() {
        let desired: NSApplication.ActivationPolicy = store.settings.showDockIcon ? .regular : .accessory
        guard NSApp.activationPolicy() != desired else { return }
        NSApp.setActivationPolicy(desired)
        if desired == .regular {
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func handleStoreEvent(_ event: StoreEvent) {
        switch event {
        case .focusCompleted(let taskTitle, let completed, _, let completedBranches, let estimatedBranches):
            guard completed else { return }
            let reachedTarget = estimatedBranches > 0 && completedBranches >= estimatedBranches
            if store.settings.soundEnabled {
                SoundService.shared.play(reachedTarget ? .taskCompleted : .branchCompleted)
            }
            if store.settings.notificationEnabled {
                notifications.deliver(.focusCompleted(
                    taskTitle: taskTitle,
                    completedBranches: completedBranches,
                    estimatedBranches: estimatedBranches
                ))
            }
            if !NSApp.isActive {
                NSApp.requestUserAttention(.informationalRequest)
            }

        case .taskCompleted(let taskTitle):
            if store.settings.soundEnabled {
                SoundService.shared.play(.taskCompleted)
            }
            if store.settings.notificationEnabled {
                notifications.deliver(.taskCompleted(taskTitle: taskTitle))
            }

        case .breakCompleted(let wasLong):
            if store.settings.soundEnabled {
                SoundService.shared.play(.breakCompleted)
            }
            if store.settings.notificationEnabled {
                notifications.deliver(.breakCompleted(wasLong: wasLong))
            }
            if !NSApp.isActive {
                NSApp.requestUserAttention(.informationalRequest)
            }

        default:
            break
        }
    }

    // MARK: Notifications

    private func setupNotifications() {
        notifications.prepareAtLaunch()
    }

    @objc private func handleNotificationTap() {
        showMainWindow()
    }

    // MARK: Main menu

    private func buildMainMenu() {
        let mainMenu = NSMenu()

        // Application menu
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu(title: "树枝")
        appItem.submenu = appMenu

        let aboutItem = NSMenuItem(
            title: "关于树枝",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(aboutItem)
        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(
            title: "隐藏树枝",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hideItem.keyEquivalentModifierMask = [.command]
        appMenu.addItem(hideItem)

        let hideOthersItem = NSMenuItem(
            title: "隐藏其他",
            action: #selector(NSApplication.hideOtherApplications(_:)),
            keyEquivalent: "h"
        )
        hideOthersItem.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(hideOthersItem)

        let showAllItem = NSMenuItem(
            title: "全部显示",
            action: #selector(NSApplication.unhideAllApplications(_:)),
            keyEquivalent: ""
        )
        appMenu.addItem(showAllItem)
        appMenu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "退出树枝",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.keyEquivalentModifierMask = [.command]
        appMenu.addItem(quitItem)

        // Edit menu (needed for text field shortcuts)
        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "编辑")
        editItem.submenu = editMenu
        editMenu.addItem(makeEditItem("撤销", selector: "undo:", key: "z", modifiers: [.command]))
        editMenu.addItem(makeEditItem("重做", selector: "redo:", key: "z", modifiers: [.command, .shift]))
        editMenu.addItem(.separator())
        editMenu.addItem(makeEditItem("剪切", selector: "cut:", key: "x", modifiers: [.command]))
        editMenu.addItem(makeEditItem("复制", selector: "copy:", key: "c", modifiers: [.command]))
        editMenu.addItem(makeEditItem("粘贴", selector: "paste:", key: "v", modifiers: [.command]))
        editMenu.addItem(makeEditItem("全选", selector: "selectAll:", key: "a", modifiers: [.command]))

        // Window menu
        let windowItem = NSMenuItem()
        mainMenu.addItem(windowItem)
        let windowMenu = NSMenu(title: "窗口")
        windowItem.submenu = windowMenu

        let minimizeItem = NSMenuItem(
            title: "最小化",
            action: #selector(NSWindow.performMiniaturize(_:)),
            keyEquivalent: "m"
        )
        minimizeItem.keyEquivalentModifierMask = [.command]
        windowMenu.addItem(minimizeItem)

        let zoomItem = NSMenuItem(
            title: "缩放",
            action: #selector(NSWindow.performZoom(_:)),
            keyEquivalent: ""
        )
        windowMenu.addItem(zoomItem)
        windowMenu.addItem(.separator())

        let closeItem = NSMenuItem(
            title: "关闭窗口",
            action: #selector(NSWindow.performClose(_:)),
            keyEquivalent: "w"
        )
        closeItem.keyEquivalentModifierMask = [.command]
        windowMenu.addItem(closeItem)
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    private func makeEditItem(
        _ title: String,
        selector: String,
        key: String,
        modifiers: NSEvent.ModifierFlags
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: Selector(selector), keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
