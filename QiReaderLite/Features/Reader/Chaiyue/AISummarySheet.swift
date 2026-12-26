import SwiftUI

// ⭐⭐⭐⭐⭐ **「AI 本章小结」**（2026-12-24 用户：「等的时间把后续的功能也做了」）⭐⭐⭐⭐⭐
//
//  链路：阅读器「更多 → AI 本章小结」→ vendor 钩子 `ReaderAIAction.onSummarize`（ReaderChrome.swift）
//        → 宿主 `ChaiyueReaderHost.requestChapterSummary()` 取当前章正文（`session.text(of:)` → `plainContent`）
//        → `AISummaryCenter.shared.request(book:chapter:text:)` → 阅读器那一层 `.sheet` 弹本面板
//        → `AIClient.ask(messages: AIClient.summaryMessages(...))`（DeepSeek，OpenAI 兼容）
//  ⚠️ 关着 AI / 没 key 时也会弹本面板，但里面**只给引导和去设置页的话**（不发明请求）⭐⭐⭐
//  ⚠️ 正文在 `AIClient.summaryMessages` 里截断 ≤6000 字（费用可控）⭐⭐⭐

@MainActor
final class AISummaryCenter: ObservableObject {
    struct Ask: Identifiable {
        let id = UUID()
        let book: String
        let chapter: String
        let text: String
        /// text 为空时显示这句提示（**不到 AI**）：例如「本章还在加载，稍后再试」
        let notice: String?
        /// ⭐ 章节摘要时间线（2026-12-26「全做」P2）：摘要在哪本书名下存档（空串 = 不存）
        var bookUrl: String = ""
    }

    static let shared = AISummaryCenter()
    @Published var ask: Ask?
    /// ⭐ 宿主在 request 前告诉面板：这本书的 bookUrl（摘要按它落盘；空串 = 不存）
    var bookUrl: String = ""

    /// 宿主调它（当前章取到正文后；空白正文不弹）
    func request(book: String, chapter: String, text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        ask = Ask(book: book, chapter: chapter, text: t, notice: nil, bookUrl: bookUrl)
    }

    /// 取不到正文（漫画 / 目录没就绪 / 本章还在加载）⇒ 弹面板只给一句提示，**不发请求** ⭐⭐⭐
    func notice(_ message: String) {
        ask = Ask(book: "", chapter: "", text: "", notice: message)
    }
}

/// 「AI 本章小结」结果面板
struct AISummarySheet: View {
    let ask: AISummaryCenter.Ask
    @Environment(\.dismiss) private var dismiss
    @State private var loading = true
    @State private var answer: String?
    @State private var errorText: String?

    var body: some View {
        ZStack {
            PageBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("AI 本章小结", systemImage: "sparkles")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Button("关闭") { dismiss() }
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                    }

                    Text(contextLine)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(3)

                    if loading {
                        ProgressView()
                            .tint(Theme.accent)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 12)
                        Text("正在总结本章（\(AIConfig.model)）…")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                            .frame(maxWidth: .infinity)
                    } else if let answer {
                        Text(answer)
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                            .padding(.top, 4)
                        Button {
                            UIPasteboard.general.string = answer
                            Toast.show("已复制")
                        } label: {
                            Label("复制小结", systemImage: "doc.on.doc")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    } else if let errorText {
                        Text(errorText)
                            .font(.system(size: 13))
                            .foregroundStyle(.orange)
                            .padding(.top, 4)
                        if !ask.text.isEmpty {
                            Text("没配好的话：去「设置 → AI」里打开开关、填 API Key（只存 Keychain）。")
                                .font(.system(size: 12))
                                .foregroundStyle(Theme.sub)
                        }
                    }
                }
                .padding(16)
            }
        }
        .task { await run() }
    }

    private var contextLine: String {
        var parts: [String] = []
        if !ask.book.isEmpty { parts.append("《" + ask.book + "》") }
        if !ask.chapter.isEmpty { parts.append(ask.chapter) }
        let head = parts.isEmpty ? "本章" : parts.joined(separator: " · ")
        if ask.text.isEmpty { return head }
        return head + " · 正文 \(ask.text.count) 字（发给 AI 前会截断到 ≤\(AIClient.maxSummaryChars) 字）"
    }

    private func run() async {
        loading = true
        errorText = nil
        answer = nil
        // ⚠️ 取不到正文（漫画 / 本章加载中）⇒ 只提示，**不发请求**
        if ask.text.isEmpty {
            loading = false
            errorText = ask.notice ?? "没有可总结的正文"
            return
        }
        do {
            // ⚠️ 一章正文（≤6000 字）非流式要等一会儿 ⇒ 120s
            let r = try await AIClient.ask(messages: AIClient.summaryMessages(text: ask.text, book: ask.book, chapter: ask.chapter), timeout: 120)
            answer = r
            // ⭐⭐⭐ **章节摘要时间线**（2026-12-26「全做」P2）：生成成功 ⇒ 存档（同章覆盖）
            if !ask.bookUrl.isEmpty {
                ChapterSummaryStore.save(bookUrl: ask.bookUrl, chapterTitle: ask.chapter, text: r)
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
