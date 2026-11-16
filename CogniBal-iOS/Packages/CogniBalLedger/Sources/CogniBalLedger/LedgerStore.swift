import Foundation
import GRDB

public final class LedgerStore {
    private let database: LedgerDatabase

    public init(database: LedgerDatabase) {
        self.database = database
    }

    public func prepareForLaunch(defaultAccountName: String, rememberedAccountId: Int64?) throws {
        try database.write { db in
            try Self.seedCategories(db)
            try Self.prepareAccount(db, name: defaultAccountName, rememberedAccountId: rememberedAccountId)
            try Self.ensureCurrentBudgets(db, now: LedgerTimestamp.now())
        }
    }

    public func loadSnapshot() throws -> LedgerSnapshot {
        try database.read { db in
            let accounts = try Self.accounts(db)
            let categories = try Self.categories(db)
            let bills = try Self.bills(db, sql: "SELECT * FROM bill ORDER BY billTime DESC, id DESC", arguments: [])
            let budgets = try Self.budgets(db)
            var spent: [Int64: Int64] = [:]
            for budget in budgets {
                spent[budget.id] = try Self.spent(db, budget: budget)
            }
            let entryCount = try Int.fetchOne(
                db,
                sql: """
                SELECT
                    (SELECT COUNT(*) FROM bill WHERE type != 2) +
                    (SELECT COUNT(*) FROM (SELECT createTime FROM bill WHERE type = 2 GROUP BY createTime))
                """
            ) ?? 0
            let earliest: String? = try String.fetchOne(db, sql: "SELECT MIN(createTime) FROM bill")
            let currency: String? = try String.fetchOne(
                db,
                sql: "SELECT currency FROM ledger_state WHERE id = ?",
                arguments: [LedgerMath.ledgerStateRowId]
            )
            return LedgerSnapshot(
                accounts: accounts,
                categories: categories,
                bills: bills,
                budgets: budgets,
                spentByBudgetId: spent,
                currencyCode: currency,
                entryCount: entryCount,
                earliestCreateTime: earliest
            )
        }
    }

    public func setDisplayedAccount(_ id: Int64) throws {
        try database.write { db in
            try Self.showOnly(db, id: id)
        }
    }

    public func insertAccount(_ draft: AccountDraft, openingBalance: Int64) throws -> Int64 {
        if openingBalance > LedgerLimits.maxMinorAmount || openingBalance < -LedgerLimits.maxMinorAmount {
            throw LedgerRejection(.invalidAmount)
        }
        return try database.write { db in
            let now = LedgerTimestamp.now().text
            let count = try Self.count(db, sql: "SELECT COUNT(*) FROM account")
            return try Self.insertAccount(
                db,
                draft: draft,
                balance: openingBalance,
                now: now,
                isDefault: count == 0
            )
        }
    }

    public func updateAccount(_ id: Int64, draft: AccountDraft) throws {
        try database.write { db in
            try db.execute(
                sql: """
                UPDATE account
                SET name = ?, icon = ?, color = ?, type = ?, remark = ?, updateTime = ?
                WHERE id = ?
                """,
                arguments: [
                    try LedgerText.requireName(draft.name),
                    try LedgerText.requireIcon(draft.icon),
                    try LedgerText.requireColor(draft.color),
                    draft.type.rawValue,
                    try LedgerText.cleanRemark(draft.remark),
                    LedgerTimestamp.now().text,
                    id,
                ]
            )
            if db.changesCount == 0 { throw LedgerRejection(.accountNotFound) }
        }
    }

    public func setAccountEnabled(_ id: Int64, enabled: Bool) throws {
        try database.write { db in
            guard let account = try Self.account(db, id: id) else { throw LedgerRejection(.accountNotFound) }
            if account.isEnable == enabled { return }
            let enabledCount = try Self.count(db, sql: "SELECT COUNT(*) FROM account WHERE isEnable = 1")
            if !enabled && enabledCount <= 1 {
                throw LedgerRejection(.lastEnabledAccount)
            }
            try db.execute(
                sql: "UPDATE account SET isEnable = ?, updateTime = ? WHERE id = ?",
                arguments: [enabled ? 1 : 0, LedgerTimestamp.now().text, id]
            )
        }
    }

