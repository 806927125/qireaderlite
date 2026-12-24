import Foundation

// ⭐⭐⭐⭐⭐ **登录服务层**（2026-12-11 · 照抄 Leaflow 的 `LoginServiceProtocol`）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么要有这一层** ⭐⭐⭐
//   登录面板（`SourceLoginSheet`）以前**直接调 `SourceService.shared.xxx`**（6 处）⇒
//   ① 面板**没法测**（真机才能跑）② 登录能力**散在两个文件里** ③ 想换实现就得改 UI ⭐⭐⭐
//   ⇒ Leaflow 的做法：`LoginService` / `LoginServiceProtocol` + `CookiePersistenceService`
//     + `LoginCheckExecutor` + `SourceLoginModifier` ⇒ **协议化、可注入** ⭐⭐⭐
//
// ⭐⭐⭐ **这里只放「登录面板要用的能力」**（不搬运整个 SourceService）⭐⭐⭐
//   ⇒ 站方表单（行 / viewName）· 动作（提交 / 跑脚本 / 行 action / 退出）· 登录态检测
//   ⇒ + **登录头槽**（看形态 / 看原文 / 删）—— 2026-12-11 新增 ⭐⭐⭐

/// 登录头槽的**快照**（给 UI 显示用；**不含原文** ⇒ 原文单独取）
struct LoginHeaderSnapshot: Equatable {
    /// 槽里有没有东西
    let isEmpty: Bool
    /// 形态（空 / JSON 头表 / 头部行 / 裸凭据）
    let kind: LoginHeaderShape.Kind
    /// 一行描述（形态 + 头名 + 长度）—— **不含凭据内容**
    let summary: String
    /// 会注入成请求头的头名（裸凭据 ⇒ 空）
    let headerNames: [String]
    /// 存了多少天（nil = 不知道 / 老版本没记）
    let ageDays: Int?

    /// ⭐⭐⭐ **一句话结论**（给用户看）⭐⭐⭐
    var verdict: String {
        if isEmpty { return "槽是空的 ⇒ 这个源没有登录头" }
        switch kind {
        case .token:
            if let ageDays, ageDays >= 2 {
                return "裸凭据（站方的 token 本体）· 存了 \(ageDays) 天 ⇒ token 常见有效期只有 3 天，**多半已过期**"
            }
            return "裸凭据（站方的 token 本体）⇒ 站方自己的 header JS 用 source.getLoginHeader() 取"
        case .jsonMap, .headerLines:
            let names = headerNames.isEmpty ? "（无）" : headerNames.joined(separator: "、")
            return "会注入每个请求的头：\(names)"
        case .empty:
            return "槽是空的 ⇒ 这个源没有登录头"
        }
    }
}

protocol LoginServicing {
    // ── 站方表单 ──
    func rows(for source: BookSource) async throws -> [SourceService.LoginRowDTO]
    func viewNames(for source: BookSource, expressions: [String]) async throws -> [String]

    // ── 动作 ──
    func submit(formValues: [String: String], for source: BookSource) async throws
    /// 跑站方完整的登录脚本（`loginUrl` + `login()`）
    func runLoginScript(for source: BookSource) async throws
    /// 跑**单行**的 action（字段级动作 ⇒ 只有那一个输入框在转圈）
    func run(action: String, formValues: [String: String], for source: BookSource)
        async throws -> (ok: Bool, message: String, messages: [String])
    func logout(for source: BookSource) async throws

    // ── 登录态 ──
    func probe(for source: BookSource) async throws -> (baseUrl: String, messages: [String], stationCheck: Bool)
    func ensureFastLine(for source: BookSource) async

