import Foundation

// MARK: - Task Priority (LifeOS enhancement)

public enum TaskPriority: String, Codable, CaseIterable, Identifiable, Sendable {
    case high
    case medium
    case low
    case suggested

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .high: return "高"
        case .medium: return "中"
        case .low: return "低"
        case .suggested: return "建议"
        }
    }
}

// MARK: - Daily State Check-in (1-5 self-rating, LifeOS Section 4)

public enum DailyMetricKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case mood
    case energy
    case focus
    case health
    case satisfaction

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .mood: return "情绪"
        case .energy: return "精力"
        case .focus: return "专注度"
        case .health: return "睡眠与身体"
        case .satisfaction: return "今日充实感"
        }
    }

    public var detail: String {
        switch self {
        case .mood: return "今天整体的情绪基调（1 很低落 – 5 很愉悦）"
        case .energy: return "白天的体力与精神充沛程度"
        case .focus: return "投入做事时的注意力集中感受"
        case .health: return "昨晚睡眠恢复感与身体舒适度"
        case .satisfaction: return "对今天时间安排的主观接纳度"
        }
    }

    public var icon: String {
        switch self {
        case .mood: return "face.smiling"
        case .energy: return "bolt.fill"
        case .focus: return "scope"
        case .health: return "bed.double.fill"
        case .satisfaction: return "sparkles"
        }
    }

    public static func scoreDescription(_ score: Int) -> String {
        switch score {
        case 1: return "很不好"
        case 2: return "不太好"
        case 3: return "一般"
        case 4: return "不错"
        case 5: return "很好"
        default: return "未记录"
        }
    }
}

public struct DailyMetricEntry: Identifiable, Codable, Equatable, Sendable {
    /// Local date key in `"YYYY-MM-DD"` format.
    public var dateKey: String
    public var mood: Int?
    public var energy: Int?
    public var focus: Int?
    public var health: Int?
    public var satisfaction: Int?
    public var aiSummary: String?
    public var updatedAt: Date

    public var id: String { dateKey }

    public init(
        dateKey: String,
        mood: Int? = nil,
        energy: Int? = nil,
        focus: Int? = nil,
        health: Int? = nil,
        satisfaction: Int? = nil,
        aiSummary: String? = nil,
        updatedAt: Date = Date()
    ) {
        self.dateKey = dateKey
        self.mood = Self.clamp(mood)
        self.energy = Self.clamp(energy)
        self.focus = Self.clamp(focus)
        self.health = Self.clamp(health)
        self.satisfaction = Self.clamp(satisfaction)
        self.aiSummary = aiSummary
        self.updatedAt = updatedAt
    }

    public func score(for kind: DailyMetricKind) -> Int? {
        switch kind {
        case .mood: return mood
        case .energy: return energy
        case .focus: return focus
        case .health: return health
        case .satisfaction: return satisfaction
        }
    }

    public mutating func setScore(_ value: Int?, for kind: DailyMetricKind, at date: Date = Date()) {
        let clamped = Self.clamp(value)
        switch kind {
        case .mood: mood = clamped
        case .energy: energy = clamped
        case .focus: focus = clamped
        case .health: health = clamped
        case .satisfaction: satisfaction = clamped
        }
        updatedAt = date
    }

    public var hasAnyScore: Bool {
        mood != nil || energy != nil || focus != nil || health != nil || satisfaction != nil
    }

    private static func clamp(_ v: Int?) -> Int? {
        guard let v else { return nil }
        return min(5, max(1, v))
    }

    public static func key(for date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }
}

// MARK: - Note Image Attachments

public struct NoteAttachment: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var filename: String
    public var relativePath: String
    public var byteSize: Int
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        filename: String,
        relativePath: String,
        byteSize: Int,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.filename = filename
        self.relativePath = relativePath
        self.byteSize = byteSize
        self.createdAt = createdAt
    }
}

// MARK: - Explainable Insights (LifeOS Insights Engine)

public struct InsightEvidenceRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let value: String

    public init(label: String, value: String) {
        self.id = label
        self.label = label
        self.value = value
    }
}