    public func deleteAccount(_ id: Int64) throws {
        try database.write { db in
            guard let account = try Self.account(db, id: id) else { throw LedgerRejection(.accountNotFound) }
            if try Self.count(db, sql: "SELECT COUNT(*) FROM bill WHERE accountId = ?", arguments: [id]) > 0 {
                throw LedgerRejection(.accountInUse)
            }
            if account.isDefault { throw LedgerRejection(.defaultAccountProtected) }
            let enabledCount = try Self.count(db, sql: "SELECT COUNT(*) FROM account WHERE isEnable = 1")
            if account.isEnable && enabledCount <= 1 {
                throw LedgerRejection(.lastEnabledAccount)
            }
            try db.execute(sql: "DELETE FROM account WHERE id = ?", arguments: [id])
        }
    }

    public func insertCategory(name: String, icon: String, type: CategoryType) throws -> Int64 {
        try database.write { db in
            let currentMin: Int? = try Int.fetchOne(
                db,
                sql: "SELECT MIN(sort) FROM category WHERE type = ?",
                arguments: [type.rawValue]
            )
            let sort: Int
            if let currentMin {
                sort = currentMin == Int.min ? Int.min : currentMin - 1
            } else {
                sort = 0
            }
            try db.execute(
                sql: """
                INSERT INTO category (name, icon, color, type, sort, isEnable)
                VALUES (?, ?, ?, ?, ?, 1)
                """,
                arguments: [
                    try LedgerText.requireName(name),
                    try LedgerText.requireIcon(icon),
                    DefaultCategories.newCategoryColor,
                    type.rawValue,
                    sort,
                ]
            )
            return db.lastInsertedRowID
        }
    }

    public func setCategoryEnabled(_ id: Int64, enabled: Bool) throws {
        try database.write { db in
            guard try Self.category(db, id: id) != nil else { throw LedgerRejection(.categoryNotFound) }
            try db.execute(
                sql: "UPDATE category SET isEnable = ? WHERE id = ?",
                arguments: [enabled ? 1 : 0, id]
            )
        }
    }

    public func deleteCategory(_ id: Int64) throws {
        try database.write { db in
            guard try Self.category(db, id: id) != nil else { throw LedgerRejection(.categoryNotFound) }
            let billCount = try Self.count(db, sql: "SELECT COUNT(*) FROM bill WHERE categoryId = ?", arguments: [id])
            let budgetCount = try Self.count(db, sql: "SELECT COUNT(*) FROM budget WHERE categoryId = ?", arguments: [id])
            if billCount > 0 || budgetCount > 0 {
                throw LedgerRejection(.categoryInUse)
            }
            try db.execute(sql: "DELETE FROM category WHERE id = ?", arguments: [id])
        }
    }

    public func insertEntry(_ draft: EntryDraft) throws -> Int64 {
        try database.write { db in
            try Self.insertEntry(db, draft: draft)
        }
    }

    public func updateEntry(_ id: Int64, draft: EntryDraft) throws {
        try database.write { db in
            guard let existing = try Self.bill(db, id: id) else { throw LedgerRejection(.billNotFound) }
            if existing.type == .transfer { throw LedgerRejection(.useTransferApi) }
            try LedgerText.requirePositiveAmount(draft.amount)
            let now = LedgerTimestamp.now().text
            let account = try Self.accountForEdit(db, previous: existing.accountId, next: draft.accountId)
            let category = try Self.categoryForEdit(
                db,
                previous: existing.categoryId,
                next: draft.categoryId,
                expected: draft.type.categoryType
            )
            try Self.applyDelta(db, accountId: existing.accountId, delta: try Self.negate(existing.balanceDelta), now: now)
            try db.execute(
                sql: """
                UPDATE bill
                SET amount = ?, type = ?, categoryId = ?, accountId = ?, billTime = ?, remark = ?, updateTime = ?
                WHERE id = ?
                """,
                arguments: [
                    draft.amount,
                    draft.type.billType.rawValue,
                    category.id,
                    account.id,
                    try Self.normalize(draft.billTime),
                    try LedgerText.cleanRemark(draft.remark),
                    now,
                    id,
                ]
            )
            let delta = draft.type == .expense ? -draft.amount : draft.amount
            try Self.applyDelta(db, accountId: account.id, delta: delta, now: now)
        }
    }

