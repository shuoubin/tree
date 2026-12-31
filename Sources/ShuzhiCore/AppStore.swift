import Foundation
import Combine

/// The single local source of truth for 「树枝」.
///
/// The shipping app persists state to the local PostgreSQL container through
/// `PostgresStore`; unit tests use `InMemoryStateStore` or the separate
/// `shuzhi_test` database.
@MainActor
public final class AppStore: ObservableObject {
    @Published public internal(set) var tasks: [TaskItem] = []
    @Published public internal(set) var records: [FocusRecord] = []
    @Published public internal(set) var notes: [NoteItem] = []
    @Published public internal(set) var noteFolders: [NoteFolder] = []
    @Published public internal(set) var dailyMetrics: [DailyMetricEntry] = []
    @Published public internal(set) var knowledgeSpaces: [KnowledgeSpace] = []
    @Published public internal(set) var knowledgeDocuments: [KnowledgeDocument] = []
    @Published public internal(set) var feedTopics: [FeedTopic] = []
    @Published public internal(set) var newsArticles: [NewsArticleItem] = []
    @Published public internal(set) var githubTrending: [GitHubTrendingRepo] = []
    @Published public internal(set) var agentSkills: [AgentSkillItem] = []
    @Published public internal(set) var skillCandidates: [SkillCandidateItem] = []
    @Published public internal(set) var companionMessages: [CompanionChatMessage] = []
    @Published public internal(set) var auditLogs: [AgentAuditLogEntry] = []
    @Published public internal(set) var isRefreshingFeed = false
    @Published public internal(set) var isCompanionThinking = false
    @Published public internal(set) var settings: AppSettings = AppSettings()
    @Published public private(set) var timer: TimerState = TimerState()
    @Published public private(set) var selectedTaskID: UUID?
    /// Refreshed by the ticker; views read this to recompute countdowns.
    @Published public private(set) var now: Date = Date()
    /// Non-nil when PostgreSQL could not be reached or a write failed.
    @Published public private(set) var storageError: String?
    /// True while starting Docker / PostgreSQL and reconnecting in the background.
    @Published public private(set) var isReconnectingStorage = false

    public var eventHandler: ((StoreEvent) -> Void)?
    /// Human-readable description shown in Settings.
    public let storageName: String

    private let storage: any StateStorage
    private var storageReady = false
    private var ticker: Timer?
    internal let calendar = Calendar.autoupdatingCurrent

    // MARK: Init / persistence

    public init(
        storage: any StateStorage = PostgresStore(),
        tickerEnabled: Bool = true,
        launchDate: Date = Date()
    ) {
        self.storage = storage
        self.storageName = storage.displayName

        let loaded: PersistedState?
        do {
            loaded = try storage.load()
            storageReady = true
            storageError = nil
        } catch {
            loaded = nil
            storageReady = false
            storageError = "无法连接 PostgreSQL。请确认 Docker 与 shuzhi-postgres 容器已启动（运行 ./scripts/db_up.sh），然后重新打开树枝。"
            fputs("[Shuzhi] PostgreSQL load failed: \(error)\n", stderr)
        }

        tasks = loaded?.tasks ?? []
        records = loaded?.records ?? []
        notes = loaded?.notes ?? []
        noteFolders = loaded?.noteFolders ?? []
        dailyMetrics = loaded?.dailyMetrics ?? []
        knowledgeSpaces = loaded?.knowledgeSpaces ?? []
        knowledgeDocuments = loaded?.knowledgeDocuments ?? []
        feedTopics = loaded?.feedTopics ?? []
        newsArticles = loaded?.newsArticles ?? []
        githubTrending = loaded?.githubTrending ?? []
        agentSkills = loaded?.agentSkills ?? []
        skillCandidates = loaded?.skillCandidates ?? []
        companionMessages = loaded?.companionMessages ?? []
        auditLogs = loaded?.auditLogs ?? []
        settings = loaded?.settings ?? AppSettings()
        timer = loaded?.timer ?? TimerState()
        selectedTaskID = loaded?.selectedTaskID
        now = launchDate

        bootstrapLifeOSDefaultsIfNeeded(at: launchDate)

        sanitizeSettings()
        if storageReady {
            reconcileAfterLaunch(at: now)
        }
        normalizeSelection()

        if tickerEnabled {
            startTicker()
            if !storageReady, storage is PostgresStore {
                reconnectStorage()
            }
        }
    }

    /// Starts Docker / PostgreSQL in the background if needed and reloads state
    /// once the database becomes reachable, without requiring an app restart.
    public func reconnectStorage() {
        guard !isReconnectingStorage else { return }
        if storageReady, storageError == nil { return }

        isReconnectingStorage = true
        storageError = "正在启动本机 PostgreSQL（Docker）并连接数据库…"

        let pgDatabase = (storage as? PostgresStore)?.databaseName ?? PostgresConfig.userDatabase
        let pgContainer = (storage as? PostgresStore)?.containerName ?? PostgresConfig.containerName
        let isPostgres = storage is PostgresStore

        Task.detached(priority: .userInitiated) { [weak self] in
            if isPostgres {
                _ = PostgresStore.ensureServiceRunningInBackground(
                    containerName: pgContainer,
                    databaseName: pgDatabase
                )
            }
            await MainActor.run { [weak self] in
                self?.finishStorageReconnect()
            }
        }
    }

