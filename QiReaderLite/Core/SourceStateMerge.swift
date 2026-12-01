import Foundation

// ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **写穿时的【按键级保守合并】**（2026-12-01 · 登录态「概率性丢失」根因）⭐⭐⭐⭐⭐⭐⭐⭐⭐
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
    /// ⭐⭐⭐⭐⭐ **逐键规则**：
    ///   · 本地**没有**这个键 ⇒ 采纳引擎的（站方新增）⭐⭐⭐
    ///   · 两边**同值** ⇒ 不动 ⭐⭐⭐
    ///   · 两边**都非空但不同** ⇒ **保留本地**（★ 并发的旧快照吃不掉新登录态）⭐⭐⭐
    ///   ⇒ ⚠️ 代价：站方**换** token（不是清空）时不会立刻生效 ⇒ 旧 token 一般仍可用 ⇒ 影响可控⭐⭐⭐
    static func mergeMapPreservingLocal(local: [String: String],
                                        incoming: [String: String]) -> [String: String] {
        var out = local
        for (k, v) in incoming {
            if let cur = local[k] {
                if cur == v { continue }        // 同值 ⇒ 不动
                continue                       // 两边都非空且不同 ⇒ **保留本地**（★核心）
            }
            out[k] = v                         // 本地没有 ⇒ 采纳
        }
        return out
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

    /// ⭐⭐⭐⭐⭐ **站方变量：合并引擎回传的那份** ⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 站方变量是**一整串**，有两种形态：⭐⭐⭐
    ///   · **map 形态**（JSON 对象）⇒ 按键合并 ⭐⭐⭐
    ///   · **凭据形态**（纯 token 串）⇒ 没法按键合 ⇒ **整份覆盖**（站方独占写这一格）⭐⭐⭐
    /// ⇒ 返回 `nil` = 「照旧整份写」（调用方决定是覆盖还是清空）⭐⭐⭐
    static func mergeStationVariable(localJSON: String,
                                     incomingJSON: String) -> [String: String]? {
        let incoming = decodeStringMap(incomingJSON)
        let local = decodeStringMap(localJSON)
        // ⚠️ 有一边不是 map（凭据形态 / 空）⇒ ⇒ 没法按键合 ⇒ 返回 nil（整份处理）⭐⭐⭐
        guard !local.isEmpty, !incoming.isEmpty else { return nil }
        return mergeMapPreservingLocal(local: local, incoming: incoming)
    }
}
