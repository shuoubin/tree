import SwiftUI
import ShuzhiCore

struct TodayView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    var body: some View {
        GeometryReader { proxy in
            let compactW = proxy.size.width < 720
            let compactH = proxy.size.height < 610
            let hPad: CGFloat = compactW ? 18 : 28
            let topPad: CGFloat = compactH ? 28 : 36
            let bottomPad: CGFloat = compactH ? 14 : 22
            let contentW = max(500, proxy.size.width - hPad * 2)
            let focusWidth = min(382, max(254, floor((contentW - (compactW ? 12 : 18)) * 0.43)))

            VStack(alignment: .leading, spacing: compactH ? 12 : 16) {
                header
                HStack(alignment: .top, spacing: compactW ? 12 : 18) {
                    FocusCard(compact: compactH || focusWidth < 310)
                        .frame(width: focusWidth)
                    VStack(spacing: compactH ? 8 : 11) {
                        TasksCard()
                        if !store.settings.enabledMetrics.isEmpty {
                            DailyStateCard(compact: compactH)
                        }
                        statsRow
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(.top, topPad)
            .padding(.leading, hPad)
            .padding(.trailing, max(16, hPad - 2))
            .padding(.bottom, bottomPad)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("今天")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("\(Date().zhMonthDayWeekday) · 把今天，长成你想要的样子。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }

            Spacer()

            if store.todayFocusSeconds > 0 {
                HStack(spacing: 6) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                    Text(store.todayFocusSeconds < 60 ? "今日已开始生长" : "今日已生长 \(store.todayFocusSeconds / 60) 分钟")
                        .font(.app(12, .semibold))
                        .foregroundStyle(Palette.accentStrong)
                }
                .padding(.horizontal, 12)
                .frame(height: 30)
                .background(Capsule().fill(Palette.accentSoft.opacity(0.85)))
                .overlay(Capsule().stroke(Palette.accent.opacity(0.12), lineWidth: 1))
            }

            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    commands.companionSidebarOpen.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(commands.companionSidebarOpen ? "收起助手" : "陪伴助手")
                        .font(.app(11.5, .semibold))
                }
                .foregroundStyle(commands.companionSidebarOpen ? Color.white : Palette.accentStrong)
                .padding(.horizontal, 11)
                .frame(height: 30)
                .background(Capsule().fill(commands.companionSidebarOpen ? Palette.accent : Palette.accentSoft))
            }
            .buttonStyle(.plain)
            .help("展开或收起右侧 LifeOS 陪伴 AI 助手")
        }
    }

    private var statsRow: some View {
        HStack(spacing: 10) {
            StatTile(
                title: "今日专注",
                value: "\(store.todayFocusSeconds / 60)",
                unit: "分钟",
                icon: "clock.fill",
                tint: Palette.accentStrong,
                fill: Palette.accentSoft
            )
            StatTile(
                title: "今日树枝",
                value: "\(store.todayCompletedBranches)",
                unit: "枝",
                icon: "leaf.fill",
                tint: Palette.accentStrong,
                fill: Palette.accentSoft
            )
            StatTile(
                title: "连续生长",
                value: "\(store.streakDays)",
                unit: "天",
                icon: "flame.fill",
                tint: Palette.amber,
                fill: Palette.amberSoft
            )
        }
    }
}

// MARK: - Focus hero card

private struct FocusCard: View {
    @EnvironmentObject private var store: AppStore
    var compact: Bool = false

    @State private var showCustomMinutes = false
    @State private var minutesDraft = ""

    private let heroDark = Color(hex: 0x173A2A)

    var body: some View {
        let ringSize: CGFloat = compact ? 156 : 214
        let clockSize: CGFloat = compact ? 38 : 52

        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: compact ? 6 : 12)

