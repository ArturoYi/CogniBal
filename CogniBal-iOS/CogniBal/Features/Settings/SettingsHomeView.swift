import CogniBalLedger
import SwiftUI
import UniformTypeIdentifiers

struct SettingsList: View {
    @EnvironmentObject private var model: AppModel
    var onOpenStatistics: () -> Void = {}
    var onOpenAssets: () -> Void = {}

    private var days: Int {
        guard let earliest = model.snapshot.earliestCreateTime,
              let stamp = try? LedgerTimestamp.parse(earliest)
        else { return 1 }
        let today = LedgerTimestamp.now()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = calendar.date(from: DateComponents(year: stamp.year, month: stamp.month, day: stamp.day)) ?? Date()
        let end = calendar.date(from: DateComponents(year: today.year, month: today.month, day: today.day)) ?? Date()
        let distance = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        return max(1, distance + 1)
    }

    var body: some View {
        List {
            Section {
                GlassPanel(padding: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("已记录 \(days) 天")
                                .font(.headline)
                            Text("\(model.snapshot.entryCount) 笔")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        NavigationLink(value: SettingsRoute.backup) {
                            Image(systemName: "externaldrive")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("备份")
                    }
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                .listRowBackground(Color.clear)
            }
            Section("账本") {
                Button(action: onOpenStatistics) { Label("统计", systemImage: "chart.bar") }
                NavigationLink(value: SettingsRoute.reports) { Label("报表", systemImage: "chart.line.uptrend.xyaxis") }
                NavigationLink(value: SettingsRoute.overview) { Label("总览", systemImage: "calendar") }
                NavigationLink(value: SettingsRoute.budget) { Label("预算", systemImage: "target") }
                Button(action: onOpenAssets) { Label("资产", systemImage: "wallet.pass") }
            }
            Section("偏好") {
                NavigationLink(value: SettingsRoute.backup) { Label("备份", systemImage: "externaldrive") }
                NavigationLink(value: SettingsRoute.security) { Label("安全与隐私", systemImage: "lock") }
                NavigationLink(value: SettingsRoute.appearance) { Label("外观", systemImage: "paintpalette") }
                NavigationLink(value: SettingsRoute.more) { Label("更多", systemImage: "ellipsis.circle") }
            }
            Section("支持") {
                feedbackLink
                NavigationLink(value: SettingsRoute.about) { Label("关于 CogniBal", systemImage: "info.circle") }
            }
        }
        .navigationTitle("设置")
        .scrollContentBackground(.hidden)
        .background(LedgerBackdrop())
    }

    private var feedbackLink: some View {
        Link(destination: URL(string: "mailto:lzm.cyr@gmail.com?subject=CogniBal%20feedback")!) {
            Label("反馈", systemImage: "envelope")
        }
    }
}

struct SettingsPage: View {
    var destination: SettingsRoute

    var body: some View {
        switch destination {
        case .overview: OverviewView()
        case .reports: ReportsView()
        case .budget: BudgetView()
        case .backup: BackupSettingsView()
        case .security: SecuritySettingsView()
        case .appearance: AppearanceSettingsView()
        case .more: MoreSettingsView()
        case .about: AboutView()
        case .legal(let document): LegalDocumentView(document: document)
        }
    }
}

struct BackupSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var exporting = false
    @State private var importing = false
    @State private var confirmImport = false
    @State private var pending: Data?
    @State private var shareURL: URL?

