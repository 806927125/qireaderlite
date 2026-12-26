import SwiftUI

// ⭐⭐⭐⭐⭐ **章节整理面板**（2026-12-26「全做」P1）⭐⭐⭐⭐⭐
//
//   · 排序：按标题数字 / 反转顺序（卷章原地不动）
//   · 合并：勾选**相邻**的几章 ⇒ 合并成一章（正文由 ChapterMergeBuilder 按顺序拼好写缓存）
//   · 拆开：合并章那一行的「拆开」⇒ 还原成员章节
//   · 恢复原始目录：清掉整理记录
//
//   ⚠️ 每次操作**立刻**回调 onApply（详情页同步目录 + 落盘 + 进度迁移）
//      ⇒ 用户直接下滑关掉 sheet 也不会丢改动 ⭐⭐⭐
//   ⚠️ 本文件只 import SwiftUI ⇒ Book / Chapter 是宿主自己的模型（不撞柴阅的同名类型）⭐⭐⭐
struct ChapterToolsSheet: View {
    let book: Book
    /// 最新原始目录（书源给的，未整理）
    let original: [Chapter]
    let onApply: ([Chapter], Bool) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var work: [Chapter] = []
    /// 是否处于「反转顺序」状态（刷新目录时新章插到最前还是末尾）
    @State private var rev: Bool = false
    /// 勾选的章节（Chapter.id）
    @State private var selected: Set<String> = []
    @State private var hint: String = ""

    init(book: Book, original: [Chapter], current: [Chapter], reversed: Bool,
         onApply: @escaping ([Chapter], Bool) -> Void) {
        self.book = book
        self.original = original
        self.onApply = onApply
        _work = State(initialValue: current.isEmpty ? original : current)
        _rev = State(initialValue: reversed)
    }

    /// 勾选的整表下标（升序）
    private var selIndices: [Int] {
        work.indices.filter { selected.contains(work[$0].id) }
    }

    private var sameAsOriginal: Bool {
        work.map { $0.url } == original.map { $0.url } && !rev
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        summary
                        sortCard
                        mergeCard
                        if !hint.isEmpty {
                            Text(hint).font(.system(size: 11)).foregroundStyle(.orange)
                        }
                        list
                    }
                    .padding(14)
                }
            }
            .navigationTitle("章节整理")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } }
            }
        }
    }

    // MARK: 顶部摘要

    private var summary: some View {
        let mergedCount = work.filter { ChapterLayoutOps.isMerged($0) }.count
        let plainNow = work.filter { !$0.isVolume }.count
        let plainOrig = original.filter { !$0.isVolume }.count
        return VStack(alignment: .leading, spacing: 4) {
            Text("《\(book.name)》")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("当前 \(plainNow) 章（原始 \(plainOrig) 章）" + (mergedCount > 0 ? " · 合并了 \(mergedCount) 处" : ""))
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
            Text("只改本机目录，不动书源；合并章正文会在后台按顺序抓下来拼好。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
        }
    }

    // MARK: 排序

    private var sortCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("排序").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 10) {
                Button {
                    apply(ChapterLayoutOps.sortedByTitleNumber(work), rev: false, note: "已按标题数字排序")
                } label: {
                    Label("按标题数字排序", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                Button {
                    apply(ChapterLayoutOps.reversed(work), rev: !rev, note: "已反转章节顺序")
                } label: {
                    Label(rev ? "反转回来" : "反转顺序", systemImage: "arrow.up.arrow.down.circle")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: 合并 / 恢复

    private var mergeCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("合并").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            Text("勾选相邻的几章（至少 2 章）⇒ 合并成一章；正文按顺序拼接。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    guard let merged = ChapterLayoutOps.merge(work, indices: selIndices) else {
                        hint = "要合并的章节必须相邻（且不能勾卷章）"
                        return
                    }
                    let n = selIndices.count
                    selected = []
                    apply(merged, rev: rev, note: "已合并 \(n) 章")
                } label: {
                    Label("合并所选（\(selected.count)）", systemImage: "arrow.triangle.merge")
                        .font(.system(size: 13, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .disabled(selIndices.count < 2)
                Button("清空勾选") { selected = [] }
                    .font(.system(size: 12))
                    .disabled(selected.isEmpty)
                Spacer()
            }
            Button {
                selected = []
                apply(ChapterLayoutOps.renumber(original), rev: false, note: "已恢复原始目录")
            } label: {
                Label("恢复原始目录", systemImage: "arrow.counterclockwise")
                    .font(.system(size: 12, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .disabled(sameAsOriginal)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    // MARK: 目录列表

    private var list: some View {
        LazyVStack(spacing: 6) {
            ForEach(Array(work.enumerated()), id: \.element.id) { idx, c in
                row(index: idx, chapter: c)
            }
        }
    }

    private func row(index: Int, chapter: Chapter) -> some View {
        let isVol = chapter.isVolume
        let isMergedCh = ChapterLayoutOps.isMerged(chapter)
        let picked = selected.contains(chapter.id)
        return HStack(spacing: 10) {
            if !isVol {
                Button {
                    if picked { selected.remove(chapter.id) } else { selected.insert(chapter.id) }
                } label: {
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(picked ? Theme.accent : Theme.sub)
                }
                .buttonStyle(.plain)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(chapter.title.isEmpty ? "（无标题）" : chapter.title)
                    .font(.system(size: 13, weight: isMergedCh ? .semibold : .regular))
                    .foregroundStyle(isVol ? Theme.sub : Theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                if isMergedCh {
                    Text("合并章 · \(ChapterLayoutOps.decodeMembers(chapter.url).count) 章")
                        .font(.system(size: 10))
                        .foregroundStyle(Theme.accent)
                }
            }
            Spacer(minLength: 4)
            if isMergedCh {
                Button("拆开") {
                    if let split = ChapterLayoutOps.split(work, at: index) {
                        selected = []
                        apply(split, rev: rev, note: "已拆开：\(chapter.title)")
                    }
                }
                .font(.system(size: 12, weight: .semibold))
                .buttonStyle(.bordered)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(Terminal.glass2, in: .rect(cornerRadius: 10))
    }

    // MARK: 应用

    /// 每次操作立刻回调（详情页同步 + 落盘 + 进度迁移），勾选里失效的章顺手剔掉
    private func apply(_ list: [Chapter], rev newRev: Bool, note: String) {
        work = list
        rev = newRev
        hint = note
        let ids = Set(list.map { $0.id })
        selected = selected.intersection(ids)
        onApply(list, newRev)
    }
}
