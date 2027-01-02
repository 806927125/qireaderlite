import Foundation

// MARK: - ⭐⭐⭐ 引擎调用的错误类型
// ⚠️ `ServiceError` 在**独立文件** `Core/ServiceError.swift` ⇒ 任何层都能引用 ⭐⭐⭐
//   （原来它是 `SourceService` 的嵌套类型 ⇒ 带主 actor 隔离 ⇒ 后台层引用不了 ⇒ CI 挂）

/// Swift 侧调用 JS 引擎的唯一入口。
/// 引擎返回的是普通 JSON 对象，这里统一转成 Codable。
@MainActor
final class SourceService {
    static let shared = SourceService()
    private init() {}

    // MARK: 登录

    /// 跑书源的登录动作（loginUrl 里的 `login(true)` / `register()` / `checkStatus()` …）
    ///
    /// - Parameters:
    ///   - action: loginUi 里按钮的 action（如 `login(true)`）
    ///   - formValues: 表单值（字段名 → 值）。引擎把它挂在 `result` 上，
    ///     站方 login() 里读的就是 `result['邮箱']` / `result['密码']`。
    /// - Returns: 是否成功 + 失败原因 + **站方自己吐出来的原文**
    ///
    /// ⚠️ `messages` 才是**真话**：`ok == true` 只说明「JS 跑完了没抛异常」，
    ///    站方报的是「✅️登录成功」还是「💔登录失败」全在 messages 里。
    ///    以前这些只弹 toast 就没了 → 用户永远不知道登录成没成。
    /// ⭐⭐⭐⭐⭐ **登录表单的行**（2026-11-21 真机「登录界面没按钮」实证）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么必须有这个方法**：
    ///   站方的 `loginUi` 常常是 **`@js:` / `<js>` 薄壳**（正文在 jsLib 里）⭐⭐⭐
    ///   ⇒ 自己解析只能吃**静态 JSON** ⇒ 解析失败 ⇒ **面板空白、一个按钮都没有** ⭐⭐⭐
    ///   ⇒ 柴阅的 `resolveLoginRows` 会**求值**它 ⇒ 行拿得到 ⇒ **按钮就有了** ⭐⭐⭐
    func loginRows(source: BookSource) async throws -> [LoginRowDTO] {
        let dto: LoginRowsDTO = try await call("loginRows", json([:]), as: LoginRowsDTO.self, source: source)
        return dto.rows
    }

    /// ⭐⭐⭐ **登录表单的一行**（站方 `loginUi` 的契约）
    struct LoginRowDTO: Codable {
        var name: String = ""
        /// ⭐⭐⭐ **人话显示名**（由 `viewName` 表达式求值而来 ⇒ 技术名 `jmModeN` ⇒ 「📕 漫画」）⭐⭐⭐
        var displayName: String = ""
        /// text / password / button / toggle / select（柴阅 `LoginRow.Kind` 的 rawValue）
        var type: String = "text"
        var action: String = ""
        var chars: [String] = []
        var `default`: String = ""

        enum CodingKeys: String, CodingKey { case name, displayName, type, action, chars, `default` }

