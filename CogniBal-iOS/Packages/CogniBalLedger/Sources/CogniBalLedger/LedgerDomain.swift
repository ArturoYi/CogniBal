import Foundation

public enum LedgerReject: String, Equatable, Sendable {
    case blankName
    case nameTooLong
    case blankIcon
    case blankColor
    case remarkTooLong
    case invalidAmount
    case accountNotFound
    case accountDisabled
    case categoryNotFound
    case categoryDisabled
    case categoryTypeMismatch
    case categoryForbidden
    case sameTransferAccount
    case billNotFound
    case notTransfer
    case transferBroken
    case ambiguousTransfer
    case useTransferApi
    case budgetNotFound
    case budgetCategoryRequired
    case budgetCategoryMustBeExpense
    case budgetCategoryForbidden
    case budgetOverlap
    case invalidAlertPercent
    case invalidPeriod
    case invalidLimit
    case accountInUse
    case lastEnabledAccount
    case defaultAccountProtected
    case categoryInUse
    case balanceOverflow
}

public struct LedgerRejection: Error, Equatable, Sendable {
    public var reason: LedgerReject

    public init(_ reason: LedgerReject) {
        self.reason = reason
    }
}

public enum LedgerBackupError: Error, Equatable, Sendable {
    case format(String)
    case rejected(LedgerReject)
    case io(String)
}

public enum EntryKind: String, Equatable, Sendable {
    case expense
    case income

    var billType: BillType {
        switch self {
        case .expense: .expense
        case .income: .income
        }
    }

    var categoryType: CategoryType {
        switch self {
        case .expense: .expense
        case .income: .income
        }
    }
}

public struct EntryDraft: Equatable, Sendable {
    public var type: EntryKind
    public var amount: Int64
    public var categoryId: Int64
    public var accountId: Int64
    public var billTime: LedgerTimestamp
    public var remark: String?

    public init(
        type: EntryKind,
        amount: Int64,
        categoryId: Int64,
        accountId: Int64,
        billTime: LedgerTimestamp,
        remark: String?
    ) {
        self.type = type
        self.amount = amount
        self.categoryId = categoryId
        self.accountId = accountId
        self.billTime = billTime
        self.remark = remark
    }
}

public struct TransferDraft: Equatable, Sendable {
    public var amount: Int64
    public var fromAccountId: Int64
    public var toAccountId: Int64
    public var billTime: LedgerTimestamp
    public var remark: String?

    public init(
        amount: Int64,
        fromAccountId: Int64,
        toAccountId: Int64,
        billTime: LedgerTimestamp,
        remark: String?
    ) {
        self.amount = amount
        self.fromAccountId = fromAccountId
        self.toAccountId = toAccountId
        self.billTime = billTime
        self.remark = remark
    }
}

public struct AccountDraft: Equatable, Sendable {
    public var name: String
    public var icon: String
    public var color: String
    public var type: AccountType
    public var remark: String?

    public init(name: String, icon: String, color: String, type: AccountType, remark: String?) {
        self.name = name
        self.icon = icon
        self.color = color
        self.type = type
        self.remark = remark
    }
}

public struct LedgerAccount: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var name: String
    public var icon: String
    public var color: String
    public var type: AccountType
    public var balance: Int64
    public var isEnable: Bool
    public var remark: String?
    public var createTime: String
    public var updateTime: String
    public var isDefault: Bool

    public init(
        id: Int64,
        name: String,
        icon: String,
        color: String,
        type: AccountType,
        balance: Int64,
        isEnable: Bool,
        remark: String?,
        createTime: String,
        updateTime: String,
        isDefault: Bool
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.type = type
        self.balance = balance
        self.isEnable = isEnable
        self.remark = remark
        self.createTime = createTime
        self.updateTime = updateTime
        self.isDefault = isDefault
    }
}

