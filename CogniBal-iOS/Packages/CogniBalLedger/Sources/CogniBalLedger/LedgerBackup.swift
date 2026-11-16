import Foundation
import GRDB

struct LedgerBackupRecords: Equatable {
    var exportedAt: String
    var accounts: [AccountRecord]
    var categories: [CategoryRecord]
    var bills: [BillRecord]
    var budgets: [BudgetRecord]
}

struct AccountRecord: Equatable {
    var id: Int64
    var name: String
    var icon: String
    var color: String
    var type: Int
    var balance: Int64
    var isEnable: Bool
    var isDefault: Bool
    var remark: String?
    var createTime: String
    var updateTime: String
}

struct CategoryRecord: Equatable {
    var id: Int64
    var name: String
    var icon: String
    var color: String
    var type: Int
    var sort: Int
    var isEnable: Bool
}

struct BillRecord: Equatable {
    var id: Int64
    var amount: Int64
    var type: Int
    var categoryId: Int64?
    var accountId: Int64
    var billTime: String
    var remark: String?
    var createTime: String
    var updateTime: String
}

struct BudgetRecord: Equatable {
    var id: Int64
    var budgetType: Int
    var categoryId: Int64?
    var limitAmount: Int64
    var alertPercent: Int
    var periodType: Int
    var cycleDay: Int?
    var periodStart: String
    var periodEnd: String
    var isEnable: Bool
    var remark: String?
    var createTime: String
    var updateTime: String
}

func arguments(_ values: [(any DatabaseValueConvertible)?]) -> StatementArguments {
    StatementArguments(values)
}

enum LedgerBackupCodec {
    static let format = 1
    static let maxBytes = 32 * 1024 * 1024

    static func encode(_ records: LedgerBackupRecords) throws -> Data {
        let object: [String: Any] = [
            "format": format,
            "exportedAt": records.exportedAt,
            "accounts": records.accounts.map(accountJSON),
            "categories": records.categories.map(categoryJSON),
            "bills": records.bills.map(billJSON),
            "budgets": records.budgets.map(budgetJSON),
        ]
        guard JSONSerialization.isValidJSONObject(object) else {
            throw LedgerBackupError.format("JSON 无法生成")
        }
        return try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    }

    static func decode(_ data: Data) throws -> LedgerBackupRecords {
        if data.count > maxBytes { throw LedgerBackupError.format("备份文件过大") }
        let object: Any
        do {
            object = try JSONSerialization.jsonObject(with: data)
        } catch {
            throw LedgerBackupError.format("JSON 无法解析")
        }
        guard let root = object as? [String: Any] else {
            throw LedgerBackupError.format("JSON 无法解析")
        }
        try rejectUnknown(root, allowed: ["format", "exportedAt", "accounts", "categories", "bills", "budgets"], label: "备份")
        guard let formatValue = root["format"] as? Int, formatValue == format else {
            throw LedgerBackupError.format("不认识的备份格式 \(root["format"] ?? "")")
        }
        guard let exportedAt = root["exportedAt"] as? String else {
            throw LedgerBackupError.format("时间格式不对")
        }
        _ = try time(exportedAt)
        return LedgerBackupRecords(
            exportedAt: exportedAt,
            accounts: try array(root, "accounts").map(account),
            categories: try array(root, "categories").map(category),
            bills: try array(root, "bills").map(bill),
            budgets: try array(root, "budgets").map(budget)
        )
    }

