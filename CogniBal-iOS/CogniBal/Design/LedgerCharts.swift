import SwiftUI

struct LedgerDonutSlice: Identifiable, Equatable {
    var id: Int64
    var name: String
    var share: Double
}

struct LedgerColumn: Identifiable, Equatable {
    var id: String
    var axis: String
    var income: Int64
    var expense: Int64
}

enum LedgerChartTone {
    /// 同一主色从深到浅，大份额更深。
    static func opacity(index: Int, count: Int) -> Double {
        guard count > 1 else { return 1 }
        let t = Double(index) / Double(count - 1)
        return 1 - t * 0.62
    }
}

struct LedgerDonutChart: View {
    var slices: [LedgerDonutSlice]
    var title: String
    var amount: String
    var caption: String?

    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var model: AppModel
    @State private var fromRings: [DonutRing] = []
    @State private var toRings: [DonutRing] = []
    @State private var frame: [DonutRing] = []
    @State private var started = false
    @State private var generation = UUID()
    @State private var motion: Task<Void, Never>?

    private let diameter: CGFloat = 168
    private let ringWidth: CGFloat = 22

    private var accent: Color {
        model.preferences.accent.ink(for: colorScheme).primary
    }

    private var displayed: [DonutRing] {
        let rings = started ? frame : rings(from: slices)
        return rings.isEmpty ? [DonutRing.empty] : rings
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Canvas { context, size in
                    draw(displayed, in: context, size: size)
                }
                VStack(spacing: 4) {
                    Text(title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(amount)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .padding(.horizontal, 28)
                }
            }
            .frame(width: diameter, height: diameter)
            if let caption, !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .onAppear(perform: settle)
        .onChange(of: slices) { _ in
            go(rings(from: slices))
        }
        .onDisappear {
            motion?.cancel()
        }
    }

    private var accessibilityText: String {
        var parts = [title, amount]
        if let caption, !caption.isEmpty { parts.append(caption) }
        if slices.isEmpty {
            parts.append("没有分类数据")
        } else {
            parts.append(contentsOf: slices.map { slice in
                "\(slice.name) \(Int((slice.share * 100).rounded()))%"
            })
        }
        return parts.joined(separator: "，")
    }

    private func settle() {
        guard !started else { return }
        let target = rings(from: slices)
        fromRings = target
        toRings = target
        frame = target
        started = true
    }