        /// ⭐⭐⭐ **缺字段不炸**（同 `LoginResultDTO` ⇒ 引擎少返字段不该整个失败）⭐⭐⭐
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
            displayName = (try? c.decodeIfPresent(String.self, forKey: .displayName)) ?? ""
            type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? "text"
            action = (try? c.decodeIfPresent(String.self, forKey: .action)) ?? ""
            chars = (try? c.decodeIfPresent([String].self, forKey: .chars)) ?? []
            `default` = (try? c.decodeIfPresent(String.self, forKey: .default)) ?? ""
        }
    }

    /// ⭐⭐⭐⭐⭐ **批量求值登录项的 `viewName` 表达式**（2026-11-21 真机实证）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么需要**：有些书源把「人话标题」放在 `viewName`（**表达式**），
    ///   而 `name` 是**技术名**（`jmModeN`）⇒ ⇒ 面板显示技术名 ⇒
    ///   ⇒ **用户看到的是「没有小说 / 漫画 / 视频 这些按钮」**（其实有，只是认不出）⭐⭐⭐
    /// ⇒ 静态 `loginUi` 的行由宿主自己解析 ⇒ 但 `viewName` **仍需引擎求值** ⇒ 走这个方法 ⭐⭐⭐
    func loginViewNames(source: BookSource, expressions: [String]) async throws -> [String] {
        let dto: LoginViewNamesDTO = try await call("loginViewNames",
                                                     json(["expressions": expressions]),
                                                     as: LoginViewNamesDTO.self, source: source)
        return dto.names
    }

    /// ⭐⭐⭐ **批量求值的结果**
    struct LoginViewNamesDTO: Codable {
        var names: [String] = []

        enum CodingKeys: String, CodingKey { case names }
        /// ⭐⭐⭐ **缺字段不炸**（引擎少返 `names` 不该整个失败）⭐⭐⭐
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            names = (try? c.decodeIfPresent([String].self, forKey: .names)) ?? []
        }
    }

    /// ⭐⭐⭐⭐⭐ **主「登录」按钮**（2026-11-22 移植柴阅的登录面板）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么必须单独有这个入口**（柴阅的登录面板有**三种**动作）⭐⭐⭐
    ///   ① 行按钮   ⇒ `runLoginAction`（跑 `loginJs + action`）⭐⭐⭐
    ///   ② **「登录」主按钮** ⇒ **`webBook.login(formData:)`** ⇒ **跑站方 `loginUrl` + `login()`** ⭐⭐⭐
    ///      ⇒ **这才是「点进去直接进网站」的流程**（站方 loginUrl 里通常就是打开登录页）⭐⭐⭐
    ///      ⇒ 轻阅之前**只实现了 ①** ⇒ ⇒ 有些书源的登录**点进去什么都不发生** ⭐⭐⭐
    ///   ③ **「退出登录」** ⇒ 跑行里 action 含 `logout` 的那个 ⭐⭐⭐
    func loginSubmit(source: BookSource, formValues: [String: String]) async throws -> Bool {
        let dto: LoginResultDTO = try await call("loginSubmit",
                                                 json(["formValues": formValues]),
                                                 as: LoginResultDTO.self, source: source)
        if !dto.error.isEmpty { throw ServiceError.engineFailed(dto.error) }
        return dto.ok
    }

    /// ⭐⭐⭐⭐⭐ **没有登录界面（loginUi 为空）的源：跑站方登录脚本**（2026-12-04 用户实证）⭐⭐⭐⭐⭐
    ///   ⇒ 站方 `loginUrl` 是 JS 时走这条（它多半会 `java.startBrowser(...)` 弹内置浏览器）
    ///   ⚠️ 纯 URL 的 loginUrl **不走这条**（当 JS 跑会语法错）⇒ 宿主直接开浏览器
    func loginRun(source: BookSource) async throws -> Bool {
        let dto: LoginResultDTO = try await call("loginRun", json([:]), as: LoginResultDTO.self, source: source)
        if !dto.error.isEmpty { throw ServiceError.engineFailed(dto.error) }
        return dto.ok
    }

    /// ⭐⭐⭐⭐⭐ **「退出登录」**（柴阅同款判据：行里 action 含 `logout` 的那个）⭐⭐⭐
    func loginLogout(source: BookSource) async throws -> Bool {
        let dto: LoginResultDTO = try await call("loginLogout", json([:]), as: LoginResultDTO.self, source: source)
        if !dto.error.isEmpty { throw ServiceError.engineFailed(dto.error) }
        return dto.ok
    }

    /// ⭐⭐⭐ **登录动作的结果**
    ///
    /// ⭐⭐⭐⭐⭐ **自定义 `init(from:)`**（2026-11-23 真机实证）⭐⭐⭐
    ///   ⇒ 之前用**合成的** `init(from:)` ⇒ **属性默认值不生效**（Swift 的合成解码器不读默认值）⭐⭐⭐
    ///   ⇒ 引擎只回 `{"ok":true,"msgs":[]}`（**没有 `error` 字段**）⇒ **整个解码失败** ⇒
    ///     面板报「解析 LoginResultDTO 失败 —— 缺字段 error」⭐⭐⭐
    ///   ⇒ 正解：`decodeIfPresent ?? 默认值` ⇒ **少任何一个字段都不炸** ⭐⭐⭐
    struct LoginResultDTO: Codable {
        var ok: Bool = false
        var error: String = ""
        var msgs: [String] = []

        enum CodingKeys: String, CodingKey { case ok, error, msgs }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            ok = (try? c.decodeIfPresent(Bool.self, forKey: .ok)) ?? false
            error = (try? c.decodeIfPresent(String.self, forKey: .error)) ?? ""
            msgs = (try? c.decodeIfPresent([String].self, forKey: .msgs)) ?? []
        }
    }

    /// ⭐⭐⭐ **登录表单行的集合**
    struct LoginRowsDTO: Codable {
        var rows: [LoginRowDTO] = []

        enum CodingKeys: String, CodingKey { case rows }
        /// ⭐⭐⭐ **缺字段不炸**（引擎少返 `rows` 不该整个失败）⭐⭐⭐
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            rows = (try? c.decodeIfPresent([LoginRowDTO].self, forKey: .rows)) ?? []
        }
    }

    func login(source: BookSource, action: String,
               formValues: [String: String]) async throws -> (ok: Bool, message: String, messages: [String]) {
        var p: [String: Any] = ["action": action, "formValues": formValues]
        // ⭐⭐⭐⭐⭐ **自愈：清掉宿主旧格式的登录头**（否则登录写进去的 token 会被番茄那次写冲掉）⭐⭐⭐
        //   ⇒ 详见 `SourceVariables.clearLegacyCookieLoginHeader` 的注释（真机「Token 格式错误」真凶）⭐⭐⭐
        if SourceVariables.clearLegacyCookieLoginHeader(for: source.bookSourceUrl) {
            EngineLogPanel.shared.appendLog(
                "⚠️ [登录] 已清掉宿主旧格式的登录头（\"Cookie: …\"）⇒ 它曾覆盖站方的 token ⭐⭐⭐")
        }
        // ⭐⭐⭐ 走缓存（同上）
        var srcDict = await SourceDictCache.dict(for: source)
        srcDict["__variables"] = await effectiveVars(for: source)
        // ⭐⭐⭐ 站方变量（Legado 语义：一整串）⇒ 与「书籍变量」分开 ⭐
        //   ⭐⭐⭐ 走 `stationVariableToSeed` ⇒ **顺带做污染迁移**（凭据形态却躺着一个 map ⇒ 清掉）⭐
        srcDict["__variable"] = SourceVariables.stationVariableToSeed(for: source.bookSourceUrl, jsLib: source.jsLib)
        srcDict["__loginInfo"] = SourceVariables.loginInfo(for: source.bookSourceUrl)
        // 栖阅机制：loginHeader（自动注入到每次请求头）→ JS 侧 source.getLoginHeader()
        srcDict["__loginHeader"] = SourceVariables.loginHeader(for: source.bookSourceUrl)
        p["source"] = srcDict
        p["cookieSnapshot"] = CookieJar.snapshot()
        // ⚠️⚠️⚠️ **登录【必须走老引擎】**（2026-10-29 真机回归实证 ⇒ 改回来了）
        //   ⇒ 原因：引擎的 `runLoginAction` 构造求值上下文时**没传 `source:`**
        //     ⇒ `ctx.source == nil` ⇒ **全局 `source` 对象没有宿主方法**
        //     ⇒ 站方 loginUrl 里的 `source.setVariable(token)` / `source.put('type',…)`
        //        **全部失效** ⇒ token / 排序选项写不进去 ⭐⭐⭐
        //     ⇒ 症状：发现页「筛选栏 0 个」+ explore 的 `order_type` 取旧值 ⇒ **HTTP 500** ⭐⭐⭐
        //   ⇒ 老引擎的 login op **会把 `g.source` 挂上**（engine.js:1249）⇒ 站方写变量才有效 ⭐
        //   ⇒ ⚠️ **代价**：登录用的站方变量语义仍是老引擎那套（整份书源变量）
        //     ⇒ 但登录本来就是「写」的 ⇒ 语义一致 ⇒ **不影响** ⭐⭐⭐
        // ⭐⭐⭐ **登录调用必须离开主线程**（引擎内部全同步 ⇒ 占主线程会卡 UI）
        // ⭐⭐⭐⭐⭐ **登录 op 也必须排队**（2026-12-03）⇒ 不然它会和「取行/检测」并发写穿 ⭐⭐⭐
        // ⭐⭐⭐ 走 invokeAsync（2026-12-13）⇒ 信号量阻塞落在 GCD 线程 ⇒ 不占 Swift 协作池 ⭐⭐⭐
        let raw = try await LoginOpQueue.shared.run {
            try await LegadoEngineBackend.shared.invokeAsync("login", p, source: source)
        }
        // 登录动作会改书籍变量 / 登录信息 → 落盘
        if let obj = raw as? [String: Any] {
            if let v = obj["__sourceVars"] as? String {
                SourceVariables.setVars(v, for: source.bookSourceUrl)
                // ⭐⭐⭐⭐⭐ **诊断**（2026-10-29 真机回归：发现页全空 ⇒ explore 的 URL 里 aid=0 ⇒ 500）
                //   ⇒ 站方登录写的是 `source.put('aid', 账号id)` ⇒ **落进书源变量**
                //   ⇒ 这一行让用户一眼看出「账号 id 有没有写进去」⇒ 不用猜 ⭐⭐⭐
                let vm = SourceVariables.varsMap(for: source.bookSourceUrl)
                EngineLogPanel.shared.appendLog(
                    "[登录] 站方写入的书源变量：aid=\(vm["aid"] ?? "(空)") "
                    + "account_id=\(vm["account_id"] ?? "(空)") "
                    + "token=\(vm["token"].map { $0.isEmpty ? "(空)" : "有(\($0.count)字)" } ?? "(无)")")
                if (vm["aid"] ?? "").isEmpty {
                    EngineLogPanel.shared.appendLog(
                        "[登录] ⚠️⭐⭐⭐ **账号 id（aid）没写进去** ⇒ 发现页的请求会带 `aid=0` ⇒ 服务端 500 ⇒ 发现页全空")
                    EngineLogPanel.shared.appendLog(
                        "[登录] ⇒ 请**重新登录一次**（登录面板 → 账号密码 → 登录）；"
                        + "若仍失败 ⇒ 看站方 toast 原文（「服务端没返回账号 id」= 服务端没认这次登录）")
                }
            }
            // ⭐⭐⭐ 站方变量（Legado 语义）⇒ 落盘（与书籍变量**分开**存）⭐
            //   ⭐⭐⭐ **只有站方真改过这一格**才当成「站方写的」⇒ 不然证据会**自证** ⭐⭐⭐
            if let v = obj["__sourceVariable"] as? String {
                SourceVariables.setVariable(v, for: source.bookSourceUrl,
                                           origin: Self.stationWroteIt(obj) ? .station : .app)
                // ⭐⭐⭐⭐⭐ **凭据双写**（2026-10-29 真机 401「目录 0 章」根因）
                //   ⇒ 新版站方源把 token 放**书源变量**的 `token` 项（`put`/`get`）
                //   ⇒ 只写站方变量 ⇒ `source.get('token')` = 空 ⇒ `Bearer ` 空 ⇒ 401 ⭐⭐⭐
            }
            if let l = obj["__loginInfo"] as? String {
                SourceVariables.setLoginInfoJSON(l, for: source.bookSourceUrl)
                // ⭐⭐⭐⭐⭐ 凭据补写（2026-12-03）：登录信息里的令牌也要进**书源变量**
                //   ⇒ 否则站方按 source.get(X) 读源变量 ⇒ 重启后读不到 ⇒ 掉登录 ⭐⭐⭐
                // ⭐⭐⭐⭐⭐ **凭据落源变量**（2026-12-03 通则）：登录信息里的令牌也要进源变量
                //   ⇒ 否则站方按 `source.get('X')` 读源变量 ⇒ 重启后读不到 ⇒ 掉登录 ⭐⭐⭐
            }
            // 栖阅机制：loginHeader（自动注入到每次请求头）
            if let h = obj["__loginHeader"] as? String {
                SourceVariables.setLoginHeader(h, for: source.bookSourceUrl)
            }
        }
        // ⭐⭐⭐⭐⭐ **登录头的指纹**（2026-11-24 真机「Token 格式错误」排查）⭐⭐⭐
        //   ⇒ 站方判定表（沙盒直连实测）：token 非 base64 ⇒ 必然回「Token 格式错误」⭐⭐⭐
        //   ⇒ 这里打「长度 / 是否 base64 / 是否带引号」⇒ **不泄露内容**，但一眼能分开
        //     「落盘层就坏了」还是「JS 侧读出来才坏」⭐⭐⭐
        let lh = SourceVariables.loginHeader(for: source.bookSourceUrl)
        EngineLogPanel.shared.appendLog("[登录] 登录头(token)：\(TokenFingerprint.describe(lh))")
        EngineLogPanel.shared.appendLog("[登录] ⇒ \(TokenFingerprint.verdict(lh))")
        let dict = raw as? [String: Any] ?? [:]
        let ok = dict["ok"] as? Bool ?? false
        let err = dict["error"] as? String ?? ""
        // ⭐⭐⭐ **站方原文**（toast / log）—— 判断「登录成没成」的唯一依据 ⭐⭐⭐
        //   ⚠️⚠️ **2026-12-12 修**：引擎返回的键是 **`msgs`**，这里以前读的是 `messages`
        //   ⇒ 就算 op 收回了 toast，宿主也**一个字都拿不到** ⇒ 行按钮「点了没反应」⭐⭐⭐⭐⭐
        let msgs = (dict["msgs"] as? [String]) ?? (dict["messages"] as? [String]) ?? []
        return (ok, err, msgs)
    }

    /// 登录状态检测（引擎侧）
    ///
    /// 跑站方自己的 `checkStatus()`，并把服务器地址解析出来。
    /// 返回的 `messages` 是站方的原文（会员卡片 / 失败原因）。
    func probeLogin(source: BookSource) async throws
        -> (baseUrl: String, messages: [String], stationCheck: Bool) {
        // ⭐⭐⭐ 走缓存（同上：别每个 op 都编码+解析 158KB）
        var srcDict = await SourceDictCache.dict(for: source)
        srcDict["__variables"] = await effectiveVars(for: source)
        // ⭐⭐⭐ 站方变量（Legado 语义：一整串）⇒ 与「书籍变量」分开 ⭐
        //   ⭐⭐⭐ 走 `stationVariableToSeed` ⇒ **顺带做污染迁移**（凭据形态却躺着一个 map ⇒ 清掉）⭐
        srcDict["__variable"] = SourceVariables.stationVariableToSeed(for: source.bookSourceUrl, jsLib: source.jsLib)
        srcDict["__loginInfo"] = SourceVariables.loginInfo(for: source.bookSourceUrl)
        // 栖阅机制：loginHeader（自动注入到每次请求头）→ JS 侧 source.getLoginHeader()
        srcDict["__loginHeader"] = SourceVariables.loginHeader(for: source.bookSourceUrl)
        var p: [String: Any] = ["source": srcDict]
        p["cookieSnapshot"] = CookieJar.snapshot()
        // ⭐⭐⭐⭐⭐ **登录态检测也走新引擎**（同上 ⇒ 两套语义的问题）
        let raw = try await Self.invokeEngine("loginProbe", p, source: source)
        let dict = raw as? [String: Any] ?? [:]
        // ⚠️⚠️⚠️ **2026-12-05 实锤：这里读错了键名 ⇒ 三项恒空 ⇒ 面板永远「不确定」** ⭐⭐⭐⭐⭐
        //   引擎侧（LegadoEngineBackend 的 loginProbe）真的返回的是：
        //     ok    = 站方自检跑没跑成
        //     msgs  = 站方原文（java.toast 的内容）
        //     error = 失败原因
        //   ⇒ 以前这里读的是 baseUrl / messages / stationCheck ⇒ **一个都读不到** ⭐⭐⭐⭐⭐
        //   ⇒ 现在：按引擎的真契约读（并兼容旧键名）⭐⭐⭐
        var msgs = (dict["msgs"] as? [String]) ?? (dict["messages"] as? [String]) ?? []
        var ok = (dict["ok"] as? Bool) ?? (dict["stationCheck"] as? Bool) ?? false
        if let e = dict["error"] as? String, !e.isEmpty {
            // ⚠️ **不再直接抛** ⇒ 站方原文（msgs）要一起带回去给面板（抛了就丢了）
            msgs.append("检测失败：\(e)")
            ok = false
        }
        // ⭐⭐⭐⭐⭐ **服务器地址**：引擎不一定给 ⇒ 退回站方变量 / 书源变量里的 server ⭐⭐⭐⭐⭐
        //   ⇒ 没有它 ⇒ 「独立验证」永远跳过 ⇒ 面板永远「不确定（拿不到服务器地址）」⭐⭐⭐⭐⭐
        let base = (dict["baseUrl"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? Self.stationBaseURL(for: source)
        return (baseUrl: base, messages: msgs, stationCheck: ok)
    }

    /// ⭐⭐⭐⭐⭐ **这个源的服务器地址**（站方变量 / 书源变量 / header 三处找）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么要找**：登录态检测要直连服务器做独立验证 ⇒ 拿不到地址就做不了
    ///   ⇒ 2026-12-05 之前这里恒为空 ⇒ 面板永远「不确定」⭐⭐⭐⭐⭐
    static func stationBaseURL(for source: BookSource) -> String {
        // ① 站方变量（map 形态）里的 server / host
        let stationRaw = SourceVariables.variable(for: source.bookSourceUrl)
        if let d = stationRaw.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for k in ["server", "host", "api", "baseUrl"] {
                if let s = o[k] as? String, !s.isEmpty { return s }
            }
        }
        // ② 书源变量里的 server（轻阅自己的线路表）
        let vars = SourceVariables.varsMap(for: source.bookSourceUrl)
        for k in ["server", "host", "api"] {
            if let s = vars[k], !s.isEmpty { return s }
        }
        // ③ 站方 header 里的 Referer（取它的 origin）
        if let h = source.header, let parsed = HeaderCodec.decode(h),
           let rf = parsed["Referer"] ?? parsed["referer"],
           let u = URL(string: rf), let host = u.host, !host.isEmpty {
            return (u.scheme ?? "https") + "://" + host
        }
        return ""
    }

    // MARK: 桥接

    private func json(_ payload: [String: Any]) -> [String: Any] { payload }

    /// ⭐⭐⭐⭐⭐ **必须串行的登录相关 op**（2026-12-03）⭐⭐⭐⭐⭐
    ///   ⇒ 登录页会同时跑「取行 / 取名字 / 用户点的按钮」⇒ 先开始的 op 后结束
    ///     ⇒ 旧快照写穿盖掉新值 ⇒ **概率性掉登录**（2026-01 真机）⭐⭐⭐
    ///   ⇒ 串行化之后，**保守合并那套补丁就能删**（用户：「我要的就是只剩门面」）⭐⭐⭐
    private static let serializedOps: Set<String> = [
        "loginRows", "loginViewNames", "loginSubmit", "loginLogout", "loginProbe"
    ]

    private func call<T: Decodable>(_ op: String, _ payload: [String: Any],
                                    as type: T.Type, source: BookSource) async throws -> T {
        // ⭐⭐⭐ 登录相关 op ⇒ 排队（保证前一个彻底结束）⭐⭐⭐
        if Self.serializedOps.contains(op) {
            return try await LoginOpQueue.shared.run { [self] in
                try await self.callRaw(op, payload, as: type, source: source)
            }
        }
        return try await callRaw(op, payload, as: type, source: source)
    }

    private func callRaw<T: Decodable>(_ op: String, _ payload: [String: Any],
                                       as type: T.Type, source: BookSource) async throws -> T {
        // ⭐⭐⭐⭐⭐ build 1087：**合并源（虚拟聚合源）路由** —— 合并源不是真规则源：
        //   把 op 直接转给「平台」选中的那个子源（选中名字记在 filterChoice(合并源URL, "平台")）
        if AggregateSource.isAggregate(source.bookSourceUrl) {
            let child = try aggregateChild(of: source)
            return try await callRaw(op, payload, as: type, source: child)
        }
        var p = payload
        // 必须是**嵌套对象**。塞 JSON 字符串的话，引擎里 src.ruleSearch 全是 undefined，
        // 表现是「所有字段都空」这种很难查的问题。
        // ⭐⭐⭐ **源字典走缓存**（2026-10-24 真机「app 死机」的真凶）
        //   大灰狼的源 158KB ⇒ 以前**每个 op** 都编码 + Foundation 解析一遍
        //   ⇒ 每次 op 几 MB 的分配 ⇒ **主线程在 malloc 锁上被拖死**
        //   ⇒ 现在：**同一个源只算一次** ⇒ 之后每个 op 直接拿缓存
        var srcDict = await SourceDictCache.dict(for: source)
        // 书籍变量 / 登录信息：Legado 的 source.getVariable() 是**同步** API，
        // 我们的原生桥是异步的（只能 postMessage）→ 只能原生侧读出来塞进去，
        // 引擎侧同步读。改完由引擎回传（见下面 __sourceVars）。
        srcDict["__variables"] = await effectiveVars(for: source)
        // ⭐⭐⭐ 站方变量（Legado 语义：一整串）⇒ 与「书籍变量」分开 ⭐
        //   ⭐⭐⭐ 走 `stationVariableToSeed` ⇒ **顺带做污染迁移**（凭据形态却躺着一个 map ⇒ 清掉）⭐
        srcDict["__variable"] = SourceVariables.stationVariableToSeed(for: source.bookSourceUrl, jsLib: source.jsLib)
        srcDict["__loginInfo"] = SourceVariables.loginInfo(for: source.bookSourceUrl)
        // 栖阅机制：loginHeader（自动注入到每次请求头）→ JS 侧 source.getLoginHeader()
        srcDict["__loginHeader"] = SourceVariables.loginHeader(for: source.bookSourceUrl)
        p["source"] = srcDict
        // cookie 快照：同理，Legado 的 cookie.getCookie(url) 也是同步的。
        p["cookieSnapshot"] = CookieJar.snapshot()
        // ⭐⭐⭐⭐⭐ **自愈：清掉宿主旧格式的登录头**（2026-11-24 真机「Token 格式错误」真凶）⭐⭐⭐
        //   ⇒ 宿主 UI 的「番茄 sessionid」兜底曾把 `"Cookie: sessionid=..."` 写进**站方 token 的同一个槽**⭐⭐⭐
        //   ⇒ ⇒ 站方把它当 token 发出去 ⇒ ⇒ 站方回「Token 格式错误」⭐⭐⭐
        //   ⇒ 这里**每个 op 都自愈一次** ⇒ 用户的设备**不用重装源、不用重登**就能恢复 ⭐⭐⭐
        if SourceVariables.clearLegacyCookieLoginHeader(for: source.bookSourceUrl) {
            EngineLogPanel.shared.appendLog(
                "⚠️ [\(op)] 已清掉宿主旧格式的登录头（\"Cookie: …\"）⇒ 它曾覆盖站方的 token ⇒ 站方会回「Token 格式错误」⭐⭐⭐")
        }
        // ⭐⭐⭐⭐⭐ **发请求前的 token 自检**（2026-11-24 真机「Token 格式错误」排查）⭐⭐⭐
        //   ⇒ 站方对 token 的判定：非 base64 ⇒ **必然**回「Token 格式错误」⭐⭐⭐
        //   ⇒ **只在异常时打**（否则日志会被淹）⇒ 但真机一次就能定位 ⭐⭐⭐
        let lhNow = SourceVariables.loginHeader(for: source.bookSourceUrl)
        if !lhNow.isEmpty {
            // ⭐⭐⭐⭐⭐ **形态化**（2026-12-11 真机「登录还是有 bug」根因）⭐⭐⭐⭐⭐
            //   登录头槽有**三种形态**（JSON 头表 / 头部行 / 裸凭据）⇒ **只有裸凭据**才谈 base64 ⭐⭐⭐
            //   ⇒ 以前对头表也打「不是合法 base64 ⇒ 站方会回 Token 格式错误」⇒ **误导**
            //     （站方回的是 **403** ⇒ 那句提示把人带偏 ⇒ 一直以为是 token 过期）⭐⭐⭐
            if LoginHeaderShape.classify(lhNow) == .token {
                if !TokenFingerprint.isBase64(lhNow) {
                    EngineLogPanel.shared.appendLog(
                        "⚠️ [\(op)] 登录头不是合法 base64（\(TokenFingerprint.describe(lhNow))）"
                        + "⇒ 站方会回「Token 格式错误」⭐⭐⭐")
                }
            } else {
                EngineLogPanel.shared.appendLog(
                    "ℹ️ [\(op)] 登录头形态：\(LoginHeaderShape.describe(lhNow))"
                    + "⇒ 头值会注入每个请求 ⇒ 若站方回 403 ⇒ 先查「头里的值是不是旧的」⭐⭐⭐")
            }
        }
        // ⭐⭐⭐ **新引擎（自研 Swift 引擎）优先** —— 老引擎已被完全替换
        let raw = try await Self.invokeEngine(op, p, source: source)
        // 站方 JS 改过的书籍变量 / 登录信息 → 落盘（下次调用直接生效）
        if let obj = raw as? [String: Any] {
            if let v = obj["__sourceVars"] as? String {
                SourceVariables.setVars(v, for: source.bookSourceUrl)
            }
            // ⭐⭐⭐ 站方变量（Legado 语义）⇒ 落盘（与书籍变量**分开**存）⭐
            //   ⭐⭐⭐ **只有站方真改过这一格**才当成「站方写的」⇒ 不然证据会**自证** ⭐⭐⭐
            if let v = obj["__sourceVariable"] as? String {
                SourceVariables.setVariable(v, for: source.bookSourceUrl,
                                           origin: Self.stationWroteIt(obj) ? .station : .app)
                // ⭐⭐⭐⭐⭐ **凭据双写**（2026-10-29 真机 401「目录 0 章」根因）
                //   ⇒ 新版站方源把 token 放**书源变量**的 `token` 项（`put`/`get`）
                //   ⇒ 只写站方变量 ⇒ `source.get('token')` = 空 ⇒ `Bearer ` 空 ⇒ 401 ⭐⭐⭐
            }
            if let l = obj["__loginInfo"] as? String {
                SourceVariables.setLoginInfoJSON(l, for: source.bookSourceUrl)
                // ⭐⭐⭐⭐⭐ 凭据补写（2026-12-03）：登录信息里的令牌也要进**书源变量**
                //   ⇒ 否则站方按 source.get(X) 读源变量 ⇒ 重启后读不到 ⇒ 掉登录 ⭐⭐⭐
            }
        }
        // ⭐⭐⭐ **后台解码**（大灰狼的分类响应 100KB+ ⇒ 主线程解会卡）
        return try await Self.decodeAsync(T.self, from: raw)
    }

    /// ⭐⭐⭐ **站方这一格到底改没改？**（引擎回传 `__sourceVariableChanged`）
    ///
    /// ⚠️⚠️ **为什么必须有它**（2026-10-27 真机复盘）：
    ///   站方变量的**形态证据**必须是「**站方自己改过**」——
    ///   ⇒ 回传时值**一模一样** ⇒ 那是**宿主灌进去的污染被原样弹回来** ⇒ 不是证据 ⭐⭐⭐
    ///   ⇒ 拿它当证据 = **自证** ⇒ 「凭据形态」永远判不出来 ⇒ 污染永远清不掉 ⭐⭐⭐
    /// ⭐⭐⭐⭐⭐ **这个源的 jsLib 里【真的有】整源密码门禁吗？**（2026-11-19 真机双源对照）
    ///
    /// ⚠️⚠️ **必须有依据**：🍅大灰狼 5.9.30（原始上游源）**根本没有** nhAuth 机制
    ///   ⇒ 无条件提示「多半是门禁没解锁」是**误报** ⇒ 用户被带偏 ⭐⭐⭐
    /// ⇒ 正解：**扫源自己的 jsLib** ⇒ 有 `nhAuth(` / `NH_PWD_HASH` 才算有门禁 ⭐⭐⭐
    static func stationHasAuthGate(_ src: BookSource) -> Bool {
        guard let lib = src.jsLib, !lib.isEmpty else { return false }
        return lib.contains("function nhAuth(") || lib.contains("NH_PWD_HASH")
    }

    /// 某个变量槽里有没有 `nhAuthed`（站方的解锁态）
    static func hasAuthedIn(_ raw: String) -> Bool {
        guard let d = raw.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return false }
        return !(o["nhAuthed"] as? String ?? "").isEmpty
    }

    static func stationWroteIt(_ obj: [String: Any]) -> Bool {
        (obj["__sourceVariableChanged"] as? Bool) == true
    }

    // MARK: - ⭐⭐⭐ 引擎分流

    /// ⭐⭐⭐ **跑一个 op**：**新引擎优先**，失败才回退老引擎。
    ///
    /// ⚠️ **为什么新引擎优先**（2026-10-23）：
    ///   老 JS 引擎（11 个 JS 文件 · 9845 行 · WKWebView 异步桥）已被自研 Swift 引擎替换
    ///   ⇒ 主链路（搜索 / 发现 / 详情 / 目录 / 正文）**一律走新引擎**。
    ///
    /// ⚠️ **为什么还留一条退路**：
    ///   新引擎在**个别源**上还有缺口（站方怪写法）⇒ 直接报错会让 App「像坏了」
    ///   ⇒ **回退 + 明确记一笔** ⇒ 用户能在自检面板看到「哪些源新引擎跑不通」⭐
    ///   ⇒ 老引擎已于 2026-10-25 退役 ⇒ **没有回退** ⇒ 失败就是失败（如实报出来）⭐⭐⭐
    ///
    /// ⚠️ **新引擎不支持的 op**（登录 / 诊断 / 站方变量）⇒ 直接落老引擎。
    /// ⭐ **只播报一次**（免得刷屏）
    private static var newEngineAnnounced = false
    /// ⭐⭐⭐ **新引擎连续超时次数**（≥2 ⇒ 永久切回老引擎）
    ///
    /// ⚠️⭐⭐⭐ **必须用锁保护**（2026-11-29）：这个计数在**后台超时定时器线程**上被改，
    ///   而宿主是 Swift 5.9（**没有隔离检查**）⇒ 不加锁 = **数据竞争**（丢计数 / 计数错乱）⭐⭐⭐
    ///   ⇒ 加锁后「读—改—写」是原子的 ⇒ 熔断判定才准 ⭐⭐⭐
    private static var newEngineTimeouts = 0
    private static let newEngineTimeoutLock = NSLock()

    private static func invokeEngine(_ op: String, _ payload: [String: Any],
                                     source: BookSource) async throws -> Any {
        // ⭐⭐⭐⭐⭐ **引擎选择**（2026-11-10 · 按「阅读2.0」的架构重做引擎）
        //   · `.webView`     = WebView 引擎（阅读2.0 同款：Swift 宿主 + WebView 内规则求值）
        //   · `.swiftEngine` = 自研 Swift 引擎（legado-engine）⇒ 保留作**回退**
        // ⭐⭐⭐ **只有一个引擎了**（老 JS 引擎 2026-10-25 退役）
        //   ⇒ 不再有「开关」⇒ 不再有「回退」⇒ **失败就是失败**，如实报出来 ⭐⭐⭐
        //
        do {
            guard let r = try await invokeNewEngine(op, payload, source: source) else {
                // 新引擎不认识这个 op ⇒ 明确报错（**不再悄悄落老引擎**）
                throw ServiceError.engineFailed("新引擎不支持「\(op)」这个操作")
            }
            // ⭐⭐⭐⭐⭐ **「成功」不等于「对」**（2026-10-24 真机）
            //   新引擎对某些源会返回**假成功**（分类只有兜底的「未分组」/ 书单 0 本 / bookUrl 空）
            //   ⇒ **结果不可信就当失败** ⇒ 如实告诉用户 ⇒ **不再回退老引擎**
            //   （老引擎已退役 ⇒ 没得回退 ⇒ 与其给假结果，不如说清楚）
            if Self.isTrustworthy(op, r) {
                EngineBackend.lastError = nil
                if !newEngineAnnounced {
                    newEngineAnnounced = true
                    EngineLogPanel.shared.appendLog(
                        "[引擎] 主链路使用**新 Swift 引擎**（legado-engine）· 搜索/发现/详情/目录/正文")
                }
                return r
            }
            let why = Self.untrustworthyReason(op, r, source: source)
            EngineLogPanel.shared.appendLog(
                "[引擎] 新引擎的「\(op)」结果不可信（\(why)）")
            let label = Self.opLabel(op)
            EngineBackend.lastError = "\(label)结果不可信：\(why)"
            throw ServiceError.engineFailed("\(label)结果不可信：\(why)")
        } catch {
            let detail = Self.errorText(error)
            let msg = "[引擎] 新引擎跑「\(op)」失败：\(detail)"
            EngineLogPanel.shared.appendLog(msg)
            // ⭐⭐⭐ **失败原因留下来** ⇒ UI 能直接告诉用户「为什么」（用中文 op 名 + 人话，不吐 engineFailed("…")）
            EngineBackend.lastError = "\(Self.opLabel(op))：\(detail)"
            throw error
        }
    }

    /// ⭐ build 1087：合并源 ⇒ 当前选中的子源（「平台」筛选选的名字；没选过 = 第一个子源）
    ///   ⚠️ 子源从活的 SourceStore 取（SourceStore.current）⇒ 子源更新/改名立刻生效
    ///   ⚠️ 错误文案写人话：找不到/子源被删 ⇒ 说清楚去哪儿处理
    private func aggregateChild(of source: BookSource) throws -> BookSource {
        let urls = source.mergeChildren ?? []
        guard !urls.isEmpty else {
            throw ServiceError.engineFailed("合并源「\(source.name)」还没有子源 —— 去书源页删掉重新合并")
        }
        let children = AggregateSource.children(urls: urls) { url in
            SourceStore.current?.source(id: url)?.name ?? ""
        }
        let chosen = SourceVariables.filterChoice(for: source.bookSourceUrl, title: AggregateSource.platformTitle)
        guard let url = AggregateSource.resolveURL(children: children, selected: chosen) else {
            throw ServiceError.engineFailed("合并源「\(source.name)」没有可用的子源")
        }
        guard let child = SourceStore.current?.source(id: url) else {
            throw ServiceError.engineFailed("合并源「\(source.name)」的子源不见了（可能被删除）—— 去书源页重新合并，或在发现页换一个「平台」")
        }
        return child
    }

    /// ⭐ build 1087：合并源的「平台」筛选（选项 = 子源显示名；当前值 = 已选子源）
    ///   合成筛选项 action/paramKey 都留空 ⇒ 选中时 applyFilter 只记 filterChoice 然后重跑 ⇒ 路由自动换子源
    private func aggregatePlatformFilter(for source: BookSource) -> FilterDTO {
        let urls = source.mergeChildren ?? []
        let children = AggregateSource.children(urls: urls) { url in
            SourceStore.current?.source(id: url)?.name ?? ""
        }
        let chosen = SourceVariables.filterChoice(for: source.bookSourceUrl, title: AggregateSource.platformTitle)
        let sel = AggregateSource.selectedChild(children: children, selected: chosen)
        var f = FilterDTO()
        f.title = AggregateSource.platformTitle
        f.type = "select"
        f.chars = children.map { $0.name }
        f.default = sel?.name ?? children.first?.name ?? ""
        return f
    }

    // MARK: - ⭐⭐⭐⭐⭐ WebView 引擎通路（阅读2.0 同款架构）

    /// ⭐⭐⭐⭐⭐ **走 WebView 引擎**（2026-11-10 · 按阅读2.0 的架构）
    ///
    /// ⭐ 架构同款点：**规则求值全在 WebView 的 JS 里做**，原生只负责
    ///   ① 网络 ② 存储 ③ 宿主 API（`java.*` / `source.*` / `cookie.*` / `cache.*`）
    ///   ⇒ 原生与 JS 之间**只过字符串** ⇒ 「执行 JavaScript 返回结果的类型不受支持」这类
    ///   **完成值桥接**问题从结构上消失 ⭐⭐⭐
    ///
    /// ⚠️ **两条通路的返回契约必须一致**（否则「站方变量形态证据」会失效）：
    ///   老引擎返回 `__sourceVars` / `__sourceVariable`，但**不返回** `__sourceVariableChanged`
    ///   ⇒ 这里**自己判**：回传值与「灌进去的种子」不同 ⇒ 站方真改过 ⇒ 置 true ⭐⭐⭐
    ///   （判据见 `SourceVariables.stationVariableToSeed` 的注释：证据不许自证）
    private static func invokeNewEngine(_ op: String, _ payload: [String: Any],
                                         source: BookSource) async throws -> Any? {
        // ⭐⭐⭐ **新引擎的 op 也必须有超时**（2026-10-24 真机「app 死机」）
        //   以前**完全没有** ⇒ 站方服务器不通 / 引擎里死循环 ⇒ **永远不返回**
        //   ⇒ UI 永远转圈 ⇒ 用户以为 App 死了
        //   ⇒ 引擎是**全同步**的（URLSession + 信号量等回调）⇒ 卡住就是卡住
        //
        // ⚠️ **按 op 分档**（同老引擎）：
        //   · 交互类（发现/搜索/分类）⇒ 60 秒
        //   · 取内容类（详情/目录/正文）⇒ 300 秒
        //     （站方详情页会**逐条试 8 条线路** ⇒ 8×29 秒 = 232 秒是**正常的**）
        let budget = Self.newEngineTimeoutSeconds(for: op)
        // ⭐⭐⭐⭐⭐ **卡死线程配额检查**（第二层防线 ⇒ 别让手机被烧死）
        //   JSC 死循环的线程收不回来 ⇒ 满载 CPU ⇒ 多个叠加 ⇒ 热保护杀 App ⭐⭐⭐
        //   ⇒ 满额 ⇒ **不再启动新的引擎调用**，如实报错（宁可报错也别被杀）⭐
        guard Self.hasStuckThreadBudget() else {
            throw ServiceError.engineFailed(
                "已有 \(Self.maxStuckThreads) 个站方 JS 死循环在烧 CPU（手机会发烫）"
                + " ⇒ 已暂停新的引擎调用 ⇒ 请重启 App 或换本书源")
        }
        // ⭐⭐⭐⭐⭐ **真超时**（2026-10-25 真机闪退实证 + 沙盒可证伪实验）
        //
        // ⚠️⚠️⚠️ **旧写法（`withThrowingTaskGroup`）的致命缺陷**：
        //   TaskGroup 在**退出作用域时必须等所有子任务结束** ⇒ 站方 JS 死循环那个子任务
        //   **永不结束** ⇒ 「超时」分支虽然先拿到，但 `group.cancelAll()` **救不了它**
        //   （子任务跑在 `DispatchQueue.global().async` 里 ⇒ 不可取消）
        //   ⇒ **超时永远不生效** ⇒ 调用方一直等 ⇒ App 主线程被拖住
        //   ⇒ 站方 JS 死循环在 **App 进程内** 100% CPU 空转 ⇒ 设备发烫
        //   ⇒ iOS 热保护 / 看门狗杀 App ⇒ **表现为「闪退」**（不是崩溃日志，是被系统杀）⭐⭐⭐
        //
        //   ⭐ **沙盒实证**（`swiftc` 复刻同款结构，可复现）：
        //     旧写法：1 秒超时 ⇒ **实际耗时 8 秒**（等到了卡死子任务）⇒ 超时形同虚设
        //     新写法：1 秒超时 ⇒ **实际 1.0 秒**返回 ⇒ 超时真生效 ⭐⭐⭐
        //
        // ⇒ 修法：**不用 TaskGroup** ⇒ 改用「一次性 resume 闸门 + 独立超时定时器」
        //   ⇒ 超时信号与引擎线程**解耦** ⇒ 卡死的引擎线程不会拖住返回 ⭐⭐⭐
        //
        // ⚠️ **超时后引擎线程还在烧 CPU**（JSC 没有中断 API）⇒
        //   ⇒ 必须**换掉卡死的会话**（JSC context 复用 ⇒ 死循环会传染）⭐
        //   ⇒ 并且**熔断**（否则反复烧 CPU ⇒ 设备发烫 ⇒ 又被杀）⭐⭐⭐
        return try await Self.withRealTimeout(seconds: budget) {
            try LegadoEngineBackend.shared.invoke(op, payload, source: source)
        } onTimeout: {
            // ⭐⭐⭐ **换掉卡死的会话**（JSC context 是复用的 ⇒ 里面死循环 ⇒ 后面每个 op 都卡在锁上）
            //   ⇒ 换掉它 ⇒ 这个源立刻能用 ⭐
            LegadoEngineBackend.shared.dropSession(for: source.bookSourceUrl)
            // ⭐⭐⭐ **记一笔卡死线程**（JSC 没有中断 API ⇒ 这个线程收不回来 ⇒ 一直在烧 CPU）⭐
            Self.noteStuckThread()
            // ⚠️ **不再有「永久切回老引擎」**（老引擎 2026-10-25 退役）⇒
            //   ⇒ 超时就是超时 ⇒ 如实报错 ⇒ 用户知道哪儿有问题 ⭐⭐⭐
            // ⇒ 但**必须有兜底**：同一个源反复死循环 ⇒ 会反复烧 CPU ⇒ 设备发烫 ⇒ 又被杀
            //   ⇒ **连续超时 ⇒ 熔断这个源**（明确告诉用户，不再无限重试）⭐⭐⭐
            // ⭐⭐⭐ **`onTimeout` 整个跑在【后台定时器线程】上** ⇒ 下面的 @MainActor 状态
            //   （`EngineLogPanel`）必须切主线程才能碰 ⭐⭐⭐
            //   ⇒ 用 `DispatchQueue.main.async`（**不是** `Task { @MainActor in }`：
            //     后者在 Swift 6.2+ 会继承当前 executor ⇒ 仍留在后台队列 ⇒ 同样不安全）⭐⭐⭐⭐⭐
            // ⚠️⭐⭐⭐ **不许用 `DispatchQueue.main.sync`**（2026-11-29）：那会让后台线程
            //   **阻塞等主线程** ⇒ 万一主线程此刻正同步等这次调用 ⇒ **死锁** ⭐⭐⭐
            //   ⇒ 计数改用**自己的锁**（原子读—改—写）⇒ 日志用 async 跳主线程 ⇒ 两边都不阻塞 ⭐⭐⭐
            Self.newEngineTimeoutLock.lock()
            Self.newEngineTimeouts += 1
            let timeoutCount = Self.newEngineTimeouts
            let isFatal = timeoutCount >= Self.newEngineFatalTimeoutCount
            if isFatal { Self.newEngineTimeouts = 0 }
            Self.newEngineTimeoutLock.unlock()

            DispatchQueue.main.async {
                EngineLogPanel.shared.appendLog(
                    "[引擎] 新引擎「\(op)」超时（\(Int(budget)) 秒）⇒ 已换掉卡死的会话"
                    + (isFatal ? " ⇒ ⚠️ **连续 \(timeoutCount) 次超时 ⇒ 这个源的站方 JS 死循环了 ⇒ 已熔断**"
                             : "（这个源现在能用）"))
            }
            if isFatal {
                throw ServiceError.engineFailed(
                    "新引擎「\(op)」连续 \(Self.newEngineFatalTimeoutCount) 次超时"
                    + " ⇒ 这个书源的站方 JS 死循环了（引擎已熔断，避免 App 被拖死）"
                    + " ⇒ 请换一条线路或换本书源")
            }
        }
    }

    /// ⭐⭐⭐⭐⭐ **全局「卡死线程」配额**（2026-10-25 真机闪退的第二层防线）
    ///
    /// ⚠️⚠️ **为什么需要它**：JSC **没有中断 API** ⇒ 站方 JS 死循环 ⇒ 那个线程
    ///   **永远烧 CPU**（在 App 进程内）⇒ 换掉会话也停不下它（线程已经进去了）⭐⭐⭐
    ///   ⇒ 一个源死循环 = 1 个满载线程 ⇒ 两个源 = 2 个 ⇒ 手机发烫 ⇒ **iOS 热保护杀 App** ⭐
    ///   ⇒ 老引擎在时：JS 跑在**独立 WebContent 进程** ⇒ 死循环不烧 App 进程 ⇒ App 不死
    ///   ⇒ 老引擎退役后：**这一层保护没了** ⇒ 必须在 App 侧自己补 ⭐⭐⭐
    ///
    /// ⇒ 办法：**记录当前有多少个「已知卡死」的引擎线程**
    ///   ⇒ 达到配额 ⇒ **不再启动新的引擎调用**，直接如实报错
    ///   ⇒ 宁可告诉用户「有源死循环了」，也不要让 App 被系统杀掉 ⭐⭐⭐
    private static let stuckThreadLock = NSLock()
    private static var stuckThreadCount = 0
    /// ⭐⭐⭐ **配额**（2 个满载线程就够让手机发烫了 ⇒ 保守取 2）
    static let maxStuckThreads = 2

    /// ⭐ **占用一个卡死线程配额**（超时 ⇒ 引擎线程还在烧 ⇒ 记一笔）
    ///
    /// ⭐⭐⭐ **本方法会从【后台定时器线程】被调**（`TimeoutGate.timeout()` ⇒ `DispatchSourceTimer`）⭐⭐⭐
    ///   ⇒ 而 `EngineLogPanel` 是 **@MainActor** 类 ⇒ 直接写它 = 跨线程改 UI 状态 ⇒ 数据竞争 ⭐⭐⭐
    ///   ⇒ **日志写入必须切主线程** ⇒ 用 `DispatchQueue.main.async`（**不是** `Task { @MainActor in }`
    ///     —— 后者在 Swift 6.2+ 会继承当前 executor ⇒ 仍留在后台队列 ⇒ 同样不安全）⭐⭐⭐⭐⭐
    static func noteStuckThread() {
        stuckThreadLock.lock()
        stuckThreadCount += 1
        let n = stuckThreadCount
        stuckThreadLock.unlock()
        let message = "[引擎] ⚠️ 站方 JS 死循环 ⇒ 引擎线程收不回来了（当前 \(n)/\(Self.maxStuckThreads)）"
            + " ⇒ 手机会发烫 ⇒ 满额后不再启动新引擎调用"
        DispatchQueue.main.async {
            EngineLogPanel.shared.appendLog(message)
        }
    }

    /// ⭐ **有没有空余配额**（没有 ⇒ 不许再启动引擎调用）
    static func hasStuckThreadBudget() -> Bool {
        stuckThreadLock.lock(); defer { stuckThreadLock.unlock() }
        return stuckThreadCount < Self.maxStuckThreads
    }

    /// ⭐⭐⭐⭐⭐ **连续多少次超时 ⇒ 熔断**（避免反复烧 CPU ⇒ 设备发烫 ⇒ 被系统杀）
    ///
    /// ⭐ **为什么需要它**（build252 删掉「回退老引擎」后暴露的缺口）：
    ///   老引擎退役前 ⇒ 超时 ⇒ 回老引擎（独立进程 ⇒ 死循环不烧 App 进程）⇒ App 活着
    ///   老引擎退役后 ⇒ 超时 ⇒ 只能自己扛 ⇒ 而 JSC 死循环的线程**还在烧 CPU**
    ///   ⇒ 不熔断 ⇒ 用户每点一次就烧一轮 ⇒ 设备发烫 ⇒ iOS 杀 App ⇒ 又是「闪退」⭐⭐⭐
    /// ⇒ 所以：**熔断 = 老引擎「永久切回」能力的等价物**（不是回退，是不再重试）⭐
    static let newEngineFatalTimeoutCount = 2

    /// ⭐⭐⭐⭐⭐ **真超时**（不用 TaskGroup ⇒ 不会被卡死的子任务拖住）
    ///
    /// ⚠️⚠️ **为什么不能用 `withThrowingTaskGroup`**：
    ///   TaskGroup 退出时**必须等所有子任务结束** ⇒ 站方 JS 死循环那个子任务永不结束
    ///   ⇒ 「超时」拿到的瞬间，`group.cancelAll()` **救不了已经跑在
    ///   `DispatchQueue.global().async` 里的引擎线程**（不可取消）⇒ 仍然等到它结束
    ///   ⇒ **超时形同虚设** ⇒ App 被拖死 ⇒ 沙盒实证：1 秒超时实际耗时 8 秒 ⭐⭐⭐
    ///
    /// ⇒ 本实现：**一次性 resume 闸门**（谁先到谁赢）+ **独立定时器**发超时信号
    ///   ⇒ 超时信号与引擎线程完全解耦 ⇒ 卡死线程拖不住返回 ⭐⭐⭐
    ///
    /// - Parameters:
    ///   - work: 在**后台线程**跑的引擎调用（同步）
    ///   - onTimeout: 超时后的补救（可抛错 ⇒ 抛出去）
    static func withRealTimeout<T>(seconds: Double,
                                  work: @escaping () throws -> T,
                                  onTimeout: @escaping () throws -> Void) async throws -> T {
        let gate = TimeoutGate<T>(onTimeout: onTimeout)
        return try await withCheckedThrowingContinuation { (cont: CheckedContinuation<T, Error>) in
            gate.arm(cont, timeout: seconds)
            // ⭐ 引擎调用跑在**后台队列**（引擎内部全同步 ⇒ 不能占主线程）
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let r = try work()
                    gate.succeed(r)
                } catch {
                    gate.fail(error)
                }
            }
        }
    }

    /// ⭐⭐⭐⭐⭐ **新引擎的结果可不可信**（不可信就当失败 ⇒ 如实告诉用户）
    ///
    /// ⚠️ 判据必须**按 op**定（有的 op 空结果是对的，有的不对）：
    ///   · `exploreKinds` ⇒ 分类数 **< 3** 就是假成功（站方兜底只有 1~2 个「未分组」）
    ///   · `explore`     ⇒ 书单 0 本 = 不可信（大灰狼任何分类都有书）
    ///   · `bookInfo`    ⇒ 没有书名/书 URL = 不可信
    ///   · `toc`         ⇒ 0 章 = 不可信
    static func isTrustworthy(_ op: String, _ r: Any?) -> Bool {
        guard let dict = r as? [String: Any] else { return false }
        switch op {
        case "exploreKinds":
            let kinds = dict["kinds"] as? [[String: Any]] ?? []
            let filters = dict["filters"] as? [[String: Any]] ?? []
            // ⭐⭐⭐ build 1074：**分类少 ≠ 结果坏** —— 站方某些「模式×平台」组合本来就只给 1 个分类
            //   （🍅大灰狼 5.11.14：漫画/漫画屋、短剧/YY短剧 … ⇒ 只有「登录大灰狼书源」1 项
            //    + 4 个筛选项 + 站方原话「当前来源暂发现页未开发，敬请期待」）
            //   ⇒ 以前 kinds<3 整包判「不可信」抛错 ⇒ ExploreView catch 把 kinds 清空
            //     ⇒ **筛选项也一起没了**（applyFilter 在重载前已把 filters 清空）⇒
            //       用户看到的「切完类型，小筛选键总是出不来，分类按钮也点不开」⭐⭐⭐
            //   ⇒ 现在：kinds>=3 照旧可信；kinds<3 但**有筛选项 + 有站方原话**（真正的站方回话，不是挂了的空结果）
            //     ⇒ 也算可信；没有原话的少数分类（真挂了）⇒ 仍按不可信报出来（诊断照旧）
            if kinds.count >= 3 { return true }
            let titles = dict["__titles"] as? [String] ?? []
            let hasStationNotice = titles.contains { t in
                let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
                return !s.isEmpty && s != "--" && !s.hasPrefix("当前为")
            }
            return !filters.isEmpty && hasStationNotice
        case "explore":
            let books = dict["books"] as? [[String: Any]] ?? []
            return !books.isEmpty
        case "bookInfo":
            // ⭐⭐⭐⭐⭐ **兼容嵌套形状**（2026-10-25 真机 build253 实证）
            //   `runBookInfo` 返回的是 `["book": {name, bookUrl, …}]`（**嵌套一层**）
            //   而判据原来读**顶层** `dict["name"]` ⇒ **永远空** ⇒ 永远判「不可信」
            //   ⇒ **详情页 100% 失败**（发现/目录/正文都过 ⇒ 因为它们是顶层 key）⭐⭐⭐
            //   ⇒ 症状离根因极远：引擎明明出对了 ⇒ 却被自己的判据否掉 ⭐
            //   ⇒ 修法：**两种形状都认**（不改成扁平 ⇒ 免得动到别的调用方）⭐⭐⭐
            let book = (dict["book"] as? [String: Any]) ?? dict
            let name = book["name"] as? String ?? ""
            let url = book["bookUrl"] as? String ?? ""
            return !name.isEmpty && !url.isEmpty
        case "toc":
            let chapters = dict["chapters"] as? [[String: Any]] ?? []
            return !chapters.isEmpty
        case "content":
            // ⭐ 2026-12-25：空正文也算不可信 ⇒ 走 untrustworthyReason 把引擎诊断说出来（为啥空）
            let content = dict["content"] as? String ?? ""
            return !content.isEmpty
        default:
            return true
        }
    }

    /// 不可信的原因（写进日志，让用户一眼看懂）
    ///
    /// ⭐⭐⭐⭐⭐ **必须说清「哪个字段空」+「引擎实际返回了什么」**（2026-10-25 真机）
    ///   以前只说「书名/书 URL 是空的」⇒ 用户看到这句话**完全不知道该查哪** ⇒
    ///   ⇒ 白等一轮（真机就是这么卡住的）⭐⭐⭐
    ///   ⇒ 现在：**逐个字段点名** + **带上引擎的实际返回**（截断）⇒ 一次就能定位 ⭐⭐⭐
    static func untrustworthyReason(_ op: String, _ r: Any?, source: BookSource? = nil) -> String {
        guard let dict = r as? [String: Any] else { return "返回格式不对" }
        switch op {
        case "exploreKinds":
            let kinds = dict["kinds"] as? [[String: Any]] ?? []
            let n = kinds.count
            // ⭐⭐⭐⭐⭐ **把「实际拿到的分类标题」摆出来**（2026-11-10 真机「发现页只剩 1 个分类」）
            //
            // ⚠️ **为什么必须摆标题**：站方聚合源的 discover 页**自己**会造「兜底分类」，
            //   而兜底分类的标题**直接点名是哪个平台挂了**：
            //     「🦄 UAA（分类加载失败）」/「🐹 次元姬（未登录）」/「🐹 次元姬（分类加载失败）」
            //   ⇒ 摆出来 ⇒ 用户一眼看到「哪个平台的分类接口没通」⇒ 不用猜 ⭐⭐⭐
            //
            // ⚠️ 旧文案说「多半是站方兜底的『未分组』」⇒ **站方根本没有这个名字** ⇒ 误导 ⭐⭐⭐
            let titles = kinds.prefix(6).map { ($0["title"] as? String ?? "?") }.joined(separator: "、")
            let extra = titles.isEmpty ? "" : "（实际拿到：\(titles)）"
            // ⭐⭐⭐⭐⭐ **把站方自己的原话摆出来**（2026-12-04 真机实证）⭐⭐⭐⭐⭐
            //   站方没做某个平台的发现页时，会回一条**空 URL 的提示行**
            //   （如「当前来源暂发现页未开发，敬请期待」）⇒ 适配层原来丢掉 ⇒
            //   用户只看到「只解析出 1 个分类」⇒ **分不清站方没开发 / 站方挂了 / 我们坏了** ⭐⭐⭐
            //   ⇒ 现在由适配层收进 `__titles` ⇒ 这里拼进提示 ⇒ 用户自己就知道该换平台
            let stationTitles = (dict["__titles"] as? [String] ?? []).prefix(4).joined(separator: "、")
            let stationWords = stationTitles.isEmpty ? "" : "｜站方原话：\(stationTitles)"
            // ⭐⭐⭐⭐⭐ **点名【最可能的原因】—— 但必须【有依据】**（2026-11-19 真机双源对照实证）
            //
            // ⚠️⚠️⚠️ **第一版我写错了**：无条件地说「多半是整源密码门禁没解锁」⇒
            //   ⇒ 对 **🍅大灰狼 5.9.30**（**根本没有** nhAuth 门禁的原始上游源）也这么说 ⇒ **误报** ⭐⭐⭐
            //   ⇒ 对 **🍒NovelHub**（**真有**门禁）反而因为**查错了槽**而**没说** ⇒ 弄反了 ⭐⭐⭐
            //
            // ⭐⭐⭐ **正确判据（三条都要满足才提示）**：
            //   ① **这个源的 jsLib 里真的有 `nhAuth` 门禁机制**（扫源码 ⇒ 有依据，不是猜）⭐⭐⭐
            //   ② **解锁态不在正确的槽里**（站方 `source.put('nhAuthed')` 落的是**站方变量槽**
            //      ⇒ `sourcevariable.` ⇒ **不是** `sourcevars.`！⇒ 第一版查错槽就是这个）⭐⭐⭐
            //   ③ 槽里确实**没有** `nhAuthed`
            var hint = ""
            if let src = source, let srcUrl = src.bookSourceUrl as? String, !srcUrl.isEmpty {
                let hasGate = Self.stationHasAuthGate(src)
                if hasGate {
                    let stationRaw = UserDefaults.standard.string(forKey: "sourcevariable." + srcUrl) ?? ""
                    let bookRaw = UserDefaults.standard.string(forKey: "sourcevars." + srcUrl) ?? ""
                    let authed = Self.hasAuthedIn(stationRaw) || Self.hasAuthedIn(bookRaw)
                    if !authed {
                        hint = "｜⭐ 这个源【自带整源密码门禁】（站方 exploreUrl 第一行就是 nhAuth() 检查）"
                            + " ⇒ 未解锁就【主动交白卷】（不报错）"
                            + " ⇒ 去【书源登录】面板的「整源解锁密码」填密码 → 点「🔓 解锁整个源」"
                    }
                }
            }
            // ⭐⭐⭐⭐⭐ **筛选栏为 0 时把诊断摆出来**（2026-11-21 真机「光遇源没有筛选」实证）⭐⭐⭐
            if (dict["filters"] as? [[String: Any]] ?? []).isEmpty,
               let d = dict["__diag"] as? [String: String] {
                let v = d["判定"] ?? ""
                if !v.hasPrefix("正常") {
                    return "没有筛选栏（\(v)）｜原始类型分布：\(d["类型分布"] ?? "?")｜原始分类数：\(d["分类总数"] ?? "?")"
                }
            }
            return "只解析出 \(n) 个分类\(extra)"
                + "（站方正常是几十上百个 ⇒ 说明站方的分类没出来）\(stationWords)\(hint)"
        case "explore":
            // ⭐⭐⭐⭐⭐ **把「0 本」的原因摆出来**（2026-11-21 真机「书单 0 本」定责实证）⭐⭐⭐
            //   ⇒ 以前只有一句「书单 0 本」⇒ **分不清是书源问题还是引擎问题** ⭐⭐⭐
            //   ⇒ 现在：引擎在同一次请求里带回诊断（状态码/字节数/规则是否命中）⭐⭐⭐
            //   ⇒ 三种可能一眼可辨：⭐⭐⭐
            //     · 站方返回空内容 ⇒ **源站/站方问题**（源站挂了 / 要令牌 / 分类没数据）⭐⭐⭐
            //     · 站方有内容但规则未匹配 ⇒ **书源规则过时**（站方改版）⭐⭐⭐
            //     · 状态码非 2xx ⇒ **站方接口问题**（403/404/500）⭐⭐⭐
            let diag = dict["__diag"] as? [String: String] ?? [:]
            if !diag.isEmpty {
                let verdict = diag["判定"] ?? ""
                let code = diag["状态码"] ?? "?"
                let bytes = diag["响应字节"] ?? "?"
                let ruleJS = diag["规则是不是JS"] ?? "?"
                // ⭐⭐⭐⭐⭐ **归因判定搬进纯逻辑文件**（2026-11-30）⭐⭐⭐⭐⭐
                //   ⇒ 理由：原先写在这里 ⇒ 门禁只能做**文本匹配** ⇒ **变异「把分支禁掉」时门禁不红**（假绿）⭐⭐⭐
                //   ⇒ 现在判定在 `ExploreDiagnostics`（纯 Foundation ⇒ **Linux 可编 ⇒ 门禁真跑**）⭐⭐⭐⭐⭐
                //   ⇒ 401/403 会带**可操作的下一步**（去该源登录面板取 token）⭐⭐⭐⭐⭐
                // ⭐⭐⭐ **token 存了多久**（2026-12-11）⇒ 提示能直接说「多半过期了」⭐⭐⭐
                // ⚠️ 这里的 `source` 是 **可选**（`untrustworthyReason(…, source: BookSource? = nil)`）⭐⭐⭐
                let tokenAgeDays = SourceVariables.loginHeaderAge(for: source?.bookSourceUrl ?? "")
                    .map { Int($0 / 86_400) }
                let why = ExploreDiagnostics.reason(statusCode: Int(code),
                                                      verdict: verdict,
                                                      bytes: bytes,
                                                      stationMsg: diag["站方msg"] ?? "",
                                                      stationCode: diag["站方code"] ?? "?",
                                                      ruleJS: ruleJS,
                                                      tokenAgeDays: tokenAgeDays)
                return why
            }
            return "书单 0 本"
        case "bookInfo":
            // ⭐ 兼容嵌套形状（`["book": {...}]`）
            let book = (dict["book"] as? [String: Any]) ?? dict
            let name = (book["name"] as? String) ?? ""
            let url = (book["bookUrl"] as? String) ?? ""
            let author = (book["author"] as? String) ?? ""
            let kind = (book["kind"] as? String) ?? ""
            let intro = (book["intro"] as? String) ?? ""
            var missing: [String] = []
            if name.isEmpty { missing.append("书名") }
            if url.isEmpty { missing.append("书 URL") }
            // ⭐⭐⭐ **带上引擎实际返回了什么** ⇒ 一次定位，不用猜 ⭐⭐⭐
            let got = "引擎返回：书名=\(name.prefix(20))｜URL=\(url.prefix(60))"
                + "｜作者=\(author.prefix(12))｜类型=\(kind.prefix(12))｜简介=\(intro.prefix(20))"
            let base = missing.isEmpty ? "字段都非空但仍判不可信（\(got)）" : "\(missing.joined(separator: "、"))是空的（\(got)）"
            // ⭐ 2026-12-25 用户：「还有详情页」⇒ 把引擎诊断（判定 / HTTP / 字节 / 规则首段）拼上
            return SourceDiag.text(dict["__diag"] as? [String: String], fallback: base)
        case "toc":
            // ⭐ 2026-12-25 用户：「比如目录，只给个目录为空，这让 ai 猜吗」⇒ 把引擎诊断（判定/状态码/字节/规则）拼出来
            return SourceDiag.text(dict["__diag"] as? [String: String], fallback: "目录 0 章")
        case "content":
            return SourceDiag.text(dict["__diag"] as? [String: String], fallback: "正文是空的")
        case "search":
            return SourceDiag.text(dict["__diag"] as? [String: String], fallback: "搜索 0 本")
        default:
            return "结果不可信"
        }
    }

    /// 给用户看的 op 名（错误文案里不出现 explore / toc 这类内部名）
    static func opLabel(_ op: String) -> String {
        switch op {
        case "explore": return "发现页"
        case "exploreKinds": return "发现分类"
        case "search": return "搜索"
        case "bookInfo": return "详情页"
        case "toc": return "目录"
        case "content": return "正文"
        default: return op
        }
    }

    /// 错误的人话（LocalizedError.errorDescription；没有才 String(describing:)）
    ///   ⇒ 不把 engineFailed("…") 这种枚举形状吐给用户（2026-12-25 截图：失败原因里全是 engineFailed("…")）
    static func errorText(_ e: Error) -> String {
        (e as? LocalizedError)?.errorDescription ?? String(describing: e)
    }

    /// 新引擎每个 op 的超时（秒）
    private static func newEngineTimeoutSeconds(for op: String) -> Double {
        switch op {
        case "bookInfo", "toc", "content": return 300
        default: return 60
        }
    }

    /// ⭐⭐⭐ **解码也必须离开主线程**（2026-10-24 真机「进大灰狼发现页就死机」）
    ///   大灰狼的分类响应是 **365 个分类**（100KB+）⇒ Foundation 解码在主线程上 ⇒ **主线程卡** ⭐⭐⭐
    ///   ⇒ 现在：**后台解码** ⇒ 主线程只等结果
    private static func decodeAsync<T: Decodable>(_ type: T.Type, from raw: Any?) async throws -> T {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<T, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do { cont.resume(returning: try Self.decode(type, from: raw)) }
                catch { cont.resume(throwing: error) }
            }
        }
    }

    /// ⭐⭐⭐ **纯函数 ⇒ 标 `nonisolated`**（2026-10-25 build253 编译门禁抓到）
    ///   · 它只在后台线程被调（`decodeAsync`）⇒ 而类整体标了 `@MainActor`
    ///   ⇒ 不标 `nonisolated` ⇒ **主 actor 隔离的方法被后台线程调** ⇒ 编译告警/错误
    ///   ⇒ 标了之后：① 语义正确（纯解码，不碰任何 UIKit/主线程状态）② Swift 6 模式也能编 ⭐⭐⭐
    private nonisolated static func decode<T: Decodable>(_ type: T.Type, from raw: Any?) throws -> T {
        guard let obj = raw, !(obj is NSNull) else { throw ServiceError.badPayload }
        if let dict = obj as? [String: Any], let msg = dict["error"] as? String, !msg.isEmpty {
            throw ServiceError.engineFailed(msg)
        }
        // 书单走宽松解析：单本书坏掉不该让整页消失
        if type == BookListDTO.self, let lenient = BookListDTO.lenient(obj) {
            return lenient as! T
        }
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.fragmentsAllowed])
        do {
            return try AppDecoder.decode(type, from: data)
        } catch let e as DecodingError {
            // 把「哪一列出的问题」带出来，别只丢一句"解码失败"。
            // ⚠️ codingPath 挂在每个 case 的 **context** 上，不在 DecodingError 本体上。
            var keys: [CodingKey] = []
            let why: String
            switch e {
            case .keyNotFound(let key, let ctx):
                keys = ctx.codingPath; why = "缺字段 \(key.stringValue)"
            case .typeMismatch(let t, let ctx):
                keys = ctx.codingPath; why = "类型不匹配，要的是 \(t)"
            case .valueNotFound(let t, let ctx):
                keys = ctx.codingPath; why = "值缺失（\(t)），该字段是 null"
            case .dataCorrupted(let ctx):
                keys = ctx.codingPath; why = "数据损坏：\(ctx.debugDescription)"
            @unknown default:
                why = e.localizedDescription
            }
            let path = keys.map { k -> String in
                k.intValue.map { "[\($0)]" } ?? k.stringValue
            }.joined(separator: ".")
            let preview = String(data: data, encoding: .utf8)?.prefix(1200) ?? ""
            throw ServiceError.engineFailed(
                "解析 \(type) 失败 —— 出错字段：\(path.isEmpty ? "(根)" : path) / \(why)\n返回：\(preview)")
        } catch {
            // 引擎某一列的形状变了时，把原文带出来，别让上层只看到"解码失败"
            let preview = String(data: data, encoding: .utf8)?.prefix(300) ?? ""
            throw ServiceError.engineFailed("解析 \(type) 失败: \(error.localizedDescription) | 返回: \(preview)")
        }
    }

    // MARK: 返回模型

    struct BookDTO: Codable {
        var name: String = ""
        var author: String = ""
        var intro: String = ""
        var kind: String = ""
        /// ⭐⭐⭐ **分组**（站方的 `ruleBookInfo.group` / `category`）
        /// ⚠️ 2026-10-25 真机：详情页那格「分组」之前**硬编码「未分组」** ⇒ 现在取站方真值 ⭐⭐⭐
        var group: String = ""
        var lastChapter: String = ""
        var coverUrl: String = ""
        var bookUrl: String = ""
        var wordCount: String = ""
        /// 引擎 bookInfo 会返回 tocUrl。之前这个字段压根没在 DTO 里声明，
        /// 解码时直接丢掉、toBook 再硬传 `tocUrl: ""`，于是**每本书的 tocUrl 都是空的**
        /// → 目录永远退回书籍页 → 0 章且不报错。
        var tocUrl: String = ""
        /// ⭐⭐⭐ **列表项的【原始字段】**（2026-10-22 真机栽在这）
        ///   站方 jsLib 生成 `data:;base64,<载荷>` 时要用 **book_id / bid / item_id** 之类，
        ///   而宿主原先只把 name/author/… 九个字段送给站方 ⇒ **book_id 压根没传过去**
        ///   ⇒ 站方只生成了 `{"tab":"小说","url":""}` ⇒ 详情/目录请求全是 book_id=undefined
        ///      ⇒ 服务器回「illegal base64 data at input byte 9」⇒ 整本书崩 ⭐
        ///   ⇒ 这里把**原始 item 的所有键**留一份 ⇒ 往下传（见 Book.rawJSON）
        var raw: [String: String]? = nil
        /// ⭐⭐⭐⭐⭐ **【新增】站方标的「内容形态」**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
        ///   柴阅靠 `book.type` 判形态（iOS `2`=图片 / Legado `64`=图片）⇒ 漫画打不开全靠它 ⭐⭐⭐
        ///   ⚠️ **以前这个字段在 DTO 里根本没有 ⇒ 解码时直接丢掉** ⇒ 宿主永远拿不到 ⭐⭐⭐
        ///   ⇒ 现在收下，并塞进 `raw["type"]`（`raw` 本来就是「站方原始字段」的容器）⭐⭐⭐
        var type: Int = 0

        init() {}

        /// ⚠️ 逐列 `decodeIfPresent` + 默认值兜底，**不依赖编译器合成的行为** ——
        ///    少一个字段（列表书没有 tocUrl）、某列是 null、或者站方换了字段形状，
        ///    都只影响那一列，不会让整本书解不出来，进而让整页书单挂掉。
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            func g(_ k: K) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
            name = g(.name);           author   = g(.author)
            intro = g(.intro);         kind     = g(.kind)
            group = g(.group)
            lastChapter = g(.lastChapter); coverUrl = g(.coverUrl)
            bookUrl = g(.bookUrl);     wordCount = g(.wordCount)
            tocUrl = g(.tocUrl)
            raw = (try? c.decodeIfPresent([String: String].self, forKey: .raw)) as? [String: String]
            // ⚠️ 容错：站方可能给字符串（"2"）也可能给数字（2）⇒ 两种都收 ⭐⭐⭐
            if let n = (try? c.decodeIfPresent(Int.self, forKey: .type)) ?? nil {
                type = n
            } else if let s = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? nil {
                type = Int(s) ?? 0
            }
        }
        private enum K: String, CodingKey {
            case name, author, intro, kind, group, lastChapter, coverUrl, bookUrl, wordCount, tocUrl, raw, type
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: K.self)
            try c.encode(name, forKey: .name);         try c.encode(author, forKey: .author)
            try c.encode(intro, forKey: .intro);       try c.encode(kind, forKey: .kind)
            try c.encode(group, forKey: .group)
            try c.encode(lastChapter, forKey: .lastChapter); try c.encode(coverUrl, forKey: .coverUrl)
            try c.encode(bookUrl, forKey: .bookUrl);   try c.encode(wordCount, forKey: .wordCount)
            try c.encode(tocUrl, forKey: .tocUrl)
            try c.encodeIfPresent(raw, forKey: .raw)
            try c.encode(type, forKey: .type)
        }
    }
    struct BookListDTO: Codable {
        var books: [BookDTO] = []
        var total: Int = 0
        var nextUrl: String = ""
        /// 引擎失败时会把原因放在这里。以前这个字段直接被丢掉，
        /// 结果就是「搜不出东西」但界面什么都不显示。
        var error: String? = nil
        /// ⭐ 引擎诊断（2026-12-25）：0 本时为什么 0 本（判定 / 状态码 / 响应字节 / 规则首段…）
        var diag: [String: String]? = nil

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            books    = (try? c.decodeIfPresent([BookDTO].self, forKey: .books)) as? [BookDTO] ?? []
            total    = (try? c.decodeIfPresent(Int.self, forKey: .total)) as? Int ?? 0
            nextUrl  = (try? c.decodeIfPresent(String.self, forKey: .nextUrl)) as? String ?? ""
            error    = try? c.decodeIfPresent(String.self, forKey: .error)
            diag     = try? c.decodeIfPresent([String: String].self, forKey: .diag)
        }
        private enum K: String, CodingKey { case books, total, nextUrl, error, diag = "__diag" }

        /// 从 WKWebView 桥过来的字典里**尽力**取出书单。
        /// 之前是整份 JSON 丢给 JSONDecoder，一旦有**一本书**的字段形状对不上，
        /// 整个数组就解不出来 → 页面直接显示「解析 BookListDTO 失败」+ 一个空列表。
        /// 改成逐本单独解：坏的那本跳过，好的照常显示。
        static func lenient(_ obj: Any?) -> BookListDTO? {
            guard let dict = obj as? [String: Any] else { return nil }
            var out = BookListDTO()
            out.error = dict["error"] as? String
            out.diag = dict["__diag"] as? [String: String]
            out.total = (dict["total"] as? NSNumber)?.intValue ?? 0
            out.nextUrl = (dict["nextUrl"] as? String) ?? ""
            var list: [BookDTO] = []
            if let arr = dict["books"] as? [Any] {
                for item in arr {
                    guard let one = item as? [String: Any],
                          let data = try? JSONSerialization.data(withJSONObject: one),
                          var b = try? AppDecoder.decode(BookDTO.self, from: data)
                    else { continue }
                    // ⭐⭐⭐ **原始 item 的所有键都留一份**（站方 jsLib 生成 data: 载荷时要用
                    //   book_id 之类；宿主原先只送九���字段 ⇒ 站方拿不到 ⇒ 载荷缺 book_id ⇒ 全崩）
                    var rawMap: [String: String] = [:]
                    for (rk, rv) in one {
                        if rv is NSNull { continue }
                        rawMap[rk] = (rv as? String) ?? String(describing: rv)
                    }
                    b.raw = rawMap
                    list.append(b)
                }
            }
            out.books = list
            return out
        }
    }
    struct BookInfoDTO: Codable {
        var book: BookDTO?
        var error: String? = nil
        /// ⭐ 引擎诊断（2026-12-25）：详情解析失败时为什么（判定 / 状态码 / 响应字节 / 规则首段）
        var diag: [String: String]? = nil
        private enum CodingKeys: String, CodingKey { case book, error, diag = "__diag" }
    }
    struct ChapterDTO: Codable {
        var url: String = ""
        var title: String = ""
        var index: Int = 0
        var isVolume: Bool = false
        var tag: String = ""

        /// ⚠️⚠️ **容错解码**（2026-10-23 真机踩到）
        ///   Swift 的 `Codable` **不会用属性默认值兜底** ⇒ 引擎少给一个键
        ///   ⇒ `keyNotFound` ⇒ **整个 op 的结果全废**（目录页整页报错）
        ///   ⇒ 一律 `decodeIfPresent ?? 默认值`（跟 BookDTO 一样）
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            func g(_ k: K) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
            url = g(.url); title = g(.title)
            index = (try? c.decodeIfPresent(Int.self, forKey: .index)) ?? 0
            isVolume = (try? c.decodeIfPresent(Bool.self, forKey: .isVolume)) ?? false
            tag = g(.tag)
        }
        private enum K: String, CodingKey { case url, title, index, isVolume, tag }
    }
    struct TocDTO: Codable {
        var chapters: [ChapterDTO] = []
        var error: String? = nil
        /// 站方返回的**原始**条数（过滤「书自己」那条占位之前）
        /// ⚠️ 用来区分「服务器没这本书的章节」和「chapterList 规则没命中」——
        ///    以前一律报「规则没命中」⇒ **误导**（规则其实命中了）
        var rawCount: Int? = nil
        /// 是否过滤掉了「书自己」那条占位（= 站方服务器没抓到这本书的章节）
        var placeholderFiltered: Bool? = nil
        var bookName: String? = nil
        /// ⭐⭐⭐⭐⭐ **【新增】站方【目录脚本】写的书级形态**（2026-11-26 · 漫画 B 路）⭐⭐⭐⭐⭐
        ///   聚合站方在目录脚本里按设备写 `book.type`（iOS `2`=图片）⇒ **这是漫画的第二条判据**⭐⭐⭐
        ///   ⚠️ 之前引擎→宿主这一层把它丢了 ⇒ 宿主判不出漫画 ⭐⭐⭐
        var bookType: Int? = nil
    }

    /// 目录结果 + 诊断信息
    struct TocResult {
        var chapters: [Chapter] = []
        var rawCount: Int = 0
        var placeholderFiltered: Bool = false
        var bookName: String = ""
        /// ⭐⭐⭐ **站方目录脚本写的书级形态**（漫画 B 路；0/ nil = 没标）⭐⭐⭐
        var bookType: Int? = nil
    }
    struct ContentDTO: Codable {
        var title: String = ""
        var content: String = ""
        var nextUrl: String = ""
        var error: String? = nil

        /// ⚠️ **容错解码**（同 KindDTO：Swift 不用属性默认值兜底）
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            func g(_ k: K) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
            title = g(.title); content = g(.content); nextUrl = g(.nextUrl)
            error = try? c.decodeIfPresent(String.self, forKey: .error)
        }
        private enum K: String, CodingKey { case title, content, nextUrl, error }
    }
    struct KindDTO: Codable {
        var title: String = ""
        var url: String = ""
        var style: String = ""
        /// **所属分组**（站方用装饰行当组标题，如「☆ 排行榜 ☆」）
        /// ⇒ 照抄栖阅 `ExploreCategorySplit.groups()` ✅
        var group: String = ""

        /// ⚠️⚠️ **容错解码**（2026-10-23 真机踩到）
        ///   老式静态分类（`标题::URL`）的 kind **没有 group 字段**
        ///   ⇒ Swift 的 `Codable` **不会用属性默认值兜底** ⇒ `keyNotFound(group)`
        ///   ⇒ **整个发现页报错**（「解析 KindsDTO 失败 —— 缺字段 group」）
        ///   ⇒ 一律 `decodeIfPresent ?? 默认值`
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            func g(_ k: K) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
            title = g(.title); url = g(.url); style = g(.style); group = g(.group)
        }
        private enum K: String, CodingKey { case title, url, style, group }
    }
    struct KindsDTO: Codable {
        var kinds: [KindDTO] = []
        /// **发现页筛选栏**（站方 exploreUrl 的 `type:"select"` 契约）
        ///
        /// ⚠️ 2026-10-21 补：站方（🍅大灰狼）的 exploreUrl 返回
        ///    `qtsj.concat(infoData, groupDatas, style_list)`，
        ///    其中 `qtsj` 是**筛选栏**（平台 / 模式 / 频道 / 字数 / 状态 / 排序 / 线路），
        ///    **不是分类**。它们没有 url 字段 ⇒ 以前混在分类列表里，点不动 ⇒
        ///    用户看到的「平台」那几项「没有 api」。
        var filters: [FilterDTO] = []
        var error: String? = nil
        /// ⭐ build 1074：站方给的「只有标题的装饰/提示行」（后端 `__titles`）
        ///   例：「当前来源暂发现页未开发，敬请期待」⇒ 分类少/没有时把站方原话摆给用户
        var titles: [String]? = nil

        private enum CodingKeys: String, CodingKey {
            case kinds, filters, error
            case titles = "__titles"
        }
    }

    /// 发现页的一个筛选项（栖阅契约）
    ///
    /// 站方写法（jsLib 的 `createFilter`）：
    /// ```js
    /// createFilter("平台", ["番茄","七猫","书旗",…], sources, "find_source", 1)
    /// //  → { title:"平台", type:"select", chars:[…], default:sources,
    /// //      action:"show(infoMap['平台'],'find_source')", style:{…} }
    /// ```
    struct FilterDTO: Codable, Identifiable {
        var title: String = ""
        var type: String = "select"
        /// 可选值（「平台」有 42 个）
        var chars: [String] = []
        /// 站方给的默认值
        var `default`: String = ""
        /// **源级变量名**（引擎侧从 action 里抠出来的，如 `find_source`）
        ///
        /// ⚠️ 选中后要写的是**这个源级变量** ⇒ 站方 exploreUrl 重跑时
        ///    `getArguments(open_argument,'find_source')` 就能读到新的平台 ✅
        var paramKey: String = ""
        var action: String = ""
        var id: String { title + "|" + paramKey }

        /// ⭐ build 1087：宿主自造筛选项用（合并源的「平台」下拉）
        init() {}

        /// ⚠️⚠️ **容错解码**（2026-10-23 真机踩到，同 KindDTO）
        ///   站方给的筛选项可能没有 `paramKey` / `action` / `default`
        ///   ⇒ 缺一个键就**整个发现页**报错 ⇒ 一律兜底
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            func g(_ k: K) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
            title = g(.title); type = g(.type)
            chars = (try? c.decodeIfPresent([String].self, forKey: .chars)) ?? []
            `default` = g(.default)
            paramKey = g(.paramKey); action = g(.action)
        }
        private enum K: String, CodingKey {
            case title, type, chars, `default`, paramKey, action
        }

        /// 该筛选项**当前生效的值**
        ///
        /// ⚠️ 优先读**源级变量**（用户改过的），没有才用站方的 default。
        ///
        /// ⚠️⚠️ **再往前一步：先看「用户刚选过什么」**（2026-10-22）
        ///   站方（🍒NovelHub）的 action 自己写源级变量（键名是站方定的）⇒
        ///   宿主抠不出 paramKey ⇒ 读不到当前值 ⇒ 只能显示站方的 `default`
        ///   （而站方的 default 恒为 `chars[0]` ⇒ 切了番茄还显示书旗 ⇒ 用户以为没生效）❗
        static func currentValue(_ f: FilterDTO, sourceUrl: String) -> String {
            let chosen = SourceVariables.filterChoice(for: sourceUrl, title: f.title)
            if !chosen.isEmpty { return chosen }
            if !f.paramKey.isEmpty {
                let raw = SourceVariables.effectiveVars(for: sourceUrl)
                if let d = raw.data(using: .utf8),
                   let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
                   let v = obj[f.paramKey] as? String, !v.isEmpty {
                    return v
                }
            }
            return f.default
        }

        /// 全部筛选项的当前值（paramKey → 值）
        static func currentValues(filters: [FilterDTO], sourceUrl: String) -> [String: String] {
            var out: [String: String] = [:]
            for f in filters where !f.paramKey.isEmpty {
                out[f.paramKey] = currentValue(f, sourceUrl: sourceUrl)
            }
            return out
        }
    }

    // MARK: 对外方法

    func search(source: BookSource, keyword: String, page: Int = 1) async throws -> [Book] {
        try await searchWithDiag(source: source, keyword: keyword, page: page).books
    }

    /// ⭐ 搜索 + 引擎诊断（2026-12-25）：0 本时把「为啥 0 本」一起带回来（测书源用）
    func searchWithDiag(source: BookSource, keyword: String, page: Int = 1) async throws -> (books: [Book], diag: [String: String]) {
        // ⭐ build 1069（搬 Leaflow 的「解析结果字段」日志，用户：系统日志截图）：searchBook 参数
        let searchRule = source.searchUrl ?? (source.ruleSearch.searchUrl.raw ?? "")
        EngineLogPanel.shared.appendLog("[searchBook] source=\(source.name) keyword=\(keyword) searchUrl=\(Self.fieldPreview(searchRule))")
        var dto: BookListDTO = try await call("search",
            json(["keyword": keyword, "page": page]), as: BookListDTO.self, source: source)
        if let e = dto.error, !e.isEmpty { throw ServiceError.engineFailed(e) }
        var books = dto.books.map { $0.toBook(origin: source.bookSourceUrl, sourceName: source.name) }
        // ⭐⭐⭐⭐⭐ **搜索容错**（2026-12-26「全做」P1）：0 本时用归一化变体重试一次
        //   （全角→半角 / 合并空白 / 去空格 / 小写；原词能搜到就不重试，避免多余请求）
        if books.isEmpty {
            for v in SearchTolerance.variants(keyword) {
                if let d2: BookListDTO = try? await call("search", json(["keyword": v, "page": page]), as: BookListDTO.self, source: source),
                   (d2.error ?? "").isEmpty, !d2.books.isEmpty {
                    dto = d2
                    books = d2.books.map { $0.toBook(origin: source.bookSourceUrl, sourceName: source.name) }
                    break
                }
            }
        }
        // ⭐ build 1069：[配置调试] 搜索结果字段
        EngineLogPanel.shared.appendLog(books.isEmpty ? "[配置调试] ⚠️ 搜索结果为空" : "[配置调试] ✅ 搜索完成，找到 \(books.count) 本")
        return (books, dto.diag ?? [:])
    }

    /// 日志里的字段预览：折成一行、太长只留前 limit 字（Leaflow 日志同款）
    static func fieldPreview(_ s: String, limit: Int = 160) -> String {
        let one = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return one.count > limit ? String(one.prefix(limit)) + "…" : one
    }

    // MARK: - 自动选线

    /// 一次启动里已经测过的源（避免每次都测）
    private static var probedSources: Set<String> = []
    private static let probedLock = NSLock()

    /// **自动选线**：测速站方所有线路 → 把最快的一条写进书源变量的 `server`
    ///
    /// ⚠️ 为什么必须自动（2026-10-21 用户原话）：
    ///    「**检测当前服务器只是看线路快不快的，没有别的用处**」——
    ///    站方的 `checkNet()` 只**测**不**切**（切线是 `set_server()`）⇒
    ///    让人手点没意义 ⇒ **App 自己测自己切** ✅
    ///
    /// 逻辑：
    /// - 当前线路通且不比最快的慢 2 倍以上 → **不动**（别折腾）
    /// - 否则 → 把最快的那条写进 `server` ✅（站方下一次请求就用它）
    ///
    /// - Returns: 选中的线路（没换就是原来的）
    @discardableResult
    func autoPickFastestLine(source: BookSource) async -> String? {
        // ⚠️⚠️ **这里绝不能抛、绝不能卡**（2026-10-21 闪退事故）：
        //    整个函数包在 do/catch 里 ⇒ 任何异常都静默跳过 ❗
        //    （它只是「锦上添花」的选线功能，不值得为它崩整个 App）
        do {
            return try await autoPickFastestLineImpl(source: source)
        } catch {
            NSLog("[选线] 失败，忽略：%@", String(describing: error))
            return nil
        }
    }

    private func autoPickFastestLineImpl(source: BookSource) async throws -> String? {
        let url = source.bookSourceUrl
        guard !url.isEmpty else { return nil }
        Self.probedLock.lock()
        let alreadyProbed = Self.probedSources.contains(url)
        if !alreadyProbed { Self.probedSources.insert(url) }
        Self.probedLock.unlock()
        if alreadyProbed { return nil }

        // ① 站方的全部线路（jsLib 的 host 数组）+ 当前线路
        var hosts = (try? await sourceHosts(source: source)) ?? []
        // ⭐⭐⭐⭐⭐ **当前线路用【柴阅口径】读**（2026-11-30 上游源码实证）⭐⭐⭐⭐⭐
        //   柴阅的 `WolfCenter.base(for:environment:)` 读的是【**站方变量**】的 `server` 项
        //   ⇒ 那是**站方自己写的**线路 ⇒ 轻阅原先读书源变量 ⇒ 站方改了它就不同步了 ⭐⭐⭐
        var current = SourceVariables.currentLine(for: url)
        if !current.isEmpty && !hosts.contains(current) { hosts.insert(current, at: 0) }
        guard hosts.count > 1 else { return current.isEmpty ? nil : current }

        // ② 并发测速（5 秒超时）—— **async，不占主线程**（主线程被阻塞会被 watchdog 杀 ❗）
        //
        // ⚠️⚠️⚠️ **测两轮，按「成功次数」排**（2026-10-21 真机实测踩到的）：
        //   原来只测**一轮**，取「最快的那条」⇒ 但一轮里通一次**可能只是侥幸**
        //   ⇒ 真机上选中了 **v10**（而 v10 恰恰是偶发 502/超时最狠的那条）
        //   ⇒ 之后 fquser / group_name 反复超时重试
        //   ⇒ **一次 exploreKinds 要 40 秒**，而且结果不稳（时好时坏）⭐
        //   ⇒ 现在测两轮：**两轮都通 > 只通一轮**，同档再比延迟
        let results = await LegadoCompat.pingHosts(hosts, timeout: 5)
        let results2 = await LegadoCompat.pingHosts(hosts, timeout: 5)
        var score: [String: (okCount: Int, ms: Int)] = [:]
        for r in results + results2 {
            let h = (r["host"] as? String) ?? ""
            if h.isEmpty { continue }
            let ok = (r["ok"] as? Bool) == true
            let ms = (r["ms"] as? Int) ?? 999999
            var e = score[h] ?? (0, 999999)
            if ok { e.0 += 1 }
            if ok && ms < e.1 { e.1 = ms }
            score[h] = e
        }
        // 成功次数多的优先；次数一样比延迟
        let ranked = score.sorted { a, b in
            if a.value.0 != b.value.0 { return a.value.0 > b.value.0 }
            return a.value.1 < b.value.1
        }
        guard let top = ranked.first, top.value.0 > 0 else {
            // 全都不通 → 保持原样（让站方自己逐条兜底）
            return current.isEmpty ? nil : current
        }
        let bestHost = top.key
        let bestMs = top.value.1
        let curScore = score[current]
        let curOK = (curScore?.okCount ?? 0) >= 2
        let curMs = curScore?.ms ?? -1

        // ③ 当前线路**两轮都通**且够快 → 不折腾
        if curOK && curMs >= 0 && curMs <= bestMs * 2 { return current }

        // ④ 换线：写进书源变量
        //   ⚠️ 变量原文必须**现读**（紧贴写入）⭐：本函数与 `ensureFastLine` 可能并发，
        //      若在测速前早读，两轮测速（最多 ~10 秒）后会用旧快照把别人刚写的值盖回去 ⭐⭐⭐
        let defaults = await sourceDefaultVars(source: source)
        let varsText = SourceVariables.vars(for: url)
        guard var m = (try? JSONSerialization.jsonObject(with: Data(varsText.utf8)) as? [String: Any]) else {
            return bestHost
        }
        m["server"] = bestHost
        if let d = try? JSONSerialization.data(withJSONObject: m),
           let t = String(data: d, encoding: .utf8) {
            // ⚠️⚠️ **必须合并站方默认变量**（2026-10-21 真机「目录 0 章」的根因之一）：
            //   站方的 `getArguments` 只在变量串**解析失败**时才给默认表；
            //   只写 `{"server":…}` 这种**只含一项**的合法 JSON ⇒ 它不再给默认
            //   ⇒ `tab / sources / source_type / proxy …` 全变 undefined ⇒ 源被改坏。
            // ⭐⭐⭐ **判据要准** ⇒ 这里 **await** 一次（同步读缓存可能拿到空表）
            //   （空表 ⇒ 误判成「非 map 形态的源」⇒ 线路写不进站方变量 ⇒ 大灰狼又变慢）
            let merged = SourceVariables.mergeVars(userJSON: t, defaults: defaults)
            // ⭐⭐⭐⭐ 只有「map 形态」的源才把 map 写进**站方变量**
            //   ⇒ 凭据形态的源（✿UAA：站方变量 = token 的位置）**绝不能**被 map 覆盖 ⭐⭐⭐
            //   ⇒ 覆盖 ⇒ `Bearer {"androidId":"…"}` ⇒ 服务端 403「无效JWT」⇒ 「获取 token」永远失败 ⭐
            //   ⇒ 判据：**站方自己怎么用这一格**（证据）⇒ map / 凭据 / 不知道 ⭐⭐⭐
            SourceVariables.setLineVars(merged, for: url,
                                       isMapStyle: SourceVariables.form(for: url, jsLib: source.jsLib) == .map,
                                       jsLib: source.jsLib)
        }
        let msg = "[选线] 已切到 \(bestHost)（\(bestMs)ms）"
        NSLog("%@", msg)
        EngineLogPanel.shared.appendLog(msg)
        return bestHost
    }

    /// 该源**最终生效**的变量串（站方默认 + 用户的改动）
    ///
    /// ⭐ 用户从没打开过登录面板时，本地没有站方的默认变量表 ⇒
    ///    这里**顺手向站方要一份并缓存**（每个源只问一次）⇒
    ///    之后每次请求都带完整变量（站方 JS 才拿得到 server/tab/sources/proxy）✅
    func effectiveVars(for source: BookSource) async -> String {
        if SourceVariables.defaultVars(for: source.bookSourceUrl).isEmpty {
            _ = await sourceDefaultVars(source: source)
        }
        return SourceVariables.effectiveVars(for: source.bookSourceUrl)
    }

    /// **站方的默认变量表**（jsLib 的 `getArguments('', '')`）—— 写变量时拿它做底
    ///
    /// ⭐ 缓存起来（站方的默认值不会变，除非书源更新）⇒ 不给每次请求加开销。
    func sourceDefaultVars(source: BookSource) async -> [String: Any] {
        let cached = SourceVariables.defaultVars(for: source.bookSourceUrl)
        if !cached.isEmpty { return cached }
        // ⭐⭐⭐ 走缓存（别再编码+解析一遍 158KB）
        var srcDict = await SourceDictCache.dict(for: source)
        // ⚠️ 这里不能用 effectiveVars(for:)（会递归）⇒ 用原始变量
        srcDict["__variables"] = SourceVariables.vars(for: source.bookSourceUrl)
        // ⭐⭐⭐ 站方变量（Legado 语义：一整串）⇒ 与「书籍变量」分开 ⭐
        //   ⭐⭐⭐ 走 `stationVariableToSeed` ⇒ **顺带做污染迁移**（凭据形态却躺着一个 map ⇒ 清掉）⭐
        srcDict["__variable"] = SourceVariables.stationVariableToSeed(for: source.bookSourceUrl, jsLib: source.jsLib)
        srcDict["__loginInfo"] = SourceVariables.loginInfo(for: source.bookSourceUrl)
        // ⭐⭐⭐⭐⭐ **柴阅没有「sourceVars」这个 op**（2026-11-22 真机实测报「新引擎不支持」）⭐⭐⭐
        //   ⇒ 旧引擎的 op 是【跑站方 jsLib 取默认表】⇒ 那是**站方各自的约定** ⇒ 通用拿不到 ⭐⭐⭐
        //   ⇒ 正解：**读站方变量槽**（站方已经写过 map 的源 ⇒ 直接就是默认表/站方变量）⭐⭐⭐
        //     ⇒ 顺带修掉「凭据形态」误判（大灰狼是 map 形态 ⇒ 不该被当凭据清掉）⭐⭐⭐
        let vars = SourceVariables.stationVarObject(for: source.bookSourceUrl)
        if vars.isEmpty {
            // ⚠️⚠️ **措辞要中性**（2026-11-30 真机自检面板实锤）⭐⭐⭐
            //   原来写「（★ 柴阅无 sourceVars op）」⇒ **★ + 自责式措辞** ⇒ 看着像故障 ⇒ 误导用户⭐⭐⭐
            //   ⇒ 事实只是：**这个源没写过站方变量** ⇒ 默认表取不到 ⇒ 按站方自己写的为准 ⭐⭐⭐
            engineLog("[变量] 站方变量槽里没有 map ⇒ 默认表取不到（按站方自己写的为准）")
        }
        // ⭐⭐⭐ **哪怕是空的也要落盘** ⇒ 记下「取过了」⭐
        //   （「默认表是空的」有两种意思：① 取过了、站方确实没有 ② **还没取过**）
        //   ⇒ 不记这个 ⇒ 分不清 ⇒ 判不出「凭据形态」⇒ 真机上的污染清不掉 ⭐⭐⭐
        SourceVariables.setDefaultVars(vars, for: source.bookSourceUrl)
        return vars
    }

    /// ⭐⭐⭐ **挑一条最快的线路**（2026-10-24 真机「唯独大灰狼卡死」的根治）
    ///
    /// ⚠️⚠️ **为什么只有大灰狼卡**：它的 jsLib 里 `host` 数组有 **8 条线路**
    ///   （v5 / 219.154.201.122:5006 / v4 / v2 / v7 / v8 / v9 / v10）
    ///   ⇒ 站方的 catch 循环会**挨个试** ⇒ 死线路每条要等超时
    ///   ⇒ 沙盒实测：v5 要 4.1 秒、v8 直接不通 ⇒ 8 条加起来**每个 op 十几秒**
    ///   ⇒ 别的聚合源线路少/服务器活 ⇒ **就不卡** ⭐⭐⭐
    ///
    /// ⇒ **修法**：进页面时**先测速**，把最快的一条写进 `server` 变量
    ///   ⇒ 站方 `getArguments('server')` 拿到它 ⇒ **只走那一条** ⇒ 每个 op 一次请求 ⇒ 秒回 ⭐⭐⭐
    ///
    /// ⚠️ 写 `server` **必须以站方默认表做底**（`mergeVars`）
    ///   ⇒ 只写一项会把 server/tab/sources/proxy 全丢掉 ⇒ 源被改坏（老坑）
    ///
    /// ⭐⭐⭐⭐⭐ **首个 ok 立即返回**（2026-12-14 · 优化清单第 18 条）：
    ///   以前 `pingHosts` 要等**最慢的线路**（死线路等满 5 秒）⇒ 发现页首屏被拖几秒。
    ///   ⇒ 首屏只关心「有一条能用」⇒ `pingHostsFirstOK` 谁先回 ok 用谁（其余立刻取消）
    ///   ⇒ 更优线路仍由后台 `autoPickFastestLine`（两轮计分）继续修正 ⭐⭐⭐
    ///
    /// - Returns: 用上的线路（空 = 没挑到 / 不影响本次）
    @discardableResult
    func ensureFastLine(source: BookSource, timeout: Double = 5) async -> String {
        // ⭐⭐⭐ **观测引擎（2026-12-22 · ③）：选线计时** ⭐⭐⭐
        let __t0 = Date()
        // ⭐ 30 分钟内选过就不重选
        if let cached = Self.fastLineCache[source.bookSourceUrl],
           Date().timeIntervalSince(cached.at) < 30 * 60 {
            ObsBus.shared.record(.net, "pickLine", value: 0, tags: ["r": "cache", "host": cached.host])
            return cached.host
        }
        // ⭐⭐⭐⭐⭐ **挑线路也必须排队**（2026-12-03）⭐⭐⭐⭐⭐
        //   ⇒ 它会写源变量（setLineVars）⇒ 和「登录 op」并发就会互相盖 ⇒ 旧快照盖新值 ⭐⭐⭐
        //   ⇒ 排队 ⇒ 前一个 op 彻底结束才跑它 ⭐⭐⭐
        return (try? await LoginOpQueue.shared.run { [self] in
            guard let hosts = try? await sourceHosts(source: source), !hosts.isEmpty else { return "" }
            // ⭐⭐⭐⭐⭐ **线路调度引擎**（2026-12-21 · ②）：**按健康表排序** ⇒ 优先试上次好使的那条 ⭐⭐⭐⭐⭐
            //   ⇒ 以前每次都从第一条开始试 ⇒ 「刚才哪条好使」这个信息**到处都丢** ⇒ 每次重新试错 ⭐⭐⭐
            //   ⇒ 冷却中的线路排到最后（连挂两次 ⇒ 冷却 60 秒）⇒ 别再拿死线路试 ⭐⭐⭐
            let ordered = HostHealthTable.shared.ordered(hosts)
            guard let host = await LegadoCompat.pingHostsFirstOK(ordered, timeout: timeout) else {
                // 全挂 ⇒ 这一批都记一次失败 ⇒ 连挂的进冷却 ⇒ 下次先试别的 ⭐⭐⭐
                for h in ordered { HostHealthTable.shared.record(host: h, ok: false) }
                // ⭐⭐⭐ **观测引擎（2026-12-22 · ③）：选线失败进 net 域**（能看出「探了几条都没成」）⭐⭐⭐
                ObsBus.shared.record(.net, "pickLine", value: Date().timeIntervalSince(__t0) * 1000,
                                    tags: ["r": "allfail", "n": String(ordered.count)])
                return ""
            }
            HostHealthTable.shared.record(host: host, ok: true)
            // ⭐⭐⭐ **观测引擎**：选线成功 ⇒ 记「试了几条、选中哪条、多久」⭐⭐⭐
            ObsBus.shared.record(.net, "pickLine", value: Date().timeIntervalSince(__t0) * 1000,
                                tags: ["r": "ok", "n": String(ordered.count), "host": host])
            // ⭐ 写进书源变量（**以站方默认表做底**）
            let defaults = await sourceDefaultVars(source: source)
            let payload = "{\"server\":\"\(host)\"}"
            let merged = SourceVariables.mergeVars(userJSON: payload, defaults: defaults)
            // ⭐⭐⭐⭐ 只有「map 形态」的源才把 map 写进**站方变量**（凭据形态的源：站方变量 = token）⭐
            // ⭐⭐⭐⭐ 判据：**站方自己怎么用这一格**（证据）⇒ map / 凭据 / 不知道 ⭐
            SourceVariables.setLineVars(merged, for: source.bookSourceUrl,
                                        isMapStyle: SourceVariables.form(for: source.bookSourceUrl, jsLib: source.jsLib) == .map,
                                        jsLib: source.jsLib)
            Self.fastLineCache[source.bookSourceUrl] = (host, Date())
            EngineLogPanel.shared.appendLog("[线路] 测速 \(hosts.count) 条 ⇒ 首个可用线路：\(host)")
            return host
        }) ?? ""
    }

    /// **已选的线路缓存**（30 分钟）
    private static var fastLineCache: [String: (host: String, at: Date)] = [:]

    /// **站方的全部线路**（jsLib 里的 `host` 数组）—— 用来测速挑一条通的
    func sourceHosts(source: BookSource) async throws -> [String] {
        // ⭐⭐⭐ 走缓存（同上）
        var srcDict = await SourceDictCache.dict(for: source)
        srcDict["__variables"] = await effectiveVars(for: source)
        // ⭐⭐⭐ 站方变量（Legado 语义：一整串）⇒ 与「书籍变量」分开 ⭐
        //   ⭐⭐⭐ 走 `stationVariableToSeed` ⇒ **顺带做污染迁移**（凭据形态却躺着一个 map ⇒ 清掉）⭐
        srcDict["__variable"] = SourceVariables.stationVariableToSeed(for: source.bookSourceUrl, jsLib: source.jsLib)
        srcDict["__loginInfo"] = SourceVariables.loginInfo(for: source.bookSourceUrl)
        // ⭐⭐⭐⭐⭐ **走新引擎**（2026-10-29 ⇒ 与登录/目录同一套站方变量语义）
        let raw = try await Self.invokeEngine("sourceHosts", ["source": srcDict], source: source)
        let dict = raw as? [String: Any] ?? [:]
        return (dict["hosts"] as? [String]) ?? []
    }

    // MARK: - 发现页分类缓存

    /// 分类 + 筛选栏的**内存缓存**
    ///
    /// ⚠️⚠️ **为什么**（2026-10-22 真机：「发现页加载就番茄很慢很慢，其他挺快的」）：
    ///   实测各平台的 `exploreKinds` 耗时 / 数据量：
    ///     · 番茄  → **2283ms / 74,750 字节 / 376 个分类**  🐌
    ///     · 七猫  → 515ms  / 12,182 字节 / 51 个分类
    ///     · QQ阅读 → 768ms /  4,386 字节 / 23 个分类
    ///   ⇒ 番茄的分类列表**大 20 倍** ⇒ 每次切平台都要重新拉 74KB ⇒ 白等两秒多。
    ///   ⇒ 缓存一下 ⇒ 切回番茄**秒开** ✅
    ///
    /// ⚠️ 缓存 key 必须带**平台 + 模式**（站方的 `find_source` / `find_tab` 变了 ⇒ 分类就变了）
    private static var kindsCache: [String: KindsDTO] = [:]
    private static var kindsCacheAt: [String: Date] = [:]
    /// 缓存有效期（30 分钟）—— 站方的分类很少变，但线路故障时可能变
    private static let kindsCacheTTL: TimeInterval = 30 * 60

    /// ⭐⭐⭐ **清掉某个源的分类缓存**（筛选后调用 ⇒ 让站方变量变化立刻生效）⭐⭐⭐
    ///
    /// ⚠️ **为什么按「源 URL 前缀」删**：缓存键是 `<源URL>|<平台>|<标签>` ⇒ 前缀匹配即可 ⭐⭐⭐
    static func invalidateKindsCache(source: BookSource) {
        let prefix = "\(source.bookSourceUrl)|"
        for key in kindsCache.keys where key.hasPrefix(prefix) {
            kindsCache.removeValue(forKey: key)
            kindsCacheAt.removeValue(forKey: key)
        }
    }

    /// ⭐⭐⭐⭐⭐ **分类+筛选的磁盘缓存**（build935：用户「先把一个平台加载好先，
    ///   筛选键这些都要加载完才出来」）⭐⭐⭐⭐⭐
    ///   内存缓存只活一次启动；进页/切平台要【立刻】摆出当前平台的整套 UI
    ///   （分类胶囊 + 筛选键 + 选中）⇒ 落盘，键与内存缓存同一把（变量一变键就变）。
    private static func kindsDiskKey(_ source: BookSource) -> String {
        "explore.kinds." + kindsCacheKey(source: source)
    }

    static func cachedKindsDTO(source: BookSource) -> KindsDTO? {
        guard let d = UserDefaults.standard.data(forKey: kindsDiskKey(source)),
              let dto = try? JSONDecoder().decode(KindsDTO.self, from: d),
              !dto.kinds.isEmpty else { return nil }
        return dto
    }

    static func storeKindsDTO(_ dto: KindsDTO, source: BookSource) {
        guard dto.kinds.count >= 5, let d = try? JSONEncoder().encode(dto) else { return }
        let key = kindsDiskKey(source)
        UserDefaults.standard.set(d, forKey: key)
        SourceVariables.noteKeyWritten(key)
        // ⭐⭐⭐ build942：**磁盘缓存设上限**（每换一次筛选就多一个键 ⇒ 番茄 74KB/键
        //   ⇒ 攒到几 MB ⇒ UserDefaults 全量复制/malloc 风暴 ⇒ 主线程冻死）⭐
        //   ⇒ 最多 16 份 ⇒ 超了淘汰别的（当前键必保）⭐
        let prefix = "explore.kinds."
        let keys = SourceVariables.cachedDefaultsKeys().filter { $0.hasPrefix(prefix) }.sorted()
        guard keys.count > 16 else { return }
        var toDrop = keys.count - 16
        for k in keys where k != key && toDrop > 0 {
            UserDefaults.standard.removeObject(forKey: k)
            SourceVariables.noteKeyWritten(k, removed: true)
            toDrop -= 1
        }
    }

    private static func kindsCacheKey(source: BookSource) -> String {
        var platform = ""
        var tab = ""
        // ⭐⭐⭐⭐⭐ **两个槽都要读**（2026-11-21 真机「筛选键没用」实证）⭐⭐⭐
        //   · **书源变量槽**（`sourcevars.`）：宿主自己写变量的那条路（`setHostMap`）⭐⭐⭐
        //   · **站方变量槽**（`sourcevariable.`）：**站方 action 写的就是这一格**（`source.setVariable`）⭐⭐⭐
        //     ⚠️ 之前只读书源变量槽 ⇒ 站方 action 改的变量**看不到** ⇒ **缓存不失效** ⭐⭐⭐
        //   ⇒ 两槽都读 ⇒ 任一变化都会让缓存键变 ⇒ 自动失效 ⭐⭐⭐
        for raw in [SourceVariables.effectiveVars(for: source.bookSourceUrl),
                    SourceVariables.variable(for: source.bookSourceUrl)] {
            guard let d = raw.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            if platform.isEmpty { platform = (obj["find_source"] as? String) ?? "" }
            if tab.isEmpty { tab = (obj["find_tab"] as? String) ?? "" }
        }
        // ⭐⭐⭐⭐⭐ **再拼上【用户当前所有筛选选择】**（2026-12-09 用户：「平台之间切换太慢」）⭐⭐⭐⭐⭐
        //   有些筛选（NovelHub 的「📚类型」）**会改变分类列表** ⇒ 键里必须有它们，否则会拿到旧分类 ⭐⭐⭐
        //   ⇒ 只取宿主自己记的筛选选择（不含站方 jsLib 每次写的临时变量 ⇒ 键稳定）⭐⭐⭐
        let choices = SourceVariables.filterChoiceSignature(for: source.bookSourceUrl)
        return "\(source.bookSourceUrl)|\(platform)|\(tab)|\(choices)"
    }

    /// 拿发现页的**分类 + 筛选栏**
    ///
    /// ⚠️ 2026-10-21：返回整个 `KindsDTO`（多了 `filters`）——
    ///    分类和筛选栏是**两回事**，别再混在一起。
    /// - Parameter force: 强制绕过缓存（用户下拉刷新 / 线路故障后重试）
    /// - Parameter cacheResult: 是否写「分类 + 筛选栏」缓存（内存 + 磁盘）。
    ///   ⭐ build 1090：**健康看板体检传 false** —— 体检只要知道「这个源活不活」，
    ///   写缓存要把 KindsDTO 编码（部分源 74KB）再写 UserDefaults，而且全在**主线程**
    ///   ⇒ 1,355 个源体检 = 主线程做 1,355 次编码/写盘 ⇒ 用户「健康看板检测的时候 app 很卡」⭐⭐⭐
    func exploreKinds(source: BookSource, force: Bool = false, cacheResult: Bool = true) async throws -> KindsDTO {
        // ⭐ build 1091（用户：「开启之后界面滑动还是掉帧」）：体检（cacheResult=false）**不读也不写缓存**
        //   ⇒ 连 kindsCacheKey 都不算 —— 它里面的 effectiveVars / filterChoiceSignature 每个源都要
        //     扫一遍全部 UserDefaults 键（主线程）⇒ 1,355 个源体检 = 上千次全表扫描 ⭐⭐⭐
        let key = cacheResult ? Self.kindsCacheKey(source: source) : ""
        if cacheResult, !force,
           let dto = Self.kindsCache[key],
           let at = Self.kindsCacheAt[key],
           Date().timeIntervalSince(at) < Self.kindsCacheTTL {
            return dto
        }
        var dto: KindsDTO = try await call("exploreKinds", json([:]), as: KindsDTO.self, source: source)
        if let e = dto.error, !e.isEmpty { throw ServiceError.engineFailed(e) }
        // ⭐⭐⭐⭐⭐ build 1087：合并源的筛选栏**只摆「平台」一个**（= 子源列表；选谁就跟谁走）
        //   ⚠️ 子源自己的筛选先不出：它们写的是子源变量，挂在合并源上会串（MVP 取舍）
        if AggregateSource.isAggregate(source.bookSourceUrl) {
            dto.filters = [aggregatePlatformFilter(for: source)]
        }
        // ⚠️⚠️ **站方挂了的时候别把坏结果缓存住**（2026-10-22 实测）：
        //   `discovestyle` 接口会返 503（`DNS cache overflow` / Cloudflare 522）
        //   ⇒ 分类只剩「个人中心 / 登录番茄」**2 个**（正常是 365 个）
        //   ⇒ 要是把这个坏结果缓存 30 分钟 ⇒ 用户切平台再切回来还是 2 个 ⇒ 分类像「消失了」
        // ⇒ **只有分类数看着正常才写缓存**（≤4 个的一律不缓存 ⇒ 下次自动重试）
        if dto.kinds.count >= 5 {
            // ⭐ build 1090：体检（cacheResult=false）不写缓存（内存/磁盘都不写）⇒ 主线程零编码、零写盘
            if cacheResult {
                Self.kindsCache[key] = dto
                Self.kindsCacheAt[key] = Date()
                // build935：落盘 ⇒ 下次进页/切平台立刻摆出整套 UI（不等站方 JS）
                Self.storeKindsDTO(dto, source: source)
            }
        }
        // 缓存别无限长（换很多平台会攒一堆）
        if Self.kindsCache.count > 24 {
            let old = Self.kindsCacheAt.min { ($0.value ?? .distantPast) < ($1.value ?? .distantPast) }
            if let k = old?.key {
                Self.kindsCache.removeValue(forKey: k)
                Self.kindsCacheAt.removeValue(forKey: k)
            }
        }
        return dto
    }

    /// 发现页筛选栏：**执行站方的 action**（栖阅同款，2026-10-22）
    ///
    /// ⚠️ 为什么要单独一条路（不能一律「自己写 paramKey」）：
    ///   站方（🍅大灰狼）的 action 是 `show(infoMap['平台'],'find_source')`
    ///   ⇒ 引擎能抠出 paramKey ⇒ 宿主自己写变量就行；
    ///   但站方（🍒NovelHub 聚合源）的 action **自己写变量、自己刷新**：
    ///     (function(){ … var v=infoMap['平台']; c['src']=v;
    ///       source.setVariable(JSON.stringify(c)); java.refreshExplore(); })()
    ///   ⇒ 抠不出 paramKey ⇒ 宿主自己写不了 ⇒ **只能让站方自己执行** ✅
    ///
    /// - Returns: 站方 action 有没有跑成功
    func applySourceFilter(source: BookSource, action: String,
                           title: String, value: String) async throws -> Bool {
        var p: [String: Any] = ["action": action, "title": title, "value": value]
        // ⭐⭐⭐⭐⭐ **必须传 `infoMap`**（2026-11-21 真机「筛选键没用」实证）⭐⭐⭐
        //   站方 action 的真实形态（NovelHub jsLib 原文）：
        //     `c['<key>'] = (function(){ var v = infoMap['<标题>']; …
        //        if(v===null||v===undefined||m[v]===undefined){ return '<默认值>'; }
        //        return m[v]; })();` ⭐⭐⭐
        //   ⇒ **`infoMap` 拿不到值 ⇒ 站方回落到默认值** ⇒ 筛选看起来「完全没反应」⭐⭐⭐
        //   ⇒ 而柴阅的 `runExploreAction(action, infoMap:)` 正是为此设计的（extra 注入）⭐⭐⭐
        //   ⇒ 宿主没传 ⇒ 柴阅收到空 map ⇒ **必然失效** ⭐⭐⭐
        p["infoMap"] = [title: value]
        // ⭐⭐⭐ 走缓存（同上）
        var srcDict = await SourceDictCache.dict(for: source)
        srcDict["__variables"] = await effectiveVars(for: source)
        // ⭐⭐⭐ 站方变量（Legado 语义：一整串）⇒ 与「书籍变量」分开 ⭐
        //   ⭐⭐⭐ 走 `stationVariableToSeed` ⇒ **顺带做污染迁移**（凭据形态却躺着一个 map ⇒ 清掉）⭐
        srcDict["__variable"] = SourceVariables.stationVariableToSeed(for: source.bookSourceUrl, jsLib: source.jsLib)
        srcDict["__loginInfo"] = SourceVariables.loginInfo(for: source.bookSourceUrl)
        srcDict["__loginHeader"] = SourceVariables.loginHeader(for: source.bookSourceUrl)
        p["source"] = srcDict
        p["cookieSnapshot"] = CookieJar.snapshot()
        // ⚠️⚠️⚠️ **筛选栏 action【必须走老引擎】**（2026-10-29 真机回归实证 ⇒ 改回来了）
        //   ⇒ 同 login：引擎的 `runFilterAction` **没传 `source:`** ⇒ 全局 `source` 没有宿主方法
        //     ⇒ 站方 action 里的 `source.put('order', 2)` / `source.put('type', …)` **写不进去** ⭐⭐⭐
        //     ⇒ 症状：发现页「**筛选栏 0 个**」+ explore 的 `order_type` 取旧值 ⇒ **HTTP 500** ⭐⭐⭐
        //   ⇒ 老引擎的 filterAction **会把 `g.source` 挂上**（engine.js:1468）⇒ 站方写变量才有效 ⭐
        // ⭐⭐⭐ 走**新引擎**（老引擎已退役）⇒ invokeAsync 在 GCD 线程上阻塞（不占协作池）⭐⭐⭐
        let raw = try await LegadoEngineBackend.shared.invokeAsync("filterAction", p, source: source)
        // 站方自己写的源级变量 → 落盘（下次 exploreKinds 直接生效）
        if let obj = raw as? [String: Any],
           let v = obj["__sourceVars"] as? String {
            SourceVariables.setVars(v, for: source.bookSourceUrl)
        }
        // ⭐⭐⭐ 站方变量（Legado 语义）⇒ 落盘 ⭐
        //   ⭐⭐⭐ **只有站方真改过这一格**才当成「站方写的」⇒ 不然证据会**自证** ⭐⭐⭐
        if let obj = raw as? [String: Any],
           let v = obj["__sourceVariable"] as? String {
            SourceVariables.setVariable(v, for: source.bookSourceUrl,
                                       origin: Self.stationWroteIt(obj) ? .station : .app)
        }
        let dict = raw as? [String: Any] ?? [:]
        // ⭐⭐⭐⭐⭐ **筛选成功后必须清掉分类缓存**（2026-11-21 真机「筛选键没用」实证）⭐⭐⭐
        //   ⇒ 站方 action 写的是【**站方变量整串**】（`source.setVariable`）⭐⭐⭐
        //   ⇒ 而 `kindsCacheKey` 只读【**书源变量槽**】（`effectiveVars`）⇒ **缓存键不变** ⭐⭐⭐
        //   ⇒ ⇒ 缓存不失效 ⇒ 下次进发现页仍拿到**旧平台的分类 URL** ⇒ 筛选「又白点了」⭐⭐⭐
        //   ⇒ 正解：筛选成功 ⇒ **按源 URL 清掉缓存**（确定性的失效，不依赖缓存键猜对）⭐⭐⭐
        // ⭐⭐⭐⭐⭐ **不再整源清掉分类缓存**（2026-12-09 用户：「平台之间切换太慢」）⭐⭐⭐⭐⭐
        //   以前这里按源 URL 把**所有**平台的分类缓存删光 ⇒ 每次切平台都从零开始 ⇒ 白等 20 秒 ⭐⭐⭐
        //   现在 `kindsCacheKey` 已带【平台 + 标签 + 用户当前所有筛选选择】⇒ 变量一变键就变 ⇒ 自动失效 ⭐⭐⭐
        //   ⇒ 切回访问过的平台 = **命中缓存、秒开** ⭐⭐⭐
        return dict["ok"] as? Bool ?? false
    }

    // MARK: - 发现页书单缓存（第一页）

    /// ⭐⭐⭐⭐⭐ **第一页书单的内存缓存**（2026-12-15 用户：「别的源进去加载很快，唯独这个源很慢」）⭐⭐⭐⭐⭐
    ///
    /// NovelHub 这类聚合源的 bookList 是站方 JS **串行 ajax**（子题材组逐词各搜一次再合并）
    /// ⇒ 第一次加载天然慢（站方服务器决定）⇒ App 侧能做的：**别让用户重复付这笔钱** ⭐⭐⭐
    /// ⇒ 分类已有 kindsCache（切回访问过的平台秒开）⇒ 书单也照同一套语义缓存第一页 ⭐⭐⭐
    ///
    /// 语义（与 kindsCache 一致）：
    ///   · 键 = kindsCacheKey（源URL|平台|标签|筛选选择）+ 分类URL ⇒ 变量一变键就变 ⇒ 自动失效 ⭐⭐⭐
    ///   · 只缓存**第一页且非空**（空结果可能是站方临时挂了 ⇒ 不缓存 ⇒ 下次自动重试）⭐⭐⭐
    ///   · 下拉刷新 force ⇒ 绕过缓存（用户明确要新数据）⭐⭐⭐
    ///   · 翻页（page > 1）不缓存（追加语义，缓存整段会与「加载更多」状态打架）⭐⭐⭐
    private static var exploreCache: [String: [Book]] = [:]
    private static var exploreCacheAt: [String: Date] = [:]
    private static let exploreCacheTTL: TimeInterval = 30 * 60

    func explore(source: BookSource, kindUrl: String, page: Int = 1, force: Bool = false) async throws -> [Book] {
        try await exploreWithDiag(source: source, kindUrl: kindUrl, page: page, force: force).books
    }

    /// ⭐ 发现 + 引擎诊断（2026-12-25 用户：「还有发现。。」）：0 本时把「为啥 0 本」一起带回来
    func exploreWithDiag(source: BookSource, kindUrl: String, page: Int = 1, force: Bool = false) async throws -> (books: [Book], diag: [String: String]) {
        let key = Self.kindsCacheKey(source: source) + "|" + kindUrl
        if page == 1, !force,
           let hit = Self.exploreCache[key],
           let at = Self.exploreCacheAt[key],
           Date().timeIntervalSince(at) < Self.exploreCacheTTL {
            return (hit, [:])
        }
        let dto: BookListDTO = try await call("explore",
            json(["kindUrl": kindUrl, "page": page]), as: BookListDTO.self, source: source)
        if let e = dto.error, !e.isEmpty { throw ServiceError.engineFailed(e) }
        let books = dto.books.map { $0.toBook(origin: source.bookSourceUrl, sourceName: source.name) }
        if page == 1, !books.isEmpty {
            Self.exploreCache[key] = books
            Self.exploreCacheAt[key] = Date()
            // 缓存别无限长（与 kindsCache 同款上限）
            if Self.exploreCache.count > 24 {
                let old = Self.exploreCacheAt.min { $0.value < $1.value }
                if let k = old?.key {
                    Self.exploreCache.removeValue(forKey: k)
                    Self.exploreCacheAt.removeValue(forKey: k)
                }
            }
        }
        return (books, dto.diag ?? [:])
    }

    /// 诊断一次目录请求：URL / 状态 / 命中数 / 第一条章节的 HTML 都摆出来
    func explainToc(source: BookSource, tocUrl: String, bookUrl: String,
                    book: Book? = nil) async throws -> String {
        var payload: [String: Any] = ["tocUrl": tocUrl, "bookUrl": bookUrl]
        // ⚠️ 必须带 book：站方 chapterList 第一句就调 book.getVariable('custom')
        //   → 不给就抛异常 → 目录一条不剩 → 诊断还误报「规则没命中」。
        if let b = book { payload["book"] = b.rawJSON }
        let raw = try await LegadoEngineBackend.shared.invokeAsync("explainToc", payload, source: source)
        guard let dict = raw as? [String: Any] else { return "引擎没有返回诊断数据" }
        var out: [String] = []
        for k in ["请求URL", "最终URL", "状态码", "响应字节", "页面标题",
                  "chapterList规则", "chapterName规则", "chapterUrl规则",
                  "规则命中元素", "JS路径命中", "JS报错",
                  "取到的章节名", "取到的章节URL",
                  "选择器报错", "解析报错", "元素统计", "命中条目样本",
                  "候选容器", "目录容器样本", "结论"] {
            if let v = dict[k] {
                let s = (v is String) ? (v as! String) : String(describing: v)
                if s.isEmpty { continue }
                out.append("\(k)：\(s)")
            }
        }
        return out.isEmpty ? "没有诊断信息" : out.joined(separator: "\n")
    }

    /// 诊断一次发现页请求，把 URL / 状态码 / 字节数 / 命中元素数拼成人话。
    func explain(source: BookSource, kindUrl: String, page: Int = 1) async throws -> String {
        let raw = try await LegadoEngineBackend.shared.invokeAsync("explain",
            ["kindUrl": kindUrl, "page": page], source: source)
        guard let dict = raw as? [String: Any] else { return "引擎没有返回诊断数据" }
        var out: [String] = []
        for k in ["请求URL", "最终URL", "方式", "状态码", "响应字节", "页面标题",
                  "用的规则", "bookList规则", "规则命中元素", "元素统计", "选择器报错",
                  "解析报错", "结论", "候选列表容器", "书单条目样本"] {
            if let v = dict[k] {
                let s = (v is String) ? (v as! String) : String(describing: v)
                if s.isEmpty { continue }
                out.append("\(k)：\(s)")
            }
        }
        let head = dict["正文开头"] as? String ?? ""
        if !head.isEmpty { out.append("正文开头：\(head)") }
        return out.isEmpty ? "没有诊断信息" : out.joined(separator: "\n")
    }

    /// 👁️ 观测用：把几个 URL 压成一行日志进自检面板。
    ///    URL 可能极长（`data:;base64,…` 载荷动辄几千字符）→ 必须截断，
    ///    否则 300 条日志窗口会被一条撑爆，真正的信息反而看不见了。
    private func logURL(_ tag: String, bookUrl: String, tocUrl: String,
                        bookUrlOfBook: String, bookTocUrl: String = "") {
        func b(_ s: String) -> String {
            if s.isEmpty { return "(空)" }
            return s.count > 200 ? String(s.prefix(200)) + "…[全长\(s.count)]" : s
        }
        let msg = "[Swift·\(tag)] 传入tocUrl=" + b(tocUrl)
            + " | 传入bookUrl=" + b(bookUrl)
            + " | book.tocUrl=" + b(bookTocUrl)
            + " | book.cleanBookUrl=" + b(bookUrlOfBook)
        EngineLogPanel.shared.appendLog(msg)
    }

    func bookInfo(source: BookSource, bookUrl: String, fallback: Book? = nil) async throws -> Book {
        var p: [String: Any] = ["bookUrl": bookUrl]
        if let f = fallback { p["book"] = f.rawJSON }
        // 👁️ 观测（2026-10-21 真机 0 章排查）：Swift 侧看到的 URL 是什么形状
        logURL("详情入参", bookUrl: bookUrl,
               tocUrl: fallback?.tocUrl ?? "", bookUrlOfBook: fallback?.cleanBookUrl ?? "")
        EngineLogPanel.shared.appendLog("[配置调试] 开始解析详情页 " + Self.fieldPreview(bookUrl, limit: 120))
        let dto: BookInfoDTO = try await call("bookInfo", p, as: BookInfoDTO.self, source: source)
        guard var b = dto.book?.toBook(origin: source.bookSourceUrl, sourceName: source.name) else {
            throw ServiceError.engineFailed(SourceDiag.text(dto.diag, fallback: "详情页没解析出书名"))
        }
        b.origin = source.bookSourceUrl
        b.sourceName = source.name
        b.bookUrl = bookUrl
        b.detailLoaded = true
        if b.tocUrl.isEmpty { b.tocUrl = bookUrl }
        logURL("详情出参", bookUrl: bookUrl, tocUrl: b.tocUrl, bookUrlOfBook: b.cleanBookUrl)
        // ⭐ build 1069（搬 Leaflow 的「解析结果字段」）：详情解析完成 / 作者 / 最新章节
        EngineLogPanel.shared.appendLog("[配置调试] ✅ 详情页解析完成")
        EngineLogPanel.shared.appendLog("[配置调试] 作者：\(b.author.isEmpty ? "未知" : b.author)")
        EngineLogPanel.shared.appendLog("[配置调试] 最新章节：\(b.lastChapter.isEmpty ? "（无）" : b.lastChapter)")
        return b
    }

    /// 目录（只要章节）
    func toc(source: BookSource, tocUrl: String, bookUrl: String, book: Book? = nil) async throws -> [Chapter] {
        try await tocDetailed(source: source, tocUrl: tocUrl, bookUrl: bookUrl, book: book).chapters
    }

    /// 目录 + **诊断信息**（原始条数 / 有没有「书自己」那条占位）
    ///
    /// ⚠️ 2026-10-22 真机「QQ 阅读目录出不来」查出来的：
    ///   大灰狼服务器对**它没抓到章节的书**，`/catalog` 会返回**一条占位**（title = 书名）
    ///   ⇒ 以前被当成 1 个章节、或被报成「chapterList 规则没命中」⇒ **提示是误导的**
    ///   ⇒ 现在把原始条数带回来 ⇒ UI 能说清楚到底是「服务器没数据」还是「规则没命中」
    func tocDetailed(source: BookSource, tocUrl: String, bookUrl: String, book: Book? = nil) async throws -> TocResult {
        var p = json(["tocUrl": tocUrl, "bookUrl": bookUrl, "maxPages": 20])
        // ⚠️⚠️ **必须传 book**！
        //    站方目录 JS（🍅大灰狼的 ruleToc.chapterList）会调
        //    `book.getVariable('custom')` → 没有 book → 站方 JS 直接抛
        //    「Cannot read properties of undefined (reading 'getVariable')」
        //    → **整条目录规则静默失效 → 一条章节都解析不出来**
        if let b = book { p["book"] = b.rawJSON }
        // 👁️ 观测（2026-10-21 真机 0 章排查）：
        //   **重点看 `book.tocUrl` 是不是空的** —— 空的话详情页回退成书籍页，
        //   站方的 `data:;base64,…` 目录载荷就压根没进来。
        logURL("目录入参", bookUrl: bookUrl, tocUrl: tocUrl,
               bookUrlOfBook: book?.cleanBookUrl ?? "", bookTocUrl: book?.tocUrl ?? "")
        let dto: TocDTO = try await call("toc", p, as: TocDTO.self, source: source)
        if let e = dto.error, !e.isEmpty { throw ServiceError.engineFailed(e) }
        EngineLogPanel.shared.appendLog("[目录出参] 章节数=\(dto.chapters.count)")
        // ⭐ build 1069：[配置调试] 目录字段
        EngineLogPanel.shared.appendLog(dto.chapters.isEmpty ? "[配置调试] ⚠️ 目录解析完成但为空" : "[配置调试] ✅ 目录页解析完成，共 \(dto.chapters.count) 章")
        return TocResult(
            chapters: dto.chapters.map {
                Chapter(url: $0.url, title: $0.title, index: $0.index, isVolume: $0.isVolume, tag: $0.tag)
            },
            rawCount: dto.rawCount ?? dto.chapters.count,
            placeholderFiltered: dto.placeholderFiltered ?? false,
            bookName: dto.bookName ?? (book?.name ?? ""),
            bookType: dto.bookType
        )
    }

    func content(source: BookSource, chapter: Chapter, book: Book? = nil) async throws -> ContentDTO {
        var p: [String: Any] = ["chapterUrl": chapter.url]
        p["chapter"] = ["title": chapter.title, "url": chapter.url]
        // ⚠️⚠️ **必须传 book**！站方正文 JS（🍅大灰狼的 ruleContent.content）第一句就调
        //    `book.getVariable('custom')` → 没有 book → 站方 JS 抛
        //    「Cannot read properties of undefined (reading 'getVariable')」
        //    → 整条正文规则静默失效 → **正文是空的**（标题倒是对的，那条规则不用 book）
        if let b = book { p["book"] = b.rawJSON }
        // ⭐⭐⭐⭐⭐ **响应缓存层**（2026-12-26「全做」P0）：先查缓存（同源+同章+同规则指纹，24h）
        //   ⇒ 重复打开/翻回上一章秒开；规则改了 ⇒ 指纹变 ⇒ 自然失效
        let cacheKey = ResponseCache.contentKey(source: source, chapterURL: chapter.url)
        // ⭐⭐⭐ build 1076：**视频/音频直链不读也不写缓存** —— 短剧 content 是带站方签名/时效的地址
        //   （大灰狼：`https://dj.langge.uk/video/cached/<集>/720p?key=…&url=<带 dy_q 时效的番茄链接>`）
        //   ⇒ 24h 后复用缓存 = 过期地址 ⇒ AVPlayer 加载不了（用户：「短剧模式的播放器有时候加载不了」）⭐⭐⭐
        //   ⚠️ 站方「提示语」也不缓存（限额 3 次/未登录/SVIP/SVIP专享/这次取失败 —— 随后会变）
        if let cached = ResponseCache.getContent(key: cacheKey),
           !ResponseCache.isVideoContent(cached.content), !ResponseCache.looksLikeNotice(cached.content) {
            return cached
        }
        let dto = try await call("content", p, as: ContentDTO.self, source: source)
        if let e = dto.error, !e.isEmpty { throw ServiceError.engineFailed(e) }
        if !ResponseCache.isVideoContent(dto.content), !ResponseCache.looksLikeNotice(dto.content) {
            ResponseCache.putContent(key: cacheKey, dto: dto)
        }
        // ⭐ build 1069：[配置调试] 正文字段
        let contentCount = dto.content.count
        EngineLogPanel.shared.appendLog(contentCount == 0 ? "[配置调试] ⚠️ 正文内容过短" : "[配置调试] ✅ 正文页解析完成，\(contentCount) 字")
        return dto
    }
}