    static func validate(_ records: LedgerBackupRecords) throws {
        let accounts = withSingleDefault(records.accounts)
        try requireUnique(accounts.map(\.id), "账户")
        try requireUnique(records.categories.map(\.id), "分类")
        try requireUnique(records.bills.map(\.id), "账单")
        try requireUnique(records.budgets.map(\.id), "预算")
        let accountIds = Set(accounts.map(\.id))
        let categories = Dictionary(uniqueKeysWithValues: records.categories.map { ($0.id, $0) })
        for bill in records.bills {
            if !accountIds.contains(bill.accountId) { throw LedgerBackupError.rejected(.accountNotFound) }
            switch bill.type {
            case Int(BillType.expense.rawValue), Int(BillType.income.rawValue):
                if bill.amount <= 0 { throw LedgerBackupError.rejected(.invalidAmount) }
                guard let categoryId = bill.categoryId, let category = categories[categoryId] else {
                    throw LedgerBackupError.rejected(.categoryNotFound)
                }
                let expected = bill.type == BillType.expense.rawValue ? CategoryType.expense.rawValue : CategoryType.income.rawValue
                if category.type != Int(expected) { throw LedgerBackupError.rejected(.categoryTypeMismatch) }
            case Int(BillType.transfer.rawValue):
                if bill.categoryId != nil { throw LedgerBackupError.rejected(.categoryForbidden) }
                if bill.amount == 0 { throw LedgerBackupError.rejected(.invalidAmount) }
            default:
                throw LedgerBackupError.format("未知的账单类型")
            }
            _ = try time(bill.billTime)
            _ = try time(bill.createTime)
            _ = try time(bill.updateTime)
        }
        try validateTransfers(records.bills)
        var enabled: [BudgetRecord] = []
        for budget in records.budgets {
            if budget.periodEnd <= budget.periodStart { throw LedgerBackupError.rejected(.invalidPeriod) }
            if budget.limitAmount <= 0 { throw LedgerBackupError.rejected(.invalidLimit) }
            if !LedgerMath.alertPercentAllowed(budget.alertPercent) {
                throw LedgerBackupError.rejected(.invalidAlertPercent)
            }
            if let cycleDay = budget.cycleDay, budget.periodType != Int(BudgetPeriodType.month.rawValue) || !(1...31).contains(cycleDay) {
                throw LedgerBackupError.rejected(.invalidPeriod)
            }
            switch budget.budgetType {
            case Int(BudgetType.global.rawValue):
                if budget.categoryId != nil { throw LedgerBackupError.rejected(.budgetCategoryForbidden) }
            case Int(BudgetType.category.rawValue):
                guard let categoryId = budget.categoryId, let category = categories[categoryId] else {
                    throw LedgerBackupError.rejected(.categoryNotFound)
                }
                if category.type != Int(CategoryType.expense.rawValue) {
                    throw LedgerBackupError.rejected(.budgetCategoryMustBeExpense)
                }
            default:
                throw LedgerBackupError.format("未知的预算类型")
            }
            _ = try time(budget.periodStart)
            _ = try time(budget.periodEnd)
            if budget.isEnable { enabled.append(budget) }
        }
        for index in enabled.indices {
            for other in enabled.index(after: index)..<enabled.endIndex {
                let left = enabled[index]
                let right = enabled[other]
                let same = left.budgetType == right.budgetType && left.categoryId == right.categoryId
                let overlap = LedgerMath.overlaps(
                    start: left.periodStart,
                    end: left.periodEnd,
                    otherStart: right.periodStart,
                    otherEnd: right.periodEnd
                )
                if same && overlap { throw LedgerBackupError.rejected(.budgetOverlap) }
            }
        }
        for account in accounts {
            if AccountType(rawValue: Int64(account.type)) == nil { throw LedgerBackupError.format("未知的账户类型") }
            _ = try time(account.createTime)
            _ = try time(account.updateTime)
        }
        for category in records.categories where CategoryType(rawValue: Int64(category.type)) == nil {
            throw LedgerBackupError.format("未知的分类类型")
        }
    }

    static func withSingleDefault(_ accounts: [AccountRecord]) -> [AccountRecord] {
        guard !accounts.isEmpty else { return accounts }
        let chosen = accounts.first { $0.isDefault }?.id
            ?? accounts.first { $0.isEnable }?.id
            ?? accounts[0].id
        return accounts.map { account in
            var copy = account
            copy.isDefault = account.id == chosen
            return copy
        }
    }

    private static func validateTransfers(_ bills: [BillRecord]) throws {
        let groups = Dictionary(grouping: bills.filter { $0.type == Int(BillType.transfer.rawValue) }, by: \.createTime)
        for group in groups.values {
            if group.count != 2 {
                throw LedgerBackupError.rejected(group.count > 2 ? .ambiguousTransfer : .transferBroken)
            }
            let first = group[0]
            let second = group[1]
            if first.amount == Int64.min || second.amount == Int64.min {
                throw LedgerBackupError.rejected(.invalidAmount)
            }
            let paired = first.amount == -second.amount && first.amount != 0 && first.accountId != second.accountId
            if !paired { throw LedgerBackupError.rejected(.transferBroken) }
        }
    }

