import Foundation

// ⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐ **写穿时的合并规则 = 【柴阅语义：站方新值整份写穿】**（2026-12-03 · 用户「只剩门面」）⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **用户真机现象**：「有些书源登录是有了，但是是概率性的，第二次点进去又变回原样了」⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **根因（三段）**：
//   ① 柴阅的 `SourceState.loginInfo` / `.variable` 的 setter **无条件把整份写穿 store** ⭐⭐⭐
//      （`RuleSession.swift`：`cache.put("userInfo_…")` / `cache.put("sourceVariable_…")`）⭐⭐⭐
//   ② 而登录页打开时**同时**在跑好几个 op（取行 / 挑最快线路 / 用户点的站方按钮 / 检测）⭐⭐⭐
//   ③ **先开始的 op 后结束** ⇒ 它写穿的是**它开始时读到的旧快照** ⇒ **盖掉新值** ⭐⭐⭐
//   ⇒ ⇒ **表现正好是「概率性」**（看谁最后写）⭐⭐⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **为什么单独放一个文件**：这段是**纯逻辑**（不碰 UserDefaults / 引擎）⭐⭐⭐⭐⭐
//   ⇒ ⇒ 沙盒里能**单独 swiftc 编 + 真跑** ⇒ ⇒ 门禁可以**真跑**（不是文本匹配）⭐⭐⭐⭐⭐
//   ⇒ ⇒ 也因此它能被【引擎侧按键级增量】那版直接复用 ⭐⭐⭐

/// 写穿合并的纯逻辑
enum SourceStateMerge {

    // MARK: - ⭐⭐⭐⭐⭐ 合并两份 map（引擎回传 vs 本地）⭐⭐⭐⭐⭐
    ///
    /// ⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐ **现行规则 = 柴阅语义**：**站方的新值整份赢**
    ///   · 站方新增的键 ⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐ 采纳
    ///   · 站方改过的键 ⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐ **站方赢**（★ 换令牌 / logout 立刻生效）
    ///   · 本地独有的键 ⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐ **不保留**（★ 整份写穿）
    ///   ⇒ 并发的**旧快照**能盖掉新值 ⇒ 已由 **LoginOpQueue（登录 op 串行）** 解决
    /// ⭐⭐⭐⭐⭐ **合并 = 柴阅语义：站方新值【整份写穿】**（2026-12-03 · 用户「只剩门面」）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 以前这里是「按键级保守合并（本地赢）」⇒ 代价：**站方换令牌 / logout 都不生效**
    ///   ⇒ 可能是「重启后掉登录」的帮凶 ⭐⭐⭐
    /// ⚠️ 现在回归柴阅：`SourceState.variable` / `.loginInfo` 的 setter 本来就是**整份写穿**
    ///   ⇒ 并发导致的「旧快照盖新值」已由 **`LoginOpQueue`（登录 op 串行）** 从根上消掉 ⭐⭐⭐
    static func mergeMapPreservingLocal(local: [String: String],
                                        incoming: [String: String]) -> [String: String] {
        incoming
    }

