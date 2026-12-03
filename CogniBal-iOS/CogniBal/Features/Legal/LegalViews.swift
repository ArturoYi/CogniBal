import SwiftUI

struct LegalConsentView: View {
    @EnvironmentObject private var model: AppModel
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("开始之前")
                        .font(.largeTitle.weight(.bold))
                    Text("CogniBal 把账本保存在这台设备上。请先阅读下面三份文本，同意后才会建立账本。")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                documentList
                    .padding(.top, 24)

                Spacer(minLength: 24)

                VStack(spacing: 8) {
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
            }
            .padding(.horizontal, 24)
            .padding(.top, 16)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background { LedgerBackdrop() }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: LegalDocument.self) { document in
                LegalDocumentView(document: document)
                    .toolbar(.visible, for: .navigationBar)
            }
        }
    }

    private var documentList: some View {
        VStack(spacing: 0) {
            ForEach(Array(LegalDocument.allCases.enumerated()), id: \.element) { index, document in
                Button {
                    path.append(document)
                } label: {
                    consentRow(document)
                }
                .buttonStyle(ConsentRowButtonStyle())
                .accessibilityHint("查看全文")
                if index < LegalDocument.allCases.count - 1 {
                    Divider()
                        .padding(.leading, 16)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.clear)
                .ledgerGlass(cornerRadius: 24)
                .allowsHitTesting(false)
        }
    }

    private func consentRow(_ document: LegalDocument) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(document.title)
                    .font(.body)
                    .foregroundStyle(.primary)
                Text(document.hint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .contentShape(Rectangle())
    }
}

private struct ConsentRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.primary.opacity(0.06) : Color.clear)
            .contentShape(Rectangle())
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