extension SourceService.BookDTO {
    func toBook(origin: String, sourceName: String) -> Book {
        // ⭐⭐⭐⭐⭐ **站方的 `type` 也要进 `raw`**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
        //   ⚠️ **详情页这条路拿不到站方的原始字段**（引擎只回 13 个字段 ⇒ `raw` 是 nil）⭐⭐⭐
        //   ⇒ 站方标的「这是漫画」就丢了 ⇒ 详情页判不出漫画 ⇒ 走文字阅读器 ⭐⭐⭐
        //   ⇒ 而 `raw` 是宿主 Book **唯一持久化**的「站方原始字段」容器 ⇒ 塞进去零风险 ⭐⭐⭐
        var fields = raw ?? [:]
        // ⚠️ **存成 `bookSourceType` 而不是 `type`** ⭐⭐⭐
        //   引擎回传的 `book.type` = **书源类型**（柴阅 `BookParsers`：`book.type = source.bookSourceType`）
        //   ⇒ 而 `raw` 是**站方原始字段**的容器 ⇒ 用 `type` 这个键会**污染站方自己的字段** ⭐⭐⭐
        //   ⇒ 所以另起一个键 `bookSourceType` ⇒ 语义清楚、不覆盖站方 ⭐⭐⭐
        if type != 0 { fields["bookSourceType"] = String(type) }
        return Book(origin: origin, bookUrl: bookUrl, name: name, author: author, intro: intro,
                    kind: kind, group: group, lastChapter: lastChapter, coverUrl: coverUrl, wordCount: wordCount,
                    tocUrl: tocUrl, sourceName: sourceName, raw: fields, detailLoaded: false)
    }
}