public struct LedgerCategory: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var name: String
    public var icon: String
    public var color: String
    public var type: CategoryType
    public var sort: Int
    public var isEnable: Bool

    public init(
        id: Int64,
        name: String,
        icon: String,
        color: String,
        type: CategoryType,
        sort: Int,
        isEnable: Bool
    ) {
        self.id = id
        self.name = name
        self.icon = icon
        self.color = color
        self.type = type
        self.sort = sort
        self.isEnable = isEnable
    }
}

public struct LedgerBill: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var amount: Int64
    public var type: BillType
    public var categoryId: Int64?
    public var accountId: Int64
    public var billTime: String
    public var remark: String?
    public var createTime: String
    public var updateTime: String

    public init(
        id: Int64,
        amount: Int64,
        type: BillType,
        categoryId: Int64?,
        accountId: Int64,
        billTime: String,
        remark: String?,
        createTime: String,
        updateTime: String
    ) {
        self.id = id
        self.amount = amount
        self.type = type
        self.categoryId = categoryId
        self.accountId = accountId
        self.billTime = billTime
        self.remark = remark
        self.createTime = createTime
        self.updateTime = updateTime
    }

    public var balanceDelta: Int64 {
        switch type {
        case .expense: -amount
        case .income: amount
        case .transfer: amount
        }
    }
}

public struct LedgerBudget: Equatable, Sendable, Identifiable {
    public var id: Int64
    public var budgetType: BudgetType
    public var categoryId: Int64?
    public var limitAmount: Int64
    public var alertPercent: Int
    public var periodType: BudgetPeriodType
    public var cycleDay: Int?
    public var periodStart: String
    public var periodEnd: String
    public var isEnable: Bool
    public var remark: String?
    public var createTime: String
    public var updateTime: String

    public init(
        id: Int64,
        budgetType: BudgetType,
        categoryId: Int64?,
        limitAmount: Int64,
        alertPercent: Int,
        periodType: BudgetPeriodType,
        cycleDay: Int?,
        periodStart: String,
        periodEnd: String,
        isEnable: Bool,
        remark: String?,
        createTime: String,
        updateTime: String
    ) {
        self.id = id
        self.budgetType = budgetType
        self.categoryId = categoryId
        self.limitAmount = limitAmount
        self.alertPercent = alertPercent
        self.periodType = periodType
        self.cycleDay = cycleDay
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.isEnable = isEnable
        self.remark = remark
        self.createTime = createTime
        self.updateTime = updateTime
    }
}

public struct BudgetDraft: Equatable, Sendable {
    public var budgetType: BudgetType
    public var categoryId: Int64?
    public var limitAmount: Int64
    public var alertPercent: Int
    public var periodType: BudgetPeriodType
    public var cycleDay: Int?
    public var periodStart: LedgerTimestamp
    public var periodEnd: LedgerTimestamp
    public var remark: String?

    public init(
        budgetType: BudgetType,
        categoryId: Int64?,
        limitAmount: Int64,
        alertPercent: Int,
        periodType: BudgetPeriodType,
        cycleDay: Int? = nil,
        periodStart: LedgerTimestamp,
        periodEnd: LedgerTimestamp,
        remark: String?
    ) {
        self.budgetType = budgetType
        self.categoryId = categoryId
        self.limitAmount = limitAmount
        self.alertPercent = alertPercent
        self.periodType = periodType
        self.cycleDay = cycleDay
        self.periodStart = periodStart
        self.periodEnd = periodEnd
        self.remark = remark
    }
}

public enum BudgetLevel: String, Equatable, Sendable {
    case normal
    case near
    case over
}

public struct BudgetImpact: Equatable, Sendable {
    public var budget: LedgerBudget
    public var spentBefore: Int64
    public var addedAmount: Int64

    public var spentAfter: Int64 {
        let (sum, overflow) = spentBefore.addingReportingOverflow(addedAmount)
        return overflow ? Int64.max : sum
    }

    public var levelAfter: BudgetLevel {
        LedgerMath.budgetLevel(spent: spentAfter, limit: budget.limitAmount, percent: budget.alertPercent)
    }
}

