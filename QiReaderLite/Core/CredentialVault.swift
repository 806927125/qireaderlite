import Foundation

/// ⭐⭐⭐⭐⭐⭐⭐⭐ **「凭据落源变量」通则**（2026-12-03 · 用户「还有要登录的源，token 都要保存进源变量里」）⭐⭐⭐⭐⭐⭐⭐⭐
///
/// ────────────────────────────────────────────────────────────
/// ## 为什么要有（用户真机：只有那一个源能用，其它重启后掉登录）⭐⭐⭐⭐⭐
/// - 登录拿到的**令牌**要活过「重启 App」⇒ 它必须落在**书源变量**（源变量 map）里 ⭐⭐⭐
/// - 但站方把令牌放在哪儿**五花八门**：
///   · 书源变量的**自定义键**（NovelHub 的 `nhUaaToken` / `nhMyToken` / `nhCyjJwt`…）⭐⭐⭐
///   · **站方变量**整串（✿UAA 那种：那一格就是 token）⭐⭐⭐
///   · **站方变量是个 map**，token 藏在里面 ⭐⭐⭐
///   · **登录信息**（loginInfo）里 ⭐⭐⭐
/// - 以前宿主**只在一种情况下补写**（站方变量是**标量**时 ⇒ 写死 `token` 键）⭐⭐⭐
///   ⇒ ⇒ **只有那一种源能用**（✿UAA）⇒ **别的源重启后还是掉登录** ⭐⭐⭐⭐⭐
///
/// ────────────────────────────────────────────────────────────
/// ## 通则（本文件 = 纯逻辑）⭐⭐⭐
/// - **落点**：书源变量 map（源变量）—— 不是站方变量那一格 ⭐⭐⭐
/// - **目标键**：**站方 jsLib 自己当凭据读的键**（扫 `source.get('X')` ⇒ 再按凭据味道过滤）⭐⭐⭐
///   ⇒ ⚠️ **不含标志位**（`nhAuthed` 这种 ⇒ 写进去会把站方的「已登录」判断弄坏）⭐⭐⭐
/// - **值来源**（三个都收）：站方变量（标量 / map 里的凭据项）/ 登录信息里的凭据项 ⭐⭐⭐
/// - **不覆盖**：站方自己写的值优先（站方后续 `put` 也会覆盖我们 ⇒ 无副作用）⭐⭐⭐
/// - **兜底**：站方没扫出凭据键 ⇒ 至少写 `token`（老规矩）⭐⭐⭐
///
/// ## 为什么是纯逻辑
/// - 只依赖 Foundation ⇒ 沙盒 `swiftc` 能编能跑 ⇒ 门禁**真跑**真值表 ⭐⭐⭐
/// - 门禁还能拿**真实书源**的 jsLib 逐个验「凭据键都覆盖到了」⭐⭐⭐
enum CredentialVault {

    // MARK: - 键：什么名字算「凭据」

    /// ⭐⭐⭐⭐⭐ **凭据味道的键名**（保守 ⇒ 别把标志位/配置项当凭据）
    ///
    /// ⚠️ **故意不含** `auth`/`ok`/`enabled` 这类 ⇒ `nhAuthed`（已登录标志）不是凭据 ⭐⭐⭐
    static func looksLikeCredentialKey(_ key: String) -> Bool {
        let k = key.lowercased()
        let tokens = ["token", "jwt", "session", "cookie", "passwd", "password",
                      "secret", "credential", "authorization", "accesskey", "access_key",
                      "apikey", "api_key"]
        for t in tokens where k.contains(t) { return true }
        return false
    }

