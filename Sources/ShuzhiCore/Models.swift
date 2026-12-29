import Foundation

// MARK: - Timer

public enum TimerPhase: String, Codable, Sendable {
    case idle
    case focus
    case shortBreak
    case longBreak

    public var isBreak: Bool {
        self == .shortBreak || self == .longBreak
    }
}

public struct TimerState: Codable, Equatable, Sendable {
    /// Current phase. `.idle` means no timer is active.
    public var phase: TimerPhase
    /// Task being focused. Retained through the following break so the UI can say
    /// what the last branch was grown for.
    public var taskID: UUID?
    public var taskTitle: String?
    public var totalSeconds: Int
    /// Stored remaining seconds when the timer is not counting (paused / waiting break).
    public var remainingSeconds: Int
    /// When non-nil the timer is counting down to this instant. This is the source
    /// of truth while running, so sleeping the Mac never makes the clock drift.
    public var endDate: Date?
    /// When the current focus run started (kept across pauses).
    public var focusStartedAt: Date?
    /// Completed focus runs since the last long break.
    public var cycleCount: Int
    /// A break that has been suggested after focus, but not started yet.
    public var breakReady: Bool
    /// Timestamp when this timer state was last set, used to clear stale cross-day breaks.
    public var updatedAt: Date?

    public init(
        phase: TimerPhase = .idle,
        taskID: UUID? = nil,
        taskTitle: String? = nil,
        totalSeconds: Int = 0,
        remainingSeconds: Int = 0,
        endDate: Date? = nil,
        focusStartedAt: Date? = nil,
        cycleCount: Int = 0,
        breakReady: Bool = false,
        updatedAt: Date? = nil
    ) {
        self.phase = phase
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.totalSeconds = totalSeconds
        self.remainingSeconds = remainingSeconds
        self.endDate = endDate
        self.focusStartedAt = focusStartedAt
        self.cycleCount = cycleCount
        self.breakReady = breakReady
        self.updatedAt = updatedAt
    }

    public var isRunning: Bool { endDate != nil }
    public var isPaused: Bool { phase != .idle && endDate == nil && !breakReady }
    public var isWaitingForBreak: Bool { phase.isBreak && breakReady }
    public var timerCanSwitchTask: Bool { isWaitingForBreak && endDate == nil }

    /// Seconds left at a given instant. Uses the absolute end date while running.
    public func remaining(at date: Date) -> Int {
        if let endDate {
            return max(0, Int(ceil(endDate.timeIntervalSince(date))))
        }
        return max(0, remainingSeconds)
    }
}

// MARK: - Tasks & records

