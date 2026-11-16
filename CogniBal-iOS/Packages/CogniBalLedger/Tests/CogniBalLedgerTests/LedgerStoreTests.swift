import XCTest
@testable import CogniBalLedger

final class LedgerStoreTests: XCTestCase {
    func testStartupSeedsAccountAndCategories() throws {
        let store = try makeStore()
        try store.prepareForLaunch(defaultAccountName: "默认账户", rememberedAccountId: nil)
        let snapshot = try store.loadSnapshot()
        XCTAssertEqual(snapshot.accounts.count, 1)
        XCTAssertEqual(snapshot.accounts[0].name, "默认账户")
        XCTAssertTrue(snapshot.accounts[0].isDefault)
        XCTAssertEqual(snapshot.accounts[0].balance, 0)
        XCTAssertEqual(snapshot.categories.filter { $0.type == .expense }.count, 16)
        XCTAssertEqual(snapshot.categories.filter { $0.type == .income }.count, 9)
        try store.prepareForLaunch(defaultAccountName: "另一个", rememberedAccountId: nil)
        XCTAssertEqual(try store.loadSnapshot().accounts.count, 1)
    }

    func testExpenseAndTransferKeepBalances() throws {
        let store = try makeStore()
        try store.prepareForLaunch(defaultAccountName: "现金", rememberedAccountId: nil)
        let cash = try store.loadSnapshot().accounts[0].id
        let card = try store.insertAccount(
            AccountDraft(name: "工资卡", icon: "bank", color: "blue", type: .debitCard, remark: nil),
            openingBalance: 10_000
        )
        let food = try XCTUnwrap(try store.loadSnapshot().categories.first { $0.name == "餐饮" })
        _ = try store.insertEntry(EntryDraft(
            type: .expense,
            amount: 1_250,
            categoryId: food.id,
            accountId: cash,
            billTime: try LedgerTimestamp.parse("2026-11-16T12:00:00.000"),
            remark: "午饭"
        ))
        let pair = try store.insertTransfer(TransferDraft(
            amount: 500,
            fromAccountId: card,
            toAccountId: cash,
            billTime: try LedgerTimestamp.parse("2026-11-16T13:00:00.000"),
            remark: nil
        ))
        let accounts = Dictionary(uniqueKeysWithValues: try store.loadSnapshot().accounts.map { ($0.id, $0.balance) })
        XCTAssertEqual(accounts[cash], -1_250 + 500)
        XCTAssertEqual(accounts[card], 10_000 - 500)
        try store.deleteBill(pair.out)
        let afterDelete = Dictionary(uniqueKeysWithValues: try store.loadSnapshot().accounts.map { ($0.id, $0.balance) })
        XCTAssertEqual(afterDelete[cash], -1_250)
        XCTAssertEqual(afterDelete[card], 10_000)
        XCTAssertEqual(try store.loadSnapshot().bills.filter { $0.type == .transfer }.count, 0)
    }

    func testBudgetOverlapAndCurrencyRoundTrip() throws {
        let store = try makeStore()
        try store.prepareForLaunch(defaultAccountName: "现金", rememberedAccountId: nil)
        let now = try LedgerTimestamp.parse("2026-11-16T08:00:00.000")
        let range = LedgerPeriods.around(.month, anchor: now, timeZone: TimeZone(secondsFromGMT: 0)!)
        let draft = BudgetDraft(
            budgetType: .global,
            categoryId: nil,
            limitAmount: 20_000,
            alertPercent: 80,
            periodType: .month,
            periodStart: range.start,
            periodEnd: range.end,
            remark: nil
        )
        _ = try store.insertBudget(draft)
        XCTAssertThrowsError(try store.insertBudget(draft)) { error in
            XCTAssertEqual((error as? LedgerRejection)?.reason, .budgetOverlap)
        }
        try store.convertCurrency(rate: Decimal(string: "2")!, code: "USD")
        let snapshot = try store.loadSnapshot()
        XCTAssertEqual(snapshot.currencyCode, "USD")
        XCTAssertEqual(snapshot.budgets[0].limitAmount, 40_000)
        let archive = try store.exportBackupArchive()
        let restored = try makeStore()
        try restored.importBackupArchive(archive)
        let again = try restored.loadSnapshot()
        XCTAssertEqual(again.accounts.map(\.name), snapshot.accounts.map(\.name))
        XCTAssertEqual(again.budgets.map(\.limitAmount), snapshot.budgets.map(\.limitAmount))
        XCTAssertEqual(again.categories.count, snapshot.categories.count)
    }

    private func makeStore() throws -> LedgerStore {
        LedgerStore(database: try LedgerDatabase.openInMemory())
    }
}
