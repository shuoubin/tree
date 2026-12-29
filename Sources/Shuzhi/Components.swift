import SwiftUI
import AppKit

// MARK: - Card surface

struct CardSurface: ViewModifier {
    var radius: CGFloat = 24
    var fill: Color = Palette.card

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(fill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Palette.line.opacity(0.9), lineWidth: 1)
            )
            .shadow(color: Palette.shadow, radius: 16, x: 0, y: 7)
    }
}

extension View {
    func cardSurface(radius: CGFloat = 24, fill: Color = Palette.card) -> some View {
        modifier(CardSurface(radius: radius, fill: fill))
    }
}

// MARK: - Buttons

struct PillButtonStyle: ButtonStyle {
    var fill: Color
    var foreground: Color
    var height: CGFloat = 44
    var expand: Bool = true
    var fontSize: CGFloat = 14
    var stroke: Color? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.app(fontSize, .semibold))
            .foregroundStyle(foreground)
            .padding(.horizontal, 16)
            .frame(maxWidth: expand ? .infinity : nil, minHeight: height)
            .background(
                Capsule(style: .continuous)
                    .fill(fill)
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(stroke ?? Color.clear, lineWidth: 1)
            )
            .contentShape(Capsule(style: .continuous))
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct CircleIconButton: View {
    let systemName: String
    var size: CGFloat = 32
    var tint: Color = Palette.inkSecondary
    var background: Color = Palette.cardSoft
    var stroke: Color? = Palette.line
    var help: String = ""
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.40, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(Circle().fill(background))
                .overlay(Circle().stroke(stroke ?? Color.clear, lineWidth: 1))
                .overlay(Circle().fill(Color.white.opacity(hovering ? 0.10 : 0)))
                .scaleEffect(hovering ? 1.06 : 1)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .help(help)
    }
}

// MARK: - Brand mark

struct BrandMarkView: View {
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                .fill(Palette.accentGradient)
            Canvas { context, canvasSize in
                drawBrandGlyph(in: &context, size: canvasSize)
            }
            .frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.31, style: .continuous)
                .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
        )
        .shadow(color: Color.black.opacity(0.18), radius: size * 0.18, x: 0, y: size * 0.08)
    }
}

private func drawBrandGlyph(in context: inout GraphicsContext, size: CGSize) {
    let w = size.width
    let h = size.height
    let cream = Color(hex: 0xF8F3E5)
    let sage = Color(hex: 0xB9DDBD)
    let gold = Color(hex: 0xF0CF8E)

    var stem = Path()
    stem.move(to: CGPoint(x: w * 0.50, y: h * 0.83))
    stem.addCurve(
        to: CGPoint(x: w * 0.52, y: h * 0.25),
        control1: CGPoint(x: w * 0.40, y: h * 0.66),
        control2: CGPoint(x: w * 0.63, y: h * 0.45)
    )
    context.stroke(
        stem,
        with: .color(cream),
        style: StrokeStyle(lineWidth: max(1.3, w * 0.045), lineCap: .round)
    )

    let branches: [(start: CGPoint, end: CGPoint, angle: Double, leaf: CGFloat, gold: Bool)] = [
        (CGPoint(x: w * 0.48, y: h * 0.66), CGPoint(x: w * 0.27, y: h * 0.47), -148, w * 0.23, false),
        (CGPoint(x: w * 0.52, y: h * 0.56), CGPoint(x: w * 0.75, y: h * 0.39), -28, w * 0.24, true),
        (CGPoint(x: w * 0.51, y: h * 0.44), CGPoint(x: w * 0.34, y: h * 0.29), -140, w * 0.20, false)
    ]

    for branch in branches {
        var path = Path()
        path.move(to: branch.start)
        path.addLine(to: branch.end)
        context.stroke(
            path,
            with: .color(cream),
            style: StrokeStyle(lineWidth: max(1.0, w * 0.032), lineCap: .round)
        )
        drawLeaf(
            in: &context,
            at: branch.end,
            angle: .degrees(branch.angle),
            length: branch.leaf,
            width: branch.leaf * 0.46,
            color: branch.gold ? gold : sage
        )
    }

    drawLeaf(
        in: &context,
        at: CGPoint(x: w * 0.52, y: h * 0.21),
        angle: .degrees(-84),
        length: w * 0.24,
        width: w * 0.11,
        color: gold
    )

    // A quiet seed at the base.
    let seed = CGRect(x: w * 0.5 - w * 0.05, y: h * 0.82, width: w * 0.10, height: w * 0.055)
    context.fill(Path(ellipseIn: seed), with: .color(cream.opacity(0.75)))
}

