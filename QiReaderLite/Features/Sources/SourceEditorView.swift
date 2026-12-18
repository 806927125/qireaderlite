import SwiftUI

// =============================================================================
// ⭐⭐⭐⭐⭐ **书源编辑器**（2026-12-18 用户拍板：「1.书源编辑器」）⭐⭐⭐⭐⭐
//
// 欠账出处：docs/柴阅未搬清单-2026-11-27.md 第 3 条 ——「书源编辑器 ⭐⭐
//   轻阅用户天天在改站方 JSON」⇒ 以前只能导入/导出 JSON 文件，改一个字段
//   要导出→电脑改→再导入。现在 app 内直接改 + 校验 + 保存 + 一键测链路。
//
// 接线规则（门禁 source-editor 钉住）：
//   ① 初始文本优先用【导入时留的原始 JSON 存档】（SourceRawArchive ⇒ 字段全，
//     与批量导出同一条路）；没有原档退回编码器；新建给模板
//   ② 保存走 BookSourceParser.parse(archive: false) + store.importSources
//     ⇒ 与粘贴/文件/链接导入**同一条路**（三态判定 + 源字典缓存失效 + 落盘全复用）
//   ③ 一次只存一个源（解析出 ≠1 个要报错，不许静默存半截）
//   ④ 编辑时改了 bookSourceUrl ⇒ 删掉旧 URL 那条（不然一个源变两条）
//   ⑤ 「保存并测试」⇒ 存完直接弹 SourceTestView 跑全链路（规则调试闭环）
// =============================================================================

struct SourceEditorView: View {
    /// nil = 新建书源（给模板）
    let source: BookSource?
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var didLoad = false
    @State private var error: String?
    /// 保存成功后要接着测的源（弹测书源面板）
    @State private var testTarget: BookSource?

    /// ⚠️ 大文本警戒线：真机实证 UITextView 排 158KB 要 10 秒（watchdog 杀进程，
    ///   见 PasteImportView）⇒ 超过就提示「建议导出改完再导入」，但不禁止编辑
    private static let bigTextLimit = 50_000

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if text.count > Self.bigTextLimit {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("这个书源很大（\(text.count) 字符），编辑可能卡顿；建议导出后改完再导入。")
                            .font(.caption2)
                            .foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.orange.opacity(0.12))
                }
                TextEditor(text: $text)
                    .font(.system(size: 12, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .background(Theme.sub.opacity(0.06))
                    .padding(.horizontal, 10)
                Text("改完点「保存」；「保存并测试」会接着跑一遍 发现→详情→目录→正文 全链路。")
                    .font(.caption2)
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
            }
            .navigationTitle(source == nil ? "新建书源" : "编辑书源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("校验") { validate() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Menu {
                        Button {
                            save(andTest: false)
                        } label: { Label("保存", systemImage: "square.and.arrow.down") }
                        Button {
                            save(andTest: true)
                        } label: { Label("保存并测试", systemImage: "testtube.2") }
                    } label: {
                        Text("保存")
                    }
                }
            }
            .onAppear {
                // 只装一次初始文本（onAppear 可能多次触发，别把用户改到一半的内容冲掉）
                if !didLoad {
                    didLoad = true
                    text = Self.initialText(for: source)
                }
            }
            .alert("书源有问题", isPresented: Binding(
                get: { error != nil },
                set: { if !$0 { error = nil } })) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(error ?? "")
            }
            // ⭐⭐⭐ 规则调试闭环：存完直接测（复用测书源面板：分步计时 + 规则原文 + 诊断时间线）
            .sheet(item: $testTarget) { src in
                SourceTestView(source: src)
            }
        }
    }

    // MARK: - 初始文本

    /// ⭐⭐⭐ 优先原始 JSON 存档（字段全 ⇒ 与批量导出同一条路）；没有原档退回编码器
    static func initialText(for source: BookSource?) -> String {
        guard let source else { return template }
        if let raw = SourceRawArchive.raw(for: source.bookSourceUrl),
           let d = try? JSONSerialization.data(withJSONObject: raw,
                                               options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        if let d = try? AppEncoder.encode(source),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return template
    }

    /// 新建模板：最小可跑骨架（键名与 BookSource 模型一致；searchUrl 是顶层字段）
    static let template = """
    {
      "bookSourceUrl" : "https://example.com",
      "bookSourceName" : "新建书源",
      "bookSourceGroup" : "",
      "bookSourceType" : 0,
      "enabled" : true,
      "enabledExplore" : true,
      "searchUrl" : "https://example.com/search?key={{key}}",
      "ruleSearch" : {
        "bookList" : "",
        "name" : "",
        "author" : "",
        "bookUrl" : ""
      },
      "ruleBookInfo" : {
        "name" : "",
        "author" : "",
        "tocUrl" : ""
      },
      "ruleToc" : {
        "chapterList" : "",
        "chapterName" : "",
        "chapterUrl" : ""
      },
      "ruleContent" : {
        "content" : ""
      }
    }
    """

    // MARK: - 校验 / 保存

    /// 只解析不落盘（改到一半想确认 JSON 合不合法）
    private func validate() {
        do {
            let parsed = try BookSourceParser.parse(Data(text.utf8), archive: false)
            guard parsed.list.count == 1, let s = parsed.list.first else {
                error = "编辑器一次只保存一个书源（当前解析出 \(parsed.list.count) 个）。"
                return
            }
            Toast.show("JSON 合法：「\(s.name)」")
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// ⭐⭐⭐ 保存 = 与导入同一条路（archive:false 先比后存 + importSources 三态判定）
    private func save(andTest: Bool) {
        do {
            let parsed = try BookSourceParser.parse(Data(text.utf8), archive: false)
            guard parsed.list.count == 1, let s = parsed.list.first else {
                error = "编辑器一次只保存一个书源（当前解析出 \(parsed.list.count) 个）。"
                return
            }
            store.importSources(parsed.list, raws: parsed.raws)
            // ⭐⭐⭐ 编辑时换了 bookSourceUrl ⇒ 旧 URL 那条要删（不然一个源变两条）
            if let old = source, old.bookSourceUrl != s.bookSourceUrl {
                store.remove(ids: [old.bookSourceUrl])
            }
            Toast.show("已保存：\(s.name)")
            if andTest {
                testTarget = s
            } else {
                dismiss()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}