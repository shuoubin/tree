import SwiftUI
import ShuzhiCore

struct MainView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    var body: some View {
        ZStack(alignment: .top) {
            HStack(spacing: 0) {
                SidebarView()
                Group {
                    switch commands.section {
                    case .today:
                        TodayView()
                    case .calendar:
                        CalendarView()
                    case .notes:
                        NotesView()
                    case .stats:
                        StatsView()
                    case .knowledge:
                        KnowledgeView()
                    case .news:
                        NewsView()
                    case .agents:
                        AgentsView()
                    case .settings:
                        SettingsView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Palette.paper)

                if commands.companionSidebarOpen {
                    AICompanionSidebar()
                }
            }
            .ignoresSafeArea()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper)

            if let error = store.storageError {
                HStack(alignment: .center, spacing: 10) {
                    if store.isReconnectingStorage {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Palette.danger)
                    }
                    Text(error)
                        .font(.app(12, .semibold))
                        .foregroundStyle(store.isReconnectingStorage ? Palette.ink : Palette.danger)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    if !store.isReconnectingStorage {
                        Button("启动并重连") {
                            store.reconnectStorage()
                        }
                        .buttonStyle(PillButtonStyle(
                            fill: Palette.card,
                            foreground: Palette.ink,
                            height: 28,
                            expand: false,
                            fontSize: 11.5,
                            stroke: Palette.danger.opacity(0.25)
                        ))
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: 720)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(store.isReconnectingStorage ? Palette.amberSoft : Palette.dangerSoft)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke((store.isReconnectingStorage ? Palette.amber : Palette.danger).opacity(0.25), lineWidth: 1)
                )
                .shadow(color: Palette.shadow, radius: 10, x: 0, y: 4)
                .padding(.top, 46)
                .padding(.horizontal, 30)
            }
        }
    }
}

private struct SidebarView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var commands: AppCommands

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.top, 44)
                .padding(.horizontal, 20)

            Text("把今天，长成你想要的样子。")
                .font(.app(11.5, .medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.horizontal, 21)
                .padding(.top, 10)
                .padding(.bottom, 14)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(MainSection.allCases) { section in
                        SidebarNavButton(
                            section: section,
                            isSelected: commands.section == section
                        ) {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                commands.section = section
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
            }

            Spacer(minLength: 8)

            VStack(alignment: .leading, spacing: 10) {
                streakCard
                menubarHint
                Text("树枝 v0.1.0 · 仅保存在本机")
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkTertiary)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .frame(width: 196)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Palette.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Palette.line.opacity(0.7))
                .frame(width: 1)
        }
    }

    private var brand: some View {
        HStack(spacing: 11) {
            BrandMarkView(size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text("树枝")
                    .font(.app(22, .bold))
                    .foregroundStyle(Palette.ink)
                Text("向上生长")
                    .font(.app(10.5, .semibold))
                    .tracking(2.2)
                    .foregroundStyle(Palette.accent)
            }
        }
    }

    private var streakCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "leaf.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                Text("连续生长")
                    .font(.app(11.5, .semibold))
                    .foregroundStyle(Palette.accentStrong)
                Spacer()
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(store.streakDays)")
                    .font(.number(26, .semibold))
                    .foregroundStyle(Palette.ink)
                Text("天")
                    .font(.app(11.5, .medium))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Text(store.streakDays > 0 ? "根扎得越深，枝长得越高。" : "今天，种下第一根枝。")
                .font(.app(10.5, .regular))
                .foregroundStyle(Palette.inkSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.accentSoft.opacity(0.78))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Palette.accent.opacity(0.10), lineWidth: 1)
        )
    }

    private var menubarHint: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "menubar.rectangle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.inkSecondary)
                .padding(.top, 1)
            Text("关闭窗口也没关系，树枝会一直在顶部菜单栏里。")
                .font(.app(10.5, .regular))
                .foregroundStyle(Palette.inkSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 8)
    }
}

private struct SidebarNavButton: View {
    let section: MainSection
    let isSelected: Bool
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .frame(width: 19)
                Text(section.shortTitle)
                    .font(.app(14, .semibold))
                Spacer()
                if isSelected {
                    Circle()
                        .fill(Palette.accent)
                        .frame(width: 5, height: 5)
                }
            }
            .foregroundStyle(isSelected ? Palette.accentStrong : Palette.inkSecondary)
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(isSelected ? Palette.accentSoft : (hovering ? Palette.cardSoft.opacity(0.9) : Color.clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(isSelected ? Palette.accent.opacity(0.16) : Color.clear, lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