private func drawLeaf(
    in context: inout GraphicsContext,
    at point: CGPoint,
    angle: Angle,
    length: CGFloat,
    width: CGFloat,
    color: Color,
    opacity: Double = 1
) {
    var leaf = Path()
    leaf.move(to: .zero)
    leaf.addQuadCurve(to: CGPoint(x: length, y: 0), control: CGPoint(x: length * 0.45, y: -width))
    leaf.addQuadCurve(to: .zero, control: CGPoint(x: length * 0.45, y: width))

    var ctx = context
    ctx.translateBy(x: point.x, y: point.y)
    ctx.rotate(by: angle)
    ctx.opacity = opacity
    ctx.fill(leaf, with: .color(color))
}

// MARK: - Timer ring

struct TimerRing<Content: View>: View {
    var progress: Double
    var size: CGFloat = 228
    var lineWidth: CGFloat = 13
    var trackColor: Color = Palette.heroTrack
    var colors: [Color] = [Palette.heroText, Palette.heroGold, Palette.heroLeaf]
    @ViewBuilder var content: () -> Content

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

            Circle()
                .trim(from: 0, to: max(0.0001, min(1, progress)))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: colors + [colors.first ?? Palette.heroText]),
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .shadow(color: (colors.first ?? .white).opacity(0.22), radius: 9)
                .animation(.easeInOut(duration: 0.45), value: progress)

            content()
                .padding(lineWidth + 4)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Growing branch illustration

struct GrowthBranchView: View {
    var progress: Double
    var height: CGFloat = 82
    var stemColor: Color = Palette.accent
    var leafColor: Color = Palette.accent
    var goldColor: Color = Palette.amber
    var trackColor: Color = Palette.line