extension Book {
    /// 送进沙盒的原始字典（引擎不认识 Swift 的 Book 类型）
    var rawJSON: [String: Any] {
        // ⭐⭐⭐ **把列表项的原始字段平铺进来**（2026-10-22 真机）
        //   站方 jsLib 生成 `data:;base64,<载荷>` 时要读 **book.book_id** 之类
        //   ⇒ 宿主原先只送九个字段 ⇒ 站方拿不到 ⇒ 载荷只有 {tab,url} ⇒ book_id=undefined
        //      ⇒ 服务器回「illegal base64 data at input byte 9」⇒ 详情/目录全空 ⭐
        var out: [String: Any] = ["bookUrl": bookUrl, "name": name, "author": author, "intro": intro,
         "kind": kind, "group": group, "lastChapter": lastChapter, "coverUrl": coverUrl, "wordCount": wordCount,
         "tocUrl": tocUrl,
         // ⚠️ 必须有 variables —— 站方会调 `book.getVariable('custom')`
         //    （🍅大灰狼的 ruleToc.chapterList / ruleContent.content 都调）
         //    → 没有这个键，wrapBook 的 vars 是空的 → 取不到 → 规则照常跑（返回 ''）
         "variables": [String: String]()]
        for (rk, rv) in raw { if out[rk] == nil { out[rk] = rv } }
        return out
    }
}