public struct InsightPointValue: Identifiable, Equatable, Sendable {
    public let dateKey: String
    public let shortLabel: String
    public let value: Double?
    public let secondaryValue: Double?

    public var id: String { dateKey }

    public init(dateKey: String, shortLabel: String, value: Double?, secondaryValue: Double? = nil) {
        self.dateKey = dateKey
        self.shortLabel = shortLabel
        self.value = value
        self.secondaryValue = secondaryValue
    }
}

public struct ExplainableInsightCardData: Equatable, Sendable {
    public let title: String
    public let rangeLabel: String
    public let points: [InsightPointValue]
    public let movingAverage: [InsightPointValue]
    public let sampleCount: Int
    public let insufficient: Bool
    public let conclusion: String
    public let suggestedAction: String
    public let evidence: [InsightEvidenceRow]
    public let extraStats: [(label: String, value: String)]

    public static func == (lhs: ExplainableInsightCardData, rhs: ExplainableInsightCardData) -> Bool {
        lhs.title == rhs.title
            && lhs.rangeLabel == rhs.rangeLabel
            && lhs.points == rhs.points
            && lhs.movingAverage == rhs.movingAverage
            && lhs.sampleCount == rhs.sampleCount
            && lhs.insufficient == rhs.insufficient
            && lhs.conclusion == rhs.conclusion
            && lhs.suggestedAction == rhs.suggestedAction
            && lhs.evidence == rhs.evidence
    }
}

public enum InsightEngine {
    public static func buildMoodInsight(
        days: Int,
        now: Date,
        metrics: [DailyMetricEntry],
        notes: [NoteItem],
        calendar: Calendar = .autoupdatingCurrent
    ) -> ExplainableInsightCardData {
        let dates = dateList(days: days, endingAt: now, calendar: calendar)
        let byKey = Dictionary(uniqueKeysWithValues: metrics.map { ($0.dateKey, $0) })

        var rawPoints: [InsightPointValue] = []
        for d in dates {
            let key = DailyMetricEntry.key(for: d, calendar: calendar)
            let short = shortDateLabel(d, calendar: calendar)
            var score = byKey[key]?.mood.map(Double.init)
            // Fallback to diary mood emoji if explicit 1-5 wasn't tapped that day
            if score == nil, let noteMood = notes.first(where: { !$0.isTrashed && calendar.isDate($0.entryDate, inSameDayAs: d) && $0.mood != nil })?.mood {
                score = inferredScore(from: noteMood)
            }
            rawPoints.append(InsightPointValue(dateKey: key, shortLabel: short, value: score))
        }

        let samples = rawPoints.compactMap(\.value)
        let range = rangeLabel(dates: dates, calendar: calendar)
        guard !samples.isEmpty else {
            return ExplainableInsightCardData(
                title: "情绪趋势",
                rangeLabel: range,
                points: rawPoints,
                movingAverage: [],
                sampleCount: 0,
                insufficient: true,
                conclusion: "数据不足：这个时间段还没有记录情绪。",
                suggestedAction: "每天在「今日状态」或备忘日记中点选一次情绪，积累 3 天以上再看趋势。",
                evidence: [],
                extraStats: []
            )
        }

        let moving: [InsightPointValue] = rawPoints.enumerated().map { idx, pt in
            let start = max(0, idx - 6)
            let windowVals = rawPoints[start...idx].compactMap(\.value)
            let avg = windowVals.isEmpty ? nil : (windowVals.reduce(0, +) / Double(windowVals.count))
            return InsightPointValue(dateKey: pt.dateKey, shortLabel: pt.shortLabel, value: avg)
        }

        let avg = samples.reduce(0, +) / Double(samples.count)
        let mid = rawPoints.count / 2
        let firstHalf = rawPoints[..<mid].compactMap(\.value)
        let secondHalf = rawPoints[mid...].compactMap(\.value)
        var trend = "整体平稳"
        if !firstHalf.isEmpty && !secondHalf.isEmpty {
            let delta = (secondHalf.reduce(0, +) / Double(secondHalf.count)) - (firstHalf.reduce(0, +) / Double(firstHalf.count))
            if delta >= 0.45 { trend = "近期有所回升" }
            else if delta <= -0.45 { trend = "近期略有回落" }
        }

        let evidence = rawPoints.map {
            InsightEvidenceRow(label: $0.dateKey, value: $0.value.map { String(format: "%.0f 分", $0) } ?? "—")
        }

        return ExplainableInsightCardData(
            title: "情绪趋势",
            rangeLabel: range,
            points: rawPoints,
            movingAverage: moving,
            sampleCount: samples.count,
            insufficient: false,
            conclusion: String(format: "近 %d 天记录了 %d 天情绪，平均 %.1f 分（满分 5），%@。", days, samples.count, avg, trend),
            suggestedAction: "情绪偏低的日子，可以对照日历回看当天的任务密度与休息时长，找出可放松的一环。",
            evidence: evidence,
            extraStats: [(label: "平均情绪", value: String(format: "%.1f / 5", avg))]
        )
    }

