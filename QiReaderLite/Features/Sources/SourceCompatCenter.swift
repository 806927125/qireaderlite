import SwiftUI

// ⭐⭐⭐ **适配规则库（热更新）中心**（2026-12-25）
//   · 启动（24h 一次）/ 手动「检查规则库更新」→ 拉远端 compat JSON → 存本机 → 塞进引擎 SourceEnvironment
//   · 引擎在 JSPrelude 之后、书源 jsLib 前后执行这些脚本 ⇒ 以后补 JS/API 兼容层不用发新包
//   · 状态存 UserDefaults；书源订阅页显示「兼容规则库」卡片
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

    /// 把本机缓存的规则库（远端 + AI 修源本地条目）塞进引擎（离线也生效；App 启动时调一次）
    func applyToEngine() {
        var version = 0
        var globalPre = ""
        var globalPost = ""
        var entries: [SourceCompatEntry] = []
        if let raw = UserDefaults.standard.string(forKey: rawKey),
           let data = raw.data(using: .utf8),
           let set = SourceCompatCodec.parse(data) {
            version = set.version
            globalPre = set.globalPre
            globalPost = set.globalPost
            entries = set.entries
        }
        // 本地条目（AI 修源写入）覆盖同名 url 的远端条目
        let local = SourceCompatLocalStore.load()
        for l in local {
            entries.removeAll { $0.url == l.url && $0.nameContains == l.nameContains }
            entries.append(l)
        }
        let hasAny = !entries.isEmpty
            || !globalPre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !globalPost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard hasAny else {
            hasLibrary = false
            loadedSummary = ""
            return
        }
        ChaiyueRuntime.environment.setCompatLibrary(globalPre: globalPre, globalPost: globalPost,
                                                    rules: entries.map { (url: $0.url, nameContains: $0.nameContains, pre: $0.pre, post: $0.post) })
        hasLibrary = true
        let base = version > 0 ? "v\(version) · \(entries.count) 条规则" : "\(entries.count) 条规则"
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

    /// 拉规则库 → 解析 → 存本机 → 注入引擎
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
