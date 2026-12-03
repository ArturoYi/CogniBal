import CogniBalLedger
import Combine
import Foundation
import SwiftUI
import UserNotifications

enum LaunchPhase: Equatable {
    case booting
    case consent
    case preparing
    case ready
    case failed(String)
}

@MainActor
final class AppModel: ObservableObject {
    @Published var preferences: AppPreferences {
        didSet {
            if persistsPreferences {
                preferences.save()
            }
        }
    }

    @Published var phase: LaunchPhase = .booting
    @Published var snapshot = LedgerSnapshot.empty
    @Published var amountsHidden = false
    @Published var notice: String?
    @Published var converting = false

    private(set) var store: LedgerStore?
    private let persistsPreferences: Bool
    private var preparing = false

    init() {
        persistsPreferences = true
        preferences = AppPreferences.load()
    }

    init(preview database: LedgerDatabase) {
        persistsPreferences = false
        preferences = AppPreferences(
            colorScheme: .dark,
            accent: .warmCream,
            currency: .CNY,
            budgetNotify: false,
            budgetHomeVisible: true,
            hideContentInBackground: true,
            acceptedLegalVersion: AppPreferences.legalVersion,
            rememberedAccountId: nil
        )
        let store = LedgerStore(database: database)
        try? store.prepareForLaunch(defaultAccountName: "默认账户", rememberedAccountId: nil)
        self.store = store
        snapshot = (try? store.loadSnapshot()) ?? .empty
        phase = .ready
    }

    func start() async {
        if preferences.acceptedLegalVersion == AppPreferences.legalVersion {
            await prepareLedger()
        } else if phase != .consent {
            phase = .consent
        }
    }

    func acceptLegal() async {
        preferences.acceptedLegalVersion = AppPreferences.legalVersion
        await prepareLedger()
    }

    func prepareLedger() async {
        if preparing || phase == .ready { return }
        preparing = true
        defer { preparing = false }
        phase = .preparing
        await Task.yield()
        do {
            let database = try LedgerDatabase.open(at: try LedgerPaths.databaseURL())
            let store = LedgerStore(database: database)
            let remembered = preferences.rememberedAccountId
            try store.prepareForLaunch(
                defaultAccountName: DefaultAccountName.current,
                rememberedAccountId: remembered
            )
            if preferences.rememberedAccountId != nil {
                preferences.rememberedAccountId = nil
            }
            if let stored = try store.storedCurrencyCode(),
               let currency = CurrencyCode(rawValue: stored),
               currency != preferences.currency {
                preferences.currency = currency
            }
            snapshot = try store.loadSnapshot()
            self.store = store
            phase = .ready
        } catch let error as LedgerStoreError {
            phase = .failed(error.alertMessage)
        } catch {
            phase = .failed("账本暂时打不开，可以再试一次。")
        }
    }

    func refresh() {
        guard let store else { return }
        do {
            try store.ensureCurrentBudgets()
            snapshot = try store.loadSnapshot()
        } catch let error as LedgerRejection {
            notice = error.reason.hint
        } catch {
            notice = "账本没有刷新。"
        }
    }

    func perform(_ body: (LedgerStore) throws -> Void) {
        guard let store else { return }
        do {
            try body(store)
            snapshot = try store.loadSnapshot()
        } catch let error as LedgerRejection {
            notice = error.reason.hint
        } catch let error as LedgerBackupError {
            notice = error.hint
        } catch {
            notice = "这次没有完成，账本没有改动。"
        }
    }

    func convertCurrency(rate: Decimal, code: CurrencyCode) async {
        guard let store else { return }
        converting = true
        let started = Date()
        do {
            try store.convertCurrency(rate: rate, code: code.rawValue)
            preferences.currency = code
            snapshot = try store.loadSnapshot()
        } catch let error as LedgerRejection {
            notice = error.reason == .balanceOverflow
                ? "有金额换算后超出范围，这次没有改动任何数据。"
                : error.reason.hint
        } catch {
            notice = "货币换算没有完成，这次没有改动任何数据。"
        }
        let elapsed = Date().timeIntervalSince(started)
        if elapsed < 1.5 {
            try? await Task.sleep(nanoseconds: UInt64((1.5 - elapsed) * 1_000_000_000))
        }
        converting = false
    }

    func notifyBudget(_ impacts: [BudgetImpact], names: [Int64: String]) {
        guard preferences.budgetNotify else { return }
        let reached = impacts.filter { $0.levelAfter != .normal }
        guard !reached.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "预算"
        content.body = reached.map { impact in
            let name = impact.budget.categoryId.flatMap { names[$0] } ?? "总预算"
            return impact.levelAfter == .over ? "\(name)已经用完" : "\(name)接近上限"
        }.joined(separator: "，")
        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request)
    }

    static var preview: AppModel {
        do {
            return AppModel(preview: try LedgerDatabase.openInMemory())
        } catch {
            preconditionFailure("预览账本没有打开: \(error)")
        }
    }
}

extension LedgerStoreError {
    var alertMessage: String {
        switch self {
        case .newerSchema:
            "这份账本是更新版本写下的，当前应用还打不开。"
        case .unversioned:
            "账本文件没有版本号。"
        case .incomplete:
            "账本文件不完整。"
        case .io:
            "账本文件暂时读不了。"
        }
    }
}

extension LedgerReject {
    var hint: String {
        switch self {
        case .blankName: "名称不能为空。"
        case .nameTooLong: "名称太长了。"
        case .blankIcon, .blankColor: "图标或颜色没有选好。"
        case .remarkTooLong: "备注太长了。"
        case .invalidAmount: "请输入有效金额。"
        case .accountNotFound: "找不到这个账户。"
        case .accountDisabled: "这个账户已停用。"
        case .categoryNotFound: "找不到这个分类。"
        case .categoryDisabled: "这个分类已停用。"
        case .categoryTypeMismatch: "分类和收支类型对不上。"
        case .categoryForbidden: "转账不使用分类。"
        case .sameTransferAccount: "转出和转入不能是同一个账户。"
        case .billNotFound: "找不到这笔账。"
        case .notTransfer, .useTransferApi, .transferBroken, .ambiguousTransfer:
            "这笔转账不完整，没有改动。"
        case .budgetNotFound: "找不到这条预算。"
        case .budgetCategoryRequired, .budgetCategoryMustBeExpense, .budgetCategoryForbidden:
            "预算范围不对。"
        case .budgetOverlap: "同一范围里已经有相交的预算。"
        case .invalidAlertPercent: "预警线要在 50 到 100 之间。"
        case .invalidPeriod: "预算周期不对。"
        case .invalidLimit: "预算金额不对。"
        case .accountInUse: "这个账户还有账单，只能停用。"
        case .lastEnabledAccount: "至少要留一个可用账户。"
        case .defaultAccountProtected: "当前账户不能删除。"
        case .categoryInUse: "这个分类还在使用。"
        case .balanceOverflow: "金额超出范围，这次没有改动。"
        }
    }
}

extension LedgerBackupError {
    var hint: String {
        switch self {
        case .format: "这份备份无法读取，账本没有改动。"
        case .rejected: "备份里的账本不完整，没有导入。"
        case .io: "没能完成，请再试一次。"
        }
    }
}