public struct LedgerSnapshot: Equatable, Sendable {
    public var accounts: [LedgerAccount]
    public var categories: [LedgerCategory]
    public var bills: [LedgerBill]
    public var budgets: [LedgerBudget]
    public var spentByBudgetId: [Int64: Int64]
    public var currencyCode: String?
    public var entryCount: Int
    public var earliestCreateTime: String?

    public init(
        accounts: [LedgerAccount] = [],
        categories: [LedgerCategory] = [],
        bills: [LedgerBill] = [],
        budgets: [LedgerBudget] = [],
        spentByBudgetId: [Int64: Int64] = [:],
        currencyCode: String? = nil,
        entryCount: Int = 0,
        earliestCreateTime: String? = nil
    ) {
        self.accounts = accounts
        self.categories = categories
        self.bills = bills
        self.budgets = budgets
        self.spentByBudgetId = spentByBudgetId
        self.currencyCode = currencyCode
        self.entryCount = entryCount
        self.earliestCreateTime = earliestCreateTime
    }

    public static let empty = LedgerSnapshot()
}

public struct AssetSnapshot: Equatable, Sendable {
    public var net: Int64
    public var netOverflow: Bool
    public var assets: Int64
    public var assetsOverflow: Bool
    public var liabilities: Int64
    public var liabilitiesOverflow: Bool
    public var assetAccounts: [LedgerAccount]
    public var liabilityAccounts: [LedgerAccount]
}

enum LedgerText {
    static func requireName(_ raw: String) throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { throw LedgerRejection(.blankName) }
        if name.utf16.count > LedgerLimits.name { throw LedgerRejection(.nameTooLong) }
        return name
    }

    static func requireIcon(_ raw: String) throws -> String {
        try requireToken(raw, blank: .blankIcon)
    }

    static func requireColor(_ raw: String) throws -> String {
        try requireToken(raw, blank: .blankColor)
    }

    static func cleanRemark(_ raw: String?) throws -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.utf16.count > LedgerLimits.remark { throw LedgerRejection(.remarkTooLong) }
        return trimmed
    }

    static func requirePositiveAmount(_ amount: Int64) throws {
        if amount <= 0 || amount > LedgerLimits.maxMinorAmount {
            throw LedgerRejection(.invalidAmount)
        }
    }

    private static func requireToken(_ raw: String, blank: LedgerReject) throws -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value.utf16.count > LedgerLimits.token {
            throw LedgerRejection(blank)
        }
        return value
    }
}

public enum LedgerMath {
    public static let defaultAlertPercent = 80
    public static let minAlertPercent = 50
    public static let maxAlertPercent = 100
    public static let ledgerStateRowId: Int64 = 1

    public static func alertPercentAllowed(_ percent: Int) -> Bool {
        (minAlertPercent...maxAlertPercent).contains(percent)
    }

    public static func adding(_ left: Int64, _ right: Int64) -> Int64? {
        let (sum, overflow) = left.addingReportingOverflow(right)
        return overflow ? nil : sum
    }

    public static func negating(_ value: Int64) -> Int64? {
        let (result, overflow) = value.multipliedReportingOverflow(by: -1)
        return overflow ? nil : result
    }

    public static func sum(_ amounts: [Int64]) -> (Int64, overflow: Bool) {
        var total: Int64 = 0
        for amount in amounts {
            guard let next = adding(total, amount) else { return (0, true) }
            total = next
        }
        return (total, false)
    }

    public static func balance(income: Int64, expense: Int64) -> (Int64, overflow: Bool) {
        let (result, overflow) = income.subtractingReportingOverflow(expense)
        return overflow ? (0, true) : (result, false)
    }

    public static func overlaps(start: String, end: String, otherStart: String, otherEnd: String) -> Bool {
        start < otherEnd && otherStart < end
    }

    public static func contains(start: String, end: String, moment: String) -> Bool {
        moment >= start && moment < end
    }

    public static func sameDimension(
        _ type: BudgetType,
        _ categoryId: Int64?,
        _ otherType: BudgetType,
        _ otherCategoryId: Int64?
    ) -> Bool {
        type == otherType && categoryId == otherCategoryId
    }