            TimerRing(
                progress: store.elapsedFraction,
                size: ringSize,
                lineWidth: compact ? 10 : 12,
                trackColor: Palette.heroTrack
            ) {
                VStack(spacing: compact ? 2 : 3) {
                    Text(ringTopLabel)
                        .font(.app(compact ? 9.5 : 10.5, .semibold))
                        .tracking(1.6)
                        .foregroundStyle(Palette.heroMuted.opacity(0.75))
                    Text(formatClock(store.displaySeconds))
                        .font(.number(clockSize, .semibold))
                        .foregroundStyle(Palette.heroText)
                        .minimumScaleFactor(0.75)
                        .lineLimit(1)
                    Text(ringBottomLabel)
                        .font(.app(compact ? 10 : 11, .medium))
                        .foregroundStyle(Palette.heroMuted.opacity(0.72))
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)

            Spacer(minLength: compact ? 6 : 10)

            taskBlock

            GrowthBranchView(
                progress: store.elapsedFraction,
                height: compact ? 44 : 70,
                stemColor: Palette.heroLeaf,
                leafColor: Palette.heroLeaf,
                goldColor: Palette.heroGold,
                trackColor: Color.white.opacity(0.13)
            )
            .padding(.horizontal, 4)
            .padding(.top, 2)

            Spacer(minLength: compact ? 6 : 10)

            controls
            caption
                .padding(.top, compact ? 5 : 8)
        }
        .padding(.horizontal, compact ? 18 : 24)
        .padding(.top, compact ? 16 : 22)
        .padding(.bottom, compact ? 14 : 18)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Palette.heroGradient)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.white.opacity(0.09), lineWidth: 1)
        )
        .overlay(alignment: .topTrailing) {
            Circle()
                .fill(Color.white.opacity(0.05))
                .frame(width: 160, height: 160)
                .offset(x: 54, y: -66)
                .allowsHitTesting(false)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Color.black.opacity(0.18), radius: 22, x: 0, y: 12)
        .alert("自定义每枝时长", isPresented: $showCustomMinutes) {
            TextField("分钟（1–180）", text: $minutesDraft)
            Button("取消", role: .cancel) {}
            Button("确定") {
                if let task = store.selectedTask,
                   let value = Int(minutesDraft.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    store.setMinutesPerBranch(task.id, minutes: value)
                }
            }
        } message: {
            Text("只修改当前选中的任务；下一次开始专注时按这个时长倒计时。")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(statusDotColor)
                .frame(width: 6, height: 6)
                .shadow(color: statusDotColor.opacity(0.7), radius: 3)
            Text(headerTitle)
                .font(.app(12.5, .semibold))
                .foregroundStyle(Palette.heroText.opacity(0.92))
            Spacer()
            headerRight
        }
    }

    @ViewBuilder
    private var headerRight: some View {
        if store.timer.phase == .idle, let task = store.selectedTask {
            idleMinutesMenu(for: task)
        } else {
            Text(headerMeta)
                .font(.app(11, .medium))
                .foregroundStyle(Palette.heroMuted.opacity(0.72))
        }
    }

    private func idleMinutesMenu(for task: TaskItem) -> some View {
        let current = task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
        return Menu {
            ForEach(branchMinutePresets, id: \.self) { minutes in
                Button("\(minutes) 分钟 / 枝") {
                    store.setMinutesPerBranch(task.id, minutes: minutes)
                }
            }
            Divider()
            Button("自定义…") {
                minutesDraft = "\(current)"
                showCustomMinutes = true
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 9.5, weight: .semibold))
                Text("每枝 \(current) 分钟")
                    .font(.app(11, .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 7.5, weight: .bold))
            }
            .foregroundStyle(Palette.heroText.opacity(0.88))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Color.white.opacity(0.10)))
            .overlay(Capsule().stroke(Color.white.opacity(0.14), lineWidth: 1))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("为当前任务单独设置每枝时长")
    }

    private var headerTitle: String {
        switch store.timer.phase {
        case .idle, .focus: return "此刻专注"
        case .shortBreak, .longBreak: return "休息时间"
        }
    }

    private var headerMeta: String {
        switch store.timer.phase {
        case .idle:
            return "默认 \(store.settings.focusMinutes) 分钟 / 枝"
        case .focus:
            return "第 \(store.timer.cycleCount + 1) 枝"
        case .shortBreak, .longBreak:
            return "已完成 \(store.timer.cycleCount) 枝"
        }
    }

    private var statusDotColor: Color {
        if store.timer.isPaused { return Palette.heroGold }
        if store.timer.phase == .idle { return Palette.heroMuted.opacity(0.7) }
        if store.timer.phase.isBreak { return Palette.heroGold }
        return Palette.heroLeaf
    }

    // MARK: Ring labels

    private var ringTopLabel: String {
        switch store.timer.phase {
        case .idle: return "准备开始"
        case .focus: return store.timer.isPaused ? "已暂停" : "专注中"
        case .shortBreak: return store.timer.breakReady ? "休息一下" : "短休息"
        case .longBreak: return store.timer.breakReady ? "长休息" : "长休息"
        }
    }

    private var ringBottomLabel: String {
        switch store.timer.phase {
        case .idle: return "向下扎根"
        case .focus: return store.timer.isPaused ? "按继续回到节奏" : "向上生长中"
        case .shortBreak, .longBreak:
            if store.timer.breakReady { return "这一枝已经长好" }
            return store.timer.isPaused ? "休息已暂停" : "伸展一下"
        }
    }

    // MARK: Task

    private var taskBlock: some View {
        VStack(spacing: 5) {
            Text(taskCaption)
                .font(.app(10.5, .semibold))
                .tracking(1.2)
                .foregroundStyle(Palette.heroMuted.opacity(0.62))
            Text(taskTitle)
                .font(.app(17, .semibold))
                .foregroundStyle(Palette.heroText)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .frame(maxWidth: .infinity)
            if let meta = taskMeta {
                Text(meta)
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.heroMuted.opacity(0.70))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, minHeight: compact ? 42 : 58, alignment: .center)
    }

    private var taskCaption: String {
        switch store.timer.phase {
        case .idle:
            if store.selectedTask != nil { return "当前任务" }
            return store.todayTasks.isEmpty ? "开始规划" : "今日完成"
        case .focus: return store.timer.isPaused ? "暂停在" : "正在为这件事生长"
        case .shortBreak, .longBreak: return "刚刚为这件事生长"
        }
    }

    private var taskTitle: String {
        switch store.timer.phase {
        case .idle:
            if let task = store.selectedTask { return task.title }
            return store.todayTasks.isEmpty ? "先添加一个任务" : "今天的任务都完成了"
        case .focus:
            return store.timer.taskTitle ?? "专注"
        case .shortBreak, .longBreak:
            return store.timer.taskTitle ?? "休息"
        }
    }

    private var taskMeta: String? {
        switch store.timer.phase {
        case .idle:
            guard let task = store.selectedTask, !task.isCompleted else { return nil }
            let minutes = task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
            return "已完成 \(task.completedPomodoros) / \(task.estimatedPomodoros) 枝 · 每枝 \(minutes) 分钟"
        case .focus:
            guard let task = store.activeTask else { return nil }
            return "已完成 \(task.completedPomodoros) / \(task.estimatedPomodoros) 枝"
        case .shortBreak, .longBreak:
            return nil
        }
    }

    // MARK: Controls

    @ViewBuilder
    private var controls: some View {
        switch store.timer.phase {
        case .idle:
            Button {
                startSelectedTask()
            } label: {
                buttonLabel("开始专注", icon: "play.fill")
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.heroText,
                foreground: heroDark,
                height: 46,
                fontSize: 14.5
            ))
            .disabled(!canStart)
            .opacity(canStart ? 1 : 0.45)

        case .focus:
            HStack(spacing: 8) {
                Button {
                    store.togglePause()
                } label: {
                    buttonLabel(store.timer.endDate != nil ? "暂停" : "继续",
                                icon: store.timer.endDate != nil ? "pause.fill" : "play.fill")
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.heroText,
                    foreground: heroDark,
                    height: 46,
                    fontSize: 14.5
                ))

                heroIconButton("plus", help: "延长 5 分钟") {
                    store.extendFocus()
                }
                heroIconButton("stop.fill", help: "提前结束这一轮") {
                    store.finishFocusEarly()
                }
            }

        case .shortBreak, .longBreak:
            HStack(spacing: 8) {
                Button {
                    store.togglePause()
                } label: {
                    buttonLabel(primaryBreakLabel, icon: primaryBreakIcon)
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.heroText,
                    foreground: heroDark,
                    height: 46,
                    fontSize: 14.5
                ))

                Button {
                    store.skipBreak()
                } label: {
                    Text("跳过休息")
                }
                .buttonStyle(PillButtonStyle(
                    fill: Color.white.opacity(0.10),
                    foreground: Palette.heroText,
                    height: 46,
                    expand: false,
                    fontSize: 13,
                    stroke: Color.white.opacity(0.18)
                ))
            }
        }
    }

    @ViewBuilder
    private var caption: some View {
        Group {
            switch store.timer.phase {
            case .idle:
                if canStart {
                    Text("这一枝 \(store.selectedTaskMinutesPerBranch) 分钟，完成后就会长出一枝。")
                } else if store.todayTasks.isEmpty {
                    Text("在右侧添加一个任务，就可以开始生长。")
                } else {
                    Text("今天的任务都已长成，可以再加一个新任务。")
                }
            case .focus:
                Text("提前结束会记录已专注的时间，但不算完成一枝。")
            case .shortBreak, .longBreak:
                Text(store.timer.breakReady ? "休息是为了下一段更好的生长。" : "跳过休息会直接回到今日任务。")
            }
        }
        .font(.app(10.5, .regular))
        .foregroundStyle(Palette.heroMuted.opacity(0.62))
        .frame(maxWidth: .infinity, alignment: .center)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private var canStart: Bool {
        guard let task = store.selectedTask else { return false }
        return !task.isCompleted
    }

    private var primaryBreakLabel: String {
        if store.timer.breakReady { return "开始休息" }
        return store.timer.endDate != nil ? "暂停" : "继续"
    }

    private var primaryBreakIcon: String {
        if store.timer.breakReady { return "cup.and.saucer.fill" }
        return store.timer.endDate != nil ? "pause.fill" : "play.fill"
    }

    private func buttonLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
            Text(title)
        }
    }

    private func heroIconButton(_ system: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Palette.heroText)
                .frame(width: 46, height: 46)
                .background(Circle().fill(Color.white.opacity(0.10)))
                .overlay(Circle().stroke(Color.white.opacity(0.17), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func startSelectedTask() {
        guard let task = store.selectedTask, !task.isCompleted else { return }
        _ = store.startFocus(taskID: task.id)
    }
}

// MARK: - Tasks card

private struct TasksCard: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    @State private var newTitle = ""
    @State private var estimate = 1
    @State private var branchMinutes: Int?
    @State private var showCustomDuration = false
    @State private var customDurationDraft = ""
    @State private var hideOverdueBanner = false
    @FocusState private var addFieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            header
            SoftProgressBar(
                value: completionRatio,
                tint: Palette.accent,
                track: Palette.line.opacity(0.65),
                height: 5
            )
            addRow

            if !hideOverdueBanner && !store.overdueIncompleteTasks.isEmpty {
                overdueBanner
            }

            if store.todayTasks.isEmpty {
                EmptyHint(
                    icon: "leaf",
                    title: "今天想长出什么？",
                    detail: "在上面的输入框里写下一个任务，\n或在「日历」中查看过往与规划未来日程。"
                )
                .frame(maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 5) {
                        ForEach(store.todayTasks) { task in
                            TaskRow(task: task)
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.trailing, 2)
                }
                .scrollIndicators(.hidden)
                .frame(maxHeight: .infinity)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .cardSurface(radius: 24)
        .alert("自定义每枝时长", isPresented: $showCustomDuration) {
            TextField("分钟（1–180）", text: $customDurationDraft)
            Button("取消", role: .cancel) {}
            Button("确定") {
                if let value = Int(customDurationDraft.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    branchMinutes = min(180, max(1, value))
                }
            }
        } message: {
            Text("这次添加的任务会按这个分钟数倒计时；之后也能在任务里单独修改。")
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("今日任务")
                .font(.app(18, .bold))
                .foregroundStyle(Palette.ink)
            Text("\(completedCount) / \(store.todayTasks.count) 完成")
                .font(.app(11.5, .medium))
                .foregroundStyle(Palette.inkSecondary)
            Spacer()
            if !store.todayTasks.isEmpty && completedCount == store.todayTasks.count {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text("全部长成")
                        .font(.app(11.5, .semibold))
                }
                .foregroundStyle(Palette.accentStrong)
            }
            Button {
                commands.showCalendar(on: Date())
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "calendar")
                        .font(.system(size: 10, weight: .semibold))
                    Text("日历")
                        .font(.app(11, .semibold))
                }
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 8)
                .frame(height: 24)
                .background(Capsule().fill(Palette.cardSoft))
                .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("在日历时间线中查看与排期")
        }
    }

    private var overdueBanner: some View {
        let count = store.overdueIncompleteTasks.count
        return HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Palette.amber)
            Text("过去还有 \(count) 项未完成计划")
                .font(.app(11.5, .semibold))
                .foregroundStyle(Palette.ink)
                .lineLimit(1)
            Spacer(minLength: 4)
            Button("顺延到今天") {
                withAnimation(.easeInOut(duration: 0.16)) {
                    store.carryOverAllOverdueToToday()
                }
            }
            .buttonStyle(.plain)
            .font(.app(11, .bold))
            .foregroundStyle(Palette.accentStrong)
            .padding(.horizontal, 8)
            .frame(height: 23)
            .background(Capsule().fill(Palette.accentSoft))

            Button("日历查看") {
                commands.showCalendar(on: store.overdueIncompleteTasks.last?.plannedDate)
            }
            .buttonStyle(.plain)
            .font(.app(11, .semibold))
            .foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, 8)
            .frame(height: 23)
            .background(Capsule().fill(Palette.card))

            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    hideOverdueBanner = true
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Palette.inkTertiary)
                    .frame(width: 18, height: 18)
            }
            .buttonStyle(.plain)
            .help("收起提示")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Palette.amberSoft.opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Palette.amber.opacity(0.18), lineWidth: 1)
        )
    }

    private var completedCount: Int {
        store.todayTasks.filter { $0.isCompleted }.count
    }

    private var completionRatio: Double {
        guard !store.todayTasks.isEmpty else { return 0 }
        return Double(completedCount) / Double(store.todayTasks.count)
    }

    private var canAdd: Bool {
        !newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var addRow: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.accent.opacity(0.75))

                TextField("添加一个今天想完成的任务…", text: $newTitle)
                    .textFieldStyle(.plain)
                    .font(.app(13.5, .regular))
                    .foregroundStyle(Palette.ink)
                    .focused($addFieldFocused)
                    .onSubmit(addTask)
                    .lineLimit(1)

                estimateMenu
                durationMenu
            }
            .padding(.leading, 11)
            .padding(.trailing, 5)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Palette.cardSoft)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(addFieldFocused ? Palette.accent.opacity(0.45) : Palette.line, lineWidth: 1)
            )

            Button(action: addTask) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(canAdd ? Palette.accent : Palette.inkTertiary.opacity(0.40)))
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
            .help("添加任务")
        }
    }

    private var estimateMenu: some View {
        Menu {
            ForEach(1...8, id: \.self) { count in
                Button {
                    estimate = count
                } label: {
                    Text("\(count) 枝")
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text("\(estimate) 枝")
                    .font(.app(11.5, .semibold))
            }
            .foregroundStyle(Palette.accentStrong)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Capsule().fill(Palette.accentSoft))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("预计需要几枝（每枝 \(addMinutes) 分钟）")
    }

    private var addMinutes: Int {
        branchMinutes ?? store.settings.focusMinutes
    }

    private var durationMenu: some View {
        Menu {
            ForEach(branchMinutePresets, id: \.self) { minutes in
                Button("\(minutes) 分钟 / 枝") {
                    branchMinutes = minutes
                }
            }
            Divider()
            Button("自定义…") {
                customDurationDraft = "\(addMinutes)"
                showCustomDuration = true
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                    .font(.system(size: 9, weight: .semibold))
                Text("\(addMinutes) 分")
                    .font(.app(11.5, .semibold))
            }
            .foregroundStyle(Palette.accentStrong)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Capsule().fill(Palette.accentSoft))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("这一枝要专注多少分钟（可自定义 1–180）")
    }

    private func addTask() {
        guard canAdd else { return }
        _ = store.addTask(
            title: newTitle,
            estimatedPomodoros: estimate,
            minutesPerBranch: addMinutes
        )
        newTitle = ""
        estimate = 1
        addFieldFocused = true
    }
}