    public func insertTransfer(_ draft: TransferDraft) throws -> (out: Int64, in: Int64) {
        try database.write { db in
            try Self.insertTransfer(db, draft: draft)
        }
    }

    public func updateTransfer(_ eitherBillId: Int64, draft: TransferDraft) throws {
        try database.write { db in
            try LedgerText.requirePositiveAmount(draft.amount)
            if draft.fromAccountId == draft.toAccountId { throw LedgerRejection(.sameTransferAccount) }
            guard let leg = try Self.bill(db, id: eitherBillId) else { throw LedgerRejection(.billNotFound) }
            if leg.type != .transfer { throw LedgerRejection(.notTransfer) }
            guard let sibling = try Self.singleCounterpart(db, bill: leg) else {
                throw LedgerRejection(.transferBroken)
            }
            let out = leg.amount < 0 ? leg : sibling
            let incoming = leg.amount > 0 ? leg : sibling
            if out.amount >= 0 || incoming.amount <= 0 { throw LedgerRejection(.transferBroken) }
            let now = LedgerTimestamp.now().text
            let from = try Self.accountForEdit(db, previous: out.accountId, next: draft.fromAccountId)
            let to = try Self.accountForEdit(db, previous: incoming.accountId, next: draft.toAccountId)
            try Self.applyDelta(db, accountId: out.accountId, delta: try Self.negate(out.balanceDelta), now: now)
            try Self.applyDelta(db, accountId: incoming.accountId, delta: try Self.negate(incoming.balanceDelta), now: now)
            let billTime = try Self.normalize(draft.billTime)
            let remark = try LedgerText.cleanRemark(draft.remark)
            try Self.updateTransferLeg(
                db, id: out.id, amount: -draft.amount, accountId: from.id,
                billTime: billTime, remark: remark, now: now
            )
            try Self.updateTransferLeg(
                db, id: incoming.id, amount: draft.amount, accountId: to.id,
                billTime: billTime, remark: remark, now: now
            )
            try Self.applyDelta(db, accountId: from.id, delta: -draft.amount, now: now)
            try Self.applyDelta(db, accountId: to.id, delta: draft.amount, now: now)
        }
    }

    public func deleteBill(_ id: Int64) throws {
        try database.write { db in
            guard let bill = try Self.bill(db, id: id) else { throw LedgerRejection(.billNotFound) }
            let now = LedgerTimestamp.now().text
            if bill.type == .transfer {
                let sibling = try Self.singleCounterpart(db, bill: bill)
                try Self.reverseAndDelete(db, bill: bill, now: now)
                if let sibling { try Self.reverseAndDelete(db, bill: sibling, now: now) }
            } else {
                try Self.reverseAndDelete(db, bill: bill, now: now)
            }
        }
    }

    public func transferPeer(of id: Int64) throws -> LedgerBill? {
        try database.read { db in
            guard let bill = try Self.bill(db, id: id), bill.type == .transfer else { return nil }
            return try Self.singleCounterpart(db, bill: bill)
        }
    }

    public func expenseImpacts(categoryId: Int64, billTime: LedgerTimestamp, amount: Int64) throws -> [BudgetImpact] {
        try database.read { db in
            let moment = try Self.normalize(billTime)
            return try Self.budgets(db).compactMap { budget in
                guard budget.isEnable,
                      LedgerMath.contains(start: budget.periodStart, end: budget.periodEnd, moment: moment),
                      budget.budgetType == .global || budget.categoryId == categoryId
                else { return nil }
                return BudgetImpact(
                    budget: budget,
                    spentBefore: try Self.spent(db, budget: budget),
                    addedAmount: amount
                )
            }
        }
    }

