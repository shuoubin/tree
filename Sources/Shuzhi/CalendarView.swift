import SwiftUI
import EventKit
import ShuzhiCore

// MARK: - Calendar mode & helpers

private enum CalendarViewMode: String, CaseIterable, Identifiable {
    case day = "日"
    case week = "周"
    case month = "月"

    var id: String { rawValue }
}

private struct ScheduleDraft: Identifiable {
    let id = UUID()
    var editingTaskID: UUID?
    var title: String
    var plannedDate: Date
    var hasSpecificTime: Bool
    var hour: Int
    var minute: Int
    var estimatedBranches: Int
    var minutesPerBranch: Int
}

// MARK: - Optional macOS Apple Calendar read-only bridge

struct SystemCalendarEventItem: Identifiable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarTitle: String
}

@MainActor
final class SystemCalendarService: ObservableObject {
    static let shared = SystemCalendarService()

    @Published private(set) var isAuthorized = false
    @Published private(set) var permissionDenied = false
    @Published private(set) var events: [SystemCalendarEventItem] = []

    private let eventStore = EKEventStore()
    private var lastLoadedStart: Date?
    private var lastLoadedEnd: Date?

    private init() {
        refreshAuthorizationState()
    }

    func refreshAuthorizationState() {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            isAuthorized = (status == .fullAccess)
            permissionDenied = (status == .denied || status == .restricted)
        } else {
            isAuthorized = (status == .authorized)
            permissionDenied = (status == .denied || status == .restricted)
        }
    }

    func requestAccessAndLoad(from start: Date, to end: Date) {
        refreshAuthorizationState()
        if isAuthorized {
            loadEvents(from: start, to: end)
            return
        }

        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToEvents { [weak self] granted, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.refreshAuthorizationState()
                    if granted {
                        self.loadEvents(from: start, to: end)
                    }
                }
            }
        } else {
            eventStore.requestAccess(to: .event) { [weak self] granted, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.refreshAuthorizationState()
                    if granted {
                        self.loadEvents(from: start, to: end)
                    }
                }
            }
        }
    }

    func loadEvents(from start: Date, to end: Date) {
        refreshAuthorizationState()
        guard isAuthorized, end > start else {
            events = []
            return
        }
        lastLoadedStart = start
        lastLoadedEnd = end
        let predicate = eventStore.predicateForEvents(withStart: start, end: end, calendars: nil)
        let matched = eventStore.events(matching: predicate)
        events = matched.map { ev in
            SystemCalendarEventItem(
                id: "\(ev.eventIdentifier ?? UUID().uuidString)-\(ev.startDate.timeIntervalSince1970)",
                title: (ev.title?.isEmpty == false) ? ev.title! : "日程",
                startDate: ev.startDate,
                endDate: max(ev.startDate.addingTimeInterval(900), ev.endDate),
                isAllDay: ev.isAllDay,
                calendarTitle: ev.calendar.title
            )
        }
    }

    func events(on date: Date, calendar: Calendar) -> [SystemCalendarEventItem] {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return [] }
        return events.filter { $0.endDate > dayStart && $0.startDate < dayEnd }
    }
}

// MARK: - Main CalendarView