public struct TaskItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var estimatedPomodoros: Int
    public var completedPomodoros: Int
    public var isCompleted: Bool
    public var createdAt: Date
    public var completedAt: Date?
    /// Each branch can have its own countdown length. Nil means "use the
    /// default from Settings" (keeps older data files compatible).
    public var minutesPerBranch: Int?
    /// Calendar day this plan belongs to. Older records without `plannedDate`
    /// fall back to `createdAt` so yesterday's tasks stay on yesterday.
    public var plannedDate: Date
    /// Optional start time within `plannedDate` in minutes from midnight
    /// (`0..<1440`, e.g. `540` = `09:00`). Nil means unscheduled on that day.
    public var scheduledMinutesOfDay: Int?
    /// Priority tag from LifeOS planning (`high`, `medium`, `low`, `suggested`).
    public var priority: TaskPriority

    public init(
        id: UUID = UUID(),
        title: String,
        estimatedPomodoros: Int = 1,
        completedPomodoros: Int = 0,
        isCompleted: Bool = false,
        createdAt: Date = Date(),
        completedAt: Date? = nil,
        minutesPerBranch: Int? = nil,
        plannedDate: Date? = nil,
        scheduledMinutesOfDay: Int? = nil,
        priority: TaskPriority = .medium
    ) {
        self.id = id
        self.title = title
        self.estimatedPomodoros = estimatedPomodoros
        self.completedPomodoros = completedPomodoros
        self.isCompleted = isCompleted
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.minutesPerBranch = minutesPerBranch
        self.plannedDate = plannedDate ?? createdAt
        self.scheduledMinutesOfDay = scheduledMinutesOfDay.map { min(1439, max(0, $0)) }
        self.priority = priority
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, estimatedPomodoros, completedPomodoros, isCompleted
        case createdAt, completedAt, minutesPerBranch, plannedDate, scheduledMinutesOfDay, priority
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        estimatedPomodoros = try c.decodeIfPresent(Int.self, forKey: .estimatedPomodoros) ?? 1
        completedPomodoros = try c.decodeIfPresent(Int.self, forKey: .completedPomodoros) ?? 0
        isCompleted = try c.decodeIfPresent(Bool.self, forKey: .isCompleted) ?? false
        let created = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        createdAt = created
        completedAt = try c.decodeIfPresent(Date.self, forKey: .completedAt)
        minutesPerBranch = try c.decodeIfPresent(Int.self, forKey: .minutesPerBranch)
        plannedDate = try c.decodeIfPresent(Date.self, forKey: .plannedDate) ?? created
        if let mins = try c.decodeIfPresent(Int.self, forKey: .scheduledMinutesOfDay) {
            scheduledMinutesOfDay = min(1439, max(0, mins))
        } else {
            scheduledMinutesOfDay = nil
        }
        priority = try c.decodeIfPresent(TaskPriority.self, forKey: .priority) ?? .medium
    }

    public var remainingPomodoros: Int {
        max(0, estimatedPomodoros - completedPomodoros)
    }

    /// Countdown length for one branch, falling back to the current default.
    public func effectiveBranchMinutes(defaultValue: Int) -> Int {
        max(1, minutesPerBranch ?? defaultValue)
    }

    /// Total planned duration across all estimated branches in minutes.
    public func totalPlannedMinutes(defaultValue: Int) -> Int {
        max(1, estimatedPomodoros) * effectiveBranchMinutes(defaultValue: defaultValue)
    }

    /// Formatted start time like `"09:30"`, or nil if unscheduled.
    public var scheduledTimeLabel: String? {
        guard let mins = scheduledMinutesOfDay else { return nil }
        let h = (mins / 60) % 24
        let m = mins % 60
        return String(format: "%02d:%02d", h, m)
    }

    /// Concrete start/end dates on `plannedDate` when scheduled on the timeline.
    public func scheduledInterval(
        calendar: Calendar = .autoupdatingCurrent,
        defaultBranchMinutes: Int
    ) -> (start: Date, end: Date)? {
        guard let mins = scheduledMinutesOfDay else { return nil }
        let dayStart = calendar.startOfDay(for: plannedDate)
        guard let start = calendar.date(byAdding: .minute, value: mins, to: dayStart) else {
            return nil
        }
        let durationSeconds = TimeInterval(totalPlannedMinutes(defaultValue: defaultBranchMinutes) * 60)
        return (start, start.addingTimeInterval(durationSeconds))
    }
}

public struct FocusRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var taskID: UUID?
    public var taskTitle: String
    public var startedAt: Date
    public var endedAt: Date
    public var plannedSeconds: Int
    public var actualSeconds: Int
    /// True when the countdown reached zero. Early finishes are still recorded,
    /// but only complete runs are counted as a fully grown branch.
    public var completed: Bool

    public init(
        id: UUID = UUID(),
        taskID: UUID?,
        taskTitle: String,
        startedAt: Date,
        endedAt: Date,
        plannedSeconds: Int,
        actualSeconds: Int,
        completed: Bool
    ) {
        self.id = id
        self.taskID = taskID
        self.taskTitle = taskTitle
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.plannedSeconds = plannedSeconds
        self.actualSeconds = actualSeconds
        self.completed = completed
    }

    public var minutes: Int {
        max(0, actualSeconds / 60)
    }
}

public struct DayFocusStat: Identifiable, Sendable {
    public let date: Date
    public let seconds: Int

    public var id: Date { date }
    public var minutes: Int { seconds / 60 }
}

// MARK: - Settings

public struct AppSettings: Codable, Equatable, Sendable {
    public var focusMinutes: Int
    public var shortBreakMinutes: Int
    public var longBreakMinutes: Int
    public var longBreakEvery: Int
    public var autoStartBreak: Bool
    public var soundEnabled: Bool
    public var notificationEnabled: Bool

    public var showTimerInMenuBar: Bool
    public var showTaskInMenuBar: Bool
    public var showTodayInMenuBar: Bool

    public var showDockIcon: Bool
    public var showTopTabWhenMenuBarFull: Bool