    var body: some View {
        Canvas { context, size in
            let p = min(1, max(0, progress))
            let h = size.height
            let w = size.width

            func point(_ t: CGFloat) -> CGPoint {
                let curve = CGFloat(sin(Double(t) * Double.pi * 1.15))
                return CGPoint(
                    x: w * 0.5 + curve * w * 0.050,
                    y: h - 7 - t * (h - 20)
                )
            }

            // Faint planned stem.
            var track = Path()
            track.move(to: point(0))
            for index in 1...60 {
                track.addLine(to: point(CGFloat(index) / 60))
            }
            context.stroke(
                track,
                with: .color(trackColor),
                style: StrokeStyle(lineWidth: 2, lineCap: .round)
            )

            // Grown portion.
            if p > 0.001 {
                var grown = Path()
                grown.move(to: point(0))
                let fullSteps = Int((p * 60).rounded(.down))
                if fullSteps > 0 {
                    for index in 1...fullSteps {
                        grown.addLine(to: point(CGFloat(index) / 60))
                    }
                }
                grown.addLine(to: point(p))
                context.stroke(
                    grown,
                    with: .color(stemColor),
                    style: StrokeStyle(lineWidth: 2.4, lineCap: .round)
                )
            }

            // Seed.
            let seedPoint = point(0)
            context.fill(
                Path(ellipseIn: CGRect(x: seedPoint.x - 3, y: seedPoint.y - 3, width: 6, height: 6)),
                with: .color(p > 0 ? leafColor : trackColor)
            )

            struct Sprout {
                let t: CGFloat
                let side: CGFloat
                let length: CGFloat
                let leafLength: CGFloat
                let gold: Bool
            }

            let sprouts: [Sprout] = [
                Sprout(t: 0.27, side: -1, length: h * 0.23, leafLength: h * 0.31, gold: false),
                Sprout(t: 0.47, side: 1, length: h * 0.24, leafLength: h * 0.33, gold: false),
                Sprout(t: 0.66, side: -1, length: h * 0.20, leafLength: h * 0.28, gold: true),
                Sprout(t: 0.82, side: 1, length: h * 0.17, leafLength: h * 0.24, gold: false)
            ]

            for sprout in sprouts where p >= sprout.t {
                let grow = min(1, (p - sprout.t) / 0.12)
                let start = point(sprout.t)
                let angleDegrees: Double = sprout.side < 0 ? -145 : -35
                let radians = angleDegrees * Double.pi / 180
                let end = CGPoint(
                    x: start.x + CGFloat(cos(radians)) * sprout.length * grow,
                    y: start.y + CGFloat(sin(radians)) * sprout.length * grow
                )

                var branch = Path()
                branch.move(to: start)
                branch.addLine(to: end)
                context.stroke(
                    branch,
                    with: .color(stemColor.opacity(0.9)),
                    style: StrokeStyle(lineWidth: 1.7, lineCap: .round)
                )

                let leafAngle: Double = sprout.side < 0 ? -158 : -22
                drawLeaf(
                    in: &context,
                    at: end,
                    angle: .degrees(leafAngle),
                    length: sprout.leafLength * grow,
                    width: sprout.leafLength * grow * 0.45,
                    color: sprout.gold ? goldColor : leafColor,
                    opacity: 0.95
                )
            }

            // A young leaf leads the growing tip.
            if p > 0.06 {
                let tip = point(p)
                let scale = 0.55 + 0.45 * p
                drawLeaf(
                    in: &context,
                    at: tip,
                    angle: .degrees(-78),
                    length: h * 0.22 * scale,
                    width: h * 0.095 * scale,
                    color: p > 0.94 ? goldColor : leafColor,
                    opacity: 0.95
                )
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.45), value: progress)
    }
}

// MARK: - Small shared bits

struct SoftProgressBar: View {
    var value: Double
    var tint: Color = Palette.accent
    var track: Color = Palette.line
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(tint)
                    .frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.3), value: value)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    let unit: String
    let icon: String
    let tint: Color
    let fill: Color

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(fill)
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 32, height: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.app(11.5, .medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(value)
                        .font(.number(21, .semibold))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Text(unit)
                        .font(.app(11, .medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Palette.line.opacity(0.85), lineWidth: 1)
        )
        .shadow(color: Palette.shadow, radius: 10, x: 0, y: 4)
    }
}

struct EmptyHint: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Palette.accent.opacity(0.75))
            Text(title)
                .font(.app(14, .semibold))
                .foregroundStyle(Palette.ink)
            Text(detail)
                .font(.app(12, .regular))
                .foregroundStyle(Palette.inkSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(20)
    }
}

struct IntStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int>
    var suffix: String = ""

    var body: some View {
        HStack(spacing: 4) {
            stepButton(system: "minus", enabled: value > range.lowerBound) {
                value = max(range.lowerBound, value - 1)
            }
            Text(suffix.isEmpty ? "\(value)" : "\(value) \(suffix)")
                .font(.number(14, .semibold))
                .foregroundStyle(Palette.ink)
                .frame(minWidth: suffix.isEmpty ? 26 : 58)
            stepButton(system: "plus", enabled: value < range.upperBound) {
                value = min(range.upperBound, value + 1)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill(Palette.cardSoft)
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(Palette.line, lineWidth: 1)
        )
    }

    private func stepButton(system: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: system)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(enabled ? Palette.ink : Palette.inkTertiary.opacity(0.5))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Palette.card))
                .overlay(Circle().stroke(Palette.line.opacity(0.8), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}