    /// ⭐⭐⭐⭐⭐ **解成 [String: Any]（保留数组 / 对象原样）**⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️ **不能用 decodeStringMap 来合并站方变量**（2026-12-24 真机实锤）：
    ///   · 它把非字符串值 `String(describing:)` 压成描述串 ⇒ 数组 `["a","b"]` 变成 `"(\n    \"a\",\n…)"`
    ///   · 爱丽丝书屋的站方变量是 `{sourl, lines:[{u,ms}…], urls:[…], tok…}`
    ///     ⇒ 写回一次 `urls/lines` 就成字符串 ⇒ 重启后 `ASW_ul()` 的 `o.lines[0].u` 是 undefined
    ///     ⇒ `ul = "undefined"` ⇒ `ajax("undefined/api/v1/categories")` ⇒ **分类/榜单/标签 全没了** ⭐⭐⭐
    /// ⇒ 合并必须走 `decodeAnyMap`（保留数组/对象原样）⭐⭐⭐
    static func decodeAnyMap(_ raw: String) -> [String: Any] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.hasPrefix("{") else { return [:] }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        return obj
    }

    /// ⭐⭐⭐⭐⭐ **把一段字符串解析成 map**（不是 JSON 对象 ⇒ 返回空）⭐⭐⭐⭐⭐
    static func decodeStringMap(_ raw: String) -> [String: String] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.hasPrefix("{") else { return [:] }
        guard let data = text.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in obj {
            if let s = v as? String { out[k] = s }
            else if v is NSNull { out[k] = "" }
            else { out[k] = String(describing: v) }
        }
        return out
    }

    /// ⭐⭐⭐⭐⭐ **登录信息：合并引擎回传的那份** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️⚠️⚠️ **引擎那份整个是空 ⇒ 【不动本地】**（2026-12-01 真机实证后改判）⭐⭐⭐
    ///   ⇒ 用户报：「UAA 的口令获取，**App 一重启登录口令就没了**」⭐⭐⭐
    ///   ⇒ 而「整份空」有**两种**可能：站方主动清（logout）**或** 引擎那边这次没读到 ⭐⭐⭐
    ///     ⇒ **分不清** ⇒ ⇒ **保守：不动本地**（宁可留着旧的，也别把用户的口令/令牌吃掉）⭐⭐⭐
    ///   ⇒ 代价：站方 `putLoginInfo({})`（**整份**清空）不生效了 ⭐⭐⭐
    ///     ⇒ 但站方**单键置空**（`putLoginInfo({token:""})`）仍会生效 ⭐⭐⭐
    ///       （那是非空 map 里某个键为空 ⇒ 走逐键合并 ⇒ 采纳空值）⭐⭐⭐
    ///   ⇒ **彻底解决要靠【引擎侧按键级增量】**（下一版）⭐⭐⭐
    static func mergeLoginInfo(local: [String: String],
                               incomingJSON: String) -> [String: String]? {
        let incoming = decodeStringMap(incomingJSON)
        // ⚠️ 引擎那份整个是空 ⇒ ⇒ **不动本地**（★ 别把用户的口令/令牌吃掉）⭐⭐⭐
        guard !incoming.isEmpty else { return nil }
        // ⭐⭐⭐⭐⭐⭐⭐⭐⭐⭐ **整份写穿**（柴阅语义）⇒ 站方换令牌 / logout **立刻生效**
        //   ⇒ 以前是「按键级保守合并（本地赢）」⇒ 那套自研语义已随「只剩门面」删掉
        return mergeMapPreservingLocal(local: local, incoming: incoming)
    }

    // MARK: - ⭐⭐⭐⭐⭐ **超长拒收（★ 绝不清空！）与【单项合并】**（2026-12-01 真机实证）⭐⭐⭐⭐⭐
    //
    // ⚠️⚠️⚠️ **用户真机**：「UAA 的口令获取，**app 一重启登录口令就没了**」⭐⭐⭐
    //   ⇒ 根因之一：`setVars` 遇到**超长**内容时**直接把整份清空**（`set("", …)`）⭐⭐⭐
    //     ⇒ 站方那个「📦 一键诊断包」写出一坨超长 JSON ⇒ ⇒ **一次就把令牌/口令全清掉** ⭐⭐⭐
    //     ⇒ 而登录页 `load()` 里还有「变量超长就自动清空」⇒ ⇒ **每次打开登录页都再清一次** ⭐⭐⭐
    //     ⇒ ⇒ 于是表现为「**重启后打开登录页，令牌就没了**」⭐⭐⭐⭐⭐
    //   ⇒ 正解：**超长只拒收这一份新内容，原值原样保留**（★ 宁可内容旧，也别把凭据弄没）⭐⭐⭐
    //
    /// ⭐⭐⭐⭐⭐ **这次写入能不能接受**（超长 ⇒ 不接受 ⇒ **原值保留**）⭐⭐⭐⭐⭐
    static func varsWriteAcceptable(incoming: String, limit: Int) -> Bool {
        incoming.count <= limit
    }

    /// ⭐⭐⭐⭐⭐ **单项合并（读-改-写的纯逻辑部分）** ⭐⭐⭐⭐⭐
    ///   ⇒ 空值 = 删除该项；非空 = 写入该项；**其它项一律保留** ⭐⭐⭐
    static func mergeVarItem(map: [String: String], name: String, value: String) -> [String: String] {
        var m = map
        if value.isEmpty { m.removeValue(forKey: name) } else { m[name] = value }
        return m
    }

    // MARK: - ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **变量合并：超长时【先砍默认表】，用户变量一个都不丢**（2026-12-01 真机实证）⭐⭐⭐⭐⭐⭐⭐⭐⭐
    //
    // ⚠️⚠️⚠️ **用户真机**：「UAA 的口令获取，**app 一重启登录口令就没了**」「**还是一样，重启 app 还是会掉令牌**」⭐⭐⭐
    //
    // ⭐⭐⭐⭐⭐ **根因（第三个机制，也是「概率性」的真正来源）** ⭐⭐⭐⭐⭐
    //   ⇒ 宿主每次 op 灌给引擎的 `__variables` = **用户变量 + 站方默认表** 合并 ⭐⭐⭐
    //     ⇒ 然后 **按【字符串】截断到前 8K**（防「巨量文本撑爆排版」，2026-10-24 加的）⭐⭐⭐
    //   ⇒ **JSON 对象的键顺序是不稳定的** ⇒ 每次重建 JSON 的顺序可能不同 ⭐⭐⭐
    //     ⇒ ⇒ 截断切掉的是**随机的键** ⇒ ⇒ 用户的 `nhUaaToken` **时有时无** ⭐⭐⭐⭐⭐
    //     ⇒ ⇒ 「**概率性**」的真正来源；「重启后」只是因为重启后第一次 op 重建了一次 JSON ⭐⭐⭐
    //
    // ⭐⭐⭐⭐⭐ **解法**：超长时**先砍【站方默认表】**（它可再生：`sourceDefaultVars` 能再取）⭐⭐⭐
    //   ⇒ **用户变量一个都不丢**（令牌/口令/账号都在这儿 ⇒ 不可再生）⭐⭐⭐⭐⭐
    //   ⇒ ⚠️ 用户变量自己就超长 ⇒ 那是异常 ⇒ 才截它（并说明）⭐⭐⭐
    ///
    /// ⭐⭐⭐⭐⭐ **合并「用户变量 + 默认表」，超长时先砍默认表** ⭐⭐⭐⭐⭐
    ///   - Parameters:
    ///     - userJSON: 用户变量（JSON 串）—— **绝不能丢项**
    ///     - defaults: 站方默认表（可再生 ⇒ 超长时优先砍它）
    ///     - limit: 总长度上限
    static func mergeVarsPreservingUser(userJSON: String, defaults: [String: Any], limit: Int) -> String {
        var user: [String: String] = [:]
        if let d = userJSON.data(using: .utf8),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in o { user[k] = v is String ? (v as! String) : String(describing: v) }
        }
        var merged: [String: Any] = defaults
        for (k, v) in user { merged[k] = v }
        var s = encodeMap(merged)
        // ⚠️ 超长 ⇒ ⇒ **先砍默认表**（按值从长到短删 ⇒ 尽快腾出空间）⭐⭐⭐
        //   ⇒ 默认表可再生 ⇒ 砍它零损失；用户变量不可再生 ⇒ 必须全保 ⭐⭐⭐
        if s.count > limit {
            var extra = defaults.keys.sorted { lhs, rhs in
                let a = String(describing: defaults[lhs] ?? "").count
                let b = String(describing: defaults[rhs] ?? "").count
                return a > b
            }
            while s.count > limit, let k = extra.first {
                extra.removeFirst()
                merged.removeValue(forKey: k)
                s = encodeMap(merged)
            }
            // ⚠️ 默认表砍完还超长 ⇒ ⇒ **用户变量自己超长**（异常）⇒ 才截它 ⭐⭐⭐
            if s.count > limit {
                var onlyUser = user.mapValues { $0 as Any }
                var us = encodeMap(onlyUser)
                if us.count > limit {
                    // 保「像凭据」的键优先（token/口令/uid/cookie…）⭐⭐⭐
                    let credKeys = ["token", "Token", "TOKEN", "cookie", "Cookie", "session", "sessionid",
                                     "qhToken", "qttoken", "auth", "Authorization", "pwd", "password",
                                     "口令", "密钥", "uid", "account", "id"]
                    var keep = Set<String>()
                    for (k, v) in onlyUser {
                        if credKeys.contains(where: { k.contains($0) }) { keep.insert(k) }
                    }
                    var dropped: [String] = []
                    for k in onlyUser.keys.sorted() where !keep.contains(k) {
                        onlyUser.removeValue(forKey: k)
                        dropped.append(k)
                        us = encodeMap(onlyUser)
                        if us.count <= limit { break }
                    }
                    _ = dropped
                }
                s = us
            }
        }
        return s
    }

    /// 把 map 编码成 JSON 串（稳定排序 ⇒ 同样内容 ⇒ 同样串）
    static func encodeMap(_ map: [String: Any]) -> String {
        let obj = map.mapValues { $0 as Any }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
              let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s
    }
    /// ⭐⭐⭐⭐⭐ **站方变量：合并引擎回传的那份** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 站方变量是**一整串**，有两种形态：⭐⭐⭐
    ///   · **map 形态**（JSON 对象）⇒ 按键合并 ⭐⭐⭐
    ///   · **凭据形态**（纯 token 串）⇒ 没法按键合 ⇒ **整份覆盖**（站方独占写这一格）⭐⭐⭐
    /// ⇒ 返回 `nil` = 「照旧整份写」（调用方决定是覆盖还是清空）⭐⭐⭐
    static func mergeStationVariable(localJSON: String,
                                     incomingJSON: String) -> [String: Any]? {
        // ⚠️ 2026-12-24：**必须用 decodeAnyMap**（decodeStringMap 会把数组/对象压成字符串 ⇒ 写回就坏）⭐⭐⭐
        let incoming = decodeAnyMap(incomingJSON)
        let local = decodeAnyMap(localJSON)
        // ⚠️ 有一边不是 map（凭据形态 / 空）⇒ ⇒ 没法按键合 ⇒ 返回 nil（整份处理）⭐⭐⭐
        guard !local.isEmpty, !incoming.isEmpty else { return nil }
        // 柴阅语义：站方新值整份赢（与 mergeLoginInfo 一致）⇒ 直接返回 incoming（Any 原样）
        return incoming
    }
}