    // LifeOS integration settings
    public var enabledMetrics: [DailyMetricKind]
    public var activeLLMProvider: LLMProviderKind
    public var llmProfiles: [String: AIProviderProfile]
    /// Default false: private notes/diaries are never sent to AI unless explicitly allowed.
    public var allowNotesForAI: Bool
    public var allowWebFeedFetch: Bool

    public init() {
        focusMinutes = 25
        shortBreakMinutes = 5
        longBreakMinutes = 15
        longBreakEvery = 4
        autoStartBreak = false
        soundEnabled = true
        notificationEnabled = true

        showTimerInMenuBar = true
        showTaskInMenuBar = false
        showTodayInMenuBar = true

        showDockIcon = true
        showTopTabWhenMenuBarFull = true

        enabledMetrics = DailyMetricKind.allCases
        activeLLMProvider = .deepseek
        var initialProfiles: [String: AIProviderProfile] = [:]
        for kind in LLMProviderKind.allCases {
            initialProfiles[kind.rawValue] = AIProviderProfile(provider: kind)
        }
        llmProfiles = initialProfiles
        allowNotesForAI = false
        allowWebFeedFetch = true
    }

    public func profile(for provider: LLMProviderKind) -> AIProviderProfile {
        llmProfiles[provider.rawValue] ?? AIProviderProfile(provider: provider)
    }

    public mutating func setProfile(_ profile: AIProviderProfile) {
        llmProfiles[profile.provider.rawValue] = profile
    }

    private enum CodingKeys: String, CodingKey {
        case focusMinutes, shortBreakMinutes, longBreakMinutes, longBreakEvery
        case autoStartBreak, soundEnabled, notificationEnabled
        case showTimerInMenuBar, showTaskInMenuBar, showTodayInMenuBar
        case showDockIcon, showTopTabWhenMenuBarFull
        case enabledMetrics, activeLLMProvider, llmProfiles, allowNotesForAI, allowWebFeedFetch
    }

    /// Tolerant decoding keeps older local data files usable after an update.
    public init(from decoder: Decoder) throws {
        let defaults = AppSettings()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        focusMinutes = try c.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? defaults.focusMinutes
        shortBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .shortBreakMinutes) ?? defaults.shortBreakMinutes
        longBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .longBreakMinutes) ?? defaults.longBreakMinutes
        longBreakEvery = try c.decodeIfPresent(Int.self, forKey: .longBreakEvery) ?? defaults.longBreakEvery
        autoStartBreak = try c.decodeIfPresent(Bool.self, forKey: .autoStartBreak) ?? defaults.autoStartBreak
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? defaults.soundEnabled
        notificationEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationEnabled) ?? defaults.notificationEnabled
        showTimerInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showTimerInMenuBar) ?? defaults.showTimerInMenuBar
        showTaskInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showTaskInMenuBar) ?? defaults.showTaskInMenuBar
        showTodayInMenuBar = try c.decodeIfPresent(Bool.self, forKey: .showTodayInMenuBar) ?? defaults.showTodayInMenuBar
        showDockIcon = try c.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? defaults.showDockIcon
        showTopTabWhenMenuBarFull = try c.decodeIfPresent(Bool.self, forKey: .showTopTabWhenMenuBarFull) ?? defaults.showTopTabWhenMenuBarFull
        enabledMetrics = try c.decodeIfPresent([DailyMetricKind].self, forKey: .enabledMetrics) ?? defaults.enabledMetrics
        activeLLMProvider = try c.decodeIfPresent(LLMProviderKind.self, forKey: .activeLLMProvider) ?? defaults.activeLLMProvider
        if let savedProfiles = try c.decodeIfPresent([String: AIProviderProfile].self, forKey: .llmProfiles) {
            var merged = defaults.llmProfiles
            for (k, v) in savedProfiles { merged[k] = v }
            llmProfiles = merged
        } else {
            llmProfiles = defaults.llmProfiles
        }
        allowNotesForAI = try c.decodeIfPresent(Bool.self, forKey: .allowNotesForAI) ?? defaults.allowNotesForAI
        allowWebFeedFetch = try c.decodeIfPresent(Bool.self, forKey: .allowWebFeedFetch) ?? defaults.allowWebFeedFetch
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(focusMinutes, forKey: .focusMinutes)
        try c.encode(shortBreakMinutes, forKey: .shortBreakMinutes)
        try c.encode(longBreakMinutes, forKey: .longBreakMinutes)
        try c.encode(longBreakEvery, forKey: .longBreakEvery)
        try c.encode(autoStartBreak, forKey: .autoStartBreak)
        try c.encode(soundEnabled, forKey: .soundEnabled)
        try c.encode(notificationEnabled, forKey: .notificationEnabled)
        try c.encode(showTimerInMenuBar, forKey: .showTimerInMenuBar)
        try c.encode(showTaskInMenuBar, forKey: .showTaskInMenuBar)
        try c.encode(showTodayInMenuBar, forKey: .showTodayInMenuBar)
        try c.encode(showDockIcon, forKey: .showDockIcon)
        try c.encode(showTopTabWhenMenuBarFull, forKey: .showTopTabWhenMenuBarFull)
        try c.encode(enabledMetrics, forKey: .enabledMetrics)
        try c.encode(activeLLMProvider, forKey: .activeLLMProvider)
        try c.encode(llmProfiles, forKey: .llmProfiles)
        try c.encode(allowNotesForAI, forKey: .allowNotesForAI)
        try c.encode(allowWebFeedFetch, forKey: .allowWebFeedFetch)
    }
}

