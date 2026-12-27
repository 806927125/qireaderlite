import Foundation

// ⭐⭐⭐ 影视来源模块（build 1027 · 合入自 skydeadpeng/hongguo-android-cast，GPL-3.0）⭐⭐⭐
//
// 仓库里那 25 个「影视来源」是**JS 模块**（module.exports = { categories, catalogPage, search, detail, resolveMedia }），
// 由宿主提供 host.* 运行时（fetchText / parseHtml / cacheGet / finishMedia …）。
// ⇒ 轻阅这边**原样搬 JS + 用系统 JavaScriptCore 当引擎** ⇒ 不用为 22 个站逐个重写解析
//   （本文件 = 纯 Foundation 的那一半：模块清单 + 数据模型；JS 宿主在 VideoJSRuntime.swift）
//
// ⚠️ 红果 / 黄果 的归属（用户 2026-12-26 两次交待）：
//   ① 「红果用现在这套」⇒ 轻阅自己的红果短剧（HongguoPlayback：单集版 video_tab）**不动**
//   ② 「黄果还是要的」⇒ 仓库里三个黄果模块（huangguo-video / huangguo-old / huangguoai）
//      **照样要**，跟其他 22 个一起列在「影视」里 ⭐
//   ⇒ 所以 25 个模块一个都不筛（只有 id 去重 + code 缺失才丢）

/// 一个影视来源模块（清单 + 源码）
struct VideoModuleEntry: Hashable, Identifiable {
    let id: String
    let name: String
    let version: String
    let summary: String
    let adult: Bool
    let capabilities: [String]
    let hosts: [String]
    let baseUrl: String
    let mediaReferer: String
    let allowEmptyCatalog: Bool
    let code: String

    init?(json: [String: Any]) {
        guard let id = json["id"] as? String, !id.isEmpty else { return nil }
        guard let code = json["code"] as? String, code.contains("module.exports") else { return nil }
        self.id = id
        self.name = (json["name"] as? String) ?? id
        self.version = (json["version"] as? String) ?? ""
        self.summary = (json["description"] as? String) ?? ""
        self.adult = (json["adult"] as? Bool) ?? false
        self.capabilities = (json["capabilities"] as? [String]) ?? []
        self.hosts = (json["hosts"] as? [String]) ?? []
        self.baseUrl = (json["baseUrl"] as? String) ?? ""
        self.mediaReferer = (json["mediaReferer"] as? String) ?? ""
        self.allowEmptyCatalog = (json["allowEmptyCatalog"] as? Bool) ?? false
        self.code = code
    }
}

/// 打包进 App 的影视模块包（Resources/VideoModules.json）
struct VideoModulePack {
    let modules: [VideoModuleEntry]

    /// 资源坏了 / 缺文件 ⇒ 空包（不崩、不挡启动）
    static func decode(_ data: Data) -> VideoModulePack {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rows = root["modules"] as? [[String: Any]] else { return VideoModulePack(modules: []) }
        let entries = rows.compactMap(VideoModuleEntry.init(json:))
        return VideoModulePack(modules: entries)
    }

    static func bundled() -> VideoModulePack {
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "VideoModules", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return VideoModulePack(modules: []) }
        return decode(data)
    }

    /// 真正能用的模块：同 id 只留一个（保持原顺序）
    /// ⚠️ 不再筛红果/黄果：25 个都要（用户 2026-12-26「黄果还是要的」）
    var usable: [VideoModuleEntry] {
        var seen = Set<String>()
        var out: [VideoModuleEntry] = []
        for entry in modules {
            if !seen.insert(entry.id).inserted { continue }
            out.append(entry)
        }
        return out
    }

    /// 给「影视来源」列表用的可显示列表（文件名 && 中文名）
    var displayList: [VideoModuleEntry] { usable }
}

// MARK: - 数据模型（模块返回的 JSON ⇒ Swift）

/// 宽松取值：模块给的字段可能是字符串 / 数字 / 缺失
enum VideoJSON {
    static func string(_ any: Any?) -> String {
        switch any {
        case let s as String: return s
        case let n as NSNumber: return n.stringValue
        case let b as Bool: return b ? "true" : "false"
        default: return ""
        }
    }

    static func bool(_ any: Any?) -> Bool {
        switch any {
        case let b as Bool: return b
        case let n as NSNumber: return n.boolValue
        case let s as String: return s == "true" || s == "1"
        default: return false
        }
    }

    static func stringArray(_ any: Any?) -> [String] {
        guard let rows = any as? [Any] else { return [] }
        return rows.map { string($0) }.filter { !$0.isEmpty }
    }
}

/// 分类（「最新」「电影」「电视剧」…）
struct VideoCategory: Hashable, Identifiable {
    let id: String
    let name: String
}

/// 一部片（模块 drama 对象的子集）
struct VideoDrama: Hashable, Identifiable {
    let id: String
    let source: String
    let sourceId: String
    let title: String
    let cover: String
    let desc: String
    let remark: String
    let categoryName: String
    let tags: [String]
    let totalEpisode: String