    private func finishStorageReconnect() {
        defer { isReconnectingStorage = false }
        if storageReady {
            saveNow()
            return
        }
        do {
            let loaded = try storage.load()
            storageReady = true
            storageError = nil
            let current = Date()
            now = current
            tasks = loaded?.tasks ?? []
            records = loaded?.records ?? []
            notes = loaded?.notes ?? []
            noteFolders = loaded?.noteFolders ?? []
            dailyMetrics = loaded?.dailyMetrics ?? []
            knowledgeSpaces = loaded?.knowledgeSpaces ?? []
            knowledgeDocuments = loaded?.knowledgeDocuments ?? []
            feedTopics = loaded?.feedTopics ?? []
            newsArticles = loaded?.newsArticles ?? []
            githubTrending = loaded?.githubTrending ?? []
            agentSkills = loaded?.agentSkills ?? []
            skillCandidates = loaded?.skillCandidates ?? []
            companionMessages = loaded?.companionMessages ?? []
            auditLogs = loaded?.auditLogs ?? []
            settings = loaded?.settings ?? AppSettings()
            timer = loaded?.timer ?? TimerState()
            selectedTaskID = loaded?.selectedTaskID
            bootstrapLifeOSDefaultsIfNeeded(at: current)
            sanitizeSettings()
            reconcileAfterLaunch(at: current)
            normalizeSelection()
        } catch {
            storageError = "无法连接 PostgreSQL。请确认 Docker Desktop 已启动（或运行 ./scripts/db_up.sh），然后点击「启动并重连」。"
            fputs("[Shuzhi] PostgreSQL reconnect failed: \(error)\n", stderr)
        }
    }

    public func saveNow() {
        guard storageReady else { return }
        let state = PersistedState(
            tasks: tasks,
            records: records,
            settings: settings,
            timer: timer,
            selectedTaskID: selectedTaskID,
            notes: notes,
            noteFolders: noteFolders,
            dailyMetrics: dailyMetrics,
            knowledgeSpaces: knowledgeSpaces,
            knowledgeDocuments: knowledgeDocuments,
            feedTopics: feedTopics,
            newsArticles: newsArticles,
            githubTrending: githubTrending,
            agentSkills: agentSkills,
            skillCandidates: skillCandidates,
            companionMessages: companionMessages,
            auditLogs: auditLogs
        )
        do {
            try storage.save(state)
            if storageError != nil {
                storageError = nil
            }
        } catch {
            storageError = "保存到 PostgreSQL 失败：\(error.localizedDescription)"
            fputs("[Shuzhi] PostgreSQL save failed: \(error)\n", stderr)
        }
    }

    private func save() {
        saveNow()
    }