// MARK: - Notes, Diary & Mood

public enum NoteKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case idea
    case diary
    case mood
    case review

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .idea: return "想法灵感"
        case .diary: return "每日日记"
        case .mood: return "心情随笔"
        case .review: return "专注复盘"
        }
    }

    public var shortTitle: String {
        switch self {
        case .idea: return "想法"
        case .diary: return "日记"
        case .mood: return "心情"
        case .review: return "复盘"
        }
    }

    public var icon: String {
        switch self {
        case .idea: return "lightbulb.fill"
        case .diary: return "book.closed.fill"
        case .mood: return "sun.haze.fill"
        case .review: return "leaf.fill"
        }
    }
}

public enum NoteMood: String, Codable, CaseIterable, Identifiable, Sendable {
    case calm
    case happy
    case energized
    case focused
    case thoughtful
    case tired
    case low

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .calm: return "平静"
        case .happy: return "愉悦"
        case .energized: return "充实"
        case .focused: return "专注"
        case .thoughtful: return "思索"
        case .tired: return "疲惫"
        case .low: return "低落"
        }
    }

    public var emoji: String {
        switch self {
        case .calm: return "🌱"
        case .happy: return "☀️"
        case .energized: return "🔥"
        case .focused: return "🌿"
        case .thoughtful: return "💭"
        case .tired: return "🌧"
        case .low: return "🌙"
        }
    }

    public var badgeText: String {
        "\(emoji) \(label)"
    }
}

public struct NoteChecklistItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var isChecked: Bool

    public init(id: UUID = UUID(), text: String = "", isChecked: Bool = false) {
        self.id = id
        self.text = text
        self.isChecked = isChecked
    }
}

public struct NoteFolder: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var createdAt: Date

    public init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

