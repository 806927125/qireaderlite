import SwiftUI
import UIKit

// =============================================================================
// ⭐⭐⭐⭐⭐ **诊断面板 · 一组 Sheet**（build 1064 · 2026-12-30 · 搬 Leaflow 的诊断）⭐⭐⭐⭐⭐
//
//   Leaflow「测配置」的诊断菜单里有 8 个入口（用户截图）：
//     搜索页源码 / 发现页源码 / 详情页源码 / 目录页源码 / 正文页源码
//     + JS控制台 + 系统日志 + 诊断时间线 + 复制测试报告 + 重置测试 + 清除配置变量
//   ⇒ 这里实现对应的 4 个查看器：
//     · PageSourceSheet   —— 页源码（原始响应，等宽只读 UITextView，100KB+ 不卡）
//     · SystemLogSheet    —— 系统日志：级别筛选胶囊（全部 / 🔍 / ℹ️ / ⚠️ / ❌）+ 搜索
//     · JSConsoleSheet    —— JS 控制台（console.* / java.log）
//     · DiagTimelineSheet —— 诊断时间线（分步 + 计时 + 分组）
// =============================================================================

/// 只读等宽文本查看器（承载 100KB+ HTML 不卡）—— 对齐 Leaflow 的 ReadOnlyMonospacedTextView
struct ReadOnlyMonoText: UIViewRepresentable {
    let text: String

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.alwaysBounceVertical = true
        tv.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.backgroundColor = .systemBackground
        tv.textContainerInset = UIEdgeInsets(top: 12, left: 10, bottom: 16, right: 10)
        tv.text = text
        return tv
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        if uiView.text != text { uiView.text = text }
    }
}

/// 空状态（没跑过测试 / 没有这一阶段的源码）
private struct DiagEmptyView: View {
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 34))
                .foregroundStyle(Theme.sub)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
            Text(detail)
                .font(.caption)
                .foregroundStyle(Theme.sub)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - ① 页源码（搜索 / 发现 / 详情 / 目录 / 正文）

/// 五个阶段的页源码标题（顺序 = 菜单顺序，kind 与 SourcePageCapture.kinds 一致）
enum DiagPageSource {
    struct Item: Identifiable {
        let kind: String
        let title: String
        var id: String { kind }
    }

    static let all: [Item] = [
        Item(kind: "search", title: "搜索页源码"),
        Item(kind: "discover", title: "发现页源码"),
        Item(kind: "detail", title: "详情页源码"),
        Item(kind: "toc", title: "目录页源码"),
        Item(kind: "content", title: "正文页源码"),
    ]
}

/// 页源码查看器 —— 标题带字数，信息头（状态 / 字节 / 最终 URL）+ 等宽原文 + 复制
struct PageSourceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let kind: String
    let title: String
    @State private var copied = false

    private var page: SourcePageCapture.Page? { SourcePageCapture.page(kind) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let page {
                    HStack(spacing: 8) {
                        Text(page.status.isEmpty ? "状态 —" : "状态 \(page.status)")
                        Text("· \(page.bytes) 字节")
                        Spacer()
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Theme.sub)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    if !page.finalURL.isEmpty {
                        Text(page.finalURL)
                            .font(.caption2.monospaced())
                            .foregroundStyle(Theme.sub)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.top, 2)
                            .padding(.bottom, 6)
                    }
                    Divider()
                }
                if let page, !page.body.isEmpty {
                    ReadOnlyMonoText(text: page.body)
                        .ignoresSafeArea(edges: .bottom)
                } else {
                    DiagEmptyView(icon: "doc.questionmark", title: "还没有这一阶段的源码",
                                  detail: "先在测书源页点「开始测试」")
                }
            }
            .navigationTitle("\(title) (\(page?.body.count ?? 0) 字)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = page?.body ?? ""
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .disabled((page?.body.isEmpty ?? true))
                }
            }
        }
    }
}

// MARK: - ② 系统日志（级别筛选 + 搜索）

struct SystemLogSheet: View {
    @Environment(\.dismiss) private var dismiss
    let lines: [String]
    @State private var level: DiagLevel? = nil
    @State private var keyword = ""
    @State private var copied = false