    private static func requireUnique(_ ids: [Int64], _ label: String) throws {
        if ids.contains(where: { $0 <= 0 }) { throw LedgerBackupError.format("\(label) id 必须大于 0") }
        if Set(ids).count != ids.count { throw LedgerBackupError.format("\(label) id 重复") }
    }

    private static func time(_ value: String) throws -> LedgerTimestamp {
        do {
            return try LedgerTimestamp.parse(value)
        } catch {
            throw LedgerBackupError.format("时间格式不对")
        }
    }

    private static func array(_ root: [String: Any], _ key: String) throws -> [[String: Any]] {
        guard let value = root[key] as? [[String: Any]] else {
            throw LedgerBackupError.format("JSON 无法解析")
        }
        return value
    }

    private static func rejectUnknown(_ object: [String: Any], allowed: Set<String>, label: String) throws {
        if let extra = object.keys.first(where: { !allowed.contains($0) }) {
            throw LedgerBackupError.format("\(label)含有无法识别的字段 \(extra)")
        }
    }

    private static func account(_ object: [String: Any]) throws -> AccountRecord {
        try rejectUnknown(
            object,
            allowed: ["id", "name", "icon", "color", "type", "balance", "isEnable", "isDefault", "remark", "createTime", "updateTime"],
            label: "账户"
        )
        return AccountRecord(
            id: try int64(object, "id"),
            name: try string(object, "name"),
            icon: try string(object, "icon"),
            color: try string(object, "color"),
            type: try int(object, "type"),
            balance: try int64(object, "balance"),
            isEnable: try bool(object, "isEnable"),
            isDefault: (object["isDefault"] as? Bool) ?? false,
            remark: object["remark"] as? String,
            createTime: try string(object, "createTime"),
            updateTime: try string(object, "updateTime")
        )
    }

    private static func category(_ object: [String: Any]) throws -> CategoryRecord {
        try rejectUnknown(
            object,
            allowed: ["id", "name", "icon", "color", "type", "sort", "isEnable"],
            label: "分类"
        )
        return CategoryRecord(
            id: try int64(object, "id"),
            name: try string(object, "name"),
            icon: try string(object, "icon"),
            color: try string(object, "color"),
            type: try int(object, "type"),
            sort: try int(object, "sort"),
            isEnable: try bool(object, "isEnable")
        )
    }

    private static func bill(_ object: [String: Any]) throws -> BillRecord {
        try rejectUnknown(
            object,
            allowed: ["id", "amount", "type", "categoryId", "accountId", "billTime", "remark", "createTime", "updateTime"],
            label: "账单"
        )
        return BillRecord(
            id: try int64(object, "id"),
            amount: try int64(object, "amount"),
            type: try int(object, "type"),
            categoryId: optionalInt64(object, "categoryId"),
            accountId: try int64(object, "accountId"),
            billTime: try string(object, "billTime"),
            remark: object["remark"] as? String,
            createTime: try string(object, "createTime"),
            updateTime: try string(object, "updateTime")
        )
    }

    private static func budget(_ object: [String: Any]) throws -> BudgetRecord {
        try rejectUnknown(
            object,
            allowed: [
                "id", "budgetType", "categoryId", "limitAmount", "alertPercent", "periodType",
                "cycleDay", "periodStart", "periodEnd", "isEnable", "remark", "createTime", "updateTime",
            ],
            label: "预算"
        )
        return BudgetRecord(
            id: try int64(object, "id"),
            budgetType: try int(object, "budgetType"),
            categoryId: optionalInt64(object, "categoryId"),
            limitAmount: try int64(object, "limitAmount"),
            alertPercent: try int(object, "alertPercent"),
            periodType: try int(object, "periodType"),
            cycleDay: optionalInt(object, "cycleDay"),
            periodStart: try string(object, "periodStart"),
            periodEnd: try string(object, "periodEnd"),
            isEnable: try bool(object, "isEnable"),
            remark: object["remark"] as? String,
            createTime: try string(object, "createTime"),
            updateTime: try string(object, "updateTime")
        )
    }

