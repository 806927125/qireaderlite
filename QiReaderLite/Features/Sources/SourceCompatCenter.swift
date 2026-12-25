import SwiftUI
import LegadoEngine

// ⭐⭐⭐⭐⭐ **适配规则库（热更新）中心**（2026-12-25）
//   · 启动（24h 一次）/ 手动「检查规则库更新」→ 拉远端 compat JSON → 存本机 → 塞进引擎 SourceEnvironment
//   · 引擎在 JSPrelude 之后、书源 jsLib 前后执行这些脚本 ⇒ 以后补 JS/API 兼容层不用发新包
//   · 状态存 UserDefaults；书源订阅页显示「兼容规则库」卡片
//
// ⭐⭐⭐⭐⭐ **安全网（用户：「热更新与规则的安全网 1-4」）**：
//   ① 灰度发布：远端条目带 percent ⇒ 命中分桶才生效（出问题把比例调小即可）
//   ② 按源开关：用户可对某个源单独关掉规则库
//   ③ 单条禁用：用户可单独禁用某条 compat 条目
//   ④ 签名校验：条目带 signature ⇒ 校验不过直接不执行
//   ＋ 回滚：本机保留最近 8 版远端规则库，可一键回退
@MainActor
final class SourceCompatCenter: ObservableObject {
    static let shared = SourceCompatCenter()
    /// 默认规则库 = 仓库里的 sources/qireaderlite-compat.json（raw 直链）
    static let defaultURL = "https://raw.githubusercontent.com/806927125/qireaderlite/main/sources/qireaderlite-compat.json"

    @Published var checking = false
    @Published var autoCheck: Bool = true
    @Published private(set) var lastCheck: Date? = nil
    @Published private(set) var lastResult: String = ""
    @Published private(set) var loadedSummary: String = ""
    @Published private(set) var hasLibrary: Bool = false
    /// 当前远端规则库的条目（用于卡片里逐条开关）
    @Published private(set) var entries: [SourceCompatEntry] = []
    /// 远端版本号 / 更新说明（做「变更公告」）
    @Published private(set) var remoteVersion: Int = 0
    @Published private(set) var remoteNote: String = ""
    @Published private(set) var remoteUpdated: String = ""

    private let lastCheckKey = "compat.library.lastCheck"
    private let resultKey = "compat.library.lastResult"
    private let autoKey = "compat.library.auto"
    private let rawKey = "compat.library.raw"

    private init() {
        lastCheck = UserDefaults.standard.object(forKey: lastCheckKey) as? Date
        lastResult = UserDefaults.standard.string(forKey: resultKey) ?? ""
        autoCheck = (UserDefaults.standard.object(forKey: autoKey) as? Bool) ?? true
        applyToEngine()
    }

    // MARK: - 生效判定（安全网核心）

    /// 某条条目当前的判定结果（灰度/禁用/签名）——UI 上要显示「为什么没生效」
    func decision(for entry: SourceCompatEntry) -> SourceCompatSafety.Decision {
        SourceCompatSafety.decision(entry,
                                    sourceURL: entry.url,
                                    disabledEntryIDs: SourceCompatLocalStore.disabledEntryIDs(),
                                    disabledSourceURLs: SourceCompatLocalStore.disabledSourceURLs())
    }

    /// 远端 + 本地条目合并（去重 + 本地覆盖同名远端条）
    private func mergedEntries(remote: [SourceCompatEntry], local: [SourceCompatEntry]) -> [SourceCompatEntry] {
        var merged = remote
        for l in local {
            merged.removeAll { $0.url == l.url && $0.nameContains == l.nameContains }
            merged.append(l)
        }
        return merged
    }

    /// 把本机缓存的规则库（远端 + AI 修源本地条目）塞进引擎（离线也生效；App 启动时调一次）
    func applyToEngine() {
        var version = 0
        var globalPre = ""
        var globalPost = ""
        var remoteEntries: [SourceCompatEntry] = []
        if let raw = UserDefaults.standard.string(forKey: rawKey),
           let data = raw.data(using: .utf8),
           let set = SourceCompatCodec.parse(data) {
            version = set.version
            globalPre = set.globalPre
            globalPost = set.globalPost
            remoteEntries = set.entries
            remoteVersion = set.version
            remoteNote = set.note
            remoteUpdated = set.updated
        }
        let local = SourceCompatLocalStore.load()
        let merged = mergedEntries(remote: remoteEntries, local: local)
        entries = remoteEntries
        // ⭐⭐⭐⭐⭐ 签名不过的条目**直接不执行**（防篡改/防误改）——安全网第 4 条
        let trusted = merged.filter { SourceCompatSafety.signatureOK($0) }
        let hasAny = !trusted.isEmpty
            || !globalPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !globalPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasAny else {
            hasLibrary = false
            loadedSummary = ""
            return
        }
        // 灰度/按源禁用/单条禁用的**最终裁决在引擎侧**（同一套分桶算法 ⇒ 不会出现两边不一致）
        let rules = trusted.map {
            LegadoEngineHost.CompatRule(id: $0.id, url: $0.url, nameContains: $0.nameContains,
                                        pre: $0.pre, post: $0.post,
                                        enabled: $0.enabled, percent: $0.percent)
        }
        ChaiyueRuntime.environment.setCompatLibrary(globalPre: globalPre, globalPost: globalPost,
                                                    rules: rules,
                                                    disabledEntryIDs: SourceCompatLocalStore.disabledEntryIDs(),
                                                    disabledSourceURLs: SourceCompatLocalStore.disabledSourceURLs())
        hasLibrary = true
        let base = version > 0 ? "v\(version) · \(trusted.count) 条规则" : "\(trusted.count) 条规则"
        loadedSummary = base + (local.isEmpty ? "" : "（含本地 AI \(local.count) 条）")
    }