    public static func buildEnergyLoadInsight(
        days: Int,
        now: Date,
        metrics: [DailyMetricEntry],
        tasks: [TaskItem],
        records: [FocusRecord],
        calendar: Calendar = .autoupdatingCurrent
    ) -> ExplainableInsightCardData {
        let dates = dateList(days: days, endingAt: now, calendar: calendar)
        let byKey = Dictionary(uniqueKeysWithValues: metrics.map { ($0.dateKey, $0) })

        var points: [InsightPointValue] = []
        var totalTasks = 0
        for d in dates {
            let key = DailyMetricEntry.key(for: d, calendar: calendar)
            let short = shortDateLabel(d, calendar: calendar)
            let energy = byKey[key]?.energy.map(Double.init)
            let dayTaskCount = tasks.filter { calendar.isDate($0.plannedDate, inSameDayAs: d) }.count
            totalTasks += dayTaskCount
            points.append(InsightPointValue(
                dateKey: key,
                shortLabel: short,
                value: energy,
                secondaryValue: Double(dayTaskCount)
            ))
        }

        let energySamples = points.compactMap(\.value)
        let range = rangeLabel(dates: dates, calendar: calendar)
        guard !energySamples.isEmpty else {
            return ExplainableInsightCardData(
                title: "精力与任务负荷",
                rangeLabel: range,
                points: points,
                movingAverage: [],
                sampleCount: 0,
                insufficient: true,
                conclusion: "数据不足：这个时间段还没有记录精力，暂不推断负荷结论。",
                suggestedAction: "在「今日状态」中随手记录精力分数，用来对照每天排了多少任务。",
                evidence: [],
                extraStats: []
            )
        }

        let avgEnergy = energySamples.reduce(0, +) / Double(energySamples.count)
        let avgTasks = Double(totalTasks) / Double(max(1, days))
        let evidence = points.map { pt in
            let eText = pt.value.map { String(format: "精力 %.0f 分", $0) } ?? "精力 —"
            let tCount = Int(pt.secondaryValue ?? 0)
            return InsightEvidenceRow(label: pt.dateKey, value: "\(eText) · 计划 \(tCount) 项")
        }

        let action = avgTasks >= 3.5
            ? "近期每日计划偏密，建议把最耗精力的 1 根树枝固定放在精力最高的上午时段。"
            : "当前任务排期密度适中，继续按精力节奏安排专注与休息。"

        return ExplainableInsightCardData(
            title: "精力与任务负荷",
            rangeLabel: range,
            points: points,
            movingAverage: [],
            sampleCount: energySamples.count,
            insufficient: false,
            conclusion: String(format: "近 %d 天平均精力 %.1f 分（满分 5），日均安排 %.1f 项计划。", days, avgEnergy, avgTasks),
            suggestedAction: action,
            evidence: evidence,
            extraStats: [
                (label: "平均精力", value: String(format: "%.1f 分", avgEnergy)),
                (label: "日均任务", value: String(format: "%.1f 项", avgTasks))
            ]
        )
    }

