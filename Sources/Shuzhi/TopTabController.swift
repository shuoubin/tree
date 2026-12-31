import AppKit
import SwiftUI
import Combine
import CoreGraphics
import ApplicationServices
import ShuzhiCore

/// Hosting view that delivers the first click even in a non-activating panel.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class TopTabPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Shared state so the overlay can switch between the full plan/time/control
/// strip and the compact tree-icon fallback without rebuilding the panel.
@MainActor
final class TopTabLayoutModel: ObservableObject {
    @Published var isCompact = false
}

/// A status-item-sized overlay that sits INSIDE the macOS menu bar when the
/// real NSStatusItem is parked off-screen because the menu bar had no room.
/// On notched Macs it takes the free space just left of the camera housing.
@MainActor
final class TopTabController: NSObject {
    private let store: AppStore
    private let commands: AppCommands
    private var panel: TopTabPanel?
    private let layoutModel = TopTabLayoutModel()
    private let fullSize = NSSize(width: 244, height: 30)
    private let compactSize = NSSize(width: 34, height: 30)
    private var lastMeasuredFrontmostPID: pid_t = -1
    private var cachedFrontmostMenuEndX: CGFloat?

    init(store: AppStore, commands: AppCommands) {
        self.store = store
        self.commands = commands
    }

    var anchorView: NSView? {
        panel?.contentView
    }

    private var currentSize: NSSize {
        layoutModel.isCompact ? compactSize : fullSize
    }

    func updateVisibility(_ show: Bool, forceReposition: Bool = false) {
        if show {
            let created = (panel == nil)
            if created {
                createPanel()
            }
            guard let panel else { return }
            let targetScreen = NSScreen.main ?? NSScreen.screens.first
            let needsOrderFront = created || forceReposition || !panel.isVisible || panel.screen !== targetScreen
            if needsOrderFront {
                resizePanelIfNeeded()
                position(panel)
                panel.orderFrontRegardless()
            }
        } else {
            if panel?.isVisible == true {
                panel?.orderOut(nil)
            }
        }
    }

    /// Chooses between the full plan/time/control entry and a small tree icon.
    /// With Accessibility permission the frontmost app's own menu bar is
    /// measured when the frontmost app changes. Without it, conservative menu
    /// widths measured on this Mac are used; unknown apps stay compact.
    func refreshLayoutMode(popoverOpen: Bool, force: Bool = false) {
        guard !popoverOpen else { return }
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1
        if force || frontPID != lastMeasuredFrontmostPID {
            lastMeasuredFrontmostPID = frontPID
            cachedFrontmostMenuEndX = measuredFrontmostMenuEndX()
        }
        let compact = shouldUseCompactLayout(on: screen)
        guard compact != layoutModel.isCompact else { return }
        layoutModel.isCompact = compact
        guard let panel, panel.isVisible else { return }
        resizePanelIfNeeded()
        position(panel)
        panel.orderFrontRegardless()
    }

