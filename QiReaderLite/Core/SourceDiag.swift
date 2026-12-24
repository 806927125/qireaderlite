import Foundation

// =============================================================================
// ⭐⭐⭐ **引擎诊断 → 一句人话**（2026-12-25 用户：「比如目录，只给个目录为空，这让 ai 猜吗，总要知道为啥空啊」）⭐⭐⭐
//
//  引擎（搜索 / 发现 / 目录 / 正文 的诊断出口）回传 __diag，键名固定：
//    判定 / 状态码 / 响应字节 / 解析出 / 站方code / 站方msg / 规则首段 / 规则是不是JS / 最终URL
//  ⇒ 这里只**如实转述**（不自己猜、不归类别）—— 纯函数 ⇒ 门禁 JS 端口能真跑真值表
// =============================================================================

enum SourceDiag {
    /// 把 diag 拼成：`<fallback>｜判定：…｜HTTP 200｜响应 1234 字节｜解析出 0 章｜…`
    static func text(_ diag: [String: String]?, fallback: String) -> String {
        guard let diag, !diag.isEmpty else { return fallback }
        var parts: [String] = []
        if let v = diag["判定"], !v.isEmpty { parts.append("判定：\(v)") }
        if let v = diag["状态码"], !v.isEmpty { parts.append("HTTP \(v)") }
        if let v = diag["响应字节"], !v.isEmpty { parts.append("响应 \(v) 字节") }
        if let v = diag["解析出"], !v.isEmpty { parts.append("解析出 \(v)") }
        if let c = diag["站方code"], !c.isEmpty {
            let m = diag["站方msg"] ?? ""
            parts.append("站方 code=\(c)" + (m.isEmpty ? "" : " msg=\(m)"))
        }
        if let r = diag["规则首段"], !r.isEmpty { parts.append("规则首段「\(r)」") }
        if diag["规则是不是JS"] == "是" { parts.append("规则是 JS") }
        if let u = diag["最终URL"], !u.isEmpty { parts.append("最终URL \(u.prefix(120))") }
        if parts.isEmpty { return fallback }
        return fallback + "｜" + parts.joined(separator: "｜")
    }
}

/// ⭐⭐ **「怎么改」一句话**（2026-12-25 用户：「你这样的发现谁知道怎么改啊」）
///   只看错误文本里**明确出现的关键词**（不乱猜；匹配不上 ⇒ nil，不显示）
///   ⇒ 测书源页在每个失败阶段的原因下面加一行「怎么改：…」
enum SourceFixHint {
    static func suggestion(for error: String) -> String? {
        let e = error.lowercased()
        if e.contains("401") || e.contains("403") || e.contains("要鉴权") || e.contains("token") || e.contains("登录") {
            return "怎么改：这个源要登录 / token —— 回书源详情 →「登录」里获取或粘贴 token 保存，再回来点「重新测试」"
        }
        if e.contains("规则未匹配") || e.contains("规则过时") || e.contains("没有匹配") {
            return "怎么改：规则没匹配上 —— 点右上角「AI 修源」改这一环的规则（改完自动写回）"
        }
        if e.contains("门禁") || e.contains("验证码") || e.contains("解锁") {
            return "怎么改：站方要解锁 / 验证码 —— 回书源详情 →「登录」里解锁后再测"
        }
        if e.contains("站方接口") {
            return "怎么改：站方接口报错 —— 过会儿再试，或在书源详情里换一条线路"
        }
        if e.contains("空内容") || e.contains("0 本") || e.contains("0 章") || e.contains("是空的") {
            return "怎么改：站方给的是空数据 —— 换时间再试；一直空就是规则没匹配上，点右上角「AI 修源」"
        }
        if e.contains("超时") || e.contains("timed out") || e.contains("timeout") || e.contains("网络") {
            return "怎么改：网络 / 超时 —— 换网络或换线路再试"
        }
        return nil
    }
}