    init?(json: [String: Any], source: String) {
        let sourceId = VideoJSON.string(json["sourceId"])
        let title = VideoJSON.string(json["title"]).isEmpty
            ? VideoJSON.string(json["name"]) : VideoJSON.string(json["title"])
        guard !title.isEmpty else { return nil }
        self.sourceId = sourceId
        self.source = VideoJSON.string(json["source"]).isEmpty ? source : VideoJSON.string(json["source"])
        let rawId = VideoJSON.string(json["id"])
        self.id = rawId.isEmpty ? (sourceId.isEmpty ? title : "\(source):\(sourceId)") : rawId
        self.title = title
        let cover = VideoJSON.string(json["cover"]).isEmpty
            ? VideoJSON.string(json["coverUrl"]) : VideoJSON.string(json["cover"])
        self.cover = cover
        let desc = VideoJSON.string(json["desc"]).isEmpty
            ? VideoJSON.string(json["intro"]) : VideoJSON.string(json["desc"])
        self.desc = desc
        self.remark = VideoJSON.string(json["remark"])
        self.categoryName = VideoJSON.string(json["categoryName"])
        self.tags = VideoJSON.stringArray(json["tags"])
        self.totalEpisode = VideoJSON.string(json["totalEpisode"])
    }
}

/// 一集
struct VideoChapter: Hashable, Identifiable {
    let id: String
    let title: String
    let index: Int
    /// ⭐⭐⭐ build 1042（hanime1 实测）：模块在 resolveMedia 里还会读 chapter 的别的字段 ——
    ///   `videoUrl`（hanime1 强校验 / chaoliu 兜底）、`pageUrl`（guipian/heitao/hanxiaoquan 兜底）、
    ///   `referer`（huangguoai）⇒ 只传 id 就给「播放任务与视频 ID 不一致」⭐
    ///   ⇒ detail 返回的 chapter 里**标量字段**全留着（字符串化，能 Hashable），调 resolveMedia 时原样带回去
    let extras: [String: String]

    init?(json: [String: Any], fallbackIndex: Int) {
        let id = VideoJSON.string(json["id"])
        guard !id.isEmpty else { return nil }
        let title = VideoJSON.string(json["title"])
        self.id = id
        self.title = title.isEmpty ? "第\(fallbackIndex)集" : title
        let number = Int(VideoJSON.string(json["currentEpisode"])) ?? fallbackIndex
        self.index = number > 0 ? number : fallbackIndex
        var extra: [String: String] = [:]
        for (key, value) in json {
            if value is [String: Any] || value is [Any] || value is NSNull { continue }   // 嵌套的不要（Hashable 要稳）
            let text = VideoJSON.string(value)
            if !text.isEmpty { extra[key] = text }
        }
        self.extras = extra
    }
}

/// 分类列表某一页
struct VideoCatalogPage {
    var items: [VideoDrama] = []
    var hasMore: Bool = false

    init(json: [String: Any], source: String) {
        let rows = (json["items"] as? [[String: Any]]) ?? []
        items = rows.compactMap { VideoDrama(json: $0, source: source) }
        hasMore = VideoJSON.bool(json["hasMore"])
    }
}

/// 详情（片子 + 选集）
struct VideoDetail {
    var drama: VideoDrama
    var chapters: [VideoChapter]
}

/// 一条线路（播放地址 + 线路名）
struct VideoVariant: Hashable, Identifiable {
    let url: String
    let referer: String
    let userAgent: String
    let label: String
    var id: String { url + "|" + label }
}

/// 取到的播放信息（finishMedia 的产物）
struct VideoMedia {
    let url: String
    let format: String
    let referer: String
    let userAgent: String
    let playlist: String
    let durationMs: Int
    let variants: [VideoVariant]

    init?(json: [String: Any]) {
        let url = VideoJSON.string(json["url"])
        guard !url.isEmpty else { return nil }
        self.url = url
        self.format = VideoJSON.string(json["format"])
        self.referer = VideoJSON.string(json["referer"])
        self.userAgent = VideoJSON.string(json["userAgent"])
        self.playlist = VideoJSON.string(json["playlist"])
        self.durationMs = Int(VideoJSON.string(json["durationMs"])) ?? 0
        let rows = (json["variants"] as? [[String: Any]]) ?? []
        self.variants = rows.compactMap { row in
            let u = VideoJSON.string(row["url"])
            guard !u.isEmpty else { return nil }
            let label = VideoJSON.string(row["label"])
            return VideoVariant(url: u,
                                referer: VideoJSON.string(row["referer"]),
                                userAgent: VideoJSON.string(row["userAgent"]),
                                label: label.isEmpty ? "线路" : label)
        }
    }

    /// 播放时要带的请求头（AVPlayer 的 AVURLAssetHTTPHeaderFieldsKey）
    var headers: [String: String] {
        var out: [String: String] = [:]
        if !referer.isEmpty { out["Referer"] = referer }
        if !userAgent.isEmpty { out["User-Agent"] = userAgent }
        return out
    }
}