    private func createPanel() {
        let panel = TopTabPanel(
            contentRect: NSRect(origin: .zero, size: currentSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = false
        panel.becomesKeyOnlyIfNeeded = true
        // Above the menu bar background on normal Desktop Spaces, never joining Fullscreen Spaces.
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .utilityWindow
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true

        let host = FirstMouseHostingView(
            rootView: TopTabView()
                .environmentObject(store)
                .environmentObject(commands)
                .environmentObject(layoutModel)
        )
        host.frame = NSRect(origin: .zero, size: currentSize)
        panel.contentView = host
        self.panel = panel
        position(panel)
    }

    private func resizePanelIfNeeded() {
        guard let panel else { return }
        let size = currentSize
        panel.contentView?.frame = NSRect(origin: .zero, size: size)
        if panel.frame.size != size {
            var frame = panel.frame
            frame.size = size
            panel.setFrame(frame, display: true)
        }
    }

    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let size = currentSize
        let leftArea = screen.auxiliaryTopLeftArea
        let origin: NSPoint
        if let leftArea, leftArea.width >= fullSize.width + 24, leftArea.height >= fullSize.height {
            // Notched Mac: dock the item inside the menu bar just left of the notch.
            origin = NSPoint(
                x: leftArea.maxX - size.width - (layoutModel.isCompact ? 6 : 8),
                y: leftArea.minY + (leftArea.height - size.height) / 2
            )
        } else {
            // No notch: centre it in the menu bar where app menus and status items
            // usually leave room. It is still drawn inside the top bar.
            let menuBarHeight = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            origin = NSPoint(
                x: screen.frame.midX - size.width / 2,
                y: screen.visibleFrame.maxY + max(0, menuBarHeight - size.height) / 2
            )
        }
        panel.setFrameOrigin(origin)
    }

    /// Detects whether `screen` is currently displaying a macOS Fullscreen Space
    /// (such as Bilibili HTML5 fullscreen video in Chrome/Safari), a borderless
    /// fullscreen player/game, or an auto-hidden system menu bar.
    static func isFullscreenOrMenuBarHidden(on screen: NSScreen) -> Bool {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let screenCGMinX = screen.frame.minX
        let screenCGMaxX = screen.frame.maxX
        let screenCGMinY = primaryHeight - screen.frame.maxY
        let screenW = screen.frame.width
        let screenH = screen.frame.height
        let myPID = ProcessInfo.processInfo.processIdentifier
        let menuBarLayer = Int(CGWindowLevelForKey(.mainMenuWindow))

        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        var hasVisibleMenuBar = false
        var hasDesktopSpaceWindow = false
        var hasBorderlessFullscreenApp = false

        for w in list {
            let owner = w[kCGWindowOwnerName as String] as? String ?? ""
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            let alpha = w[kCGWindowAlpha as String] as? Double ?? 1.0
            let pid = w[kCGWindowOwnerPID as String] as? Int32 ?? 0
            guard let boundsDict = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: boundsDict) else { continue }

            let midX = rect.midX
            let onThisScreenHorizontally = midX >= screenCGMinX && midX <= screenCGMaxX
            guard onThisScreenHorizontally else { continue }

            if owner == "Window Server" && layer == menuBarLayer {
                if alpha > 0.1 && rect.height >= 18 && rect.minY >= screenCGMinY - 2 && rect.minY <= screenCGMinY + 6 {
                    hasVisibleMenuBar = true
                }
            } else if layer < -2_147_483_000 && owner != "Window Server" {
                hasDesktopSpaceWindow = true
            } else if layer >= 0 && layer < menuBarLayer && alpha > 0.05 && pid != myPID && owner != "Window Server" {
                if rect.width >= screenW - 2 && rect.height >= screenH - 2 && rect.minY <= screenCGMinY + 2 {
                    hasBorderlessFullscreenApp = true
                }
            }
        }

        return !hasVisibleMenuBar || !hasDesktopSpaceWindow || hasBorderlessFullscreenApp
    }

    private func shouldUseCompactLayout(on screen: NSScreen) -> Bool {
        let fullStartX: CGFloat
        if let leftArea = screen.auxiliaryTopLeftArea, leftArea.width >= fullSize.width + 24 {
            fullStartX = leftArea.maxX - fullSize.width - 8
        } else {
            fullStartX = screen.frame.midX - fullSize.width / 2
        }

        let frontmost = NSWorkspace.shared.frontmostApplication
        let menuEndX: CGFloat
        if frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            menuEndX = 0
        } else if let measured = cachedFrontmostMenuEndX {
            menuEndX = measured
        } else if let bundle = frontmost?.bundleIdentifier, let hint = Self.menuWidthHints[bundle] {
            menuEndX = hint
        } else {
            // Unknown app without Accessibility permission: be conservative.
            return true
        }
        return menuEndX + 16 > fullStartX
    }

    private func measuredFrontmostMenuEndX() -> CGFloat? {
        guard AXIsProcessTrusted() else { return nil }
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        var menuBarRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXMenuBarAttribute as CFString, &menuBarRef) == .success,
              let menuBar = menuBarRef else { return nil }
        var childrenRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menuBar as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
              let children = childrenRef as? [AXUIElement] else { return nil }

        var maxX: CGFloat = 0
        for child in children {
            var posRef: CFTypeRef?
            var sizeRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posRef) == .success,
                  AXUIElementCopyAttributeValue(child, kAXSizeAttribute as CFString, &sizeRef) == .success,
                  let posRef, let sizeRef else { continue }
            var point = CGPoint.zero
            var size = CGSize.zero
            AXValueGetValue(posRef as! AXValue, .cgPoint, &point)
            AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
            maxX = max(maxX, point.x + size.width)
        }
        return maxX > 0 ? maxX : nil
    }

    /// Measured on this Mac in logical points, including the application name.
    /// Only used when Accessibility permission is unavailable; unknown apps
    /// use the compact icon rather than risk covering their menus.
    private static let menuWidthHints: [String: CGFloat] = [
        "com.google.Chrome": 594,
        "com.google.antigravity-ide": 575,
        "com.microsoft.VSCode": 512,
        "com.quark.desktop": 497,
        "abnerworks.Typora": 478,
        "io.github.clash-verge-rev.clash-verge-rev": 395,
        "com.apple.TextEdit": 392,
        "com.google.GeminiMacOS": 385,
        "com.apple.Notes": 379,
        "com.apple.finder": 366,
        "com.deepseek.dsh": 346,
        "com.liguangming.Shadowrocket": 341,
        "com.apple.Terminal": 324,
        "com.tencent.QQMusicMac": 322,
        "com.apple.iCal": 320,
        "com.tencent.xinWeChat": 320,
        "com.apple.AppStore": 313,
        "com.electron.dockerdesktop": 261
    ]
}