    public static func buildTaskCompletionInsight(
        days: Int,
        now: Date,
        tasks: [TaskItem],
        calendar: Calendar = .autoupdatingCurrent
    ) -> ExplainableInsightCardData {
        let dates = dateList(days: days, endingAt: now, calendar: calendar)
        var points: [InsightPointValue] = []
        var totalPlanned = 0
        var totalDone = 0
        var evidence: [InsightEvidenceRow] = []

        for d in dates {
            let key = DailyMetricEntry.key(for: d, calendar: calendar)
            let short = shortDateLabel(d, calendar: calendar)
            let dayTasks = tasks.filter { calendar.isDate($0.plannedDate, inSameDayAs: d) }
            let done = dayTasks.filter(\.isCompleted).count
            let count = dayTasks.count
            totalPlanned += count
            totalDone += done
            let rate: Double? = count > 0 ? (Double(done) / Double(count) * 100.0) : nil
            points.append(InsightPointValue(dateKey: key, shortLabel: short, value: rate, secondaryValue: Double(count)))
            evidence.append(InsightEvidenceRow(
                label: key,
                value: count > 0 ? String(format: "%d / %d（%.0f%%）", done, count, rate ?? 0) : "无计划"
            ))
        }

        let range = rangeLabel(dates: dates, calendar: calendar)
        guard totalPlanned > 0 else {
            return ExplainableInsightCardData(
                title: "计划完成率",
                rangeLabel: range,
                points: points,
                movingAverage: [],
                sampleCount: 0,
                insufficient: true,
                conclusion: "数据不足：这个时间段还没有安排计划任务。",
                suggestedAction: "在「今日」或「日历」中添加任务后，这里会真实统计完成比例。",
                evidence: [],
                extraStats: []
            )
        }

        let overallRate = Double(totalDone) / Double(totalPlanned) * 100.0
        let activeDays = points.filter { $0.value != nil }.count
        let action = overallRate < 68
            ? "可以把大任务拆成 1–2 枝可完成的小目标，或给最关键的一项标为「高优先级」。"
            : "完成率保持良好，说明当前的计划颗粒度很适合你的节奏。"

        return ExplainableInsightCardData(
            title: "计划完成率",
            rangeLabel: range,
            points: points,
            movingAverage: [],
            sampleCount: activeDays,
            insufficient: false,
            conclusion: String(format: "近 %d 天共安排 %d 项计划，已完成 %d 项，总体完成率 %.0f%%。", days, totalPlanned, totalDone, overallRate),
            suggestedAction: action,
            evidence: evidence,
            extraStats: [(label: "总体完成率", value: String(format: "%.0f%%", overallRate))]
        )
    }

