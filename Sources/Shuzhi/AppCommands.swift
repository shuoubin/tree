import SwiftUI
import ShuzhiCore

enum MainSection: String, CaseIterable, Identifiable {
    case today
    case stats
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今日"
        case .stats: return "生长记录"
        case .settings: return "设置"
        }
    }

    var shortTitle: String {
        switch self {
        case .today: return "今日"
        case .stats: return "统计"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .today: return "leaf.fill"
        case .stats: return "chart.bar.xaxis"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// Small bridge between SwiftUI views and AppKit-owned windows / status item.
@MainActor
final class AppCommands: ObservableObject {
    @Published var section: MainSection = .today
    /// True when macOS hides the real menu bar item because the menu bar is full.
    @Published var statusItemHidden = false

    var openMainWindow: (() -> Void)?
    var quitApp: (() -> Void)?
    var togglePopoverFromTopTab: (() -> Void)?

    func showMain(_ section: MainSection = .today) {
        self.section = section
        openMainWindow?()
    }

    func quit() {
        quitApp?()
    }
}
