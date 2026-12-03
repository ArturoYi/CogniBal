import CogniBalLedger
import SwiftUI

extension LedgerSnapshot {
    var orderedAccounts: [LedgerAccount] {
        accounts.sorted { left, right in
            if left.isEnable != right.isEnable { return left.isEnable && !right.isEnable }
            return left.id < right.id
        }
    }

    func account(id: Int64?) -> LedgerAccount? {
        accounts.first { $0.id == id }
    }

    func category(id: Int64?) -> LedgerCategory? {
        categories.first { $0.id == id }
    }

    var currentAccountId: Int64? {
        orderedAccounts.first { $0.isDefault }?.id ?? orderedAccounts.first?.id
    }
}

struct BillHomeView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    var onAdd: () -> Void

    private var today: LedgerTimestamp { .now() }
    private var symbol: String { model.preferences.currency.symbol }
    private var ink: AccentInk { model.preferences.accent.ink(for: colorScheme) }

    var body: some View {
        let snapshot = model.snapshot
        let current = snapshot.account(id: snapshot.currentAccountId)
        let assets = LedgerMath.assetSnapshot(snapshot.accounts)
        let month = monthFigures(snapshot, accountId: current?.id, today: today)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                heroCard(snapshot, assets: assets, month: month)
                if model.preferences.budgetHomeVisible {
                    budgetCard(snapshot)
                }
                recentSection(snapshot, accountId: current?.id)
            }
            .padding(16)
        }
        .background(LedgerBackdrop())
        .ledgerRootTitle("记账")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(action: onAdd) {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("记一笔")
            }
        }
    }

    private func heroCard(
        _ snapshot: LedgerSnapshot,
        assets: AssetSnapshot,
        month: (income: Int64, expense: Int64, balance: Int64, overflow: Bool)
    ) -> some View {
        let current = snapshot.account(id: snapshot.currentAccountId)
        return GlassPanel {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    accountMenu(snapshot, current: current)
                    addAccountButton
                }
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("总资产")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        AmountText(
                            minor: assets.net,
                            symbol: symbol,
                            hidden: model.amountsHidden,
                            overflow: assets.netOverflow,
                            font: .system(size: 40, weight: .bold, design: .rounded)
                        )
                    }
                    Spacer(minLength: 8)
                    Button {
                        model.amountsHidden.toggle()
                    } label: {
                        Image(systemName: model.amountsHidden ? "eye.slash" : "eye")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(model.amountsHidden ? "显示金额" : "隐藏金额")
                }
                HStack(spacing: 16) {
                    figure("本月收入", month.income, false)
                    figure("本月支出", month.expense, false)
                    figure("本月结余", month.balance, month.overflow)
                }
            }
        }
    }

    private func accountMenu(_ snapshot: LedgerSnapshot, current: LedgerAccount?) -> some View {
        Menu {
            ForEach(snapshot.orderedAccounts) { account in
                Button {
                    model.perform { try $0.setDisplayedAccount(account.id) }
                } label: {
                    if account.id == current?.id {
                        Label(accountTitle(account), systemImage: "checkmark")
                    } else {
                        Text(accountTitle(account))
                    }
                }
            }
        } label: {
            HStack(spacing: 8) {
                IconBadge(
                    systemName: LedgerSymbol.accountSystemName(for: current?.icon ?? "other"),
                    color: ink.primary,
                    size: 32
                )
                Text(current.map(accountTitle) ?? "还没有账户")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if !snapshot.orderedAccounts.isEmpty {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .disabled(snapshot.orderedAccounts.isEmpty)
        .accessibilityLabel("切换账户")
        .accessibilityValue(current?.name ?? "还没有账户")
    }

    private var addAccountButton: some View {
        NavigationLink(value: BillRoute.editor(nil)) {
            Image(systemName: "plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(ink.primary)
                .frame(width: 32, height: 32)
                .background(ink.primary.opacity(colorScheme == .light ? 0.12 : 0.22), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("新建账户")
    }

    private func accountTitle(_ account: LedgerAccount) -> String {
        account.isEnable ? account.name : "\(account.name) · 已停用"
    }

    private func figure(_ title: String, _ amount: Int64, _ overflow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            AmountText(minor: amount, symbol: symbol, hidden: model.amountsHidden, overflow: overflow, font: .headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func budgetCard(_ snapshot: LedgerSnapshot) -> some View {
        let budget = snapshot.budgets.first { item in
            item.budgetType == .global && item.isEnable &&
                LedgerMath.contains(start: item.periodStart, end: item.periodEnd, moment: today.text)
        }
        return GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("预算")
                        .font(.headline)
                    Spacer()
                    NavigationLink("管理", value: BillRoute.budget)
                        .font(.subheadline)
                }
                if let budget {
                    let spent = snapshot.spentByBudgetId[budget.id] ?? 0
                    let progress = LedgerMath.progress(spent: spent, limit: budget.limitAmount)
                    ProgressView(value: progress)
                        .tint(ink.primary)
                    HStack {
                        AmountText(minor: spent, symbol: symbol, hidden: model.amountsHidden, font: .subheadline.weight(.semibold))
                        Spacer()
                        AmountText(minor: budget.limitAmount, symbol: symbol, hidden: model.amountsHidden, font: .subheadline)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("这个周期还没有预算")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func recentSection(_ snapshot: LedgerSnapshot, accountId: Int64?) -> some View {
        let start = LedgerPeriods.addingDays(LedgerPeriods.startOfDay(today), -6, timeZone: .current).text
        let end = LedgerPeriods.dayRange(today).end.text
        let rows = snapshot.bills.filter { bill in
            bill.accountId == accountId && bill.billTime >= start && bill.billTime < end
        }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("最近交易")
                    .font(.headline)
                Spacer()
                if let accountId {
                    NavigationLink("全部", value: BillRoute.history(accountId))
                        .font(.subheadline)
                }
            }
            if rows.isEmpty {
                GlassPanel {
                    EmptyHint(title: "这 7 天还没有账单", message: "记一笔之后会出现在这里。", systemImage: "book.closed")
                }
            } else {
                ForEach(group(rows), id: \.day) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(LedgerFormat.dayTitle(group.day + "T00:00:00.000", today: today))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(group.bills) { bill in
                            NavigationLink(value: BillRoute.detail(bill.id)) {
                                BillRow(bill: bill, snapshot: snapshot, symbol: symbol, hidden: model.amountsHidden)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func group(_ bills: [LedgerBill]) -> [(day: String, bills: [LedgerBill])] {
        let grouped = Dictionary(grouping: bills) { String($0.billTime.prefix(10)) }
        return grouped.keys.sorted(by: >).map { day in
            (day, (grouped[day] ?? []).sorted { $0.billTime == $1.billTime ? $0.id > $1.id : $0.billTime > $1.billTime })
        }
    }

    private func monthFigures(_ snapshot: LedgerSnapshot, accountId: Int64?, today: LedgerTimestamp) -> (income: Int64, expense: Int64, balance: Int64, overflow: Bool) {
        let range = LedgerPeriods.monthRange(year: today.year, month: today.month)
        let rows = snapshot.bills.filter { bill in
            bill.accountId == accountId && bill.billTime >= range.start.text && bill.billTime < range.end.text
        }
        let income = rows.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amount }
        let expense = rows.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amount }
        let balance = LedgerMath.balance(income: income, expense: expense)
        return (income, expense, balance.0, balance.1)
    }
}

struct BillRow: View {
    var bill: LedgerBill
    var snapshot: LedgerSnapshot
    var symbol: String
    var hidden: Bool

    var body: some View {
        let category = snapshot.category(id: bill.categoryId)
        let title = bill.type == .transfer ? "转账" : (category?.name ?? "未分类")
        let icon = bill.type == .transfer ? "arrow.left.arrow.right" : LedgerSymbol.categorySystemName(for: category?.icon ?? "")
        let color = Color(ledger: LedgerColor.resolve(storageKey: category?.color ?? "teal"))
        HStack(spacing: 12) {
            IconBadge(systemName: icon, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(LedgerFormat.clock(bill.billTime))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let remark = trimmedRemark {
                    Text(remark)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            AmountText(minor: signed, symbol: symbol, hidden: hidden, font: .body.weight(.semibold))
        }
        .padding(12)
        .ledgerGlass(cornerRadius: 16)
    }

    private var signed: Int64 {
        switch bill.type {
        case .expense: -bill.amount
        case .income: bill.amount
        case .transfer: bill.amount
        }
    }

    private var trimmedRemark: String? {
        let remark = bill.remark?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return remark.isEmpty ? nil : remark
    }
}

struct BillHistoryView: View {
    @EnvironmentObject private var model: AppModel
    var accountId: Int64

    var body: some View {
        let rows = model.snapshot.bills.filter { $0.accountId == accountId }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if rows.isEmpty {
                    EmptyHint(title: "还没有账单", message: "这个账户还没有记下收支。", systemImage: "tray")
                } else {
                    ForEach(months(rows), id: \.title) { month in
                        Text(month.title)
                            .font(.headline)
                        ForEach(month.bills) { bill in
                            NavigationLink(value: BillRoute.detail(bill.id)) {
                                BillRow(
                                    bill: bill,
                                    snapshot: model.snapshot,
                                    symbol: model.preferences.currency.symbol,
                                    hidden: model.amountsHidden
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(LedgerBackdrop())
        .navigationTitle("全部账单")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func months(_ bills: [LedgerBill]) -> [(title: String, bills: [LedgerBill])] {
        let grouped = Dictionary(grouping: bills) { String($0.billTime.prefix(7)) }
        return grouped.keys.sorted(by: >).map { key in
            let parts = key.split(separator: "-")
            let title = parts.count == 2 ? "\(parts[0])年\(Int(parts[1]) ?? 0)月" : key
            let rows = (grouped[key] ?? []).sorted { $0.billTime == $1.billTime ? $0.id > $1.id : $0.billTime > $1.billTime }
            return (title, rows)
        }
    }
}

struct BillDetailView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var billId: Int64
    var onEdit: (BillType, Int64) -> Void
    @State private var confirmingDelete = false

    var body: some View {
        let bill = model.snapshot.bills.first { $0.id == billId }
        Group {
            if let bill {
                detail(bill)
            } else {
                EmptyHint(title: "找不到这笔账", message: "它可能已经被删掉了。", systemImage: "doc")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LedgerBackdrop())
        .navigationTitle("账单")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let bill {
                ToolbarItem(placement: .primaryAction) {
                    Button("修改") { onEdit(bill.type, bill.id) }
                }
            }
        }
        .confirmationDialog("删除这笔账？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                model.perform { try $0.deleteBill(billId) }
                dismiss()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("删除后会把金额退回账户。转账的两条会一起删。")
        }
    }

    private func detail(_ bill: LedgerBill) -> some View {
        let category = model.snapshot.category(id: bill.categoryId)
        let account = model.snapshot.account(id: bill.accountId)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(bill.type == .transfer ? "转账" : (category?.name ?? "未分类"))
                            .font(.headline)
                        AmountText(
                            minor: bill.type == .expense ? -bill.amount : bill.amount,
                            symbol: model.preferences.currency.symbol,
                            hidden: model.amountsHidden,
                            font: .system(size: 36, weight: .bold, design: .rounded)
                        )
                        labeled("账户", account?.name ?? "未知账户")
                        labeled("时间", LedgerFormat.dayTitle(bill.billTime, today: .now()) + " " + LedgerFormat.clock(bill.billTime))
                        if let remark = bill.remark, !remark.isEmpty {
                            labeled("备注", remark)
                        }
                    }
                }
                Button("删除", role: .destructive) { confirmingDelete = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(16)
        }
    }

    private func labeled(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value)
        }
        .font(.subheadline)
    }
}

struct AccountEditorView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var accountId: Int64?

    @State private var name = ""
    @State private var type: AccountType = .cash
    @State private var color = "teal"
    @State private var remark = ""
    @State private var opening = ""
    @State private var enabled = true
    @State private var confirmingDelete = false

    var body: some View {
        Form {
            Section("账户") {
                TextField("名称", text: $name)
                Picker("类型", selection: $type) {
                    ForEach(AccountType.allCases, id: \.self) { item in
                        Text(AccountPalette.title(for: item)).tag(item)
                    }
                }
                colorRow
                TextField("备注", text: $remark)
            }
            if accountId == nil {
                Section("期初余额") {
                    TextField("0.00", text: $opening)
                        .keyboardType(.numbersAndPunctuation)
                }
            } else {
                Section {
                    Toggle("可用", isOn: $enabled)
                } footer: {
                    Text("停用后不能记新账，历史账单还在。")
                }
                Section {
                    Button("删除账户", role: .destructive) { confirmingDelete = true }
                }
            }
        }
        .navigationTitle(accountId == nil ? "新建账户" : "编辑账户")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存", action: save)
            }
        }
        .onAppear(perform: load)
        .confirmationDialog("删除这个账户？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("删除", role: .destructive) {
                guard let accountId else { return }
                model.perform { try $0.deleteAccount(accountId) }
                if model.notice == nil { dismiss() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var colorRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AccountPalette.keys, id: \.self) { key in
                    Button {
                        color = key
                    } label: {
                        Circle()
                            .fill(Color(ledger: LedgerColor.resolve(storageKey: key)))
                            .frame(width: 28, height: 28)
                            .overlay {
                                if color == key {
                                    Circle().strokeBorder(Color.primary, lineWidth: 2)
                                }
                            }
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(key)
                }
            }
        }
    }

    private func load() {
        guard let account = model.snapshot.account(id: accountId) else { return }
        name = account.name
        type = account.type
        color = account.color
        remark = account.remark ?? ""
        enabled = account.isEnable
    }

    private func save() {
        let draft = AccountDraft(
            name: name,
            icon: AccountPalette.icon(for: type),
            color: color,
            type: type,
            remark: remark
        )
        if let accountId {
            let wasEnabled = model.snapshot.account(id: accountId)?.isEnable
            model.perform { store in
                try store.updateAccount(accountId, draft: draft)
                if wasEnabled != enabled {
                    try store.setAccountEnabled(accountId, enabled: enabled)
                }
            }
        } else {
            guard let balance = LedgerMoney.parseMajor(opening) else {
                model.notice = LedgerReject.invalidAmount.hint
                return
            }
            model.perform { store in
                _ = try store.insertAccount(draft, openingBalance: balance)
            }
        }
        if model.notice == nil { dismiss() }
    }
}