    public static func buildJournalAndFocusStreakInsight(
        days: Int,
        now: Date,
        notes: [NoteItem],
        records: [FocusRecord],
        calendar: Calendar = .autoupdatingCurrent
    ) -> ExplainableInsightCardData {
        let dates = dateList(days: days, endingAt: now, calendar: calendar)
        let activeNotes = notes.filter { !$0.isTrashed && !$0.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        var points: [InsightPointValue] = []
        var evidence: [InsightEvidenceRow] = []
        var activeDayFlags: [Bool] = []

        for d in dates {
            let key = DailyMetricEntry.key(for: d, calendar: calendar)
            let short = shortDateLabel(d, calendar: calendar)
            let dayNotes = activeNotes.filter { calendar.isDate($0.entryDate, inSameDayAs: d) }
            let hasNote = !dayNotes.isEmpty
            let backfilled = dayNotes.contains {
                calendar.startOfDay(for: $0.createdAt) > calendar.startOfDay(for: $0.entryDate)
            }
            let hasFocus = records.contains { $0.actualSeconds > 0 && calendar.isDate($0.endedAt, inSameDayAs: d) }
            let recorded = hasNote || hasFocus
            activeDayFlags.append(recorded)

            let val: Double = hasNote ? (backfilled ? 0.7 : 1.0) : (hasFocus ? 0.5 : 0.0)
            points.append(InsightPointValue(dateKey: key, shortLabel: short, value: val))

            let statusText: String
            if hasNote && hasFocus {
                statusText = backfilled ? "有日记（补写）+ 专注" : "有日记 + 专注"
            } else if hasNote {
                statusText = backfilled ? "有备忘日记（补写）" : "有备忘日记"
            } else if hasFocus {
                statusText = "有专注记录"
            } else {
                statusText = "未记录"
            }
            evidence.append(InsightEvidenceRow(label: key, value: statusText))
        }

        let range = rangeLabel(dates: dates, calendar: calendar)
        let sampleDays = activeDayFlags.filter { $0 }.count
        guard sampleDays > 0 else {
            return ExplainableInsightCardData(
                title: "记录与生长连续性",
                rangeLabel: range,
                points: points,
                movingAverage: [],
                sampleCount: 0,
                insufficient: true,
                conclusion: "数据不足：这段时间还没有写下日记或专注记录。",
                suggestedAction: "每天留 2 分钟在「备忘」写三句话或完成一枝专注，即可点亮连续记录。",
                evidence: [],
                extraStats: []
            )
        }

        var longest = 0
        var run = 0
        for flag in activeDayFlags {
            run = flag ? (run + 1) : 0
            longest = max(longest, run)
        }
        var current = 0
        if let lastTrueIdx = activeDayFlags.lastIndex(of: true),
           lastTrueIdx >= activeDayFlags.count - 2 {
            var idx = lastTrueIdx
            while idx >= 0 && activeDayFlags[idx] {
                current += 1
                idx -= 1
            }
        }
        let recent7 = activeDayFlags.suffix(7).filter { $0 }.count

        return ExplainableInsightCardData(
            title: "记录与生长连续性",
            rangeLabel: range,
            points: points,
            movingAverage: [],
            sampleCount: sampleDays,
            insufficient: false,
            conclusion: "当前连续沉淀 \(current) 天，最长连续 \(longest) 天，近 7 天活跃 \(recent7) 天。",
            suggestedAction: recent7 < 5 ? "哪怕只写一句心情或专注 15 分钟，也能帮未来的自己留住线索。" : "记录节奏非常稳定，周末可以翻看「备忘」做一次周回顾。",
            evidence: evidence,
            extraStats: [
                (label: "当前连续", value: "\(current) 天"),
                (label: "最长连续", value: "\(longest) 天"),
                (label: "近 7 天", value: "\(recent7) 天")
            ]
        )
    }

    private static func inferredScore(from mood: NoteMood) -> Double {
        switch mood {
        case .happy, .energized: return 5
        case .focused, .calm: return 4
        case .thoughtful: return 3
        case .tired: return 2
        case .low: return 1
        }
    }

    private static func dateList(days: Int, endingAt end: Date, calendar: Calendar) -> [Date] {
        let endDay = calendar.startOfDay(for: end)
        return stride(from: max(1, days) - 1, through: 0, by: -1).compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: endDay)
        }
    }

    private static func shortDateLabel(_ date: Date, calendar: Calendar) -> String {
        let m = calendar.component(.month, from: date)
        let d = calendar.component(.day, from: date)
        return "\(m)/\(d)"
    }

    private static func rangeLabel(dates: [Date], calendar: Calendar) -> String {
        guard let first = dates.first, let last = dates.last else { return "" }
        return "\(DailyMetricEntry.key(for: first, calendar: calendar)) ~ \(DailyMetricEntry.key(for: last, calendar: calendar))"
    }
}

// MARK: - Knowledge Base & Local RAG Models

public struct KnowledgeSpace: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var subtitle: String
    public var icon: String
    public var allowedAgentIDs: [String]
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        subtitle: String = "",
        icon: String = "book.closed.fill",
        allowedAgentIDs: [String] = ["supervisor", "planner", "reviewer"],
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.icon = icon
        self.allowedAgentIDs = allowedAgentIDs
        self.updatedAt = updatedAt
    }

    public static func defaultSpaces(at date: Date = Date()) -> [KnowledgeSpace] {
        [
            KnowledgeSpace(name: "技术学习", subtitle: "架构、编程笔记与论文摘录", icon: "terminal.fill", updatedAt: date),
            KnowledgeSpace(name: "时间管理", subtitle: "专注方法、复盘框架与效率习惯", icon: "clock.badge.checkmark.fill", updatedAt: date),
            KnowledgeSpace(name: "心理成长", subtitle: "情绪觉察、自我关怀与阅读思考", icon: "heart.text.square.fill", updatedAt: date),
            KnowledgeSpace(name: "生活与户外", subtitle: "徒步清单、运动恢复与日常灵感", icon: "figure.hiking", updatedAt: date),
            KnowledgeSpace(name: "求职与规划", subtitle: "年度目标、项目总结与面试复盘", icon: "briefcase.fill", updatedAt: date)
        ]
    }
}

