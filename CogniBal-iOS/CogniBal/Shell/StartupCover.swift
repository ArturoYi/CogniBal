import SwiftUI

enum LaunchPaint {
    static let background = Color(red: 20.0 / 255, green: 20.0 / 255, blue: 20.0 / 255)
    static let back = Color(red: 196.0 / 255, green: 196.0 / 255, blue: 196.0 / 255)
    static let mid = Color(red: 230.0 / 255, green: 230.0 / 255, blue: 230.0 / 255)
    static let front = Color.white
    /// 与安卓启动图标画布一致：108 视口放大到 288pt，卡片才和系统启动图重合。
    static let canvas: CGFloat = 288
}

struct StartupCover: View {
    var isReady: () -> Bool
    var onReveal: () -> Void
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress: CGFloat = 0
    @State private var cover: CGFloat = 1
    @State private var run = SplashRun()

    var body: some View {
        ZStack {
            LaunchPaint.background.ignoresSafeArea()
            ZStack {
                LedgerMark(fan: fanAmount(progress))
                Text("CogniBal")
                    .font(.system(size: 36, weight: .medium))
                    .tracking(1)
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .offset(y: 80)
                    .opacity(eased(span(progress, 0.48, 0.72)))
            }
        }
        .opacity(cover)
        .contentShape(Rectangle())
        .onTapGesture { run.skip = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("CogniBal")
        .task { await play() }
    }

    private func play() async {
        let calm = reduceMotion
        if !calm {
            let began = Date()
            while !run.skip {
                if Task.isCancelled { return }
                let raw = min(1, Date().timeIntervalSince(began) / 0.858)
                progress = 0.78 * raw
                if raw >= 1 { break }
                if await pause() { return }
            }
        }
        if run.skip { progress = 0.78 }
        onReveal()
        while !isReady() {
            if await pause() { return }
        }
        if await pause() { return }
        if await pause() { return }
        let duration = calm || run.skip ? 0.18 : 0.242
        let began = Date()
        while true {
            if Task.isCancelled { return }
            let raw = min(1, Date().timeIntervalSince(began) / duration)
            cover = 1 - raw
            if raw >= 1 { break }
            if await pause() { return }
        }
        onFinished()
    }

    private func pause() async -> Bool {
        do {
            try await Task.sleep(for: .milliseconds(16))
            return false
        } catch {
            return true
        }
    }

    private func span(_ progress: CGFloat, _ start: CGFloat, _ end: CGFloat) -> CGFloat {
        min(1, max(0, (progress - start) / (end - start)))
    }

    private func fanAmount(_ progress: CGFloat) -> CGFloat {
        eased(span(progress, 0, 0.62))
    }

    private func eased(_ amount: CGFloat) -> CGFloat {
        let x = min(1, max(0, amount))
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0..<14 {
            let mid = (low + high) / 2
            if bezier(mid, 0.4, 0.2) < x { low = mid } else { high = mid }
        }
        return bezier((low + high) / 2, 0, 1)
    }

    private func bezier(_ t: CGFloat, _ p1: CGFloat, _ p2: CGFloat) -> CGFloat {
        let u = 1 - t
        return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
    }
}

private final class SplashRun {
    var skip = false
}

struct LedgerMark: View {
    var fan: CGFloat

    var body: some View {
        ZStack {
            FanCard(color: LaunchPaint.back, degrees: -18, fan: fan)
            FanCard(color: LaunchPaint.mid, degrees: 0, fan: fan)
            FanCard(color: LaunchPaint.front, degrees: 16, fan: fan)
        }
        .frame(width: LaunchPaint.canvas, height: LaunchPaint.canvas)
        .accessibilityHidden(true)
    }
}

private struct FanCard: View {
    var color: Color
    var degrees: Double
    var fan: CGFloat

    var body: some View {
        Canvas { context, size in
            let scale = size.width / 108
            var path = Path()
            path.addRoundedRect(
                in: CGRect(x: 35 * scale, y: 41 * scale, width: 40 * scale, height: 25 * scale),
                cornerSize: CGSize(width: 3 * scale, height: 3 * scale)
            )
            let radius = 3.3 * scale
            path.addEllipse(in: CGRect(
                x: 43 * scale - radius,
                y: 48 * scale - radius,
                width: radius * 2,
                height: radius * 2
            ))
            context.fill(path, with: .color(color), style: FillStyle(eoFill: true))
        }
        .rotationEffect(.degrees(degrees * Double(fan)), anchor: UnitPoint(x: 43.0 / 108, y: 48.0 / 108))
    }
}