// MARK: - ⭐⭐⭐⭐⭐ 真超时的「一次性闸门」（2026-10-25 真机闪退的修法）

/// ⭐⭐⭐ **真超时专用错误**（放在顶层 ⇒ `TimeoutGate` 能引用）
struct TimeoutGateError: LocalizedError {
    /// ⭐ 静态构造（`TimeoutGateError.timedOut` ⇒ 是个**实例**，不是 Bool）
    static let timedOut = TimeoutGateError()
    var errorDescription: String? { "引擎调用超时（站方 JS 卡住或服务器没响应）" }
}

/// ⭐⭐⭐⭐⭐ **一次性 resume 闸门** —— 站方 JS 死循环时，**超时信号必须能独立返回**
///
/// ⚠️⚠️ **为什么不能用 `withThrowingTaskGroup`**：
///   TaskGroup 退出时**必须等所有子任务结束** ⇒ 站方 JS 死循环那个子任务永不结束
///   ⇒ `group.cancelAll()` 救不了它 ⇒ **超时永远不生效**
///   ⇒ 沙盒实测：1 秒超时 ⇒ **实际耗时 8 秒** ⭐⭐⭐
///   ⇒ 站方 JS 死循环在 App 进程内 100% CPU 空转 ⇒ 设备发烫 ⇒ **iOS 热保护杀 App**
///   ⇒ 表现为「闪退」（系统杀的 ⇒ 没有崩溃日志 ⇒ 之前一直查不到）⭐⭐⭐
///
/// ⇒ 本类型：**引擎线程**与**超时定时器**谁先到谁赢 ⇒ 只恢复一次续体
///   ⇒ 卡死的引擎线程**拖不住返回** ⭐⭐⭐
///
/// ⚠️ **必须放在类型里、不能是泛型函数里的嵌套类型**
///   （Swift 报 `type 'X' cannot be nested in generic function` ⇒ 硬编译错误）⭐⭐⭐
final class TimeoutGate<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T, Error>?
    private var finished = false
    private var timer: DispatchSourceTimer?
    /// ⭐ 超时补救（换掉卡死的会话 / 熔断）
    private let onTimeout: () throws -> Void

    init(onTimeout: @escaping () throws -> Void) { self.onTimeout = onTimeout }

    /// ⭐ 引擎那边完成 ⇒ 尝试恢复
    func succeed(_ value: T) { finish(.success(value)) }
    /// ⭐ 引擎那边抛错 ⇒ 尝试恢复
    func fail(_ error: Error) { finish(.failure(error)) }

    /// ⭐ 超时信号 ⇒ 尝试恢复（**只对尚未完成的那一次生效**）
    func timeout() {
        // ⭐⭐⭐ **超时后先跑补救**（换掉卡死的会话 / 熔断）⇒ 补救抛错就抛那个错
        lock.lock()
        let already = finished
        lock.unlock()
        if !already {
            do {
                try onTimeout()
            } catch {
                finish(.failure(error))
                return
            }
        }
        finish(.failure(TimeoutGate.timeoutError))
    }

    /// ⭐ 超时错误（统一构造 ⇒ 免得各处写不同的文案）
    ///
    /// ⚠️ **不能引用 `SourceService.ServiceError`**（本类型在**类外面** ⇒ 拿不到嵌套类型）
    ///   ⇒ 用一个**自己的错误类型** ⇒ 语义清晰 ⇒ 也不依赖类的嵌套结构 ⭐
    static var timeoutError: Error { TimeoutGateError.timedOut }

    private func finish(_ r: Result<T, Error>) {
        lock.lock()
        if finished { lock.unlock(); return }
        finished = true
        let c = cont
        cont = nil
        let t = timer
        timer = nil
        lock.unlock()
        t?.cancel()
        c?.resume(with: r)
    }

    /// 装上 continuation 并起超时定时器
    func arm(_ c: CheckedContinuation<T, Error>, timeout: Double) {
        lock.lock()
        if finished {
            lock.unlock()
            c.resume(throwing: TimeoutGate.timeoutError)
            return
        }
        cont = c
        lock.unlock()
        let t = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        t.schedule(deadline: .now() + timeout)
        t.setEventHandler { [weak self] in self?.timeout() }
        lock.lock(); timer = t; lock.unlock()
        t.resume()
    }
}

// MARK: - 视图用的异步包装

/// SwiftUI 里直接 await 引擎，用这个轻量 view model 驱动 loading / error 状态。
@MainActor
final class AsyncLoader: ObservableObject {
    @Published var isLoading = false
    @Published var errorText: String?

    func run<T>(_ work: @escaping () async throws -> T) async -> T? {
        isLoading = true
        errorText = nil
        defer { isLoading = false }
        do { return try await work() }
        catch {
            errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            Toast.show(errorText ?? "出错了")
            return nil
        }
    }
}
