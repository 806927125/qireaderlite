import Foundation
import LegadoEngine

// ⭐⭐⭐⭐⭐ **轻阅 Lite 的引擎宿主（2026-11-21 起 = 柴阅/Chaiyue 的引擎）** ⭐⭐⭐
//
// ⚠️⚠️⚠️ **这一版的性质**：**整个引擎换成柴阅的权威实现** ⭐⭐⭐
//   · 引擎 = 柴阅的 `ReaderModels` + `RuleEngine`（vendor 进 `LegadoEngine/Sources/Chaiyue*`）⭐⭐⭐
//   · 宿主只走柴阅的 **public API**（`WebBook` / `SourceEnvironment` / `KeyValueStore`）⭐⭐⭐
//   ⇒ **不再自建 JS bridge、不再自己解析规则、不再自己灌站方变量** ⭐⭐⭐
//   ⇒ 站方变量的两套语义、charset、`@js:` 规则、URL 选项键……**全部由柴阅原生处理** ⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **为什么这是「根治」**（2026-11-19 build297–302 的教训）：
//   之前四版都在修**我们自己那套半成品引擎**的表层（求值 / 灌值 / 回传 / 登录）⭐⭐⭐
//   ⇒ 真因（**站方变量的两套语义**）在更下一层 ⇒ 反复修表层永远修不到 ⭐⭐⭐
//   ⇒ 现在换成**权威实现** ⇒ 那类根因**根本不会存在**（柴阅自己是对的）⭐⭐⭐
//
// ⚠️⚠️ **UI 一行都没改**（用户明确要求）⇒ 本文件的**输出格式契约必须逐字保持** ⭐⭐⭐
final class LegadoEngineBackend {
    static let shared = LegadoEngineBackend()

    /// ⭐⭐⭐⭐⭐ **温会话**（2026-12-14 · 优化清单第 15 条）⭐⭐⭐⭐⭐
    ///   ⇒ 每个源一个专用线程 + 复用的 `RuleSession`/`JSContext`（`WebBook.withWarmSession()`）
    ///   ⇒ 不再每个 op 冷启 JSContext / 重跑 JSPrelude / 重灌 jsLib
    ///   ⇒ 会话的弃用语义在引擎侧：op 异常 ⇒ 换新会话；超时/`dropSession` ⇒ 整个 worker 失效

    /// ⭐⭐⭐⭐⭐ **登录 op 的统一收尾：把站方 toast 收回来**（2026-12-12）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **真机根因**（UAA 点「漫剧/小说/…」没反应）⭐⭐⭐：
    ///   以前**只有 `loginProbe` 收 toast** ⇒ 行按钮 / 主登录 / 退出 的站方 toast **全被丢**
    ///   ⇒ UAA 的模式按钮只做两件事：`source.put('type', …)` + `java.longToast("✅已切换为…")`
    ///   ⇒ 状态**确实写进去了**，但**用户一个字都看不到** ⇒ 看着就是「点了没反应」⭐⭐⭐⭐⭐
    private static func loginResult(ok: Bool, error: String? = nil) -> [String: Any] {
        let msgs = ToastCollector.drain()
        var out: [String: Any] = ["ok": ok, "msgs": msgs]
        if let error, !error.isEmpty { out["error"] = error }
        return out
    }

    // MARK: - 对外 API（UI/Service 依赖的形状不变）

    /// ⭐⭐⭐ **调用一个引擎操作**（带超时保护 ⇒ 站方死循环不会卡死 App）⭐⭐⭐
    func invoke(_ op: String, _ payload: [String: Any], source: BookSource) throws -> Any? {
        // ⭐⭐⭐ **观测引擎（2026-12-22 · ③）：op 计时进 net 域** ⭐⭐⭐
        //   ⇒ 「发现页卡」这类问题能直接看到**哪个 op 慢/超时**（以前只有一个总卡死）⭐⭐⭐
        let __t0 = Date()
        var __outcome = "ok"
        defer { ObsBus.shared.record(.net, "op." + op,
                                    value: Date().timeIntervalSince(__t0) * 1000,
                                    tags: ["r": __outcome, "src": source.bookSourceName]) }
        let sem = DispatchSemaphore(value: 0)
        var result: Result<Any?, Error> = .success(nil)
        Task.detached(priority: .userInitiated) {
            do {
                let v = try await Self.run(op, payload, source: source)
                result = .success(v)
            } catch {
                result = .failure(error)
            }
            sem.signal()
        }
        // ⚠️ **必须有上限**：引擎内部死循环（站方脚本）⇒ 不加就会永久卡住 ⭐⭐⭐
        let budget = Self.timeoutSeconds(for: op)
        if sem.wait(timeout: .now() + budget) == .timedOut {
            __outcome = "timeout"
            // ⭐⭐⭐⭐⭐ **超时 ⇒ 弃用这个源的温会话**（2026-12-14 · 清单第 15 条）
            //   ⇒ 卡死的 op 还占着那个专用线程/JSContext ⇒ 不换 ⇒ 后面的 op 全排队等它 ⭐⭐⭐
            LegadoEngineHost.WebBook.dropWarmSession(for: source.bookSourceUrl)
            throw ServiceError.engineFailed("「\(op)」超时（\(Int(budget))s）—— 引擎里可能有死循环")
        }
        switch result {
        case .success(let v): return v
        case .failure(let e):
            __outcome = "err"
            throw e
        }
    }

