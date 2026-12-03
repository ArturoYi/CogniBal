import CogniBalLedger
import SwiftUI

extension Color {
    init(ledger color: LedgerColor) {
        self.init(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

extension View {
    /// 不透明抬升卡片。浅色里玻璃材质会透出分组背景，卡片和页面会糊成一片。
    func ledgerGlass(cornerRadius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(LedgerCardModifier(cornerRadius: cornerRadius, emphasized: interactive))
    }

    @ViewBuilder
    func ledgerProminentButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    /// Tab 根页：大标题和右侧按钮同一行，不再在导航栏下方另占一行。
    @ViewBuilder
    func ledgerRootTitle(_ title: String) -> some View {
        if #available(iOS 17.0, *) {
            self.navigationTitle(title)
                .toolbarTitleDisplayMode(.inlineLarge)
        } else {
            self.navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbarRole(.editor)
        }
    }
}

struct LedgerBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let ink = model.preferences.accent.ink(for: colorScheme)
        ZStack {
            Color(.systemGroupedBackground)
            if colorScheme == .light {
                ink.primary.opacity(0.08)
            } else {
                RadialGradient(
                    colors: [ink.primary.opacity(0.22), .clear],
                    center: .top,
                    startRadius: 16,
                    endRadius: 420
                )
            }
        }
        .ignoresSafeArea()
    }
}

private struct LedgerCardModifier: ViewModifier {
    var cornerRadius: CGFloat
    var emphasized: Bool

    @Environment(\.colorScheme) private var colorScheme
    @EnvironmentObject private var model: AppModel

    func body(content: Content) -> some View {
        let ink = model.preferences.accent.ink(for: colorScheme)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(Color(.secondarySystemGroupedBackground))
                    if emphasized {
                        shape.fill(ink.primary.opacity(colorScheme == .light ? 0.14 : 0.22))
                    }
                }
            }
            .overlay {
                shape.strokeBorder(ink.primary.opacity(borderOpacity), lineWidth: 1)
            }
            .compositingGroup()
            .shadow(color: shadowColor, radius: 6, x: 0, y: 2)
    }

    private var borderOpacity: Double {
        if emphasized { return colorScheme == .light ? 0.45 : 0.55 }
        return colorScheme == .light ? 0.22 : 0.32
    }

    private var shadowColor: Color {
        colorScheme == .light ? Color.black.opacity(0.06) : .clear
    }
}

struct GlassPanel<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .ledgerGlass()
    }
}

struct IconBadge: View {
    var systemName: String
    var color: Color
    var size: CGFloat = 36

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color.opacity(0.92))
            .frame(width: size, height: size)
            .background(color.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct AmountText: View {
    var minor: Int64
    var symbol: String
    var hidden: Bool
    var overflow: Bool = false
    var font: Font = .title2.weight(.bold)

    var body: some View {
        Text(LedgerFormat.money(minor, symbol: symbol, hidden: hidden, overflow: overflow))
            .font(font)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
    }
}

enum LedgerFormat {
    static func money(_ minor: Int64, symbol: String, hidden: Bool, overflow: Bool = false) -> String {
        if hidden { return symbol.isEmpty ? "••••" : "\(symbol) ••••" }
        if overflow || minor == Int64.min { return "—" }
        return "\(symbol)\(LedgerMoney.formatMinor(minor))"
    }

    static func dayTitle(_ text: String, today: LedgerTimestamp) -> String {
        guard let stamp = try? LedgerTimestamp.parse(text) else { return text }
        if stamp.year == today.year && stamp.month == today.month && stamp.day == today.day {
            return "今天"
        }
        if stamp.year == today.year {
            return "\(stamp.month)月\(stamp.day)日"
        }
        return "\(stamp.year)年\(stamp.month)月\(stamp.day)日"
    }

    static func clock(_ text: String) -> String {
        guard let stamp = try? LedgerTimestamp.parse(text) else { return text }
        return String(format: "%02d:%02d", stamp.hour, stamp.minute)
    }

    static func monthTitle(year: Int, month: Int) -> String {
        "\(year)年\(month)月"
    }

    static func stamp(from date: Date, timeZone: TimeZone = .current) -> LedgerTimestamp {
        LedgerTimestamp.now(timeZone: timeZone, date: date)
    }

    static func date(from text: String, timeZone: TimeZone = .current) -> Date {
        guard let stamp = try? LedgerTimestamp.parse(text) else { return Date() }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(
            year: stamp.year, month: stamp.month, day: stamp.day,
            hour: stamp.hour, minute: stamp.minute, second: stamp.second
        )) ?? Date()
    }
}

enum AccountPalette {
    static let keys = ["teal", "clay", "sand", "blue", "lilac", "ink", "gray"]

    static func icon(for type: AccountType) -> String {
        switch type {
        case .cash: "cash"
        case .debitCard: "bank"
        case .creditCard: "card"
        case .eWallet: "phone"
        case .other: "other"
        }
    }

    static func title(for type: AccountType) -> String {
        switch type {
        case .cash: "现金"
        case .debitCard: "储蓄卡"
        case .creditCard: "信用卡"
        case .eWallet: "电子钱包"
        case .other: "其他"
        }
    }
}

struct EmptyHint: View {
    var title: String
    var message: String
    var systemImage: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}