    public func ensureCurrentBudgets(now: LedgerTimestamp = .now()) throws {
        try database.write { db in
            try Self.ensureCurrentBudgets(db, now: now)
        }
    }

    public func insertBudget(_ draft: BudgetDraft, enabled: Bool = true) throws -> Int64 {
        try database.write { db in
            let row = try Self.budgetRow(db, draft: draft, existing: nil, enabled: enabled)
            try Self.requireNoConflict(db, row: row)
            return try Self.insertBudgetRow(db, row)
        }
    }

    public func updateBudget(_ id: Int64, draft: BudgetDraft, enabled: Bool) throws {
        try database.write { db in
            guard let existing = try Self.budget(db, id: id) else { throw LedgerRejection(.budgetNotFound) }
            let row = try Self.budgetRow(db, draft: draft, existing: existing, enabled: enabled)
            try Self.requireNoConflict(db, row: row)
            try Self.updateBudgetRow(db, row)
        }
    }

    public func setBudgetEnabled(_ id: Int64, enabled: Bool) throws {
        try database.write { db in
            guard var existing = try Self.budget(db, id: id) else { throw LedgerRejection(.budgetNotFound) }
            if existing.isEnable == enabled { return }
            existing.isEnable = enabled
            existing.updateTime = LedgerTimestamp.now().text
            try Self.requireNoConflict(db, row: existing)
            try Self.updateBudgetRow(db, existing)
        }
    }

    public func deleteBudget(_ id: Int64) throws {
        try database.write { db in
            guard try Self.budget(db, id: id) != nil else { throw LedgerRejection(.budgetNotFound) }
            try db.execute(sql: "DELETE FROM budget WHERE id = ?", arguments: [id])
        }
    }

    public func storedCurrencyCode() throws -> String? {
        try database.read { db in
            try String.fetchOne(
                db,
                sql: "SELECT currency FROM ledger_state WHERE id = ?",
                arguments: [LedgerMath.ledgerStateRowId]
            )
        }
    }

    public func convertCurrency(rate: Decimal, code: String) throws {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rate > 0, !trimmed.isEmpty else { throw LedgerRejection(.invalidAmount) }
        try database.write { db in
            let now = LedgerTimestamp.now().text
            try Self.rewriteAmounts(
                db,
                sql: "SELECT id, amount FROM bill WHERE id > ? ORDER BY id ASC LIMIT 100",
                update: "UPDATE bill SET amount = ?, updateTime = ? WHERE id = ?",
                rate: rate,
                now: now
            )
            try Self.rewriteAmounts(
                db,
                sql: "SELECT id, balance AS amount FROM account WHERE id > ? ORDER BY id ASC LIMIT 100",
                update: "UPDATE account SET balance = ?, updateTime = ? WHERE id = ?",
                rate: rate,
                now: now
            )
            try Self.rewriteAmounts(
                db,
                sql: "SELECT id, limitAmount AS amount FROM budget WHERE id > ? ORDER BY id ASC LIMIT 100",
                update: "UPDATE budget SET limitAmount = ?, updateTime = ? WHERE id = ?",
                rate: rate,
                now: now
            )
            try db.execute(
                sql: """
                INSERT INTO ledger_state (id, currency) VALUES (?, ?)
                ON CONFLICT(id) DO UPDATE SET currency = excluded.currency
                """,
                arguments: [LedgerMath.ledgerStateRowId, trimmed]
            )
        }
    }

    public func exportBackupJSON() throws -> Data {
        try database.read { db in
            try LedgerBackupCodec.encode(try Self.snapshotRecords(db))
        }
    }

