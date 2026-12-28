import SwiftUI
import ShuzhiCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands
    @ObservedObject private var notifications = NotificationService.shared
    @State private var showClearConfirm = false

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                header
                timerSection
                menuBarSection
                windowSection
                dataSection
            }
            .padding(.top, 36)
            .padding(.leading, 30)
            .padding(.trailing, 28)
            .padding(.bottom, 30)
            .frame(maxWidth: 820, alignment: .topLeading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
        .alert("清空所有任务与专注记录？", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) {
                store.clearAllData()
            }
        } message: {
            Text("任务、历史记录和当前计时都会被清空，设置会保留。此操作无法撤销。")
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("设置")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("把节奏调成适合你的样子。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            HStack(spacing: 6) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9.5, weight: .semibold))
                Text("本地运行 · 无账号 · 无联网")
                    .font(.app(11.5, .semibold))
            }
            .foregroundStyle(Palette.accentStrong)
            .padding(.horizontal, 12)
            .frame(height: 31)
            .background(Capsule().fill(Palette.accentSoft.opacity(0.85)))
            .overlay(Capsule().stroke(Palette.accent.opacity(0.12), lineWidth: 1))
        }
    }

    // MARK: Sections

    private var timerSection: some View {
        settingsCard(title: "计时", subtitle: "每一枝的长度，以及休息的节奏。", icon: "timer") {
            settingRow("默认每枝时长", "新建任务时使用；每个任务都可以在「今日」里单独设置自己的每枝分钟数。") {
                IntStepper(value: settingBinding(\.focusMinutes), range: 5...120, suffix: "分钟")
            }
            rowDivider
            settingRow("短休息", "普通一轮专注之后的休息时间。") {
                IntStepper(value: settingBinding(\.shortBreakMinutes), range: 1...30, suffix: "分钟")
            }
            rowDivider
            settingRow("长休息", "完成一轮循环之后，给自己更长的休息。") {
                IntStepper(value: settingBinding(\.longBreakMinutes), range: 5...60, suffix: "分钟")
            }
            rowDivider
            settingRow("长休息间隔", "每完成几枝，进入一次长休息。") {
                IntStepper(value: settingBinding(\.longBreakEvery), range: 2...8, suffix: "枝")
            }
            rowDivider
            settingRow("自动开始休息", "专注结束后，直接开始休息倒计时。") {
                switchToggle(settingBinding(\.autoStartBreak))
            }
            rowDivider
            settingRow("完成时播放提示音", "完成一枝专注、勾选完成树枝任务，以及休息结束时播放提示音。") {
                switchToggle(settingBinding(\.soundEnabled))
            }
            rowDivider
            settingRow("完成时发送系统通知", "完成树枝任务（专注结束或标记完成）以及休息结束后弹出系统通知。") {
                switchToggle(settingBinding(\.notificationEnabled))
            }
            rowDivider
            settingRow("测试提示音与通知", "立即试听完成提示音并发送一条测试通知。") {
                Button("测试提醒") {
                    if store.settings.soundEnabled {
                        SoundService.shared.play(.branchCompleted)
                    }
                    if store.settings.notificationEnabled {
                        notifications.deliver(.test)
                    }
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.accentSoft,
                    foreground: Palette.accentStrong,
                    height: 32,
                    expand: false,
                    fontSize: 12,
                    stroke: Palette.accent.opacity(0.16)
                ))
                .disabled(!store.settings.soundEnabled && !store.settings.notificationEnabled)
                .opacity((store.settings.soundEnabled || store.settings.notificationEnabled) ? 1 : 0.45)
            }

            if store.settings.notificationEnabled && notifications.isSystemBannerBlocked {
                HStack(alignment: .center, spacing: 10) {
                    Image(systemName: "bell.slash.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.amber)
                    Text("系统「通知」中尚未开启树枝横幅提醒（当前会自动使用右上角内置卡片提醒）。可在系统设置中开启原生通知。")
                        .font(.app(11, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Button("系统通知设置") {
                        notifications.openSystemNotificationSettings()
                    }
                    .buttonStyle(PillButtonStyle(
                        fill: Palette.card,
                        foreground: Palette.ink,
                        height: 28,
                        expand: false,
                        fontSize: 11.5,
                        stroke: Palette.line
                    ))
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.amberSoft.opacity(0.65))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Palette.amber.opacity(0.16), lineWidth: 1)
                )
                .padding(.top, 4)
            }
        }
    }

    private var menuBarSection: some View {
        settingsCard(
            title: "顶部菜单栏",
            subtitle: "顶部始终有树枝入口；关闭窗口后也会继续显示倒计时。",
            icon: "menubar.rectangle"
        ) {
            settingRow("显示倒计时", "专注或休息进行时，在图标旁显示剩余时间。") {
                switchToggle(settingBinding(\.showTimerInMenuBar))
            }
            rowDivider
            settingRow("显示任务名称", "在倒计时旁显示当前任务，名字过长会自动截断。") {
                switchToggle(settingBinding(\.showTaskInMenuBar))
            }
            rowDivider
            settingRow("空闲时显示今日专注", "没有计时的时候，在图标旁显示今日已专注的分钟数。") {
                switchToggle(settingBinding(\.showTodayInMenuBar))
            }
            rowDivider
            settingRow("菜单栏满时的备用入口", "当 macOS 收起菜单栏图标时，在顶部菜单栏的空白处显示一个同样的小枝入口；不会出现在桌面上。") {
                switchToggle(settingBinding(\.showTopTabWhenMenuBarFull))
            }

            if commands.statusItemHidden {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.amber)
                        .padding(.top, 1)
                    Text("检测到系统菜单栏收起了树枝图标。已在顶部菜单栏内显示备用入口，不会占用桌面；退出几个菜单栏应用后，系统图标会自动回来。")
                        .font(.app(11, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(11)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Palette.amberSoft.opacity(0.65))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Palette.amber.opacity(0.16), lineWidth: 1)
                )
                .padding(.top, 4)
            }

            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "cursorarrow.click.2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .padding(.top, 1)
                Text("左键点击顶部图标打开专注面板；右键可以快速开始、暂停或退出。")
                    .font(.app(11, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 4)
        }
    }

    private var windowSection: some View {
        settingsCard(
            title: "窗口",
            subtitle: "决定树枝在 Dock 和菜单栏里的表现。",
            icon: "macwindow"
        ) {
            settingRow("在 Dock 中显示图标", "关闭后，树枝只住在顶部菜单栏；仍然可以从菜单栏打开主窗口。") {
                switchToggle(settingBinding(\.showDockIcon))
            }
        }
    }

    private var dataSection: some View {
        settingsCard(
            title: "数据存储",
            subtitle: "本机 PostgreSQL（Docker），没有云端、没有账户。",
            icon: "externaldrive.fill"
        ) {
            VStack(alignment: .leading, spacing: 7) {
                Text("当前数据库")
                    .font(.app(13, .semibold))
                    .foregroundStyle(Palette.ink)
                Text(store.storageName)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Palette.inkSecondary)
                    .textSelection(.enabled)
                    .lineLimit(2)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Palette.cardSoft)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(Palette.line.opacity(0.8), lineWidth: 1)
                    )
                Text("数据目录：\(PostgresConfig.hostDataDirectory)（Docker 挂载）\n测试/演示数据使用独立数据库 \(PostgresConfig.testDatabase)，不会写入当前数据库。")
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            rowDivider
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("清空任务与专注记录")
                        .font(.app(13, .semibold))
                        .foregroundStyle(Palette.ink)
                    Text("设置会保留，任务、历史记录和当前计时会被清空。")
                        .font(.app(11, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer(minLength: 12)
                Button("清空…") {
                    showClearConfirm = true
                }
                .buttonStyle(PillButtonStyle(
                    fill: Palette.dangerSoft,
                    foreground: Palette.danger,
                    height: 34,
                    expand: false,
                    fontSize: 12.5,
                    stroke: Palette.danger.opacity(0.15)
                ))
            }
        }
    }

    // MARK: Building blocks

    private func settingsCard<Content: View>(
        title: String,
        subtitle: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Palette.accentSoft)
                    Image(systemName: icon)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Palette.accentStrong)
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.app(16, .bold))
                        .foregroundStyle(Palette.ink)
                    Text(subtitle)
                        .font(.app(11.5, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            VStack(alignment: .leading, spacing: 0) {
                content()
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 24)
    }

    private func settingRow<Trailing: View>(
        _ title: String,
        _ detail: String,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(13, .semibold))
                    .foregroundStyle(Palette.ink)
                Text(detail)
                    .font(.app(11, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.vertical, 11)
    }

    private var rowDivider: some View {
        Rectangle()
            .fill(Palette.line.opacity(0.7))
            .frame(height: 1)
    }

    private func switchToggle(_ binding: Binding<Bool>) -> some View {
        Toggle("", isOn: binding)
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(Palette.accent)
            .controlSize(.small)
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

}
