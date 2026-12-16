import Foundation

// ⭐⭐⭐⭐⭐ **书源订阅**（2026-12-16 用户拍板：「书源订阅」）⭐⭐⭐⭐⭐
//
// 语义（对齐 Legado 的「远程书源」）：
//   · 订阅 = 一个**书源 JSON 直链**（单个对象 / 数组都行，BookSourceParser 全认）
//   · 刷新 = 拉 JSON ⇒ 走 `SourceStore.importSources`（**新增/更新/未变**三态判定复用
//     既有导入链 ⇒ 站方改了规则会自动覆盖，没改的保留用户在 App 里的改动）⭐⭐⭐
//   · 自动刷新 = App 启动时把**超过 24 小时没刷**的订阅各刷一遍（不挡启动，后台 Task）⭐⭐⭐
//
// ⚠️ 拉取判定与 `URLImportView` 同一套：非 2xx 报错、HTML 前缀报错
//   （GitHub /blob/ 返回网页 ⇒ 提示改用 raw.githubusercontent.com）⭐⭐⭐
struct SourceSubscription: Codable, Identifiable, Hashable {
    var id: String { url }
    var url: String
    /// 展示名（默认取 host；用户没起名就用它）
    var name: String = ""
    var lastRefreshAt: Date? = nil
    /// 上次刷新结果（「新增 2 · 更新 1」/ 错误原文）
    var lastResult: String? = nil

    var displayName: String {
        if !name.isEmpty { return name }
        return URL(string: url)?.host ?? url
    }
}

@MainActor
final class SourceSubscriptionStore: ObservableObject {
    static let shared = SourceSubscriptionStore()

    @Published private(set) var items: [SourceSubscription] = []
    @Published private(set) var refreshing = false

    private var file: URL { AppPaths.documents.appendingPathComponent("source_subscriptions.json") }

    private init() {
        if let d = try? Data(contentsOf: file),
           let list = try? AppDecoder.decode([SourceSubscription].self, from: d) {
            items = list
        }
    }

    /// 添加订阅（http/https 直链；同 URL 去重）。返回错误文案，nil = 成功。
    @discardableResult
    func add(url raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host != nil else {
            return "地址不对：要 http(s) 的书源 JSON 直链"
        }
        guard !items.contains(where: { $0.url == s }) else { return "这条链接已经订阅过了" }
        items.append(SourceSubscription(url: s))
        persist()
        return nil
    }

    func remove(_ id: String) {
        items.removeAll { $0.id == id }
        persist()
    }

    /// 刷新一条订阅：拉 JSON ⇒ 走共享导入链 ⇒ 记录结果
    @discardableResult
    func refresh(_ id: String, into store: SourceStore) async -> String {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return "订阅不存在" }
        let result = await Self.fetchAndImport(url: items[idx].url, into: store)
        // 刷新期间用户可能删了这条 ⇒ 重新找
        if let i = items.firstIndex(where: { $0.id == id }) {
            items[i].lastRefreshAt = Date()
            items[i].lastResult = result
            persist()
        }
        return result
    }

    /// 全部刷新（串行：导入链有「先比后存」的存档写盘，串行最稳）
    func refreshAll(into store: SourceStore) async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        for sub in items {
            _ = await refresh(sub.id, into: store)
        }
    }

    /// 启动时的自动刷新：只刷「超过 24 小时没刷 / 从没刷过」的
    func refreshDue(into store: SourceStore) async {
        let due = items.contains { sub in
            guard let t = sub.lastRefreshAt else { return true }
            return Date().timeIntervalSince(t) > 24 * 60 * 60
        }
        guard due, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        for sub in items {
            if let t = sub.lastRefreshAt, Date().timeIntervalSince(t) <= 24 * 60 * 60 { continue }
            _ = await refresh(sub.id, into: store)
        }
    }

    /// 拉取 + 导入（与 URLImportView 同一套判定；错误要说人话）
    private nonisolated static func fetchAndImport(url: String, into store: SourceStore) async -> String {
        guard let u = URL(string: url) else { return "地址不对" }
        var req = URLRequest(url: u)
        req.timeoutInterval = 60
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return "HTTP \(http.statusCode)"
            }
            if let text = String(data: data, encoding: .utf8),
               text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<") {
                return "拿到的是网页不是 JSON。GitHub 要用 raw.githubusercontent.com 域名"
            }
            // ⭐⭐⭐ archive: false ⇒ 先比后存（「未变」判定才成立）⭐⭐⭐
            let parsed = try BookSourceParser.parse(data, archive: false)
            let st = await store.importSources(parsed.list, raws: parsed.raws)
            return st.summary
        } catch {
            return error.localizedDescription
        }
    }

    private func persist() {
        let snapshot = items
        let target = file
        DispatchQueue.global(qos: .utility).async {
            guard let d = try? AppEncoder.encode(snapshot) else { return }
            try? d.write(to: target, options: .atomic)
        }
    }
}