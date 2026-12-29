import SwiftUI
import ShuzhiCore

struct MenuBarView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    @State private var showTimerSettings = false
    @State private var showQuickNote = false
    @State private var quickNoteKind: NoteKind = .idea
    @State private var quickNoteMood: NoteMood?
    @State private var quickNoteTitle = ""
    @State private var quickNoteBody = ""
    @State private var showQuickAdd = false
    @State private var newTaskTitle = ""
    @State private var newTaskEstimate = 1
    @State private var newTaskMinutes: Int?

    private let heroDark = Color(hex: 0x173A2A)

    var body: some View {
        Group {
            if showTimerSettings {
                timerSettingsContent
            } else if showQuickNote {
                quickNoteContent
            } else {
                mainContent
            }
        }
        .padding(16)
        .frame(width: 372, height: 620, alignment: .top)
        .background(Palette.paper)
        .animation(.easeInOut(duration: 0.16), value: showTimerSettings)
        .animation(.easeInOut(duration: 0.16), value: showQuickNote)
    }

    private var mainContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if store.storageError != nil {
                databaseWarning
            }
            timerCard
            taskSection
            footer
        }
    }

    private var databaseWarning: some View {
        HStack(spacing: 7) {
            if store.isReconnectingStorage {
                ProgressView()
                    .controlSize(.small)
            } else {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(store.isReconnectingStorage ? "正在启动 PostgreSQL 并连接…" : "PostgreSQL 未连接")
                .font(.app(10.5, .semibold))
                .lineLimit(1)
            Spacer(minLength: 4)
            if !store.isReconnectingStorage {
                Button("启动重连") {
                    store.reconnectStorage()
                }
                .buttonStyle(.plain)
                .font(.app(10.5, .bold))
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Palette.card))
            }
        }
        .foregroundStyle(store.isReconnectingStorage ? Palette.ink : Palette.danger)
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(store.isReconnectingStorage ? Palette.amberSoft : Palette.dangerSoft)
        )
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            BrandMarkView(size: 31)
            VStack(alignment: .leading, spacing: 0) {
                Text("树枝")
                    .font(.app(16, .bold))
                    .foregroundStyle(Palette.ink)
                Text(Date().zhMonthDayWeekday)
                    .font(.app(10.5, .medium))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            CircleIconButton(systemName: "square.and.pencil", size: 30, help: "速记想法、日记与心情") {
                withAnimation(.easeInOut(duration: 0.16)) {
                    quickNoteTitle = ""
                    quickNoteBody = ""
                    quickNoteMood = nil
                    quickNoteKind = .idea
                    showQuickNote = true
                }
            }
            CircleIconButton(systemName: "macwindow", size: 30, help: "打开主窗口") {
                commands.showMain(.today)
            }
            Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                    showTimerSettings = true
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("计时设置")
                        .font(.app(11.5, .semibold))
                }
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Capsule().fill(Palette.cardSoft))
                .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("设置专注与休息的计时")
        }
        .frame(height: 34)
    }

    // MARK: Timer card

    private var timerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(phaseBadgeText)
                    .font(.app(10.5, .semibold))
                    .tracking(0.4)
                    .foregroundStyle(Palette.heroText.opacity(0.92))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.11)))
                Spacer()
                headerRight
            }

            Text(formatClock(store.displaySeconds))
                .font(.number(43, .semibold))
                .foregroundStyle(store.timer.phase == .idle ? Palette.heroText.opacity(0.82) : Palette.heroText)
                .monospacedDigit()
                .lineLimit(1)

            Text(cardTitle)
                .font(.app(13, .medium))
                .foregroundStyle(Palette.heroMuted.opacity(0.86))
                .lineLimit(1)

            SoftProgressBar(
                value: store.elapsedFraction,
                tint: Palette.heroText.opacity(0.92),
                track: Color.white.opacity(0.14),
                height: 4
            )
            .padding(.top, 1)
            .padding(.bottom, 2)

            controls
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Palette.heroGradient)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Color.black.opacity(0.16), radius: 14, x: 0, y: 7)
    }

    private var phaseBadgeText: String {
        switch store.timer.phase {
        case .idle: return "准备开始"
        case .focus: return store.timer.isPaused ? "已暂停" : "专注中"
        case .shortBreak: return store.timer.breakReady ? "该休息了" : "短休息"
        case .longBreak: return "长休息"
        }
    }

    @ViewBuilder
    private var headerRight: some View {
        if store.timer.phase == .idle, let task = store.selectedTask {
            let current = task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
            Menu {
                ForEach(branchMinutePresets, id: \.self) { minutes in
                    Button("\(minutes) 分钟 / 枝") {
                        store.setMinutesPerBranch(task.id, minutes: minutes)
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text("每枝 \(current) 分钟")
                    Image(systemName: "chevron.down")
                        .font(.system(size: 7, weight: .bold))
                }
                .font(.app(10.5, .medium))
                .foregroundStyle(Palette.heroMuted.opacity(0.80))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("选择这个任务每枝的时长")
        } else {
            Text(headerMeta)
                .font(.app(10.5, .medium))
                .foregroundStyle(Palette.heroMuted.opacity(0.70))
        }
    }

    private var headerMeta: String {
        switch store.timer.phase {
        case .idle: return "默认 \(store.settings.focusMinutes) 分钟 / 枝"
        case .focus: return "第 \(store.timer.cycleCount + 1) 枝"
        case .shortBreak, .longBreak: return "已完成 \(store.timer.cycleCount) 枝"
        }
    }

    private var cardTitle: String {
        switch store.timer.phase {
        case .idle:
            if let task = store.selectedTask, !task.isCompleted {
                return task.title
            }
            return store.todayTasks.isEmpty ? "先在下方添加一个任务" : "今天的任务都完成了"
        case .focus, .shortBreak, .longBreak:
            return store.timer.taskTitle ?? "专注"
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch store.timer.phase {
        case .idle:
            if let task = store.selectedTask, !task.isCompleted {
                Button {
                    _ = store.startFocus(taskID: task.id)
                } label: {
                    popoverLabel("开始专注", icon: "play.fill")
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.heroText,
                    foreground: heroDark,
                    height: 38,
                    fontSize: 13.5
                ))
            } else {
                Button {
                    commands.showMain(.today)
                } label: {
                    popoverLabel("去规划今日任务", icon: "plus")
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.heroText,
                    foreground: heroDark,
                    height: 38,
                    fontSize: 13.5
                ))
            }

        case .focus:
            HStack(spacing: 7) {
                Button {
                    store.togglePause()
                } label: {
                    popoverLabel(
                        store.timer.endDate != nil ? "暂停" : "继续",
                        icon: store.timer.endDate != nil ? "pause.fill" : "play.fill"
                    )
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.heroText,
                    foreground: heroDark,
                    height: 38,
                    fontSize: 13.5
                ))
                popoverIconButton("plus", help: "延长 5 分钟") {
                    store.extendFocus()
                }
                popoverIconButton("stop.fill", help: "提前结束这一轮") {
                    store.finishFocusEarly()
                }
            }

        case .shortBreak, .longBreak:
            HStack(spacing: 7) {
                Button {
                    store.togglePause()
                } label: {
                    popoverLabel(breakPrimaryTitle, icon: breakPrimaryIcon)
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.heroText,
                    foreground: heroDark,
                    height: 38,
                    fontSize: 13.5
                ))
                Button {
                    store.skipBreak()
                } label: {
                    Text("跳过")
                }
                .buttonStyle(PillButtonStyle(
                    fill: Color.white.opacity(0.10),
                    foreground: Palette.heroText,
                    height: 38,
                    expand: false,
                    fontSize: 12.5,
                    stroke: Color.white.opacity(0.18)
                ))
            }
        }
    }

    private var breakPrimaryTitle: String {
        if store.timer.breakReady { return "开始休息" }
        return store.timer.endDate != nil ? "暂停" : "继续"
    }

    private var breakPrimaryIcon: String {
        if store.timer.breakReady { return "cup.and.saucer.fill" }
        return store.timer.endDate != nil ? "pause.fill" : "play.fill"
    }

    private func popoverLabel(_ title: String, icon: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .bold))
            Text(title)
        }
    }

    private func popoverIconButton(_ system: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Palette.heroText)
                .frame(width: 38, height: 38)
                .background(Circle().fill(Color.white.opacity(0.10)))
                .overlay(Circle().stroke(Color.white.opacity(0.17), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    // MARK: Tasks preview

    private var taskSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Text("今日任务")
                    .font(.app(14.5, .bold))
                    .foregroundStyle(Palette.ink)
                Text("\(completedCount) / \(store.todayTasks.count)")
                    .font(.app(11, .medium))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        toggleQuickAdd()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: showQuickAdd ? "xmark" : "plus")
                            .font(.system(size: 8.5, weight: .bold))
                        Text(showQuickAdd ? "收起" : "新建计划")
                            .font(.app(11, .semibold))
                    }
                    .foregroundStyle(Palette.accentStrong)
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Capsule().fill(Palette.accentSoft.opacity(0.9)))
                }
                .buttonStyle(.plain)
                .help("在菜单栏面板里直接创建计划任务")
            }

            if showQuickAdd {
                quickAddForm
            }

            if store.todayTasks.isEmpty {
                if !showQuickAdd {
                    VStack(spacing: 8) {
                        Image(systemName: "leaf")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(Palette.accent.opacity(0.65))
                        Text("今天还没有任务")
                            .font(.app(12.5, .semibold))
                            .foregroundStyle(Palette.ink)
                        Text("点上方「新建计划」或这里，写下今天想完成的事。")
                            .font(.app(10.5, .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Palette.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Palette.line.opacity(0.8), lineWidth: 1)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            openQuickAdd()
                        }
                    }
                }
            } else {
                ScrollView(.vertical) {
                    LazyVStack(spacing: 4) {
                        ForEach(store.todayTasks) { task in
                            MiniTaskRow(task: task)
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.trailing, 6)
                }
                .scrollIndicators(.visible)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // MARK: Quick add a plan directly from the popover

    private var quickAddForm: some View {
        VStack(alignment: .leading, spacing: 7) {
            TextField("计划名称，比如：复习第三章…", text: $newTaskTitle)
                .textFieldStyle(.plain)
                .font(.app(13, .regular))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Palette.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Palette.line, lineWidth: 1)
                )
                .onSubmit(addQuickTask)

            HStack(spacing: 6) {
                quickEstimateMenu
                quickMinutesMenu
                Spacer(minLength: 4)
                Button("取消") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        closeQuickAdd()
                    }
                }
                .buttonStyle(.plain)
                .font(.app(11.5, .semibold))
                .foregroundStyle(Palette.inkSecondary)

                Button("创建") {
                    addQuickTask()
                }
                .buttonStyle(PillButtonStyle(
                    fill: canQuickAdd ? Palette.accent : Palette.inkTertiary.opacity(0.4),
                    foreground: Color.white,
                    height: 28,
                    expand: false,
                    fontSize: 12
                ))
                .disabled(!canQuickAdd)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Palette.cardSoft.opacity(0.9))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Palette.line.opacity(0.85), lineWidth: 1)
        )
    }

    private var quickEstimateMenu: some View {
        Menu {
            ForEach(1...8, id: \.self) { count in
                Button("\(count) 枝") {
                    newTaskEstimate = count
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 8.5, weight: .semibold))
                Text("\(newTaskEstimate) 枝")
                    .font(.app(11, .semibold))
            }
            .foregroundStyle(Palette.accentStrong)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Capsule().fill(Palette.accentSoft))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("预计需要几枝")
    }

    private var quickMinutes: Int {
        newTaskMinutes ?? store.settings.focusMinutes
    }

    private var quickMinutesMenu: some View {
        Menu {
            if newTaskMinutes != nil {
                Button("跟随默认（\(store.settings.focusMinutes) 分钟）") {
                    newTaskMinutes = nil
                }
                Divider()
            }
            ForEach(branchMinutePresets, id: \.self) { minutes in
                Button("\(minutes) 分钟 / 枝") {
                    newTaskMinutes = minutes
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "clock")
                    .font(.system(size: 8.5, weight: .semibold))
                Text("\(quickMinutes) 分 / 枝")
                    .font(.app(11, .semibold))
            }
            .foregroundStyle(Palette.accentStrong)
            .padding(.horizontal, 7)
            .frame(height: 24)
            .background(Capsule().fill(Palette.accentSoft))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("这一枝要专注多少分钟")
    }

    private var canQuickAdd: Bool {
        !newTaskTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func openQuickAdd() {
        newTaskTitle = ""
        newTaskEstimate = 1
        newTaskMinutes = nil
        showQuickAdd = true
    }

    private func toggleQuickAdd() {
        if showQuickAdd {
            closeQuickAdd()
        } else {
            openQuickAdd()
        }
    }

    private func closeQuickAdd() {
        showQuickAdd = false
        newTaskTitle = ""
        newTaskEstimate = 1
        newTaskMinutes = nil
    }

    private func addQuickTask() {
        guard canQuickAdd else { return }
        _ = store.addTask(
            title: newTaskTitle,
            estimatedPomodoros: newTaskEstimate,
            minutesPerBranch: quickMinutes
        )
        closeQuickAdd()
    }

    private var completedCount: Int {
        store.todayTasks.filter { $0.isCompleted }.count
    }

    // MARK: Timer settings inside the popover

    private var timerSettingsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                CircleIconButton(systemName: "chevron.left", size: 30, help: "返回") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showTimerSettings = false
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("计时设置")
                        .font(.app(16, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("默认时长与休息节奏，立即生效")
                        .font(.app(10.5, .medium))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                CircleIconButton(systemName: "macwindow", size: 30, help: "打开主窗口") {
                    commands.showMain(.today)
                }
            }
            .frame(height: 34)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 0) {
                        menuSettingRow("默认每枝时长", "新建任务时使用的默认值") {
                            IntStepper(value: settingBinding(\.focusMinutes), range: 5...120, suffix: "分钟")
                        }
                        menuDivider
                        menuSettingRow("短休息", "普通一轮专注后的休息") {
                            IntStepper(value: settingBinding(\.shortBreakMinutes), range: 1...30, suffix: "分钟")
                        }
                        menuDivider
                        menuSettingRow("长休息", "完成一轮循环后的休息") {
                            IntStepper(value: settingBinding(\.longBreakMinutes), range: 5...60, suffix: "分钟")
                        }
                        menuDivider
                        menuSettingRow("长休息间隔", "每完成几枝进入长休息") {
                            IntStepper(value: settingBinding(\.longBreakEvery), range: 2...8, suffix: "枝")
                        }
                        menuDivider
                        menuToggleRow(
                            "自动开始休息",
                            "专注结束就直接开始休息倒计时",
                            binding: settingBinding(\.autoStartBreak)
                        )
                        menuDivider
                        menuToggleRow(
                            "完成提示音",
                            "完成树枝任务或休息结束时播放提示音",
                            binding: settingBinding(\.soundEnabled)
                        )
                        menuDivider
                        menuToggleRow(
                            "系统通知",
                            "完成树枝任务或休息结束时发送系统通知",
                            binding: settingBinding(\.notificationEnabled)
                        )
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Palette.card)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Palette.line.opacity(0.85), lineWidth: 1)
                    )

                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Palette.accent)
                            .padding(.top, 1)
                        Text("每个计划任务在创建时还可以单独选择每枝分钟数。这里设置的是默认值与休息节奏。")
                            .font(.app(10.5, .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                }
            }
            .scrollIndicators(.hidden)

            Button("完成") {
                withAnimation(.easeInOut(duration: 0.16)) {
                    showTimerSettings = false
                }
            }
            .buttonStyle(PillButtonStyle(
                fill: Palette.accent,
                foreground: Color.white,
                height: 40,
                fontSize: 13.5
            ))
        }
    }

    private func menuSettingRow<Trailing: View>(
        _ title: String,
        _ detail: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(13, .semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(.vertical, 10)
    }

    private func menuToggleRow(_ title: String, _ detail: String, binding: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(13, .semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: binding)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Palette.accent)
                .controlSize(.small)
        }
        .padding(.vertical, 8)
    }

    private var menuDivider: some View {
        Rectangle()
            .fill(Palette.line.opacity(0.7))
            .frame(height: 1)
    }

    private func settingBinding<Value>(_ keyPath: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { store.settings[keyPath: keyPath] },
            set: { newValue in
                var updated = store.settings
                updated[keyPath: keyPath] = newValue
                store.updateSettings(updated)
            }
        )
    }

    // MARK: Quick Note & Mood capture inside popover

    private var canSaveQuickNote: Bool {
        !quickNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !quickNoteBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || quickNoteMood != nil
    }

    private var quickNoteContent: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 10) {
                CircleIconButton(systemName: "chevron.left", size: 30, help: "返回") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showQuickNote = false
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text("随手速记")
                        .font(.app(16, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("专注时不打断思路，快速记下想法或心情")
                        .font(.app(10.5, .medium))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                CircleIconButton(systemName: "note.text", size: 30, help: "打开备忘录") {
                    showQuickNote = false
                    commands.showNotes()
                }
            }
            .frame(height: 34)

            HStack(spacing: 5) {
                ForEach(NoteKind.allCases) { kind in
                    let active = (quickNoteKind == kind)
                    Button {
                        quickNoteKind = kind
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: kind.icon)
                                .font(.system(size: 9, weight: .semibold))
                            Text(kind.shortTitle)
                                .font(.app(11, active ? .bold : .semibold))
                        }
                        .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 28)
                        .background(
                            Capsule().fill(active ? Palette.accentSoft : Palette.card)
                        )
                        .overlay(
                            Capsule().stroke(active ? Palette.accent.opacity(0.25) : Palette.line, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(NoteMood.allCases) { mood in
                        let active = (quickNoteMood == mood)
                        Button {
                            quickNoteMood = active ? nil : mood
                        } label: {
                            Text(mood.badgeText)
                                .font(.app(10.5, active ? .bold : .medium))
                                .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                                .padding(.horizontal, 8)
                                .frame(height: 25)
                                .background(Capsule().fill(active ? Palette.accentSoft : Palette.card))
                                .overlay(
                                    Capsule().stroke(active ? Palette.accent.opacity(0.3) : Palette.line, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                TextField("标题（可选）…", text: $quickNoteTitle)
                    .textFieldStyle(.plain)
                    .font(.app(14.5, .bold))
                    .foregroundStyle(Palette.ink)

                Divider().overlay(Palette.line.opacity(0.7))

                ZStack(alignment: .topLeading) {
                    if quickNoteBody.isEmpty {
                        Text("写下此刻闪现的念头、日记片段或情绪…\n支持输入 #标签 自动归类。")
                            .font(.app(12.5, .regular))
                            .foregroundStyle(Palette.inkTertiary)
                            .lineSpacing(4)
                            .padding(.top, 5)
                            .padding(.leading, 4)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $quickNoteBody)
                        .font(.app(13, .regular))
                        .foregroundStyle(Palette.ink)
                        .lineSpacing(4)
                        .scrollContentBackground(.hidden)
                }
                .frame(maxHeight: .infinity)
            }
            .padding(13)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Palette.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Palette.line.opacity(0.85), lineWidth: 1)
            )

            HStack(spacing: 8) {
                Button("在备忘录中继续写") {
                    let saved = saveQuickNoteEntry()
                    showQuickNote = false
                    commands.showNotes(selecting: saved?.id)
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.cardSoft,
                    foreground: Palette.inkSecondary,
                    height: 38,
                    fontSize: 12.5,
                    stroke: Palette.line
                ))

                Button("保存速记") {
                    _ = saveQuickNoteEntry()
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showQuickNote = false
                    }
                }
                .buttonStyle(PillButtonStyle(
                    fill: canSaveQuickNote ? Palette.accent : Palette.inkTertiary.opacity(0.4),
                    foreground: Color.white,
                    height: 38,
                    fontSize: 13
                ))
                .disabled(!canSaveQuickNote)
            }
        }
    }

    @discardableResult
    private func saveQuickNoteEntry() -> NoteItem? {
        guard canSaveQuickNote else { return nil }
        let fallbackTitle = (quickNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && quickNoteBody.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && quickNoteMood != nil)
            ? "心情记录 · \(quickNoteMood!.badgeText)"
            : quickNoteTitle
        return store.createNote(
            title: fallbackTitle,
            body: quickNoteBody,
            kind: quickNoteKind,
            mood: quickNoteMood,
            entryDate: store.now
        )
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 7) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Palette.accent)
            Text("今日专注 \(store.todayFocusSeconds / 60) 分钟 · 今日 \(store.todayCompletedBranches) 枝 · 连续 \(store.streakDays) 天")
                .font(.app(10.5, .medium))
                .foregroundStyle(Palette.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 4)
            Menu {
                Button("打开主窗口") {
                    commands.showMain(.today)
                }
                Button("打开日历") {
                    commands.showCalendar(on: Date())
                }
                Button("打开备忘录") {
                    commands.showNotes()
                }
                Button("计时设置") {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showTimerSettings = true
                    }
                }
                Divider()
                Button("退出树枝") {
                    commands.quit()
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("更多")
        }
        .frame(height: 26)
    }
}

