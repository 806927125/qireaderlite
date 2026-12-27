import Foundation

// ⭐⭐⭐ 书源模板库（build 1044 · 2026-12-27「全做」清单 P3 第 7 项）⭐⭐⭐
//
// 资源：`QiReaderLite/Resources/SourceTemplates.json`（格式：{ templates: [ { id, name, site, summary, json, tips } ] }）
//   `json` 是**一份能直接导入 / 在书源编辑器里改的骨架**（占位域名 + 规则骨架 + 必填字段齐全）
//
// 纯 Foundation ⇒ 沙盒能真编真测（列表页在 Features/Sources/SourceTemplateLibraryView.swift）

struct SourceTemplate: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    /// 适用站点类型（静态列表 / 接口 / 需要 JS …）
    let site: String
    let summary: String
    /// 骨架书源 JSON 文本
    let json: String
    /// 用这模板要改哪几处
    let tips: [String]
}

enum SourceTemplates {
    /// 解析资源（纯函数 ⇒ 门禁能真测）
    static func decode(_ data: Data) -> [SourceTemplate]? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["templates"] as? [[String: Any]] else { return nil }
        var out: [SourceTemplate] = []
        for r in rows {
            guard let id = r["id"] as? String, !id.isEmpty,
                  let name = r["name"] as? String, !name.isEmpty,
                  let json = r["json"] as? String, !json.isEmpty else { continue }
            out.append(SourceTemplate(id: id, name: name,
                                      site: (r["site"] as? String) ?? "",
                                      summary: (r["summary"] as? String) ?? "",
                                      json: json,
                                      tips: (r["tips"] as? [String]) ?? []))
        }
        return out.isEmpty ? nil : out
    }

    /// 打包进 App 的那份（资源不在 ⇒ 空表，不崩）
    static let bundled: [SourceTemplate] = {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "SourceTemplates", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return decode(data) ?? []
    }()

    /// 校验一份模板：JSON 得能解析 + 必填字段在 + bookSourceUrl 不是空的
    static func validate(_ template: SourceTemplate) -> [String] {
        guard let data = template.json.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return ["模板 JSON 解析不了"]
        }
        var problems: [String] = []
        for key in ["bookSourceName", "bookSourceUrl", "ruleSearch", "ruleToc", "ruleContent"] where obj[key] == nil {
            problems.append("缺字段 \(key)")
        }
        if ((obj["bookSourceUrl"] as? String) ?? "").trimmingCharacters(in: .whitespaces).isEmpty {
            problems.append("bookSourceUrl 是空的")
        }
        return problems
    }

    /// 按关键词搜（名字 / 站点类型 / 说明）
    static func matching(_ keyword: String, in list: [SourceTemplate]? = nil) -> [SourceTemplate] {
        let all = list ?? bundled
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(q) || $0.site.lowercased().contains(q)
                || $0.summary.lowercased().contains(q)
        }
    }
}