    public func importBackupJSON(_ data: Data) throws {
        let decoded = try LedgerBackupCodec.decode(data)
        try LedgerBackupCodec.validate(decoded)
        let records = LedgerBackupRecords(
            exportedAt: decoded.exportedAt,
            accounts: LedgerBackupCodec.withSingleDefault(decoded.accounts),
            categories: decoded.categories,
            bills: decoded.bills,
            budgets: decoded.budgets
        )
        try database.write { db in
            try db.execute(sql: "DELETE FROM bill")
            try db.execute(sql: "DELETE FROM budget")
            try db.execute(sql: "DELETE FROM category")
            try db.execute(sql: "DELETE FROM account")
            for account in records.accounts { try Self.insertAccountRecord(db, account) }
            for category in records.categories { try Self.insertCategoryRecord(db, category) }
            for bill in records.bills { try Self.insertBillRecord(db, bill) }
            for budget in records.budgets { try Self.insertBudgetRecord(db, budget) }
            try Self.bumpSequence(db, table: "account", ids: records.accounts.map(\.id))
            try Self.bumpSequence(db, table: "category", ids: records.categories.map(\.id))
            try Self.bumpSequence(db, table: "bill", ids: records.bills.map(\.id))
            try Self.bumpSequence(db, table: "budget", ids: records.budgets.map(\.id))
        }
    }
}

extension LedgerStore {
    fileprivate static func seedCategories(_ db: Database) throws {
        if try count(db, sql: "SELECT COUNT(*) FROM category") == 0 {
            for type in [CategoryType.expense, CategoryType.income] {
                for template in DefaultCategories.templates(type) {
                    try db.execute(
                        sql: """
                        INSERT INTO category (name, icon, color, type, sort, isEnable)
                        VALUES (?, ?, ?, ?, ?, 1)
                        """,
                        arguments: [template.name, template.icon, template.color, type.rawValue, template.sort]
                    )
                }
            }
            return
        }
        var rows = try categories(db)
        if rows.allSatisfy({ !DefaultCategories.isIntroduced($0) }) {
            rows = try renameLegacyIncomeFinance(db, rows: rows)
        }
        let missing = missingCategories(from: rows)
        for template in missing {
            try db.execute(
                sql: """
                INSERT INTO category (name, icon, color, type, sort, isEnable)
                VALUES (?, ?, ?, ?, ?, 1)
                """,
                arguments: [template.name, template.icon, template.color, template.type.rawValue, template.sort]
            )
        }
        if !missing.isEmpty {
            rows = try categories(db)
        }
        try alignCategoryOrder(db, rows: rows)
    }

    private static func renameLegacyIncomeFinance(_ db: Database, rows: [LedgerCategory]) throws -> [LedgerCategory] {
        guard let legacy = rows.first(where: {
            $0.type == .income && $0.name == DefaultCategories.legacyIncomeFinance
        }) else { return rows }
        if rows.contains(where: { $0.type == .income && $0.name == "金融" }) { return rows }
        guard let template = DefaultCategories.incomeSpecs.first(where: { $0.name == "金融" }) else { return rows }
        try db.execute(
            sql: "UPDATE category SET name = ?, icon = ?, color = ? WHERE id = ?",
            arguments: [template.name, template.icon, template.color, legacy.id]
        )
        return rows.map { category in
            guard category.id == legacy.id else { return category }
            return LedgerCategory(
                id: category.id,
                name: template.name,
                icon: template.icon,
                color: template.color,
                type: category.type,
                sort: category.sort,
                isEnable: category.isEnable
            )
        }
    }