    public static func isOver(spent: Int64, limit: Int64) -> Bool {
        limit > 0 && spent >= limit
    }

    public static func isNear(spent: Int64, limit: Int64, percent: Int) -> Bool {
        guard alertPercentAllowed(percent), limit > 0, spent > 0, !isOver(spent: spent, limit: limit) else {
            return false
        }
        return Decimal(spent) * 100 >= Decimal(limit) * Decimal(percent)
    }

    public static func budgetLevel(spent: Int64, limit: Int64, percent: Int) -> BudgetLevel {
        if isOver(spent: spent, limit: limit) { return .over }
        if isNear(spent: spent, limit: limit, percent: percent) { return .near }
        return .normal
    }

    public static func progress(spent: Int64, limit: Int64) -> Double {
        if limit <= 0 || spent <= 0 { return 0 }
        if spent >= limit { return 1 }
        var value = Decimal(spent) / Decimal(limit)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 4, .down)
        return NSDecimalNumber(decimal: rounded).doubleValue
    }

    public static func isLiability(_ account: LedgerAccount) -> Bool {
        account.type == .creditCard && account.balance < 0
    }

    public static func assetSnapshot(_ accounts: [LedgerAccount]) -> AssetSnapshot {
        let ordered = accounts.sorted { left, right in
            if left.isEnable != right.isEnable { return left.isEnable && !right.isEnable }
            return left.id < right.id
        }
        let assetAccounts = ordered.filter { !isLiability($0) }
        let liabilityAccounts = ordered.filter(isLiability)
        let net = sum(ordered.map(\.balance))
        let assets = sum(assetAccounts.map(\.balance))
        var liabilityAmounts: [Int64] = []
        var liabilityOverflow = false
        for account in liabilityAccounts {
            guard let debt = negating(account.balance) else {
                liabilityOverflow = true
                liabilityAmounts = []
                break
            }
            liabilityAmounts.append(debt)
        }
        let liabilities = liabilityOverflow ? (0, true) : sum(liabilityAmounts)
        return AssetSnapshot(
            net: net.0,
            netOverflow: net.1,
            assets: assets.0,
            assetsOverflow: assets.1,
            liabilities: liabilities.0,
            liabilitiesOverflow: liabilities.1,
            assetAccounts: assetAccounts,
            liabilityAccounts: liabilityAccounts
        )
    }

    public static func convertMinor(_ amount: Int64, rate: Decimal) throws -> Int64 {
        if amount == 0 { return 0 }
        guard rate > 0 else { throw LedgerRejection(.invalidAmount) }
        var value = Decimal(amount) * rate
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 0, .plain)
        let number = NSDecimalNumber(decimal: rounded)
        if number.compare(NSDecimalNumber(value: Int64.max)) == .orderedDescending
            || number.compare(NSDecimalNumber(value: Int64.min)) == .orderedAscending {
            throw LedgerRejection(.balanceOverflow)
        }
        return number.int64Value
    }
}

public enum LedgerPeriods {
    public static let calendarMonthDay = 1

    public static func around(
        _ type: BudgetPeriodType,
        anchor: LedgerTimestamp,
        timeZone: TimeZone = .current
    ) -> (start: LedgerTimestamp, end: LedgerTimestamp) {
        switch type {
        case .month:
            return monthContaining(cycleDay: calendarMonthDay, anchor: anchor, timeZone: timeZone)
        case .week:
            let start = addingDays(monday(onOrBefore: anchor, timeZone: timeZone), 0, timeZone: timeZone)
            return (startOfDay(start, timeZone: timeZone), startOfDay(addingDays(start, 7, timeZone: timeZone), timeZone: timeZone))
        case .quarter:
            let firstMonth = ((anchor.month - 1) / 3) * 3 + 1
            let start = LedgerTimestamp(
                year: anchor.year, month: firstMonth, day: 1,
                hour: 0, minute: 0, second: 0, millisecond: 0
            )
            return (start, startOfDay(addingMonths(start, 3, timeZone: timeZone), timeZone: timeZone))
        case .year:
            let start = LedgerTimestamp(
                year: anchor.year, month: 1, day: 1,
                hour: 0, minute: 0, second: 0, millisecond: 0
            )
            return (start, startOfDay(addingMonths(start, 12, timeZone: timeZone), timeZone: timeZone))
        }
    }

