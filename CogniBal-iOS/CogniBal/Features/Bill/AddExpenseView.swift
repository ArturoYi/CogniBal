import CogniBalLedger
import SwiftUI

struct AddExpenseView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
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
    @State private var missing = false

    init(request: EntryRequest) {
        self.request = request
        _type = State(initialValue: request.type)
    }

    var body: some View {
        NavigationStack {
            Form {
                if missing {
                    Text("找不到这笔账。")
                        .foregroundStyle(.secondary)
                } else {
                    Picker("类型", selection: $type) {
                        Text("支出").tag(BillType.expense)
                        Text("收入").tag(BillType.income)
                        Text("转账").tag(BillType.transfer)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    TextField("金额", text: $amount)
                        .keyboardType(.decimalPad)
                        .font(.title2.weight(.bold))
                    if type != .transfer {
                        categorySection
                    }
                    accountSection
                    DatePicker("时间", selection: $date)
                    TextField("备注", text: $remark)
                }
            }
            .navigationTitle(request.billId == nil ? "记一笔" : "修改账单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                        .disabled(missing)
                }
            }
            .onAppear(perform: load)
            .sheet(isPresented: $creatingCategory) {
                categorySheet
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

    private var categorySection: some View {
        Section("分类") {
            let kind: CategoryType = type == .income ? .income : .expense
            let choices = model.snapshot.categories
                .filter { $0.type == kind && $0.isEnable }
                .sorted { $0.sort == $1.sort ? $0.id < $1.id : $0.sort < $1.sort }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                ForEach(choices) { category in
                    Button {
                        categoryId = category.id
                    } label: {
                        VStack(spacing: 4) {
                            IconBadge(
                                systemName: LedgerSymbol.categorySystemName(for: category.icon),
                                color: Color(ledger: LedgerColor.resolve(storageKey: category.color)),
                                size: 36
                            )
                            Text(category.name)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(4)
                        .background(categoryId == category.id ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    categoryName = ""
                    creatingCategory = true
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: "plus")
                            .frame(width: 36, height: 36)
                        Text("新建")
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var accountSection: some View {
        Section(type == .transfer ? "转出" : "账户") {
            accountPicker(selection: $accountId, excluding: type == .transfer ? toAccountId : nil)
            if type == .transfer {
                Text("转入")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                accountPicker(selection: $toAccountId, excluding: accountId)
            }
        }
    }

    private func accountPicker(selection: Binding<Int64?>, excluding: Int64?) -> some View {
        let accounts = model.snapshot.orderedAccounts.filter { $0.isEnable && $0.id != excluding }
        return Picker("账户", selection: selection) {
            Text("选择账户").tag(Optional<Int64>.none)
            ForEach(accounts) { account in
                Text(account.name).tag(Optional(account.id))
            }
        }
        .labelsHidden()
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
                                .background(categoryIcon == key ? Color.primary.opacity(0.12) : .clear, in: Circle())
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
                    Button("添加") {
                        let kind: CategoryType = type == .income ? .income : .expense
                        model.perform { store in
                            let id = try store.insertCategory(name: categoryName, icon: categoryIcon, type: kind)
                            categoryId = id
                        }
                        if model.notice == nil { creatingCategory = false }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var overMessage: String {
        pendingImpacts
            .filter { $0.levelAfter == .over }
            .map { impact in
                let name = impact.budget.categoryId.flatMap { model.snapshot.category(id: $0)?.name } ?? "总预算"
                return name
            }
            .joined(separator: "、")
    }

    private func load() {
        if accountId == nil {
            accountId = model.snapshot.currentAccountId
        }
        guard let billId = request.billId else {
            if categoryId == nil {
                let kind: CategoryType = type == .income ? .income : .expense
                categoryId = model.snapshot.categories.first { $0.type == kind && $0.isEnable }?.id
            }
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
                amount = LedgerMoney.formatMinor(positive)
            }
        } else {
            accountId = bill.accountId
            amount = LedgerMoney.formatMinor(bill.amount)
        }
    }

    private func save() {
        guard let parsed = LedgerMoney.parseMajor(amount), parsed > 0 else {
            model.notice = LedgerReject.invalidAmount.hint
            return
        }
        guard let accountId else {
            model.notice = "请选择账户。"
            return
        }
        if type == .transfer {
            guard let toAccountId else {
                model.notice = "请选择转入账户。"
                return
            }
            if toAccountId == accountId {
                model.notice = LedgerReject.sameTransferAccount.hint
                return
            }
            if request.billId != nil {
                confirmEdit = true
            } else {
                commit()
            }
            return
        }
        guard categoryId != nil else {
            model.notice = "请选择分类。"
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
        if request.billId != nil {
            confirmEdit = true
        } else {
            commit()
        }
    }

    private func acceptOver() {
        if request.billId != nil {
            confirmEdit = true
        } else {
            commit()
        }
    }

    private func commit() {
        guard let parsed = LedgerMoney.parseMajor(amount), parsed > 0, let accountId else { return }
        let stamp = LedgerFormat.stamp(from: date)
        let editing = request.billId
        model.perform { store in
            if type == .transfer {
                guard let toAccountId else { throw LedgerRejection(.accountNotFound) }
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
        if model.notice == nil {
            if type == .expense {
                let names = Dictionary(uniqueKeysWithValues: model.snapshot.categories.map { ($0.id, $0.name) })
                model.notifyBudget(pendingImpacts, names: names)
            }
            dismiss()
        }
    }
}