    /// AI 修源写的兼容脚本（本源 pre/post）：存本机 + 立即注入引擎 + 丢旧会话
    @discardableResult
    func applyLocalCompat(url: String, pre: String, post: String, note: String = "") -> String {
        guard SourceCompatLocalStore.upsert(url: url, pre: pre, post: post) else {
            return "没有可写入的引擎规则库脚本"
        }
        applyToEngine()
        LegadoEngineBackend.shared.dropAllSessions()
        let entry = SourceCompatLocalStore.localEntry(forURL: url)
        engineLog("[AI 修源] 写入本机引擎规则库：\(url) · pre \(entry?.pre.count ?? 0) 字 / post \(entry?.post.count ?? 0) 字")
        return "已写入引擎规则库（本机）"
    }

    // MARK: - 安全网操作

    /// 单条禁用 / 启用
    func setEntryEnabled(_ enabled: Bool, id: String) {
        var ids = SourceCompatLocalStore.disabledEntryIDs()
        if enabled { ids.remove(id) } else { ids.insert(id) }
        SourceCompatLocalStore.setDisabledEntryIDs(ids)
        applyToEngine()
        LegadoEngineBackend.shared.dropAllSessions()
    }

    /// 按源开关：关掉某个源的全部规则库
    func setSourceEnabled(_ enabled: Bool, url: String) {
        var urls = SourceCompatLocalStore.disabledSourceURLs()
        if enabled { urls.remove(url) } else { urls.insert(url) }
        SourceCompatLocalStore.setDisabledSourceURLs(urls)
        applyToEngine()
        LegadoEngineBackend.shared.dropAllSessions()
    }

    func isSourceEnabled(_ url: String) -> Bool {
        !SourceCompatLocalStore.disabledSourceURLs().contains(url)
    }

    func isEntryEnabled(_ id: String) -> Bool {
        !SourceCompatLocalStore.disabledEntryIDs().contains(id)
    }

    /// 历史版本（回滚用）
    var history: [SourceCompatLocalStore.HistoryItem] { SourceCompatLocalStore.history() }

    /// 回滚到某一版远端规则库
    @discardableResult
    func rollback(to item: SourceCompatLocalStore.HistoryItem) -> String {
        UserDefaults.standard.set(item.raw, forKey: rawKey)
        applyToEngine()
        LegadoEngineBackend.shared.dropAllSessions()
        engineLog("[兼容规则库] 回滚到 v\(item.version)")
        return "已回滚到 v\(item.version)（\(item.updated)）"
    }

    func setAutoCheck(_ on: Bool) {
        autoCheck = on
        UserDefaults.standard.set(on, forKey: autoKey)
    }

    /// 启动时用：距上次检查超过 24h 才拉（不挡启动）
    func refreshIfDue() async {
        guard autoCheck, !checking else { return }
        if let last = lastCheck, Date().timeIntervalSince(last) < 24 * 3600 { return }
        await refresh()
    }

    /// 拉规则库 → 解析 → 存本机 + 存历史版本 → 注入引擎
    @discardableResult
    func refresh() async -> String {
        guard !checking else { return lastResult }
        checking = true
        defer { checking = false }
        let result = await Self.fetchAndApply()
        lastCheck = Date()
        lastResult = result
        UserDefaults.standard.set(lastCheck, forKey: lastCheckKey)
        UserDefaults.standard.set(result, forKey: resultKey)
        engineLog("[兼容规则库] \(result)")
        return result
    }

    private static func fetchAndApply() async -> String {
        guard let url = URL(string: defaultURL), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            return "规则库地址不对：要 http(s) 直链"
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { return "拉规则库失败：HTTP \(code)" }
            guard let set = SourceCompatCodec.parse(data) else { return "规则库 JSON 格式不对（或超过 \(maxMB)MB）" }
            let raw = String(decoding: data, as: UTF8.self)
            // 存历史版本（回滚用）——同版不重复存
            SourceCompatLocalStore.pushHistory(version: set.version, updated: set.updated, raw: raw)
            UserDefaults.standard.set(raw, forKey: "compat.library.raw")
            let center = SourceCompatCenter.shared
            center.applyToEngine()
            // 旧 JSContext 里还留着旧版兼容脚本 ⇒ 丢弃温会话，下一次 op 用新库
            LegadoEngineBackend.shared.dropAllSessions()
            return "已更新：\(set.summary)"
        } catch {
            return "拉规则库失败：\(error.localizedDescription)"
        }
    }

    private static let maxMB = "2"
}
