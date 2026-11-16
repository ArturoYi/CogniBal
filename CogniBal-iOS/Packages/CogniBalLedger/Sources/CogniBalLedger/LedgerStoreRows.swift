import Foundation
import GRDB

extension LedgerStore {
    static func value<T: DatabaseValueConvertible>(_ row: Row, _ column: String) throws -> T {
        let databaseValue: DatabaseValue = row[column]
        guard let converted = T.fromDatabaseValue(databaseValue) else {
            throw LedgerStoreError.io("账本缺少 \(column)")
        }
        return converted
    }

    static func optional<T: DatabaseValueConvertible>(_ row: Row, _ column: String) -> T? {
        let databaseValue: DatabaseValue = row[column]
        return T.fromDatabaseValue(databaseValue)
    }

    static func accounts(_ db: Database) throws -> [LedgerAccount] {
        try Row.fetchAll(db, sql: "SELECT * FROM account ORDER BY id ASC").map { try decodeAccount($0) }
    }

    static func account(_ db: Database, id: Int64) throws -> LedgerAccount? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM account WHERE id = ?", arguments: [id]) else {
            return nil
        }
        return try decodeAccount(row)
    }

    static func categories(_ db: Database) throws -> [LedgerCategory] {
        try Row.fetchAll(db, sql: "SELECT * FROM category ORDER BY type ASC, sort ASC, id ASC")
            .map { try decodeCategory($0) }
    }

    static func category(_ db: Database, id: Int64) throws -> LedgerCategory? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM category WHERE id = ?", arguments: [id]) else {
            return nil
        }
        return try decodeCategory(row)
    }

    static func bills(_ db: Database, sql: String, arguments: StatementArguments) throws -> [LedgerBill] {
        try Row.fetchAll(db, sql: sql, arguments: arguments).map { try decodeBill($0) }
    }

    static func bill(_ db: Database, id: Int64) throws -> LedgerBill? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM bill WHERE id = ?", arguments: [id]) else {
            return nil
        }
        return try decodeBill(row)
    }

    static func budgets(_ db: Database) throws -> [LedgerBudget] {
        try Row.fetchAll(db, sql: "SELECT * FROM budget ORDER BY id ASC").map { try decodeBudget($0) }
    }

    static func budget(_ db: Database, id: Int64) throws -> LedgerBudget? {
        guard let row = try Row.fetchOne(db, sql: "SELECT * FROM budget WHERE id = ?", arguments: [id]) else {
            return nil
        }
        return try decodeBudget(row)
    }

    static func spent(_ db: Database, budget: LedgerBudget) throws -> Int64 {
        switch budget.budgetType {
        case .global:
            return try Int64.fetchOne(
                db,
                sql: """
                SELECT COALESCE(SUM(amount), 0) FROM bill
                WHERE type = 0 AND billTime >= ? AND billTime < ?
                """,
                arguments: [budget.periodStart, budget.periodEnd]
            ) ?? 0
        case .category:
            guard let categoryId = budget.categoryId else { return 0 }
            return try Int64.fetchOne(
                db,
                sql: """
                SELECT COALESCE(SUM(amount), 0) FROM bill
                WHERE type = 0 AND categoryId = ? AND billTime >= ? AND billTime < ?
                """,
                arguments: [categoryId, budget.periodStart, budget.periodEnd]
            ) ?? 0
        }
    }

    static func ensureCurrentBudgets(_ db: Database, now: LedgerTimestamp) throws {
        let moment = now.text
        let all = try budgets(db)
        var pending: [LedgerBudget] = []
        let groups = Dictionary(grouping: all) { budget in
            "\(budget.budgetType.rawValue)|\(budget.categoryId ?? -1)|\(budget.periodType.rawValue)"
        }
        for rows in groups.values {
            let covered = rows.contains {
                LedgerMath.contains(start: $0.periodStart, end: $0.periodEnd, moment: moment)
            }
            if covered { continue }
            guard let previous = rows
                .filter({ $0.isEnable && $0.periodEnd <= moment })
                .max(by: { left, right in
                    if left.periodEnd != right.periodEnd { return left.periodEnd < right.periodEnd }
                    return left.id < right.id
                })
            else { continue }
            let range: (start: LedgerTimestamp, end: LedgerTimestamp)
            let day: Int?
            if previous.periodType == .month {
                day = LedgerPeriods.calendarMonthDay
                range = LedgerPeriods.monthContaining(cycleDay: day ?? 1, anchor: now)
            } else {
                day = nil
                range = LedgerPeriods.around(previous.periodType, anchor: now)
            }
            let start = range.start.text
            let end = range.end.text
            guard LedgerMath.contains(start: start, end: end, moment: moment) else { continue }
            let candidate = LedgerBudget(
                id: 0,
                budgetType: previous.budgetType,
                categoryId: previous.categoryId,
                limitAmount: previous.limitAmount,
                alertPercent: LedgerMath.alertPercentAllowed(previous.alertPercent)
                    ? previous.alertPercent
                    : LedgerMath.defaultAlertPercent,
                periodType: previous.periodType,
                cycleDay: previous.periodType == .month ? day : nil,
                periodStart: start,
                periodEnd: end,
                isEnable: true,
                remark: previous.remark,
                createTime: moment,
                updateTime: moment
            )
            if conflicts(candidate, others: all + pending) { continue }
            pending.append(candidate)
        }
        for row in pending {
            _ = try insertBudgetRow(db, row)
        }
    }

    static func budgetRow(
        _ db: Database,
        draft: BudgetDraft,
        existing: LedgerBudget?,
        enabled: Bool
    ) throws -> LedgerBudget {
        if draft.limitAmount <= 0 || draft.limitAmount > LedgerLimits.maxMinorAmount {
            throw LedgerRejection(.invalidLimit)
        }
        if !LedgerMath.alertPercentAllowed(draft.alertPercent) {
            throw LedgerRejection(.invalidAlertPercent)
        }
        let start = try normalize(draft.periodStart)
        let end = try normalize(draft.periodEnd)
        if end <= start { throw LedgerRejection(.invalidPeriod) }
        let day: Int?
        switch draft.periodType {
        case .month:
            let value = draft.cycleDay ?? LedgerPeriods.calendarMonthDay
            if !(1...31).contains(value) { throw LedgerRejection(.invalidPeriod) }
            day = value
        case .week, .quarter, .year:
            if draft.cycleDay != nil { throw LedgerRejection(.invalidPeriod) }
            day = nil
        }
        let categoryId: Int64?
        switch draft.budgetType {
        case .global:
            if draft.categoryId != nil { throw LedgerRejection(.budgetCategoryForbidden) }
            categoryId = nil
        case .category:
            guard let id = draft.categoryId else { throw LedgerRejection(.budgetCategoryRequired) }
            guard let found = try category(db, id: id) else { throw LedgerRejection(.categoryNotFound) }
            if found.type != .expense { throw LedgerRejection(.budgetCategoryMustBeExpense) }
            if !found.isEnable && id != existing?.categoryId { throw LedgerRejection(.categoryDisabled) }
            categoryId = found.id
        }
        let now = LedgerTimestamp.now().text
        return LedgerBudget(
            id: existing?.id ?? 0,
            budgetType: draft.budgetType,
            categoryId: categoryId,
            limitAmount: draft.limitAmount,
            alertPercent: draft.alertPercent,
            periodType: draft.periodType,
            cycleDay: day,
            periodStart: start,
            periodEnd: end,
            isEnable: enabled,
            remark: try LedgerText.cleanRemark(draft.remark),
            createTime: existing?.createTime ?? now,
            updateTime: now
        )
    }

    static func requireNoConflict(_ db: Database, row: LedgerBudget) throws {
        if !row.isEnable { return }
        if conflicts(row, others: try budgets(db)) {
            throw LedgerRejection(.budgetOverlap)
        }
    }

    static func conflicts(_ row: LedgerBudget, others: [LedgerBudget]) -> Bool {
        others.contains { other in
            let sameRow = row.id != 0 && row.id == other.id
            return !sameRow
                && other.isEnable
                && LedgerMath.sameDimension(row.budgetType, row.categoryId, other.budgetType, other.categoryId)
                && LedgerMath.overlaps(
                    start: row.periodStart,
                    end: row.periodEnd,
                    otherStart: other.periodStart,
                    otherEnd: other.periodEnd
                )
        }
    }

    static func insertBudgetRow(_ db: Database, _ row: LedgerBudget) throws -> Int64 {
        try db.execute(
            sql: """
            INSERT INTO budget
            (budgetType, categoryId, limitAmount, alertPercent, periodType, cycleDay,
             periodStart, periodEnd, isEnable, remark, createTime, updateTime)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: arguments([
                row.budgetType.rawValue,
                row.categoryId,
                row.limitAmount,
                row.alertPercent,
                row.periodType.rawValue,
                row.cycleDay,
                row.periodStart,
                row.periodEnd,
                row.isEnable ? 1 : 0,
                row.remark,
                row.createTime,
                row.updateTime,
            ])
        )
        return db.lastInsertedRowID
    }

    static func updateBudgetRow(_ db: Database, _ row: LedgerBudget) throws {
        try db.execute(
            sql: """
            UPDATE budget
            SET budgetType = ?, categoryId = ?, limitAmount = ?, alertPercent = ?, periodType = ?,
                cycleDay = ?, periodStart = ?, periodEnd = ?, isEnable = ?, remark = ?, updateTime = ?
            WHERE id = ?
            """,
            arguments: arguments([
                row.budgetType.rawValue,
                row.categoryId,
                row.limitAmount,
                row.alertPercent,
                row.periodType.rawValue,
                row.cycleDay,
                row.periodStart,
                row.periodEnd,
                row.isEnable ? 1 : 0,
                row.remark,
                row.updateTime,
                row.id,
            ])
        )
    }

    private static func decodeAccount(_ row: Row) throws -> LedgerAccount {
        let typeCode: Int64 = try value(row, "type")
        guard let type = AccountType(rawValue: typeCode) else {
            throw LedgerStoreError.io("未知账户类型")
        }
        let enabled: Int64 = try value(row, "isEnable")
        let isDefault: Int64 = try value(row, "is_default")
        return LedgerAccount(
            id: try value(row, "id"),
            name: try value(row, "name"),
            icon: try value(row, "icon"),
            color: try value(row, "color"),
            type: type,
            balance: try value(row, "balance"),
            isEnable: enabled != 0,
            remark: optional(row, "remark"),
            createTime: try value(row, "createTime"),
            updateTime: try value(row, "updateTime"),
            isDefault: isDefault != 0
        )
    }

    private static func decodeCategory(_ row: Row) throws -> LedgerCategory {
        let typeCode: Int64 = try value(row, "type")
        guard let type = CategoryType(rawValue: typeCode) else {
            throw LedgerStoreError.io("未知分类类型")
        }
        let enabled: Int64 = try value(row, "isEnable")
        let sort: Int64 = try value(row, "sort")
        return LedgerCategory(
            id: try value(row, "id"),
            name: try value(row, "name"),
            icon: try value(row, "icon"),
            color: try value(row, "color"),
            type: type,
            sort: Int(sort),
            isEnable: enabled != 0
        )
    }

    private static func decodeBill(_ row: Row) throws -> LedgerBill {
        let typeCode: Int64 = try value(row, "type")
        guard let type = BillType(rawValue: typeCode) else {
            throw LedgerStoreError.io("未知账单类型")
        }
        return LedgerBill(
            id: try value(row, "id"),
            amount: try value(row, "amount"),
            type: type,
            categoryId: optional(row, "categoryId"),
            accountId: try value(row, "accountId"),
            billTime: try value(row, "billTime"),
            remark: optional(row, "remark"),
            createTime: try value(row, "createTime"),
            updateTime: try value(row, "updateTime")
        )
    }

    private static func decodeBudget(_ row: Row) throws -> LedgerBudget {
        let budgetTypeCode: Int64 = try value(row, "budgetType")
        let periodTypeCode: Int64 = try value(row, "periodType")
        guard let budgetType = BudgetType(rawValue: budgetTypeCode),
              let periodType = BudgetPeriodType(rawValue: periodTypeCode)
        else {
            throw LedgerStoreError.io("未知预算类型")
        }
        let enabled: Int64 = try value(row, "isEnable")
        let alert: Int64 = try value(row, "alertPercent")
        let cycle: Int64? = optional(row, "cycleDay")
        return LedgerBudget(
            id: try value(row, "id"),
            budgetType: budgetType,
            categoryId: optional(row, "categoryId"),
            limitAmount: try value(row, "limitAmount"),
            alertPercent: Int(alert),
            periodType: periodType,
            cycleDay: cycle.map(Int.init),
            periodStart: try value(row, "periodStart"),
            periodEnd: try value(row, "periodEnd"),
            isEnable: enabled != 0,
            remark: optional(row, "remark"),
            createTime: try value(row, "createTime"),
            updateTime: try value(row, "updateTime")
        )
    }
}