    private static func missingCategories(from existing: [LedgerCategory]) -> [(name: String, icon: String, color: String, type: CategoryType, sort: Int)] {
        if existing.isEmpty { return [] }
        let templates: [(name: String, icon: String, color: String, type: CategoryType, sort: Int)]
        if existing.allSatisfy({ !DefaultCategories.isIntroduced($0) }) {
            templates = DefaultCategories.templates(.expense).map { ($0.name, $0.icon, $0.color, .expense, $0.sort) }
                + DefaultCategories.templates(.income).map { ($0.name, $0.icon, $0.color, .income, $0.sort) }
        } else if existing.allSatisfy({ !DefaultCategories.isFamily($0) }) {
            templates = [
                ("孩子", "child_care", "#FF74C0FC", .expense, 13),
                ("长辈", "elderly", "#FF862E9C", .expense, 14),
                ("孩子", "child_care", "#FF74C0FC", .income, 6),
                ("长辈", "elderly", "#FF862E9C", .income, 7),
            ]
        } else {
            return []
        }
        return templates.filter { template in
            !existing.contains { $0.type == template.type && $0.name == template.name }
        }
    }

    private static func alignCategoryOrder(_ db: Database, rows: [LedgerCategory]) throws {
        for type in [CategoryType.expense, CategoryType.income] {
            let ofType = rows.filter { $0.type == type }
            let defaults = DefaultCategories.templates(type)
            var matched = Set<Int64>()
            let orderedDefaults: [LedgerCategory] = defaults.compactMap { template in
                ofType.first { $0.name == template.name && !matched.contains($0.id) }.map { found in
                    matched.insert(found.id)
                    return found
                }
            }
            let custom = ofType
                .filter { !matched.contains($0.id) }
                .sorted { left, right in
                    if left.sort != right.sort { return left.sort < right.sort }
                    return left.id < right.id
                }
            for (index, category) in (custom + orderedDefaults).enumerated() {
                let sort = index - custom.count
                if category.sort != sort {
                    try db.execute(
                        sql: "UPDATE category SET sort = ? WHERE id = ?",
                        arguments: [sort, category.id]
                    )
                }
            }
        }
    }

    fileprivate static func prepareAccount(_ db: Database, name: String, rememberedAccountId: Int64?) throws {
        if try count(db, sql: "SELECT COUNT(*) FROM account") == 0 {
            let id = try insertAccount(
                db,
                draft: AccountDraft(name: name, icon: "wallet", color: "teal", type: .cash, remark: nil),
                balance: 0,
                now: LedgerTimestamp.now().text,
                isDefault: true
            )
            try showOnly(db, id: id)
            return
        }
        if let rememberedAccountId, try account(db, id: rememberedAccountId) != nil {
            try showOnly(db, id: rememberedAccountId)
        } else {
            try ensureOneDisplayed(db)
        }
    }

    private static func ensureOneDisplayed(_ db: Database) throws {
        let defaults = try count(db, sql: "SELECT COUNT(*) FROM account WHERE is_default = 1")
        let id: Int64?
        if defaults == 1 {
            return
        } else if defaults > 1 {
            id = try Int64.fetchOne(db, sql: "SELECT id FROM account WHERE is_default = 1 ORDER BY id ASC LIMIT 1")
        } else {
            id = try Int64.fetchOne(db, sql: "SELECT id FROM account ORDER BY isEnable DESC, id ASC LIMIT 1")
        }
        if let id { try showOnly(db, id: id) }
    }

    fileprivate static func showOnly(_ db: Database, id: Int64) throws {
        try db.execute(sql: "UPDATE account SET is_default = 0 WHERE is_default = 1")
        try db.execute(sql: "UPDATE account SET is_default = 1 WHERE id = ?", arguments: [id])
        if db.changesCount == 0 { throw LedgerRejection(.accountNotFound) }
    }

    fileprivate static func insertAccount(
        _ db: Database,
        draft: AccountDraft,
        balance: Int64,
        now: String,
        isDefault: Bool
    ) throws -> Int64 {
        try db.execute(
            sql: """
            INSERT INTO account
            (name, icon, color, type, balance, isEnable, remark, createTime, updateTime, is_default)
            VALUES (?, ?, ?, ?, ?, 1, ?, ?, ?, ?)
            """,
            arguments: [
                try LedgerText.requireName(draft.name),
                try LedgerText.requireIcon(draft.icon),
                try LedgerText.requireColor(draft.color),
                draft.type.rawValue,
                balance,
                try LedgerText.cleanRemark(draft.remark),
                now,
                now,
                isDefault ? 1 : 0,
            ]
        )
        return db.lastInsertedRowID
    }

