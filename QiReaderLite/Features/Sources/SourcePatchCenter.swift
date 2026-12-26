import SwiftUI

// ⭐⭐⭐ **适配补丁热更新中心**（2026-12-25 用户：「这些没适配的规则，app 热更新一下」）
//   · 启动（24h 一次）/ 手动「检查更新」→ 拉补丁 JSON → 匹配本机书源 → 按点路径写回规则
//   · 状态存 UserDefaults；书源订阅页显示「适配补丁」卡片
@MainActor
final class SourcePatchCenter: ObservableObject {
    static let shared = SourcePatchCenter()
    /// 默认补丁表 = 仓库里的 sources/qireaderlite-adapter-patches.json（raw 直链）
    static let defaultURL = "https://raw.githubusercontent.com/806927125/qireaderlite/main/sources/qireaderlite-adapter-patches.json"

    @Published var checking = false
    @Published private(set) var lastCheck: Date? = nil
    @Published private(set) var lastResult: String = ""

    private let lastCheckKey = "adapter.patches.lastCheck"
    private let resultKey = "adapter.patches.lastResult"
    private let urlKey = "adapter.patches.url"
    private let autoKey = "adapter.patches.auto"

    private init() {
        lastCheck = UserDefaults.standard.object(forKey: lastCheckKey) as? Date
        lastResult = UserDefaults.standard.string(forKey: resultKey) ?? ""
    }

    var patchURL: String {
        let s = UserDefaults.standard.string(forKey: urlKey) ?? ""
        return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? Self.defaultURL : s
    }

    var autoCheck: Bool {
        get { (UserDefaults.standard.object(forKey: autoKey) as? Bool) ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoKey); objectWillChange.send() }
    }

    func setURL(_ s: String) {
        UserDefaults.standard.set(s.trimmingCharacters(in: .whitespacesAndNewlines), forKey: urlKey)
        objectWillChange.send()
    }

    /// 启动时用：距上次检查超过 24h 才拉（不挡启动）
    func refreshIfDue(store: SourceStore) async {
        guard autoCheck else { return }
        if checking { return }
        if let last = lastCheck, Date().timeIntervalSince(last) < 24 * 3600 { return }
        await refresh(store: store)
    }

    /// 拉补丁 → 匹配本机书源 → 应用 → 记账
    @discardableResult
    func refresh(store: SourceStore) async -> String {
        guard !checking else { return lastResult }
        checking = true
        defer { checking = false }
        let result = await Self.run(urlString: patchURL, store: store)
        lastCheck = Date()
        lastResult = result
        UserDefaults.standard.set(lastCheck, forKey: lastCheckKey)
        UserDefaults.standard.set(result, forKey: resultKey)
        engineLog("[适配补丁] \(result)")
        return result
    }

    private static func run(urlString: String, store: SourceStore) async -> String {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil else {
            return "补丁地址不对：要 http(s) 直链"
        }
        do {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else { return "拉补丁失败：HTTP \(code)" }
            guard let set = SourcePatchCodec.parse(data) else { return "补丁 JSON 格式不对" }
            if set.patches.isEmpty { return "补丁表是空的（v\(set.version)）" }
            var applied = 0
            var report: [String] = []
            var already: [String] = []
            var skipped: [String] = []
            let sources = store.sources
            for patch in set.patches {
                for src in sources where SourcePatchCodec.matches(patch, source: src) {
                    // 原规则指纹不匹配：可能「已经打过补丁（值 == 补丁后）」，也可能「不是这份源」
                    guard SourcePatchCodec.fingerprintMatches(patch, source: src) else {
                        if SourcePatchCodec.isApplied(patch, source: src) {
                            already.append("\(patch.id) → \(src.name)")
                        } else {
                            skipped.append("\(patch.id) → \(src.name)（原规则指纹不匹配）")
                        }
                        continue
                    }
                    guard let r = SourcePatchCodec.apply(patch, to: src) else {
                        report.append("\(patch.id) 应用失败")
                        continue
                    }
                    // ⭐⭐⭐⭐⭐ 自动快照：补丁写入前先存一版（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
                    if let raw = SourceRawArchive.raw(for: src.bookSourceUrl) {
                        SourceSnapshotStore.push(for: src.bookSourceUrl, raw: raw, reason: "补丁 \(patch.id) 前")
                    }
                    store.importSources([r.source], raws: r.raws)
                    // 连 bookSourceUrl 都改了的补丁 ⇒ 旧 key 删掉（别变两条源）
                    if r.source.bookSourceUrl != src.bookSourceUrl {
                        store.remove(ids: [src.bookSourceUrl])
                    }
                    applied += 1
                    report.append("\(patch.id) → \(r.source.name)")
                }
            }
            let alreadyText = already.isEmpty ? "" : "；已是最新：\(already.joined(separator: "、"))"
            let skipText = skipped.isEmpty ? "" : "；跳过：\(skipped.joined(separator: "、"))"
            if applied == 0 {
                if !already.isEmpty { return "补丁已是最新（已生效）\(alreadyText)\(skipText)" }
                if !skipped.isEmpty { return "没有打补丁\(skipText)" }
                return "没匹配到需要打补丁的源（共 \(set.patches.count) 条）"
            }
            return "已打 \(applied) 条：\(report.joined(separator: "、"))\(alreadyText)\(skipText)"
        } catch {
            return "拉补丁失败：\(error.localizedDescription)"
        }
    }
}
