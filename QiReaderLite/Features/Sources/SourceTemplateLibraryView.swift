import SwiftUI
import UIKit

// ⭐⭐⭐ 书源模板库（build 1044 · 2026-12-27「全做」清单 P3 第 7 项）⭐⭐⭐
//
// 资源：Resources/SourceTemplates.json（6 套骨架：CSS 列表 / XPath 列表 / JSON 接口 / POST 搜索 / 签名接口 / 分页目录）
//   ⇒ 点开一份：看模板说明 + 要改哪几处 + 骨架 JSON
//   ⇒ 可以「复制 JSON」（拿去书源编辑器里改）或「导入为书源」（直接进列表，再改）
//
// 纯逻辑（解析 / 校验 / 搜索）在 Core/SourceTemplates.swift（沙盒门禁真跑）

struct SourceTemplateLibraryView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var keyword = ""
    @State private var picked: SourceTemplate?

    private var list: [SourceTemplate] { SourceTemplates.matching(keyword) }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    TextField("搜模板（名字 / 站点类型）", text: $keyword)
                        .font(.system(size: 13))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                .padding(10)
                .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                if list.isEmpty {
                    Text(SourceTemplates.bundled.isEmpty ? "模板资源没打进 App" : "没有匹配的模板")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(list) { t in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(t.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(Theme.ink)
                                Text(t.site)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.accent)
                                Text(t.summary)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.sub)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                            .onTapGesture { picked = t }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("书源模板库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("好") { dismiss() }
                }
            }
            .sheet(item: $picked) { t in
                SourceTemplateDetailSheet(template: t)
            }
        }
    }
}

struct SourceTemplateDetailSheet: View {
    let template: SourceTemplate
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SourceStore
    @State private var importedNote = ""

    private var problems: [String] { SourceTemplates.validate(template) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(template.name)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                    Text(template.site)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.accent)
                    Text(template.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)

                    if !template.tips.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("要改哪几处")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Theme.ink)
                            ForEach(Array(template.tips.enumerated()), id: \.offset) { _, tip in
                                Text("· " + tip)
                                    .font(.system(size: 12))
                                    .foregroundStyle(Theme.sub)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }

                    if !problems.isEmpty {
                        Text("模板自检没过：" + problems.joined(separator: "；"))
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.tagOrange)
                    }

                    Text(template.json)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Terminal.glass2, in: .rect(cornerRadius: 10))

                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = template.json
                            Toast.show("已复制模板 JSON")
                        } label: {
                            Label("复制 JSON", systemImage: "doc.on.doc")
                                .font(.system(size: 13, weight: .medium))
                        }
                        Button {
                            importTemplate()
                        } label: {
                            Label("导入为书源", systemImage: "plus.circle")
                                .font(.system(size: 13, weight: .medium))
                        }
                    }

                    if !importedNote.isEmpty {
                        Text(importedNote)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }

                    Text("提示：导入后到书源列表里点开它，用编辑器把 bookSourceUrl / 规则改成目标站的，再用「规则调试器」一条条试。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("模板")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func importTemplate() {
        guard let data = template.json.data(using: .utf8),
              // ⭐⭐⭐ build 1059：导入流程必须 archive:false（解析时就存档 ⇒ 污染判定基准）⭐⭐⭐
            let parsed = try? BookSourceParser.parse(data, archive: false) else {
            importedNote = "这个模板的 JSON 解析不了"
            return
        }
        let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        let diff = store.importSources(parsed, raws: BookSourceParser.rawDicts(from: raw))
        importedNote = "已导入：新增 \(diff.added) · 更新 \(diff.updated) · 未变 \(diff.unchanged)"
    }
}
