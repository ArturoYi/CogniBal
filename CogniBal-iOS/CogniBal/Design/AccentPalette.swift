import SwiftUI

struct AccentInk: Equatable {
    var primary: Color
    var onPrimary: Color
    var secondary: Color
}

enum ColorSchemePreference: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "浅色"
        case .dark: "暗色"
        }
    }

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

enum AccentStyle: String, CaseIterable, Identifiable {
    case warmCream = "WarmCream"
    case cream = "Cream"
    case neon = "Neon"
    case vitality = "Vitality"
    case lime = "Lime"
    case monochrome = "Monochrome"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .warmCream: "暖金"
        case .cream: "雾绿"
        case .neon: "霓虹紫"
        case .vitality: "活力橙"
        case .lime: "青柠"
        case .monochrome: "黑白"
        }
    }

    func ink(for colorScheme: ColorScheme) -> AccentInk {
        switch (self, colorScheme) {
        case (.warmCream, .light):
            AccentInk(primary: rgb(0xB88040), onPrimary: .white, secondary: rgb(0xE0B47D))
        case (.warmCream, .dark):
            AccentInk(primary: rgb(0xE0B47D), onPrimary: rgb(0x101216), secondary: rgb(0xF0D3B0))
        case (.cream, .light):
            AccentInk(primary: rgb(0x0D9488), onPrimary: .white, secondary: rgb(0x5EEAD4))
        case (.cream, .dark):
            AccentInk(primary: rgb(0x34D399), onPrimary: rgb(0x101216), secondary: rgb(0x6EE7B7))
        case (.neon, .light):
            AccentInk(primary: rgb(0x5B50EC), onPrimary: .white, secondary: rgb(0xA5B4FC))
        case (.neon, .dark):
            AccentInk(primary: rgb(0x818CF8), onPrimary: rgb(0x101216), secondary: rgb(0xA5B4FC))
        case (.vitality, .light):
            AccentInk(primary: rgb(0xEA580C), onPrimary: .white, secondary: rgb(0xFDBA74))
        case (.vitality, .dark):
            AccentInk(primary: rgb(0xFB923C), onPrimary: rgb(0x101216), secondary: rgb(0xFDBA74))
        case (.lime, .light):
            AccentInk(primary: rgb(0x65A30D), onPrimary: .white, secondary: rgb(0xBEF264))
        case (.lime, .dark):
            AccentInk(primary: rgb(0xA3E635), onPrimary: rgb(0x1A2E05), secondary: rgb(0xBEF264))
        case (.monochrome, .light):
            AccentInk(primary: rgb(0x1F2026), onPrimary: .white, secondary: rgb(0x98A2B3))
        case (.monochrome, .dark):
            AccentInk(primary: rgb(0xF4F6FA), onPrimary: rgb(0x101216), secondary: rgb(0x98A2B3))
        case (_, _):
            AccentInk(primary: rgb(0xB88040), onPrimary: .white, secondary: rgb(0xE0B47D))
        }
    }
}

enum CurrencyCode: String, CaseIterable, Identifiable {
    case CNY
    case USD
    case EUR
    case GBP

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .CNY: "¥"
        case .USD: "$"
        case .EUR: "€"
        case .GBP: "£"
        }
    }

    var title: String {
        switch self {
        case .CNY: "人民币 (¥)"
        case .USD: "美元 ($)"
        case .EUR: "欧元 (€)"
        case .GBP: "英镑 (£)"
        }
    }
}

struct AppPreferences: Equatable {
    var colorScheme: ColorSchemePreference
    var accent: AccentStyle
    var currency: CurrencyCode
    var budgetNotify: Bool
    var budgetHomeVisible: Bool
    var hideContentInBackground: Bool
    var acceptedLegalVersion: String
    var rememberedAccountId: Int64?

    static let legalVersion = "2026-11-09"

    private static let schemeKey = "cognibal.colorScheme"
    private static let accentKey = "cognibal.accent"
    private static let currencyKey = "key_currency"
    private static let budgetNotifyKey = "key_budget_notify"
    private static let budgetHomeKey = "key_budget_home_visible"
    private static let privacyKey = "key_hide_content_in_background"
    private static let legalKey = "key_accepted_legal_version"
    private static let accountKey = "key_selected_account_id"

    static func load(defaults: UserDefaults = .standard) -> AppPreferences {
        let scheme = ColorSchemePreference(rawValue: defaults.string(forKey: schemeKey) ?? "") ?? .light
        let accent = AccentStyle(rawValue: defaults.string(forKey: accentKey) ?? "") ?? .warmCream
        let currency = CurrencyCode(rawValue: defaults.string(forKey: currencyKey) ?? "") ?? .CNY
        let remembered = defaults.object(forKey: accountKey) as? Int64
            ?? (defaults.object(forKey: accountKey) as? Int).map(Int64.init)
        return AppPreferences(
            colorScheme: scheme,
            accent: accent,
            currency: currency,
            budgetNotify: defaults.object(forKey: budgetNotifyKey) as? Bool ?? false,
            budgetHomeVisible: defaults.object(forKey: budgetHomeKey) as? Bool ?? true,
            hideContentInBackground: defaults.object(forKey: privacyKey) as? Bool ?? true,
            acceptedLegalVersion: defaults.string(forKey: legalKey) ?? "",
            rememberedAccountId: remembered
        )
    }

    func save(defaults: UserDefaults = .standard) {
        defaults.set(colorScheme.rawValue, forKey: Self.schemeKey)
        defaults.set(accent.rawValue, forKey: Self.accentKey)
        defaults.set(currency.rawValue, forKey: Self.currencyKey)
        defaults.set(budgetNotify, forKey: Self.budgetNotifyKey)
        defaults.set(budgetHomeVisible, forKey: Self.budgetHomeKey)
        defaults.set(hideContentInBackground, forKey: Self.privacyKey)
        defaults.set(acceptedLegalVersion, forKey: Self.legalKey)
        if let rememberedAccountId {
            defaults.set(rememberedAccountId, forKey: Self.accountKey)
        } else {
            defaults.removeObject(forKey: Self.accountKey)
        }
    }
}

enum DefaultAccountName {
    static var current: String {
        let language = Locale.preferredLanguages.first ?? "en"
        if language.hasPrefix("zh-Hans") || language.hasPrefix("zh-CN") { return "默认账户" }
        if language.hasPrefix("zh-HK") { return "預設賬戶" }
        if language.hasPrefix("zh-Hant") || language.hasPrefix("zh-TW") { return "預設帳戶" }
        return "Default account"
    }
}

func rgb(_ hex: UInt32) -> Color {
    Color(
        red: Double((hex & 0xFF0000) >> 16) / 255,
        green: Double((hex & 0x00FF00) >> 8) / 255,
        blue: Double(hex & 0x0000FF) / 255
    )
}
