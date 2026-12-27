import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// =============================================================================
// ⭐⭐⭐⭐⭐ **AI 接入 · DeepSeek**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐⭐⭐
//
//  方案：**BYOK（用户自己填 API Key）+ OpenAI 兼容协议**
//    · 默认 = DeepSeek：`https://api.deepseek.com` / `deepseek-flash`
//      ⚠️ 2026-12-24：**就是 MCode（MiniMax Code）里「DeepSeek-Flash」那个模型**（用户：「我要接入的是你这个 DeepSeek」）
//      ⇒ DeepSeek 官方文档当前模型名：`deepseek-flash`（= DeepSeek-V4.1-Flash-1214）与 `deepseek-v4-pro`
//        （旧一代 `deepseek-chat` / `deepseek-reasoner` 已不在价目表里，写错「测试连接」会回 404/模型不存在的人话）⭐⭐⭐
//    · ⭐ 2026-12-24：用户反馈「用 minimax 的 apikey 连不了」⇒ MiniMax 开放平台（platform.minimax.cn）
//      同样有 **OpenAI 兼容** 端点 `https://api.minimax.cn/v1`，并且上面也有三方模型 **DeepSeek-Flash**
//      （就是 MCode 里那个）+ 自家 MiniMax-M4 / MiniMax-M3.1-Flash ⇒ 用 MiniMax 的 **M Plan 订阅 Key**
//      （控制台 Billing → M Plan，与按量 API Key 是两把）就能调到同一个 DeepSeek-Flash ⭐⭐⭐
//    · 同一份代码通吃 通义千问 / 智谱 / OpenRouter / MiniMax / 自建网关（都是 `/chat/completions`）
//    · **Key 存 Keychain**（复用 `LoginKeychain` 的 service，account=`ai.apiKey`）
//      ⇒ 不进 UserDefaults、不进日志（任何日志只打脱敏后的形态）⭐⭐⭐
//    · 默认**关**（`ai.enabled`）⇒ 没开 / 没 key ⇒ 入口给引导，**不发任何请求** ⭐⭐⭐
//    · 纯 Foundation（`URLSession` 在 Linux 走 FoundationNetworking）⇒ 沙盒 swiftc 能真编真跑
//      （请求体拼装 / URL 拼装 / 响应解析都做成**纯函数** ⇒ 门禁真值表真跑）⭐⭐⭐
//
//  红线（门禁钉死）：
//    ① 不带内置 key、不写死别人的 key；key 只在 Keychain（`LoginKeychain.save/load/delete`）
//    ② 提示词输入**截断**（划词 ≤1200 字）⇒ 不把整本书发出去、费用可控
//    ③ 失败一律抛 `AIError`（UI 显示人话），不崩（所有错误都走 AIError 抛）
// =============================================================================

/// AI 服务配置（DeepSeek 默认；可按预设切别家或自定义）
enum AIConfig {
    static let enabledKey = "ai.enabled"
    static let baseURLKey = "ai.baseURL"
    static let modelKey = "ai.model"
    /// Keychain 里的 account（service 沿用 LoginKeychain 那个）
    static let keychainAccount = "ai.apiKey"

    /// DeepSeek 默认（OpenAI 兼容）
    /// ⚠️ 模型名照 DeepSeek 官方文档（2026-12）：`deepseek-flash` = DeepSeek-V4.1-Flash-1214
    ///   （即 MCode 模型选择器里那个「DeepSeek-Flash」）
    static let defaultBaseURL = "https://api.deepseek.com"
    static let defaultModel = "deepseek-flash"

    /// 服务商预设（下拉选一个 ⇒ 写入 baseURL / model；key 还是要自己填）
    /// ⚠️ 模型名随服务商更新，填错也不崩 —— 「测试连接」会回人话（404 / model not found）⭐⭐
    /// MiniMax 开放平台的 OpenAI 兼容端点（platform.minimax.cn 文档口径）
    /// ⚠️ 上面也有三方模型 `DeepSeek-Flash`（= DeepSeek V4.1 Flash 1214，就是 MCode 里那个）
    ///   ⇒ api_key 用 **M Plan 订阅 Key**（Billing → M Plan；不是按量 API Key）⭐⭐⭐
    static let minimaxBaseURL = "https://api.minimax.cn/v1"
    static let minimaxDeepSeekModel = "DeepSeek-Flash"

