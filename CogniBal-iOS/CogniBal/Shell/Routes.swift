import CogniBalLedger
import Foundation

enum HomeTab: String, Hashable, CaseIterable, Identifiable {
    case bill
    case statistics
    case assets
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bill: "首页"
        case .statistics: "统计"
        case .assets: "资产"
        case .settings: "设置"
        }
    }

    var symbol: String {
        switch self {
        case .bill: "house"
        case .statistics: "chart.bar"
        case .assets: "wallet.pass"
        case .settings: "slider.horizontal.3"
        }
    }
}

enum BillRoute: Hashable {
    case history(Int64)
    case detail(Int64)
    case editor(Int64?)
    case budget
    case overview
}

enum StatsRoute: Hashable {
    case detail(Int64)
    case reports
    case overview
}

enum AssetRoute: Hashable {
    case editor(Int64?)
}

enum SettingsRoute: Hashable {
    case overview
    case reports
    case budget
    case backup
    case security
    case appearance
    case more
    case about
    case legal(LegalDocument)
}

enum LegalDocument: String, Hashable, CaseIterable, Identifiable {
    case terms
    case privacy
    case license

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terms: "用户协议"
        case .privacy: "隐私协议"
        case .license: "软件许可"
        }
    }

    var hint: String {
        switch self {
        case .terms: "使用账本前请阅读"
        case .privacy: "数据如何留在这台设备"
        case .license: "开源组件说明"
        }
    }
}

struct EntryRequest: Identifiable, Hashable {
    var id = UUID()
    var type: BillType
    var billId: Int64?
}

extension BillType {
    var entryTitle: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        case .transfer: "转账"
        }
    }
}
