import AppKit
import SwiftUI
import UserNotifications
import ShuzhiCore

extension Notification.Name {
    static let shuzhiNotificationTapped = Notification.Name("shuzhi.notificationTapped")
}

// MARK: - Sound playback

/// Plays distinct system chimes directly through AppKit so prompt sounds are
/// always audible when enabled, independent of Notification Center muting.
@MainActor
final class SoundService {
    static let shared = SoundService()

    enum Cue {
        case branchCompleted
        case taskCompleted
        case breakCompleted

        var systemSoundName: String {
            switch self {
            case .branchCompleted: return "Glass"
            case .taskCompleted: return "Hero"
            case .breakCompleted: return "Ping"
            }
        }
    }

    private var activeSound: NSSound?

    private init() {}

    func play(_ cue: Cue) {
        activeSound?.stop()
        let path = "/System/Library/Sounds/\(cue.systemSoundName).aiff"
        if let sound = NSSound(contentsOfFile: path, byReference: true) {
            activeSound = sound
            if sound.play() {
                return
            }
        }
        if let named = NSSound(named: NSSound.Name(cue.systemSoundName))?.copy() as? NSSound {
            activeSound = named
            if named.play() {
                return
            }
        }
        NSSound.beep()
    }
}

// MARK: - Local system notifications

enum CompletionAlertKind {
    case focusCompleted(taskTitle: String, completedBranches: Int, estimatedBranches: Int)
    case taskCompleted(taskTitle: String)
    case breakCompleted(wasLong: Bool)
    case test

    var title: String {
        switch self {
        case .focusCompleted(_, let completed, let estimated):
            if estimated > 0 && completed == estimated {
                return "树枝任务已长成"
            }
            return "一枝长好了"
        case .taskCompleted:
            return "树枝任务已完成"
        case .breakCompleted(let wasLong):
            return wasLong ? "长休息结束" : "休息结束"
        case .test:
            return "树枝提醒已就绪"
        }
    }

    var body: String {
        switch self {
        case .focusCompleted(let rawTitle, let completed, let estimated):
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? "专注" : trimmed
            if estimated > 0 && completed == estimated {
                return "「\(name)」已完成全部 \(estimated) 枝！休息一下吧。"
            } else if estimated > 0 && completed < estimated {
                return "「\(name)」已完成 \(completed)/\(estimated) 枝。休息一下，再向上生长。"
            } else if completed > 0 {
                return "「\(name)」已完成第 \(completed) 枝。休息一下，再向上生长。"
            }
            return "「\(name)」完成了一轮专注。休息一下，再向上生长。"

        case .taskCompleted(let rawTitle):
            let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = trimmed.isEmpty ? "今日任务" : trimmed
            return "「\(name)」已完成！继续保持今天的生长节奏。"

        case .breakCompleted(let wasLong):
            if wasLong {
                return "一轮长休息结束，准备好开启新一轮生长了吗？"
            }
            return "休息好了，准备好开始下一枝专注了吗？"

        case .test:
            return "完成树枝任务或休息结束时，你会收到提示音与系统通知。"
        }
    }
}

