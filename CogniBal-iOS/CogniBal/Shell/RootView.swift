import CogniBalLedger
import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.colorScheme) private var colorScheme
    @State private var covered = false
    @State private var showSplash = true
    @State private var revealContent = false

    private var tier: WindowTier {
        if horizontalSizeClass == .regular { return .regular }
        if verticalSizeClass == .compact { return .compactShort }
        return .compact
    }

    var body: some View {
        ZStack {
            if revealContent || !showSplash {
                destination
            } else {
                LaunchPaint.background.ignoresSafeArea()
            }
            if showSplash {
                StartupCover(isReady: { [model] in
                    switch model.phase {
                    case .booting, .preparing: false
                    default: true
                    }
                }) {
                    revealContent = true
                } onFinished: {
                    showSplash = false
                }
            }
            if covered {
                PrivacyCover()
            }
        }
        .environment(\.windowTier, tier)
        .tint(model.preferences.accent.ink(for: colorScheme).primary)
        .preferredColorScheme(model.preferences.colorScheme.scheme)
        .task { await model.start() }
        .onChange(of: scenePhase) { phase in
            if phase == .active {
                covered = false
                if model.phase == .ready { model.refresh() }
            } else if model.preferences.hideContentInBackground {
                covered = true
            }
        }
        .alert("提示", isPresented: Binding(
            get: { model.notice != nil },
            set: { if !$0 { model.notice = nil } }
        )) {
            Button("好", role: .cancel) { model.notice = nil }
        } message: {
            Text(model.notice ?? "")
        }
    }

    @ViewBuilder
    private var destination: some View {
        switch model.phase {
        case .booting, .preparing:
            LaunchPaint.background.ignoresSafeArea()
        case .consent:
            LegalConsentView()
        case .ready:
            AppShell()
        case .failed(let message):
            LaunchFailureView(message: message) {
                Task { await model.prepareLedger() }
            }
        }
    }
}

struct AppShell: View {
    @Environment(\.windowTier) private var tier
    @State private var tab: HomeTab = .bill
    @State private var billPath = NavigationPath()
    @State private var statsPath = NavigationPath()
    @State private var assetPath = NavigationPath()
    @State private var settingsPath = NavigationPath()
    @State private var entry: EntryRequest?

    private var tabSelection: Binding<HomeTab?> {
        Binding(
            get: { tab },
            set: { newValue in
                if let newValue { tab = newValue }
            }
        )
    }

    var body: some View {
        Group {
            if tier == .regular {
                regular
            } else {
                compact
            }
        }
        .sheet(item: $entry) { request in
            AddExpenseView(request: request)
        }
    }

    private var compact: some View {
        TabView(selection: $tab) {
            billStack
                .tabItem { Label("首页", systemImage: "house") }
                .tag(HomeTab.bill)
            statsStack
                .tabItem { Label("统计", systemImage: "chart.bar") }
                .tag(HomeTab.statistics)
            assetStack
                .tabItem { Label("资产", systemImage: "wallet.pass") }
                .tag(HomeTab.assets)
            settingsStack
                .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
                .tag(HomeTab.settings)
        }
    }

    private var regular: some View {
        NavigationSplitView {
            List(selection: tabSelection) {
                ForEach(HomeTab.allCases) { item in
                    Label(item.title, systemImage: item.symbol)
                        .tag(item)
                }
            }
            .navigationTitle("CogniBal")
            .listStyle(.sidebar)
        } detail: {
            switch tab {
            case .bill: billStack
            case .statistics: statsStack
            case .assets: assetStack
            case .settings: settingsStack
            }
        }
        .navigationSplitViewStyle(.balanced)
    }

    private var billStack: some View {
        NavigationStack(path: $billPath) {
            BillHomeView { entry = EntryRequest(type: .expense, billId: nil) }
                .navigationDestination(for: BillRoute.self) { route in
                    switch route {
                    case .history(let id):
                        BillHistoryView(accountId: id)
                    case .detail(let id):
                        BillDetailView(billId: id) { type, billId in
                            entry = EntryRequest(type: type, billId: billId)
                        }
                    case .editor(let id):
                        AccountEditorView(accountId: id)
                    case .budget:
                        BudgetView()
                    case .overview:
                        OverviewView()
                    }
                }
        }
    }

    private var statsStack: some View {
        NavigationStack(path: $statsPath) {
            StatisticsView()
                .navigationDestination(for: StatsRoute.self) { route in
                    switch route {
                    case .detail(let id):
                        BillDetailView(billId: id) { type, billId in
                            entry = EntryRequest(type: type, billId: billId)
                        }
                    case .reports:
                        ReportsView()
                    case .overview:
                        OverviewView()
                    }
                }
        }
    }

    private var assetStack: some View {
        NavigationStack(path: $assetPath) {
            AssetsView()
                .navigationDestination(for: AssetRoute.self) { route in
                    switch route {
                    case .editor(let id):
                        AccountEditorView(accountId: id)
                    }
                }
        }
    }

    private var settingsStack: some View {
        NavigationStack(path: $settingsPath) {
            SettingsList()
            .navigationDestination(for: SettingsRoute.self) { route in
                SettingsPage(destination: route)
            }
        }
    }
}

struct RootView_Previews: PreviewProvider {
    static var previews: some View {
        RootView()
            .environmentObject(AppModel.preview)
    }
}