public struct KnowledgeChunk: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var order: Int
    public var headingPath: String
    public var content: String
    public var tokenEstimate: Int

    public init(
        id: UUID = UUID(),
        order: Int,
        headingPath: String,
        content: String,
        tokenEstimate: Int? = nil
    ) {
        self.id = id
        self.order = order
        self.headingPath = headingPath
        self.content = content
        self.tokenEstimate = tokenEstimate ?? max(1, content.count / 2)
    }
}

public enum KnowledgeDocStatus: String, Codable, Sendable {
    case ready
    case failed

    public var label: String {
        switch self {
        case .ready: return "已解析"
        case .failed: return "解析失败"
        }
    }
}

public struct KnowledgeDocument: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var spaceID: UUID
    public var title: String
    public var fileType: String
    public var sourceURL: String?
    public var storedRelativePath: String?
    public var status: KnowledgeDocStatus
    public var errorMessage: String?
    public var chunks: [KnowledgeChunk]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        spaceID: UUID,
        title: String,
        fileType: String = "md",
        sourceURL: String? = nil,
        storedRelativePath: String? = nil,
        status: KnowledgeDocStatus = .ready,
        errorMessage: String? = nil,
        chunks: [KnowledgeChunk] = [],
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.spaceID = spaceID
        self.title = title
        self.fileType = fileType
        self.sourceURL = sourceURL
        self.storedRelativePath = storedRelativePath
        self.status = status
        self.errorMessage = errorMessage
        self.chunks = chunks
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }
}

public struct KnowledgeSearchHit: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let documentID: UUID
    public let documentTitle: String
    public let spaceName: String
    public let headingPath: String
    public let snippet: String
    public let score: Double
}

// MARK: - Daily Feed & GitHub Trending Models

public struct FeedTopic: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var keywords: [String]
    public var rssURL: String?
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        keywords: [String],
        rssURL: String? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.keywords = keywords
        self.rssURL = rssURL
        self.isEnabled = isEnabled
    }

    public static func defaultTopics() -> [FeedTopic] {
        [
            FeedTopic(name: "AI Agent", keywords: ["agent", "llm", "mcp", "rag", "claude", "openai", "deepseek"], rssURL: "https://hnrss.org/newest?q=LLM+OR+Agent"),
            FeedTopic(name: "Swift & macOS", keywords: ["swift", "swiftui", "macos", "apple"], rssURL: "https://hnrss.org/newest?q=SwiftUI+OR+macOS"),
            FeedTopic(name: "C++ & 系统", keywords: ["c++", "rust", "linux", "postgres", "performance"], rssURL: "https://hnrss.org/newest?q=Postgres+OR+Cpp"),
            FeedTopic(name: "ROS2 & 机器人", keywords: ["ros", "robotics", "embodied", "slam"], rssURL: "https://hnrss.org/newest?q=Robotics"),
            FeedTopic(name: "心理与专注", keywords: ["focus", "habit", "mindfulness", "sleep", "attention"], rssURL: nil),
            FeedTopic(name: "户外运动", keywords: ["hiking", "trail", "running", "outdoor"], rssURL: nil)
        ]
    }
}

public struct NewsArticleItem: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var summary: String
    public var source: String
    public var url: String
    public var publishedLabel: String
    public var topicName: String
    public var whyRelevant: String
    public var isSaved: Bool
    public var fetchedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        summary: String,
        source: String,
        url: String,
        publishedLabel: String,
        topicName: String,
        whyRelevant: String = "",
        isSaved: Bool = false,
        fetchedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.summary = summary
        self.source = source
        self.url = url
        self.publishedLabel = publishedLabel
        self.topicName = topicName
        self.whyRelevant = whyRelevant
        self.isSaved = isSaved
        self.fetchedAt = fetchedAt
    }
}

