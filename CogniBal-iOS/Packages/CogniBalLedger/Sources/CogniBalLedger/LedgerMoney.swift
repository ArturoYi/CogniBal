import Foundation

/// 把「分」格式化成带分组的两位小数，小数点固定为 `.`，和安卓 `formatMinorAmount` 一致。
public enum LedgerMoney {
    public static func formatMinor(_ amount: Int64, locale: Locale = .current) -> String {
        if amount == Int64.min { return "—" }
        let negative = amount < 0
        let absolute = negative ? -amount : amount
        let major = absolute / 100
        let minor = Int(absolute % 100)
        let text = "\(groupedInteger(major, locale: locale)).\(String(format: "%02d", minor))"
        return negative ? "-\(text)" : text
    }

    /// 把用户输入的主单位金额收成分。空字符串是 0。超出上限时返回 nil。
    public static func parseMajor(_ raw: String) -> Int64? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "，", with: ",")
            .replacingOccurrences(of: "。", with: ".")
        if text.isEmpty { return 0 }
        let negative = text.hasPrefix("-")
        if text.hasPrefix("-") || text.hasPrefix("+") {
            text.removeFirst()
        }
        if text.isEmpty { return nil }

        let dot = text.lastIndex(of: ".")
        let comma = text.lastIndex(of: ",")
        let decimalIndex: String.Index?
        switch (dot, comma) {
        case let (dot?, comma?):
            decimalIndex = dot > comma ? dot : comma
        case let (dot?, nil):
            decimalIndex = dot
        case let (nil, comma?):
            decimalIndex = comma
        default:
            decimalIndex = nil
        }

        let majorDigits: String
        let fractionDigits: String
        if let decimalIndex {
            let fractionRaw = text[text.index(after: decimalIndex)...]
            if fractionRaw.contains(where: { $0 == "." || $0 == "," || !$0.isNumber }) {
                return nil
            }
            if fractionRaw.count > 2 { return nil }
            majorDigits = text[..<decimalIndex].filter(\.isNumber)
            fractionDigits = String(fractionRaw)
        } else {
            if text.contains(where: { !$0.isNumber }) { return nil }
            majorDigits = text
            fractionDigits = ""
        }
        if majorDigits.isEmpty && fractionDigits.isEmpty { return nil }
        guard let major = Int64(majorDigits.isEmpty ? "0" : majorDigits) else { return nil }
        let paddedFraction = fractionDigits.isEmpty
            ? "0"
            : fractionDigits.padding(toLength: 2, withPad: "0", startingAt: 0)
        guard let minor = Int64(paddedFraction) else { return nil }
        let (product, productOverflow) = major.multipliedReportingOverflow(by: 100)
        if productOverflow { return nil }
        let (total, totalOverflow) = product.addingReportingOverflow(minor)
        if totalOverflow || total > LedgerLimits.maxMinorAmount { return nil }
        if negative {
            let (signed, signedOverflow) = total.multipliedReportingOverflow(by: -1)
            if signedOverflow { return nil }
            return signed
        }
        return total
    }

    /// 编辑框里的金额，不带分组符。0 或负数留空，整数不补 `.00`。
    public static func minorToInput(_ amount: Int64) -> String {
        if amount <= 0 { return "" }
        let major = amount / 100
        let minor = Int(amount % 100)
        if minor == 0 { return String(major) }
        return "\(major).\(String(format: "%02d", minor))"
    }

    /// 金额只接受数字和一个小数点，小数最多两位，整数最多 10 位。
    public static func sanitizeAmountInput(_ raw: String) -> String {
        var major = ""
        var fraction: String?
        for char in raw {
            if char.isNumber {
                if fraction == nil {
                    if major == "0" { major = "" }
                    if major.count < majorDigits { major.append(char) }
                } else if let count = fraction?.count, count < decimalDigits {
                    fraction?.append(char)
                }
            } else if fraction == nil, char == "." || char == "," || char == "。" || char == "．" {
                fraction = ""
            }
        }
        if major.isEmpty, fraction == nil { return "" }
        if major.isEmpty { major = "0" }
        if let fraction {
            return "\(major).\(fraction)"
        }
        return major
    }

    /// 金额可以是一个数，也可以是若干个数相加。末尾加号表示还要再加一项。
    public static func sanitizeAmountExpression(_ raw: String) -> String {
        if raw.isEmpty { return "" }
        let normalized = raw.replacingOccurrences(of: "＋", with: "+")
        let pieces = normalized.split(separator: "+", omittingEmptySubsequences: false).map(String.init)
        if pieces.count == 1 { return sanitizeAmountInput(pieces[0]) }

        var terms: [String] = []
        let last = pieces.count - 1
        let trailing = normalized.hasSuffix("+")
        for index in pieces.indices {
            if terms.count >= maxTerms { break }
            let sanitized = sanitizeAmountInput(pieces[index])
            let committed = index != last || trailing
            let term = committed ? removingSuffix(".", from: sanitized) : sanitized
            if !term.isEmpty { terms.append(term) }
        }
        if terms.isEmpty { return "" }
        let body = terms.joined(separator: "+")
        if trailing, terms.count < maxTerms { return body + "+" }
        return body
    }

    /// 把表达式收成分。空表达式是 0。任一项无效或合计超过单笔上限时返回 nil。
    public static func evaluateAmountExpression(_ raw: String) -> Int64? {
        let sanitized = removingSuffix("+", from: sanitizeAmountExpression(raw))
        if sanitized.isEmpty { return 0 }
        var sum: Int64 = 0
        for term in sanitized.split(separator: "+", omittingEmptySubsequences: false) {
            guard let minor = parseMajor(String(term)), minor >= 0 else { return nil }
            let (next, overflow) = sum.addingReportingOverflow(minor)
            if overflow || next > LedgerLimits.maxMinorAmount { return nil }
            sum = next
        }
        return sum
    }

    /// 有加法时算出合计。没有加法时只做清洗。合计超出上限时返回 nil。
    public static func collapseAmountExpression(_ raw: String) -> String? {
        let sanitized = sanitizeAmountExpression(raw)
        if !sanitized.contains("+") { return sanitized }
        return amountExpressionTotal(sanitized)
    }

    /// 有加法时返回合计文本。没有加法，或合计超出上限时返回 nil。
    public static func amountExpressionTotal(_ raw: String) -> String? {
        let sanitized = sanitizeAmountExpression(raw)
        if !sanitized.contains("+") { return nil }
        guard let sum = evaluateAmountExpression(sanitized) else { return nil }
        return sum == 0 ? "0" : minorToInput(sum)
    }

    /// 展示用，加号两侧留空格。存储仍是不带空格的表达式。
    public static func formatAmountExpression(_ raw: String) -> String {
        if !raw.contains("+") { return raw }
        let trailing = raw.hasSuffix("+")
        let body = removingSuffix("+", from: raw)
            .split(separator: "+", omittingEmptySubsequences: false)
            .map(String.init)
            .joined(separator: " + ")
        return trailing ? body + " +" : body
    }

    private static let majorDigits = 10
    private static let decimalDigits = 2
    private static let maxTerms = 20

    private static func removingSuffix(_ suffix: String, from text: String) -> String {
        text.hasSuffix(suffix) ? String(text.dropLast(suffix.count)) : text
    }

    private static func groupedInteger(_ value: Int64, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 0
        formatter.minimumFractionDigits = 0
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}
