import SwiftUI
import ShuzhiCore

enum MainSection: String, CaseIterable, Identifiable {
    case today
    case calendar
    case notes
    case stats
    case knowledge
    case news
    case agents
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: return "今日"
        case .calendar: return "日历"
        case .notes: return "备忘录"
        case .stats: return "生长与洞察"
        case .knowledge: return "个人知识库"
        case .news: return "每日资讯"
        case .agents: return "Agent 中心"
        case .settings: return "设置"
        }
    }

    var shortTitle: String {
        switch self {
        case .today: return "今日"
        case .calendar: return "日历"
        case .notes: return "备忘"
        case .stats: return "洞察"
        case .knowledge: return "知识库"
        case .news: return "资讯"
        case .agents: return "Agent"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .today: return "leaf.fill"
        case .calendar: return "calendar"
        case .notes: return "note.text"
        case .stats: return "chart.xyaxis.line"
        case .knowledge: return "books.vertical.fill"
        case .news: return "newspaper.fill"
        case .agents: return "sparkles.rectangle.stack.fill"
        case .settings: return "slider.horizontal.3"
        }
    }
}

/// Small bridge between SwiftUI views and AppKit-owned windows / status item.
@MainActor
final class AppCommands: ObservableObject {
    @Published var section: MainSection = .today
    @Published var calendarDate: Date = Date()
    @Published var selectedNoteID: UUID?
    @Published var companionSidebarOpen = false
    /// True when macOS hides the real menu bar item because the menu bar is full.
    @Published var statusItemHidden = false

    var openMainWindow: (() -> Void)?
    var quitApp: (() -> Void)?
    var togglePopoverFromTopTab: (() -> Void)?

    func showMain(_ section: MainSection = .today) {
        self.section = section
        openMainWindow?()
    }

    func showCalendar(on date: Date? = nil) {
        if let date {
            calendarDate = date
        }
        showMain(.calendar)
    }

    func showNotes(selecting noteID: UUID? = nil) {
        if let noteID {
            selectedNoteID = noteID
        }
        showMain(.notes)
    }

    func quit() {
        quitApp?()
    }
}