// MARK: - Task row

private struct TaskRow: View {
    let task: TaskItem
    @EnvironmentObject private var store: AppStore

    @State private var hovering = false
    @State private var showRename = false
    @State private var draftTitle = ""
    @State private var showDuration = false
    @State private var durationDraft = ""

    private var isActive: Bool {
        store.timer.phase == .focus && store.timer.taskID == task.id
    }

    private var isSelected: Bool {
        store.timer.phase == .idle && store.selectedTaskID == task.id && !task.isCompleted
    }

    var body: some View {
        HStack(spacing: 10) {
            completionButton

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(task.title)
                        .font(.app(13.5, .semibold))
                        .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.ink)
                        .strikethrough(task.isCompleted, color: Palette.inkTertiary)
                        .lineLimit(1)
                    if isActive {
                        Text(store.timer.isPaused ? "已暂停" : "专注中")
                            .font(.app(9.5, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Palette.accent.opacity(0.13)))
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 5) {
                    if task.priority != .medium {
                        Text(task.priority.label)
                            .font(.app(9.5, .bold))
                            .foregroundStyle(task.priority == .high ? Palette.amber : Palette.accentStrong)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(task.priority == .high ? Palette.amberSoft : Palette.accentSoft))
                    }
                    if let scheduled = task.scheduledTimeLabel {
                        Text(scheduled)
                            .font(.number(10, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Palette.accentSoft))
                    }
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 8, weight: .semibold))
                    Text("\(task.completedPomodoros) / \(task.estimatedPomodoros) 枝")
                        .font(.app(10.5, .medium))
                    Text("·")
                    Text("每枝 \(branchMinutes) 分")
                        .font(.app(10.5, .medium))
                    Text("·")
                    Text(statusDetail)
                        .font(.app(10.5, .regular))
                        .lineLimit(1)
                }
                .foregroundStyle(isActive ? Palette.accentStrong.opacity(0.90) : Palette.inkSecondary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if (store.timer.phase == .idle || store.timer.timerCanSwitchTask), !task.isCompleted {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        store.selectTask(task.id)
                    }
                }
            }

            if !task.isCompleted {
                playButton
            }
            overflowMenu
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(rowFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(rowStroke, lineWidth: 1)
        )
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .alert("重命名任务", isPresented: $showRename) {
            TextField("任务名称", text: $draftTitle)
            Button("取消", role: .cancel) {}
            Button("保存") {
                store.renameTask(task.id, to: draftTitle)
            }
        } message: {
            Text("给这件事换一个更清楚的名字。")
        }
    }

    private var rowFill: Color {
        if isActive || isSelected { return Palette.accentSoft.opacity(0.72) }
        if hovering { return Palette.cardSoft.opacity(0.92) }
        return Color.clear
    }

    private var rowStroke: Color {
        if isActive { return Palette.accent.opacity(0.32) }
        if isSelected { return Palette.accent.opacity(0.18) }
        if hovering { return Palette.line.opacity(0.8) }
        return Color.clear
    }

    private var branchMinutes: Int {
        task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
    }

    private var statusDetail: String {
        if task.isCompleted { return "已完成" }
        if isActive {
            if store.timer.isPaused { return "暂停中" }
            return "正在生长"
        }
        if task.completedPomodoros > 0 {
            return "还差 \(task.remainingPomodoros) 枝"
        }
        return "预计 \(task.estimatedPomodoros * branchMinutes) 分钟"
    }

    private var completionButton: some View {
        Button {
            store.toggleTaskCompletion(task.id)
        } label: {
            ZStack {
                Circle()
                    .stroke(task.isCompleted ? Palette.accent : Palette.lineStrong, lineWidth: 1.5)
                if task.isCompleted {
                    Circle().fill(Palette.accent)
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Color.white)
                }
            }
            .frame(width: 19, height: 19)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(task.isCompleted ? "恢复为未完成" : "标记为已完成")
    }

    private var playButton: some View {
        Button {
            if isActive {
                store.togglePause()
            } else if store.timer.phase == .idle || store.timer.timerCanSwitchTask {
                _ = store.startFocus(taskID: task.id)
            }
        } label: {
            Image(systemName: playIcon)
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(isActive ? Color.white : Palette.accentStrong)
                .frame(width: 27, height: 27)
                .background(
                    Circle().fill(isActive ? Palette.accent : Palette.accentSoft)
                )
        }
        .buttonStyle(.plain)
        .disabled(!canPlay)
        .opacity(canPlay ? 1 : 0.34)
        .help(playHelp)
    }

    private var canPlay: Bool {
        isActive || store.timer.phase == .idle || store.timer.timerCanSwitchTask
    }

    private var playIcon: String {
        if isActive {
            return store.timer.endDate != nil ? "pause.fill" : "play.fill"
        }
        return "play.fill"
    }

    private var playHelp: String {
        if isActive { return store.timer.endDate != nil ? "暂停专注" : "继续专注" }
        return "开始专注"
    }

    private var overflowMenu: some View {
        Menu {
            if store.timer.phase == .idle && !task.isCompleted {
                Button("开始专注") {
                    _ = store.startFocus(taskID: task.id)
                }
            }
            Button(task.isCompleted ? "恢复为未完成" : "标记为已完成") {
                store.toggleTaskCompletion(task.id)
            }
            Button("重命名…") {
                draftTitle = task.title
                showRename = true
            }
            Button("设置每枝时长…") {
                durationDraft = "\(branchMinutes)"
                showDuration = true
            }
            Menu("优先级（当前：\(task.priority.label)）") {
                ForEach([TaskPriority.high, .medium, .low]) { p in
                    Button(p.label) {
                        store.setTaskPriority(task.id, priority: p)
                    }
                }
            }
            Divider()
            Button("删除任务", role: .destructive) {
                store.deleteTask(task.id)
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.inkTertiary)
                .frame(width: 22, height: 27)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .alert("设置每枝时长", isPresented: $showDuration) {
            TextField("分钟（1–180）", text: $durationDraft)
            Button("取消", role: .cancel) {}
            Button("确定") {
                if let value = Int(durationDraft.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    store.setMinutesPerBranch(task.id, minutes: value)
                }
            }
        } message: {
            Text("下一次开始专注时生效；正在进行的这一轮不会改变。")
        }
    }
}