    static let presets: [(name: String, base: String, model: String)] = [
        (name: "DeepSeek Flash（默认）", base: defaultBaseURL, model: defaultModel),
        (name: "DeepSeek V4 Pro", base: defaultBaseURL, model: "deepseek-v4-pro"),
        (name: "MiniMax · DeepSeek-Flash（M Plan）", base: minimaxBaseURL, model: minimaxDeepSeekModel),
        (name: "MiniMax · M4", base: minimaxBaseURL, model: "MiniMax-M4"),
        (name: "MiniMax · M3.1-Flash", base: minimaxBaseURL, model: "MiniMax-M3.1-Flash"),
        (name: "通义千问", base: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-plus"),
        (name: "智谱 GLM", base: "https://open.bigmodel.cn/api/paas/v4", model: "glm-4-flash"),
        (name: "OpenRouter", base: "https://openrouter.ai/api/v1", model: "deepseek/deepseek-chat"),
    ]

    static var isEnabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static var baseURL: String {
        nonEmpty(UserDefaults.standard.string(forKey: baseURLKey)) ?? defaultBaseURL
    }

    static var model: String {
        nonEmpty(UserDefaults.standard.string(forKey: modelKey)) ?? defaultModel
    }

    /// API Key：**只从 Keychain 读**（空串 = 没配）
    static var apiKey: String {
        LoginKeychain.load(account: keychainAccount) ?? ""
    }

    static var hasKey: Bool { !apiKey.isEmpty }

    /// 真正可用 = 开关开了 + 有 key
    static var isReady: Bool { isEnabled && hasKey }

    /// 存 / 清 Key（空串 = 删）
    static func setKey(_ raw: String) {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if k.isEmpty {
            _ = LoginKeychain.delete(account: keychainAccount)
        } else {
            _ = LoginKeychain.save(k, account: keychainAccount)
        }
    }

    /// 脱敏形态（给日志 / 界面显示用：只留头尾几位）
    static func maskKey(_ raw: String) -> String {
        let k = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard k.count > 8 else { return k.isEmpty ? "(空)" : "••••" }
        return String(k.prefix(3)) + "••••" + String(k.suffix(2))
    }

    private static func nonEmpty(_ s: String?) -> String? {
        let t = (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }
}

/// AI 调用的错误（每种都有中文人话；UI 直接拿 `errorDescription`）
enum AIError: Error, LocalizedError, Equatable {
    case disabled          // 没开 AI 开关
    case teenBlocked       // 青少年模式开着（AI 全部关闭）（2026-12-26「全做」P2）
    case noKey             // 没填 API Key
    case badURL            // baseURL 写法不对
    case http(Int, String) // 非 2xx（把服务商回的消息带出来）
    case empty             // 200 但 choices[0].message.content 空
    case network(String)
    case decode             // 返回不是 JSON / 没有 choices

    var errorDescription: String? {
        switch self {
        case .disabled: return "AI 还没开：去 设置 → AI 里打开开关"
        case .teenBlocked: return "青少年模式已开启：AI 功能暂时关闭"
        case .noKey: return "还没填 API Key：去 设置 → AI 里填（Key 只存 Keychain）"
        case .badURL: return "AI 地址不对：检查 baseURL（例：https://api.deepseek.com/v1）"
        case let .http(code, msg):
            let m = msg.isEmpty ? "" : "：" + msg
            switch code {
            case 401, 403: return "Key 不对或没权限（HTTP \(code)）\(m)"
            case 402: return "余额不足（HTTP 402）\(m)"
            case 404: return "地址/模型名不对（HTTP 404）\(m)"
            case 429: return "被限流了（HTTP 429）\(m)"
            default: return "AI 返回错误（HTTP \(code)）\(m)"
            }
        case .empty: return "AI 没返回内容（可能被安全策略拦了）"
        case let .network(m): return "网络失败：\(m)"
        case .decode: return "AI 返回的格式看不懂（不是 OpenAI 兼容响应？）"
        }
    }
}

/// OpenAI 兼容的 `/chat/completions` 客户端（DeepSeek 是它的一种）
@MainActor
enum AIClient {
    /// 可注入传输层（门禁 / 探针替换；默认走 `URLSession`）
    typealias Transport = (URLRequest) async throws -> (Data, URLResponse)
    static var transport: Transport = { try await URLSession.shared.data(for: $0) }

    /// 拼 `/chat/completions` 的地址：补斜杠 / 已经带全路径就不重复加
    static func chatURL(for base: String) -> URL? {
        var s = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty else { return nil }
        if s.hasSuffix("/chat/completions") { return URL(string: s) }
        return URL(string: s + "/chat/completions")
    }

    /// 纯函数：请求体（`model` + `messages` + 非流式 + 一点温度）
    static func requestBody(model: String, messages: [[String: String]], temperature: Double = 0.4) -> Data {
        let obj: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": false,
            "temperature": temperature,
        ]
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    }

    /// 纯函数：从错误响应里挖 `error.message`（或顶层 `message`）
    static func errorMessage(in data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if let e = obj["error"] as? [String: Any], let m = e["message"] as? String, !m.isEmpty { return m }
        if let m = obj["message"] as? String, !m.isEmpty { return m }
        return nil
    }

    /// 纯函数：把 HTTP 状态 + 响应体解成 content（或错误）
    static func decode(data: Data, status: Int) -> Result<String, AIError> {
        if status < 200 || status >= 300 {
            let msg = errorMessage(in: data) ?? String(decoding: data.prefix(200), as: UTF8.self)
            return .failure(.http(status, msg))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .failure(.decode)
        }
        guard let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return .failure(.decode)
        }
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? .failure(.empty) : .success(text)
    }