public struct NoteItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var body: String
    public var kind: NoteKind
    public var mood: NoteMood?
    public var folderID: UUID?
    public var checklist: [NoteChecklistItem]
    public var attachments: [NoteAttachment]
    public var isPinned: Bool
    public var isTrashed: Bool
    public var trashedAt: Date?
    /// Logical calendar date this note/diary entry belongs to.
    public var entryDate: Date
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String = "",
        body: String = "",
        kind: NoteKind = .idea,
        mood: NoteMood? = nil,
        folderID: UUID? = nil,
        checklist: [NoteChecklistItem] = [],
        attachments: [NoteAttachment] = [],
        isPinned: Bool = false,
        isTrashed: Bool = false,
        trashedAt: Date? = nil,
        entryDate: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.kind = kind
        self.mood = mood
        self.folderID = folderID
        self.checklist = checklist
        self.attachments = attachments
        self.isPinned = isPinned
        self.isTrashed = isTrashed
        self.trashedAt = trashedAt
        self.entryDate = entryDate ?? createdAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, body, kind, mood, folderID, checklist, attachments
        case isPinned, isTrashed, trashedAt, entryDate, createdAt, updatedAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        body = try c.decodeIfPresent(String.self, forKey: .body) ?? ""
        kind = try c.decodeIfPresent(NoteKind.self, forKey: .kind) ?? .idea
        mood = try c.decodeIfPresent(NoteMood.self, forKey: .mood)
        folderID = try c.decodeIfPresent(UUID.self, forKey: .folderID)
        checklist = try c.decodeIfPresent([NoteChecklistItem].self, forKey: .checklist) ?? []
        attachments = try c.decodeIfPresent([NoteAttachment].self, forKey: .attachments) ?? []
        isPinned = try c.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        isTrashed = try c.decodeIfPresent(Bool.self, forKey: .isTrashed) ?? false
        trashedAt = try c.decodeIfPresent(Date.self, forKey: .trashedAt)
        let created = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        createdAt = created
        entryDate = try c.decodeIfPresent(Date.self, forKey: .entryDate) ?? created
        updatedAt = try c.decodeIfPresent(Date.self, forKey: .updatedAt) ?? created
    }

    /// Mimics macOS Notes / Typora: falls back to the first non-empty body/checklist line
    /// with Markdown markers stripped cleanly.
    public var displayTitle: String {
        let cleanTitle = MarkdownParser.plainPreview(from: title)
        if !cleanTitle.isEmpty {
            return cleanTitle
        }
        if let firstBodyLine = body
            .split(whereSeparator: \.isNewline)
            .map({ MarkdownParser.plainPreview(from: String($0)) })
            .first(where: { !$0.isEmpty && !isFenceOrRuleLine($0) }) {
            return String(firstBodyLine.prefix(48))
        }
        if let firstCheck = checklist.first(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) {
            return String(firstCheck.text.prefix(48))
        }
        return "新建\(kind.shortTitle)"
    }

    /// Second-line preview shown in list/gallery cards, with Markdown markers stripped.
    public var previewSnippet: String {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = body
            .split(whereSeparator: \.isNewline)
            .map { MarkdownParser.plainPreview(from: String($0)) }
            .filter { !$0.isEmpty && !isFenceOrRuleLine($0) }
        let bodyLines = cleanTitle.isEmpty ? Array(lines.dropFirst()) : lines
        if let line = bodyLines.first {
            return String(line.prefix(90))
        }
        if !checklist.isEmpty {
            let done = checklist.filter(\.isChecked).count
            let firstItem = checklist.first?.text.trimmingCharacters(in: .whitespaces) ?? ""
            return firstItem.isEmpty ? "清单 \(done)/\(checklist.count)" : "\(done)/\(checklist.count) · \(firstItem)"
        }
        return "暂无附加文本"
    }

    private func isFenceOrRuleLine(_ line: String) -> Bool {
        line.hasPrefix("```") || line.hasPrefix("~~~") || line == "---" || line == "***"
    }

    public var characterCount: Int {
        let combined = title + body + checklist.map(\.text).joined()
        return combined.filter { !$0.isWhitespace && !$0.isNewline }.count
    }

    /// Extracts inline `#标签` tokens while ignoring Markdown `# Heading` lines.
    public var extractedTags: [String] {
        let source = title + "\n" + body
        var result: [String] = []
        var seen = Set<String>()
        let chars = Array(source)
        var i = 0
        while i < chars.count {
            if chars[i] == "#" {
                let prevIsBoundary = (i == 0) || chars[i - 1].isWhitespace || chars[i - 1].isNewline || chars[i - 1].isPunctuation
                let prevIsHash = (i > 0 && chars[i - 1] == "#")
                if prevIsBoundary && !prevIsHash {
                    var j = i + 1
                    while j < chars.count {
                        let ch = chars[j]
                        if ch.isLetter || ch.isNumber || ch == "_" || ch == "-" {
                            j += 1
                        } else {
                            break
                        }
                    }
                    if j > i + 1 {
                        let token = String(chars[(i + 1)..<min(j, i + 25)])
                        let key = token.lowercased()
                        if !seen.contains(key) {
                            seen.insert(key)
                            result.append(token)
                        }
                        i = j
                        continue
                    }
                }
            }
            i += 1
        }
        return result
    }
}

// MARK: - Persistence envelope

public struct PersistedState: Codable, Sendable {
    public var schemaVersion: Int
    public var tasks: [TaskItem]
    public var records: [FocusRecord]
    public var settings: AppSettings
    public var timer: TimerState
    public var selectedTaskID: UUID?
    public var notes: [NoteItem]
    public var noteFolders: [NoteFolder]
    public var dailyMetrics: [DailyMetricEntry]
    public var knowledgeSpaces: [KnowledgeSpace]
    public var knowledgeDocuments: [KnowledgeDocument]
    public var feedTopics: [FeedTopic]
    public var newsArticles: [NewsArticleItem]
    public var githubTrending: [GitHubTrendingRepo]
    public var agentSkills: [AgentSkillItem]
    public var skillCandidates: [SkillCandidateItem]
    public var companionMessages: [CompanionChatMessage]
    public var auditLogs: [AgentAuditLogEntry]