    private func startTicker() {
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleRealtimeTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// Coalesces 4Hz timer wakes so `@Published var now` only fires when the
    /// visible 1-second countdown changes, a timer finishes, a minute rolls
    /// over while idle, or midnight crosses into a new calendar day.
    private func handleRealtimeTick() {
        let current = Date()
        if !calendar.isDate(now, inSameDayAs: current) {
            tick(at: current)
            return
        }
        if let end = timer.endDate {
            if current >= end || timer.remaining(at: current) != timer.remaining(at: now) {
                tick(at: current)
            }
            return
        }
        if current.timeIntervalSince(now) >= 60 {
            tick(at: current)
        }
    }

    /// Handles a timer that elapsed while the app was closed, clears stale
    /// previous-day waiting breaks, and splits any prior-day completed branches
    /// out of tasks carried over onto today.
    private func reconcileAfterLaunch(at date: Date) {
        var mutated = false
        if let end = timer.endDate, date >= end {
            switch timer.phase {
            case .focus:
                completeFocus(endedAt: end, autoStartBreak: false, currentDate: date)
                mutated = true
            case .shortBreak, .longBreak:
                completeBreak(at: date)
                mutated = true
            case .idle:
                timer.endDate = nil
                mutated = true
            }
        }
        if reconcileCarriedOverTasksWithPriorRecords(at: date) {
            mutated = true
        }
        if clearCrossDayStaleTimerIfNeeded(at: date) {
            mutated = true
        }
        if mutated {
            save()
        }
    }

    /// Ensures tasks carried over onto `date` only display today's remaining /
    /// completed branches rather than carrying yesterday's `completedPomodoros`
    /// onto today's plan.
    private func reconcileCarriedOverTasksWithPriorRecords(at date: Date) -> Bool {
        let todayStart = calendar.startOfDay(for: date)
        var changed = false
        var archivedTasks: [TaskItem] = []

        for index in tasks.indices {
            let task = tasks[index]
            guard calendar.isDate(task.plannedDate, inSameDayAs: date),
                  task.completedPomodoros > 0 else { continue }

            let taskCompletedRecords = records.filter { $0.taskID == task.id && $0.completed }
            let priorRecords = taskCompletedRecords.filter { $0.endedAt < todayStart }
            guard !priorRecords.isEmpty else { continue }

            let todayDone = taskCompletedRecords.filter { calendar.isDate($0.endedAt, inSameDayAs: date) }.count
            let priorDone = min(task.completedPomodoros, priorRecords.count)
            guard priorDone > 0, task.completedPomodoros >= priorDone + todayDone else { continue }

            let priorDay = priorRecords.map(\.endedAt).max() ?? task.createdAt
            archivedTasks.append(TaskItem(
                title: task.title,
                estimatedPomodoros: priorDone,
                completedPomodoros: priorDone,
                isCompleted: true,
                createdAt: task.createdAt,
                completedAt: priorDay,
                minutesPerBranch: task.minutesPerBranch,
                plannedDate: priorDay,
                scheduledMinutesOfDay: task.scheduledMinutesOfDay,
                priority: task.priority
            ))

            let remainingTarget = max(max(1, todayDone), task.estimatedPomodoros - priorDone)
            tasks[index].estimatedPomodoros = remainingTarget
            tasks[index].completedPomodoros = todayDone
            changed = true
        }

        if !archivedTasks.isEmpty {
            tasks.append(contentsOf: archivedTasks)
            let todayTotalDone = completedRecords(on: date)
            if timer.phase != .focus && timer.cycleCount > todayTotalDone {
                timer = TimerState(
                    phase: .idle,
                    cycleCount: todayTotalDone % max(1, settings.longBreakEvery),
                    updatedAt: date
                )
            }
        }
        return changed
    }

    @discardableResult
    private func clearCrossDayStaleTimerIfNeeded(at date: Date) -> Bool {
        guard timer.phase != .focus, timer.endDate == nil else { return false }
        let refDate = timer.updatedAt ?? records.map(\.endedAt).max()
        let isFromPreviousDay: Bool
        if let refDate {
            isFromPreviousDay = !calendar.isDate(refDate, inSameDayAs: date)
        } else {
            isFromPreviousDay = (timer.phase != .idle || timer.cycleCount > 0)
        }
        guard isFromPreviousDay else { return false }
        timer = TimerState(phase: .idle, cycleCount: 0, updatedAt: date)
        return true
    }

    // MARK: Tick

    public func tick(at date: Date = Date()) {
        let previousDate = now
        now = date
        if !calendar.isDate(previousDate, inSameDayAs: date) {
            let cleared = clearCrossDayStaleTimerIfNeeded(at: date)
            normalizeSelection()
            if cleared {
                save()
            }
        }
        guard let end = timer.endDate, date >= end else { return }

        switch timer.phase {
        case .focus:
            // If the Mac was asleep for a while, do not suddenly auto-start a
            // break hours later; just offer it in the UI.
            let onTime = date.timeIntervalSince(end) < 2
            completeFocus(
                endedAt: end,
                autoStartBreak: settings.autoStartBreak && onTime,
                currentDate: date
            )
        case .shortBreak, .longBreak:
            completeBreak(at: date)
        case .idle:
            timer.endDate = nil
        }
        save()
    }

    // MARK: Timer actions

    /// Starts a focus run. If a break was only suggested (`isWaitingForBreak`)
    /// and never started, starting a task automatically skips that break.
    @discardableResult
    public func startFocus(taskID: UUID, at date: Date = Date()) -> Bool {
        if timer.isWaitingForBreak {
            let wasLong = timer.phase == .longBreak
            let nextCycle = wasLong ? 0 : timer.cycleCount
            timer = TimerState(phase: .idle, cycleCount: nextCycle, updatedAt: date)
        }
        guard timer.phase == .idle else { return false }
        guard let task = tasks.first(where: { $0.id == taskID }), !task.isCompleted else { return false }

        now = date
        let total = seconds(fromMinutes: task.effectiveBranchMinutes(defaultValue: settings.focusMinutes))
        timer = TimerState(
            phase: .focus,
            taskID: task.id,
            taskTitle: task.title,
            totalSeconds: total,
            remainingSeconds: total,
            endDate: date.addingTimeInterval(TimeInterval(total)),
            focusStartedAt: date,
            cycleCount: timer.cycleCount,
            breakReady: false,
            updatedAt: date
        )
        selectedTaskID = task.id
        save()
        eventHandler?(.focusStarted)
        return true
    }

    /// Pause a running focus or break.
    public func pause(at date: Date = Date()) {
        guard timer.phase != .idle, timer.endDate != nil else { return }
        let remaining = timer.remaining(at: date)
        now = date
        timer.remainingSeconds = max(0, remaining)
        timer.endDate = nil
        save()
        eventHandler?(.paused)
    }

    /// Resume a paused focus or break.
    public func resume(at date: Date = Date()) {
        guard timer.phase != .idle, timer.endDate == nil, !timer.breakReady else { return }
        guard timer.remainingSeconds > 0 else { return }
        now = date
        timer.endDate = date.addingTimeInterval(TimeInterval(timer.remainingSeconds))
        save()
        eventHandler?(.resumed)
    }

    /// Starts a suggested break, or resumes a paused one.
    public func startBreak(at date: Date = Date()) {
        guard timer.phase.isBreak, timer.endDate == nil else { return }
        let seconds = timer.breakReady ? timer.totalSeconds : timer.remainingSeconds
        guard seconds > 0 else { return }
        now = date
        timer.remainingSeconds = seconds
        timer.breakReady = false
        timer.endDate = date.addingTimeInterval(TimeInterval(seconds))
        save()
        eventHandler?(.breakStarted)
    }

    /// Convenience for a single primary button.
    public func togglePause(at date: Date = Date()) {
        if timer.phase.isBreak, timer.breakReady, timer.endDate == nil {
            startBreak(at: date)
        } else if timer.endDate != nil {
            pause(at: date)
        } else if timer.phase != .idle {
            resume(at: date)
        }
    }

    /// Ends the current focus early. Elapsed time is recorded, but it does not
    /// count as a fully grown branch and does not advance the long-break cycle.
    public func finishFocusEarly(at date: Date = Date()) {
        guard timer.phase == .focus else { return }
        let remaining = timer.remaining(at: date)
        let elapsed = max(0, min(timer.totalSeconds, timer.totalSeconds - remaining))
        now = date

        if elapsed >= 1 {
            let snapshot = timer
            let record = FocusRecord(
                taskID: snapshot.taskID,
                taskTitle: snapshot.taskTitle ?? "专注",
                startedAt: snapshot.focusStartedAt ?? date.addingTimeInterval(-TimeInterval(elapsed)),
                endedAt: date,
                plannedSeconds: snapshot.totalSeconds,
                actualSeconds: elapsed,
                completed: false
            )
            records.append(record)
        }

        let breakInfo = suggestedBreak(afterCompleting: timer.cycleCount)
        let keepsTaskInfo = timer
        let taskCounts = keepsTaskInfo.taskID.flatMap { id in
            tasks.first(where: { $0.id == id }).map { ($0.completedPomodoros, $0.estimatedPomodoros) }
        } ?? (0, 0)
        timer = TimerState(
            phase: breakInfo.phase,
            taskID: keepsTaskInfo.taskID,
            taskTitle: keepsTaskInfo.taskTitle,
            totalSeconds: breakInfo.seconds,
            remainingSeconds: breakInfo.seconds,
            endDate: nil,
            focusStartedAt: nil,
            cycleCount: timer.cycleCount,
            breakReady: true,
            updatedAt: date
        )
        save()
        eventHandler?(.focusCompleted(
            taskTitle: keepsTaskInfo.taskTitle ?? "专注",
            completed: false,
            isEarly: true,
            completedBranches: taskCounts.0,
            estimatedBranches: taskCounts.1
        ))
    }

    /// Cancels the current focus run without recording it. The task itself
    /// stays in today's list so it can be started again.
    public func cancelFocus(at date: Date = Date()) {
        guard timer.phase == .focus else { return }
        now = date
        timer = TimerState(phase: .idle, cycleCount: timer.cycleCount)
        normalizeSelection()
        save()
    }

    /// Leaves the current focus run, records the time actually spent (as a
    /// partial / not-complete branch), and immediately starts the next pending
    /// task. Returns false when there is no next pending task.
    @discardableResult
    public func advanceToNextPlan(at date: Date = Date()) -> Bool {
        guard timer.phase == .focus else { return false }
        let snapshot = timer
        let remaining = snapshot.remaining(at: date)
        let elapsed = max(0, min(snapshot.totalSeconds, snapshot.totalSeconds - remaining))
        now = date

        if elapsed >= 1 {
            records.append(FocusRecord(
                taskID: snapshot.taskID,
                taskTitle: snapshot.taskTitle ?? "专注",
                startedAt: snapshot.focusStartedAt ?? date.addingTimeInterval(-TimeInterval(elapsed)),
                endedAt: date,
                plannedSeconds: snapshot.totalSeconds,
                actualSeconds: elapsed,
                completed: false
            ))
        }

        let pending = tasks(on: date)
            .filter { !$0.isCompleted }
        var next: TaskItem?
        if let current = snapshot.taskID,
           let index = pending.firstIndex(where: { $0.id == current }),
           index + 1 < pending.count {
            next = pending[index + 1]
        } else if snapshot.taskID == nil {
            next = pending.first
        }

        let cycle = snapshot.cycleCount
        timer = TimerState(phase: .idle, cycleCount: cycle)
        normalizeSelection()

        if let next {
            selectedTaskID = next.id
            save()
            return startFocus(taskID: next.id, at: date)
        }
        save()
        return false
    }

    /// Adds five minutes to the current focus run (or another custom amount).
    public func extendFocus(by seconds: Int = 300, at date: Date = Date()) {
        guard timer.phase == .focus, seconds > 0 else { return }
        now = date
        timer.totalSeconds += seconds
        if let end = timer.endDate {
            timer.endDate = end.addingTimeInterval(TimeInterval(seconds))
        } else {
            timer.remainingSeconds += seconds
        }
        save()
    }

    /// Skip a suggested / paused / running break.
    public func skipBreak(at date: Date = Date()) {
        guard timer.phase.isBreak else { return }
        let wasLong = timer.phase == .longBreak
        let cycle = wasLong ? 0 : timer.cycleCount
        now = date
        timer = TimerState(phase: .idle, cycleCount: cycle)
        normalizeSelection()
        save()
    }

    private func completeFocus(endedAt end: Date, autoStartBreak: Bool, currentDate: Date) {
        let snapshot = timer
        let total = max(1, snapshot.totalSeconds)
        let record = FocusRecord(
            taskID: snapshot.taskID,
            taskTitle: snapshot.taskTitle ?? "专注",
            startedAt: snapshot.focusStartedAt ?? end.addingTimeInterval(-TimeInterval(total)),
            endedAt: end,
            plannedSeconds: total,
            actualSeconds: total,
            completed: true
        )
        records.append(record)

        var completedBranches = 0
        var estimatedBranches = 0
        if let id = snapshot.taskID, let index = tasks.firstIndex(where: { $0.id == id }) {
            tasks[index].completedPomodoros += 1
            completedBranches = tasks[index].completedPomodoros
            estimatedBranches = tasks[index].estimatedPomodoros
        }

        let cycle = snapshot.cycleCount + 1
        let breakInfo = suggestedBreak(afterCompleting: cycle)
        let breakStart = autoStartBreak ? currentDate : nil

        timer = TimerState(
            phase: breakInfo.phase,
            taskID: snapshot.taskID,
            taskTitle: snapshot.taskTitle,
            totalSeconds: breakInfo.seconds,
            remainingSeconds: breakInfo.seconds,
            endDate: breakStart.map { $0.addingTimeInterval(TimeInterval(breakInfo.seconds)) },
            focusStartedAt: nil,
            cycleCount: cycle,
            breakReady: !autoStartBreak,
            updatedAt: currentDate
        )
        eventHandler?(.focusCompleted(
            taskTitle: snapshot.taskTitle ?? "专注",
            completed: true,
            isEarly: false,
            completedBranches: completedBranches,
            estimatedBranches: estimatedBranches
        ))
    }

    private func completeBreak(at date: Date = Date()) {
        let wasLong = timer.phase == .longBreak
        let cycle = wasLong ? 0 : timer.cycleCount
        timer = TimerState(phase: .idle, cycleCount: cycle, updatedAt: date)
        normalizeSelection()
        eventHandler?(.breakCompleted(wasLong: wasLong))
    }

    private func suggestedBreak(afterCompleting completedCount: Int) -> (phase: TimerPhase, seconds: Int) {
        let every = max(1, settings.longBreakEvery)
        let isLong = completedCount > 0 && completedCount % every == 0
        if isLong {
            return (.longBreak, seconds(fromMinutes: settings.longBreakMinutes))
        }
        return (.shortBreak, seconds(fromMinutes: settings.shortBreakMinutes))
    }

    // MARK: Tasks

    @discardableResult
    public func addTask(
        title: String,
        estimatedPomodoros: Int = 1,
        minutesPerBranch: Int? = nil,
        plannedDate: Date? = nil,
        scheduledMinutesOfDay: Int? = nil,
        priority: TaskPriority = .medium
    ) -> TaskItem? {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let estimate = min(12, max(1, estimatedPomodoros))
        let minutes = clampedBranchMinutes(minutesPerBranch ?? settings.focusMinutes)
        let targetDate = plannedDate ?? now
        let task = TaskItem(
            title: String(clean.prefix(80)),
            estimatedPomodoros: estimate,
            createdAt: now,
            minutesPerBranch: minutes,
            plannedDate: targetDate,
            scheduledMinutesOfDay: scheduledMinutesOfDay,
            priority: priority
        )
        tasks.append(task)
        if calendar.isDate(targetDate, inSameDayAs: now),
           (selectedTaskID == nil || selectedTask == nil || selectedTask?.isCompleted == true) {
            selectedTaskID = task.id
        }
        save()
        return task
    }

    /// Updates a task's planned day and optional timeline start time.
    public func rescheduleTask(
        _ id: UUID,
        plannedDate: Date,
        scheduledMinutesOfDay: Int?
    ) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].plannedDate = plannedDate
        tasks[index].scheduledMinutesOfDay = scheduledMinutesOfDay.map { min(1439, max(0, $0)) }
        normalizeSelection()
        save()
    }

    /// Moves a single past uncompleted task onto today's plan list.
    /// If some branches were already completed on the previous day, those
    /// completed branches stay archived on the previous day and only the
    /// remaining unfinished branches carry over to today (`0 / remaining 枝`).
    public func carryOverTaskToToday(_ id: UUID, at date: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        now = date
        let carriedID = carryOverTaskAtIndex(index, to: date)
        resetTimerToIdleForCarriedTaskIfNeeded(selecting: carriedID, at: date)
        normalizeSelection()
        save()
    }

    /// Moves all uncompleted tasks from earlier days onto today's plan list,
    /// splitting any previously completed branches so today starts at `0` done
    /// with only the remaining branches to complete.
    public func carryOverAllOverdueToToday(at date: Date = Date()) {
        now = date
        let todayStart = calendar.startOfDay(for: date)
        let overdueIDs = tasks
            .filter { !$0.isCompleted && calendar.startOfDay(for: $0.plannedDate) < todayStart }
            .sorted { $0.plannedDate < $1.plannedDate }
            .map(\.id)
        guard !overdueIDs.isEmpty else { return }

        var firstCarriedID: UUID?
        for id in overdueIDs {
            if let index = tasks.firstIndex(where: { $0.id == id }) {
                let cid = carryOverTaskAtIndex(index, to: date)
                if firstCarriedID == nil {
                    firstCarriedID = cid
                }
            }
        }
        resetTimerToIdleForCarriedTaskIfNeeded(selecting: firstCarriedID, at: date)
        normalizeSelection()
        save()
    }

    @discardableResult
    private func carryOverTaskAtIndex(_ index: Int, to date: Date) -> UUID {
        let existing = tasks[index]
        let priorDone = max(0, existing.completedPomodoros)
        if priorDone > 0 {
            let archived = TaskItem(
                title: existing.title,
                estimatedPomodoros: priorDone,
                completedPomodoros: priorDone,
                isCompleted: true,
                createdAt: existing.createdAt,
                completedAt: existing.plannedDate,
                minutesPerBranch: existing.minutesPerBranch,
                plannedDate: existing.plannedDate,
                scheduledMinutesOfDay: existing.scheduledMinutesOfDay,
                priority: existing.priority
            )
            tasks.append(archived)

            let remainingBranches = max(1, existing.estimatedPomodoros - priorDone)
            tasks[index].plannedDate = date
            tasks[index].estimatedPomodoros = remainingBranches
            tasks[index].completedPomodoros = 0
        } else {
            tasks[index].plannedDate = date
        }
        return tasks[index].id
    }

    private func resetTimerToIdleForCarriedTaskIfNeeded(selecting taskID: UUID?, at date: Date) {
        if timer.phase != .focus {
            let todayDone = completedRecords(on: date)
            timer = TimerState(
                phase: .idle,
                cycleCount: todayDone % max(1, settings.longBreakEvery),
                updatedAt: date
            )
        }
        if timer.phase == .idle, let taskID {
            selectedTaskID = taskID
        }
    }

    public func toggleTaskCompletion(_ id: UUID, at date: Date = Date()) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].isCompleted.toggle()
        let nowCompleted = tasks[index].isCompleted
        let title = tasks[index].title
        tasks[index].completedAt = nowCompleted ? date : nil
        normalizeSelection()
        save()
        if nowCompleted {
            eventHandler?(.taskCompleted(taskTitle: title))
        }
    }

    public func deleteTask(_ id: UUID) {
        tasks.removeAll { $0.id == id }
        if selectedTaskID == id {
            selectedTaskID = nil
        }
        normalizeSelection()
        save()
    }

    public func selectTask(_ id: UUID) {
        guard tasks.contains(where: { $0.id == id }) else { return }
        if timer.isWaitingForBreak {
            let wasLong = timer.phase == .longBreak
            let nextCycle = wasLong ? 0 : timer.cycleCount
            timer = TimerState(phase: .idle, cycleCount: nextCycle, updatedAt: now)
        }
        selectedTaskID = id
        save()
    }

    public func renameTask(_ id: UUID, to title: String) {
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].title = String(clean.prefix(80))
        if timer.taskID == id {
            timer.taskTitle = tasks[index].title
        }
        save()
    }

    public func setEstimate(_ id: UUID, to value: Int) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].estimatedPomodoros = min(12, max(1, value))
        save()
    }

    /// Changes how long one branch of this task takes. The current run (if
    /// already counting) keeps its original length; the next run uses this.
    public func setMinutesPerBranch(_ id: UUID, minutes: Int) {
        guard let index = tasks.firstIndex(where: { $0.id == id }) else { return }
        tasks[index].minutesPerBranch = clampedBranchMinutes(minutes)
        save()
    }

    public func normalizeSelection() {
        if timer.phase == .focus, let id = timer.taskID, tasks.contains(where: { $0.id == id }) {
            selectedTaskID = id
            return
        }
        if let id = selectedTaskID,
           let selected = tasks.first(where: { $0.id == id }),
           !selected.isCompleted,
           calendar.isDate(selected.plannedDate, inSameDayAs: now) {
            return
        }
        selectedTaskID = todayTasks.first(where: { !$0.isCompleted })?.id
    }

    // MARK: Settings / data

    public func updateSettings(_ newValue: AppSettings) {
        settings = newValue
        sanitizeSettings()
        save()
    }

    private func sanitizeSettings() {
        settings.focusMinutes = min(120, max(5, settings.focusMinutes))
        settings.shortBreakMinutes = min(30, max(1, settings.shortBreakMinutes))
        settings.longBreakMinutes = min(60, max(5, settings.longBreakMinutes))
        settings.longBreakEvery = min(8, max(2, settings.longBreakEvery))
    }

    /// Clears tasks, history and any active timer. Preferences are kept.
    public func clearAllData(at date: Date = Date()) {
        tasks = []
        records = []
        timer = TimerState()
        selectedTaskID = nil
        now = date
        save()
    }

    // MARK: Derived state for UI

    public var selectedTask: TaskItem? {
        if let id = selectedTaskID,
           let task = tasks.first(where: { $0.id == id }),
           !task.isCompleted,
           calendar.isDate(task.plannedDate, inSameDayAs: now) {
            return task
        }
        return todayTasks.first(where: { !$0.isCompleted })
    }

    public var activeTask: TaskItem? {
        guard let id = timer.taskID else { return nil }
        return tasks.first(where: { $0.id == id })
    }

    public var remainingSeconds: Int {
        timer.remaining(at: now)
    }

    /// What the big countdown should show (idle shows the configured focus length).
    public var displaySeconds: Int {
        switch timer.phase {
        case .idle:
            return seconds(fromMinutes: selectedTaskMinutesPerBranch)
        default:
            return remainingSeconds
        }
    }

    public var phaseTotalSeconds: Int {
        timer.phase == .idle
            ? seconds(fromMinutes: selectedTaskMinutesPerBranch)
            : max(1, timer.totalSeconds)
    }

    /// Length of one branch for the currently selected task (or the default).
    public var selectedTaskMinutesPerBranch: Int {
        selectedTask?.effectiveBranchMinutes(defaultValue: settings.focusMinutes) ?? settings.focusMinutes
    }

    /// Elapsed fraction of the current phase: 0 at start, 1 when complete.
    public var elapsedFraction: Double {
        guard timer.phase != .idle, timer.totalSeconds > 0 else { return 0 }
        let elapsed = timer.totalSeconds - remainingSeconds
        return min(1, max(0, Double(elapsed) / Double(timer.totalSeconds)))
    }

    public var currentFocusElapsedSeconds: Int {
        guard timer.phase == .focus else { return 0 }
        return max(0, timer.totalSeconds - remainingSeconds)
    }

    public var todayFocusSeconds: Int {
        focusSeconds(on: now)
    }

    public func focusSeconds(on date: Date) -> Int {
        var total = records
            .filter { calendar.isDate($0.endedAt, inSameDayAs: date) }
            .reduce(0) { $0 + max(0, $1.actualSeconds) }
        if timer.phase == .focus, calendar.isDate(now, inSameDayAs: date) {
            total += currentFocusElapsedSeconds
        }
        return total
    }

    /// A completed branch is one fully finished focus round on a task.
    /// Branch totals therefore come from the tasks themselves (the sum of each
    /// task's `completedPomodoros`), so the stats always match the numbers shown
    /// on the task rows. Partial / cancelled runs and records do not add a branch.
    public var completedBranches: Int {
        tasks.reduce(0) { $0 + max(0, $1.completedPomodoros) }
    }

    /// Completed branches on today's focus sessions.
    public var todayCompletedBranches: Int {
        completedBranches(on: now)
    }

    /// Branches actually completed on the specified calendar day (never mixing
    /// in branches completed on earlier days from carried-over tasks).
    public func completedBranches(on date: Date) -> Int {
        completedRecords(on: date)
    }

    /// Number of fully completed focus records that ended on a given day. This
    /// is a session-history helper; UI branch totals use `completedBranches`.
    public func completedRecords(on date: Date) -> Int {
        records.filter { $0.completed && calendar.isDate($0.endedAt, inSameDayAs: date) }.count
    }

    public var totalFocusSeconds: Int {
        records.reduce(0) { $0 + max(0, $1.actualSeconds) } + currentFocusElapsedSeconds
    }

    public var weeklyFocusSeconds: Int {
        lastDays(7).reduce(0) { $0 + $1.seconds }
    }

    public var streakDays: Int {
        let todayStart = calendar.startOfDay(for: now)
        var activeDays = Set(records.filter { $0.actualSeconds > 0 }.map { calendar.startOfDay(for: $0.endedAt) })
        let activeToday = currentFocusElapsedSeconds > 0
        if activeToday {
            activeDays.insert(todayStart)
        }

        var cursor = todayStart
        if !activeDays.contains(cursor) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }

        var count = 0
        while activeDays.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }

    public func lastDays(_ count: Int) -> [DayFocusStat] {
        let today = calendar.startOfDay(for: now)
        var result: [DayFocusStat] = []
        for offset in stride(from: count - 1, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            result.append(DayFocusStat(date: day, seconds: focusSeconds(on: day)))
        }
        return result
    }

    public func recentRecords(limit: Int = 8) -> [FocusRecord] {
        records.sorted { $0.endedAt > $1.endedAt }.prefix(limit).map { $0 }
    }

    public var sortedTasks: [TaskItem] {
        sortTaskList(tasks)
    }

    /// Tasks planned specifically for today (`now`). Yesterday's tasks stay on
    /// yesterday in the Calendar instead of cluttering Today.
    public var todayTasks: [TaskItem] {
        tasks(on: now)
    }

    /// Tasks planned for a specific calendar day.
    public func tasks(on date: Date) -> [TaskItem] {
        let filtered = tasks.filter { calendar.isDate($0.plannedDate, inSameDayAs: date) }
        return sortTaskList(filtered)
    }

    /// Uncompleted tasks planned for days before today.
    public var overdueIncompleteTasks: [TaskItem] {
        let todayStart = calendar.startOfDay(for: now)
        return tasks
            .filter { !$0.isCompleted && calendar.startOfDay(for: $0.plannedDate) < todayStart }
            .sorted { $0.plannedDate < $1.plannedDate }
    }

    /// Focus records overlapping or ending on a specific calendar day, sorted chronologically.
    public func records(on date: Date) -> [FocusRecord] {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return records.filter { calendar.isDate($0.endedAt, inSameDayAs: date) }
        }
        return records
            .filter { $0.endedAt > dayStart && $0.startedAt < dayEnd }
            .sorted { $0.startedAt < $1.startedAt }
    }

    private func sortTaskList(_ list: [TaskItem]) -> [TaskItem] {
        list.sorted { lhs, rhs in
            if lhs.isCompleted != rhs.isCompleted { return !lhs.isCompleted }
            switch (lhs.scheduledMinutesOfDay, rhs.scheduledMinutesOfDay) {
            case let (l?, r?) where l != r:
                return l < r
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                return lhs.createdAt < rhs.createdAt
            }
        }
    }

    public var menuBarSummary: String {
        let minutes = todayFocusSeconds / 60
        if minutes > 0 {
            return "今日 \(minutes) 分"
        }
        return "今日 0 分"
    }

    private func seconds(fromMinutes minutes: Int) -> Int {
        max(1, minutes * 60)
    }

    private func clampedBranchMinutes(_ minutes: Int) -> Int {
        min(180, max(1, minutes))
    }

    // MARK: - Notes, Diary & Mood

    @discardableResult
    public func createNote(
        title: String = "",
        body: String = "",
        kind: NoteKind = .idea,
        mood: NoteMood? = nil,
        folderID: UUID? = nil,
        checklist: [NoteChecklistItem] = [],
        isPinned: Bool = false,
        entryDate: Date? = nil,
        at date: Date = Date()
    ) -> NoteItem {
        let note = NoteItem(
            title: String(title.prefix(120)),
            body: body,
            kind: kind,
            mood: mood,
            folderID: folderID,
            checklist: checklist,
            isPinned: isPinned,
            entryDate: entryDate ?? date,
            createdAt: date,
            updatedAt: date
        )
        notes.insert(note, at: 0)
        save()
        return note
    }

    /// Opens an existing diary entry for the given calendar day or creates a fresh one.
    @discardableResult
    public func openOrCreateDiary(
        for date: Date,
        includeFocusSummary: Bool = false,
        at timestamp: Date = Date()
    ) -> NoteItem {
        if let existing = activeNotes.first(where: {
            $0.kind == .diary && calendar.isDate($0.entryDate, inSameDayAs: date)
        }) {
            return existing
        }
        let dateLabel = date.formatted(.dateTime.month(.wide).day().weekday(.wide).locale(Locale(identifier: "zh_CN")))
        let initialBody = includeFocusSummary ? focusSummaryText(for: date) : ""
        return createNote(
            title: "\(dateLabel) 日记",
            body: initialBody,
            kind: .diary,
            entryDate: date,
            at: timestamp
        )
    }

    public func updateNoteTitle(_ id: UUID, title: String, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        let limited = String(title.prefix(120))
        guard notes[index].title != limited else { return }
        notes[index].title = limited
        notes[index].updatedAt = date
        save()
    }

    public func updateNoteBody(_ id: UUID, body: String, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].body != body else { return }
        notes[index].body = body
        notes[index].updatedAt = date
        save()
    }

    public func setNoteKind(_ id: UUID, kind: NoteKind, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].kind != kind else { return }
        notes[index].kind = kind
        notes[index].updatedAt = date
        save()
    }

    public func setNoteMood(_ id: UUID, mood: NoteMood?, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].mood != mood else { return }
        notes[index].mood = mood
        notes[index].updatedAt = date
        save()
    }

    public func setNoteFolder(_ id: UUID, folderID: UUID?, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        guard notes[index].folderID != folderID else { return }
        notes[index].folderID = folderID
        notes[index].updatedAt = date
        save()
    }

    public func setNoteEntryDate(_ id: UUID, entryDate: Date, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].entryDate = entryDate
        notes[index].updatedAt = date
        save()
    }

    public func toggleNotePin(_ id: UUID) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isPinned.toggle()
        save()
    }

    // MARK: Note checklist operations

    @discardableResult
    public func addNoteChecklistItem(_ noteID: UUID, text: String = "", at date: Date = Date()) -> NoteChecklistItem? {
        guard let index = notes.firstIndex(where: { $0.id == noteID }) else { return nil }
        let item = NoteChecklistItem(text: text)
        notes[index].checklist.append(item)
        notes[index].updatedAt = date
        save()
        return item
    }

    public func toggleNoteChecklistItem(_ noteID: UUID, itemID: UUID, at date: Date = Date()) {
        guard let nIdx = notes.firstIndex(where: { $0.id == noteID }),
              let cIdx = notes[nIdx].checklist.firstIndex(where: { $0.id == itemID }) else { return }
        notes[nIdx].checklist[cIdx].isChecked.toggle()
        notes[nIdx].updatedAt = date
        save()
    }

    public func updateNoteChecklistItem(_ noteID: UUID, itemID: UUID, text: String, at date: Date = Date()) {
        guard let nIdx = notes.firstIndex(where: { $0.id == noteID }),
              let cIdx = notes[nIdx].checklist.firstIndex(where: { $0.id == itemID }) else { return }
        guard notes[nIdx].checklist[cIdx].text != text else { return }
        notes[nIdx].checklist[cIdx].text = text
        notes[nIdx].updatedAt = date
        save()
    }

    public func removeNoteChecklistItem(_ noteID: UUID, itemID: UUID, at date: Date = Date()) {
        guard let nIdx = notes.firstIndex(where: { $0.id == noteID }) else { return }
        notes[nIdx].checklist.removeAll { $0.id == itemID }
        notes[nIdx].updatedAt = date
        save()
    }

    // MARK: Trash & folders

    public func trashNote(_ id: UUID, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isTrashed = true
        notes[index].isPinned = false
        notes[index].trashedAt = date
        save()
    }

    public func restoreNote(_ id: UUID, at date: Date = Date()) {
        guard let index = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[index].isTrashed = false
        notes[index].trashedAt = nil
        notes[index].updatedAt = date
        save()
    }

    public func deleteNotePermanently(_ id: UUID) {
        notes.removeAll { $0.id == id }
        save()
    }

    public func emptyNoteTrash() {
        notes.removeAll { $0.isTrashed }
        save()
    }

    @discardableResult
    public func createNoteFolder(name: String, at date: Date = Date()) -> NoteFolder? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let folder = NoteFolder(name: String(clean.prefix(32)), createdAt: date)
        noteFolders.append(folder)
        save()
        return folder
    }

    public func renameNoteFolder(_ id: UUID, to name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let index = noteFolders.firstIndex(where: { $0.id == id }) else { return }
        noteFolders[index].name = String(clean.prefix(32))
        save()
    }

    public func deleteNoteFolder(_ id: UUID) {
        noteFolders.removeAll { $0.id == id }
        for index in notes.indices where notes[index].folderID == id {
            notes[index].folderID = nil
        }
        save()
    }

    // MARK: Note queries & daily summary

    public var activeNotes: [NoteItem] {
        notes
            .filter { !$0.isTrashed }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned && !rhs.isPinned }
                return lhs.updatedAt > rhs.updatedAt
            }
    }

    public var trashedNotes: [NoteItem] {
        notes
            .filter(\.isTrashed)
            .sorted { ($0.trashedAt ?? $0.updatedAt) > ($1.trashedAt ?? $1.updatedAt) }
    }

    public var allNoteTags: [String] {
        var counts: [String: (display: String, count: Int)] = [:]
        for note in activeNotes {
            for tag in note.extractedTags {
                let key = tag.lowercased()
                if let existing = counts[key] {
                    counts[key] = (existing.display, existing.count + 1)
                } else {
                    counts[key] = (tag, 1)
                }
            }
        }
        return counts.values
            .sorted { lhs, rhs in
                if lhs.count != rhs.count { return lhs.count > rhs.count }
                return lhs.display < rhs.display
            }
            .map(\.display)
    }

    public func notes(on date: Date) -> [NoteItem] {
        activeNotes.filter { calendar.isDate($0.entryDate, inSameDayAs: date) }
    }

    public func primaryMood(on date: Date) -> NoteMood? {
        let dayNotes = notes(on: date)
        if let diaryMood = dayNotes.first(where: { $0.kind == .diary && $0.mood != nil })?.mood {
            return diaryMood
        }
        return dayNotes.compactMap(\.mood).first
    }

    /// Generates a Markdown focus/task summary block for inserting into a diary or review note.
    public func focusSummaryText(for date: Date) -> String {
        let mins = focusSeconds(on: date) / 60
        let branches = completedBranches(on: date)
        let dayTasks = tasks(on: date)
        var lines: [String] = [
            "### 🌿 生长小结",
            "> 当日专注 **\(mins) 分钟** · 完成 **\(branches) 枝**"
        ]
        if !dayTasks.isEmpty {
            lines.append("")
            for task in dayTasks {
                let box = task.isCompleted ? "[x]" : "[ ]"
                lines.append("- \(box) \(task.title)（`\(task.completedPomodoros)/\(task.estimatedPomodoros) 枝`）")
            }
        }
        return lines.joined(separator: "\n")
    }
}
