import SwiftUI
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐ 广告模式学习（build 1044 · 2026-12-27「全做」清单 P3 第 7 项）⭐⭐⭐
//
// 为什么：同一本书的每一章都夹同一句广告／导航语（「请记住本书首发域名」「本章未完，点击下一页」）
//   ⇒ 把已缓存章节拿来按行统计：**出现在 ≥ 3 章的行** ⇒ 学出来 ⇒ 存起来
//   ⇒ 还能一键拼成书源的净化规则（`ruleContent.replaceRegex`）⇒ 引擎抓正文时就删掉
//
// 纯逻辑（学 / 清 / 合并 / 拼净化规则）在 Core/AdPatternLearner.swift（沙盒门禁真跑）
// 这里：从离线缓存读章节 + 列表 + 写成书源规则

struct AdLearningView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var store: SourceStore

    @State private var pickedBookID = ""
    @State private var learned: [AdPatternLearner.Candidate] = []
    @State private var patterns: [String] = []
    @State private var note = ""
    @State private var busy = false

    private var picked: LibraryItem? {
        library.items.first { $0.id == pickedBookID } ?? library.items.first
    }

    /// 学到的行按「来源」存（bookSourceUrl）
    private var owner: String { picked?.book.origin ?? "" }

    private var sourceName: String {
        let s = store.sources.first { $0.bookSourceUrl == owner }
        return s?.name ?? (picked?.book.sourceName ?? "未找到来源")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    pickerCard
                    resultCard
                    if !patterns.isEmpty { ruleCard }
                    Text("说明：学的是「每章都出现同一行」的广告 / 导航语（默认 ≥3 章，行长得 ≥6 字）。学到的行按来源存；写进书源净化规则后，引擎抓正文时会整行删掉（书源自带的 replaceRegex 会保留，新模式追加在后面）。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("广告模式学习")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } }
            }
            .onAppear { syncOwner() }
            .onChange(of: pickedBookID) { _, _ in syncOwner() }
        }
    }

    // MARK: - 选书

    private var pickerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("用哪本书的已缓存章节来学")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            if library.items.isEmpty {
                Text("书库是空的")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
            } else {
                Menu {
                    Text(picked?.book.name ?? "选一本")
                        .font(.system(size: 14, weight: .medium))
                    Image(systemName: "chevron.down").font(.system(size: 11))
                } label: {
                    HStack(spacing: 8) {
                        Text(picked?.book.name ?? "选一本")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                    }
                    .padding(.vertical, 8)
                    .padding(.horizontal, 12)
                    .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                }
                Text("来源：" + sourceName)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
            }
            Button {
                learn()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars").font(.system(size: 14)).foregroundStyle(Theme.accent)
                    Text(busy ? "正在学…" : "从缓存章节里学一轮")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(busy || picked == nil)
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: - 已学到的行

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("这个来源学到的广告行（\(patterns.count)）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                Spacer()
                if !patterns.isEmpty {
                    Button("清空") {
                        AdPatternStore.removeAll(for: owner)
                        patterns = []
                        Toast.show("已清空这个来源的广告行")
                    }
                    .font(.system(size: 12))
                }
            }
            .padding(.top, 12)
            .padding(.bottom, 6)
            if patterns.isEmpty {
                Text("还没有——点上面「从缓存章节里学一轮」")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .padding(.bottom, 12)
            } else {
                ForEach(Array(patterns.enumerated()), id: \.offset) { idx, line in
                    HStack(alignment: .top, spacing: 8) {
                        Text(line)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        Button {
                            patterns.remove(at: idx)
                            AdPatternStore.save(patterns, for: owner)
                        } label: {
                            Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(Theme.sub)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 7)
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: - 写进书源净化规则

    private var ruleCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("写成书源净化规则")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            Text(AdPatternLearner.cleaningRule(patterns: patterns))
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .lineLimit(4)
                .textSelection(.enabled)
            Button {
                let rule = AdPatternLearner.cleaningRule(patterns: patterns)
                let ok = store.appendContentCleaningRule(rule, for: owner)
                Toast.show(ok ? "已追加到「\(sourceName)」的净化规则" : "没找到这个书源")
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil").font(.system(size: 14)).foregroundStyle(Theme.accent)
                    Text("写进「\(sourceName)」的净化规则")
                        .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                    Spacer(minLength: 4)
                }
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: - 逻辑

    private func syncOwner() {
        patterns = AdPatternStore.patterns(for: owner)
        learned = []
    }

    private func learn() {
        guard let item = picked else { note = "书库是空的"; return }
        busy = true
        let chapterStore = OfflineCenter.shared.chapterStore
        let bookUrl = item.book.cleanBookUrl.isEmpty ? item.book.bookUrl : item.book.cleanBookUrl
        let chapters = chapterStore.loadChapters(bookUrl: bookUrl) ?? []
        var texts: [String] = []
        for c in chapters {
            if let t = chapterStore.content(bookUrl: bookUrl, chapter: c) { texts.append(t) }
            if texts.count >= 40 { break }
        }
        guard texts.count >= AdPatternLearner.defaultMinChapters else {
            busy = false
            note = "已缓存的章节太少（只有 \(texts.count) 章，至少要 3 章）⇒ 先去离线下载几章"
            return
        }
        let found = AdPatternLearner.learn(chapters: texts)
        let merged = AdPatternLearner.merge(AdPatternStore.patterns(for: owner), found.map(\.line))
        AdPatternStore.save(merged, for: owner)
        learned = found
        patterns = merged
        busy = false
        note = found.isEmpty ? "扫了 \(texts.count) 章，没学出重复的广告行" : "扫了 \(texts.count) 章，学出 \(found.count) 条候选"
    }
}