// MARK: - Compact task row for the popover

private struct MiniTaskRow: View {
    let task: TaskItem
    @EnvironmentObject private var store: AppStore

    @State private var hovering = false

    private var isActive: Bool {
        store.timer.phase == .focus && store.timer.taskID == task.id
    }

    private var isSelected: Bool {
        store.timer.phase == .idle && store.selectedTaskID == task.id && !task.isCompleted
    }

    private var branchMinutes: Int {
        task.effectiveBranchMinutes(defaultValue: store.settings.focusMinutes)
    }

    private var miniStatusText: String {
        if isActive {
            return "\(store.timer.endDate != nil ? "正在生长" : "已暂停") · 每枝 \(branchMinutes) 分"
        }
        return "\(task.completedPomodoros) / \(task.estimatedPomodoros) 枝 · 每枝 \(branchMinutes) 分"
    }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                store.toggleTaskCompletion(task.id)
            } label: {
                ZStack {
                    Circle()
                        .stroke(task.isCompleted ? Palette.accent : Palette.lineStrong, lineWidth: 1.3)
                    if task.isCompleted {
                        Circle().fill(Palette.accent)
                        Image(systemName: "checkmark")
                            .font(.system(size: 7, weight: .bold))
                            .foregroundStyle(Color.white)
                    }
                }
                .frame(width: 16, height: 16)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.app(12.5, .semibold))
                    .foregroundStyle(task.isCompleted ? Palette.inkTertiary : Palette.ink)
                    .strikethrough(task.isCompleted, color: Palette.inkTertiary)
                    .lineLimit(1)
                Text(miniStatusText)
                    .font(.app(9.5, .medium))
                    .foregroundStyle(isActive ? Palette.accentStrong : Palette.inkSecondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if store.timer.phase == .idle, !task.isCompleted {
                    store.selectTask(task.id)
                }
            }

            Spacer(minLength: 4)

            if !task.isCompleted {
                Button {
                    if isActive {
                        store.togglePause()
                    } else {
                        _ = store.startFocus(taskID: task.id)
                    }
                } label: {
                    Image(systemName: isActive && store.timer.endDate != nil ? "pause.fill" : "play.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(isActive ? Color.white : Palette.accentStrong)
                        .frame(width: 25, height: 25)
                        .background(Circle().fill(isActive ? Palette.accent : Palette.accentSoft))
                }
                .buttonStyle(.plain)
                .disabled(!isActive && store.timer.phase != .idle)
                .opacity((isActive || store.timer.phase == .idle) ? 1 : 0.35)
                .help(isActive ? (store.timer.endDate != nil ? "暂停专注" : "继续专注") : "开始专注")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isActive || isSelected ? Palette.accentSoft.opacity(0.72) : (hovering ? Palette.cardSoft : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(isActive ? Palette.accent.opacity(0.30) : Color.clear, lineWidth: 1)
        )
        .onHover { hovering = $0 }
    }
}