    fileprivate static func insertEntry(_ db: Database, draft: EntryDraft) throws -> Int64 {
        let now = LedgerTimestamp.now().text
        let account = try usableAccount(db, id: draft.accountId)
        let category = try usableCategory(db, id: draft.categoryId, expected: draft.type.categoryType)
        try LedgerText.requirePositiveAmount(draft.amount)
        try db.execute(
            sql: """
            INSERT INTO bill
            (amount, type, categoryId, accountId, billTime, remark, createTime, updateTime)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                draft.amount,
                draft.type.billType.rawValue,
                category.id,
                account.id,
                try normalize(draft.billTime),
                try LedgerText.cleanRemark(draft.remark),
                now,
                now,
            ]
        )
        let id = db.lastInsertedRowID
        let delta = draft.type == .expense ? -draft.amount : draft.amount
        try applyDelta(db, accountId: account.id, delta: delta, now: now)
        return id
    }

    fileprivate static func insertTransfer(_ db: Database, draft: TransferDraft) throws -> (out: Int64, in: Int64) {
        try LedgerText.requirePositiveAmount(draft.amount)
        if draft.fromAccountId == draft.toAccountId { throw LedgerRejection(.sameTransferAccount) }
        let from = try usableAccount(db, id: draft.fromAccountId)
        let to = try usableAccount(db, id: draft.toAccountId)
        let created = try uniqueTransferTime(db, seed: LedgerTimestamp.now())
        let billTime = try normalize(draft.billTime)
        let remark = try LedgerText.cleanRemark(draft.remark)
        let outId = try insertTransferLeg(
            db, amount: -draft.amount, accountId: from.id, billTime: billTime, remark: remark, created: created
        )
        let inId = try insertTransferLeg(
            db, amount: draft.amount, accountId: to.id, billTime: billTime, remark: remark, created: created
        )
        try applyDelta(db, accountId: from.id, delta: -draft.amount, now: created)
        try applyDelta(db, accountId: to.id, delta: draft.amount, now: created)
        return (outId, inId)
    }

    private static func insertTransferLeg(
        _ db: Database,
        amount: Int64,
        accountId: Int64,
        billTime: String,
        remark: String?,
        created: String
    ) throws -> Int64 {
        try db.execute(
            sql: """
            INSERT INTO bill
            (amount, type, categoryId, accountId, billTime, remark, createTime, updateTime)
            VALUES (?, 2, NULL, ?, ?, ?, ?, ?)
            """,
            arguments: [amount, accountId, billTime, remark, created, created]
        )
        return db.lastInsertedRowID
    }

    private static func updateTransferLeg(
        _ db: Database,
        id: Int64,
        amount: Int64,
        accountId: Int64,
        billTime: String,
        remark: String?,
        now: String
    ) throws {
        try db.execute(
            sql: """
            UPDATE bill
            SET amount = ?, accountId = ?, billTime = ?, remark = ?, updateTime = ?
            WHERE id = ?
            """,
            arguments: [amount, accountId, billTime, remark, now, id]
        )
    }

    private static func reverseAndDelete(_ db: Database, bill: LedgerBill, now: String) throws {
        try applyDelta(db, accountId: bill.accountId, delta: try negate(bill.balanceDelta), now: now)
        try db.execute(sql: "DELETE FROM bill WHERE id = ?", arguments: [bill.id])
    }

    private static func usableAccount(_ db: Database, id: Int64) throws -> LedgerAccount {
        guard let account = try account(db, id: id) else { throw LedgerRejection(.accountNotFound) }
        if !account.isEnable { throw LedgerRejection(.accountDisabled) }
        return account
    }

    private static func accountForEdit(_ db: Database, previous: Int64, next: Int64) throws -> LedgerAccount {
        guard let account = try account(db, id: next) else { throw LedgerRejection(.accountNotFound) }
        if next != previous && !account.isEnable { throw LedgerRejection(.accountDisabled) }
        return account
    }

    private static func usableCategory(_ db: Database, id: Int64, expected: CategoryType) throws -> LedgerCategory {
        guard let category = try category(db, id: id) else { throw LedgerRejection(.categoryNotFound) }
        if !category.isEnable { throw LedgerRejection(.categoryDisabled) }
        if category.type != expected { throw LedgerRejection(.categoryTypeMismatch) }
        return category
    }

    private static func categoryForEdit(
        _ db: Database,
        previous: Int64?,
        next: Int64,
        expected: CategoryType
    ) throws -> LedgerCategory {
        guard let category = try category(db, id: next) else { throw LedgerRejection(.categoryNotFound) }
        if category.type != expected { throw LedgerRejection(.categoryTypeMismatch) }
        if next != previous && !category.isEnable { throw LedgerRejection(.categoryDisabled) }
        return category
    }

    private static func applyDelta(_ db: Database, accountId: Int64, delta: Int64, now: String) throws {
        if delta == 0 { return }
        guard let account = try account(db, id: accountId) else { throw LedgerRejection(.accountNotFound) }
        guard let next = LedgerMath.adding(account.balance, delta) else {
            throw LedgerRejection(.balanceOverflow)
        }
        try db.execute(
            sql: "UPDATE account SET balance = ?, updateTime = ? WHERE id = ?",
            arguments: [next, now, accountId]
        )
    }

    private static func uniqueTransferTime(_ db: Database, seed: LedgerTimestamp) throws -> String {
        var candidate = seed
        for _ in 0..<1_000 {
            let count = try self.count(
                db,
                sql: "SELECT COUNT(*) FROM bill WHERE type = 2 AND createTime = ?",
                arguments: [candidate.text]
            )
            if count == 0 { return candidate.text }
            candidate = candidate.adding(milliseconds: 1)
        }
        throw LedgerRejection(.ambiguousTransfer)
    }

    private static func singleCounterpart(_ db: Database, bill: LedgerBill) throws -> LedgerBill? {
        let opposite = try negate(bill.amount)
        let rows = try bills(
            db,
            sql: """
            SELECT * FROM bill
            WHERE type = 2 AND createTime = ? AND id != ? AND amount = ?
            """,
            arguments: [bill.createTime, bill.id, opposite]
        )
        switch rows.count {
        case 0: return nil
        case 1: return rows[0]
        default: throw LedgerRejection(.ambiguousTransfer)
        }
    }

    private static func negate(_ value: Int64) throws -> Int64 {
        guard let result = LedgerMath.negating(value) else { throw LedgerRejection(.balanceOverflow) }
        return result
    }

    static func normalize(_ stamp: LedgerTimestamp) throws -> String {
        try LedgerTimestamp.parse(stamp.text).text
    }

    fileprivate static func count(_ db: Database, sql: String, arguments: StatementArguments = []) throws -> Int {
        try Int.fetchOne(db, sql: sql, arguments: arguments) ?? 0
    }

    private static func rewriteAmounts(
        _ db: Database,
        sql: String,
        update: String,
        rate: Decimal,
        now: String
    ) throws {
        var afterId: Int64 = 0
        while true {
            let rows = try Row.fetchAll(db, sql: sql, arguments: [afterId])
            if rows.isEmpty { return }
            for row in rows {
                let id: Int64 = try value(row, "id")
                let amount: Int64 = try value(row, "amount")
                let converted = try LedgerMath.convertMinor(amount, rate: rate)
                if converted != amount {
                    try db.execute(sql: update, arguments: [converted, now, id])
                }
            }
            let last: Int64 = try value(rows[rows.count - 1], "id")
            if last <= afterId { throw LedgerRejection(.balanceOverflow) }
            afterId = last
            if rows.count < 100 { return }
        }
    }
}
