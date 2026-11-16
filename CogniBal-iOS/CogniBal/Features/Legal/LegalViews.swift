import SwiftUI

struct LegalConsentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var reading: LegalDocument?

    var body: some View {
        ZStack {
            LedgerBackdrop()
            if let reading {
                NavigationStack {
                    LegalDocumentView(document: reading)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("返回") { self.reading = nil }
                            }
                        }
                }
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    Spacer(minLength: 24)
                    Text("开始之前")
                        .font(.largeTitle.weight(.bold))
                    Text("CogniBal 把账本保存在这台设备上。请先阅读下面三份文本，同意后才会建立账本。")
                        .font(.body)
                        .foregroundStyle(.secondary)
                    GlassPanel {
                        VStack(spacing: 0) {
                            ForEach(LegalDocument.allCases) { document in
                                Button {
                                    reading = document
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(document.title)
                                            Text(document.hint)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(minHeight: 44)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Spacer()
                    Button {
                        Task { await model.acceptLegal() }
                    } label: {
                        Text("同意并继续")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .ledgerProminentButton()
                    Button("暂不使用") {
                        model.notice = "需要同意协议后才能建立账本。"
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .foregroundStyle(.secondary)
                }
                .padding(24)
            }
        }
    }
}

struct LegalDocumentView: View {
    var document: LegalDocument

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    switch block {
                    case .heading(let text):
                        Text(text).font(.title3.weight(.semibold))
                    case .paragraph(let text):
                        Text(text).font(.body)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .background(LedgerBackdrop())
        .navigationTitle(document.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var blocks: [LegalBlock] {
        LegalBlock.parse(load())
    }

    private func load() -> String {
        let name: String
        switch document {
        case .license:
            name = "license"
        case .terms:
            name = "terms-\(Self.languageFolder)"
        case .privacy:
            name = "privacy-\(Self.languageFolder)"
        }
        if let url = Bundle.main.url(forResource: name, withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            return text
        }
        return "协议文本没有放进安装包。"
    }

    private static var languageFolder: String {
        let language = Locale.preferredLanguages.first ?? "en"
        if language.hasPrefix("zh-HK") { return "zh-HK" }
        if language.hasPrefix("zh-Hant") || language.hasPrefix("zh-TW") { return "zh-Hant" }
        if language.hasPrefix("zh") { return "zh-Hans" }
        return "en"
    }
}

enum LegalBlock {
    case heading(String)
    case paragraph(String)

    static func parse(_ source: String) -> [LegalBlock] {
        var blocks: [LegalBlock] = []
        var paragraph = ""
        func flush() {
            let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { blocks.append(.paragraph(text)) }
            paragraph = ""
        }
        for raw in source.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("## ") {
                flush()
                blocks.append(.heading(String(line.dropFirst(3))))
            } else if line.hasPrefix("# ") {
                flush()
                blocks.append(.heading(String(line.dropFirst(2))))
            } else if line.isEmpty || line.allSatisfy({ $0 == "-" }) {
                flush()
            } else {
                if !paragraph.isEmpty { paragraph.append("\n") }
                paragraph.append(String(line))
            }
        }
        flush()
        return blocks
    }
}

struct StartupCover: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 48, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(24)
                    .ledgerGlass(cornerRadius: 28)
                Text("CogniBal")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                ProgressView()
                    .tint(.white)
            }
        }
    }
}

struct LaunchFailureView: View {
    var message: String
    var retry: () -> Void

    var body: some View {
        ZStack {
            LedgerBackdrop()
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.circle")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("账本没有打开")
                    .font(.title3.weight(.semibold))
                Text(message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("再试一次", action: retry)
                    .ledgerProminentButton()
            }
            .padding(24)
        }
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .font(.title)
                Text("CogniBal")
                    .font(.headline)
            }
            .foregroundStyle(.white)
        }
        .accessibilityLabel("内容已隐藏")
    }
}