    // ── 登录头槽（宿主能力）──
    func loginHeaderSnapshot(for source: BookSource) -> LoginHeaderSnapshot
    /// 原文（给「查看原文」用；**只给 UI，不进日志**）
    func loginHeaderRaw(for source: BookSource) -> String
    /// 删除登录头（用户点「删除」）
    func clearLoginHeader(for source: BookSource)
    /// ⭐⭐⭐ **用户手写登录头**（2026-12-12 · 补 Leaflow 的「登录头可改」）⭐⭐⭐
    ///   ⚠️ 不限形态（站方 token / JSON 头表 / 头部行都行），但「Cookie: …」这种**宿主旧格式**
    ///     会被每个 op 的自愈清掉 ⇒ **UI 上必须提前说清**（编辑器里有警告）⭐⭐⭐
    func setLoginHeader(_ value: String, for source: BookSource)
}

/// ⭐⭐⭐ **默认实现**（把 `SourceService` 的登录能力收口到一处）⭐⭐⭐
struct LoginService: LoginServicing {

    func rows(for source: BookSource) async throws -> [SourceService.LoginRowDTO] {
        try await SourceService.shared.loginRows(source: source)
    }

    func viewNames(for source: BookSource, expressions: [String]) async throws -> [String] {
        try await SourceService.shared.loginViewNames(source: source, expressions: expressions)
    }

    func submit(formValues: [String: String], for source: BookSource) async throws {
        _ = try await SourceService.shared.loginSubmit(source: source, formValues: formValues)
    }

    func runLoginScript(for source: BookSource) async throws {
        _ = try await SourceService.shared.loginRun(source: source)
    }

    func run(action: String, formValues: [String: String], for source: BookSource)
        async throws -> (ok: Bool, message: String, messages: [String]) {
        try await SourceService.shared.login(source: source, action: action, formValues: formValues)
    }

    func logout(for source: BookSource) async throws {
        _ = try await SourceService.shared.loginLogout(source: source)
    }

    func probe(for source: BookSource) async throws -> (baseUrl: String, messages: [String], stationCheck: Bool) {
        try await SourceService.shared.probeLogin(source: source)
    }

    func ensureFastLine(for source: BookSource) async {
        _ = await SourceService.shared.ensureFastLine(source: source)
    }

    // MARK: - 登录头槽

    func loginHeaderSnapshot(for source: BookSource) -> LoginHeaderSnapshot {
        let raw = SourceVariables.loginHeader(for: source.bookSourceUrl)
        let kind = LoginHeaderShape.classify(raw)
        let age = SourceVariables.loginHeaderAge(for: source.bookSourceUrl).map { Int($0 / 86_400) }
        return LoginHeaderSnapshot(isEmpty: kind == .empty,
                                   kind: kind,
                                   summary: LoginHeaderShape.describe(raw),
                                   headerNames: LoginHeaderShape.headerMap(raw).keys.sorted(),
                                   ageDays: age)
    }

    func loginHeaderRaw(for source: BookSource) -> String {
        SourceVariables.loginHeader(for: source.bookSourceUrl)
    }

    func setLoginHeader(_ value: String, for source: BookSource) {
        SourceVariables.setLoginHeader(value, for: source.bookSourceUrl)
        // ⚠️ 日志只打**形态**（describe 不含凭据内容）⭐⭐⭐
        Task { @MainActor in
            EngineLogPanel.shared.appendLog("[登录] 登录头已手动更新（\(LoginHeaderShape.describe(value))）")
        }
    }

    func clearLoginHeader(for source: BookSource) {
        SourceVariables.setLoginHeader("", for: source.bookSourceUrl)
        // ⚠️⚠️ `EngineLogPanel.appendLog` 是 **@MainActor** ⇒ 这里（同步、非隔离）不能直接调
        //   ⇒ CI 实锤「call to main actor-isolated instance method in a synchronous nonisolated context」⭐⭐⭐
        //   ⇒ 包一层 Task（Fire-and-forget ⇒ 协议方法保持同步，调用点不用改）⭐⭐⭐
        Task { @MainActor in
            EngineLogPanel.shared.appendLog("[登录] 已删除登录头（用户手动）")
        }
    }
}