    private static func accountJSON(_ record: AccountRecord) -> [String: Any] {
        var object: [String: Any] = [
            "id": record.id,
            "name": record.name,
            "icon": record.icon,
            "color": record.color,
            "type": record.type,
            "balance": record.balance,
            "isEnable": record.isEnable,
            "isDefault": record.isDefault,
            "createTime": record.createTime,
            "updateTime": record.updateTime,
        ]
        if let remark = record.remark { object["remark"] = remark }
        return object
    }

    private static func categoryJSON(_ record: CategoryRecord) -> [String: Any] {
        [
            "id": record.id,
            "name": record.name,
            "icon": record.icon,
            "color": record.color,
            "type": record.type,
            "sort": record.sort,
            "isEnable": record.isEnable,
        ]
    }

    private static func billJSON(_ record: BillRecord) -> [String: Any] {
        var object: [String: Any] = [
            "id": record.id,
            "amount": record.amount,
            "type": record.type,
            "accountId": record.accountId,
            "billTime": record.billTime,
            "createTime": record.createTime,
            "updateTime": record.updateTime,
        ]
        if let categoryId = record.categoryId { object["categoryId"] = categoryId }
        if let remark = record.remark { object["remark"] = remark }
        return object
    }

    private static func budgetJSON(_ record: BudgetRecord) -> [String: Any] {
        var object: [String: Any] = [
            "id": record.id,
            "budgetType": record.budgetType,
            "limitAmount": record.limitAmount,
            "alertPercent": record.alertPercent,
            "periodType": record.periodType,
            "periodStart": record.periodStart,
            "periodEnd": record.periodEnd,
            "isEnable": record.isEnable,
            "createTime": record.createTime,
            "updateTime": record.updateTime,
        ]
        if let categoryId = record.categoryId { object["categoryId"] = categoryId }
        if let cycleDay = record.cycleDay { object["cycleDay"] = cycleDay }
        if let remark = record.remark { object["remark"] = remark }
        return object
    }

    private static func string(_ object: [String: Any], _ key: String) throws -> String {
        guard let value = object[key] as? String else { throw LedgerBackupError.format("JSON 无法解析") }
        return value
    }

    private static func bool(_ object: [String: Any], _ key: String) throws -> Bool {
        guard let value = object[key] as? Bool else { throw LedgerBackupError.format("JSON 无法解析") }
        return value
    }

    private static func int(_ object: [String: Any], _ key: String) throws -> Int {
        guard let number = object[key] as? NSNumber, number.doubleValue.rounded() == number.doubleValue else {
            throw LedgerBackupError.format("JSON 无法解析")
        }
        return number.intValue
    }

    private static func int64(_ object: [String: Any], _ key: String) throws -> Int64 {
        guard let number = object[key] as? NSNumber else { throw LedgerBackupError.format("JSON 无法解析") }
        return number.int64Value
    }

    private static func optionalInt64(_ object: [String: Any], _ key: String) -> Int64? {
        if object[key] is NSNull || object[key] == nil { return nil }
        return (object[key] as? NSNumber)?.int64Value
    }

    private static func optionalInt(_ object: [String: Any], _ key: String) -> Int? {
        if object[key] is NSNull || object[key] == nil { return nil }
        return (object[key] as? NSNumber)?.intValue
    }
}

