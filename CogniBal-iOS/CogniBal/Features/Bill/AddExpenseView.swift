import CogniBalLedger
import SwiftUI
import UIKit

struct AddExpenseView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    var request: EntryRequest

    @State private var type: BillType
    @State private var amount = ""
    @State private var categoryId: Int64?
    @State private var accountId: Int64?
    @State private var toAccountId: Int64?
    @State private var date = Date()
    @State private var remark = ""
    @State private var creatingCategory = false
    @State private var categoryName = ""
    @State private var categoryIcon = "restaurant"
    @State private var confirmEdit = false
    @State private var overBudget = false
    @State private var pendingImpacts: [BudgetImpact] = []
    @State private var pendingAmount: Int64 = 0
    @State private var missing = false
    @State private var issue: String?
    @State private var picking: AccountSlot?
    @FocusState private var remarkFocused: Bool

    init(request: EntryRequest) {
        self.request = request
        _type = State(initialValue: request.type)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if missing {
                    Text("找不到这笔账。")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            typePicker
                            amountHero
                            if type == .transfer {
                                transferBody
                            } else {
                                categorySection
                                accountPill
                            }
                            remarkField
                            DatePicker("时间", selection: $date)
                                .datePickerStyle(.compact)
                        }
                        .padding(16)
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .background(LedgerBackdrop())
            .navigationTitle(request.billId == nil ? "记一笔" : "修改账单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if showKeypad {
                    AmountKeypad(
                        amount: amount,
                        compact: verticalSizeClass == .compact,
                        onChange: { next in
                            amount = next
                            issue = nil
                        },
                        onInvalid: { issue = "合计超出范围。" },
                        onDone: save
                    )
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 8)
                    .frame(maxWidth: 560)
                    .frame(maxWidth: .infinity)
                    .background(Color(.systemBackground).ignoresSafeArea(edges: .bottom))
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.22), value: showKeypad)
            .onAppear(perform: load)
            .onChange(of: type) { newType in
                guard request.billId == nil else { return }
                categoryId = nil
                issue = nil
                if newType == .transfer { ensureTransferAccounts() }
            }
            .sheet(isPresented: $creatingCategory) { categorySheet }
            .sheet(item: $picking) { slot in
                accountSheet(slot)
            }
            .confirmationDialog("覆盖原来的账单？", isPresented: $confirmEdit, titleVisibility: .visible) {
                Button("保存", action: commit)
                Button("取消", role: .cancel) {}
            }
            .confirmationDialog("这笔支出会超出预算", isPresented: $overBudget, titleVisibility: .visible) {
                Button("仍然记下", action: acceptOver)
                Button("返回修改", role: .cancel) {}
            } message: {
                Text(overMessage)
            }
        }
    }

    private var showKeypad: Bool {
        guard !missing, !remarkFocused else { return false }
        if type == .transfer { return transferAccounts.count >= 2 }
        return categoryId != nil
    }

    private var symbol: String { model.preferences.currency.symbol }

    private var typePicker: some View {
        Picker("类型", selection: $type) {
            Text("支出").tag(BillType.expense)
            Text("收入").tag(BillType.income)
            Text("转账").tag(BillType.transfer)
        }
        .pickerStyle(.segmented)
        .disabled(request.billId != nil)
    }

    private var amountHero: some View {
        let display = amount.isEmpty ? "0.00" : LedgerMoney.formatAmountExpression(amount)
        return VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(symbol)
                    .font(.title2.weight(.bold))
                Text(display)
                    .font(.system(size: verticalSizeClass == .compact ? 32 : 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.45)
            }
            .foregroundStyle(amount.isEmpty ? Color.secondary.opacity(0.55) : Color.primary)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("金额 \(symbol)\(display)")

            if amount.contains("+") {
                if let total = LedgerMoney.amountExpressionTotal(amount) {
                    Text("合计 \(symbol)\(total)")
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text("合计超出范围")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
            if let issue {
                Text(issue)
                    .font(.subheadline)
                    .foregroundStyle(Color.accentColor)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private var transferBody: some View {
        Group {
            if transferAccounts.count < 2 {
                GlassPanel {
                    EmptyHint(
                        title: "转账至少需要两个账户",
                        message: "再建一个账户后，才能在账户之间转账。",
                        systemImage: "arrow.left.arrow.right"
                    )
                }
            } else {
                HStack(spacing: 8) {
                    transferCard("转出", account: account(id: accountId), slot: .outgoing)
                    Image(systemName: "arrow.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 32, height: 32)
                        .background(Color.accentColor.opacity(0.12), in: Circle())
                        .accessibilityHidden(true)
                    transferCard("转入", account: account(id: toAccountId), slot: .incoming)
                }
            }
        }
    }

    private func transferCard(_ title: String, account: LedgerAccount?, slot: AccountSlot) -> some View {
        Button {
            picking = slot
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let account {
                    IconBadge(
                        systemName: LedgerSymbol.accountSystemName(for: account.icon),
                        color: Color(ledger: LedgerColor.resolve(storageKey: account.color)),
                        size: 32
                    )
                    Text(account.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                } else {
                    Text("选择账户")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .leading)
            .background(
                slot == .incoming ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(account?.name ?? "选择账户")")
    }

    private var categorySection: some View {
        let kind: CategoryType = type == .income ? .income : .expense
        let choices = model.snapshot.categories
            .filter { $0.type == kind && $0.isEnable }
            .sorted { $0.sort == $1.sort ? $0.id < $1.id : $0.sort < $1.sort }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
            ForEach(choices) { category in
                Button {
                    remarkFocused = false
                    withAnimation(.easeOut(duration: 0.22)) {
                        categoryId = category.id
                    }
                    issue = nil
                } label: {
                    VStack(spacing: 4) {
                        IconBadge(
                            systemName: LedgerSymbol.categorySystemName(for: category.icon),
                            color: Color(ledger: LedgerColor.resolve(storageKey: category.color)),
                            size: 36
                        )
                        Text(category.name)
                            .font(.caption)
                            .foregroundStyle(categoryId == category.id ? Color.primary : Color.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, minHeight: 72)
                    .padding(4)
                    .background(
                        categoryId == category.id ? Color.accentColor.opacity(0.12) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(categoryId == category.id ? .isSelected : [])
            }
            Button {
                remarkFocused = false
                categoryName = ""
                creatingCategory = true
            } label: {
                VStack(spacing: 4) {
                    Image(systemName: "plus")
                        .frame(width: 36, height: 36)
                    Text("新建")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 72)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var accountPill: some View {
        let category = selectedCategory
        let account = self.account(id: accountId)
        if category != nil || account != nil {
            Button {
                guard !bookAccounts.isEmpty else { return }
                picking = .book
            } label: {
                HStack(spacing: 8) {
                    if let category {
                        IconBadge(
                            systemName: LedgerSymbol.categorySystemName(for: category.icon),
                            color: Color(ledger: LedgerColor.resolve(storageKey: category.color)),
                            size: 24
                        )
                        Text(category.name)
                    }
                    if let account {
                        Text(category == nil ? account.name : "· \(account.name)")
                    } else {
                        Text("选择账户")
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Color.primary.opacity(0.05), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(bookAccounts.isEmpty)
            .frame(maxWidth: .infinity)
            .accessibilityLabel("账户 \(account?.name ?? "选择账户")")
        }
    }

    private var remarkField: some View {
        TextField("备注", text: $remark)
            .focused($remarkFocused)
            .submitLabel(.done)
            .onSubmit { remarkFocused = false }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var categorySheet: some View {
        NavigationStack {
            Form {
                TextField("名称", text: $categoryName)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 56))], spacing: 8) {
                    ForEach(LedgerSymbol.categoryIconKeys, id: \.self) { key in
                        Button {
                            categoryIcon = key
                        } label: {
                            Image(systemName: LedgerSymbol.categorySystemName(for: key))
                                .frame(width: 44, height: 44)
                                .background(categoryIcon == key ? Color.accentColor.opacity(0.16) : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationTitle("新建分类")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { creatingCategory = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加", action: createCategory)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func accountSheet(_ slot: AccountSlot) -> some View {
        let choices = accounts(for: slot)
        return NavigationStack {
            List(choices) { account in
                Button {
                    select(account.id, slot: slot)
                    picking = nil
                } label: {
                    HStack(spacing: 12) {
                        IconBadge(
                            systemName: LedgerSymbol.accountSystemName(for: account.icon),
                            color: Color(ledger: LedgerColor.resolve(storageKey: account.color))
                        )
                        Text(account.name)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selectedId(for: slot) == account.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .navigationTitle(slot.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { picking = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var selectedCategory: LedgerCategory? {
        model.snapshot.category(id: categoryId)
    }

    private func account(id: Int64?) -> LedgerAccount? {
        model.snapshot.account(id: id)
    }

    private var bookAccounts: [LedgerAccount] {
        model.snapshot.orderedAccounts.filter { $0.isEnable || $0.id == accountId }
    }

    /// 转账只能在两个不同账户之间进行。编辑时，原来选中但已停用的账户仍然留在列表里。
    private var transferAccounts: [LedgerAccount] {
        let pinned = Set([accountId, toAccountId].compactMap { $0 })
        return model.snapshot.orderedAccounts.filter { account in
            account.isEnable || (request.billId != nil && pinned.contains(account.id))
        }
    }

    private func accounts(for slot: AccountSlot) -> [LedgerAccount] {
        switch slot {
        case .book:
            bookAccounts
        case .outgoing:
            transferAccounts
        case .incoming:
            transferAccounts.filter { $0.id != accountId }
        }
    }

    private func selectedId(for slot: AccountSlot) -> Int64? {
        slot == .incoming ? toAccountId : accountId
    }

    private var overMessage: String {
        pendingImpacts
            .filter { $0.levelAfter == .over }
            .map { impact in
                impact.budget.categoryId.flatMap { model.snapshot.category(id: $0)?.name } ?? "总预算"
            }
            .joined(separator: "、")
    }

    private func select(_ id: Int64, slot: AccountSlot) {
        switch slot {
        case .book, .outgoing:
            accountId = id
            if toAccountId == id {
                toAccountId = transferAccounts.first { $0.id != id }?.id
            }
        case .incoming:
            guard id != accountId else { return }
            toAccountId = id
        }
        issue = nil
    }

    private func ensureTransferAccounts() {
        let accounts = transferAccounts
        guard accounts.count >= 2 else { return }
        let current = model.snapshot.currentAccountId
        let from = accountId.flatMap { id in accounts.contains(where: { $0.id == id }) ? id : nil }
            ?? current.flatMap { id in accounts.contains(where: { $0.id == id }) ? id : nil }
            ?? accounts.first?.id
        accountId = from
        let kept = toAccountId.flatMap { id in
            id != from && accounts.contains(where: { $0.id == id }) ? id : nil
        }
        toAccountId = kept ?? accounts.first { $0.id != from }?.id
    }

    private func createCategory() {
        let kind: CategoryType = type == .income ? .income : .expense
        model.perform { store in
            let id = try store.insertCategory(name: categoryName, icon: categoryIcon, type: kind)
            categoryId = id
        }
        if model.notice == nil {
            creatingCategory = false
            remarkFocused = false
        }
    }

    private func load() {
        if accountId == nil {
            accountId = model.snapshot.currentAccountId
        }
        guard let billId = request.billId else {
            if type == .transfer { ensureTransferAccounts() }
            return
        }
        guard let bill = model.snapshot.bills.first(where: { $0.id == billId }) else {
            missing = true
            return
        }
        type = bill.type
        date = LedgerFormat.date(from: bill.billTime)
        remark = bill.remark ?? ""
        categoryId = bill.categoryId
        if bill.type == .transfer {
            let peer = try? model.store?.transferPeer(of: bill.id)
            let outgoing = bill.amount < 0 ? bill : peer
            let incoming = bill.amount > 0 ? bill : peer
            accountId = outgoing?.accountId
            toAccountId = incoming?.accountId
            if let outgoing, let positive = LedgerMath.negating(outgoing.amount) {
                amount = LedgerMoney.minorToInput(positive)
            }
            ensureTransferAccounts()
        } else {
            accountId = bill.accountId
            amount = LedgerMoney.minorToInput(bill.amount)
        }
    }

    private func save() {
        guard let parsed = resolvedAmount() else {
            issue = LedgerReject.invalidAmount.hint
            return
        }
        pendingAmount = parsed
        guard let accountId else {
            issue = "请选择账户。"
            return
        }
        if type == .transfer {
            guard transferAccounts.count >= 2, let toAccountId else {
                issue = "转账至少需要两个账户。"
                return
            }
            if toAccountId == accountId {
                issue = LedgerReject.sameTransferAccount.hint
                return
            }
            continueSave()
            return
        }
        guard categoryId != nil else {
            issue = "请选择分类。"
            return
        }
        if type == .expense, let categoryId, let store = model.store {
            let impacts = (try? store.expenseImpacts(
                categoryId: categoryId,
                billTime: LedgerFormat.stamp(from: date),
                amount: parsed
            )) ?? []
            if impacts.contains(where: { $0.levelAfter == .over }) {
                pendingImpacts = impacts
                overBudget = true
                return
            }
            pendingImpacts = impacts
        }
        continueSave()
    }

    private func resolvedAmount() -> Int64? {
        guard let collapsed = LedgerMoney.collapseAmountExpression(amount) else { return nil }
        if collapsed != amount { amount = collapsed }
        guard let value = LedgerMoney.evaluateAmountExpression(collapsed), value > 0 else { return nil }
        return value
    }

    private func continueSave() {
        if request.billId != nil {
            confirmEdit = true
        } else {
            commit()
        }
    }

    private func acceptOver() {
        continueSave()
    }

    private func commit() {
        let parsed = pendingAmount
        guard parsed > 0, let accountId else { return }
        let stamp = LedgerFormat.stamp(from: date)
        let editing = request.billId
        model.notice = nil
        model.perform { store in
            if type == .transfer {
                guard transferAccounts.count >= 2, let toAccountId, toAccountId != accountId else {
                    throw LedgerRejection(.sameTransferAccount)
                }
                let draft = TransferDraft(
                    amount: parsed,
                    fromAccountId: accountId,
                    toAccountId: toAccountId,
                    billTime: stamp,
                    remark: remark
                )
                if let editing {
                    try store.updateTransfer(editing, draft: draft)
                } else {
                    _ = try store.insertTransfer(draft)
                }
            } else {
                guard let categoryId else { throw LedgerRejection(.categoryNotFound) }
                let draft = EntryDraft(
                    type: type == .income ? .income : .expense,
                    amount: parsed,
                    categoryId: categoryId,
                    accountId: accountId,
                    billTime: stamp,
                    remark: remark
                )
                if let editing {
                    try store.updateEntry(editing, draft: draft)
                } else {
                    _ = try store.insertEntry(draft)
                }
            }
        }
        if let notice = model.notice {
            issue = notice
            model.notice = nil
            return
        }
        if type == .expense {
            let names = Dictionary(uniqueKeysWithValues: model.snapshot.categories.map { ($0.id, $0.name) })
            model.notifyBudget(pendingImpacts, names: names)
        }
        dismiss()
    }
}

private enum AccountSlot: String, Identifiable {
    case book
    case outgoing
    case incoming

    var id: String { rawValue }

    var title: String {
        switch self {
        case .book: "账户"
        case .outgoing: "转出"
        case .incoming: "转入"
        }
    }
}

private struct AmountKeypad: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    var amount: String
    var compact: Bool
    var onChange: (String) -> Void
    var onInvalid: () -> Void
    var onDone: () -> Void

    private var ink: AccentInk { model.preferences.accent.ink(for: colorScheme) }

    private var keyHeight: CGFloat { compact ? 44 : 48 }
    private let gap: CGFloat = 8

    var body: some View {
        let rows = [["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], [".", "0", "="]]
        GeometryReader { proxy in
            let unit = (proxy.size.width - gap * 3) / 4
            HStack(alignment: .top, spacing: gap) {
                VStack(spacing: gap) {
                    ForEach(rows, id: \.self) { row in
                        HStack(spacing: gap) {
                            ForEach(row, id: \.self) { label in
                                digitKey(label)
                                    .frame(width: unit, height: keyHeight)
                            }
                        }
                    }
                }
                VStack(spacing: gap) {
                    BackspaceKey(height: keyHeight) {
                        emit(String(amount.dropLast()))
                    } onClear: {
                        emit("")
                    }
                    .frame(width: unit, height: keyHeight)
                    digitKey("+")
                        .frame(width: unit, height: keyHeight)
                    doneKey
                        .frame(width: unit, height: keyHeight * 2 + gap)
                }
            }
        }
        .frame(height: keyHeight * 4 + gap * 3)
    }

    private func digitKey(_ label: String) -> some View {
        Button {
            switch label {
            case "=":
                equals()
            case "+":
                emit(amount + "+")
            case ".":
                emit(amount + ".")
            default:
                emit(amount + label)
            }
        } label: {
            Text(label)
                .font(.title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
        .accessibilityLabel(accessibilityLabel(for: label))
    }

    private var doneKey: some View {
        Button(action: onDone) {
            Text("完成")
                .font(.body.weight(.bold))
                .foregroundStyle(ink.onPrimary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ink.primary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(KeypadPressStyle())
    }

    private func emit(_ next: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onChange(LedgerMoney.sanitizeAmountExpression(next))
    }

    private func equals() {
        guard let resolved = LedgerMoney.collapseAmountExpression(amount) else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onInvalid()
            return
        }
        if resolved != amount {
            emit(resolved)
        } else {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func accessibilityLabel(for label: String) -> String {
        switch label {
        case ".": "小数点"
        case "+": "加"
        case "=": "等于"
        default: label
        }
    }
}

private struct BackspaceKey: View {
    var height: CGFloat
    var onDelete: () -> Void
    var onClear: () -> Void
    @State private var started: Date?

    var body: some View {
        Image(systemName: "delete.left")
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if started == nil { started = Date() }
                    }
                    .onEnded { _ in
                        let duration = Date().timeIntervalSince(started ?? Date())
                        started = nil
                        if duration >= 0.45 {
                            onClear()
                        } else {
                            onDelete()
                        }
                    }
            )
            .accessibilityLabel("删除")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default, onDelete)
            .accessibilityAction(named: "清除金额", onClear)
    }
}

private struct KeypadPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.72 : 1)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
    }
}
