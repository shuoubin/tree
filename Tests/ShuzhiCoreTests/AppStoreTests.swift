import Foundation
import Testing
@testable import ShuzhiCore

@Suite("AppStore")
@MainActor
struct AppStoreTests {
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeStore(launchDate: Date? = nil) -> (store: AppStore, dir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("shuzhi-tests-\(UUID().uuidString)", isDirectory: true)
        let store = AppStore(
            storage: InMemoryStateStore(),
            tickerEnabled: false,
            launchDate: launchDate ?? base
        )
        return (store, dir)
    }

    private func makeTask(_ store: AppStore, _ title: String = "读书", estimate: Int = 2) -> TaskItem {
        let task = store.addTask(title: title, estimatedPomodoros: estimate)
        #expect(task != nil)
        return task!
    }

    private func cleanup(_ dir: URL) {
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func focusCompletionRecordsSessionAndSuggestsBreak() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = makeTask(store)
        #expect(store.startFocus(taskID: task.id, at: base))
        #expect(store.timer.phase == .focus)
        #expect(store.remainingSeconds == 1500)

        store.tick(at: base.addingTimeInterval(1500.2))

        #expect(store.records.count == 1)
        #expect(store.records.first?.completed == true)
        #expect(store.records.first?.actualSeconds == 1500)
        #expect(store.records.first?.taskTitle == "读书")
        #expect(store.tasks.first?.completedPomodoros == 1)
        #expect(store.timer.phase == .shortBreak)
        #expect(store.timer.breakReady)
        #expect(store.timer.endDate == nil)
        #expect(store.timer.totalSeconds == 300)
        #expect(store.timer.cycleCount == 1)
        #expect(store.todayFocusSeconds == 1500)
        #expect(store.completedBranches == 1)
    }

    @Test func pauseAndResumeKeepsCountdownConsistent() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = makeTask(store)
        _ = store.startFocus(taskID: task.id, at: base)

        store.pause(at: base.addingTimeInterval(600))
        #expect(store.remainingSeconds == 900)
        #expect(store.timer.isPaused)
        #expect(store.timer.endDate == nil)

        store.tick(at: base.addingTimeInterval(1200))
        #expect(store.remainingSeconds == 900)
        #expect(store.timer.phase == .focus)

        store.resume(at: base.addingTimeInterval(1200))
        #expect(store.timer.endDate == base.addingTimeInterval(2100))
        store.tick(at: base.addingTimeInterval(2100.3))

