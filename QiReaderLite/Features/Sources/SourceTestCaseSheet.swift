import SwiftUI

// ⭐⭐⭐⭐⭐ **书源固定用例回归**（2026-12-26 用户：「全做」P0 第 1 件）⭐⭐⭐⭐⭐
//
//   · 给当前书源存几条固定搜索关键词 ⇒ 改规则 / AI 修源后一键全跑
//   · 每条：有没有结果 / 首本叫什么 / 耗时 / 报错
//   · 目的：防止「修好搜索坏了目录」这种回归
struct SourceTestCaseSheet: View {
    let source: BookSource
    @Environment(\.dismiss) private var dismiss

    @State private var cases: [SourceTestCase] = []
    @State private var keyword = ""
    @State private var running = false
    @State private var results: [SourceTestCaseResult] = []

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("给《\(source.name)》存几条固定搜索用例；以后改规则或 AI 修源后点「跑全部用例」，一眼看出有没有回归。")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        TextField("搜索关键词，例如：都市", text: $keyword)
                            .font(.system(size: 13))
                            .padding(8)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                        Button("添加") {
                            if SourceTestCaseStore.add(for: source.bookSourceUrl, keyword: keyword) {
                                keyword = ""
                                cases = SourceTestCaseStore.load(for: source.bookSourceUrl)
                            }
                        }
                        .font(.system(size: 13, weight: .semibold))
                    }

                    Button {
                        Task { await runAll() }
                    } label: {
                        Label(running ? "跑用例中…" : "跑全部用例", systemImage: "checklist")
                            .font(.system(size: 14, weight: .semibold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(running || cases.isEmpty)

                    if cases.isEmpty {
                        Text("还没有用例，先在上面加一个关键词。")
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    } else {
                        ForEach(cases, id: \.id) { c in
                            let res = results.first { $0.id == c.id }
                            HStack(spacing: 8) {
                                Image(systemName: res == nil ? "circle" : (res!.ok ? "checkmark.circle.fill" : "xmark.circle.fill"))
                                    .foregroundStyle(res == nil ? Theme.sub : (res!.ok ? .green : .red))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.keyword).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                                    if let res {
                                        Text(res.summary + " · " + String(res.ms) + " ms")
                                            .font(.system(size: 11))
                                            .foregroundStyle(Theme.sub)
                                            .lineLimit(2)
                                    }
                                }
                                Spacer()
                                Button {
                                    SourceTestCaseStore.remove(for: source.bookSourceUrl, id: c.id)
                                    cases = SourceTestCaseStore.load(for: source.bookSourceUrl)
                                    results.removeAll { $0.id == c.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .foregroundStyle(Theme.sub)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(8)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                        }
                    }
                }
                .padding(14)
            }
            .navigationTitle("固定用例")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } }
            }
            .onAppear { cases = SourceTestCaseStore.load(for: source.bookSourceUrl) }
        }
    }

    private func runAll() async {
        running = true
        results = await SourceTestCaseRunner.runAll(source: source)
        running = false
    }
}