// MARK: - Daily State Check-in Card (1-5 Self-Rating, LifeOS DailyState)

private struct DailyStateCard: View {
    @EnvironmentObject private var store: AppStore
    var compact: Bool = false

    var body: some View {
        let entry = store.dailyMetric(on: store.now)
        let metrics = store.settings.enabledMetrics

        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("今日状态")
                    .font(.app(13.5, .bold))
                    .foregroundStyle(Palette.ink)
                Text(entry.hasAnyScore ? "已自动保存 · 用于洞察趋势" : "点选 1–5 分记录此刻状态")
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(metrics) { kind in
                        let current = entry.score(for: kind)
                        HStack(spacing: 6) {
                            Image(systemName: kind.icon)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(Palette.accentStrong)
                            Text(kind.label)
                                .font(.app(11, .semibold))
                                .foregroundStyle(Palette.ink)

                            HStack(spacing: 3) {
                                ForEach(1...5, id: \.self) { val in
                                    let active = (current == val)
                                    Button {
                                        store.setDailyMetricScore(kind, score: val)
                                    } label: {
                                        Text("\(val)")
                                            .font(.number(10.5, active ? .bold : .medium))
                                            .foregroundStyle(active ? Color.white : Palette.inkSecondary)
                                            .frame(width: 19, height: 19)
                                            .background(
                                                Circle().fill(active ? Palette.accent : Palette.card)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .help("\(kind.label) \(val) 分：\(DailyMetricKind.scoreDescription(val))")
                                }
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Palette.cardSoft.opacity(0.8))
                        )
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, compact ? 9 : 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 20)
    }
}
