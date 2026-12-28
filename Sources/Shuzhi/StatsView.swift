import SwiftUI
import ShuzhiCore

struct StatsView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                header
                overview
                weeklyCard
                recentCard
            }
            .padding(.top, 36)
            .padding(.leading, 30)
            .padding(.trailing, 28)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("生长记录")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("每一段专注都会留在这里，只保存在你的 Mac 上。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()
            if store.totalFocusSeconds > 0 {
                HStack(spacing: 7) {
                    Image(systemName: "leaf.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.accent)
                    Text("累计专注 \(formatShortMinutes(store.totalFocusSeconds))")
                        .font(.app(12, .semibold))
                        .foregroundStyle(Palette.accentStrong)
                }
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(Palette.accentSoft.opacity(0.85)))
                .overlay(Capsule().stroke(Palette.accent.opacity(0.12), lineWidth: 1))
            }
        }
    }

    private var overview: some View {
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
                title: "本周专注",
                value: "\(store.weeklyFocusSeconds / 60)",
                unit: "分钟",
                icon: "calendar",
                tint: Palette.accentStrong,
                fill: Palette.accentSoft
            )
            StatTile(
                title: "已完成树枝",
                value: "\(store.completedBranches)",
                unit: "枝",
                icon: "leaf.fill",
                tint: Palette.amber,
                fill: Palette.amberSoft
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

    // MARK: Weekly chart

    private var weeklyCard: some View {
        let days = store.lastDays(7)
        let maxSeconds = max(days.map(\.seconds).max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("最近 7 天")
                        .font(.app(17, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("每天专注了多少分钟")
                        .font(.app(11.5, .regular))
                        .foregroundStyle(Palette.inkSecondary)
                }
                Spacer()
                Text(formatShortMinutes(store.weeklyFocusSeconds))
                    .font(.number(15, .semibold))
                    .foregroundStyle(Palette.accentStrong)
            }

            HStack(alignment: .bottom, spacing: 14) {
                ForEach(days) { day in
                    dayColumn(day, maxSeconds: maxSeconds)
                }
            }
            .frame(height: 226)
            .padding(.top, 2)

            if store.weeklyFocusSeconds == 0 {
                Text("这一周还没有专注记录，从今天开始种下第一枝。")
                    .font(.app(11.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 24)
    }

    private func dayColumn(_ day: DayFocusStat, maxSeconds: Int) -> some View {
        let isToday = Calendar.current.isDateInToday(day.date)
        let minutes = day.seconds / 60
        let fraction = maxSeconds > 0 ? Double(day.seconds) / Double(maxSeconds) : 0
        let barHeight: CGFloat = day.seconds > 0 ? max(10, CGFloat(fraction) * 168) : 0
        let label = isToday
            ? "今天"
            : day.date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))

        return VStack(spacing: 8) {
            Text(day.seconds > 0 ? "\(minutes)" : "")
                .font(.number(11.5, .semibold))
                .foregroundStyle(isToday ? Palette.accentStrong : Palette.inkSecondary)
                .frame(height: 16)

            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Palette.cardSoft.opacity(0.80))
                    .frame(height: 172)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(barFill(isToday: isToday))
                    .frame(height: barHeight)
                    .shadow(color: isToday ? Palette.accent.opacity(0.25) : Color.clear, radius: 8, y: 3)
            }
            .frame(height: 172)

            VStack(spacing: 2) {
                Text(label)
                    .font(.app(11, isToday ? .semibold : .medium))
                    .foregroundStyle(isToday ? Palette.accentStrong : Palette.inkSecondary)
                Text(day.date.formatted(.dateTime.month(.defaultDigits).day()))
                    .font(.app(9.5, .regular))
                    .foregroundStyle(Palette.inkTertiary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func barFill(isToday: Bool) -> LinearGradient {
        if isToday {
            return LinearGradient(
                colors: [Color(hex: 0x5D9D78), Palette.accent],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        return LinearGradient(
            colors: [Palette.accent.opacity(0.62), Palette.accent.opacity(0.35)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    // MARK: Recent records

    private var recentCard: some View {
        let records = store.recentRecords(limit: 12)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("最近记录")
                    .font(.app(17, .bold))
                    .foregroundStyle(Palette.ink)
                Text("完成的、提前结束的都在这里")
                    .font(.app(11.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
                if !records.isEmpty {
                    Text("共 \(store.records.count) 段")
                        .font(.app(11.5, .medium))
                        .foregroundStyle(Palette.inkTertiary)
                }
            }

            if records.isEmpty {
                EmptyHint(
                    icon: "clock.arrow.circlepath",
                    title: "还没有专注记录",
                    detail: "完成第一轮专注后，这里会出现你的生长记录。"
                )
                .frame(height: 150)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                        recordRow(record)
                        if index < records.count - 1 {
                            Rectangle()
                                .fill(Palette.line.opacity(0.7))
                                .frame(height: 1)
                                .padding(.leading, 40)
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 24)
    }

    private func recordRow(_ record: FocusRecord) -> some View {
        HStack(spacing: 11) {
            ZStack {
                Circle()
                    .fill(record.completed ? Palette.accentSoft : Palette.amberSoft)
                Image(systemName: record.completed ? "leaf.fill" : "leaf")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(record.completed ? Palette.accentStrong : Palette.amber)
            }
            .frame(width: 29, height: 29)

            VStack(alignment: .leading, spacing: 2) {
                Text(record.taskTitle)
                    .font(.app(13.5, .semibold))
                    .foregroundStyle(Palette.ink)
                    .lineLimit(1)
                Text(recordDateText(record.endedAt))
                    .font(.app(10.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }

            Spacer(minLength: 8)

            Text(recordDuration(record.actualSeconds))
                .font(.number(12.5, .semibold))
                .foregroundStyle(Palette.ink)

            Text(record.completed ? "完成一枝" : "提前结束")
                .font(.app(10, .semibold))
                .foregroundStyle(record.completed ? Palette.accentStrong : Palette.amber)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(record.completed ? Palette.accentSoft : Palette.amberSoft)
                )
        }
        .padding(.vertical, 9)
    }

    private func recordDuration(_ seconds: Int) -> String {
        if seconds < 60 {
            return "\(max(1, seconds)) 秒"
        }
        let minutes = seconds / 60
        if minutes >= 60 {
            let h = minutes / 60
            let m = minutes % 60
            return m == 0 ? "\(h) 小时" : "\(h) 小时 \(m) 分"
        }
        return "\(minutes) 分钟"
    }

    private func recordDateText(_ date: Date) -> String {
        let calendar = Calendar.current
        let time = date.zhTime
        if calendar.isDateInToday(date) { return "今天 \(time)" }
        if calendar.isDateInYesterday(date) { return "昨天 \(time)" }
        return "\(date.zhMonthDay) \(time)"
    }
}