    public static func monthContaining(
        cycleDay: Int,
        anchor: LedgerTimestamp,
        timeZone: TimeZone = .current
    ) -> (start: LedgerTimestamp, end: LedgerTimestamp) {
        let thisStart = onDay(year: anchor.year, month: anchor.month, cycleDay: cycleDay, timeZone: timeZone)
        let start = anchor.text >= thisStart.text
            ? thisStart
            : onDay(year: anchor.month == 1 ? anchor.year - 1 : anchor.year,
                    month: anchor.month == 1 ? 12 : anchor.month - 1,
                    cycleDay: cycleDay,
                    timeZone: timeZone)
        let end = onDay(
            year: start.month == 12 ? start.year + 1 : start.year,
            month: start.month == 12 ? 1 : start.month + 1,
            cycleDay: cycleDay,
            timeZone: timeZone
        )
        return (start, end)
    }

    public static func startOfDay(_ stamp: LedgerTimestamp, timeZone: TimeZone = .current) -> LedgerTimestamp {
        LedgerTimestamp(
            year: stamp.year, month: stamp.month, day: stamp.day,
            hour: 0, minute: 0, second: 0, millisecond: 0
        )
    }

    public static func dayRange(_ stamp: LedgerTimestamp, timeZone: TimeZone = .current) -> (start: LedgerTimestamp, end: LedgerTimestamp) {
        let start = startOfDay(stamp, timeZone: timeZone)
        return (start, startOfDay(addingDays(start, 1, timeZone: timeZone), timeZone: timeZone))
    }

    public static func monthRange(year: Int, month: Int, timeZone: TimeZone = .current) -> (start: LedgerTimestamp, end: LedgerTimestamp) {
        let start = LedgerTimestamp(year: year, month: month, day: 1, hour: 0, minute: 0, second: 0, millisecond: 0)
        return (start, startOfDay(addingMonths(start, 1, timeZone: timeZone), timeZone: timeZone))
    }

    private static func onDay(year: Int, month: Int, cycleDay: Int, timeZone: TimeZone) -> LedgerTimestamp {
        let length = daysInMonth(year: year, month: month, timeZone: timeZone)
        let day = min(max(cycleDay, 1), length)
        return LedgerTimestamp(year: year, month: month, day: day, hour: 0, minute: 0, second: 0, millisecond: 0)
    }

    private static func monday(onOrBefore stamp: LedgerTimestamp, timeZone: TimeZone) -> LedgerTimestamp {
        let calendar = gregorian(timeZone)
        let date = date(from: stamp, calendar: calendar) ?? Date()
        let weekday = calendar.component(.weekday, from: date)
        let distance = (weekday + 5) % 7
        return addingDays(startOfDay(stamp, timeZone: timeZone), -distance, timeZone: timeZone)
    }

    public static func addingDays(_ stamp: LedgerTimestamp, _ days: Int, timeZone: TimeZone) -> LedgerTimestamp {
        shift(stamp, .day, days, timeZone: timeZone)
    }

    private static func addingMonths(_ stamp: LedgerTimestamp, _ months: Int, timeZone: TimeZone) -> LedgerTimestamp {
        shift(stamp, .month, months, timeZone: timeZone)
    }

    private static func shift(
        _ stamp: LedgerTimestamp,
        _ component: Calendar.Component,
        _ value: Int,
        timeZone: TimeZone
    ) -> LedgerTimestamp {
        let calendar = gregorian(timeZone)
        let date = date(from: stamp, calendar: calendar) ?? Date()
        let next = calendar.date(byAdding: component, value: value, to: date) ?? date
        return LedgerTimestamp.now(timeZone: timeZone, date: next)
    }