    /// ⭐⭐⭐⭐⭐ **异步版 invoke**（2026-12-13「平台切换卡死闪退」）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️ `invoke` 内部用信号量**阻塞调用线程** ⇒ 以前调用方包 `Task.detached`
    ///   ⇒ 阻塞的是 **Swift 协作线程池**的线程（池子很小）⇒ 切平台时并发 op 突发
    ///   ⇒ 池子被占满 ⇒ 其它 async 任务排不上 ⇒ 卡死 ⭐⭐⭐
    /// ⇒ 这里把阻塞挪到 **GCD 全局队列**（线程可扩容）⇒ 协作池一个不占 ⭐⭐⭐
    func invokeAsync(_ op: String, _ payload: [String: Any], source: BookSource) async throws -> Any? {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Any?, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    cont.resume(returning: try self.invoke(op, payload, source: source))
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// 换掉卡死的会话（这个源的变量/登录态重置 ⇒ 下一个 op 重新开始）
    ///
    /// ⭐⭐⭐ **柴阅的语义**：状态在 `KeyValueStore` ⇒ 这里**只清内存态**⭐⭐⭐
    ///   ⇒ ⚠️ **不清磁盘态**（否则用户的解锁态/登录态被抹掉 ⇒ 不能这么做）⭐⭐⭐
    /// ⭐⭐⭐⭐⭐ **温会话落地（2026-12-14）**：以前这里只记一个没人读的 key ⇒ 卡死的会话根本没换
    ///   ⇒ 现在真的把引擎侧那个源的专用线程/JSContext 弃用 ⇒ 后续 op 用全新会话 ⭐⭐⭐
    /// ⚠️ 空 key = 「重置引擎」急救（登录面板）⇒ 弃用全部温会话
    func dropSession(for key: String) {
        if key.isEmpty {
            LegadoEngineHost.WebBook.dropAllWarmSessions()
        } else {
            LegadoEngineHost.WebBook.dropWarmSession(for: key)
        }
    }

    /// ⭐⭐⭐ **清空所有会话**（诊断面板「重置会话」）
    func dropAllSessions() {
        LegadoEngineHost.WebBook.dropAllWarmSessions()
    }

    /// op 的超时预算（内容类给得宽，因为站方会逐条试多条线路）
    static func timeoutSeconds(for op: String) -> TimeInterval {
        switch op {
        case "bookInfo", "toc", "content": return 300
        case "login", "loginProbe": return 120
        default: return 60
        }
    }

    // MARK: - ⭐⭐⭐⭐⭐ 站方线路的取法（jsLib 里的 hosts）⭐⭐⭐⭐⭐

    /// ⭐⭐⭐⭐⭐ **从站方 jsLib 里取「全部线路」**（2026-11-30 · 补回柴阅没有的 `sourceHosts` op）⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️ **线路的形态各家不一样**（真机实测）⭐⭐⭐
    ///   · UAA 四合一 ⇒ 顶层**数组变量** `hosts = ["uaa010.com", "uameta.ai", …]`⭐⭐⭐
    ///   · 书山聚合 ⇒ **函数** `getHosts() { return [...] }`（适配版还叫 `ssh_getHosts()`）⭐⭐⭐
    ///   ⇒ ⇒ 所以**变量形态与函数形态都要试**，且**名字不固定** ⇒ 逐个试一遍 ⭐⭐⭐
    ///
    /// ⚠️ **为什么不能用 `window.xxx`**：jsLib 顶层的 `let`/`const` 是**全局词法绑定**，
    ///   **不是** `window` 的属性 ⇒ 只能靠**标识符解析**取到 ⇒ 这里用 `eval(name)`（try/catch 兜住未声明）⭐⭐⭐
    ///
    /// ⭐⭐⭐ **这段 JS 是【单一真相】** ⇒ 门禁（`test/source-host-token.test.js`）会**把它从本文件抽出来真跑**
    ///   ⇒ 证明「hosts 数组能取到 / getHosts() 能取到 / 取不到时返回空数组」⭐⭐⭐⭐⭐
    static let sourceHostsScript = """
    (function () {
      function norm(v) {
        if (typeof v === 'string') { return v ? [v] : [] }
        if (v && typeof v.length === 'number') {
          var a = []
          for (var i = 0; i < v.length; i++) { a.push(String(v[i])) }
          return a
        }
        return []
      }
      var names = ['hosts', 'host', 'HOSTS', 'HOST', 'apiHosts', 'apiHost', 'servers', 'server', 'lines', 'domains']
      for (var i = 0; i < names.length; i++) {
        try {
          var v = eval(names[i])
          var a = norm(v)
          if (a.length) { return JSON.stringify(a) }
        } catch (e) {}
      }
      var fns = ['getHosts', 'getHost', 'getApiHosts', 'getServers', 'getLines',
                 'ssh_getHosts', 'ssh_getStvHosts', 'getDomains']
      for (var j = 0; j < fns.length; j++) {
        try {
          var f = eval(fns[j])
          if (typeof f === 'function') {
            var a = norm(f())
            if (a.length) { return JSON.stringify(a) }
          }
        } catch (e) {}
      }
      return '[]'
    })()
    """

    // MARK: - 主链（全部走柴阅的 `WebBook`）

    private static func run(_ op: String, _ payload: [String: Any],
                            source: BookSource) async throws -> Any? {
        // ① 解析书源（柴阅的模型 ⇒ 直接用柴阅的解码器）⭐⭐⭐
        let parsed = try parseSource(payload, fallback: source)
        // ② 引擎环境（全局共享 ⇒ 状态/缓存都共享）⭐⭐⭐
        let env = ChaiyueRuntime.environment
        // ⭐⭐⭐⭐⭐ **把宿主的 cookie 灌进引擎的 cookie 罐**（2026-11-24 真机实证）⭐⭐⭐⭐⭐
        //   ⇒ 站方的 jsLib 直接用 **`cookie.getCookie('fanqienovel.com')`** 取番茄 sessionid ⭐⭐⭐
        //   ⇒ **以前 payload 里带了 `cookieSnapshot`，但引擎压根没读** ⇒ ⇒ 站方永远读到空 ⭐⭐⭐
        //   ⇒ ⇒ 「番茄登了还是说没登录」的另一半根因 ⭐⭐⭐
        //   ⇒ 现在：每个 op 灌一次 ⇒ 站方读得到 ⭐⭐⭐
        if let snap = payload["cookieSnapshot"] as? [String: String] {
            for (host, cookie) in snap where !cookie.isEmpty {
                env.cookies.replaceCookie(url: host, cookie: cookie)
            }
        }
        // ③ 柴阅的引擎门面 ⭐⭐⭐
        //   ⭐⭐⭐⭐⭐ **温会话**（2026-12-14 · 优化清单第 15 条）：同一个源的下一个 op 复用专用线程上的
        //   `RuleSession`/`JSContext`（JSPrelude/jsLib 只跑一次）⇒ 不再每个 op 冷启动 ⭐⭐⭐
        //   ⇒ op 间 `prepareForOp` 清状态；异常换新会话；超时/`dropSession` 弃用整个 worker
        let web = LegadoEngineHost.WebBook(source: parsed, environment: env).withWarmSession()

        switch op {
        case "search":
            let key = (payload["keyword"] as? String) ?? ""
            let page = (payload["page"] as? Int) ?? 1
            // ⭐ 诊断版（2026-12-25 用户：「比如目录，只给个目录为空，这让 ai 猜吗」）：0 结果时把「为啥」带回去
            let r = try await web.searchBookWithDiagnostics(key, page: page)
            let items: [[String: Any]] = r.0.map { bookListItem($0) }
            var out: [String: Any] = ["books": items, "total": r.0.count, "nextUrl": ""]
            var diag = r.1
            takeSource(&diag, kind: "search")   // ⭐ build 1064：原始响应 → 「搜索页源码」
            out["__diag"] = diag
            if r.0.isEmpty {
                let summary = diag.map { "\($0.key)=\($0.value)" }.joined(separator: " · ")
                engineLog("[search] 0 本 ⇒ \(summary)")
            }
            return out

        case "exploreKinds":
            // ⭐⭐⭐⭐⭐ **分类 + 筛选栏**：柴阅原生求值 `@js:` 的 `exploreUrl` ⭐⭐⭐
            //   ⇒ **不再需要**旧的 `ExploreKindsNormalizer`（那是宿主自己 eval + 解析）⭐⭐⭐
            //   ⇒ 柴阅的 `exploreKinds` 是权威实现 ⇒ **行为与柴阅逐字一致** ⭐⭐⭐
            // ⭐⭐⭐⭐⭐ **必须 `refresh: true`**（2026-11-21 真机「筛选键没用」实证）⭐⭐⭐
            //   柴阅的 `exploreKinds` 默认 **refresh: false** ⇒ 命中缓存 ⭐⭐⭐
            //   ⇒ 缓存键 = md5(源URL + exploreUrl **文本**) ⇒ **站方变量变了键也不变** ⭐⭐⭐
            //   ⇒ ⇒ 筛选后重跑分类 ⇒ 拿回**旧平台的 URL** ⇒ 列表还是旧平台的 ⇒ **筛选无效** ⭐⭐⭐
            //   ⇒ 而 NovelHub 的分类 URL 是**求值出来的**（含平台参数）⇒ 必须重算 ⭐⭐⭐
            //   ⇒ ⚠️ UI 侧已有 `kindsLoaded` 短路 ⇒ 真正需要重算的时刻才调到这里 ⇒ 代价可接受 ⭐⭐⭐
            let kinds = try await web.exploreKinds(refresh: true)
            let norm = ChaiyueKindsAdapter.normalize(kinds)
            var out: [String: Any] = ["kinds": norm.kinds, "filters": norm.filters, "__titles": norm.titles]
            // ⭐⭐⭐⭐⭐ **诊断：筛选栏到底是「站方没给」还是「适配层丢了」**（2026-11-21 真机「光遇源没有筛选」实证）⭐⭐⭐
            //   ⇒ 柴阅返回的原始 kinds 里【有没有 type != "url" 的项】⇒ 这是**决定性事实**⭐⭐⭐
            //     · **有** ⇒ 站方给了 ⇒ 若 filters 为空 ⇒ **适配层/解码**的问题（宿主或引擎侧）⭐⭐⭐
            //     · **没有** ⇒ 站方**压根没返回筛选栏** ⇒ **书源侧**（站方的 exploreUrl 就没输出筛选）⭐⭐⭐
            var byType: [String: Int] = [:]
            for k in kinds {
                let t = k.type ?? "url"
                byType[t] = (byType[t] ?? 0) + 1
            }
            // ⚠️ **逐项取，别把 `?? 0` 连写**（Swift 会把整个表达式当成一个 `Int?` ⇒ 编译错）⭐⭐⭐
            let nSelect = byType["select"] ?? 0
            let nToggle = byType["toggle"] ?? 0
            let nButton = byType["button"] ?? 0
            let rawFilterCount = nSelect + nToggle + nButton
            var diag: [String: String] = [:]
            diag["分类总数"] = "\(kinds.count)"
            diag["筛选项总数(引擎原始)"] = "\(rawFilterCount)"
            diag["类型分布"] = byType.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: " ")
            diag["适配后分类数"] = "\(norm.kinds.count)"
            diag["适配后筛选数"] = "\(norm.filters.count)"
            if norm.filters.count > 0 {
                diag["判定"] = "正常（有筛选栏）"
            } else if rawFilterCount > 0 {
                diag["判定"] = "★ 引擎返回了筛选项，但适配层丢了 ⇒ 宿主/引擎侧"
            } else {
                diag["判定"] = "★ 引擎没返回任何筛选项 ⇒ 站方（书源侧）没输出筛选栏"
            }
            out["__diag"] = diag
            let summary = diag.map { "\($0.key)=\($0.value)" }.joined(separator: " · ")
            engineLog("[exploreKinds] \(summary)")
            return out

        case "explore":
            let kindUrl = (payload["kindUrl"] as? String) ?? ""
            let page = (payload["page"] as? Int) ?? 1
            // ⭐⭐⭐⭐⭐ **用【诊断版】**（2026-11-21 真机「书单 0 本」定责实证）⭐⭐⭐
            //   ⇒ 一次请求 ⇒ 同时拿到「书单」与「站方状态/字节/规则是否命中」⭐⭐⭐
            //   ⇒ **分得清是站方没数据、还是规则没匹配上、还是 URL 错了** ⭐⭐⭐
            //   ⇒ 没有它就只能说「0 本」⇒ **定不了责**（书源问题 vs 引擎问题）⭐⭐⭐
            var (books, diag) = try await web.exploreBookWithDiagnostics(url: kindUrl, page: page)
            // ⭐⭐⭐⭐⭐ **失败自愈：复位线路并重试一次**（2026-11-22 真机「还是一样」实证）⭐⭐⭐
            //
            //   真机证据：分类能出来（站方 exploreUrl 是 @js: 薄壳 ⇒ 求值成功）⇒ 但书单 0 本 ⭐⭐⭐
            //   ⇒ 诊断里 **最终URL 变成了中转服**（`https://223.92.13.148/?parameter=…`）⭐⭐⭐
            //     而站方主站（`abandon.yyc2mhau.cc`）**是好的**（实测 200 / 187KB / 200 张卡）⭐⭐⭐
            //   ⇒ **根因：书源变量里的「线路」指向了一条已挂/返回加密载荷的线路**⭐⭐⭐
            //     （用户点过「一键从发布页获取线路」⇒ 站方测速写进去的）⭐⭐⭐
            //
            //   ⇒ **通用修法**：explore 0 本 ⇒ **清掉线路变量** ⇒ 站方回落**默认主站** ⇒ **重试一次** ⭐⭐⭐
            //     ⇒ 对**任何**「站方有线路数组」的源都成立（大灰狼的 8 条线路同理）⭐⭐⭐
            //   ⇒ ⚠️ **重试仍失败 ⇒ 把线路恢复原值**（不把 App 留在更差的状态）⭐⭐⭐
            // ⚠️⚠️ **不限定「响应字节≠0」**（2026-11-22 实证）⭐⭐⭐
            //   ⇒ 坏线路是**连不上**（HTTP 000 ⇒ 0 字节）⇒ 若限定「有内容」则**自愈永不触发** ⭐⭐⭐
            //   ⇒ 「站方真没数据」也是 0 字节 ⇒ 区分不了 ⇒ ⇒ **一律自愈一次**
            //     （重试仍失败就恢复原线路 ⇒ 不把 App 留在更差的状态）⭐⭐⭐
            if books.isEmpty {
                let saved = ChaiyueRuntime.takeLineBackup(for: parsed.bookSourceUrl)
                if ChaiyueRuntime.resetLineVars(for: parsed.bookSourceUrl) {
                    engineLog("[explore] 0 本 ⇒ 复位线路变量后重试（站方回落默认主站）")
                    let retry = try await web.exploreBookWithDiagnostics(url: kindUrl, page: page)
                    if retry.0.isEmpty {
                        // ⚠️ 重试也不行 ⇒ 恢复原线路（别把 App 留在更差的状态）⭐⭐⭐
                        ChaiyueRuntime.restoreLineBackup(saved, for: parsed.bookSourceUrl)
                        engineLog("[explore] 复位后仍 0 本 ⇒ 恢复原线路")
                    } else {
                        books = retry.0
                        diag = retry.1
                        diag["自愈"] = "复位线路后成功"
                        engineLog("[explore] 复位线路后拿到 \(books.count) 本 ✅")
                    }
                }
            }
            let items: [[String: Any]] = books.map { bookListItem($0) }
            var out: [String: Any] = ["books": items, "total": books.count, "nextUrl": ""]
            takeSource(&diag, kind: "discover")   // ⭐ build 1064：原始响应 → 「发现页源码」
            out["__diag"] = diag
            // ⭐⭐⭐ **诊断也进引擎日志**（用户能直接看到「谁的问题」）⭐⭐⭐
            if books.isEmpty {
                let summary = diag.map { "\($0.key)=\($0.value)" }.joined(separator: " · ")
                engineLog("[explore] 0 本 ⇒ \(summary)")
            }
            return out

        case "bookInfo":
            // ⭐ 诊断版（2026-12-25 用户：「还有详情页」）：解析不出东西时把状态码/字节/规则首段/判定一起带回去
            let info = try await web.getBookInfoWithDiagnostics(book(from: payload))
            var diag = info.diag
            takeSource(&diag, kind: "detail")   // ⭐ build 1064：原始响应 → 「详情页源码」
            if info.book.name.isEmpty {
                let summary = diag.map { "\($0.key)=\($0.value)" }.joined(separator: " · ")
                engineLog("[bookInfo] 书名空 ⇒ \(summary)")
            }
            return ["book": bookPayload(info.book), "__diag": diag]

        case "toc":
            let b = book(from: payload)
            // ⭐ 诊断版（2026-12-25）：0 章时把状态码 / 响应字节 / 规则是否命中 / 判定 一起带回去
            let result = try await web.getChapterListWithDiagnostics(b)
            let list: [[String: Any]] = result.chapters.map { c -> [String: Any] in
                var item: [String: Any] = [:]
                item["url"] = c.url
                item["title"] = c.title
                item["index"] = c.index
                item["isVolume"] = c.isVolume
                item["isVip"] = c.isVip
                item["isPay"] = c.isPay
                // ⚠️ 柴阅的 `BookChapter` 没有 `updateTime` ⇒ 输出空串（UI 键名不变）⭐⭐⭐
                item["updateTime"] = ""
                item["tag"] = c.tag ?? ""
                return item
            }
            // ⭐⭐⭐⭐⭐ **【新增】目录脚本写的书级形态**（2026-11-26 · 漫画 B 路）⭐⭐⭐⭐⭐
            //   柴阅的 `ChapterStore.saveBookType` 的注释写着：「**目录脚本写入的 `book.type`**
            //   （听书、漫画、短剧），随目录缓存，目录走缓存时据此还原」⭐⭐⭐
            //   ⇒ **形态还有第二路**：聚合站方在**目录脚本**里按设备写 `book.type`（iOS 2=图片）⭐⭐⭐
            //   ⇒ 之前这个值在引擎→宿主这一层**被丢了** ⇒ 宿主判不出漫画 ⇒ 打不开 ⭐⭐⭐
            //   ⇒ 这里把它带出来（`result.book.type` 在目录解析后就是最终值）⭐⭐⭐
            var diag = result.diag
            takeSource(&diag, kind: "toc")   // ⭐ build 1064：原始响应 → 「目录页源码」
            if result.chapters.isEmpty {
                let summary = diag.map { "\($0.key)=\($0.value)" }.joined(separator: " · ")
                engineLog("[toc] 0 章 ⇒ \(summary)")
            }
            return ["chapters": list, "rawCount": result.chapters.count,
                    "bookName": result.book.name, "bookType": result.book.type,
                    "__diag": diag]

        case "content":
            let ch = chapter(from: payload)
            // ⭐ 诊断版（2026-12-25）：正文为空时把状态码 / 响应字节 / 规则是否命中 / 判定 带回去
            let result = try await web.getContentWithDiagnostics(book(from: payload), chapter: ch)
            var diag = result.diag
            takeSource(&diag, kind: "content")   // ⭐ build 1064：原始响应 → 「正文页源码」
            if result.content.isEmpty {
                let summary = diag.map { "\($0.key)=\($0.value)" }.joined(separator: " · ")
                engineLog("[content] 0 字 ⇒ \(summary)")
            }
            return ["title": result.chapter.title, "content": result.content, "nextUrl": "",
                    "__diag": diag]

        case "filterAction":
            // ⭐⭐⭐ **筛选栏动作**（站方 `source.put(...)` 写回变量 ⇒ 柴阅自己落盘）⭐⭐⭐
            let action = (payload["action"] as? String) ?? ""
            guard !action.isEmpty else {
                return ["ok": false, "error": "没有筛选动作", "msgs": []]
            }
            let infoMap = (payload["infoMap"] as? [String: String]) ?? [:]
            do {
                try await web.runExploreAction(action, infoMap: infoMap)
                return ["ok": true, "msgs": []]
            } catch {
                return ["ok": false, "error": String(describing: error), "msgs": []]
            }

        case "sourceHosts":
            // ⭐⭐⭐⭐⭐ **站方的全部线路**（jsLib 里的 hosts 数组）—— 2026-11-30 补回 ⭐⭐⭐⭐⭐
            //
            // ⚠️⚠️⚠️ **为什么这个 op 之前是坏的**（真机自检面板实锤）⭐⭐⭐⭐⭐
            //   柴阅**没有** `sourceHosts` 这个 op ⇒ 宿主一调就报「新引擎不支持「sourceHosts」这个操作」⭐⭐⭐
            //   ⇒ 而 `try?` 把错误吞了 ⇒ hosts = [] ⇒ **三处功能静默残废**（2026-11-30 实查）⭐⭐⭐
            //     ① `autoPickFastestLineImpl`（自动挑最快线路）⇒ 不挑
            //     ② `ensureFastLine`（确保用快线路 · 30 分钟缓存）⇒ 不换
            //     ③ 登录面板里的「选线路」⇒ 选不了
            //   ⇒ 后果：**站方变量里那条线路挂了，用户没法自救**（换不了线路）⭐⭐⭐
            //
            // ⭐⭐⭐ **为什么现在能做**（不是硬编码线路）⭐⭐⭐⭐⭐
            //   柴阅有**公开 API** `web.evalJS(_:)`（`ChaiyueEngine/Engine/WebBook.swift`）
            //   ⇒ 而 `JSRuntime.evalValue` **先加载 jsLib 再执行脚本**（`JSRuntime.swift`）
            //   ⇒ ⇒ 跑一次就能读到站方 jsLib 里的**全局线路量** ⭐⭐⭐
            //   ⇒ 线路的**名字各家不一样**（UAA = `hosts` 数组；书山 = `getHosts()` 函数）
            //   ⇒ ⇒ 所以这段 JS 要**两种形态都试**（变量 + 函数）⭐⭐⭐
            let raw = try await web.evalJS(Self.sourceHostsScript)
            let list = (raw as? String).flatMap { s -> [String]? in
                guard let data = s.data(using: .utf8) else { return nil }
                return (try? JSONSerialization.jsonObject(with: data)) as? [String]
            } ?? []
            return ["hosts": list]

        case "loginViewNames":
            // ⭐⭐⭐⭐⭐ **批量求值登录项的 `viewName` 表达式**（2026-11-21 真机实证）⭐⭐⭐
            //   ⇒ 有些书源把「人话标题」放在 `viewName`（**表达式**，如 `jmModeLabel('漫画')`）⭐⭐⭐
            //   ⇒ 而 `name` 是**技术名**（`jmModeN`）⇒ ⇒ 面板显示技术名 ⇒
            //     ⇒ **用户看到的是「没有小说 / 漫画 / 视频 这些按钮」**（其实有，只是认不出）⭐⭐⭐
            //   ⇒ **一次求值一批**（不是逐条 ⇒ 十几条按钮不会跑十几秒）⭐⭐⭐
            //   ⚠️ **静态 loginUi 的行也得走这里** ⇒ 因为柴阅对静态源只返回预设行 ⇒
            //     ⇒ 静态行由宿主自己解析 ⇒ 但 `viewName` 仍需引擎求值 ⭐⭐⭐
            let exprs = (payload["expressions"] as? [String]) ?? []
            let names = await resolveViewNames(exprs, web: web)
            // ⭐⭐⭐ **诊断**（2026-11-22 真机：表达式类按钮名没生效 ⇒ 查不出来）⭐⭐⭐
            let nonEmpty = names.filter { !$0.isEmpty }.count
            engineLog("[登录] viewName 求值：入参 \(exprs.count) 条 → 回 \(names.count) 条（非空 \(nonEmpty)）")
            if nonEmpty == 0 && !exprs.isEmpty {
                engineLog("[登录] viewName 全部求空 ⇒ 宿主没走到求值，或引擎求值失败（看引擎日志）")
            }
            return ["names": names]

        case "loginRows":
            // ⭐⭐⭐⭐⭐ **登录表单行 = 柴阅的 `resolveLoginRows`**（2026-11-21 真机「登录界面没按钮」实证）⭐⭐⭐
            //   ⇒ 站方的 `loginUi` 常常是 **`@js:` / `<js>` 薄壳**（正文在 jsLib 里）⭐⭐⭐
            //   ⇒ 轻阅自己解析只能吃**静态 JSON** ⇒ 解析失败 ⇒ **面板空白、一个按钮都没有** ⭐⭐⭐
            //   ⇒ 柴阅的 `resolveLoginRows` 会**先跑 `loginJs`、再求值 `loginUi`** ⇒ 行拿得到 ⭐⭐⭐
            //   ⇒ `result` 绑的是**已保存的登录信息**（柴阅的 `userInfo_` 槽 ⇒ 经我们的 store 转换）⭐⭐⭐
            let rows = try await web.resolveLoginRows()
            // ⭐⭐⭐⭐⭐ **显示名：优先用 `viewName`（人话名）**（2026-11-21 真机实证）⭐⭐⭐
            //   ⇒ 有些书源把标题放在 `viewName`（**表达式**，如 `jmModeLabel('漫画')`），
            //     而 `name` 是**技术名**（`jmModeN`）⇒ ⇒ 直接显示 `name` ⇒ **用户看不到「小说/漫画/视频」** ⭐⭐⭐
            //   ⇒ 这里把**所有 viewName 拼成一个数组表达式，一次求值**（一次调用 ⇒ 不慢）⭐⭐⭐
            //   ⇒ 动态回填也保住（测速把 ms 写进变量 ⇒ 重新拉一次就更新）⭐⭐⭐
            let displayNames = await resolveViewNames(rows.map { $0.viewName ?? "" }, web: web)
            return ["rows": rows.map { row in
                let idx = rows.firstIndex(of: row) ?? 0
                let disp = idx < displayNames.count ? displayNames[idx] : ""
                return ["name": row.name,
                        "displayName": (disp.isEmpty ? row.name : disp),
                        "type": row.type.rawValue,
                        "action": row.action ?? "",
                        "chars": row.chars ?? [],
                        "default": row.defaultValue ?? ""]
            }]

        case "loginSubmit":
            // ⭐⭐⭐⭐⭐ **主「登录」按钮**（2026-11-22 移植柴阅的登录面板实证）⭐⭐⭐
            //   ⇒ 柴阅的登录面板有**三种动作**，轻阅之前只实现了第一种 ⭐⭐⭐
            //     ① 行按钮   ⇒ `runLoginAction`（跑 `loginJs + action`）⇒ 轻阅已有 ✔
            //     ② **「登录」主按钮** ⇒ `webBook.login(formData:)` ⇒ **跑站方 `loginUrl` + `login()`** ⭐⭐⭐
            //        ⇒ **这才是「点进去直接进网站」的流程**（站方 loginUrl 里通常就是打开登录页）⭐⭐⭐
            //     ③ **「退出登录」** ⇒ 跑行里 action 含 `logout` 的那个 ⭐⭐⭐
            //   ⇒ 缺 ② ⇒ 有些书源的登录**点进去什么都不发生**（站方的登录脚本压根没跑）⭐⭐⭐
            let formData = (payload["formValues"] as? [String: String]) ?? [:]
            _ = ToastCollector.drain()
            do {
                try await web.login(formData: formData)
                return Self.loginResult(ok: true)
            } catch {
                return Self.loginResult(ok: false, error: String(describing: error))
            }

        case "loginRun":
            // ⭐⭐⭐⭐⭐ **没有登录界面（loginUi 为空）的源：跑站方登录脚本**（2026-12-04 用户实证）⭐⭐⭐⭐⭐
            //   ⇒ 柴阅的 `login(formData:)` 在 formData 为空时**直接 return**（还清 loginInfo）
            //   ⇒ 「登录 = 打开网页」的源点主登录**什么都不发生** ⇒ 这里走 `runLoginScript()`
            //   ⚠️ 只用于 **loginUrl 是 JS** 的源；纯 URL 由宿主直接开浏览器（当 JS 跑会语法错）
            _ = ToastCollector.drain()
            do {
                try await web.runLoginScript()
                return Self.loginResult(ok: true)
            } catch {
                return Self.loginResult(ok: false, error: String(describing: error))
            }

        case "loginLogout":
            // ⭐⭐⭐⭐⭐ **「退出登录」**（柴阅同款：找行里 action 含 `logout` 的那个）⭐⭐⭐
            //   ⇒ 判据照抄柴阅：`rows.first { $0.type == .button && ($0.action ?? "").contains("logout") }` ⭐⭐⭐
            let rows = try await web.resolveLoginRows()
            let logout = rows.first { $0.type == .button && ($0.action ?? "").contains("logout") }?.action
            guard let logout, !logout.isEmpty else {
                return ["ok": false, "error": "这个书源没有「退出登录」按钮", "msgs": []]
            }
            let saved = web.savedLoginInfo
            _ = ToastCollector.drain()
            do {
                try await web.runLoginAction(logout, formData: saved)
                return Self.loginResult(ok: true)
            } catch {
                return Self.loginResult(ok: false, error: String(describing: error))
            }

        case "login":
            // ⭐⭐⭐ **登录动作**（柴阅的 `runLoginAction` 会自己把表单值写进 `loginInfo`）⭐⭐⭐
            //   ⇒ **不再需要**宿主手工灌 `sourceVars["loginInfo"]`（build300 那套）⭐⭐⭐
            let action = (payload["action"] as? String) ?? ""
            guard !action.isEmpty else {
                return ["ok": false, "error": "没有登录动作", "msgs": []]
            }
            let formValues = (payload["formValues"] as? [String: String]) ?? [:]
            // ⭐⭐⭐ toast 是**全局**的 ⇒ 先清上一轮残留，再跑，跑完收回来 ⭐⭐⭐
            _ = ToastCollector.drain()
            do {
                try await web.runLoginAction(action, formData: formValues)
                return Self.loginResult(ok: true)
            } catch {
                return Self.loginResult(ok: false, error: String(describing: error))
            }

        case "loginProbe":
            // ⭐⭐⭐ **登录态探测**：跑站方的 `loginCheckJs`（不报错 = 登录态正常）⭐⭐⭐
            let js = parsed.loginCheckJs ?? ""
            if js.isEmpty {
                return ["ok": false, "error": "书源没有 loginCheckJs", "msgs": []]
            }
            // ⭐⭐⭐⭐⭐ **先把上一轮残留的 toast 清掉**（toast 是全局的）⭐⭐⭐⭐⭐
            _ = ToastCollector.drain()
            do {
                _ = try await web.evalJS(js)
                // ⭐⭐⭐⭐⭐ **站方原文**（站方只用 java.toast 报登录结果）⇒ 取回来 ⭐⭐⭐⭐⭐
                let msgs = ToastCollector.drain()
                return ["ok": true, "msgs": msgs]
            } catch {
                let msgs = ToastCollector.drain()
                return ["ok": false, "error": String(describing: error), "msgs": msgs]
            }

        case "ruleCompare":
            // ⭐⭐⭐⭐⭐ **新旧规则对拍**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
            let cmpURL = (payload["url"] as? String) ?? ""
            let ruleA = (payload["ruleA"] as? String) ?? ""
            let ruleB = (payload["ruleB"] as? String) ?? ""
            guard !cmpURL.isEmpty, !ruleA.isEmpty, !ruleB.isEmpty else { return ["ok": false, "error": "URL / 旧规则 / 新规则 都要填"] }
            do {
                let r = try await LegadoEngineHost.RuleDebug.compare(url: cmpURL, ruleA: ruleA, ruleB: ruleB,
                                                                   source: parsed, environment: env)
                return ["ok": true,
                        "countA": String(r.countA), "countB": String(r.countB),
                        "samplesA": r.samplesA, "samplesB": r.samplesB,
                        "same": r.same,
                        "errorA": r.errorA ?? "", "errorB": r.errorB ?? ""]
            } catch {
                return ["ok": false, "error": String(describing: error)]
            }

        case "ruleEvalBody":
            // ⭐⭐⭐⭐⭐ **离线回放**（拿抓包快照的 body 跑规则，不联网）⭐⭐⭐⭐⭐
            let ebody = (payload["body"] as? String) ?? ""
            let ebase = (payload["baseUrl"] as? String) ?? ""
            let erule = (payload["rule"] as? String) ?? ""
            guard !erule.isEmpty else { return ["ok": false, "error": "规则是空的"] }
            do {
                let r = try await LegadoEngineHost.RuleDebug.evalRule(body: ebody, baseUrl: ebase, rule: erule,
                                                                     source: parsed, environment: env)
                return ["ok": true, "count": String(r.count), "samples": r.samples, "error": r.error ?? ""]
            } catch {
                return ["ok": false, "error": String(describing: error)]
            }

        case "jsEval":
            // ⭐⭐⭐⭐⭐ **内置 JS Console**（2026-12-25 用户：「内置 jsconsole」）⭐⭐⭐⭐⭐
            //   ⇒ 用这个书源的上下文真跑 JS（java / source / cookie / cache / jsLib 都能用）
            let jsCode = (payload["script"] as? String) ?? ""
            guard !jsCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return ["ok": false, "error": "脚本是空的"]
            }
            do {
                let r = try await LegadoEngineHost.RuleDebug.evalJS(script: jsCode, source: parsed, environment: env)
                return ["ok": r.ok, "output": r.output, "error": r.error, "ms": String(r.ms)]
            } catch {
                return ["ok": false, "error": String(describing: error)]
            }

        case "ruleFetch":
            // ⭐⭐⭐⭐⭐ **只抓页面**（AI 书源生成器：把页面 HTML 喂给 AI 让它写规则）⭐⭐⭐⭐⭐
            let fetchURL = (payload["url"] as? String) ?? ""
            guard !fetchURL.isEmpty else { return ["ok": false, "error": "没填 URL"] }
            do {
                let r = try await LegadoEngineHost.RuleDebug.fetch(url: fetchURL, source: parsed, environment: env)
                return ["ok": true,
                        "请求URL": r.requestedURL,
                        "最终URL": r.finalURL,
                        "状态码": String(r.statusCode),
                        "响应字节": String(r.bytes),
                        "body": r.body]
            } catch {
                return ["ok": false, "error": String(describing: error)]
            }

        case "ruleDebug":
            // ⭐⭐⭐⭐⭐ **规则调试器**（2026-12-25 用户：「手机端规则调试器也做」）⭐⭐⭐⭐⭐
            //   ⇒ 用这个源的 header/cookie/jsLib 真发一次请求，再把规则跑在响应上
            //   ⇒ 返回：命中条数 / 命中样本 / 状态码 / 字节 / 报错（给用户看懂「规则为什么没命中」）
            let dbgURL = (payload["url"] as? String) ?? ""
            let dbgRule = (payload["rule"] as? String) ?? ""
            guard !dbgURL.isEmpty else { return ["ok": false, "error": "没填 URL"] }
            guard !dbgRule.isEmpty else { return ["ok": false, "error": "没填规则"] }
            do {
                let r = try await LegadoEngineHost.RuleDebug.debug(url: dbgURL, rule: dbgRule,
                                                                 source: parsed, environment: env)
                return ["ok": true,
                        "请求URL": r.requestedURL,
                        "最终URL": r.finalURL,
                        "状态码": String(r.statusCode),
                        "响应字节": String(r.bytes),
                        "命中条数": String(r.count),
                        "命中样本": r.samples,
                        "错误": r.error ?? "",
                        "body": r.body]
            } catch {
                return ["ok": false, "error": String(describing: error)]
            }

        case "explain", "explainToc":
            // ⭐⭐⭐ **诊断 op**：发一次请求，把 URL/状态/字节报出来 ⭐⭐⭐
            let ruleUrl = (payload["tocUrl"] as? String) ?? (payload["kindUrl"] as? String)
                ?? (payload["bookUrl"] as? String) ?? ""
            do {
                let info = try await LegadoEngineHost.Diagnostics.probe(url: ruleUrl, source: parsed, environment: env)
                var out: [String: Any] = info
                out["说明"] = "诊断走流光引擎"
                return out
            } catch {
                return ["请求URL": ruleUrl, "错误": String(describing: error)]
            }

        default:
            // ⚠️ **不认识就明确报错**（不静默返回空 ⇒ 不假成功）⭐⭐⭐
            throw ServiceError.engineFailed("新引擎不支持「\(op)」这个操作")
        }
    }

    // MARK: - ⭐⭐⭐ 显示名求值（`viewName`）

    /// ⭐⭐⭐⭐⭐ **批量求值登录项的 `viewName`**（2026-11-21 真机实证）⭐⭐⭐
    ///
    /// ⚠️⚠️ **为什么要它**：有些书源把「人话标题」放在 `viewName`（**表达式**），
    ///   而 `name` 是技术名（`jmModeN` / `jmLine3`）⇒ ⇒ 面板显示技术名 ⇒
    ///   ⇒ **用户看到「没有小说 / 漫画 / 视频这些按钮」**（其实有，只是认不出）⭐⭐⭐
    ///
    /// ⭐⭐⭐ **为什么批量一次求值**（而不是逐条）：
    ///   逐条 = N 次会话创建（N 个按钮 ⇒ 十几秒）⇒ ⇒ **拼成一个数组表达式 ⇒ 一次求值** ⭐⭐⭐
    ///
    /// ⚠️ 求值失败（表达式依赖不存在的东西）⇒ **回落 `name`** ⇒ 不影响其它项 ⭐⭐⭐
    private static func resolveViewNames(_ exprs: [String],
                                         web: LegadoEngineHost.WebBook) async -> [String] {
        // ⭐⭐⭐⭐⭐ **字面量直接剥壳用，【只有表达式】才求值**（2026-11-21 真机实证）⭐⭐⭐
        //   ⇒ 站方的 viewName 有两种形态：⭐⭐⭐
        //     · **字面量**：`'🌐 发布页地址（可改）'` ⇒ 剥掉引号就是显示名（**不需要引擎**）⭐⭐⭐
        //     · **表达式**：`jmModeLabel('漫画')` ⇒ 需要引擎求值（要 jsLib 在作用域里）⭐⭐⭐
        //   ⇒ ⚠️ **字面量的那几条不该被求值拖累** ⇒ 否则「发布页 / 取线路 / 测速」三个按钮
        //     也会因为求值失败而没名字 ⇒ 用户看到技术名 ⭐⭐⭐
        var out = [String](repeating: "", count: exprs.count)
        var evalIdx: [Int] = []
        var evalExprs: [String] = []
        for (i, e) in exprs.enumerated() {
            guard !e.isEmpty else { continue }
            if let lit = Self.literalValue(e) { out[i] = lit; continue }
            evalIdx.append(i)
            evalExprs.append(e)
        }
        guard !evalExprs.isEmpty else { return out }
        let resolved = await resolveViewNameExprs(evalExprs, web: web)
        for (k, idx) in evalIdx.enumerated() where k < resolved.count { out[idx] = resolved[k] }
        return out
    }

    /// ⭐⭐⭐ **把一段表达式转成 JS 字符串字面量**（含转义）⭐⭐⭐
    static func jsStringLiteral(_ raw: String) -> String {
        let q = String(UnicodeScalar(34))            // 一个双引号字符
        if raw.isEmpty { return q + q }
        let escaped = raw
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: q, with: "\\" + q)
        return q + escaped + q
    }

    /// ⭐⭐⭐ **剥掉 JS 字符串字面量的外层引号**（`'...'` / `"..."` ⇒ 内容）⭐⭐⭐
    ///
    /// ⚠️ 站方常写成 `"'🌐 发布页地址（可改）'"`（外层双引号 + 内层单引号）⇒ ⇒ **递归剥一层** ⭐⭐⭐
    static func literalValue(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var depth = 0
        while depth < 2, s.count >= 2 {
            let first = s.first!, last = s.last!
            guard (first == "\'" && last == "\'") || (first == "\"" && last == "\"") else { break }
            s = String(s.dropFirst().dropLast())
            depth += 1
        }
        // ⚠️ 剥完仍含引号/括号 ⇒ 说明是表达式 ⇒ 不是字面量 ⭐⭐⭐
        if s.contains("(") || s.contains(")") { return nil }
        return s
    }

    /// ⭐⭐⭐ **真正去引擎里求值一批表达式** ⭐⭐⭐
    private static func resolveViewNameExprs(_ exprs: [String],
                                              web: LegadoEngineHost.WebBook) async -> [String] {
        guard exprs.contains(where: { !$0.isEmpty }) else { return [] }
        let empty = String(UnicodeScalar(34))            // 一个双引号字符（避免转义地狱）
        // ⭐⭐⭐⭐⭐ **必须自己 JSON.stringify，并给每条包 try/catch**（2026-11-21 CI 实证）⭐⭐⭐
        //   ⇒ 柴阅的 `evalJS` 返回 `AnalyzeUrl.stringify(值)` ⇒ 对**数组**不是 JSON 数组文本 ⭐⭐⭐
        //     ⇒ 直接解 `[String]` 会失败（CI 报「viewName 批量求值结果解不开」）⭐⭐⭐
        //   ⇒ 正解：**在 JS 里自己 `JSON.stringify`**，并且**每条用 try/catch 包住**
        //     （一条表达式炸了不能拖垮整批 ⇒ 它的显示名回落空 ⇒ 面板回落技术名）⭐⭐⭐
        // ⭐⭐⭐⭐⭐ **每个表达式要转成【JS 字符串字面量】再 eval**（2026-11-21 CI 实证）⭐⭐⭐
        //   ⚠️⚠️ **踩过的坑**：直接在数组里放**裸表达式** ⇒ 数组**构造时**就求值 ⇒
        //     一条抛错 ⇒ **整批炸** ⇒ 全部返回空 ⇒ 按钮名全没了 ⭐⭐⭐
        //   ⇒ 正解：数组里放**字符串** ⇒ `eval(x)` 才逐条求值 ⇒ 一条炸不影响其它 ⭐⭐⭐
        let list = exprs.map { Self.jsStringLiteral($0) }.joined(separator: ",")
        let js = "JSON.stringify([\(list)].map(function(x){try{return eval(x);}catch(e){return '';}})"
        // ⚠️ Swift 5.9+ 的 `try?` **已摊平** optional ⇒ `raw` 直接是 `String` ⭐⭐⭐
        guard let raw = try? await web.evalJS(js),
              let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return list
    }

    // MARK: - 形状对齐（App 侧的契约 —— **UI 不改 ⇒ 键名一字不改**）

    /// ⭐ build 1064（搬 Leaflow 的诊断）：把诊断里的 `__源文`（原始响应正文）抽到「页源码」面板
    ///   ⇒ diag 文本里不留正文（日志/报告不被大 HTML 淹），原始响应只在诊断菜单「xx页源码」里看
    private static func takeSource(_ diag: inout [String: String], kind: String) {
        guard let body = diag.removeValue(forKey: "__源文"), !body.isEmpty else { return }
        SourcePageCapture.store(kind: kind, url: diag["请求URL"] ?? "",
                                finalURL: diag["最终URL"] ?? diag["请求URL"] ?? "",
                                status: diag["状态码"] ?? "", body: body)
    }

    private static func bookListItem(_ b: LegadoEngineHost.SearchResult) -> [String: Any] {
        [
            "name": b.name,
            "author": b.author,
            "intro": b.intro ?? "",
            "kind": b.kind ?? "",
            // ⚠️ 柴阅的字段叫 `latestChapterTitle`（旧的叫 `lastChapter`）⇒ **输出键名不变** ⭐⭐⭐
            "lastChapter": b.latestChapterTitle ?? "",
            "coverUrl": b.coverUrl ?? "",
            "bookUrl": b.bookUrl,
            "wordCount": b.wordCount ?? "",
            "tocUrl": b.tocUrl,
            "group": b.originName,
            // ⚠️ 柴阅的字段叫 `time`（旧的叫 `updateTime`）⇒ **输出键名不变** ⭐⭐⭐
            "updateTime": String(b.time),
            "origin": b.origin,
        ]
    }

    private static func bookPayload(_ b: LegadoEngineHost.BookModel) -> [String: Any] {
        [
            "name": b.name,
            "author": b.author,
            "intro": b.intro ?? "",
            "kind": b.kind ?? "",
            "group": "",
            "lastChapter": b.latestChapterTitle ?? "",
            "coverUrl": b.coverUrl ?? "",
            "bookUrl": b.bookUrl,
            "tocUrl": b.tocUrl,
            "wordCount": b.wordCount ?? "",
            "updateTime": String(b.latestChapterTime),
            // ⭐⭐⭐⭐⭐ **【新增】内容形态**（2026-11-26 · 漫画阅读器）⭐⭐⭐⭐⭐
            //   站方的目录/正文脚本会读 `book.type`（iOS 2=图片 / Legado 64=图片）来判形态
            //   ⇒ 这个 payload 是**柴阅的书 → 站方** ⇒ 少了 type ⇒ 站方脚本读不到 ⇒ 漫画判定失效 ⭐⭐⭐
            "type": b.type,
        ]
    }

    /// 从 payload 里还原引擎的 `Book`
    private static func book(from payload: [String: Any]) -> LegadoEngineHost.BookModel {
        let raw = (payload["book"] as? [String: Any]) ?? [:]
        var b = LegadoEngineHost.BookModel(bookUrl: (raw["bookUrl"] as? String) ?? (payload["bookUrl"] as? String) ?? "",
                                           origin: (raw["origin"] as? String) ?? "")
        b.originName = (raw["group"] as? String) ?? ""
        b.name = (raw["name"] as? String) ?? ""
        b.author = (raw["author"] as? String) ?? ""
        b.kind = raw["kind"] as? String
        b.intro = raw["intro"] as? String
        b.coverUrl = raw["coverUrl"] as? String
        b.wordCount = raw["wordCount"] as? String
        b.latestChapterTitle = (raw["lastChapter"] as? String) ?? (raw["latestChapterTitle"] as? String)
        b.tocUrl = (payload["tocUrl"] as? String) ?? (raw["tocUrl"] as? String) ?? ""
        b.variable = raw["variable"] as? String
        return b
    }

    /// 从 payload 里还原引擎的 `BookChapter`
    private static func chapter(from payload: [String: Any]) -> LegadoEngineHost.ChapterModel {
        let raw = (payload["chapter"] as? [String: Any]) ?? [:]
        var c = LegadoEngineHost.ChapterModel()
        c.url = (payload["chapterUrl"] as? String) ?? (raw["url"] as? String) ?? ""
        c.title = (raw["title"] as? String) ?? ""
        c.index = (raw["index"] as? Int) ?? 0
        c.isVolume = (raw["isVolume"] as? Bool) ?? false
        c.isVip = (raw["isVip"] as? Bool) ?? false
        c.isPay = (raw["isPay"] as? Bool) ?? false
        // ⚠️ 柴阅的 `BookChapter` **没有 `updateTime` 字段** ⇒ 输出空串（UI 键名不变）⭐⭐⭐
        c.variable = raw["variable"] as? String
        return c
    }

    // MARK: - 书源解析

    /// ⭐⭐⭐ **书源 JSON 优先用 payload 里那份**（宿主注入的字段都在里面）⭐⭐⭐
    ///
    /// ⚠️⚠️ **必须先剔除 `__` 前缀的内部键**（`__variables` / `__variable` / `__loginInfo` …）：
    ///   那是**宿主注入引擎的内部通道**，柴阅的模型不认识 ⇒ 解码前要剥掉 ⭐⭐⭐
    ///   ⇒ ⚠️ **状态不再靠这些键注入**（柴阅自己从 `KeyValueStore` 读）⭐⭐⭐
    ///
    /// ⭐⭐⭐⭐⭐ **同一个源只解码一次**（2026-12-13「平台切换卡死闪退」）⭐⭐⭐⭐⭐
    ///   NovelHub 的源 JSON 有 **1.25MB**（jsLib 就占 1MB）⇒ 旧实现**每个 op** 都
    ///   `JSONSerialization.data` + `JSONDecoder` 一遍 ⇒ 切平台触发并发 op 突发时
    ///   每个 op 几 MB 分配 ⇒ malloc 锁拖住主线程 ⇒ watchdog 杀 App（同 2026-10-24 那次）⭐⭐⭐
    ///   ⇒ 缓存键 = 源 URL + `SourceDictCache` 代数（源导入/覆盖/删除 ⇒ 代数 +1 ⇒ 自动失效）⭐⭐⭐
    ///   ⚠️ payload 里的 `__` 内部键解码前就被剥掉 ⇒ 变量/登录态变化**不影响**缓存正确性 ⭐⭐⭐
    private static func parseSource(_ payload: [String: Any],
                                    fallback: BookSource) throws -> LegadoEngineHost.Source {
        let key = fallback.bookSourceUrl
        let gen = SourceDictCache.generation
        if let hit = cachedParsed(key: key, gen: gen) { return hit }
        if let dict = payload["source"] as? [String: Any] {
            var clean: [String: Any] = [:]
            for (k, v) in dict where !k.hasPrefix("__") { clean[k] = v }
            if JSONSerialization.isValidJSONObject(clean),
               let data = try? JSONSerialization.data(withJSONObject: clean),
               let parsed = try? JSONDecoder().decode(LegadoEngineHost.Source.self, from: data) {
                storeParsed(parsed, key: key, gen: gen)
                return parsed
            }
        }
        // 兜底：用 App 的模型回编
        if let data = try? JSONEncoder().encode(fallback),
           let parsed = try? JSONDecoder().decode(LegadoEngineHost.Source.self, from: data) {
            storeParsed(parsed, key: key, gen: gen)
            return parsed
        }
        throw ServiceError.engineFailed("书源 JSON 解析失败")
    }

    // MARK: - 已解析源缓存（锁只出现在同步函数里 ⇒ Swift 6 安全）

    private static let parsedLock = NSLock()
    private static var parsedCache: [String: (gen: Int, source: LegadoEngineHost.Source)] = [:]

    private static func cachedParsed(key: String, gen: Int) -> LegadoEngineHost.Source? {
        parsedLock.lock(); defer { parsedLock.unlock() }
        guard let hit = parsedCache[key], hit.gen == gen else { return nil }
        return hit.source
    }

    private static func storeParsed(_ source: LegadoEngineHost.Source, key: String, gen: Int) {
        parsedLock.lock(); defer { parsedLock.unlock() }
        parsedCache[key] = (gen, source)
        // 别无限涨（与 SourceDictCache 同款上限）
        if parsedCache.count > 24 {
            for k in parsedCache.keys.sorted().prefix(parsedCache.count / 2) { parsedCache.removeValue(forKey: k) }
        }
    }
}

// ⭐⭐⭐⭐⭐ **引擎日志挂到「引擎日志」面板**（App 启动时挂一次 ⇒ 别处直接用 `engineLog`）⭐⭐⭐
///
/// ⚠️ **为什么要挂**（2026-10-28）：诊断写在 `NSLog` 里 ⇒ **只进设备控制台，用户看不到**
///   ⇒ 真机排查只能靠「让用户去 Xcode 看控制台」⇒ 一轮一条信息 ⇒ 极慢 ⭐⭐⭐
///   ⇒ 挂上面板 ⇒ 用户「复制日志」就有 ⭐⭐⭐
///
/// ⚠️⚠️ **必须 `Task { @MainActor in … }`**：
///   · 引擎回调在**后台线程** ⇒ 面板 `EngineLogPanel` 是 `@MainActor`
///   ⇒ 直接调 `appendLog` ⇒ **后台线程改 @Published 状态** ⇒ UI 更新在后台线程 ⇒ 闪退风险 ⭐⭐⭐
///   ⇒ 切主线程再写 ⭐⭐⭐
enum EngineLogBootstrap {
    static func install() {
        EngineLog.sink = { message in
            Task { @MainActor in EngineLogPanel.shared.appendLog(message) }
        }
    }
}