    public init(
        schemaVersion: Int = 2,
        tasks: [TaskItem],
        records: [FocusRecord],
        settings: AppSettings,
        timer: TimerState,
        selectedTaskID: UUID?,
        notes: [NoteItem] = [],
        noteFolders: [NoteFolder] = [],
        dailyMetrics: [DailyMetricEntry] = [],
        knowledgeSpaces: [KnowledgeSpace] = [],
        knowledgeDocuments: [KnowledgeDocument] = [],
        feedTopics: [FeedTopic] = [],
        newsArticles: [NewsArticleItem] = [],
        githubTrending: [GitHubTrendingRepo] = [],
        agentSkills: [AgentSkillItem] = [],
        skillCandidates: [SkillCandidateItem] = [],
        companionMessages: [CompanionChatMessage] = [],
        auditLogs: [AgentAuditLogEntry] = []
    ) {
        self.schemaVersion = schemaVersion
        self.tasks = tasks
        self.records = records
        self.settings = settings
        self.timer = timer
        self.selectedTaskID = selectedTaskID
        self.notes = notes
        self.noteFolders = noteFolders
        self.dailyMetrics = dailyMetrics
        self.knowledgeSpaces = knowledgeSpaces
        self.knowledgeDocuments = knowledgeDocuments
        self.feedTopics = feedTopics
        self.newsArticles = newsArticles
        self.githubTrending = githubTrending
        self.agentSkills = agentSkills
        self.skillCandidates = skillCandidates
        self.companionMessages = companionMessages
        self.auditLogs = auditLogs
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, tasks, records, settings, timer, selectedTaskID, notes, noteFolders
        case dailyMetrics, knowledgeSpaces, knowledgeDocuments
        case feedTopics, newsArticles, githubTrending
        case agentSkills, skillCandidates, companionMessages, auditLogs
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        tasks = try c.decodeIfPresent([TaskItem].self, forKey: .tasks) ?? []
        records = try c.decodeIfPresent([FocusRecord].self, forKey: .records) ?? []
        settings = try c.decodeIfPresent(AppSettings.self, forKey: .settings) ?? AppSettings()
        timer = try c.decodeIfPresent(TimerState.self, forKey: .timer) ?? TimerState()
        selectedTaskID = try c.decodeIfPresent(UUID.self, forKey: .selectedTaskID)
        notes = try c.decodeIfPresent([NoteItem].self, forKey: .notes) ?? []
        noteFolders = try c.decodeIfPresent([NoteFolder].self, forKey: .noteFolders) ?? []
        dailyMetrics = try c.decodeIfPresent([DailyMetricEntry].self, forKey: .dailyMetrics) ?? []
        knowledgeSpaces = try c.decodeIfPresent([KnowledgeSpace].self, forKey: .knowledgeSpaces) ?? []
        knowledgeDocuments = try c.decodeIfPresent([KnowledgeDocument].self, forKey: .knowledgeDocuments) ?? []
        feedTopics = try c.decodeIfPresent([FeedTopic].self, forKey: .feedTopics) ?? []
        newsArticles = try c.decodeIfPresent([NewsArticleItem].self, forKey: .newsArticles) ?? []
        githubTrending = try c.decodeIfPresent([GitHubTrendingRepo].self, forKey: .githubTrending) ?? []
        agentSkills = try c.decodeIfPresent([AgentSkillItem].self, forKey: .agentSkills) ?? []
        skillCandidates = try c.decodeIfPresent([SkillCandidateItem].self, forKey: .skillCandidates) ?? []
        companionMessages = try c.decodeIfPresent([CompanionChatMessage].self, forKey: .companionMessages) ?? []
        auditLogs = try c.decodeIfPresent([AgentAuditLogEntry].self, forKey: .auditLogs) ?? []
    }
}

public enum StoreEvent: Equatable, Sendable {
    case focusCompleted(
        taskTitle: String,
        completed: Bool,
        isEarly: Bool,
        completedBranches: Int,
        estimatedBranches: Int
    )
    case taskCompleted(taskTitle: String)
    case breakCompleted(wasLong: Bool)
    case focusStarted
    case breakStarted
    case paused
    case resumed
}