    private static func daysInMonth(year: Int, month: Int, timeZone: TimeZone) -> Int {
        let calendar = gregorian(timeZone)
        let start = LedgerTimestamp(year: year, month: month, day: 1, hour: 0, minute: 0, second: 0, millisecond: 0)
        let date = date(from: start, calendar: calendar) ?? Date()
        return calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    private static func gregorian(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }

    private static func date(from stamp: LedgerTimestamp, calendar: Calendar) -> Date? {
        calendar.date(from: DateComponents(
            calendar: calendar,
            timeZone: calendar.timeZone,
            year: stamp.year,
            month: stamp.month,
            day: stamp.day,
            hour: stamp.hour,
            minute: stamp.minute,
            second: stamp.second
        ))
    }
}

enum DefaultCategories {
    struct Spec {
        var name: String
        var icon: String
        var color: String
    }

    static let legacyIncomeFinance = "理财"
    static let newCategoryColor = "#FFA3A3A3"

    static let expenseSpecs: [Spec] = [
        Spec(name: "餐饮", icon: "restaurant", color: "#FFF03E3E"),
        Spec(name: "交通", icon: "directions_bus", color: "#FF0CA678"),
        Spec(name: "购物", icon: "shopping_bag", color: "#FFFD7E14"),
        Spec(name: "居住", icon: "home", color: "#FF228BE6"),
        Spec(name: "娱乐", icon: "movie", color: "#FFBE4BDB"),
        Spec(name: "医疗", icon: "medical_services", color: "#FF1098AD"),
        Spec(name: "教育", icon: "school", color: "#FF495057"),
        Spec(name: "社交", icon: "groups", color: "#FFE64980"),
        Spec(name: "通讯", icon: "chat", color: "#FF4C6EF5"),
        Spec(name: "宠物", icon: "pets", color: "#FF82C91E"),
        Spec(name: "债务", icon: "credit_card", color: "#FFD9480F"),
        Spec(name: "借款", icon: "account_balance_wallet", color: "#FFF59F00"),
        Spec(name: "金融", icon: "account_balance", color: "#FF7950F2"),
        Spec(name: "孩子", icon: "child_care", color: "#FF74C0FC"),
        Spec(name: "长辈", icon: "elderly", color: "#FF862E9C"),
        Spec(name: "其他", icon: "more_horiz", color: "#FF868E96"),
    ]

    static let incomeSpecs: [Spec] = [
        Spec(name: "工资", icon: "payments", color: "#FF0CA678"),
        Spec(name: "奖金", icon: "emoji_events", color: "#FFFD7E14"),
        Spec(name: "金融", icon: "account_balance", color: "#FF7950F2"),
        Spec(name: "副业", icon: "work", color: "#FF228BE6"),
        Spec(name: "补贴", icon: "volunteer_activism", color: "#FF15AABF"),
        Spec(name: "红包", icon: "redeem", color: "#FFE64980"),
        Spec(name: "孩子", icon: "child_care", color: "#FF74C0FC"),
        Spec(name: "长辈", icon: "elderly", color: "#FF862E9C"),
        Spec(name: "其他", icon: "more_horiz", color: "#FF868E96"),
    ]

    static func templates(_ type: CategoryType) -> [(name: String, icon: String, color: String, sort: Int)] {
        let specs = type == .expense ? expenseSpecs : incomeSpecs
        return specs.enumerated().map { index, spec in
            (spec.name, spec.icon, spec.color, index)
        }
    }

    static func isIntroduced(_ category: LedgerCategory) -> Bool {
        let names: [(CategoryType, String)] = [
            (.expense, "社交"), (.expense, "通讯"), (.expense, "宠物"),
            (.expense, "债务"), (.expense, "借款"), (.expense, "金融"),
            (.income, "金融"), (.income, "副业"), (.income, "补贴"), (.income, "红包"),
        ]
        return names.contains { $0.0 == category.type && $0.1 == category.name }
    }

    static func isFamily(_ category: LedgerCategory) -> Bool {
        (category.name == "孩子" || category.name == "长辈")
            && (category.type == .expense || category.type == .income)
    }
}