extension LedgerStore {
    static func snapshotRecords(_ db: Database) throws -> LedgerBackupRecords {
        LedgerBackupRecords(
            exportedAt: LedgerTimestamp.now().text,
            accounts: try accounts(db).map { account in
                AccountRecord(
                    id: account.id,
                    name: account.name,
                    icon: account.icon,
                    color: account.color,
                    type: Int(account.type.rawValue),
                    balance: account.balance,
                    isEnable: account.isEnable,
                    isDefault: account.isDefault,
                    remark: account.remark,
                    createTime: account.createTime,
                    updateTime: account.updateTime
                )
            },
            categories: try categories(db).map { category in
                CategoryRecord(
                    id: category.id,
                    name: category.name,
                    icon: category.icon,
                    color: category.color,
                    type: Int(category.type.rawValue),
                    sort: category.sort,
                    isEnable: category.isEnable
                )
            },
            bills: try bills(db, sql: "SELECT * FROM bill ORDER BY id ASC", arguments: []).map { bill in
                BillRecord(
                    id: bill.id,
                    amount: bill.amount,
                    type: Int(bill.type.rawValue),
                    categoryId: bill.categoryId,
                    accountId: bill.accountId,
                    billTime: bill.billTime,
                    remark: bill.remark,
                    createTime: bill.createTime,
                    updateTime: bill.updateTime
                )
            },
            budgets: try budgets(db).map { budget in
                BudgetRecord(
                    id: budget.id,
                    budgetType: Int(budget.budgetType.rawValue),
                    categoryId: budget.categoryId,
                    limitAmount: budget.limitAmount,
                    alertPercent: budget.alertPercent,
                    periodType: Int(budget.periodType.rawValue),
                    cycleDay: budget.cycleDay,
                    periodStart: budget.periodStart,
                    periodEnd: budget.periodEnd,
                    isEnable: budget.isEnable,
                    remark: budget.remark,
                    createTime: budget.createTime,
                    updateTime: budget.updateTime
                )
            }
        )
    }

    static func insertAccountRecord(_ db: Database, _ record: AccountRecord) throws {
        try db.execute(
            sql: """
            INSERT INTO account
            (id, name, icon, color, type, balance, isEnable, remark, createTime, updateTime, is_default)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: arguments([
                record.id, record.name, record.icon, record.color, record.type, record.balance,
                record.isEnable ? 1 : 0, record.remark, record.createTime, record.updateTime,
                record.isDefault ? 1 : 0,
            ])
        )
    }

    static func insertCategoryRecord(_ db: Database, _ record: CategoryRecord) throws {
        try db.execute(
            sql: """
            INSERT INTO category (id, name, icon, color, type, sort, isEnable)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: arguments([
                record.id, record.name, record.icon, record.color, record.type, record.sort,
                record.isEnable ? 1 : 0,
            ])
        )
    }

    static func insertBillRecord(_ db: Database, _ record: BillRecord) throws {
        try db.execute(
            sql: """
            INSERT INTO bill
            (id, amount, type, categoryId, accountId, billTime, remark, createTime, updateTime)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: arguments([
                record.id, record.amount, record.type, record.categoryId, record.accountId,
                record.billTime, record.remark, record.createTime, record.updateTime,
            ])
        )
    }

    static func insertBudgetRecord(_ db: Database, _ record: BudgetRecord) throws {
        try db.execute(
            sql: """
            INSERT INTO budget
            (id, budgetType, categoryId, limitAmount, alertPercent, periodType, cycleDay,
             periodStart, periodEnd, isEnable, remark, createTime, updateTime)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: arguments([
                record.id, record.budgetType, record.categoryId, record.limitAmount, record.alertPercent,
                record.periodType, record.cycleDay, record.periodStart, record.periodEnd,
                record.isEnable ? 1 : 0, record.remark, record.createTime, record.updateTime,
            ])
        )
    }

    static func bumpSequence(_ db: Database, table: String, ids: [Int64]) throws {
        guard let maxId = ids.max() else { return }
        try db.execute(
            sql: "UPDATE sqlite_sequence SET seq = ? WHERE name = ?",
            arguments: [maxId, table]
        )
        if db.changesCount == 0 {
            try db.execute(
                sql: "INSERT INTO sqlite_sequence(name, seq) VALUES(?, ?)",
                arguments: [table, maxId]
            )
        }
    }
}

extension LedgerStore {
    /// 把 JSON 收成和安卓相同的 AES-256 zip。包里只有 `ledger.json`。
    public func exportBackupArchive() throws -> Data {
        try LedgerArchive.seal(try exportBackupJSON())
    }

    public func importBackupArchive(_ data: Data) throws {
        try importBackupJSON(try LedgerArchive.open(data))
    }
}