struct TopTabView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands
    @EnvironmentObject private var layout: TopTabLayoutModel

    @State private var hoveringMain = false
    @State private var hoveringAction: BarAction?

    private enum BarAction: Hashable {
        case primary
        case cancel
        case next
        case startBreak
        case skipBreak
    }

    var body: some View {
        Group {
            if layout.isCompact {
                compactEntry
            } else {
                fullEntry
            }
        }
        .frame(width: layout.isCompact ? 34 : 244, height: 30, alignment: .leading)
        .animation(.easeOut(duration: 0.15), value: layout.isCompact)
    }

    /// Full entry: plan name / remaining time + action icons.
    private var fullEntry: some View {
        HStack(spacing: 3) {
            Button {
                commands.togglePopoverFromTopTab?()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "tree")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(label)
                        .font(.app(12, .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 6)
                .frame(height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(hoveringMain ? 0.18 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)
            .onHover { hoveringMain = $0 }
            .help("树枝 · 点击打开专注面板")

            controls

            Spacer(minLength: 0)
        }
        .padding(.leading, 2)
        .animation(.easeOut(duration: 0.15), value: hoveringMain)
    }

    /// Small fallback icon shown when the left menu-bar area is occupied by the
    /// current app's own menus. Still inside the menu bar, never a desktop window.
    private var compactEntry: some View {
        Button {
            commands.togglePopoverFromTopTab?()
        } label: {
            Image(systemName: "tree")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(hoveringMain ? 0.20 : 0))
                )
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hoveringMain = $0 }
        .help("\(label) · 点击打开专注面板")
        .frame(width: 34, height: 30)
    }

    @ViewBuilder
    private var controls: some View {
        switch store.timer.phase {
        case .focus:
            if store.timer.endDate != nil {
                iconButton("pause.fill", action: .primary, help: "暂停计时，保留剩余时间") {
                    store.togglePause()
                }
            } else {
                iconButton("play.fill", action: .primary, help: "继续计时") {
                    store.togglePause()
                }
            }
            iconButton("stop.fill", action: .cancel, help: "取消这次专注，不记录时长") {
                store.cancelFocus()
            }
            iconButton("forward.end.fill", action: .next, help: "记下已专注时间，并开始下一个计划") {
                _ = store.advanceToNextPlan()
            }

        case .shortBreak, .longBreak:
            if store.timer.breakReady {
                iconButton("play.fill", action: .startBreak, help: "开始休息") {
                    store.startBreak()
                }
            } else if store.timer.endDate != nil {
                iconButton("pause.fill", action: .startBreak, help: "暂停休息") {
                    store.pause()
                }
            } else {
                iconButton("play.fill", action: .startBreak, help: "继续休息") {
                    store.resume()
                }
            }
            iconButton("forward.end.fill", action: .skipBreak, help: "跳过休息") {
                store.skipBreak()
            }

        case .idle:
            EmptyView()
        }
    }

    private func iconButton(
        _ systemName: String,
        action: BarAction,
        help: String,
        perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Image(systemName: systemName)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color.white)
                .frame(width: 22, height: 22)
                .background(
                    Circle().fill(Color.white.opacity(hoveringAction == action ? 0.30 : 0.15))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringAction = $0 ? action : (hoveringAction == action ? nil : hoveringAction) }
        .help(help)
    }

    private var label: String {
        switch store.timer.phase {
        case .idle:
            if store.todayFocusSeconds > 0 {
                return "今日 \(store.todayFocusSeconds / 60) 分"
            }
            return "树枝"
        case .focus:
            let title = clampText(store.timer.taskTitle ?? "专注", limit: 8)
            return "\(title) · \(formatClock(store.displaySeconds))"
        case .shortBreak, .longBreak:
            return "休息 · \(formatClock(store.displaySeconds))"
        }
    }
}