struct CalendarView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands
    @ObservedObject private var systemCalendar = SystemCalendarService.shared

    @AppStorage("shuzhi.calendar.showSystemEvents") private var showSystemEvents = false
    @State private var mode: CalendarViewMode = .day
    @State private var miniMonthAnchor: Date = Date()
    @State private var quickPlanTitle: String = ""
    @State private var scheduleDraft: ScheduleDraft?

    private var isoCalendar: Calendar {
        var cal = Calendar.autoupdatingCurrent
        cal.firstWeekday = 2 // Monday (ISO-8601, same as Session)
        cal.minimumDaysInFirstWeek = 4
        return cal
    }

    private var selectedDate: Date {
        commands.calendarDate
    }

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 680
            VStack(alignment: .leading, spacing: 14) {
                topBar(compact: compact)

                switch mode {
                case .day:
                    dayWorkspace(compact: compact)
                case .week:
                    weekWorkspace
                case .month:
                    monthWorkspace
                }
            }
            .padding(.top, 34)
            .padding(.leading, compact ? 18 : 28)
            .padding(.trailing, compact ? 16 : 26)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Palette.paper)
        .onAppear {
            miniMonthAnchor = selectedDate
            reloadSystemEventsIfNeeded()
        }
        .onChange(of: commands.calendarDate) { newDate in
            if !isoCalendar.isDate(newDate, equalTo: miniMonthAnchor, toGranularity: .month) {
                miniMonthAnchor = newDate
            }
            reloadSystemEventsIfNeeded()
        }
        .onChange(of: mode) { _ in
            reloadSystemEventsIfNeeded()
        }
        .onChange(of: showSystemEvents) { enabled in
            if enabled {
                let range = visibleDateRange
                systemCalendar.requestAccessAndLoad(from: range.start, to: range.end)
            }
        }
        .sheet(item: $scheduleDraft) { draft in
            SchedulePlanSheet(
                initial: draft,
                defaultBranchMinutes: store.settings.focusMinutes,
                onSave: { saved in
                    saveScheduleDraft(saved)
                }
            )
        }
    }

    // MARK: Top bar

    private func topBar(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .center, spacing: 8) {
                    Text(periodTitle)
                        .font(.app(compact ? 22 : 27, .bold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    if let badge = relativeDayBadge {
                        Text(badge)
                            .font(.app(11, .bold))
                            .foregroundStyle(isoCalendar.isDateInToday(selectedDate) ? Palette.accentStrong : Palette.inkSecondary)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(
                                Capsule().fill(isoCalendar.isDateInToday(selectedDate) ? Palette.accentSoft : Palette.cardSoft)
                            )
                    }
                }
                Text(periodSummaryText)
                    .font(.app(12, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            systemCalendarToggleButton

            modeSwitcher

            navigationControls

            Button {
                openNewDraft(on: selectedDate, hour: suggestedScheduleHour(for: selectedDate))
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                    Text("添加计划")
                        .font(.app(12, .semibold))
                }
                .foregroundStyle(Color.white)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(Palette.accent))
            }
            .buttonStyle(.plain)
            .help("在所选日期创建计划任务或排期")
        }
    }

    private var systemCalendarToggleButton: some View {
        Button {
            showSystemEvents.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: showSystemEvents ? "calendar.badge.checkmark" : "calendar.badge.plus")
                    .font(.system(size: 11, weight: .semibold))
                Text("系统日程")
                    .font(.app(11.5, .semibold))
            }
            .foregroundStyle(showSystemEvents ? Palette.accentStrong : Palette.inkSecondary)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                Capsule().fill(showSystemEvents ? Palette.accentSoft : Palette.card)
            )
            .overlay(
                Capsule().stroke(showSystemEvents ? Palette.accent.opacity(0.25) : Palette.line, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .help(systemCalendar.permissionDenied
              ? "系统日历权限未开启，可在系统设置 → 隐私与安全性 → 日历中允许树枝读取"
              : "在时间线上叠加显示本机 Apple 日历事件（仅本地只读）")
    }

    private var modeSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(CalendarViewMode.allCases) { item in
                let active = (mode == item)
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        mode = item
                    }
                } label: {
                    Text(item.rawValue)
                        .font(.app(12, .semibold))
                        .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                        .frame(width: 32, height: 26)
                        .background(
                            Capsule().fill(active ? Palette.accentSoft : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Capsule().fill(Palette.card))
        .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
    }

    private var navigationControls: some View {
        HStack(spacing: 4) {
            Button {
                stepDate(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 28, height: 30)
                    .background(Circle().fill(Palette.card))
                    .overlay(Circle().stroke(Palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("上一周期")

            Button {
                selectDate(Date())
                miniMonthAnchor = Date()
            } label: {
                Text("今天")
                    .font(.app(11.5, .semibold))
                    .foregroundStyle(isoCalendar.isDateInToday(selectedDate) ? Palette.accentStrong : Palette.ink)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule().fill(Palette.card))
                    .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)

            Button {
                stepDate(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 28, height: 30)
                    .background(Circle().fill(Palette.card))
                    .overlay(Circle().stroke(Palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("下一周期")
        }
    }

    // MARK: Day workspace (Double-pane: 24h timeline + Mini Calendar & Day Plans)

    private func dayWorkspace(compact: Bool) -> some View {
        HStack(alignment: .top, spacing: compact ? 12 : 16) {
            DayTimelineCard(
                date: selectedDate,
                calendar: isoCalendar,
                records: store.records(on: selectedDate),
                tasks: store.tasks(on: selectedDate),
                systemEvents: showSystemEvents ? systemCalendar.events(on: selectedDate, calendar: isoCalendar) : [],
                defaultBranchMinutes: store.settings.focusMinutes,
                timer: store.timer,
                now: store.now,
                onAddAtHour: { hour in
                    openNewDraft(on: selectedDate, hour: hour)
                },
                onEditTask: { task in
                    openEditDraft(for: task)
                },
                onStartTask: { task in
                    startFocusOnTask(task)
                },
                onToggleTask: { task in
                    store.toggleTaskCompletion(task.id)
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            VStack(spacing: 12) {
                miniMonthCard
                dayPlanSidebarCard
            }
            .frame(width: compact ? 242 : 284)
            .frame(maxHeight: .infinity)
        }
    }

    // MARK: Mini Month Calendar (ISO-8601 Monday start)

    private var miniMonthCard: some View {
        let days = monthGridDates(for: miniMonthAnchor)
        let weekdaySymbols = ["一", "二", "三", "四", "五", "六", "日"]

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(monthYearTitle(for: miniMonthAnchor))
                    .font(.app(13.5, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button {
                    if let prev = isoCalendar.date(byAdding: .month, value: -1, to: miniMonthAnchor) {
                        miniMonthAnchor = prev
                    }
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)

                Button {
                    if let next = isoCalendar.date(byAdding: .month, value: 1, to: miniMonthAnchor) {
                        miniMonthAnchor = next
                    }
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(width: 22, height: 22)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 0) {
                ForEach(weekdaySymbols, id: \.self) { sym in
                    Text(sym)
                        .font(.app(10, .semibold))
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 3) {
                ForEach(days, id: \.self) { day in
                    miniDayCell(day)
                }
            }
        }
        .padding(14)
        .cardSurface(radius: 20)
    }

    private func miniDayCell(_ day: Date) -> some View {
        let inMonth = isoCalendar.isDate(day, equalTo: miniMonthAnchor, toGranularity: .month)
        let isSelected = isoCalendar.isDate(day, inSameDayAs: selectedDate)
        let isToday = isoCalendar.isDateInToday(day)
        let hasFocus = store.focusSeconds(on: day) > 0
        let dayTasks = store.tasks(on: day)
        let hasPendingPlan = dayTasks.contains { !$0.isCompleted }
        let hasAnyPlan = !dayTasks.isEmpty
        let number = isoCalendar.component(.day, from: day)

        return Button {
            selectDate(day)
        } label: {
            VStack(spacing: 2) {
                Text("\(number)")
                    .font(.number(11.5, isSelected || isToday ? .bold : .medium))
                    .foregroundStyle(
                        isSelected
                            ? Color.white
                            : (isToday ? Palette.accentStrong : (inMonth ? Palette.ink : Palette.inkTertiary.opacity(0.55)))
                    )

                HStack(spacing: 2) {
                    if hasFocus {
                        Circle()
                            .fill(isSelected ? Color.white : Palette.accent)
                            .frame(width: 4, height: 4)
                    }
                    if hasAnyPlan {
                        Circle()
                            .fill(isSelected ? Color.white.opacity(0.85) : (hasPendingPlan ? Palette.amber : Palette.accent.opacity(0.5)))
                            .frame(width: 4, height: 4)
                    }
                }
                .frame(height: 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Palette.accent : (isToday ? Palette.accentSoft.opacity(0.75) : Color.clear))
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: Selected day's plan list sidebar

    private var dayPlanSidebarCard: some View {
        let dayTasks = store.tasks(on: selectedDate)
        let isPastDay = isoCalendar.startOfDay(for: selectedDate) < isoCalendar.startOfDay(for: store.now)
        let uncompletedOnDay = dayTasks.filter { !$0.isCompleted }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(isoCalendar.isDateInToday(selectedDate) ? "今日计划" : "\(selectedDate.zhMonthDay)计划")
                    .font(.app(14.5, .bold))
                    .foregroundStyle(Palette.ink)
                Text("\(dayTasks.filter(\.isCompleted).count)/\(dayTasks.count)")
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
                if isPastDay && !uncompletedOnDay.isEmpty {
                    Button("移到今天") {
                        for item in uncompletedOnDay {
                            store.carryOverTaskToToday(item.id)
                        }
                    }
                    .buttonStyle(.plain)
                    .font(.app(10.5, .bold))
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 7)
                    .frame(height: 21)
                    .background(Capsule().fill(Palette.accentSoft))
                }
            }

            HStack(spacing: 6) {
                TextField("添加这一天的计划…", text: $quickPlanTitle)
                    .textFieldStyle(.plain)
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.ink)
                    .onSubmit(addQuickPlanForSelectedDay)

                Button(action: addQuickPlanForSelectedDay) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color.white)
                        .frame(width: 22, height: 22)
                        .background(
                            Circle().fill(canQuickAdd ? Palette.accent : Palette.inkTertiary.opacity(0.4))
                        )
                }
                .buttonStyle(.plain)
                .disabled(!canQuickAdd)
            }
            .padding(.leading, 10)
            .padding(.trailing, 5)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.cardSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Palette.line, lineWidth: 1)
            )

            if dayTasks.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Palette.accent.opacity(0.65))
                    Text("这一天还没有计划")
                        .font(.app(12, .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Text("可在上方输入，或点击左侧时间线按时段排期。")
                        .font(.app(10.5, .regular))
                        .foregroundStyle(Palette.inkTertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 10)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 5) {
                        ForEach(dayTasks) { task in
                            daySidebarTaskRow(task, isPastDay: isPastDay)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: .infinity)
            }

            Divider().overlay(Palette.line.opacity(0.8))
            dayDiaryAndMoodBar
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .cardSurface(radius: 20)
    }

    private var dayDiaryAndMoodBar: some View {
        let dayNotes = store.notes(on: selectedDate)
        let mood = store.primaryMood(on: selectedDate)
        return HStack(spacing: 7) {
            if let mood {
                Text(mood.badgeText)
                    .font(.app(10.5, .bold))
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 7)
                    .frame(height: 22)
                    .background(Capsule().fill(Palette.accentSoft))
            } else {
                Image(systemName: "note.text")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.accent)
            }

            if dayNotes.isEmpty {
                Text("暂无当日日记")
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            } else {
                Button {
                    commands.showNotes(selecting: dayNotes.first?.id)
                } label: {
                    Text("\(dayNotes.count) 篇备忘 · \(dayNotes.first?.displayTitle ?? "")")
                        .font(.app(11, .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                }
                .buttonStyle(.plain)
            }

            Spacer(minLength: 2)

            Button {
                let diary = store.openOrCreateDiary(for: selectedDate, includeFocusSummary: true)
                commands.showNotes(selecting: diary.id)
            } label: {
                Text(dayNotes.contains(where: { $0.kind == .diary }) ? "看日记" : "写日记")
                    .font(.app(10.5, .bold))
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(Palette.accentSoft))
            }
            .buttonStyle(.plain)
        }
    }

    private func daySidebarTaskRow(_ task: TaskItem, isPastDay: Bool) -> some View {
        let mins = task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
        return HStack(spacing: 8) {
            Button {
                store.toggleTaskCompletion(task.id)
            } label: {
                ZStack {
                    Circle()
                        .stroke(task.isCompleted ? Palette.accent : Palette.lineStrong, lineWidth: 1.4)
                    if task.isCompleted {
                        Circle().fill(Palette.accent)
                        Image(systemName: "checkmark")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }
                .frame(width: 17, height: 17)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.app(12.5, .semibold))
                    .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.ink)
                    .strikethrough(task.isCompleted, color: Palette.inkTertiary)
                    .lineLimit(1)

                HStack(spacing: 4) {
                    if let time = task.scheduledTimeLabel {
                        Text(time)
                            .font(.number(9.5, .bold))
                            .foregroundStyle(Palette.accentStrong)
                    }
                    Text("\(task.completedPomodoros)/\(task.estimatedPomodoros) 枝 · \(mins)分")
                        .font(.app(10, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                openEditDraft(for: task)
            }

            Spacer(minLength: 2)

            if !task.isCompleted {
                if isPastDay {
                    Button {
                        store.carryOverTaskToToday(task.id)
                    } label: {
                        Image(systemName: "arrow.turn.up.right")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Palette.accentStrong)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Palette.accentSoft))
                    }
                    .buttonStyle(.plain)
                    .help("顺延到今天")
                } else if isoCalendar.isDateInToday(selectedDate) && store.timer.phase == .idle {
                    Button {
                        startFocusOnTask(task)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(Palette.accentStrong)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Palette.accentSoft))
                    }
                    .buttonStyle(.plain)
                    .help("开始专注")
                }
            }

            Menu {
                Button("编辑时间与枝数…") {
                    openEditDraft(for: task)
                }
                if !isoCalendar.isDateInToday(task.plannedDate) && !task.isCompleted {
                    Button("移到今天") {
                        store.carryOverTaskToToday(task.id)
                    }
                }
                Button(task.isCompleted ? "恢复为未完成" : "标记为已完成") {
                    store.toggleTaskCompletion(task.id)
                }
                Divider()
                Button("删除计划", role: .destructive) {
                    store.deleteTask(task.id)
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(width: 18, height: 22)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.cardSoft.opacity(0.65))
        )
    }

    // MARK: Week workspace (7-day timeline)

    private var weekWorkspace: some View {
        let weekDays = weekDates(containing: selectedDate)
        return WeekTimelineCard(
            days: weekDays,
            selectedDate: selectedDate,
            calendar: isoCalendar,
            store: store,
            systemCalendar: systemCalendar,
            showSystemEvents: showSystemEvents,
            onSelectDay: { day, switchToDay in
                selectDate(day)
                if switchToDay {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        mode = .day
                    }
                }
            },
            onAddAtDayHour: { day, hour in
                selectDate(day)
                openNewDraft(on: day, hour: hour)
            },
            onEditTask: { task in
                openEditDraft(for: task)
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Month workspace (Full 6x7 calendar grid)

    private var monthWorkspace: some View {
        let days = monthGridDates(for: selectedDate)
        let weekdayNames = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]

        return VStack(spacing: 8) {
            HStack(spacing: 6) {
                ForEach(weekdayNames, id: \.self) { name in
                    Text(name)
                        .font(.app(11.5, .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                }
            }

            GeometryReader { geo in
                let rowHeight = max(68, (geo.size.height - 5 * 6) / 6)
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7),
                    spacing: 6
                ) {
                    ForEach(days, id: \.self) { day in
                        monthGridCell(day, height: rowHeight)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .cardSurface(radius: 24)
    }

    private func monthGridCell(_ day: Date, height: CGFloat) -> some View {
        let inMonth = isoCalendar.isDate(day, equalTo: selectedDate, toGranularity: .month)
        let isToday = isoCalendar.isDateInToday(day)
        let isSelected = isoCalendar.isDate(day, inSameDayAs: selectedDate)
        let seconds = store.focusSeconds(on: day)
        let dayTasks = store.tasks(on: day)
        let dayMood = store.primaryMood(on: day)
        let dayNumber = isoCalendar.component(.day, from: day)

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text("\(dayNumber)")
                    .font(.number(12.5, isToday || isSelected ? .bold : .semibold))
                    .foregroundStyle(isToday ? Color.white : (inMonth ? Palette.ink : Palette.inkTertiary))
                    .padding(.horizontal, isToday ? 6 : 2)
                    .frame(height: 20)
                    .background(
                        Capsule().fill(isToday ? Palette.accent : Color.clear)
                    )

                if let dayMood {
                    Text(dayMood.emoji)
                        .font(.system(size: 11))
                        .help("心情：\(dayMood.label)")
                }

                Spacer(minLength: 2)

                if seconds >= 60 {
                    Text("\(seconds / 60)分")
                        .font(.number(9.5, .bold))
                        .foregroundStyle(Palette.accentStrong)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Palette.accentSoft))
                }
            }

            VStack(alignment: .leading, spacing: 2.5) {
                ForEach(dayTasks.prefix(2)) { task in
                    HStack(spacing: 3) {
                        Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(task.isCompleted ? Palette.accent : Palette.amber)
                        if let time = task.scheduledTimeLabel {
                            Text(time)
                                .font(.number(8.5, .bold))
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        Text(task.title)
                            .font(.app(10, .medium))
                            .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.ink)
                            .lineLimit(1)
                    }
                }
                if dayTasks.count > 2 {
                    Text("还有 \(dayTasks.count - 2) 项计划")
                        .font(.app(9.5, .medium))
                        .foregroundStyle(Palette.inkTertiary)
                } else if dayTasks.isEmpty && seconds > 0 {
                    let branchCount = store.completedRecords(on: day)
                    if branchCount > 0 {
                        Text("完成 \(branchCount) 枝专注")
                            .font(.app(9.5, .medium))
                            .foregroundStyle(Palette.accentStrong)
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(7)
        .frame(maxWidth: .infinity, minHeight: height, maxHeight: height, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(inMonth ? Palette.cardSoft.opacity(isSelected ? 0.95 : 0.52) : Palette.cardSoft.opacity(0.22))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    isSelected ? Palette.accent : Palette.line.opacity(inMonth ? 0.85 : 0.4),
                    lineWidth: isSelected ? 1.6 : 1
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .onTapGesture(count: 2) {
            selectDate(day)
            withAnimation(.easeInOut(duration: 0.15)) {
                mode = .day
            }
        }
        .onTapGesture {
            selectDate(day)
        }
    }

    // MARK: Actions & formatting

    private var canQuickAdd: Bool {
        !quickPlanTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func addQuickPlanForSelectedDay() {
        guard canQuickAdd else { return }
        _ = store.addTask(
            title: quickPlanTitle,
            estimatedPomodoros: 1,
            minutesPerBranch: store.settings.focusMinutes,
            plannedDate: selectedDate
        )
        quickPlanTitle = ""
    }

    private func selectDate(_ date: Date) {
        commands.calendarDate = date
    }

    private func stepDate(by delta: Int) {
        let component: Calendar.Component
        let amount: Int
        switch mode {
        case .day:
            component = .day
            amount = delta
        case .week:
            component = .day
            amount = delta * 7
        case .month:
            component = .month
            amount = delta
        }
        if let updated = isoCalendar.date(byAdding: component, value: amount, to: selectedDate) {
            selectDate(updated)
            miniMonthAnchor = updated
        }
    }

    private func suggestedScheduleHour(for date: Date) -> Int {
        if isoCalendar.isDateInToday(date) {
            let h = isoCalendar.component(.hour, from: store.now)
            return min(23, max(0, h + 1))
        }
        return 9
    }

    private func openNewDraft(on date: Date, hour: Int) {
        scheduleDraft = ScheduleDraft(
            editingTaskID: nil,
            title: "",
            plannedDate: date,
            hasSpecificTime: true,
            hour: min(23, max(0, hour)),
            minute: 0,
            estimatedBranches: 1,
            minutesPerBranch: store.settings.focusMinutes
        )
    }

    private func openEditDraft(for task: TaskItem) {
        let mins = task.scheduledMinutesOfDay
        scheduleDraft = ScheduleDraft(
            editingTaskID: task.id,
            title: task.title,
            plannedDate: task.plannedDate,
            hasSpecificTime: mins != nil,
            hour: (mins ?? 540) / 60,
            minute: (mins ?? 540) % 60,
            estimatedBranches: task.estimatedPomodoros,
            minutesPerBranch: task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
        )
    }

    private func saveScheduleDraft(_ draft: ScheduleDraft) {
        let cleanTitle = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let minutesOfDay = draft.hasSpecificTime ? (draft.hour * 60 + draft.minute) : nil

        if let id = draft.editingTaskID {
            store.renameTask(id, to: cleanTitle)
            store.setEstimate(id, to: draft.estimatedBranches)
            store.setMinutesPerBranch(id, minutes: draft.minutesPerBranch)
            store.rescheduleTask(id, plannedDate: draft.plannedDate, scheduledMinutesOfDay: minutesOfDay)
        } else {
            _ = store.addTask(
                title: cleanTitle,
                estimatedPomodoros: draft.estimatedBranches,
                minutesPerBranch: draft.minutesPerBranch,
                plannedDate: draft.plannedDate,
                scheduledMinutesOfDay: minutesOfDay
            )
        }
        selectDate(draft.plannedDate)
    }

    private func startFocusOnTask(_ task: TaskItem) {
        guard store.timer.phase == .idle, !task.isCompleted else { return }
        if !isoCalendar.isDateInToday(task.plannedDate) {
            store.carryOverTaskToToday(task.id)
        }
        if store.startFocus(taskID: task.id) {
            commands.section = .today
        }
    }

    private var visibleDateRange: (start: Date, end: Date) {
        switch mode {
        case .day:
            let s = isoCalendar.startOfDay(for: selectedDate)
            let e = isoCalendar.date(byAdding: .day, value: 1, to: s) ?? s.addingTimeInterval(86_400)
            return (s, e)
        case .week:
            let days = weekDates(containing: selectedDate)
            let s = isoCalendar.startOfDay(for: days.first ?? selectedDate)
            let e = isoCalendar.date(byAdding: .day, value: 7, to: s) ?? s.addingTimeInterval(7 * 86_400)
            return (s, e)
        case .month:
            let days = monthGridDates(for: selectedDate)
            let s = isoCalendar.startOfDay(for: days.first ?? selectedDate)
            let e = isoCalendar.date(byAdding: .day, value: days.count, to: s) ?? s.addingTimeInterval(42 * 86_400)
            return (s, e)
        }
    }

    private func reloadSystemEventsIfNeeded() {
        guard showSystemEvents else { return }
        let range = visibleDateRange
        systemCalendar.requestAccessAndLoad(from: range.start, to: range.end)
    }

    private var periodTitle: String {
        switch mode {
        case .day:
            return selectedDate.zhMonthDayWeekday
        case .week:
            let days = weekDates(containing: selectedDate)
            let weekNum = isoCalendar.component(.weekOfYear, from: selectedDate)
            if let first = days.first, let last = days.last {
                return "\(first.zhMonthDay) – \(last.zhMonthDay) · 第 \(weekNum) 周"
            }
            return monthYearTitle(for: selectedDate)
        case .month:
            return monthYearTitle(for: selectedDate)
        }
    }

    private var relativeDayBadge: String? {
        guard mode == .day else { return nil }
        if isoCalendar.isDateInToday(selectedDate) { return "今天" }
        if isoCalendar.isDateInYesterday(selectedDate) { return "昨天" }
        if isoCalendar.isDateInTomorrow(selectedDate) { return "明天" }
        return nil
    }

    private var periodSummaryText: String {
        switch mode {
        case .day:
            let focusSecs = store.focusSeconds(on: selectedDate)
            let dayTasks = store.tasks(on: selectedDate)
            let branches = store.completedBranches(on: selectedDate)
            return "当日专注 \(formatShortMinutes(focusSecs)) · 完成 \(branches) 枝 · 计划 \(dayTasks.filter(\.isCompleted).count)/\(dayTasks.count) 项"
        case .week:
            let days = weekDates(containing: selectedDate)
            let secs = days.reduce(0) { $0 + store.focusSeconds(on: $1) }
            let plans = days.reduce(0) { $0 + store.tasks(on: $1).count }
            return "本周专注 \(formatShortMinutes(secs)) · 共排期 \(plans) 项计划"
        case .month:
            let monthDays = monthGridDates(for: selectedDate).filter {
                isoCalendar.isDate($0, equalTo: selectedDate, toGranularity: .month)
            }
            let secs = monthDays.reduce(0) { $0 + store.focusSeconds(on: $1) }
            let plans = monthDays.reduce(0) { $0 + store.tasks(on: $1).count }
            return "本月专注 \(formatShortMinutes(secs)) · 共 \(plans) 项计划（双击任意日期进入时间线）"
        }
    }

    private func monthYearTitle(for date: Date) -> String {
        date.formatted(.dateTime.year().month(.wide).locale(Locale(identifier: "zh_CN")))
    }

    private func weekDates(containing date: Date) -> [Date] {
        let dayStart = isoCalendar.startOfDay(for: date)
        let weekday = isoCalendar.component(.weekday, from: dayStart)
        // ISO Monday = 2 -> offset 0; Sunday = 1 -> offset 6
        let offsetFromMonday = (weekday + 5) % 7
        let monday = isoCalendar.date(byAdding: .day, value: -offsetFromMonday, to: dayStart) ?? dayStart
        return (0..<7).compactMap { isoCalendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private func monthGridDates(for date: Date) -> [Date] {
        let comps = isoCalendar.dateComponents([.year, .month], from: date)
        let firstOfMonth = isoCalendar.date(from: comps) ?? isoCalendar.startOfDay(for: date)
        let weekday = isoCalendar.component(.weekday, from: firstOfMonth)
        let leadingDays = (weekday + 5) % 7
        let start = isoCalendar.date(byAdding: .day, value: -leadingDays, to: firstOfMonth) ?? firstOfMonth
        return (0..<42).compactMap { isoCalendar.date(byAdding: .day, value: $0, to: start) }
    }
}

// MARK: - Day 24-Hour Timeline Card

private struct DayTimelineCard: View {
    let date: Date
    let calendar: Calendar
    let records: [FocusRecord]
    let tasks: [TaskItem]
    let systemEvents: [SystemCalendarEventItem]
    let defaultBranchMinutes: Int
    let timer: TimerState
    let now: Date
    let onAddAtHour: (Int) -> Void
    let onEditTask: (TaskItem) -> Void
    let onStartTask: (TaskItem) -> Void
    let onToggleTask: (TaskItem) -> Void

    @State private var hoveredHour: Int?

    private let hourHeight: CGFloat = 54
    private let labelWidth: CGFloat = 48

    private var unscheduledTasks: [TaskItem] {
        tasks.filter { $0.scheduledMinutesOfDay == nil }
    }

    private var scheduledTasks: [TaskItem] {
        tasks.filter { $0.scheduledMinutesOfDay != nil }
    }

    private var allDaySystemEvents: [SystemCalendarEventItem] {
        systemEvents.filter(\.isAllDay)
    }

    private var timedSystemEvents: [SystemCalendarEventItem] {
        systemEvents.filter { !$0.isAllDay }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            timelineHeader

            if !unscheduledTasks.isEmpty || !allDaySystemEvents.isEmpty {
                allDayStrip
            }

            Divider()
                .overlay(Palette.line)

            ScrollViewReader { scrollProxy in
                ScrollView(.vertical) {
                    ZStack(alignment: .topLeading) {
                        hourRowsBackground

                        GeometryReader { geo in
                            let laneLeft = labelWidth + 10
                            let laneWidth = max(120, geo.size.width - laneLeft - 14)

                            ZStack(alignment: .topLeading) {
                                // 1. Optional Apple Calendar timed events
                                ForEach(timedSystemEvents) { ev in
                                    systemEventBlock(ev, left: laneLeft, width: laneWidth)
                                }

                                // 2. Scheduled tasks on timeline
                                ForEach(scheduledTasks) { task in
                                    scheduledTaskBlock(task, left: laneLeft, width: laneWidth)
                                }

                                // 3. Completed & partial FocusRecords
                                ForEach(records) { rec in
                                    focusRecordBlock(rec, left: laneLeft, width: laneWidth)
                                }

                                // 4. Live / projected ongoing focus session on Today
                                if calendar.isDateInToday(date), timer.phase == .focus {
                                    liveFocusBlock(left: laneLeft, width: laneWidth)
                                }

                                // 5. Current time red/green indicator pointer on Today
                                if calendar.isDateInToday(date) {
                                    currentTimeIndicator(totalWidth: geo.size.width)
                                }
                            }
                        }
                    }
                    .frame(height: hourHeight * 24)
                    .padding(.vertical, 8)
                }
                .onAppear {
                    scrollToInitialHour(scrollProxy)
                }
                .onChange(of: date) { _ in
                    scrollToInitialHour(scrollProxy)
                }
            }
        }
        .cardSurface(radius: 24)
    }

    private var timelineHeader: some View {
        HStack(spacing: 12) {
            Label("时间线", systemImage: "clock")
                .font(.app(13.5, .bold))
                .foregroundStyle(Palette.ink)

            Spacer()

            legendDot(color: Palette.accent, text: "已完成专注")
            legendDot(color: Palette.amber, text: "提前结束")
            legendOutlineDot(color: Palette.accentStrong, text: "计划排期")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.app(10.5, .medium))
                .foregroundStyle(Palette.inkSecondary)
        }
    }

    private func legendOutlineDot(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .strokeBorder(color, style: StrokeStyle(lineWidth: 1.4, dash: [2, 1.5]))
                .frame(width: 7, height: 7)
            Text(text)
                .font(.app(10.5, .medium))
                .foregroundStyle(Palette.inkSecondary)
        }
    }

    private var allDayStrip: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("全天")
                .font(.app(10.5, .semibold))
                .foregroundStyle(Palette.inkTertiary)
                .frame(width: labelWidth, alignment: .trailing)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(allDaySystemEvents) { ev in
                        HStack(spacing: 4) {
                            Image(systemName: "calendar")
                                .font(.system(size: 9, weight: .semibold))
                            Text(ev.title)
                                .font(.app(10.5, .medium))
                                .lineLimit(1)
                        }
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Palette.cardSoft))
                    }

                    ForEach(unscheduledTasks) { task in
                        Button {
                            onEditTask(task)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "leaf.fill")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(task.title)
                                    .font(.app(10.5, .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.accentStrong)
                            .padding(.horizontal, 8)
                            .frame(height: 22)
                            .background(Capsule().fill(Palette.accentSoft.opacity(task.isCompleted ? 0.45 : 0.85)))
                        }
                        .buttonStyle(.plain)
                        .help("点击为该计划指定时间段")
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private var hourRowsBackground: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { hour in
                HStack(alignment: .top, spacing: 8) {
                    Text(String(format: "%02d:00", hour))
                        .font(.number(10.5, .medium))
                        .foregroundStyle(Palette.inkTertiary)
                        .frame(width: labelWidth, alignment: .trailing)
                        .offset(y: -6)

                    VStack(spacing: 0) {
                        Rectangle()
                            .fill(Palette.line.opacity(0.65))
                            .frame(height: 1)
                        Spacer(minLength: 0)
                    }
                    .overlay(alignment: .topTrailing) {
                        if hoveredHour == hour {
                            Button {
                                onAddAtHour(hour)
                            } label: {
                                HStack(spacing: 3) {
                                    Image(systemName: "plus")
                                        .font(.system(size: 8.5, weight: .bold))
                                    Text(String(format: "%02d:00 排期", hour))
                                        .font(.app(9.5, .semibold))
                                }
                                .foregroundStyle(Palette.accentStrong)
                                .padding(.horizontal, 7)
                                .frame(height: 19)
                                .background(Capsule().fill(Palette.accentSoft))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                            .padding(.trailing, 14)
                        }
                    }
                }
                .frame(height: hourHeight)
                .id(hour)
                .contentShape(Rectangle())
                .onHover { inside in
                    if inside {
                        hoveredHour = hour
                    } else if hoveredHour == hour {
                        hoveredHour = nil
                    }
                }
                .onTapGesture(count: 2) {
                    onAddAtHour(hour)
                }
            }
        }
    }

    // MARK: Timeline blocks

    private func yGeometry(start: Date, end: Date, minHeight: CGFloat = 22) -> (y: CGFloat, height: CGFloat)? {
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return nil }
        let clampedStart = max(dayStart, start)
        let clampedEnd = min(dayEnd, max(clampedStart.addingTimeInterval(60), end))
        guard clampedEnd > dayStart, clampedStart < dayEnd else { return nil }

        let startMinutes = clampedStart.timeIntervalSince(dayStart) / 60.0
        let durationMinutes = max(1, clampedEnd.timeIntervalSince(clampedStart) / 60.0)
        let y = CGFloat(startMinutes / 60.0) * hourHeight
        let h = max(minHeight, CGFloat(durationMinutes / 60.0) * hourHeight - 1.5)
        return (y, min(h, hourHeight * 24 - y))
    }

    @ViewBuilder
    private func systemEventBlock(_ ev: SystemCalendarEventItem, left: CGFloat, width: CGFloat) -> some View {
        if let rect = yGeometry(start: ev.startDate, end: ev.endDate, minHeight: 20) {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Palette.inkTertiary)
                    .frame(width: 3)
                Text(ev.title)
                    .font(.app(11, .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                Text("\(ev.startDate.zhTime)–\(ev.endDate.zhTime)")
                    .font(.number(9.5, .medium))
                    .foregroundStyle(Palette.inkTertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .frame(width: width, height: rect.height, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Palette.cardSoft.opacity(0.75))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Palette.lineStrong.opacity(0.7), lineWidth: 1)
            )
            .offset(x: left, y: rect.y)
        }
    }

    @ViewBuilder
    private func scheduledTaskBlock(_ task: TaskItem, left: CGFloat, width: CGFloat) -> some View {
        if let interval = task.scheduledInterval(calendar: calendar, defaultBranchMinutes: defaultBranchMinutes),
           let rect = yGeometry(start: interval.start, end: interval.end, minHeight: 26) {
            let hasOverlapRecord = records.contains { $0.endedAt > interval.start && $0.startedAt < interval.end }
            let blockWidth = hasOverlapRecord ? max(110, width * 0.48) : width
            let blockX = hasOverlapRecord ? (left + width - blockWidth) : left

            HStack(alignment: .center, spacing: 6) {
                Button {
                    onToggleTask(task)
                } label: {
                    Image(systemName: task.isCompleted ? "checkmark.circle.fill" : "circle.dashed")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(task.isCompleted ? Palette.accent : Palette.accentStrong)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 1) {
                    Text(task.title)
                        .font(.app(11.5, .bold))
                        .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.accentStrong)
                        .strikethrough(task.isCompleted, color: Palette.inkTertiary)
                        .lineLimit(1)
                    if rect.height >= 36 {
                        Text("计划 \(interval.start.zhTime)–\(interval.end.zhTime) · \(task.completedPomodoros)/\(task.estimatedPomodoros) 枝")
                            .font(.app(9.5, .medium))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 2)

                if !task.isCompleted && calendar.isDateInToday(date) && timer.phase == .idle {
                    Button {
                        onStartTask(task)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(Palette.accent))
                    }
                    .buttonStyle(.plain)
                    .help("立即开始这轮计划专注")
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .frame(width: blockWidth, height: rect.height, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.accentFaint.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        Palette.accent.opacity(task.isCompleted ? 0.25 : 0.55),
                        style: StrokeStyle(lineWidth: 1.3, dash: [5, 3])
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture {
                onEditTask(task)
            }
            .offset(x: blockX, y: rect.y)
        }
    }

    @ViewBuilder
    private func focusRecordBlock(_ record: FocusRecord, left: CGFloat, width: CGFloat) -> some View {
        if let rect = yGeometry(start: record.startedAt, end: record.endedAt, minHeight: 24) {
            let hasOverlapSchedule = scheduledTasks.contains { t in
                guard let iv = t.scheduledInterval(calendar: calendar, defaultBranchMinutes: defaultBranchMinutes) else {
                    return false
                }
                return record.endedAt > iv.start && record.startedAt < iv.end
            }
            let blockWidth = hasOverlapSchedule ? max(120, width * 0.50) : width

            HStack(alignment: .center, spacing: 7) {
                Image(systemName: record.completed ? "leaf.fill" : "leaf")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(record.completed ? Palette.heroLeaf : Palette.amber)

                VStack(alignment: .leading, spacing: 1) {
                    Text(record.taskTitle)
                        .font(.app(11.5, .bold))
                        .foregroundStyle(record.completed ? Palette.heroText : Palette.ink)
                        .lineLimit(1)
                    if rect.height >= 34 {
                        Text("\(record.startedAt.zhTime)–\(record.endedAt.zhTime) · \(max(1, record.actualSeconds / 60)) 分钟")
                            .font(.app(9.5, .medium))
                            .foregroundStyle(record.completed ? Palette.heroMuted.opacity(0.88) : Palette.inkSecondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                Text(record.completed ? "完成一枝" : "\(max(1, record.actualSeconds / 60))分")
                    .font(.app(9.5, .bold))
                    .foregroundStyle(record.completed ? Palette.heroText : Palette.amber)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        Capsule().fill(record.completed ? Color.white.opacity(0.15) : Palette.card.opacity(0.8))
                    )
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(width: blockWidth, height: rect.height, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(
                        record.completed
                            ? AnyShapeStyle(Palette.heroGradient)
                            : AnyShapeStyle(Palette.amberSoft)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(record.completed ? Color.white.opacity(0.14) : Palette.amber.opacity(0.35), lineWidth: 1)
            )
            .shadow(color: Palette.shadow.opacity(0.6), radius: 5, x: 0, y: 2)
            .offset(x: left, y: rect.y)
        }
    }

    @ViewBuilder
    private func liveFocusBlock(left: CGFloat, width: CGFloat) -> some View {
        let start = timer.focusStartedAt ?? now.addingTimeInterval(-TimeInterval(max(0, timer.totalSeconds - timer.remaining(at: now))))
        let projectedEnd = timer.endDate ?? now.addingTimeInterval(TimeInterval(timer.remainingSeconds))
        if let rect = yGeometry(start: start, end: projectedEnd, minHeight: 26) {
            HStack(spacing: 7) {
                Circle()
                    .fill(Palette.heroLeaf)
                    .frame(width: 7, height: 7)
                Text("\(timer.taskTitle ?? "专注中") · 正在生长（预计 \(projectedEnd.zhTime) 完成）")
                    .font(.app(11, .bold))
                    .foregroundStyle(Palette.heroText)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(width: width, height: rect.height, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.accent.opacity(0.88))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Palette.heroGold, lineWidth: 1.4)
            )
            .offset(x: left, y: rect.y)
        }
    }

    private func currentTimeIndicator(totalWidth: CGFloat) -> some View {
        let dayStart = calendar.startOfDay(for: now)
        let mins = max(0, min(1439, now.timeIntervalSince(dayStart) / 60.0))
        let y = CGFloat(mins / 60.0) * hourHeight

        return HStack(spacing: 0) {
            Spacer().frame(width: labelWidth + 3)
            Circle()
                .fill(Palette.danger)
                .frame(width: 8, height: 8)
            Rectangle()
                .fill(Palette.danger)
                .frame(height: 1.5)
        }
        .frame(width: totalWidth - 8)
        .offset(y: y - 4)
        .allowsHitTesting(false)
    }

    private func scrollToInitialHour(_ proxy: ScrollViewProxy) {
        let targetHour: Int
        if calendar.isDateInToday(date) {
            targetHour = max(0, calendar.component(.hour, from: now) - 2)
        } else if let firstRec = records.first {
            targetHour = max(0, calendar.component(.hour, from: firstRec.startedAt) - 1)
        } else if let firstScheduled = scheduledTasks.compactMap(\.scheduledMinutesOfDay).min() {
            targetHour = max(0, firstScheduled / 60 - 1)
        } else {
            targetHour = 8
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            proxy.scrollTo(min(18, targetHour), anchor: .top)
        }
    }
}

// MARK: - Week 7-Day Timeline Card

private struct WeekTimelineCard: View {
    let days: [Date]
    let selectedDate: Date
    let calendar: Calendar
    @ObservedObject var store: AppStore
    @ObservedObject var systemCalendar: SystemCalendarService
    let showSystemEvents: Bool
    let onSelectDay: (Date, Bool) -> Void
    let onAddAtDayHour: (Date, Int) -> Void
    let onEditTask: (TaskItem) -> Void

    private let hourHeight: CGFloat = 46
    private let labelWidth: CGFloat = 44

    var body: some View {
        VStack(spacing: 0) {
            weekHeaderRow
            Divider().overlay(Palette.line)

            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    HStack(alignment: .top, spacing: 0) {
                        VStack(spacing: 0) {
                            ForEach(0..<24, id: \.self) { hour in
                                Text(String(format: "%02d:00", hour))
                                    .font(.number(10, .medium))
                                    .foregroundStyle(Palette.inkTertiary)
                                    .frame(width: labelWidth, height: hourHeight, alignment: .topTrailing)
                                    .padding(.trailing, 6)
                                    .offset(y: -5)
                                    .id(hour)
                            }
                        }

                        GeometryReader { geo in
                            let colWidth = max(60, geo.size.width / CGFloat(max(1, days.count)))
                            HStack(spacing: 0) {
                                ForEach(days, id: \.self) { day in
                                    weekDayColumn(day: day, width: colWidth)
                                }
                            }
                        }
                    }
                    .frame(height: hourHeight * 24)
                    .padding(.vertical, 8)
                }
                .onAppear {
                    let h = max(0, calendar.component(.hour, from: store.now) - 2)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        proxy.scrollTo(min(18, h), anchor: .top)
                    }
                }
            }
        }
        .cardSurface(radius: 24)
    }

    private var weekHeaderRow: some View {
        HStack(spacing: 0) {
            Spacer().frame(width: labelWidth + 6)

            ForEach(days, id: \.self) { day in
                let isToday = calendar.isDateInToday(day)
                let isSelected = calendar.isDate(day, inSameDayAs: selectedDate)
                let mins = store.focusSeconds(on: day) / 60
                let weekday = day.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))
                let num = calendar.component(.day, from: day)

                Button {
                    onSelectDay(day, false)
                } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Text(weekday)
                                .font(.app(11, .semibold))
                                .foregroundStyle(isToday ? Palette.accentStrong : Palette.inkSecondary)
                            Text("\(num)")
                                .font(.number(13, .bold))
                                .foregroundStyle(isToday ? Color.white : Palette.ink)
                                .padding(.horizontal, isToday ? 6 : 2)
                                .frame(height: 20)
                                .background(Capsule().fill(isToday ? Palette.accent : Color.clear))
                        }
                        Text(mins > 0 ? "专注 \(mins) 分" : " ")
                            .font(.app(9.5, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? Palette.accentSoft.opacity(0.6) : Color.clear)
                    )
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded {
                    onSelectDay(day, true)
                })
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
    }

    private func weekDayColumn(day: Date, width: CGFloat) -> some View {
        let dayRecords = store.records(on: day)
        let dayScheduled = store.tasks(on: day).filter { $0.scheduledMinutesOfDay != nil }
        let sysEvents = showSystemEvents
            ? systemCalendar.events(on: day, calendar: calendar).filter { !$0.isAllDay }
            : []

        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                ForEach(0..<24, id: \.self) { hour in
                    Rectangle()
                        .fill(Color.clear)
                        .frame(height: hourHeight)
                        .overlay(alignment: .top) {
                            Rectangle()
                                .fill(Palette.line.opacity(0.55))
                                .frame(height: 1)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) {
                            onAddAtDayHour(day, hour)
                        }
                }
            }

            Rectangle()
                .fill(Palette.line.opacity(0.6))
                .frame(width: 1, height: hourHeight * 24)

            ForEach(sysEvents) { ev in
                if let rect = blockRect(on: day, start: ev.startDate, end: ev.endDate, minH: 16) {
                    Text(ev.title)
                        .font(.app(9.5, .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 4)
                        .frame(width: max(20, width - 6), height: rect.height, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Palette.cardSoft))
                        .offset(x: 3, y: rect.y)
                }
            }

            ForEach(dayScheduled) { task in
                if let iv = task.scheduledInterval(calendar: calendar, defaultBranchMinutes: store.settings.focusMinutes),
                   let rect = blockRect(on: day, start: iv.start, end: iv.end, minH: 20) {
                    Text(task.title)
                        .font(.app(10, .bold))
                        .foregroundStyle(Palette.accentStrong)
                        .lineLimit(2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .frame(width: max(20, width - 6), height: rect.height, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Palette.accentFaint))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(Palette.accent.opacity(0.55), style: StrokeStyle(lineWidth: 1.1, dash: [4, 2]))
                        )
                        .onTapGesture {
                            onEditTask(task)
                        }
                        .offset(x: 3, y: rect.y)
                }
            }

            ForEach(dayRecords) { rec in
                if let rect = blockRect(on: day, start: rec.startedAt, end: rec.endedAt, minH: 20) {
                    Text(rec.taskTitle)
                        .font(.app(10, .bold))
                        .foregroundStyle(rec.completed ? Palette.heroText : Palette.ink)
                        .lineLimit(2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .frame(width: max(20, width - 6), height: rect.height, alignment: .topLeading)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(rec.completed ? AnyShapeStyle(Palette.heroGradient) : AnyShapeStyle(Palette.amberSoft))
                        )
                        .offset(x: 3, y: rect.y)
                }
            }

            if calendar.isDateInToday(day) {
                let dayStart = calendar.startOfDay(for: store.now)
                let mins = max(0, min(1439, store.now.timeIntervalSince(dayStart) / 60.0))
                let y = CGFloat(mins / 60.0) * hourHeight
                Rectangle()
                    .fill(Palette.danger)
                    .frame(width: max(10, width - 2), height: 1.5)
                    .offset(x: 1, y: y)
            }
        }
        .frame(width: width, height: hourHeight * 24)
    }

    private func blockRect(on day: Date, start: Date, end: Date, minH: CGFloat) -> (y: CGFloat, height: CGFloat)? {
        let dayStart = calendar.startOfDay(for: day)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return nil }
        let s = max(dayStart, start)
        let e = min(dayEnd, max(s.addingTimeInterval(60), end))
        guard e > dayStart, s < dayEnd else { return nil }
        let startMins = s.timeIntervalSince(dayStart) / 60.0
        let durMins = max(1, e.timeIntervalSince(s) / 60.0)
        let y = CGFloat(startMins / 60.0) * hourHeight
        let h = max(minH, CGFloat(durMins / 60.0) * hourHeight - 1)
        return (y, min(h, hourHeight * 24 - y))
    }
}

// MARK: - Schedule / Edit Plan Sheet

private struct SchedulePlanSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State var draft: ScheduleDraft
    let defaultBranchMinutes: Int
    let onSave: (ScheduleDraft) -> Void

    init(
        initial: ScheduleDraft,
        defaultBranchMinutes: Int,
        onSave: @escaping (ScheduleDraft) -> Void
    ) {
        _draft = State(initialValue: initial)
        self.defaultBranchMinutes = defaultBranchMinutes
        self.onSave = onSave
    }

    private var canSave: Bool {
        !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(draft.editingTaskID == nil ? "添加日历计划" : "编辑日历计划")
                .font(.app(19, .bold))
                .foregroundStyle(Palette.ink)

            VStack(alignment: .leading, spacing: 6) {
                Text("计划名称")
                    .font(.app(12, .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                TextField("例如：阅读论文、复习第四章…", text: $draft.title)
                    .textFieldStyle(.plain)
                    .font(.app(14, .regular))
                    .foregroundStyle(Palette.ink)
                    .padding(.horizontal, 12)
                    .frame(height: 36)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.cardSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Palette.line, lineWidth: 1)
                    )
                    .onSubmit {
                        if canSave {
                            onSave(draft)
                            dismiss()
                        }
                    }
            }

            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("计划日期")
                        .font(.app(12, .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    DatePicker(
                        "",
                        selection: $draft.plannedDate,
                        displayedComponents: [.date]
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 6) {
                    Text("在时间线上指定开始时刻")
                        .font(.app(12, .semibold))
                        .foregroundStyle(Palette.inkSecondary)
                    Toggle("", isOn: $draft.hasSpecificTime)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(Palette.accent)
                }
            }

            if draft.hasSpecificTime {
                HStack(spacing: 10) {
                    Text("开始时间")
                        .font(.app(12.5, .semibold))
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Picker("时", selection: $draft.hour) {
                        ForEach(0..<24, id: \.self) { h in
                            Text(String(format: "%02d 时", h)).tag(h)
                        }
                    }
                    .frame(width: 96)

                    Picker("分", selection: $draft.minute) {
                        ForEach([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55], id: \.self) { m in
                            Text(String(format: "%02d 分", m)).tag(m)
                        }
                    }
                    .frame(width: 96)
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.cardSoft)
                )
            }

            HStack(spacing: 12) {
                Text("预计树枝数")
                    .font(.app(12.5, .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                IntStepper(value: $draft.estimatedBranches, range: 1...12, suffix: "枝")
            }

            HStack(spacing: 12) {
                Text("每枝时长")
                    .font(.app(12.5, .semibold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                IntStepper(value: $draft.minutesPerBranch, range: 5...120, suffix: "分钟")
            }

            Text("预计总专注时长：\(draft.estimatedBranches * draft.minutesPerBranch) 分钟")
                .font(.app(11.5, .medium))
                .foregroundStyle(Palette.accentStrong)

            HStack(spacing: 10) {
                Button("取消") {
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.cardSoft,
                    foreground: Palette.inkSecondary,
                    height: 38,
                    fontSize: 13
                ))

                Button("保存计划") {
                    onSave(draft)
                    dismiss()
                }
                .buttonStyle(PillButtonStyle(
                    fill: canSave ? Palette.accent : Palette.inkTertiary.opacity(0.4),
                    foreground: Color.white,
                    height: 38,
                    fontSize: 13
                ))
                .disabled(!canSave)
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(width: 390)
        .background(Palette.card)
    }
}
