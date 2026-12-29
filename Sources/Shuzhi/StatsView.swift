import SwiftUI
import ShuzhiCore

struct StatsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var insightDays: Int = 7

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 18) {
                header
                overview
                lifeInsightsSection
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
                Text("生长与洞察")
                    .font(.app(30, .bold))
                    .foregroundStyle(Palette.ink)
                Text("看见专注、状态与习惯的变化，但不被分数定义。数据不足时如实提示，绝不编造结论。")
                    .font(.app(12.5, .regular))
                    .foregroundStyle(Palette.inkSecondary)
            }
            Spacer()

            HStack(spacing: 2) {
                rangeButton(days: 7, title: "近 7 天")
                rangeButton(days: 30, title: "近 30 天")
            }
            .padding(2)
            .background(Capsule().fill(Palette.card))
            .overlay(Capsule().stroke(Palette.line, lineWidth: 1))
        }
    }

    private func rangeButton(days: Int, title: String) -> some View {
        let active = (insightDays == days)
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                insightDays = days
            }
        } label: {
            Text(title)
                .font(.app(11.5, active ? .bold : .medium))
                .foregroundStyle(active ? Palette.accentStrong : Palette.inkSecondary)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .background(Capsule().fill(active ? Palette.accentSoft : Color.clear))
        }
        .buttonStyle(.plain)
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
                title: "累计完成树枝",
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

    // MARK: - LifeOS 4 Explainable Insights Grid

    private var lifeInsightsSection: some View {
        let mood = store.moodInsight(days: insightDays)
        let energy = store.energyLoadInsight(days: insightDays)
        let completion = store.taskCompletionInsight(days: insightDays)
        let streak = store.journalStreakInsight(days: insightDays)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ExplainableInsightPanel(data: mood, chartStyle: .moodLine)
                ExplainableInsightPanel(data: energy, chartStyle: .energyDual)
            }
            HStack(spacing: 12) {
                ExplainableInsightPanel(data: completion, chartStyle: .percentageBars)
                ExplainableInsightPanel(data: streak, chartStyle: .streakHeat)
            }
        }
    }

    // MARK: Weekly focus bar chart

    private var weeklyCard: some View {
        let days = store.lastDays(7)
        let maxSeconds = max(days.map(\.seconds).max() ?? 0, 1)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("最近 7 天专注时长")
                        .font(.app(17, .bold))
                        .foregroundStyle(Palette.ink)
                    Text("每天实际投入的专注分钟数")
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
            .frame(height: 196)
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 24)
    }

    private func dayColumn(_ day: DayFocusStat, maxSeconds: Int) -> some View {
        let isToday = Calendar.current.isDateInToday(day.date)
        let minutes = day.seconds / 60
        let fraction = maxSeconds > 0 ? Double(day.seconds) / Double(maxSeconds) : 0
        let barHeight: CGFloat = day.seconds > 0 ? max(10, CGFloat(fraction) * 142) : 0
        let label = isToday
            ? "今天"
            : day.date.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "zh_CN")))

        return VStack(spacing: 7) {
            Text(day.seconds > 0 ? "\(minutes)" : "")
                .font(.number(11, .semibold))
                .foregroundStyle(isToday ? Palette.accentStrong : Palette.inkSecondary)
                .frame(height: 15)

            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Palette.cardSoft.opacity(0.80))
                    .frame(height: 146)
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(barFill(isToday: isToday))
                    .frame(height: barHeight)
            }
            .frame(height: 146)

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
            return LinearGradient(colors: [Color(hex: 0x5D9D78), Palette.accent], startPoint: .top, endPoint: .bottom)
        }
        return LinearGradient(colors: [Palette.accent.opacity(0.62), Palette.accent.opacity(0.35)], startPoint: .top, endPoint: .bottom)
    }

    // MARK: Recent focus records

    private var recentCard: some View {
        let records = store.recentRecords(limit: 10)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("最近专注记录")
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
                .frame(height: 130)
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
                Circle().fill(record.completed ? Palette.accentSoft : Palette.amberSoft)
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
                .background(Capsule().fill(record.completed ? Palette.accentSoft : Palette.amberSoft))
        }
        .padding(.vertical, 8)
    }

    private func recordDuration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(max(1, seconds)) 秒" }
        return formatShortMinutes(seconds)
    }

    private func recordDateText(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "今天 \(date.zhTime)" }
        if cal.isDateInYesterday(date) { return "昨天 \(date.zhTime)" }
        return "\(date.zhMonthDay) \(date.zhTime)"
    }
}

