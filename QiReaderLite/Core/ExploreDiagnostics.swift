import Foundation

// ⭐⭐⭐⭐⭐ **探索页「结果不可信」的归因判定**（2026-11-30）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **为什么单独抽成一个【纯逻辑】文件**（本轮踩过的坑）⭐⭐⭐⭐⭐
//   真机症状：UAA 四合一 ⇒「书单 0 本（站方返回 HTTP 401 ⇒ 站方接口问题）」⭐⭐⭐
//   ⇒ **归因对，但没用** ⇒ 用户看到「站方接口问题」根本不知道该做什么 ⇒ 反复重试也修不好⭐⭐⭐
//   ⇒ 而站方自己都写好了提示：「token 无效/已过期(有效期 3 天)，去登录界面重新「获取token」并保存」⭐⭐⭐
//   ⇒ ⇒ 轻阅必须把**可操作的下一步**说出来 ⭐⭐⭐⭐⭐
//
// ⭐⭐⭐⭐⭐ **为什么必须是纯逻辑（不 import SwiftUI、不碰宿主状态）** ⭐⭐⭐⭐⭐
//   因为**门禁要能真跑它**：先前把判定写在 `SourceService` 里 ⇒ 门禁只能做文本匹配
//   ⇒ ⇒ 变异「把分支禁掉」时门禁**不红**（文案还在，但分支已死）⇒ **假绿**⭐⭐⭐⭐⭐
//   ⇒ ⇒ 抽到这里 ⇒ 门禁用 `swiftc` **真跑**它 ⇒ 变异必红 ⭐⭐⭐⭐⭐
//   （同款手法：柴阅 store 映射层 `ChaiyueStoreMapping` ⇒ 行为级门禁）
enum ExploreDiagnostics {

    /// ⭐⭐⭐⭐⭐ **401/403 = 该源接口要鉴权**（token 缺失 / 过期）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ **为什么 401 和 403 一起**：站方的口径是
    ///   · 401 ⇒ 没有/无效 token
    ///   · 403 ⇒ token 过期或账号无权
    ///   ⇒ 两者在用户看来都是「这个源要 token」⇒ ⇒ 同一句引导 ⭐⭐⭐
    static func isAuthRequired(statusCode: Int?) -> Bool {
        guard let code = statusCode else { return false }
        return code == 401 || code == 403
    }

    /// ⭐⭐⭐⭐⭐ **要鉴权时的引导文案**（**必须告诉用户下一步做什么**）⭐⭐⭐⭐⭐
    ///
    /// ⚠️ 这段话是**用户的唯一指引** ⇒ 必须含三样东西：⭐⭐⭐
    ///   ① **去哪儿**（该源的登录面板）② **做什么**（获取/粘贴 token）③ **多久失效**（3 天）⭐⭐⭐
    static func authHint(statusCode: Int, tokenAgeDays: Int? = nil) -> String {
        // ⭐⭐⭐⭐⭐ **token 存了多久**（2026-12-11 真机「登录还是有 bug」）⭐⭐⭐⭐⭐
        //   症状：面板显示「Token:已就绪」却 **403** ⇒ 用户只会反复重试 ⇒ 不知道是**过期**了
        //   ⇒ 我们知道 token 是**什么时候写进去的** ⇒ 一句话点破「存了 N 天 ⇒ 多半过期」⭐⭐⭐
        //   ⚠️ 只有 ≥2 天才说（1 天以内多半还在有效期内 ⇒ 别制造焦虑）⭐⭐⭐
        if let days = tokenAgeDays, days >= 2 {
            return "（站方返回 HTTP \(statusCode) ⇒ **该源接口要鉴权** ⇒ "
                + "⚠️ **你这个 token 是 \(days) 天前存的** ⇒ 该站的 token 常见有效期只有 3 天 ⇒ **多半已过期**；"
                + "去【该源的登录面板】点「取游客 Token」/「获取Token」**刷新**后再试）"
        }
        return "（站方返回 HTTP \(statusCode) ⇒ **该源接口要鉴权** ⇒ "
            + "去【该源的登录面板】获取/粘贴 token（点「获取Token」→「查询Token」）后再试；"
            + "很多站的 token 有效期很短（常见 3 天）⇒ 过期了也会这样）"
    }

    /// ⭐⭐⭐⭐⭐ **探索页归因的总判定**（**纯函数 ⇒ 门禁真跑**）⭐⭐⭐⭐⭐
    ///
    /// - Parameters:
    ///   - statusCode: 站方返回的 HTTP 状态码（nil = 拿不到）
    ///   - verdict: 引擎诊断里的「判定」
    ///   - bytes: 响应字节数
    ///   - stationMsg: 站方 JSON 信封里的 msg
    ///   - stationCode: 站方 JSON 信封里的 code
    ///   - ruleJS: 「规则是不是JS」
    static func reason(statusCode: Int?,
                       verdict: String,
                       bytes: String,
                       stationMsg: String,
                       stationCode: String,
                       ruleJS: String,
                       tokenAgeDays: Int? = nil) -> String {
        let why = "书单 0 本"
        // ⭐⭐⭐ 要鉴权 ⇒ 先说「下一步做什么」（401/403 单独分支）⭐⭐⭐
        if isAuthRequired(statusCode: statusCode), let code = statusCode {
            return why + authHint(statusCode: code, tokenAgeDays: tokenAgeDays)
        }
        if let c = statusCode, c >= 400 {
            return why + "（站方返回 HTTP \(c) ⇒ 站方接口问题）"
        }
        if verdict.contains("站方返回空") {
            return why + "（站方返回空内容，\(bytes) 字节 ⇒ 源站/站方问题）"
        }
        if !stationMsg.isEmpty {
            return why + "（站方接口报错 code=\(stationCode)：\(stationMsg) ⇒ 站方/上游挂了，不是书源规则问题）"
        }
        if verdict.contains("规则未匹配") {
            return why + "（站方有内容 \(bytes) 字节，但书的解析规则没匹配上 ⇒ 书源规则过时）"
        }
        return why + "（\(bytes) 字节，规则=\(ruleJS)）"
    }
}