        #expect(store.records.count == 1)
        #expect(store.records.first?.actualSeconds == 1500)
        #expect(store.timer.phase == .shortBreak)
    }

    @Test func earlyFinishRecordsActualTimeWithoutGrowingBranch() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = makeTask(store)
        _ = store.startFocus(taskID: task.id, at: base)

        store.finishFocusEarly(at: base.addingTimeInterval(300))

        #expect(store.records.count == 1)
        #expect(store.records.first?.completed == false)
        #expect(store.records.first?.actualSeconds == 300)
        #expect(store.tasks.first?.completedPomodoros == 0)
        #expect(store.timer.phase == .shortBreak)
        #expect(store.timer.breakReady)
        #expect(store.timer.cycleCount == 0)
        #expect(store.completedBranches == 0)
        #expect(store.todayFocusSeconds == 300)
    }

    @Test func autoStartBreakAndBreakCompletion() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        var settings = store.settings
        settings.autoStartBreak = true
        store.updateSettings(settings)
        let task = makeTask(store)
        _ = store.startFocus(taskID: task.id, at: base)
        let completedAt = base.addingTimeInterval(1500.2)

        store.tick(at: completedAt)

        #expect(store.timer.phase == .shortBreak)
        #expect(!store.timer.breakReady)
        #expect(store.timer.endDate == completedAt.addingTimeInterval(300))
        #expect(store.remainingSeconds == 300)

        store.tick(at: completedAt.addingTimeInterval(300.2))
        #expect(store.timer.phase == .idle)
        #expect(store.timer.cycleCount == 1)
        #expect(store.records.count == 1)
    }

    @Test func longBreakCycleAndSkip() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        var settings = store.settings
        settings.longBreakEvery = 2
        settings.longBreakMinutes = 20
        store.updateSettings(settings)
        let task = makeTask(store, estimate: 4)

        _ = store.startFocus(taskID: task.id, at: base)
        store.tick(at: base.addingTimeInterval(1501))
        #expect(store.timer.phase == .shortBreak)
        store.skipBreak(at: base.addingTimeInterval(1510))
        #expect(store.timer.phase == .idle)

        _ = store.startFocus(taskID: task.id, at: base.addingTimeInterval(1600))
        store.tick(at: base.addingTimeInterval(3101))
        #expect(store.timer.phase == .longBreak)
        #expect(store.timer.totalSeconds == 1200)
        #expect(store.timer.cycleCount == 2)

        store.startBreak(at: base.addingTimeInterval(3110))
        #expect(store.timer.endDate == base.addingTimeInterval(3110 + 1200))
        store.tick(at: base.addingTimeInterval(4311))
        #expect(store.timer.phase == .idle)
        #expect(store.timer.cycleCount == 0)
        #expect(store.tasks.first?.completedPomodoros == 2)
    }

    @Test func extendFocusMovesEndDateAndTotal() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = makeTask(store)
        _ = store.startFocus(taskID: task.id, at: base)
        store.extendFocus(by: 300, at: base.addingTimeInterval(10))

        #expect(store.timer.totalSeconds == 1800)
        #expect(store.timer.endDate == base.addingTimeInterval(1800))
        store.tick(at: base.addingTimeInterval(1700))
        #expect(store.timer.phase == .focus)
        store.tick(at: base.addingTimeInterval(1801))
        #expect(store.timer.phase == .shortBreak)
    }

    @Test func persistenceRestoresRunningTimerAndReconcilesMissedFinish() {
        let storage = InMemoryStateStore()
        let first = AppStore(storage: storage, tickerEnabled: false, launchDate: base)
        let task = makeTask(first)
        _ = first.startFocus(taskID: task.id, at: base)
        first.saveNow()

        // Reopen while the run is still in progress.
        let second = AppStore(storage: storage, tickerEnabled: false, launchDate: base.addingTimeInterval(600))
        #expect(second.timer.phase == .focus)
        #expect(second.remainingSeconds == 900)
        #expect(second.records.count == 0)
        #expect(second.tasks.first?.title == "读书")

        // Reopen after the original run would have ended.
        let third = AppStore(storage: storage, tickerEnabled: false, launchDate: base.addingTimeInterval(2000))
        #expect(third.records.count == 1)
        #expect(third.records.first?.completed == true)
        #expect(third.timer.phase == .shortBreak)
        #expect(third.timer.breakReady)
        #expect(third.tasks.first?.completedPomodoros == 1)
    }

    @Test func taskPlanningSelectionAndCompletion() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let first = makeTask(store, "写周报", estimate: 2)
        let second = makeTask(store, "复习英语", estimate: 3)

        #expect(store.selectedTaskID == first.id)
        store.selectTask(second.id)
        #expect(store.selectedTaskID == second.id)

        store.toggleTaskCompletion(second.id, at: base)
        #expect(store.selectedTaskID == first.id)
        #expect(store.sortedTasks.last?.id == second.id)

        _ = store.startFocus(taskID: first.id, at: base)
        #expect(store.startFocus(taskID: second.id, at: base) == false)
        store.deleteTask(first.id)
        #expect(store.timer.taskTitle == "写周报")
    }

    @Test func streakAndLastSevenDays() {
        let calendar = Calendar.current
        let day1 = calendar.startOfDay(for: base).addingTimeInterval(9 * 3600)
        let day2 = calendar.startOfDay(for: base.addingTimeInterval(86_400)).addingTimeInterval(10 * 3600)
        let (store, dir) = makeStore(launchDate: day1)
        defer { cleanup(dir) }
        let task = makeTask(store)

        _ = store.startFocus(taskID: task.id, at: day1)
        store.tick(at: day1.addingTimeInterval(1501))
        store.skipBreak(at: day1.addingTimeInterval(1510))

        _ = store.startFocus(taskID: task.id, at: day2)
        store.tick(at: day2.addingTimeInterval(1501))

        #expect(store.streakDays == 2)
        let days = store.lastDays(7)
        #expect(days.count == 7)
        #expect(days.last?.seconds == 1500)
        #expect(days[days.count - 2].seconds == 1500)
        #expect(store.weeklyFocusSeconds == 3000)
        #expect(store.completedBranches == 2)
    }

    @Test func clearAllDataKeepsSettings() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = makeTask(store)
        _ = store.startFocus(taskID: task.id, at: base)
        store.tick(at: base.addingTimeInterval(1501))
        var settings = store.settings
        settings.focusMinutes = 45
        store.updateSettings(settings)

        store.clearAllData(at: base.addingTimeInterval(2000))

        #expect(store.tasks.isEmpty)
        #expect(store.records.isEmpty)
        #expect(store.timer.phase == .idle)
        #expect(store.settings.focusMinutes == 45)
    }

    @Test func perTaskDurationControlsCountdownAndRecord() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = store.addTask(title: "写报告", estimatedPomodoros: 2, minutesPerBranch: 40)!
        #expect(task.minutesPerBranch == 40)
        #expect(store.selectedTaskMinutesPerBranch == 40)
        #expect(store.displaySeconds == 2400)

        store.startFocus(taskID: task.id, at: base)
        #expect(store.timer.totalSeconds == 2400)
        #expect(store.remainingSeconds == 2400)

        store.tick(at: base.addingTimeInterval(2401))
        #expect(store.records.first?.actualSeconds == 2400)
        #expect(store.records.first?.plannedSeconds == 2400)
        #expect(store.timer.phase == .shortBreak)
    }

    @Test func defaultDurationAppliesToNewTasksAndPerTaskCanBeChanged() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        var settings = store.settings
        settings.focusMinutes = 45
        store.updateSettings(settings)

        let a = store.addTask(title: "默认时长")!
        #expect(a.minutesPerBranch == 45)
        let b = store.addTask(title: "自定义时长", minutesPerBranch: 60)!
        #expect(b.minutesPerBranch == 60)

        store.setMinutesPerBranch(b.id, minutes: 15)
        #expect(store.tasks.first(where: { $0.id == b.id })?.minutesPerBranch == 15)
        store.setMinutesPerBranch(b.id, minutes: 999)
        #expect(store.tasks.first(where: { $0.id == b.id })?.minutesPerBranch == 180)
        store.setMinutesPerBranch(b.id, minutes: 15)

        store.selectTask(b.id)
        #expect(store.selectedTaskMinutesPerBranch == 15)
        #expect(store.displaySeconds == 900)
    }

    @Test func legacyTaskWithoutDurationFallsBackToCurrentDefault() throws {
        let json = """
        {"id":"11111111-1111-1111-1111-111111111111","title":"旧任务",
         "estimatedPomodoros":2,"completedPomodoros":0,"isCompleted":false,
         "createdAt":1700000000}
        """
        let task = try JSONDecoder().decode(TaskItem.self, from: Data(json.utf8))
        #expect(task.minutesPerBranch == nil)
        #expect(task.effectiveBranchMinutes(defaultValue: 25) == 25)
        #expect(task.effectiveBranchMinutes(defaultValue: 50) == 50)
    }

    @Test func perTaskDurationSurvivesReload() {
        let storage = InMemoryStateStore()
        let first = AppStore(storage: storage, tickerEnabled: false, launchDate: base)
        _ = first.addTask(title: "背单词", estimatedPomodoros: 3, minutesPerBranch: 20)
        first.saveNow()

        let second = AppStore(storage: storage, tickerEnabled: false, launchDate: base)
        #expect(second.tasks.first?.minutesPerBranch == 20)
        #expect(second.selectedTaskMinutesPerBranch == 20)
    }

    @Test func cancelFocusDiscardsRunAndKeepsTask() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let task = makeTask(store)
        _ = store.startFocus(taskID: task.id, at: base)
        store.cancelFocus(at: base.addingTimeInterval(300))

        #expect(store.timer.phase == .idle)
        #expect(store.records.isEmpty)
        #expect(store.tasks.first?.completedPomodoros == 0)
        #expect(store.selectedTaskID == task.id)
    }

    @Test func nextPlanRecordsPartialTimeAndStartsNextPendingTask() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let first = makeTask(store, "第一项", estimate: 2)
        let second = store.addTask(title: "第二项", estimatedPomodoros: 2, minutesPerBranch: 40)!
        _ = store.startFocus(taskID: first.id, at: base)
        let moved = store.advanceToNextPlan(at: base.addingTimeInterval(300))

        #expect(moved)
        #expect(store.records.count == 1)
        #expect(store.records.first?.actualSeconds == 300)
        #expect(store.records.first?.completed == false)
        #expect(store.tasks.first?.completedPomodoros == 0)
        #expect(store.timer.phase == .focus)
        #expect(store.timer.taskID == second.id)
        #expect(store.timer.totalSeconds == 40 * 60)
        #expect(store.selectedTaskID == second.id)
    }

    @Test func nextPlanWithoutAnotherTaskStopsAndRecords() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let only = makeTask(store)
        _ = store.startFocus(taskID: only.id, at: base)
        let moved = store.advanceToNextPlan(at: base.addingTimeInterval(120))

        #expect(moved == false)
        #expect(store.records.count == 1)
        #expect(store.records.first?.actualSeconds == 120)
        #expect(store.timer.phase == .idle)
    }

    @Test func completedBranchesAreSumOfTaskCompletedCounts() throws {
        let tasks = [
            TaskItem(title: "任务 A", estimatedPomodoros: 5, completedPomodoros: 4),
            TaskItem(title: "任务 B", estimatedPomodoros: 4, completedPomodoros: 3),
            TaskItem(title: "任务 C", estimatedPomodoros: 3, completedPomodoros: 2),
            TaskItem(title: "任务 D", estimatedPomodoros: 1, completedPomodoros: 1, isCompleted: true),
            TaskItem(title: "任务 E", estimatedPomodoros: 2, completedPomodoros: 0)
        ]
        let state = PersistedState(
            tasks: tasks,
            records: [],
            settings: AppSettings(),
            timer: TimerState(),
            selectedTaskID: tasks.first?.id
        )
        let store = AppStore(
            storage: InMemoryStateStore(initial: state),
            tickerEnabled: false,
            launchDate: base
        )
        #expect(store.completedBranches == 10)
        #expect(store.completedBranches == store.tasks.reduce(0) { $0 + $1.completedPomodoros })
        #expect(store.completedRecords(on: base) == 0)
    }

    @Test func completedTasksLeaveNoSelectedTask() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let first = makeTask(store, "唯一的任务")
        store.toggleTaskCompletion(first.id, at: base)
        #expect(store.selectedTaskID == nil)
        #expect(store.selectedTask == nil)

        let second = makeTask(store, "新的任务")
        #expect(store.selectedTaskID == second.id)
        #expect(store.selectedTask?.title == "新的任务")
    }

    @Test func olderSettingsJSONGetsNewDefaults() throws {
        let json = """
        {"focusMinutes": 40, "shortBreakMinutes": 5, "longBreakMinutes": 15, "longBreakEvery": 4,
         "autoStartBreak": false, "soundEnabled": true, "showTimerInMenuBar": true,
         "showTaskInMenuBar": false, "showTodayInMenuBar": true, "showDockIcon": true,
         "showFloatingWidget": true}
        """
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
        #expect(settings.focusMinutes == 40)
        #expect(settings.showTopTabWhenMenuBarFull == true)
        #expect(settings.notificationEnabled == true)
    }

    @Test func completionEventsFireForFocusTaskAndBreak() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        var events: [StoreEvent] = []
        store.eventHandler = { events.append($0) }

        var settings = store.settings
        settings.longBreakEvery = 2
        store.updateSettings(settings)

        let task = makeTask(store, "完成树枝任务测试", estimate: 2)

        // 1. Complete first focus branch (1/2)
        #expect(store.startFocus(taskID: task.id, at: base))
        store.tick(at: base.addingTimeInterval(1501))
        #expect(events.contains(.focusCompleted(
            taskTitle: "完成树枝任务测试",
            completed: true,
            isEarly: false,
            completedBranches: 1,
            estimatedBranches: 2
        )))

        // 2. Complete short break
        store.startBreak(at: base.addingTimeInterval(1510))
        store.tick(at: base.addingTimeInterval(1811))
        #expect(events.contains(.breakCompleted(wasLong: false)))

        // 3. Complete second focus branch (2/2 - full target branches)
        #expect(store.startFocus(taskID: task.id, at: base.addingTimeInterval(1820)))
        store.tick(at: base.addingTimeInterval(3321))
        #expect(events.contains(.focusCompleted(
            taskTitle: "完成树枝任务测试",
            completed: true,
            isEarly: false,
            completedBranches: 2,
            estimatedBranches: 2
        )))

        // 4. Complete long break
        store.startBreak(at: base.addingTimeInterval(3330))
        store.tick(at: base.addingTimeInterval(4231))
        #expect(events.contains(.breakCompleted(wasLong: true)))

        // 5. Mark task completed -> fires .taskCompleted; unmarking does not fire again
        events.removeAll()
        store.toggleTaskCompletion(task.id, at: base.addingTimeInterval(4240))
        #expect(events == [.taskCompleted(taskTitle: "完成树枝任务测试")])

        events.removeAll()
        store.toggleTaskCompletion(task.id, at: base.addingTimeInterval(4250))
        #expect(events.isEmpty)
    }

    @Test func todayTasksExcludeYesterdayAndSupportCarryOverAndCalendarSchedule() throws {
        let calendar = Calendar.current
        let yesterday = calendar.startOfDay(for: base).addingTimeInterval(10 * 3600)
        let today = calendar.date(byAdding: .day, value: 1, to: yesterday)!
        let tomorrow = calendar.date(byAdding: .day, value: 2, to: yesterday)!

        let (store, dir) = makeStore(launchDate: yesterday)
        defer { cleanup(dir) }

        let doneYesterday = makeTask(store, "昨天已完成", estimate: 1)
        store.toggleTaskCompletion(doneYesterday.id, at: yesterday.addingTimeInterval(600))
        let unfinishedYesterday = makeTask(store, "昨天未完成", estimate: 2)
        #expect(store.todayTasks.count == 2)

        // Advance clock to Today: yesterday's tasks must no longer appear in todayTasks or selectedTask.
        store.tick(at: today)
        #expect(store.todayTasks.isEmpty)
        #expect(store.selectedTask == nil)
        #expect(store.tasks(on: yesterday).count == 2)
        #expect(store.overdueIncompleteTasks.map(\.id) == [unfinishedYesterday.id])

        // Schedule a task for Tomorrow at 09:30 via Calendar: should stay on tomorrow.
        let tomorrowTask = store.addTask(
            title: "明天的日历计划",
            estimatedPomodoros: 2,
            minutesPerBranch: 30,
            plannedDate: tomorrow,
            scheduledMinutesOfDay: 9 * 60 + 30
        )!
        #expect(tomorrowTask.scheduledTimeLabel == "09:30")
        let interval = tomorrowTask.scheduledInterval(calendar: calendar, defaultBranchMinutes: 25)
        #expect(interval != nil)
        #expect(Int(interval!.end.timeIntervalSince(interval!.start)) == 60 * 60)
        #expect(store.todayTasks.isEmpty)
        #expect(store.tasks(on: tomorrow).map(\.id) == [tomorrowTask.id])

        // Carry over yesterday's unfinished task onto Today.
        store.carryOverAllOverdueToToday(at: today)
        #expect(store.overdueIncompleteTasks.isEmpty)
        #expect(store.todayTasks.map(\.id) == [unfinishedYesterday.id])
        #expect(store.selectedTask?.id == unfinishedYesterday.id)
        #expect(store.tasks(on: yesterday).map(\.id) == [doneYesterday.id])

        // Legacy JSON without plannedDate defaults plannedDate to createdAt.
        let legacyJSON = """
        {"id":"22222222-2222-2222-2222-222222222222","title":"旧数据任务",
         "estimatedPomodoros":1,"completedPomodoros":0,"isCompleted":false,
         "createdAt":1700000000}
        """
        let decoded = try JSONDecoder().decode(TaskItem.self, from: Data(legacyJSON.utf8))
        #expect(decoded.plannedDate == decoded.createdAt)
        #expect(decoded.scheduledMinutesOfDay == nil)
    }

    @Test func notesDiaryMoodTagsChecklistFoldersAndTrash() {
        let storage = InMemoryStateStore()
        let store = AppStore(storage: storage, tickerEnabled: false, launchDate: base)

        let task = makeTask(store, "阅读设计文档", estimate: 2)
        _ = store.startFocus(taskID: task.id, at: base)
        store.tick(at: base.addingTimeInterval(1501))

        // 1. Folder & idea note with inline #tags (ignoring Markdown # Heading)
        let folder = store.createNoteFolder(name: "阅读笔记", at: base)!
        let idea = store.createNote(
            title: "",
            body: "# 一级标题不应算标签\n突然想到可以用日历联动备忘录 #灵感 #阅读2026",
            kind: .idea,
            mood: .thoughtful,
            folderID: folder.id,
            entryDate: base,
            at: base
        )
        #expect(idea.displayTitle == "一级标题不应算标签")
        #expect(idea.extractedTags == ["灵感", "阅读2026"])
        #expect(store.allNoteTags.contains("灵感"))
        #expect(store.allNoteTags.contains("阅读2026"))

        // 2. Checklist items
        let c1 = store.addNoteChecklistItem(idea.id, text: "整理第一章摘要", at: base)!
        _ = store.addNoteChecklistItem(idea.id, text: "补充示例代码", at: base)
        store.toggleNoteChecklistItem(idea.id, itemID: c1.id, at: base)
        #expect(store.notes.first(where: { $0.id == idea.id })?.checklist.first?.isChecked == true)

        // 3. Daily diary creation with focus summary & idempotent open
        let diary = store.openOrCreateDiary(for: base, includeFocusSummary: true, at: base.addingTimeInterval(10))
        #expect(diary.kind == .diary)
        #expect(diary.body.contains("阅读设计文档"))
        let sameDiary = store.openOrCreateDiary(for: base, includeFocusSummary: false, at: base.addingTimeInterval(20))
        #expect(sameDiary.id == diary.id)

        store.setNoteMood(diary.id, mood: .happy, at: base.addingTimeInterval(30))
        #expect(store.primaryMood(on: base) == .happy)

        // 4. Pinning, soft trash, restore, folder deletion & persistence
        store.toggleNotePin(idea.id)
        #expect(store.activeNotes.first?.id == idea.id)

        store.trashNote(idea.id, at: base.addingTimeInterval(40))
        #expect(store.activeNotes.count == 1)
        #expect(store.trashedNotes.count == 1)

        store.restoreNote(idea.id, at: base.addingTimeInterval(50))
        #expect(store.activeNotes.count == 2)
        #expect(store.trashedNotes.isEmpty)

        store.deleteNoteFolder(folder.id)
        #expect(store.noteFolders.isEmpty)
        #expect(store.notes.first(where: { $0.id == idea.id })?.folderID == nil)

        // Reload from storage
        let reloaded = AppStore(storage: storage, tickerEnabled: false, launchDate: base)
        #expect(reloaded.activeNotes.count == 2)
        #expect(reloaded.primaryMood(on: base) == .happy)
    }

    @Test func markdownParserBlocksTaskTogglingAndInPlaceEdit() {
        let md = """
        # 今日随笔

        这是一段包含 **加粗** 与 `代码` 的正文。

        > 向下扎根，向上生长。

        - [ ] 完成第一枝
        - [x] 写下复盘

        ```swift
        let branches = 4
        ```

        | 阶段 | 时长 |
        | --- | --- |
        | 专注 | 25m |

        ---
        """

        let blocks = MarkdownParser.parse(md)
        #expect(blocks.contains { $0.kind == .heading(level: 1, text: "今日随笔") })
        #expect(blocks.contains { $0.kind == .blockquote(lines: ["向下扎根，向上生长。"]) })
        #expect(blocks.contains { $0.kind == .taskItem(indent: 0, isChecked: false, text: "完成第一枝") })
        #expect(blocks.contains { $0.kind == .taskItem(indent: 0, isChecked: true, text: "写下复盘") })
        #expect(blocks.contains { $0.kind == .codeBlock(language: "swift", code: "let branches = 4") })
        #expect(blocks.contains { $0.kind == .table(headers: ["阶段", "时长"], rows: [["专注", "25m"]]) })
        #expect(blocks.contains { $0.kind == .thematicBreak })

        // Toggle unchecked task directly in preview
        let taskBlock = blocks.first {
            if case .taskItem(_, false, _) = $0.kind { return true }
            return false
        }!
        let toggled = MarkdownParser.toggleTaskCheckbox(in: md, atLine: taskBlock.lineRange.lowerBound)
        let reparsed = MarkdownParser.parse(toggled)
        #expect(reparsed.contains { $0.kind == .taskItem(indent: 0, isChecked: true, text: "完成第一枝") })

        // In-place multi-line edit of paragraph block preserves surrounding document
        let paraBlock = reparsed.first {
            if case .paragraph = $0.kind { return true }
            return false
        }!
        let edited = MarkdownParser.replaceLines(
            in: toggled,
            range: paraBlock.lineRange,
            with: "## 新增小节\n扩展成两行内容"
        )
        #expect(edited.newRange.count == 2)
        let afterEdit = MarkdownParser.parse(edited.updatedMarkdown)
        #expect(afterEdit.contains { $0.kind == .heading(level: 2, text: "新增小节") })
        #expect(afterEdit.contains { $0.kind == .paragraph(text: "扩展成两行内容") })
        #expect(afterEdit.contains { $0.kind == .codeBlock(language: "swift", code: "let branches = 4") })
    }

    @Test func settingsAreClamped() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        var settings = store.settings
        settings.focusMinutes = 2
        settings.shortBreakMinutes = 500
        settings.longBreakMinutes = 1
        settings.longBreakEvery = 99
        store.updateSettings(settings)

        #expect(store.settings.focusMinutes == 5)
        #expect(store.settings.shortBreakMinutes == 30)
        #expect(store.settings.longBreakMinutes == 5)
        #expect(store.settings.longBreakEvery == 8)
    }

    @Test func carryOverKeepsYesterdayBranchesAndStartsTodayFresh() {
        let calendar = Calendar.current
        let yesterday = calendar.startOfDay(for: base).addingTimeInterval(10 * 3600)
        let today = calendar.date(byAdding: .day, value: 1, to: yesterday)!
        let (store, dir) = makeStore(launchDate: yesterday)
        defer { cleanup(dir) }

        let task = store.addTask(title: "基础代码看完", estimatedPomodoros: 4)!
        for i in 0..<3 {
            let start = yesterday.addingTimeInterval(TimeInterval(i * 2000))
            _ = store.startFocus(taskID: task.id, at: start)
            store.tick(at: start.addingTimeInterval(1501))
            store.skipBreak(at: start.addingTimeInterval(1510))
        }
        #expect(store.tasks.first(where: { $0.id == task.id })?.completedPomodoros == 3)

        store.tick(at: today)
        store.carryOverAllOverdueToToday(at: today)

        // Today's task only needs the 1 remaining branch, starting at 0 done.
        let carried = store.tasks.first(where: { $0.id == task.id })!
        #expect(carried.completedPomodoros == 0)
        #expect(carried.estimatedPomodoros == 1)
        #expect(store.todayCompletedBranches == 0)
        #expect(store.timer.phase == .idle)
        // Yesterday's 3 completed branches stay archived on yesterday.
        #expect(store.tasks(on: yesterday).filter(\.isCompleted).first?.completedPomodoros == 3)

        // Finishing the one remaining branch counts exactly 1 for today.
        #expect(store.startFocus(taskID: task.id, at: today))
        store.tick(at: today.addingTimeInterval(1501))
        #expect(store.todayCompletedBranches == 1)
    }

    @Test func startingTaskSkipsPendingBreakSuggestion() {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }
        let a = makeTask(store, "A", estimate: 2)
        let b = makeTask(store, "B", estimate: 2)
        _ = store.startFocus(taskID: a.id, at: base)
        store.tick(at: base.addingTimeInterval(1501))
        #expect(store.timer.isWaitingForBreak)
        #expect(store.startFocus(taskID: b.id, at: base.addingTimeInterval(1520)))
        #expect(store.timer.phase == .focus)
        #expect(store.timer.taskID == b.id)
    }

    // MARK: - LifeOS Integration & Multi-Model Factory Tests

    private struct RecordingMockLLMClient: LLMClient {
        let providerKind: LLMProviderKind
        let modelIdentifier: String
        var endpointURL: URL? { nil }
        let onPrompt: @Sendable (String) -> Void

        func complete(_ request: LLMCompletionRequest) async throws -> LLMCompletionResponse {
            let sys = request.messages.first(where: { $0.role == .system })?.content ?? ""
            onPrompt(sys)
            return LLMCompletionResponse(
                content: "模拟模型回复完成",
                provider: providerKind,
                model: modelIdentifier
            )
        }
    }

    @Test func llmClientFactoryRoutesDeepSeekQwenDoubaoOllamaAndOffline() async throws {
        let dsClient = LLMClientFactory.makeClient(
            profile: AIProviderProfile(provider: .deepseek, model: "deepseek-chat"),
            apiKeyOverride: nil
        )
        #expect(dsClient.providerKind == .deepseek)
        #expect(dsClient.endpointURL?.absoluteString == "https://api.deepseek.com/v1/chat/completions")

        let qwenClient = LLMClientFactory.makeClient(
            profile: AIProviderProfile(provider: .qwen, model: "qwen-max"),
            apiKeyOverride: "sk-test-qwen"
        )
        #expect(qwenClient.providerKind == .qwen)
        #expect(qwenClient.modelIdentifier == "qwen-max")
        #expect(qwenClient.endpointURL?.absoluteString == "https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions")

        let doubaoClient = LLMClientFactory.makeClient(
            profile: AIProviderProfile(provider: .doubao, model: "ep-20261229-arktest"),
            apiKeyOverride: "ark-test-key"
        )
        #expect(doubaoClient.providerKind == .doubao)
        #expect(doubaoClient.modelIdentifier == "ep-20261229-arktest")
        #expect(doubaoClient.endpointURL?.absoluteString == "https://ark.cn-beijing.volces.com/api/v3/chat/completions")

        let ollamaClient = LLMClientFactory.makeClient(
            profile: AIProviderProfile(provider: .ollama, model: "qwen2.5:7b")
        )
        #expect(ollamaClient.providerKind == .ollama)
        #expect(ollamaClient.endpointURL?.absoluteString == "http://127.0.0.1:11434/v1/chat/completions")

        // Verify unauthenticated cloud adapter rejects missing key deterministically
        let noKeyAdapter = OpenAICompatibleLLMClient(
            providerKind: .deepseek,
            baseURL: LLMProviderKind.deepseek.defaultBaseURL,
            modelIdentifier: "deepseek-chat",
            apiKey: nil,
            requiresAuth: true
        )
        await #expect(throws: LLMClientError.missingAPIKey(.deepseek)) {
            _ = try await noKeyAdapter.complete(LLMCompletionRequest(
                messages: [LLMMessage(role: .user, content: "你好")]
            ))
        }

        // Offline local client succeeds with zero API key or network
        let localClient = LLMClientFactory.makeClient(profile: AIProviderProfile(provider: .offlineLocal))
        let localResp = try await localClient.complete(LLMCompletionRequest(
            messages: [
                LLMMessage(role: .system, content: "- 今日专注：25 分钟"),
                LLMMessage(role: .user, content: "总结今天")
            ]
        ))
        #expect(localResp.provider == .offlineLocal)
        #expect(localResp.content.contains("本地观察摘要"))
    }

    @Test func dailyMetricsAndExplainableInsightsEngine() {
        let calendar = Calendar.current
        let day0 = calendar.startOfDay(for: base).addingTimeInterval(10 * 3600)
        let day1 = calendar.date(byAdding: .day, value: 1, to: day0)!
        let (store, dir) = makeStore(launchDate: day1)
        defer { cleanup(dir) }

        // Empty window must honestly report insufficient == true
        #expect(store.moodInsight(days: 7).insufficient == true)
        #expect(store.taskCompletionInsight(days: 7).insufficient == true)

        // Score toggle behavior: tap 4 sets 4, tap 4 again clears to nil
        store.setDailyMetricScore(.mood, score: 4, on: day0, at: day0)
        #expect(store.dailyMetric(on: day0).mood == 4)
        store.setDailyMetricScore(.mood, score: 4, on: day0, at: day0)
        #expect(store.dailyMetric(on: day0).mood == nil)

        // Populate 2 days of mood, energy, tasks, and notes
        store.setDailyMetricScore(.mood, score: 3, on: day0, at: day0)
        store.setDailyMetricScore(.mood, score: 5, on: day1, at: day1)
        store.setDailyMetricScore(.energy, score: 4, on: day1, at: day1)

        let t1 = store.addTask(title: "高优核心开发", plannedDate: day1, priority: .high)!
        _ = store.addTask(title: "次要整理", plannedDate: day1, priority: .low)
        store.toggleTaskCompletion(t1.id, at: day1)

        _ = store.createNote(title: "今日复盘", body: "完成了核心接口设计", kind: .diary, entryDate: day1, at: day1)

        let moodCard = store.moodInsight(days: 7)
        #expect(moodCard.insufficient == false)
        #expect(moodCard.sampleCount == 2)
        #expect(moodCard.conclusion.contains("4.0"))

        let completionCard = store.taskCompletionInsight(days: 7)
        #expect(completionCard.insufficient == false)
        #expect(completionCard.conclusion.contains("50%"))

        let streakCard = store.journalStreakInsight(days: 7)
        #expect(streakCard.insufficient == false)
        #expect(streakCard.sampleCount == 1)
    }

    @Test func knowledgeRAGChunkingPermissionFilteringAttachmentsAndSkillManifest() throws {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        // 1. Note image attachment stored locally under temporary vault root
        let note = store.createNote(title: "架构草图", body: "记录设计", kind: .idea, entryDate: base, at: base)
        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let att = try store.attachImageToNote(note.id, imageData: fakePNG, filename: "diagram.png", rootDirectory: dir, at: base)
        #expect(att != nil)
        let savedPath = LocalFileVault.resolveURL(relativePath: att!.relativePath, rootDirectory: dir)
        #expect(FileManager.default.fileExists(atPath: savedPath.path))

        store.removeNoteAttachment(note.id, attachmentID: att!.id, rootDirectory: dir, at: base)
        #expect(!FileManager.default.fileExists(atPath: savedPath.path))
        #expect(store.notes.first(where: { $0.id == note.id })?.attachments.isEmpty == true)

        // 2. Heading-aware Markdown RAG chunking & space permission filtering
        let space = store.createKnowledgeSpace(name: "Rust 专栏", subtitle: "系统编程")!
        let doc = store.addKnowledgeMarkdownSnippet(
            title: "异步运行时笔记",
            content: """
            # Tokio 调度器
            工作窃取队列保证了多线程任务负载均衡。

            ## 零成本 Future
            状态机在编译期展开，无需额外堆分配。
            """,
            spaceID: space.id
        )!
        #expect(doc.chunks.count == 2)
        #expect(doc.chunks[0].headingPath.contains("Tokio 调度器"))
        #expect(doc.chunks[1].headingPath.contains("零成本 Future"))

        // User global search hits the chunk
        #expect(store.searchKnowledge(query: "工作窃取").first?.documentID == doc.id)

        // Agent without access to `space` cannot retrieve chunks from it
        #expect(store.searchKnowledge(query: "工作窃取", agentID: "study-planner").isEmpty)
        store.toggleSpaceAgentAccess(spaceID: space.id, agentID: "study-planner")
        #expect(store.searchKnowledge(query: "工作窃取", agentID: "study-planner").count == 1)

        // 3. SKILL.md frontmatter parser compatibility with LifeOS skills
        let skillMD = """
        ---
        name: custom-review
        description: 自定义双周复盘技能
        version: 1.2.0
        permission: read
        triggers:
          - 双周复盘
          - 阶段小结
        ---

        # 双周复盘助手
        输出过去两周的关键产出。
        """
        let parsed = SkillManifestLoader.parseSkillMarkdown(skillMD)
        #expect(parsed?.name == "custom-review")
        #expect(parsed?.displayTitle == "双周复盘助手")
        #expect(parsed?.permission == "read")
        #expect(parsed?.triggers == ["双周复盘", "阶段小结"])
    }

    @Test func controlledCompanionSafetyGuardPrivacyGateAndProposalConfirmation() async {
        let (store, dir) = makeStore()
        defer { cleanup(dir) }

        _ = store.addTask(title: "重构数据库索引", estimatedPomodoros: 2, plannedDate: base)
        _ = store.createNote(
            title: "私密日记标题",
            body: "这是一段绝密个人心事内容9981",
            kind: .diary,
            entryDate: base,
            at: base
        )

        // 1. High-risk psychological input is deterministically intercepted locally
        final class FlagBox: @unchecked Sendable { var called = false }
        let crisisBox = FlagBox()
        let crisisSpy = RecordingMockLLMClient(providerKind: .deepseek, modelIdentifier: "mock") { _ in
            crisisBox.called = true
        }
        await store.sendCompanionQuery("最近压力太大感觉活不下去", customClient: crisisSpy)
        #expect(crisisBox.called == false)
        #expect(store.companionMessages.last?.isSafetyNotice == true)
        #expect(store.companionMessages.last?.text.contains("12356") == true)

        // 2. Privacy Dual-Gate: allowNotesForAI defaults to false -> private diary NEVER enters prompt
        #expect(store.settings.allowNotesForAI == false)
        final class PromptBox: @unchecked Sendable { var value = "" }
        let box = PromptBox()
        let spyClient = RecordingMockLLMClient(providerKind: .qwen, modelIdentifier: "qwen-plus") { sys in
            box.value = sys
        }
        await store.sendCompanionQuery("总结今天并安排明天计划", customClient: spyClient)
        #expect(!box.value.contains("绝密个人心事内容9981"))
        #expect(box.value.contains("重构数据库索引"))

        // 3. Proposal requires explicit confirmation before mutating store.tasks
        let initialTaskCount = store.tasks.count
        let lastMsg = store.companionMessages.last!
        #expect(lastMsg.proposal?.status == .pending)
        #expect(store.tasks.count == initialTaskCount)

        let adopted = store.adoptCompanionProposal(messageID: lastMsg.id, customTitle: "明早专注：重构数据库索引")
        #expect(adopted != nil)
        #expect(store.tasks.count == initialTaskCount + 1)
        #expect(store.companionMessages.last?.proposal?.status == .adopted)

        // 4. Enabling allowNotesForAI allows `journal-insight` (which has .notes scope) to read diary excerpt
        var updated = store.settings
        updated.allowNotesForAI = true
        store.updateSettings(updated)
        await store.sendCompanionQuery("总结今天", customClient: spyClient)
        #expect(box.value.contains("绝密个人心事内容9981"))
        #expect(!store.auditLogs.isEmpty)
    }
}
