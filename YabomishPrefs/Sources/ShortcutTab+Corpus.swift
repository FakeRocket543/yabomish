#if !MINIMAL
import SwiftUI
import UniformTypeIdentifiers

/// 詞庫查詢 UI（斷詞預覽、結果表格、CSV 匯出）。查詢與 CSV 內容由 ShortcutCorpusSearch 提供。
struct ShortcutCorpusSection: View {
    let shortcuts: [ShortcutItem]
    @State private var corpusQuery = ""
    @State private var corpusResults: [CorpusHit] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("輸入中文詞查詢是否已收錄", text: $corpusQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { searchCorpus() }
                Button("查詢") { searchCorpus() }
                    .disabled(corpusQuery.count < 2)
            }
            if corpusQuery.trimmingCharacters(in: .whitespaces).count >= 2,
               !corpusQueryTokens.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("斷詞：")
                        .font(Typo.caption)
                        .foregroundStyle(.secondary)
                    Text(corpusQueryTokens.joined(separator: " ／ "))
                        .font(Typo.body)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("corpusSegmentationPreview")
                .accessibilityLabel("斷詞預覽：\(corpusQueryTokens.joined(separator: "、"))")
            }
            if !corpusResults.isEmpty {
                let found = corpusResults.filter { !$0.words.isEmpty }
                if found.isEmpty {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark.circle").foregroundStyle(Typo.error)
                        Text("未在任何詞庫中找到「\(corpusQuery)」").font(Typo.body).foregroundStyle(Typo.error)
                    }
                } else {
                    HStack {
                        Text("✓ 在 \(found.count) 個詞庫中找到").font(Typo.caption).foregroundStyle(Typo.success)
                        Spacer()
                        Button("匯出 CSV⋯") { exportCorpusCSV(found) }
                            .font(Typo.caption)
                    }
                    // Table
                    VStack(spacing: 0) {
                        // Header
                        HStack(spacing: 0) {
                            Text("詞庫").font(Typo.caption).bold().frame(width: 120, alignment: .leading)
                            Text("匹配詞條").font(Typo.caption).bold().frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.primary.opacity(0.06))
                        Divider()
                        // Rows
                        ForEach(found, id: \.label) { item in
                            HStack(alignment: .top, spacing: 0) {
                                Text(item.label).font(Typo.caption).frame(width: 120, alignment: .leading).lineLimit(1)
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(item.words, id: \.self) { w in
                                        Text(w).font(Typo.body)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            Divider()
                        }
                    }
                    .background(Color.primary.opacity(0.03))
                    .cornerRadius(6)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.1)))
                }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    /// 查詢文字的繁中斷詞預覽（NLTokenizer；純本機，無模型下載）。
    private var corpusQueryTokens: [String] {
        ShortcutCorpusSearch.segmentationTokens(query: corpusQuery)
    }

    private func exportCorpusCSV(_ hits: [CorpusHit]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "詞庫查詢_\(corpusQuery).csv"
        panel.allowedContentTypes = [.commaSeparatedText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = ShortcutCorpusSearch.csvText(hits)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    private func searchCorpus() {
        let q = corpusQuery.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { return }
        corpusResults = ShortcutCorpusSearch.search(query: corpusQuery, shortcuts: shortcuts)
    }
}
#endif