    private var entries: [DiagLogEntry] { DiagLogParser.parse(lines: lines) }
    private var counts: [DiagLevel: Int] { DiagLogParser.counts(entries) }
    private var shown: [DiagLogEntry] { DiagLogParser.filter(entries, level: level, keyword: keyword) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 搜索框（对齐 Leaflow 系统日志页的放大镜）
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.sub)
                        .font(.footnote)
                    TextField("搜索日志", text: $keyword)
                        .font(.subheadline)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !keyword.isEmpty {
                        Button {
                            keyword = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Theme.sub)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Terminal.glass2, in: RoundedRectangle(cornerRadius: 10))
                .padding(.horizontal, 12)
                .padding(.top, 8)

                // 级别胶囊：全部 (N) / 🔍 N / ℹ️ N / ⚠️ N / ❌ N
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(title: "全部", count: entries.count, tint: Theme.accent, selected: level == nil) {
                            level = nil
                        }
                        ForEach(DiagLevel.allCases, id: \.self) { lv in
                            if (counts[lv] ?? 0) > 0 || level == lv {
                                chip(title: lv.emoji, count: counts[lv] ?? 0, tint: color(lv), selected: level == lv) {
                                    level = lv
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                }
                Divider()

                if shown.isEmpty {
                    DiagEmptyView(icon: "list.bullet.rectangle", title: "没有日志",
                                  detail: "先在测书源页点「开始测试」")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(shown.indices, id: \.self) { i in
                                let e = shown[i]
                                Text(e.line)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(color(e.level))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle("系统日志 (\(entries.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = entries.map { $0.line }.joined(separator: "\n")
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .disabled(entries.isEmpty)
                }
            }
        }
    }

    private func chip(title: String, count: Int, tint: Color, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("\(title) \(count)")
                .font(.caption.weight(selected ? .semibold : .regular))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(selected ? tint.opacity(0.18) : Terminal.glass2, in: Capsule())
                .foregroundStyle(selected ? tint : Theme.ink)
        }
        .buttonStyle(.plain)
    }

    private func color(_ lv: DiagLevel) -> Color {
        switch lv {
        case .error: return .red
        case .warning: return .orange
        case .info: return Theme.accent
        case .debug: return Theme.sub
        }
    }
}

// MARK: - ③ JS 控制台

struct JSConsoleSheet: View {
    @Environment(\.dismiss) private var dismiss
    let lines: [String]
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Group {
                if lines.isEmpty {
                    DiagEmptyView(icon: "terminal", title: "还没有 JS 输出",
                                  detail: "测书源时脚本的 console.log / java.log 会出现在这里")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(lines.indices, id: \.self) { i in
                                Text(lines[i])
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(Theme.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .navigationTitle("JS 控制台 (\(lines.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        UIPasteboard.general.string = lines.joined(separator: "\n")
                        copied = true
                    } label: {
                        Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .disabled(lines.isEmpty)
                }
            }
        }
    }
}

// MARK: - ④ 诊断时间线

struct DiagTimelineSheet: View {
    @Environment(\.dismiss) private var dismiss
    let logs: [String]

    private var groups: [EngineLogTimeline.Group] { EngineLogTimeline.groups(logs) }
    private var timings: [(step: String, ms: Int)] { EngineLogTimeline.timings(logs) }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if !timings.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("分步耗时")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            let recent = Array(timings.reversed().prefix(12))
                            ForEach(recent.indices, id: \.self) { i in
                                HStack {
                                    Text(recent[i].step)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Theme.ink)
                                        .frame(width: 52, alignment: .leading)
                                    Text(EngineLogTimeline.fmtMS(recent[i].ms))
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(recent[i].ms >= 3000 ? .orange : Theme.sub)
                                    Spacer()
                                }
                            }
                        }
                        .padding(12)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
                    }
                    ForEach(groups) { g in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(g.id)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.accent)
                                Text("\(g.lines.count) 条")
                                    .font(.caption2)
                                    .foregroundStyle(Theme.sub)
                                if g.errors > 0 {
                                    Text("⚠️ \(g.errors)")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.red)
                                }
                                Spacer()
                            }
                            ForEach(g.lines.indices, id: \.self) { i in
                                Text(g.lines[i])
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(EngineLogTimeline.isError(g.lines[i]) ? .red : Theme.sub)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
                    }
                }
                .padding(12)
            }
            .navigationTitle("诊断时间线 (\(groups.count) 步 / \(logs.count) 条)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}
