import CogniBalLedger
import SwiftUI
import UserNotifications

enum StatisticsKind: String, CaseIterable, Identifiable {
    case expense
    case income
    case all

    var id: String { rawValue }
    var title: String {
        switch self {
        case .expense: "支出"
        case .income: "收入"
        case .all: "全部"
        }
    }
}

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var month = LedgerTimestamp.now()
    @State private var kind: StatisticsKind = .expense
    @State private var openedCategory: Int64?

    private var symbol: String { model.preferences.currency.symbol }
    private var currentMonth: LedgerTimestamp { .now() }

    var body: some View {
        let range = LedgerPeriods.monthRange(year: month.year, month: month.month)
        let bills = model.snapshot.bills.filter { $0.billTime >= range.start.text && $0.billTime < range.end.text }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                monthBar
                Picker("范围", selection: $kind) {
                    ForEach(StatisticsKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                summary(bills)
                categoryList(bills)
            }
            .padding(16)
        }
        .background(LedgerBackdrop())
        .navigationTitle("统计")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: StatsRoute.reports) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                }
                .accessibilityLabel("报表")
            }
        }
        .sheet(item: $openedCategory) { categoryId in
            NavigationStack {
                billList(bills.filter { $0.categoryId == categoryId && matches(kind, $0) })
                    .navigationTitle(model.snapshot.category(id: categoryId)?.name ?? "分类")
                    .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private var monthBar: some View {
        HStack {
            Button {
                month = shift(month, -1)
            } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            Spacer()
            Text(LedgerFormat.monthTitle(year: month.year, month: month.month))
                .font(.headline)
            Spacer()
            Button {
                month = shift(month, 1)
            } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .disabled(month.year == currentMonth.year && month.month == currentMonth.month)
        }
    }

    private func summary(_ bills: [LedgerBill]) -> some View {
        let income = bills.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amount }
        let expense = bills.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amount }
        let shown: Int64
        let overflow: Bool
        switch kind {
        case .expense:
            shown = expense
            overflow = false
        case .income:
            shown = income
            overflow = false
        case .all:
            let balance = LedgerMath.balance(income: income, expense: expense)
            shown = balance.0
            overflow = balance.1
        }
        return GlassPanel {
            VStack(alignment: .leading, spacing: 8) {
                Text(kind == .all ? "结余" : kind.title)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                AmountText(
                    minor: shown,
                    symbol: symbol,
                    hidden: model.amountsHidden,
                    overflow: overflow,
                    font: .system(size: 34, weight: .bold, design: .rounded)
                )
            }
        }
    }

    private func categoryList(_ bills: [LedgerBill]) -> some View {
        let rows = shares(bills)
        return VStack(alignment: .leading, spacing: 8) {
            if rows.isEmpty {
                GlassPanel {
                    EmptyHint(title: "这个月还没有\(kind.title)", message: "记下账单后会按分类汇总。", systemImage: "chart.pie")
                }
            } else {
                ForEach(rows, id: \.id) { row in
                    Button {
                        openedCategory = row.id
                    } label: {
                        HStack(spacing: 12) {
                            IconBadge(
                                systemName: LedgerSymbol.categorySystemName(for: row.icon),
                                color: Color(ledger: LedgerColor.resolve(storageKey: row.color))
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(row.name).font(.body.weight(.medium))
                                ProgressView(value: row.share)
                            }
                            AmountText(minor: row.amount, symbol: symbol, hidden: model.amountsHidden, font: .body.weight(.semibold))
                        }
                        .padding(12)
                        .ledgerGlass(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func billList(_ bills: [LedgerBill]) -> some View {
        ScrollView {
            VStack(spacing: 8) {
                ForEach(bills) { bill in
                    NavigationLink(value: StatsRoute.detail(bill.id)) {
                        BillRow(bill: bill, snapshot: model.snapshot, symbol: symbol, hidden: model.amountsHidden)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }

    private func shares(_ bills: [LedgerBill]) -> [(id: Int64, name: String, icon: String, color: String, amount: Int64, share: Double)] {
        let filtered = bills.filter { matches(kind, $0) }
        let total = filtered.reduce(Int64(0)) { $0 + $1.amount }
        let grouped = Dictionary(grouping: filtered) { $0.categoryId ?? 0 }
        return grouped.map { key, rows in
            let amount = rows.reduce(Int64(0)) { $0 + $1.amount }
            let category = model.snapshot.category(id: key == 0 ? nil : key)
            let share = total > 0 ? Double(amount) / Double(total) : 0
            return (key, category?.name ?? "未分类", category?.icon ?? "more_horiz", category?.color ?? "gray", amount, share)
        }
        .sorted { $0.amount > $1.amount }
    }

    private func matches(_ kind: StatisticsKind, _ bill: LedgerBill) -> Bool {
        switch kind {
        case .expense: bill.type == .expense
        case .income: bill.type == .income
        case .all: bill.type != .transfer
        }
    }

    private func shift(_ stamp: LedgerTimestamp, _ months: Int) -> LedgerTimestamp {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: stamp.year, month: stamp.month, day: 1)) ?? Date()
        let next = calendar.date(byAdding: .month, value: months, to: date) ?? date
        let parts = calendar.dateComponents([.year, .month], from: next)
        return LedgerTimestamp(
            year: parts.year ?? stamp.year,
            month: parts.month ?? stamp.month,
            day: 1, hour: 0, minute: 0, second: 0, millisecond: 0
        )
    }
}

extension Int64: @retroactive Identifiable {
    public var id: Int64 { self }
}

struct ReportsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var months = 6

    var body: some View {
        let rows = series(months)
        let peak = rows.map { max($0.income, $0.expense) }.max() ?? 1
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("跨度", selection: $months) {
                    Text("6 个月").tag(6)
                    Text("12 个月").tag(12)
                }
                .pickerStyle(.segmented)
                GlassPanel {
                    HStack(alignment: .bottom, spacing: 8) {
                        ForEach(rows, id: \.key) { row in
                            VStack(spacing: 4) {
                                bar(value: row.income, peak: peak, opacity: 0.45)
                                bar(value: row.expense, peak: peak, opacity: 1)
                                Text("\(row.month)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: 180)
                }
                ForEach(rows, id: \.key) { row in
                    HStack {
                        Text(row.key).font(.subheadline)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            AmountText(minor: row.income, symbol: model.preferences.currency.symbol, hidden: model.amountsHidden, font: .caption)
                            AmountText(minor: -row.expense, symbol: model.preferences.currency.symbol, hidden: model.amountsHidden, font: .caption)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .padding(16)
        }
        .background(LedgerBackdrop())
        .navigationTitle("报表")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func bar(value: Int64, peak: Int64, opacity: Double) -> some View {
        let ratio = peak > 0 ? CGFloat(value) / CGFloat(peak) : 0
        return RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.primary.opacity(opacity))
            .frame(height: max(4, 72 * ratio))
    }

    private func series(_ count: Int) -> [(key: String, month: Int, income: Int64, expense: Int64)] {
        let today = LedgerTimestamp.now()
        return (0..<count).reversed().map { offset in
            let stamp = shift(today, -offset)
            let range = LedgerPeriods.monthRange(year: stamp.year, month: stamp.month)
            let bills = model.snapshot.bills.filter { $0.billTime >= range.start.text && $0.billTime < range.end.text }
            let income = bills.filter { $0.type == .income }.reduce(Int64(0)) { $0 + $1.amount }
            let expense = bills.filter { $0.type == .expense }.reduce(Int64(0)) { $0 + $1.amount }
            return (LedgerFormat.monthTitle(year: stamp.year, month: stamp.month), stamp.month, income, expense)
        }
    }

    private func shift(_ stamp: LedgerTimestamp, _ months: Int) -> LedgerTimestamp {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: stamp.year, month: stamp.month, day: 1)) ?? Date()
        let next = calendar.date(byAdding: .month, value: months, to: date) ?? date
        let parts = calendar.dateComponents([.year, .month], from: next)
        return LedgerTimestamp(year: parts.year ?? stamp.year, month: parts.month ?? stamp.month, day: 1, hour: 0, minute: 0, second: 0, millisecond: 0)
    }
}

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel
    @State private var month = LedgerTimestamp.now()
    @State private var selectedDay: String?

    var body: some View {
        let range = LedgerPeriods.monthRange(year: month.year, month: month.month)
        let days = daily(range)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button { month = shift(month, -1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    Spacer()
                    Text(LedgerFormat.monthTitle(year: month.year, month: month.month)).font(.headline)
                    Spacer()
                    Button { month = shift(month, 1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                        .disabled(isFuture(shift(month, 1)))
                }
                calendarGrid(days)
                if let selectedDay {
                    let rows = model.snapshot.bills.filter { $0.billTime.hasPrefix(selectedDay) && $0.type != .transfer }
                    Text(selectedDay).font(.headline)
                    if rows.isEmpty {
                        Text("这一天没有收支。").foregroundStyle(.secondary)
                    } else {
                        ForEach(rows) { bill in
                            BillRow(bill: bill, snapshot: model.snapshot, symbol: model.preferences.currency.symbol, hidden: model.amountsHidden)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(LedgerBackdrop())
        .navigationTitle("总览")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func calendarGrid(_ days: [String: (income: Int64, expense: Int64)]) -> some View {
        let first = weekdayOffset(month)
        let length = daysInMonth(month)
        let cells = Array(repeating: "", count: first) + (1...length).map { day in
            String(format: "%04d-%02d-%02d", month.year, month.month, day)
        }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
            ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in
                Text(label).font(.caption2).foregroundStyle(.secondary).frame(height: 24)
            }
            ForEach(Array(cells.enumerated()), id: \.offset) { _, key in
                if key.isEmpty {
                    Color.clear.frame(height: 44)
                } else {
                    let totals = days[key]
                    Button {
                        selectedDay = key
                    } label: {
                        VStack(spacing: 2) {
                            Text(String(Int(key.suffix(2)) ?? 0))
                                .font(.caption.weight(.semibold))
                            Circle()
                                .fill(Color.primary.opacity((totals?.expense ?? 0) > 0 ? 0.8 : 0.15))
                                .frame(width: 6, height: 6)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(selectedDay == key ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(8)
        .ledgerGlass(cornerRadius: 20)
    }

    private func daily(_ range: (start: LedgerTimestamp, end: LedgerTimestamp)) -> [String: (income: Int64, expense: Int64)] {
        var result: [String: (income: Int64, expense: Int64)] = [:]
        for bill in model.snapshot.bills where bill.billTime >= range.start.text && bill.billTime < range.end.text {
            let day = String(bill.billTime.prefix(10))
            var current = result[day] ?? (0, 0)
            if bill.type == .income { current.income += bill.amount }
            if bill.type == .expense { current.expense += bill.amount }
            result[day] = current
        }
        return result
    }

    private func weekdayOffset(_ stamp: LedgerTimestamp) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: stamp.year, month: stamp.month, day: 1)) ?? Date()
        let weekday = calendar.component(.weekday, from: date)
        return (weekday + 5) % 7
    }

    private func daysInMonth(_ stamp: LedgerTimestamp) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: stamp.year, month: stamp.month, day: 1)) ?? Date()
        return calendar.range(of: .day, in: .month, for: date)?.count ?? 30
    }

    private func shift(_ stamp: LedgerTimestamp, _ months: Int) -> LedgerTimestamp {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let date = calendar.date(from: DateComponents(year: stamp.year, month: stamp.month, day: 1)) ?? Date()
        let next = calendar.date(byAdding: .month, value: months, to: date) ?? date
        let parts = calendar.dateComponents([.year, .month], from: next)
        return LedgerTimestamp(year: parts.year ?? stamp.year, month: parts.month ?? stamp.month, day: 1, hour: 0, minute: 0, second: 0, millisecond: 0)
    }

    private func isFuture(_ stamp: LedgerTimestamp) -> Bool {
        let today = LedgerTimestamp.now()
        return stamp.year > today.year || (stamp.year == today.year && stamp.month > today.month)
    }
}

struct AssetsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let assets = LedgerMath.assetSnapshot(model.snapshot.accounts)
        let symbol = model.preferences.currency.symbol
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                GlassPanel {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("净资产").font(.subheadline).foregroundStyle(.secondary)
                        AmountText(minor: assets.net, symbol: symbol, hidden: model.amountsHidden, overflow: assets.netOverflow, font: .system(size: 36, weight: .bold, design: .rounded))
                        HStack {
                            metric("资产", assets.assets, assets.assetsOverflow)
                            metric("负债", assets.liabilities, assets.liabilitiesOverflow)
                        }
                    }
                }
                group("资产账户", assets.assetAccounts)
                group("信用卡欠款", assets.liabilityAccounts)
            }
            .padding(16)
        }
        .background(LedgerBackdrop())
        .navigationTitle("资产")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink(value: AssetRoute.editor(nil)) {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新建账户")
            }
        }
    }

    private func metric(_ title: String, _ amount: Int64, _ overflow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            AmountText(minor: amount, symbol: model.preferences.currency.symbol, hidden: model.amountsHidden, overflow: overflow, font: .headline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func group(_ title: String, _ accounts: [LedgerAccount]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            if accounts.isEmpty {
                Text("这里还没有账户。").font(.subheadline).foregroundStyle(.secondary)
            } else {
                ForEach(accounts) { account in
                    NavigationLink(value: AssetRoute.editor(account.id)) {
                        HStack {
                            IconBadge(
                                systemName: LedgerSymbol.accountSystemName(for: account.icon),
                                color: Color(ledger: LedgerColor.resolve(storageKey: account.color))
                            )
                            VStack(alignment: .leading) {
                                Text(account.name).font(.body.weight(.medium))
                                Text(account.isEnable ? AccountPalette.title(for: account.type) : "已停用")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            AmountText(minor: absAmount(account), symbol: model.preferences.currency.symbol, hidden: model.amountsHidden, font: .body.weight(.semibold))
                        }
                        .padding(12)
                        .ledgerGlass(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func absAmount(_ account: LedgerAccount) -> Int64 {
        if LedgerMath.isLiability(account), let debt = LedgerMath.negating(account.balance) {
            return debt
        }
        return account.balance
    }
}

struct BudgetView: View {
    @EnvironmentObject private var model: AppModel
    @State private var editing: LedgerBudget?
    @State private var creating = false

    private var today: String { LedgerTimestamp.now().text }

    var body: some View {
        let current = model.snapshot.budgets.filter {
            LedgerMath.contains(start: $0.periodStart, end: $0.periodEnd, moment: today)
        }
        let history = model.snapshot.budgets.filter {
            !LedgerMath.contains(start: $0.periodStart, end: $0.periodEnd, moment: today)
        }
        List {
            Section {
                Toggle("首页显示预算", isOn: $model.preferences.budgetHomeVisible)
                Toggle("接近预算时通知", isOn: notifyBinding)
            }
            Section("当前周期") {
                if current.isEmpty {
                    Text("这个周期还没有预算").foregroundStyle(.secondary)
                } else {
                    ForEach(current) { budget in
                        Button { editing = budget } label: { budgetLine(budget) }
                    }
                }
            }
            if !history.isEmpty {
                Section("更早的预算") {
                    ForEach(history) { budget in
                        budgetLine(budget)
                    }
                }
            }
        }
        .navigationTitle("预算")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("添加") { creating = true }
            }
        }
        .sheet(isPresented: $creating) {
            BudgetEditor(existing: nil)
        }
        .sheet(item: $editing) { budget in
            BudgetEditor(existing: budget)
        }
    }

    private var notifyBinding: Binding<Bool> {
        Binding(
            get: { model.preferences.budgetNotify },
            set: { enabled in
                model.preferences.budgetNotify = enabled
                if enabled {
                    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
                }
            }
        )
    }

    private func budgetLine(_ budget: LedgerBudget) -> some View {
        let spent = model.snapshot.spentByBudgetId[budget.id] ?? 0
        let name = budget.budgetType == .global
            ? "总预算"
            : (model.snapshot.category(id: budget.categoryId)?.name ?? "未命名分类")
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                Spacer()
                Text(budget.isEnable ? "启用" : "停用")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: LedgerMath.progress(spent: spent, limit: budget.limitAmount))
            HStack {
                AmountText(minor: spent, symbol: model.preferences.currency.symbol, hidden: model.amountsHidden, font: .caption)
                Spacer()
                AmountText(minor: budget.limitAmount, symbol: model.preferences.currency.symbol, hidden: model.amountsHidden, font: .caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct BudgetEditor: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    var existing: LedgerBudget?

    @State private var global = true
    @State private var categoryId: Int64?
    @State private var amount = ""
    @State private var alert = 80.0
    @State private var period: BudgetPeriodType = .month
    @State private var enabled = true

    var body: some View {
        NavigationStack {
            Form {
                Picker("范围", selection: $global) {
                    Text("总预算").tag(true)
                    Text("分类").tag(false)
                }
                .pickerStyle(.segmented)
                if !global {
                    Picker("分类", selection: $categoryId) {
                        Text("选择分类").tag(Optional<Int64>.none)
                        ForEach(model.snapshot.categories.filter { $0.type == .expense && $0.isEnable }) { category in
                            Text(category.name).tag(Optional(category.id))
                        }
                    }
                }
                TextField("金额", text: $amount)
                    .keyboardType(.decimalPad)
                Picker("周期", selection: $period) {
                    Text("周").tag(BudgetPeriodType.week)
                    Text("月").tag(BudgetPeriodType.month)
                    Text("季").tag(BudgetPeriodType.quarter)
                    Text("年").tag(BudgetPeriodType.year)
                }
                Stepper(value: $alert, in: 50...100, step: 5) {
                    Text("预警线 \(Int(alert))%")
                }
                if existing != nil {
                    Toggle("启用", isOn: $enabled)
                }
            }
            .navigationTitle(existing == nil ? "新建预算" : "编辑预算")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存", action: save) }
                if existing != nil {
                    ToolbarItem(placement: .destructiveAction) {
                        Button("删除", role: .destructive) {
                            if let existing { model.perform { try $0.deleteBudget(existing.id) } }
                            if model.notice == nil { dismiss() }
                        }
                    }
                }
            }
            .onAppear(perform: load)
        }
        .presentationDetents([.medium, .large])
    }

    private func load() {
        guard let existing else { return }
        global = existing.budgetType == .global
        categoryId = existing.categoryId
        amount = LedgerMoney.formatMinor(existing.limitAmount)
        alert = Double(existing.alertPercent)
        period = existing.periodType
        enabled = existing.isEnable
    }

    private func save() {
        guard let parsed = LedgerMoney.parseMajor(amount), parsed > 0 else {
            model.notice = LedgerReject.invalidAmount.hint
            return
        }
        let anchor = LedgerTimestamp.now()
        let range = LedgerPeriods.around(period, anchor: anchor)
        let draft = BudgetDraft(
            budgetType: global ? .global : .category,
            categoryId: global ? nil : categoryId,
            limitAmount: parsed,
            alertPercent: Int(alert),
            periodType: period,
            cycleDay: period == .month ? 1 : nil,
            periodStart: existing.flatMap { try? LedgerTimestamp.parse($0.periodStart) } ?? range.start,
            periodEnd: existing.flatMap { try? LedgerTimestamp.parse($0.periodEnd) } ?? range.end,
            remark: nil
        )
        model.perform { store in
            if let existing {
                try store.updateBudget(existing.id, draft: draft, enabled: enabled)
            } else {
                _ = try store.insertBudget(draft, enabled: true)
            }
        }
        if model.notice == nil { dismiss() }
    }
}