/// Delivers immediate local system notifications on task, focus, and break
/// completion. Falls back to an unobtrusive top-right banner only when macOS
/// Notification Center is unavailable or disabled for the app.
final class NotificationService: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()

    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var alertBannerEnabled: Bool = true

    private var hasAppBundle: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"
    }

    private var center: UNUserNotificationCenter? {
        guard hasAppBundle else { return nil }
        return UNUserNotificationCenter.current()
    }

    private override init() {
        super.init()
        center?.delegate = self
    }

    var isSystemBannerBlocked: Bool {
        guard hasAppBundle else { return false }
        if authorizationStatus == .denied {
            return true
        }
        if (authorizationStatus == .authorized || authorizationStatus == .provisional) && !alertBannerEnabled {
            return true
        }
        return false
    }

    func prepareAtLaunch() {
        guard let center else { return }
        center.removeAllPendingNotificationRequests()
        requestAuthorizationIfNeeded()
    }

    func refreshAuthorizationStatus() {
        guard let center else { return }
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.applySettings(settings)
            }
        }
    }

    func requestAuthorizationIfNeeded() {
        guard let center else { return }
        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                guard let self else { return }
                self.applySettings(settings)
                if settings.authorizationStatus == .notDetermined {
                    center.requestAuthorization(options: [.alert, .sound]) { _, _ in
                        self.refreshAuthorizationStatus()
                    }
                }
            }
        }
    }

    func deliver(_ kind: CompletionAlertKind) {
        let title = kind.title
        let body = kind.body

        guard let center else {
            DispatchQueue.main.async {
                FallbackBannerController.shared.show(title: title, body: body)
            }
            return
        }

        center.getNotificationSettings { [weak self] settings in
            DispatchQueue.main.async {
                self?.applySettings(settings)
            }

            switch settings.authorizationStatus {
            case .authorized, .provisional:
                self?.postRequest(
                    to: center,
                    title: title,
                    body: body,
                    fallbackAlso: settings.alertSetting == .disabled
                )

            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
                    self?.refreshAuthorizationStatus()
                    if granted {
                        self?.postRequest(to: center, title: title, body: body, fallbackAlso: false)
                    } else {
                        DispatchQueue.main.async {
                            FallbackBannerController.shared.show(title: title, body: body)
                        }
                    }
                }

            case .denied:
                DispatchQueue.main.async {
                    FallbackBannerController.shared.show(title: title, body: body)
                }

            @unknown default:
                self?.postRequest(to: center, title: title, body: body, fallbackAlso: false)
            }
        }
    }

    func cancelPending() {
        center?.removeAllPendingNotificationRequests()
    }

    func openSystemNotificationSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.Notifications-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.notifications"
        ]
        for raw in candidates {
            if let url = URL(string: raw), NSWorkspace.shared.open(url) {
                return
            }
        }
    }

    private func applySettings(_ settings: UNNotificationSettings) {
        if authorizationStatus != settings.authorizationStatus {
            authorizationStatus = settings.authorizationStatus
        }
        let bannerAllowed = settings.alertSetting != .disabled
        if alertBannerEnabled != bannerAllowed {
            alertBannerEnabled = bannerAllowed
        }
    }

    private func postRequest(
        to center: UNUserNotificationCenter,
        title: String,
        body: String,
        fallbackAlso: Bool
    ) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        // SoundService plays the completion chime directly so it isn't muted
        // or duplicated by Notification Center.
        content.sound = nil
        content.userInfo = ["openMain": true]

        let identifier = "shuzhi.alert.\(UUID().uuidString)"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        center.add(request) { error in
            if let error {
                fputs("[Shuzhi] Failed to deliver notification: \(error)\n", stderr)
                DispatchQueue.main.async {
                    FallbackBannerController.shared.show(title: title, body: body)
                }
            } else if fallbackAlso {
                DispatchQueue.main.async {
                    FallbackBannerController.shared.show(title: title, body: body)
                }
            }
        }
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        if notification.request.content.sound != nil {
            completionHandler([.banner, .list, .sound])
        } else {
            completionHandler([.banner, .list])
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .shuzhiNotificationTapped, object: nil)
        }
        completionHandler()
    }
}

// MARK: - Fallback banner when Notification Center is disabled / unbundled

@MainActor
private final class FallbackBannerController {
    static let shared = FallbackBannerController()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private let bannerSize = NSSize(width: 344, height: 82)

    private init() {}

    func show(title: String, body: String) {
        dismissWorkItem?.cancel()

        let panel = ensurePanel()
        let root = FallbackBannerView(
            title: title,
            message: body,
            onTap: { [weak self] in
                self?.hide()
                NotificationCenter.default.post(name: .shuzhiNotificationTapped, object: nil)
            },
            onClose: { [weak self] in
                self?.hide()
            }
        )
        let host = FirstMouseHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: bannerSize)
        panel.contentView = host
        position(panel)
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.hide()
            }
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
    }

    private func hide() {
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let panel {
            return panel
        }
        let created = NSPanel(
            contentRect: NSRect(origin: .zero, size: bannerSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        created.isFloatingPanel = true
        created.level = .statusBar
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        created.hidesOnDeactivate = false
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.isReleasedWhenClosed = false
        self.panel = created
        return created
    }

    private func position(_ panel: NSPanel) {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let origin = NSPoint(
            x: visible.maxX - bannerSize.width - 16,
            y: visible.maxY - bannerSize.height - 12
        )
        panel.setFrame(NSRect(origin: origin, size: bannerSize), display: true)
    }
}

private struct FallbackBannerView: View {
    let title: String
    let message: String
    let onTap: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            BrandMarkView(size: 36)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.app(13.5, .bold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(message)
                    .font(.app(11.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 4)

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(Palette.cardSoft))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: 344, height: 82)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Palette.line, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onTapGesture(perform: onTap)
    }
}