    /// ⭐⭐⭐⭐⭐ **扫站方 jsLib ⇒ 它当凭据读的【书源变量】键**
    ///
    /// - 只认 `source.get('X')` / `source.get("X")`（书源变量**单项**读）⭐⭐⭐
    /// - 只留**凭据味道**的键 ⇒ 别把 `nhAuthed` 这种标志位弄进来 ⭐⭐⭐
    static func credentialKeys(inJsLib jsLib: String?) -> [String] {
        guard let jsLib, !jsLib.isEmpty else { return [] }
        let code = StationVarFormScanner.stripComments(jsLib)
        guard let re = try? NSRegularExpression(
            pattern: "source\\.get\\(\\s*['\"`]([A-Za-z_][A-Za-z0-9_]*)['\"`]") else { return [] }
        let ns = code as NSString
        var out: [String] = []
        var seen = Set<String>()
        re.enumerateMatches(in: code, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, m.numberOfRanges > 1 else { return }
            let key = ns.substring(with: m.range(at: 1))
            guard looksLikeCredentialKey(key), !seen.contains(key) else { return }
            seen.insert(key)
            out.append(key)
        }
        return out
    }

    // MARK: - 值：凭据值从各个槽里挑出来

    /// ⭐⭐⭐⭐⭐ **站方变量（整串）里的凭据值**
    /// - **标量**（不是 map）⇒ 整串就是凭据 ⇒ `["": 整串]`（空键 = 通用值）⭐⭐⭐
    /// - **map** ⇒ 挑出**凭据味道**的项 ⇒ `[键: 值]`⭐⭐⭐
    static func credentials(inStationVariable raw: String) -> [String: String] {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return [:] }
        let map = SourceStateMerge.decodeStringMap(text)
        if map.isEmpty {
            return ["": text]          // ⭐ 标量凭据（✿UAA 那种）⇒ 通用值
        }
        var out: [String: String] = [:]
        for (k, v) in map where looksLikeCredentialKey(k) && !v.isEmpty {
            out[k] = v
        }
        return out
    }

    /// ⭐⭐⭐⭐⭐ **登录信息（loginInfo JSON）里的凭据值**
    static func credentials(inLoginInfoJSON json: String) -> [String: String] {
        let map = SourceStateMerge.decodeStringMap(json)
        var out: [String: String] = [:]
        for (k, v) in map where looksLikeCredentialKey(k) && !v.isEmpty {
            out[k] = v
        }
        return out
    }

    // MARK: - 落盘：算出要写进【书源变量】的项

    /// ⭐⭐⭐⭐⭐⭐⭐ **算出要写进【书源变量】的项**（目标键 × 凭据值）
    ///
    /// - Parameters:
    ///   - values: 凭据值（键 = 来源里的键；**空键 = 通用值**（没有专属键））
    ///   - targetKeys: 站方当凭据读的 书源变量 键（扫出来的）
    ///   - existing: 现在书源变量里已有的项
    /// - Returns: 要新增/更新的项（**已有值不覆盖** ⇒ 站方自己写的优先）⭐⭐⭐
    static func vaultEntries(values: [String: String],
                             targetKeys: [String],
                             existing: [String: String]) -> [String: String] {
        var out: [String: String] = [:]
        // ① 有专属键的值 ⇒ 落到**同名**键（源变量里本来就有这个键 ⇒ 正好对上）
        for (k, v) in values where !k.isEmpty && !v.isEmpty {
            if let cur = existing[k], !cur.isEmpty, cur != v { continue }
            out[k] = v
        }
        // ② **通用值**（来源里没有专属键）⇒ 落到站方读的**每一个**凭据键 ⭐⭐⭐
        if let generic = values[""], !generic.isEmpty {
            for k in targetKeys {
                if let cur = existing[k], !cur.isEmpty, cur != generic { continue }
                out[k] = generic
            }
        }
        return out
    }

    /// ⭐⭐⭐⭐⭐ **目标键 = 站方扫出来的凭据键；扫不到 ⇒ 兜底 `token`**（老规矩）
    static func targetKeys(inJsLib jsLib: String?) -> [String] {
        let keys = credentialKeys(inJsLib: jsLib)
        return keys.isEmpty ? ["token"] : keys
    }
}