    var body: some View {
        Form {
            Section {
                Button("备份到这台设备") { saveLocal() }
                Button("导出备份") { exportShare() }
                Button("从文件恢复") { importing = true }
                if FileManager.default.fileExists(atPath: localURL.path) {
                    Button("恢复本机最新备份") {
                        pending = try? Data(contentsOf: localURL)
                        confirmImport = pending != nil
                    }
                }
            } footer: {
                Text("备份是加密压缩包，和安卓导出的文件可以互相恢复。恢复会替换当前账户、分类、账单和预算。")
            }
        }
        .navigationTitle("备份")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip, .json]) { result in
            guard case .success(let url) = result else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            pending = try? Data(contentsOf: url)
            confirmImport = pending != nil
            if pending == nil { model.notice = "这份备份无法读取，账本没有改动。" }
        }
        .confirmationDialog("用这份备份恢复？", isPresented: $confirmImport, titleVisibility: .visible) {
            Button("恢复", role: .destructive) { restore() }
            Button("取消", role: .cancel) { pending = nil }
        } message: {
            Text("继续会替换当前账本。文件读不出来时，现有账本不会改动。")
        }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL {
                ShareLink(item: shareURL) {
                    Label("分享备份", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .padding(24)
                .presentationDetents([.medium])
            }
        }
    }

    private var localURL: URL {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = base.appendingPathComponent("CogniBal", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("cognibal-ledger.zip")
    }

    private func saveLocal() {
        guard let store = model.store else { return }
        do {
            let data = try store.exportBackupArchive()
            let temp = localURL.deletingLastPathComponent().appendingPathComponent("cognibal-ledger.zip.partial")
            try data.write(to: temp, options: .atomic)
            if FileManager.default.fileExists(atPath: localURL.path) {
                _ = try FileManager.default.replaceItemAt(localURL, withItemAt: temp)
            } else {
                try FileManager.default.moveItem(at: temp, to: localURL)
            }
            model.notice = "已加密保存在这台设备。"
        } catch {
            model.notice = "没能完成，请再试一次。"
        }
    }

    private func exportShare() {
        guard let store = model.store else { return }
        do {
            let data = try store.exportBackupArchive()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("cognibal-ledger.zip")
            try data.write(to: url, options: .atomic)
            shareURL = url
        } catch {
            model.notice = "没能完成，请再试一次。"
        }
    }

    private func restore() {
        guard let data = pending else { return }
        pending = nil
        model.perform { store in
            if data.prefix(2) == Data([0x50, 0x4B]) {
                try store.importBackupArchive(data)
            } else {
                try store.importBackupJSON(data)
            }
        }
        if model.notice == nil {
            model.notice = "已用备份恢复账本。"
        }
    }
}

struct SecuritySettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("退到后台时隐藏内容", isOn: $model.preferences.hideContentInBackground)
            } footer: {
                Text("离开后用深色盖住界面，回到前台自动揭开。")
            }
            Section("协议") {
                NavigationLink(value: SettingsRoute.legal(.terms)) { Text("用户协议") }
                NavigationLink(value: SettingsRoute.legal(.privacy)) { Text("隐私协议") }
                NavigationLink(value: SettingsRoute.legal(.license)) { Text("软件许可") }
            }
        }
        .navigationTitle("安全与隐私")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MoreSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var pending: CurrencyCode?
    @State private var rate = ""

    var body: some View {
        Form {
            Section {
                ForEach(CurrencyCode.allCases) { currency in
                    Button {
                        guard currency != model.preferences.currency else { return }
                        pending = currency
                        rate = ""
                    } label: {
                        HStack {
                            Text(currency.title)
                                .foregroundStyle(.primary)
                            Spacer()
                            if currency == model.preferences.currency {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } header: {
                Text("货币")
            } footer: {
                Text("更换货币时，账单、账户余额和预算会按同一个汇率换算。")
            }
        }
        .navigationTitle("更多")
        .navigationBarTitleDisplayMode(.inline)
        .alert("填写汇率", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })) {
            TextField("汇率", text: $rate)
                .keyboardType(.decimalPad)
            Button("开始换算") { startConversion() }
            Button("取消", role: .cancel) { pending = nil }
        } message: {
            if let pending {
                Text("从 \(model.preferences.currency.title) 换成 \(pending.title)。1 个旧货币主单位等于多少个新货币。")
            }
        }
        .overlay {
            if model.converting {
                ZStack {
                    Color.black.opacity(0.35).ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在换算账单")
                    }
                    .padding(24)
                    .ledgerGlass()
                }
            }
        }
    }

    private func startConversion() {
        guard let pending else { return }
        let text = rate.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let value = Decimal(string: text), value > 0 else {
            model.notice = "请输入大于 0 的汇率。"
            return
        }
        let code = pending
        self.pending = nil
        Task { await model.convertCurrency(rate: value, code: code) }
    }
}

struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        Form {
            Section {
                LabeledContent("版本", value: version)
            } footer: {
                Text("CogniBal 把账本留在这台设备上。")
            }
            Section {
                NavigationLink(value: SettingsRoute.legal(.license)) { Text("软件许可") }
            }
        }
        .navigationTitle("关于 CogniBal")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SettingsEmptyDetail: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "slider.horizontal.3")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("选择一项设置")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LedgerBackdrop())
    }
}