public struct GitHubTrendingRepo: Identifiable, Codable, Equatable, Sendable {
    public var id: String { fullName }
    public var fullName: String
    public var description: String
    public var language: String
    public var stars: Int
    public var url: String
    public var fetchedAt: Date

    public init(
        fullName: String,
        description: String,
        language: String,
        stars: Int,
        url: String,
        fetchedAt: Date = Date()
    ) {
        self.fullName = fullName
        self.description = description
        self.language = language
        self.stars = stars
        self.url = url
        self.fetchedAt = fetchedAt
    }
}

// MARK: - Controlled Agents, Skills, Proposals & Audit Logs

public enum AgentDataScope: String, Codable, CaseIterable, Identifiable, Sendable {
    case notes
    case metrics
    case tasks
    case knowledge

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .notes: return "备忘与日记"
        case .metrics: return "每日状态指标"
        case .tasks: return "计划与专注记录"
        case .knowledge: return "个人知识库"
        }
    }
}

public struct AgentSkillItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String { name }
    public var name: String
    public var displayTitle: String
    public var description: String
    public var version: String
    public var permission: String
    public var triggers: [String]
    public var instructions: String
    public var isEnabled: Bool
    public var allowedScopes: [AgentDataScope]
    public var isBuiltin: Bool

    public init(
        name: String,
        displayTitle: String,
        description: String,
        version: String = "1.0.0",
        permission: String = "propose",
        triggers: [String] = [],
        instructions: String = "",
        isEnabled: Bool = true,
        allowedScopes: [AgentDataScope] = [.tasks, .metrics],
        isBuiltin: Bool = true
    ) {
        self.name = name
        self.displayTitle = displayTitle
        self.description = description
        self.version = version
        self.permission = permission
        self.triggers = triggers
        self.instructions = instructions
        self.isEnabled = isEnabled
        self.allowedScopes = allowedScopes
        self.isBuiltin = isBuiltin
    }

    public static func defaultSkills() -> [AgentSkillItem] {
        [
            AgentSkillItem(
                name: "daily-plan",
                displayTitle: "每日规划 Agent",
                description: "读取今日任务与精力趋势，生成建议时间块（需确认后采纳，绝不自动覆盖日程）。",
                version: "1.0.0",
                permission: "propose",
                triggers: ["安排今天", "安排明天", "今日计划", "时间块"],
                instructions: "根据用户的未完成任务与近期精力表现，给出 1-2 个合理的专注时间块建议。",
                isEnabled: true,
                allowedScopes: [.tasks, .metrics]
            ),
            AgentSkillItem(
                name: "journal-insight",
                displayTitle: "日记洞察 Agent",
                description: "整理已授权日记与状态摘要，提炼主题与温和反思问题，不改写用户原文。",
                version: "1.0.0",
                permission: "read",
                triggers: ["总结今天", "分析今日", "日记总结"],
                instructions: "用温和、克制、非评判的语气总结用户今天记录的事实与状态。",
                isEnabled: true,
                allowedScopes: [.notes, .metrics, .tasks]
            ),
            AgentSkillItem(
                name: "weekly-review",
                displayTitle: "周度回顾 Skill",
                description: "汇总近 7 天专注、指标与任务完成情况，输出结论、依据与下周可选行动。",
                version: "1.0.0",
                permission: "read",
                triggers: ["周回顾", "回顾这周", "本周总结"],
                instructions: "按 1.本周结论 2.依据数据 3.下周可选行动 三段式输出简洁回顾。",
                isEnabled: true,
                allowedScopes: [.tasks, .metrics, .notes]
            ),
            AgentSkillItem(
                name: "study-planner",
                displayTitle: "学习拆解 Skill",
                description: "按目标把学习内容拆解为可执行树枝专注块与间隔复习提案。",
                version: "1.0.0",
                permission: "propose",
                triggers: ["学习计划", "复习安排", "拆解学习"],
                instructions: "把复杂学习主题拆成 25-45 分钟一枝的具体任务提案。",
                isEnabled: true,
                allowedScopes: [.tasks, .knowledge]
            ),
            AgentSkillItem(
                name: "job-tracker",
                displayTitle: "求职与面试复盘 Skill",
                description: "整理投递跟进计划与面试复盘结构模板。",
                version: "1.0.0",
                permission: "propose",
                triggers: ["求职", "面试复盘"],
                instructions: "帮助用户梳理面试要点并生成跟进任务提案。",
                isEnabled: false,
                allowedScopes: [.tasks, .knowledge]
            ),
            AgentSkillItem(
                name: "psych-companion",
                displayTitle: "情绪陪伴支持（非医疗）",
                description: "提供温和共情与呼吸/休息自助建议；内置高风险安全拦截守卫，不作任何医学诊断。",
                version: "1.0.0",
                permission: "read",
                triggers: ["焦虑", "压力大", "累", "情绪"],
                instructions: "声明非医疗服务，温和倾听并给出低负担的休息或散步建议。",
                isEnabled: true,
                allowedScopes: [.metrics]
            )
        ]
    }
}