    private func go(_ target: [DonutRing]) {
        guard started else { return }
        if toRings == target, frame == target { return }
        let origin = frame.isEmpty ? target : frame
        fromRings = origin
        toRings = target
        let token = UUID()
        generation = token
        motion?.cancel()
        let began = Date()
        motion = Task { @MainActor in
            while !Task.isCancelled {
                let raw = min(1, Date().timeIntervalSince(began) / 0.42)
                guard generation == token else { return }
                frame = interpolate(origin, target, fastOutSlowIn(raw))
                if raw >= 1 { return }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func rings(from slices: [LedgerDonutSlice]) -> [DonutRing] {
        let visible = slices.filter { $0.share > 0.000_01 }
        let sum = visible.reduce(0.0) { $0 + $1.share }
        guard !visible.isEmpty, sum > 0 else { return [DonutRing.empty] }
        var used = 0.0
        return visible.enumerated().map { index, slice in
            let fraction: Double
            if index == visible.count - 1 {
                fraction = max(0, 1 - used)
            } else {
                fraction = slice.share / sum
                used += fraction
            }
            return DonutRing(
                key: slice.id,
                fraction: fraction,
                tone: LedgerChartTone.opacity(index: index, count: visible.count),
                empty: false
            )
        }
    }

    private func draw(_ rings: [DonutRing], in context: GraphicsContext, size: CGSize) {
        let radius = min(size.width, size.height) / 2 - ringWidth / 2
        guard radius > 0 else { return }
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let style = StrokeStyle(lineWidth: ringWidth, lineCap: .butt)
        if rings.count == 1, rings[0].fraction >= 0.999 {
            let box = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            context.stroke(Path(ellipseIn: box), with: .color(ringColor(rings[0])), style: style)
            return
        }
        let gap = rings.count > 1 ? 2.0 : 0
        var angle = -90.0
        for ring in rings where ring.fraction > 0 {
            let sweep = ring.fraction * 360
            let visible = max(0.8, sweep - gap)
            let start = angle + gap / 2
            var path = Path()
            path.addArc(
                center: center,
                radius: radius,
                startAngle: .degrees(start),
                endAngle: .degrees(start + visible),
                clockwise: false
            )
            context.stroke(path, with: .color(ringColor(ring)), style: style)
            angle += sweep
        }
    }

    private func ringColor(_ ring: DonutRing) -> Color {
        ring.empty ? Color(.systemGray4) : accent.opacity(ring.tone)
    }
}

struct LedgerColumnChart: View {
    var columns: [LedgerColumn]
    var symbol: String
    var hidden: Bool
    var activeID: String?
    var onSelect: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var model: AppModel

    private let plotHeight: CGFloat = 160

    private var accent: Color {
        model.preferences.accent.ink(for: colorScheme).primary
    }

    private var peak: Int64 {
        columns.map { max($0.income, $0.expense) }.max() ?? 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let column = columns.first(where: { $0.id == activeID }) {
                readout(column)
            }
            GeometryReader { geo in
                let axisWidth: CGFloat = 48
                let plotWidth = max(0, geo.size.width - axisWidth - 8)
                HStack(alignment: .top, spacing: 8) {
                    axisMarks
                        .frame(width: axisWidth, height: plotHeight)
                    plot(width: plotWidth)
                }
            }
            .frame(height: plotHeight + 32)
        }
        .animation(.easeInOut(duration: 0.35), value: columns)
    }

    private func readout(_ column: LedgerColumn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(column.id)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack(alignment: .top, spacing: 16) {
                readoutItem("收入", column.income, accent.opacity(0.4))
                readoutItem("支出", column.expense, accent)
            }
        }
    }

    private func readoutItem(_ title: String, _ minor: Int64, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Circle()
                    .fill(color)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            AmountText(minor: minor, symbol: symbol, hidden: hidden, font: .title3.weight(.bold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var axisMarks: some View {
        Color.clear
            .overlay(alignment: .topTrailing) { axisLabel(peak) }
            .overlay(alignment: .center) { axisLabel(peak / 2).frame(maxWidth: .infinity, alignment: .trailing) }
            .overlay(alignment: .bottomTrailing) { axisLabel(0) }
    }

    private func axisLabel(_ value: Int64) -> some View {
        Text(axisText(value))
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    private func plot(width: CGFloat) -> some View {
        let needsScroll = CGFloat(columns.count) * 48 > width
        return ZStack(alignment: .topLeading) {
            grid
                .frame(width: width, height: plotHeight)
            Group {
                if needsScroll {
                    ScrollView(.horizontal, showsIndicators: false) {
                        columnsStack(stretch: false)
                    }
                    .frame(width: width)
                } else {
                    columnsStack(stretch: true)
                        .frame(width: width)
                }
            }
        }
        .frame(width: width, alignment: .leading)
    }

    private var grid: some View {
        VStack(spacing: 0) {
            gridLine(0.08)
            Spacer()
            gridLine(0.08)
            Spacer()
            gridLine(0.16)
        }
    }

    private func gridLine(_ opacity: Double) -> some View {
        Rectangle()
            .fill(Color.primary.opacity(opacity))
            .frame(height: 1)
    }

    private func columnsStack(stretch: Bool) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(columns) { column in
                columnMark(column, stretch: stretch)
            }
        }
    }

    private func columnMark(_ column: LedgerColumn, stretch: Bool) -> some View {
        let selected = column.id == activeID
        return Button {
            onSelect(column.id)
        } label: {
            VStack(spacing: 8) {
                HStack(alignment: .bottom, spacing: 4) {
                    bar(column.income, accent.opacity(0.4))
                    bar(column.expense, accent)
                }
                .frame(maxWidth: .infinity)
                .frame(height: plotHeight, alignment: .bottom)
                Text(column.axis)
                    .font(.caption2.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
            .frame(width: stretch ? nil : 48)
            .frame(maxWidth: stretch ? .infinity : 48)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(accent.opacity(colorScheme == .light ? 0.1 : 0.18))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel(column))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func bar(_ value: Int64, _ color: Color) -> some View {
        let height: CGFloat = {
            guard peak > 0, value > 0 else { return 0 }
            return max(4, plotHeight * CGFloat(value) / CGFloat(peak))
        }()
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [color.opacity(0.72), color],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 8, height: height + 4)
            .frame(width: 8, height: height, alignment: .top)
            .clipped()
            .accessibilityHidden(true)
    }

    private func axisText(_ minor: Int64) -> String {
        if hidden { return "••" }
        if minor <= 0 { return "0" }
        let major = Double(minor) / 100
        if major >= 10_000 {
            let wan = major / 10_000
            return wan >= 10 ? String(format: "%.0f万", wan) : String(format: "%.1f万", wan)
        }
        if major >= 100 { return String(format: "%.0f", major) }
        if major >= 10 { return String(format: "%.0f", major) }
        return String(format: "%.2f", major)
    }

    private func accessibilityLabel(_ column: LedgerColumn) -> String {
        let income = LedgerFormat.money(column.income, symbol: symbol, hidden: hidden)
        let expense = LedgerFormat.money(column.expense, symbol: symbol, hidden: hidden)
        return "\(column.id)，收入 \(income)，支出 \(expense)"
    }
}

private struct DonutRing: Equatable {
    var key: Int64
    var fraction: Double
    var tone: Double
    var empty: Bool

    static let empty = DonutRing(key: .min, fraction: 1, tone: 0, empty: true)
}

private func interpolate(_ from: [DonutRing], _ to: [DonutRing], _ progress: Double) -> [DonutRing] {
    let t = min(1, max(0, progress))
    if from.isEmpty { return to }
    if to.isEmpty { return from }
    let fromBy = Dictionary(uniqueKeysWithValues: from.map { ($0.key, $0) })
    let toBy = Dictionary(uniqueKeysWithValues: to.map { ($0.key, $0) })
    var keys: [Int64] = []
    for ring in from where !keys.contains(ring.key) { keys.append(ring.key) }
    for ring in to where !keys.contains(ring.key) { keys.append(ring.key) }
    return keys.compactMap { key in
        let start = fromBy[key]
        let end = toBy[key]
        let share = lerp(start?.fraction ?? 0, end?.fraction ?? 0, t)
        guard share > 0.000_01 else { return nil }
        return DonutRing(
            key: key,
            fraction: share,
            tone: end?.tone ?? start?.tone ?? 0,
            empty: end?.empty ?? start?.empty ?? false
        )
    }
}

private func lerp(_ start: Double, _ end: Double, _ progress: Double) -> Double {
    start + (end - start) * progress
}

/// Compose 的 FastOutSlowIn：(0.4, 0, 0.2, 1)，时长 420ms。
private func fastOutSlowIn(_ x: Double) -> Double {
    let amount = min(1, max(0, x))
    var low = 0.0
    var high = 1.0
    for _ in 0..<14 {
        let mid = (low + high) / 2
        if bezier(mid, 0.4, 0.2) < amount { low = mid } else { high = mid }
    }
    return bezier((low + high) / 2, 0, 1)
}

private func bezier(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
    let u = 1 - t
    return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
}
