import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **AI 整本问答（阅读助手）**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 详情页「⋯ → AI 整本问答」⇒ 输入问题 ⇒ 从**已缓存章节**里按关键词挑相关片段（BookQA.pickContext）
//     ⇒ 拼提示词（BookQA.firstMessages / nextMessages）⇒ AIClient.ask（DeepSeek，OpenAI 兼容）
//   · 多轮：同一面板里接着问会带上对话历史（上下文只发一次）
//   · 没缓存章节 / 没开 AI / 没填 key ⇒ 都给引导，**不假装能答**
//   ⚠️ 命名纪律：本文件 import ChaiyueReader（要用 ChapterStore / BookContentService）
//      ⇒ 宿主模型一律写 `QiBook` / `QiChapter` / `QiBookSource` ⭐⭐⭐
struct AIAskSheet: View {
    let book: QiBook
    let chapters: [QiChapter]
    let source: QiBookSource?

    @Environment(\.dismiss) private var dismiss
    @State private var question = ""
    @State private var turns: [(q: String, a: String)] = []
    @State private var history: [[String: String]] = []
    @State private var busy = false
    @State private var errorText = ""
    @State private var contextInfo = "还没提问"
    @State private var cachedCount = 0

    private let center = OfflineCenter.shared
    private var bookUrl: String { book.cleanBookUrl }
    private var canSend: Bool {
        !busy && !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                VStack(spacing: 0) {
                    infoLine
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if turns.isEmpty && !busy && errorText.isEmpty {
                                Text("问一个关于这本书的问题，比如「主角是谁」「第 3 章发生了什么」。")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.sub)
                                    .padding(.top, 12)
                            }
                            ForEach(Array(turns.enumerated()), id: \.offset) { _, t in
                                turnView(t.q, t.a)
                            }
                            if busy {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text("AI 正在翻书…（\(AIConfig.model)）")
                                        .font(.system(size: 12))
                                        .foregroundStyle(Theme.sub)
                                }
                                .padding(.top, 4)
                            }
                            if !errorText.isEmpty {
                                Text(errorText)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.orange)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text("没配好的话：去「设置 → AI」里打开开关、填 API Key（只存 Keychain）。")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.sub)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 16)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    inputBar
                }
            }
            .navigationTitle("AI 整本问答")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空对话") {
                        turns = []
                        history = []
                        errorText = ""
                        contextInfo = "还没提问"
                    }
                    .disabled(turns.isEmpty || busy)
                }
            }
            .task { cachedCount = center.cachedStats(chapters: chapters, bookUrl: bookUrl).cached }
        }
    }

    // MARK: 顶部说明

    private var infoLine: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("《\(book.name)》 · 已缓存 \(cachedCount) 章")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(cachedCount == 0
                 ? "还没缓存章节：先「离线下载」或读几章，AI 才能查到内容（也可以直接问，它会如实说没找到）。"
                 : "提问时会从已缓存章节里挑相关片段（最多 \(BookQA.contextBudget) 字）发给 AI · 参考：\(contextInfo)")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 6)
    }

    // MARK: 对话

    private func turnView(_ q: String, _ a: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Spacer(minLength: 40)
                Text(q)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.accent))
                    .multilineTextAlignment(.leading)
            }
            Text(a)
                .font(.system(size: 14))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Terminal.glass2, in: .rect(cornerRadius: 12))
        }
    }

    // MARK: 输入栏

    private var inputBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.subheadline)
                .foregroundStyle(Theme.ink.opacity(0.55))
            TextField("问这本书里的任何事…", text: $question)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .submitLabel(.send)
                .onSubmit { send() }
                .disabled(busy)
            Button {
                send()
            } label: {
                Image(systemName: "arrow.up.circle.fill")
                    .font(.title3)
                    .foregroundStyle(canSend ? Theme.accent : Theme.ink.opacity(0.25))
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
        }
        .padding(.horizontal, 16)
        .frame(height: 40)
        .glassCapsule(noMaterial: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: 逻辑

    /// 已缓存章节的正文行（没缓存的 text 传空串 ⇒ pickContext 不会把它们当命中来源）
    private func cachedRows() -> [(index: Int, title: String, text: String)] {
        let store = center.chapterStore
        let converted = ChaiyueReaderAdapter.chapters(chapters, bookUrl: bookUrl).all
        var rows: [(index: Int, title: String, text: String)] = []
        for (plainIdx, item) in chapters.enumerated().filter({ !$0.element.isVolume }).enumerated() {
            let whole = item.element.offset
            let title = item.element.element.title
            if whole < converted.count, let cached = store.content(bookUrl: bookUrl, chapter: converted[whole]) {
                rows.append((plainIdx, title, cached))
            } else {
                rows.append((plainIdx, title, ""))
            }
        }
        return rows
    }

    private func send() {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !busy else { return }
        guard AIConfig.isEnabled else {
            errorText = AIError.disabled.errorDescription ?? "AI 还没开"
            return
        }
        guard AIConfig.hasKey else {
            errorText = AIError.noKey.errorDescription ?? "还没填 API Key"
            return
        }
        errorText = ""
        question = ""
        busy = true
        let bookName = book.name
        let author = book.author
        let rows = cachedRows()
        let first = history.isEmpty
        let prior = history
        Task {
            let pick = BookQA.pickContext(chapters: rows, question: q)
            contextInfo = "参考 \(pick.chapterIndexes.count) 章 · \(pick.context.count) 字"
            let messages: [[String: String]]
            if first {
                messages = BookQA.firstMessages(book: bookName, author: author, context: pick.context, question: q)
            } else {
                messages = BookQA.nextMessages(history: prior, question: q)
            }
            do {
                let answer = try await AIClient.ask(messages: messages, timeout: 120)
                history = messages + [["role": "assistant", "content": answer]]
                turns.append((q: q, a: answer))
            } catch {
                errorText = error.localizedDescription
                question = q
            }
            busy = false
        }
    }
}