public struct SkillCandidateItem: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var name: String
    public var description: String
    public var status: String // "pending" | "approved" | "rejected"

    public init(id: String, name: String, description: String, status: String = "pending") {
        self.id = id
        self.name = name
        self.description = description
        self.status = status
    }

    public static func defaultCandidates() -> [SkillCandidateItem] {
        [
            SkillCandidateItem(id: "cand-outdoor", name: "outdoor-recovery", description: "结合周末空闲与近期疲劳度，生成城市散步或徒步准备清单提案。"),
            SkillCandidateItem(id: "cand-reading", name: "knowledge-digest", description: "从最近导入知识库的文档中提取 3 条可落地的行动卡片。")
        ]
    }
}

public enum ProposalStatus: String, Codable, Sendable {
    case pending
    case adopted
    case ignored
}

public struct TaskActionProposal: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var targetDate: Date
    public var scheduledMinutesOfDay: Int?
    public var estimatedBranches: Int
    public var minutesPerBranch: Int
    public var priority: TaskPriority
    public var reason: String
    public var status: ProposalStatus

    public init(
        id: UUID = UUID(),
        title: String,
        targetDate: Date,
        scheduledMinutesOfDay: Int? = 9 * 60 + 30,
        estimatedBranches: Int = 1,
        minutesPerBranch: Int = 30,
        priority: TaskPriority = .high,
        reason: String = "",
        status: ProposalStatus = .pending
    ) {
        self.id = id
        self.title = title
        self.targetDate = targetDate
        self.scheduledMinutesOfDay = scheduledMinutesOfDay
        self.estimatedBranches = estimatedBranches
        self.minutesPerBranch = minutesPerBranch
        self.priority = priority
        self.reason = reason
        self.status = status
    }

    public var timeRangeLabel: String {
        guard let startMins = scheduledMinutesOfDay else { return "全天待办" }
        let endMins = min(23 * 60 + 59, startMins + estimatedBranches * minutesPerBranch)
        return String(format: "%02d:%02d - %02d:%02d", startMins / 60, startMins % 60, endMins / 60, endMins % 60)
    }
}

public struct CompanionCitation: Identifiable, Codable, Equatable, Sendable {
    public var id: String { label }
    public var label: String
    public var detail: String

    public init(label: String, detail: String) {
        self.label = label
        self.detail = detail
    }
}

public struct CompanionChatMessage: Identifiable, Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    public var id: UUID
    public var role: Role
    public var text: String
    public var agentName: String?
    public var providerBadge: String?
    public var citations: [CompanionCitation]
    public var proposal: TaskActionProposal?
    public var isSafetyNotice: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        agentName: String? = nil,
        providerBadge: String? = nil,
        citations: [CompanionCitation] = [],
        proposal: TaskActionProposal? = nil,
        isSafetyNotice: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.agentName = agentName
        self.providerBadge = providerBadge
        self.citations = citations
        self.proposal = proposal
        self.isSafetyNotice = isSafetyNotice
        self.createdAt = createdAt
    }
}

public struct AgentAuditLogEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var timestamp: Date
    public var actor: String
    public var action: String
    public var scopeSummary: String

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        actor: String,
        action: String,
        scopeSummary: String
    ) {
        self.id = id
        self.timestamp = timestamp
        self.actor = actor
        self.action = action
        self.scopeSummary = scopeSummary
    }
}