// MARK: - Explainable Insight Card Component

private enum InsightChartStyle {
    case moodLine
    case energyDual
    case percentageBars
    case streakHeat
}

private struct ExplainableInsightPanel: View {
    let data: ExplainableInsightCardData
    let chartStyle: InsightChartStyle

    @State private var showEvidence = false

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(data.title)
                    .font(.app(16, .bold))
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text(data.rangeLabel)
                    .font(.number(10, .medium))
                    .foregroundStyle(Palette.inkTertiary)
            }

            if data.insufficient {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.inkTertiary)
                        Text(data.conclusion)
                            .font(.app(12, .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    Text(data.suggestedAction)
                        .font(.app(11, .regular))
                        .foregroundStyle(Palette.inkTertiary)
                }
                .padding(14)
                .frame(maxWidth: .infinity, minHeight: 118, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14).fill(Palette.cardSoft.opacity(0.6)))
            } else {
                if !data.extraStats.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(data.extraStats.enumerated()), id: \.offset) { _, stat in
                            HStack(spacing: 4) {
                                Text(stat.label)
                                    .font(.app(10, .medium))
                                    .foregroundStyle(Palette.inkSecondary)
                                Text(stat.value)
                                    .font(.number(11.5, .bold))
                                    .foregroundStyle(Palette.accentStrong)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Palette.accentSoft.opacity(0.75)))
                        }
                    }
                }

                chartCanvas
                    .frame(height: 116)

                VStack(alignment: .leading, spacing: 5) {
                    Text(data.conclusion)
                        .font(.app(12, .semibold))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .top, spacing: 5) {
                        Text("可选行动")
                            .font(.app(9.5, .bold))
                            .foregroundStyle(Palette.accentStrong)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Capsule().fill(Palette.accentSoft))
                        Text(data.suggestedAction)
                            .font(.app(11, .regular))
                            .foregroundStyle(Palette.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack {
                        Text("有效样本：\(data.sampleCount) 天")
                            .font(.app(10, .medium))
                            .foregroundStyle(Palette.inkTertiary)
                        Spacer()
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                showEvidence.toggle()
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Text(showEvidence ? "收起依据" : "查看依据")
                                Image(systemName: showEvidence ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.app(10.5, .semibold))
                            .foregroundStyle(Palette.accentStrong)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if showEvidence {
                    ScrollView(.vertical) {
                        VStack(spacing: 3) {
                            ForEach(data.evidence.suffix(14)) { row in
                                HStack {
                                    Text(row.label)
                                        .font(.number(10, .medium))
                                        .foregroundStyle(Palette.inkSecondary)
                                    Spacer()
                                    Text(row.value)
                                        .font(.app(10.5, .medium))
                                        .foregroundStyle(Palette.ink)
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                    .frame(maxHeight: 110)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Palette.cardSoft.opacity(0.6)))
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .cardSurface(radius: 22)
    }

    @ViewBuilder
    private var chartCanvas: some View {
        Canvas { ctx, size in
            let pts = data.points
            guard !pts.isEmpty else { return }
            let w = size.width
            let h = size.height - 16
            let count = pts.count
            let stepX = count > 1 ? (w - 16) / CGFloat(count - 1) : 0

            switch chartStyle {
            case .moodLine:
                drawHorizontalGuides(in: &ctx, width: w, height: h, steps: 4)
                drawLineSeries(in: &ctx, points: data.movingAverage, minVal: 1, maxVal: 5, width: w, height: h, color: Palette.amber, dashed: true, dots: false)
                drawLineSeries(in: &ctx, points: pts, minVal: 1, maxVal: 5, width: w, height: h, color: Palette.accent, dashed: false, dots: true)

            case .energyDual:
                drawHorizontalGuides(in: &ctx, width: w, height: h, steps: 4)
                let maxTasks = max(3.0, pts.compactMap(\.secondaryValue).max() ?? 3.0)
                let barW = max(4, min(14, (w / CGFloat(max(1, count))) * 0.45))
                for (i, pt) in pts.enumerated() {
                    let x = count > 1 ? (8 + CGFloat(i) * stepX) : w / 2
                    if let t = pt.secondaryValue, t > 0 {
                        let bh = CGFloat(t / maxTasks) * (h - 10)
                        let rect = CGRect(x: x - barW / 2, y: h - bh, width: barW, height: bh)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(Palette.amber.opacity(0.35)))
                    }
                }
                drawLineSeries(in: &ctx, points: pts, minVal: 1, maxVal: 5, width: w, height: h, color: Palette.accent, dashed: false, dots: true)

            case .percentageBars:
                drawHorizontalGuides(in: &ctx, width: w, height: h, steps: 2)
                let barW = max(5, min(18, (w / CGFloat(max(1, count))) * 0.55))
                for (i, pt) in pts.enumerated() {
                    let x = count > 1 ? (8 + CGFloat(i) * stepX) : w / 2
                    if let rate = pt.value {
                        let bh = max(4, CGFloat(rate / 100.0) * (h - 8))
                        let rect = CGRect(x: x - barW / 2, y: h - bh, width: barW, height: bh)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(Palette.accent))
                    }
                }

            case .streakHeat:
                let barW = max(5, min(16, (w / CGFloat(max(1, count))) * 0.6))
                for (i, pt) in pts.enumerated() {
                    let x = count > 1 ? (8 + CGFloat(i) * stepX) : w / 2
                    let val = pt.value ?? 0
                    let rect = CGRect(x: x - barW / 2, y: h * 0.22, width: barW, height: h * 0.62)
                    let col: Color = val >= 0.95 ? Palette.accent : (val >= 0.65 ? Palette.amber : (val > 0 ? Palette.accent.opacity(0.45) : Palette.line))
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 4), with: .color(col))
                }
            }

            // Sparse X-axis date labels
            let strideStep = max(1, count / 6)
            for i in stride(from: 0, to: count, by: strideStep) {
                let x = count > 1 ? (8 + CGFloat(i) * stepX) : w / 2
                let txt = Text(pts[i].shortLabel).font(.number(9, .medium)).foregroundColor(Palette.inkTertiary)
                ctx.draw(txt, at: CGPoint(x: x, y: size.height - 5))
            }
        }
    }

    private func drawHorizontalGuides(in ctx: inout GraphicsContext, width: CGFloat, height: CGFloat, steps: Int) {
        for s in 0...steps {
            let y = CGFloat(s) / CGFloat(max(1, steps)) * (height - 8) + 4
            var p = Path()
            p.move(to: CGPoint(x: 4, y: y))
            p.addLine(to: CGPoint(x: width - 4, y: y))
            ctx.stroke(p, with: .color(Palette.line.opacity(0.6)), lineWidth: 0.8)
        }
    }

    private func drawLineSeries(
        in ctx: inout GraphicsContext,
        points: [InsightPointValue],
        minVal: Double,
        maxVal: Double,
        width: CGFloat,
        height: CGFloat,
        color: Color,
        dashed: Bool,
        dots: Bool
    ) {
        let count = points.count
        let stepX = count > 1 ? (width - 16) / CGFloat(count - 1) : 0
        var path = Path()
        var started = false
        var coords: [CGPoint] = []

        for (i, pt) in points.enumerated() {
            guard let v = pt.value else {
                started = false
                continue
            }
            let x = count > 1 ? (8 + CGFloat(i) * stepX) : width / 2
            let norm = (v - minVal) / max(0.01, maxVal - minVal)
            let y = (height - 8) - CGFloat(norm) * (height - 16)
            let c = CGPoint(x: x, y: y)
            coords.append(c)
            if !started {
                path.move(to: c)
                started = true
            } else {
                path.addLine(to: c)
            }
        }

        let style = dashed
            ? StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [4, 3])
            : StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
        ctx.stroke(path, with: .color(color), style: style)

        if dots {
            for c in coords {
                let r = CGRect(x: c.x - 3, y: c.y - 3, width: 6, height: 6)
                ctx.fill(Path(ellipseIn: r), with: .color(color))
            }
        }
    }
}