    /// 纯函数：拼一个请求（不校验 key 内容；只校验 url 合法）
    static func makeRequest(base: String, model: String, key: String, messages: [[String: String]],
                            timeout: TimeInterval = 60) -> URLRequest? {
        guard let url = chatURL(for: base), url.scheme != nil, url.host != nil else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = requestBody(model: model, messages: messages)
        return req
    }

    /// 问一句（非流式）。没开 / 没 key ⇒ 抛对应错误，**不发请求**
    /// ⚠️ 超时（2026-12-25 真机「网络失败：请求超时」）：默认 60s 对「全量诊断」的修源不够（大 prompt 非流式要等更久）
    ///   ⇒ 默认提到 90s；修源 180s、本章小结 120s（调用方显式传）⭐⭐⭐
    static func ask(messages: [[String: String]], timeout: TimeInterval = 90) async throws -> String {
        guard AIConfig.isEnabled else { throw AIError.disabled }
        // ⭐ 青少年模式（2026-12-26「全做」P2）：AI 全部关闭（不联网、不发请求）
        guard !TeenMode.isEnabled else { throw AIError.teenBlocked }
        let key = AIConfig.apiKey
        guard !key.isEmpty else { throw AIError.noKey }
        guard let req = makeRequest(base: AIConfig.baseURL, model: AIConfig.model, key: key,
                                    messages: messages, timeout: timeout) else { throw AIError.badURL }
        do {
            let (data, resp) = try await transport(req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            switch decode(data: data, status: status) {
            case .success(let s): return s
            case .failure(let e): throw e
            }
        } catch let e as AIError {
            throw e
        } catch {
            throw AIError.network(error.localizedDescription)
        }
    }

    /// 设置页「测试连接」：让模型只回 OK（最短请求、最便宜）
    static func ping() async throws -> String {
        try await ask(messages: [
            ["role": "user", "content": "请只回复两个字：OK"],
        ], timeout: 20)
    }

    // MARK: - 场景提示词（门禁钉：输入必须截断，费用可控）

    /// 划词最多发多少字（防止把整章/整本书发出去）
    static let maxExplainChars = 1200

    /// 划词「AI 解释」：解释选中的这段话（意思/典故/人物关系）
    static func explainMessages(text: String, book: String = "", chapter: String = "") -> [[String: String]] {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > maxExplainChars { t = String(t.prefix(maxExplainChars)) }
        let system = "你是中文小说阅读助手。用户在读小说时划出了一段话，请用简体中文解释这段话的意思、典故或人物关系；不超过 120 字；不要复述原文，不要加引号，不要编造原文没有的情节。"
        let head: String
        if book.isEmpty && chapter.isEmpty {
            head = ""
        } else {
            head = "（书名：\(book)；章节：\(chapter)）\n"
        }
        return [
            ["role": "system", "content": system],
            ["role": "user", "content": head + t],
        ]
    }

    /// ⭐⭐⭐⭐⭐ **本章小结**（2026-12-24 用户：「等的时间把后续的功能也做了」）⭐⭐⭐⭐⭐
    ///   把当前章正文（截断 ≤6000 字）发给 AI ⇒ 一段 ≤200 字的回顾
    static let maxSummaryChars = 6000

    static func summaryMessages(text: String, book: String = "", chapter: String = "") -> [[String: String]] {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count > maxSummaryChars { t = String(t.prefix(maxSummaryChars)) }
        let system = "你是中文小说阅读助手。用户在追更时想快速回顾刚刚读完的这一章，请用简体中文写一段「本章小结」：先用一句话概括本章主线，再用不超过 3 个短句点出关键人物、转折或伏笔；总长不超过 200 字；不要复述整段原文，不要加标题和 Markdown 标记，不要编造原文没有的情节。"
        let head: String
        if book.isEmpty && chapter.isEmpty {
            head = ""
        } else {
            head = "（书名：\(book)；章节：\(chapter)）\n"
        }
        return [
            ["role": "system", "content": system],
            ["role": "user", "content": head + t],
        ]
    }

    /// ⭐⭐⭐⭐⭐ **AI 修源**（2026-12-24 用户：「自动把规则给改好」「把诊断全部内容丢给 ai」）⭐⭐⭐⭐⭐
    ///   输入 = **某一个书源**的名称/地址 + 完整书源 JSON + 完整测试报告 + 全部诊断日志（**不截断**，原样全发）
    ///   输出 = **只回一个 JSON**：`{"reason":"…","changes":[{"path":"ruleToc.chapterList","value":"…"}],"note":"…"}`
    ///          ⇒ `AISourceFix.parsePlan` 解析 → `AIFixSheet` 点「应用修改」→ `applyToRaw` 写回书源
    /// ⭐⭐⭐⭐⭐ **AI 书源生成器**（2026-12-25 用户：「ai 书源生成器也做」）⭐⭐⭐⭐⭐
    ///   输入 = 站点网址 + 抓到的页面 HTML（截断）⇒ 输出 = **一份完整书源 JSON**
    ///   ⇒ 宿主 `AISourceGen.parse` 解 + 校验 ⇒ 用户确认后导入
    ///   ⚠️ 生成的规则**必须能被测书源验证** ⇒ 提示词里写清「规则要用真实存在的类名/属性」
    static func genSourceMessages(siteURL: String, html: String) -> [[String: String]] {
        let head = """
        你是轻阅（Legado 系阅读器）的书源工程师。用户给了一个站点，请为它写一份**完整的书源 JSON**，让轻阅能搜索、拿详情、拿目录、读正文。
        规则必须基于你看到的**真实 HTML 结构**（类名/属性照抄页面里出现的），不要编造。
        """
        let rules = "\n\n===== 轻阅 Lite 书源适配规则（必须遵守）=====\n" + AISourceGuide.text
        let out = """

        ===== 输出要求 =====
        只输出一个 JSON 对象，不要解释、不要 Markdown 代码块，格式：
        {"bookSourceUrl":"站点根地址","bookSourceName":"站点名","bookSourceGroup":"AI生成",
         "searchUrl":"搜索URL（可用 {{key}} {{page}}）","exploreUrl":"发现页URL（没有就空串）",
         "header":"请求头 JSON 文本（必须有 UA）",
         "ruleSearch":{"bookList":"列表选择器","name":"书名选择器","author":"作者选择器","bookUrl":"书籍详情URL选择器"},
         "ruleBookInfo":{"name":"详情书名选择器","author":"详情作者选择器","intro":"简介选择器","tocUrl":"目录页URL选择器"},
         "ruleToc":{"chapterList":"章节列表选择器","chapterName":"章节名选择器","chapterUrl":"章节URL选择器"},
         "ruleContent":{"content":"正文选择器","nextContentUrl":"下一页选择器（没有就空串）"}}
        ① 选择器默认是 **JSoup/CSS 语法**（如 class.book@tag.a@href），取属性就写 @href / @text；
        ② 列表选择器（bookList / chapterList）取**容器**，name/author 写在容器之后用 @tag.x 或 class.x 取；
        ③ JSON 内容用 JSONPath（$.data.list）；
        ④ 拿不准就把该字段写空串，不要瞎猜；
        ⑤ JSON 字符串里换行写成 \\n，反斜杠写成 \\\\。
        """
        let user = """
        站点网址：\(siteURL)
        抓到的页面 HTML（可能截断）：
        \(html)
        """
        return [
            ["role": "system", "content": head + rules + out],
            ["role": "user", "content": user],
        ]
    }

    /// - Parameter history: 本源之前的对话（多轮对话式 AI 修源：user 诊断材料 + assistant 原文）
    static func fixMessages(log: String, history: [[String: String]] = []) -> [[String: String]] {
        let t = log.trimmingCharacters(in: .whitespacesAndNewlines)
        let head = "你是轻阅书源的排障助手。用户给了你【某一个书源】的完整诊断材料：名称/地址、书源规则（或完整 JSON）、测书源结果、全部引擎诊断日志。请只针对这个书源找出问题，并给出**可以直接写回书源的修改**。"
        let rules = "\n\n===== 轻阅 Lite 书源适配规则（修源必须遵守；规则语法 / 字段 / 坑）=====\n" + AISourceGuide.text
        let out = "\n\n===== 输出要求 =====\n只输出一个 JSON 对象，不要解释文字、不要 Markdown 代码块，格式：\n{\"reason\":\"不超过 80 字的原因\",\"changes\":[{\"path\":\"ruleToc.chapterList\",\"value\":\"新的规则值\"}],\"compat\":{\"pre\":\"可选，引擎规则库 pre 脚本\",\"post\":\"可选，引擎规则库 post 脚本\"},\"note\":\"可选说明\"}\n① 材料里若写明「本次要修的环节」（搜索 / 发现 / 详情 / 目录 / 正文之一）⇒ **只修那一环对应的规则字段**，除非公共字段（如 header）确实有问题；若写的是「全部」则整个书源都能修；② path 是书源 JSON 的点路径（如 ruleSearch.bookList、ruleToc.chapterList、ruleContent.content、header、bookSourceName、exploreUrl …）——**书源 JSON 里的任何字段都能改**，只改确实有问题的；③ value 是要写入的新值（字符串即规则原文；数组/对象按 bookSource JSON 原样）；④ 不确定或无需修改时 changes 给空数组；⑤ 严格按上面的「轻阅 Lite 书源适配规则」判断（前缀、{{...}}、##、变量三槽、@js 铁律、nextContentUrl / replaceRegex 等），不要编造材料里没有的内容；⑥ 材料里若带「这个书源之前的修改记录」：先看上次把哪个字段从什么改成了什么，**不要无理由把同一字段改回去**（来回改）；确实要回滚时，必须在 reason / note 里说明上次改错在哪；⑦ 材料里若带「本源当前的引擎规则库条目」，要按下面「引擎规则库」规则处理。\n\n===== 引擎规则库（compat，可选）=====\n如果诊断显示是「轻阅引擎没模拟某个 JS/API」——例如 ReferenceError: Can't find variable: Packages / Packages.android.os.Build 读不到 / java.getThemeMode is not a function / okhttpPost、okhttpGet 未定义 / 某些 Android java.* 缺失——**优先**在 JSON 里加 \"compat\":{\"pre\":\"…\",\"post\":\"…\"}，不要去改书源 jsLib 打补丁：\n· compat.pre 在引擎 JSPrelude 之后、书源 jsLib 之前执行；compat.post 在书源 jsLib 之后执行；至少给一个，另一个可为空串；\n· 脚本里可用全局 Packages、java、source、cookie、cache；能补 Packages.*（如 Packages.android.os.Build = {...}）、全局裸类名（BigInteger 等）、java.* 缺失函数、okhttpPost/okhttpGet（可用 java.ajax 实现）；\n· 只作用于本源（按 bookSourceUrl 精确匹配），不改书源 JSON；同时有书源规则本身的问题可以 changes + compat 一起给；\n· 若材料里已有「本源当前的引擎规则库条目」，请返回**完整**的 pre/post（在已有内容上增量补全，不要丢掉已有逻辑）；\n· compat 只写纯 JS，不要 Markdown 围栏；不要用 compat 去改 Swift 引擎才能做的事（如 HTML 解析/网络层）；\n· 示例：{\"reason\":\"引擎缺 Packages.android.os.Build\",\"changes\":[],\"compat\":{\"pre\":\"(function(){var G=(typeof globalThis!=='undefined')?globalThis:this;G.Packages=G.Packages||{};G.Packages.android=G.Packages.android||{};G.Packages.android.os=G.Packages.android.os||{};G.Packages.android.os.Build=G.Packages.android.os.Build||{BRAND:'Xiaomi',MODEL:'M2102K1C',VERSION:{SDK_INT:30,RELEASE:'11'}};})();\",\"post\":\"\"},\"note\":\"由引擎规则库补 Build\"}"
        return [["role": "system", "content": head + rules + out]] + history + [["role": "user", "content": t]]
    }

    // ⭐⭐⭐ AI 修源 · 工具调用（build 1051）：带 tools 的请求 / 拿整条 assistant message（含 tool_calls）⭐⭐⭐

    /// 纯函数：带 tools 的请求体（OpenAI 兼容：`tools` + `tool_choice: auto`）
    static func requestBodyAny(model: String, messages: [[String: Any]],
                               tools: [[String: Any]]? = nil, temperature: Double = 0.3) -> Data {
        var obj: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": false,
            "temperature": temperature,
        ]
        if let tools, !tools.isEmpty {
            obj["tools"] = tools
            obj["tool_choice"] = "auto"
        }
        return (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    }

    /// 纯函数：拼一个带 tools 的请求
    static func makeRequestAny(base: String, model: String, key: String, messages: [[String: Any]],
                               tools: [[String: Any]]? = nil, timeout: TimeInterval = 180) -> URLRequest? {
        guard let url = chatURL(for: base), url.scheme != nil, url.host != nil else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        req.httpBody = requestBodyAny(model: model, messages: messages, tools: tools)
        return req
    }

    /// 纯函数：把响应解成 assistant 的整条 message（content 可能是空串，带 tool_calls 也算成功）
    static func decodeMessage(data: Data, status: Int) -> Result<[String: Any], AIError> {
        if status < 200 || status >= 300 {
            let msg = errorMessage(in: data) ?? String(decoding: data.prefix(200), as: UTF8.self)
            return .failure(.http(status, msg))
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            return .failure(.decode)
        }
        let content = (message["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hasCalls = (message["tool_calls"] as? [[String: Any]])?.isEmpty == false
        if content.isEmpty && !hasCalls { return .failure(.empty) }
        return .success(message)
    }

    /// 问一次（带 tools）：返回 assistant message（content 或 tool_calls）。
    /// 开关 / 青少年模式 / Key / URL 校验与 `ask` 同一套。
    static func chatMessage(messages: [[String: Any]], tools: [[String: Any]]? = nil,
                            timeout: TimeInterval = 180) async throws -> [String: Any] {
        guard AIConfig.isEnabled else { throw AIError.disabled }
        guard !TeenMode.isEnabled else { throw AIError.teenBlocked }
        let key = AIConfig.apiKey
        guard !key.isEmpty else { throw AIError.noKey }
        guard let req = makeRequestAny(base: AIConfig.baseURL, model: AIConfig.model, key: key,
                                       messages: messages, tools: tools, timeout: timeout) else { throw AIError.badURL }
        do {
            let (data, resp) = try await transport(req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            switch decodeMessage(data: data, status: status) {
            case .success(let m): return m
            case .failure(let e): throw e
            }
        } catch let e as AIError {
            throw e
        } catch {
            throw AIError.network(error.localizedDescription)
        }
    }
}
