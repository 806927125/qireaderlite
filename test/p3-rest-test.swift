import Foundation

// =============================================================================
// P3 剩余六项（build 1044）纯逻辑门禁：
//   限速与反爬 / 实验室 / 网页调试器 / 书源模板库 / 广告模式学习 / JS 沙盒权限 / 定时巡检
//   全部纯 Foundation => 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── ① 限速与反爬（Core/RateLimitPolicy.swift）──
let suite = UserDefaults(suiteName: "p3rest-rate-" + UUID().uuidString)!
check(RateLimitPolicy.intervalMs(defaults: suite) == 0, "★ 没设过 => 不限（0）")
check(RateLimitPolicy.clampInterval(-5) == 0 && RateLimitPolicy.clampInterval(9999) == 5000 && RateLimitPolicy.clampInterval(1000) == 1000, "★ 间隔夹 0…5000")
RateLimitPolicy.setIntervalMs(1000, defaults: suite)
check(RateLimitPolicy.intervalMs(defaults: suite) == 1000, "★ 设了 1 秒 => 1000")
check(RateLimitPolicy.concurrentRate(forIntervalMs: 1000) == "1000" && RateLimitPolicy.concurrentRate(forIntervalMs: 0) == "0", "★ 并发率字符串（n 毫秒）")
check(RateLimitPolicy.intervalChoices == [0, 500, 1000, 2000, 3000], "★ 五档可选")
check(RateLimitPolicy.needsFill(existing: nil) && RateLimitPolicy.needsFill(existing: "") && RateLimitPolicy.needsFill(existing: " 0 "), "★ 没设 / 空 / 0 => 要补")
check(!RateLimitPolicy.needsFill(existing: "1000") && !RateLimitPolicy.needsFill(existing: "5/1000"), "★ 已设的（含 n/ms 写法）=> 不补")
let rows: [(url: String, existing: String?)] = [("a", nil), ("b", "0"), ("c", "1000"), ("d", "")]
check(RateLimitPolicy.fillPlan(sources: rows) == ["a", "b", "d"], "★ fillPlan 只挑没设的")
check(RateLimitPolicy.configuredCount(sources: rows) == 1, "★ configuredCount 数已设的")
check(RateLimitPolicy.cooldownEnabled(defaults: suite), "★ 反爬冷却默认开")
check(RateLimitPolicy.cooldownSeconds(defaults: suite) == 60, "★ 默认冷却 60 秒")
check(RateLimitPolicy.clampCooldown(1) == 10 && RateLimitPolicy.clampCooldown(9999) == 600, "★ 冷却夹 10…600")
suite.set(30, forKey: RateLimitPolicy.cooldownSecondsKey)
check(RateLimitPolicy.cooldownSeconds(defaults: suite) == 30, "★ 改 30 秒生效")
check(RateLimitPolicy.imagePacing(defaults: suite) && RateLimitPolicy.videoPacing(defaults: suite), "★ 图片 / 影视礼让默认开")
check(RateLimitPolicy.isAntiCrawlStatus(403) && RateLimitPolicy.isAntiCrawlStatus(429) && RateLimitPolicy.isAntiCrawlStatus(503), "★ 403 / 429 / 503 认成反爬")
check(!RateLimitPolicy.isAntiCrawlStatus(404) && !RateLimitPolicy.isAntiCrawlStatus(200), "★ 404 / 200 不算反爬")
check(RateLimitPolicy.backoffSeconds(streak: 1, base: 30) == 30, "★ 退避第 1 次 = 30")
check(RateLimitPolicy.backoffSeconds(streak: 2, base: 30) == 60, "★ 退避第 2 次 = 60")
check(RateLimitPolicy.backoffSeconds(streak: 9, base: 30) == 600, "★ 退避封顶 600")

// ── ② HostPacer（每主机礼让 + 冷却）──
let pacer = HostPacer(defaults: suite)
let t0 = Date(timeIntervalSince1970: 1_000_000)
check(pacer.waitMs(host: "a.com", now: t0) == 0, "★ 还没发过 => 不用等")
pacer.noteSent(host: "a.com", now: t0)
check(pacer.waitMs(host: "a.com", now: t0) == 1000, "★ 发过 => 要等 1 个间隔")
check(pacer.waitMs(host: "A.COM", now: t0) == 1000, "★ 主机大小写不敏感")
check(pacer.waitMs(host: "other.com", now: t0) == 0, "★ 别的主机不受影响")
check(pacer.waitMs(host: "a.com", now: t0.addingTimeInterval(1.1)) == 0, "★ 等够了 => 0")
let cd = pacer.noteResponse(host: "a.com", statusCode: 429, now: t0)
check(cd == 30, "★ 429 => 冷却 30 秒（套现在 suite 的 30）")
check(pacer.waitMs(host: "a.com", now: t0.addingTimeInterval(5)) == 25_000, "★ 冷却中：还要等 25 秒")
let cd2 = pacer.noteResponse(host: "a.com", statusCode: 403, now: t0)
check(cd2 == 60, "★ 连挂第 2 次 => 翻倍 60")
check(pacer.waitMs(host: "a.com", now: t0.addingTimeInterval(5)) == 55_000, "★ 翻倍后：还要等 55 秒")
_ = pacer.noteResponse(host: "a.com", statusCode: 200, now: t0)
check(pacer.waitMs(host: "a.com", now: t0.addingTimeInterval(1)) == 0, "★ 正常响应 => 冷却清零")
let cd3 = pacer.noteResponse(host: "b.com", statusCode: 429, now: t0)
check(cd3 == 30, "★ 另一台主机第一次还是 30（连挂不串台）")
_ = pacer.noteResponse(host: "c.com", statusCode: 404, now: t0)
check(pacer.waitMs(host: "c.com", now: t0) == 0, "★ 404 不冷却")
check(HostPacer.host(of: "https://Example.com:8080/a") == "example.com", "★ 取主机名（小写）")
check(HostPacer.host(of: "not a url") == nil, "★ 不是 URL => nil")
check(pacer.snapshot(now: t0).contains { $0.host == "b.com" && $0.waitMs > 0 }, "★ snapshot 列出还在等的主机")
suite.set(false, forKey: RateLimitPolicy.cooldownEnabledKey)
pacer.reset()
check(pacer.noteResponse(host: "d.com", statusCode: 429, now: t0) == 0, "★ 关了冷却 => 429 也不冷却")
suite.set(true, forKey: RateLimitPolicy.cooldownEnabledKey)
check(pacer.waitMs(host: "d.com", now: t0) == 0, "★ reset 后不记前账")

// ── ③ 实验室 / 灰度开关（Core/LabsFlags.swift）──
let labs = UserDefaults(suiteName: "p3rest-labs-" + UUID().uuidString)!
check(LabsFlags.all.count == 6, "★ 6 个实验室开关")
check(LabsFlags.all.allSatisfy { $0.defaultOn }, "★ 默认全开")
check(LabsFlags.isOn("rateLimit", defaults: labs), "★ 没写过 => 用默认（开）")
check(!LabsFlags.isOn("nope", defaults: labs), "★ 不认识的 id => false（不崩）")
LabsFlags.set("rateLimit", on: false, defaults: labs)
check(!LabsFlags.isOn("rateLimit", defaults: labs), "★ 关掉 => false")
check(LabsFlags.overriddenCount(defaults: labs) == 1, "★ 改过的算 1 个")
check(LabsFlags.activeCount(defaults: labs) == 5, "★ 开着 5 / 6")
check(LabsFlags.key("rateLimit") == "labs.rateLimit", "★ 键名 labs.<id>")
LabsFlags.set("rateLimit", on: true, defaults: labs)
check(LabsFlags.overriddenCount(defaults: labs) == 0, "★ 改回默认 => 不算改过")
LabsFlags.set("webDebugger", on: false, defaults: labs)
LabsFlags.resetAll(defaults: labs)
check(LabsFlags.isOn("webDebugger", defaults: labs), "★ 恢复默认 => 又开了")
check(LabsFlags.flag("sourcePatrol")?.title == "定时巡检" && LabsFlags.defaultOn("sourcePatrol"), "★ flag 元数据在")

// ── ④ 网页调试器纯逻辑（Core/WebDebugLog.swift）──
var list: [WebDebugEntry] = []
let c1 = WebDebugLog.make(kind: .console, level: .warn, text: "hi", at: t0, id: "1")
let e1 = WebDebugLog.make(kind: .error, level: .error, text: "boom", at: t0.addingTimeInterval(1), id: "2")
let r1 = WebDebugLog.make(kind: .request, text: "https://a.com/x", method: "POST", status: 200, ms: 123, at: t0.addingTimeInterval(2), id: "3")
WebDebugLog.append(c1, to: &list)
WebDebugLog.append(e1, to: &list)
WebDebugLog.append(r1, to: &list)
check(list.first?.id == "3" && list.last?.id == "1", "★ 新的排最前")
let n = WebDebugLog.counts(list)
check(n.console == 1 && n.error == 1 && n.request == 1, "★ 计数分三类")
check(WebDebugLog.summary(list) == "日志 1 · 报错 1 · 请求 1", "★ 摘要一行")
check(WebDebugLog.filter(list, kind: .request).count == 1 && WebDebugLog.filter(list, kind: nil).count == 3, "★ 筛选（nil = 全部）")
let fr = WebDebugLog.format(r1)
check(fr.contains("POST") && fr.contains("https://a.com/x") && fr.contains("→ 200") && fr.contains("123ms"), "★ 请求行：方法 地址 状态码 耗时")
check(WebDebugLog.format(e1).contains("报错") && WebDebugLog.format(c1).contains("WARN"), "★ 报错 / 日志行")
let ex = WebDebugLog.export(list, url: "https://a.com")
check(ex.contains("# 网页调试器 · https://a.com") && ex.contains("日志 1 · 报错 1 · 请求 1"), "★ 导出带标题 + 摘要")
let i1 = ex.range(of: "hi")?.lowerBound
theLoop: if let i1, let i2 = ex.range(of: "https://a.com/x")?.lowerBound {
    check(ex.distance(from: ex.startIndex, to: i1) < ex.distance(from: ex.startIndex, to: i2), "★ 导出老的在前")
    break theLoop
}
var many: [WebDebugEntry] = []
for i in 0..<405 { WebDebugLog.append(WebDebugLog.make(kind: .console, text: "x" + String(i), id: "m" + String(i)), to: &many) }
check(many.count == WebDebugLog.maxEntries && many.first?.id == "m404", "★ 上限 400 条（丢最老的）")

// ── ⑤ 书源模板库（Core/SourceTemplates.swift）──
let goodJSON = "{\"bookSourceName\":\"测试\",\"bookSourceUrl\":\"https://t.example.com\",\"ruleSearch\":{\"bookList\":\".a\"},\"ruleToc\":{\"chapterList\":\".b\"},\"ruleContent\":{\"content\":\".c\"}}"
let dict: [String: Any] = ["templates": [["id": "t1", "name": "模板一", "site": "静态站", "summary": "说明一", "json": goodJSON, "tips": ["改域名"]]]]
let tplData = try! JSONSerialization.data(withJSONObject: dict)
let tplList = SourceTemplates.decode(tplData)
check(tplList?.count == 1, "★ 能解析模板资源")
let tpl = tplList!.first!
check(SourceTemplates.validate(tpl).isEmpty, "★ 完整骨架自检通过")
let badTpl = SourceTemplate(id: "b", name: "坏", site: "", summary: "", json: "{}", tips: [])
check(SourceTemplates.validate(badTpl).contains("缺字段 bookSourceName"), "★ 缺字段会报出来")
let emptyURLTpl = SourceTemplate(id: "c", name: "空", site: "", summary: "", json: "{\"bookSourceName\":\"x\",\"bookSourceUrl\":\" \",\"ruleSearch\":{},\"ruleToc\":{},\"ruleContent\":{}}", tips: [])
check(SourceTemplates.validate(emptyURLTpl).contains("bookSourceUrl 是空的"), "★ 空域名会报出来")
let junkTpl = SourceTemplate(id: "d", name: "乱", site: "", summary: "", json: "not json", tips: [])
check(SourceTemplates.validate(junkTpl) == ["模板 JSON 解析不了"], "★ JSON 坏了单独报")
check(SourceTemplates.decode(Data("{}".utf8)) == nil, "★ 没有 templates => nil")
check(SourceTemplates.matching("静态", in: tplList!).count == 1 && SourceTemplates.matching("找不到", in: tplList!).isEmpty, "★ 按关键词搜")

// ── ⑥ 广告模式学习（Core/AdPatternLearner.swift）──
let ad = "请记住本书首发域名：www.example.com"
let ch1 = "第一章 开始\n" + ad + "\n正文第一段\n" + ad + "\n"
let ch2 = "第二章 继续\n正文第二段\n" + ad + "\n"
let ch3 = "第三章 结束\n正文第三段\n  " + ad + "  \n"
let found = AdPatternLearner.learn(chapters: [ch1, ch2, ch3])
check(found.count == 1 && found.first?.line == ad && found.first?.chapters == 3, "★ 三章都出现的行学出来（同章重复只算 1 章）")
check(AdPatternLearner.learn(chapters: [ch1, ch2]).isEmpty, "★ 只有 2 章 => 不够 3 章不算")
check(AdPatternLearner.learn(chapters: [ch1, ch2], minChapters: 2).count >= 1, "★ minChapters 可调")
let shortTexts = ["a\n---\n", "b\n---\n", "c\n---\n"]
check(AdPatternLearner.learn(chapters: shortTexts).isEmpty, "★ 太短的行不算（<6 字）")
check(AdPatternLearner.normalizeLine("  甲   乙  ") == "甲 乙", "★ 归一化压空白")
let stripped = AdPatternLearner.strip(ch1, patterns: [ad])
check(!stripped.contains(ad) && stripped.contains("第一章 开始") && stripped.contains("正文第一段"), "★ 清掉整行广告，正文留着")
check(AdPatternLearner.strip("正文里提到 " + ad + " 这一句", patterns: [ad]).isEmpty, "★ 包含模式的行也删")
check(AdPatternLearner.strip("正文", patterns: []) == "正文", "★ 没模式 => 原样")
check(AdPatternLearner.merge(["A", "B"], ["B", "C", " "]) == ["A", "B", "C"], "★ merge 去重去空")
check(AdPatternLearner.merge([], (1...60).map { "line-" + String($0) }).count == AdPatternLearner.maxPatterns, "★ merge 封顶 40")
let bs = String(UnicodeScalar(92))
check(AdPatternLearner.escapeRegex("a.b*c") == "a" + bs + ".b" + bs + "*c", "★ 正则元字符转义")
let rule = AdPatternLearner.cleaningRule(patterns: [ad])
check(rule.hasPrefix("##(?:^|") && rule.hasSuffix(")##") && rule.contains("www") && rule.contains("(?="), "★ 净化规则是 ##正则## 形状")
check(AdPatternLearner.cleaningRule(patterns: []) == "", "★ 没模式 => 空规则")
check(AdPatternLearner.decode(AdPatternLearner.encode(["x", "y"])) == ["x", "y"], "★ 编解码往返")
let adSuite = UserDefaults(suiteName: "p3rest-ad-" + UUID().uuidString)!
AdPatternStore.save(["x"], for: "https://src.example.com", defaults: adSuite)
check(AdPatternStore.patterns(for: "https://src.example.com", defaults: adSuite) == ["x"], "★ 按来源存")
check(AdPatternStore.has("x", for: "https://src.example.com", defaults: adSuite), "★ has 查得到")
AdPatternStore.removeAll(for: "https://src.example.com", defaults: adSuite)
check(AdPatternStore.patterns(for: "https://src.example.com", defaults: adSuite).isEmpty, "★ 清空")
check(AdPatternLearner.key("o") == "adPatterns.o", "★ 键名 adPatterns.<owner>")

// ── ⑦ JS 沙盒权限（Core/JSSandboxPolicy.swift）──
let p0 = JSSandboxPolicy()
check(p0.allowNetwork && p0.allowCookies && p0.allowStorage && p0.allowHosts.isEmpty && p0.isDefault, "★ 默认全开")
check(p0.allows(host: "anything.com"), "★ 没白名单 => 都能连")
check(p0.summary == "允许：联网 / Cookie / 缓存", "★ 摘要文字")
var pOff = JSSandboxPolicy()
pOff.allowNetwork = false
check(!pOff.allows(host: "anything.com") && pOff.summary == "禁止联网", "★ 关掉联网 => 谁都不行")
let q = JSSandboxPolicy(allowNetwork: true, allowCookies: true, allowStorage: true, allowHosts: ["example.com"])
check(q.allows(host: "example.com") && q.allows(host: "api.example.com"), "★ 白名单允许自己和子域")
check(!q.allows(host: "notexample.com"), "★ 不像的那个域不行")
check(!q.allows(host: "example.com.evil.com"), "★ 后缀伪造不行")
check(q.summary.contains("仅 1 个域名"), "★ 摘要带白名单数")
check(!q.allows(host: ""), "★ 空主机 => 不行")
let jsSuite = UserDefaults(suiteName: "p3rest-js-" + UUID().uuidString)!
check(JSSandboxStore.policy(for: "x", defaults: jsSuite).isDefault, "★ 没存过 => 默认档")
JSSandboxStore.save(q, for: "x", defaults: jsSuite)
check(JSSandboxStore.policy(for: "x", defaults: jsSuite) == q, "★ 存了读回一份")
check(JSSandboxStore.allowsNetwork(id: "x", host: "api.example.com", defaults: jsSuite), "★ allowsNetwork 白名单内")
check(!JSSandboxStore.allowsNetwork(id: "x", host: "other.com", defaults: jsSuite), "★ allowsNetwork 白名单外拒")
check(JSSandboxStore.allowsStorage(id: "x", defaults: jsSuite) && JSSandboxStore.allowsCookies(id: "x", defaults: jsSuite), "★ 存储 / Cookie 开关")
JSSandboxStore.reset(for: "x", defaults: jsSuite)
check(JSSandboxStore.policy(for: "x", defaults: jsSuite).isDefault, "★ 重置 => 回到默认")
check(JSSandboxStore.policy(for: "", defaults: jsSuite).isDefault, "★ 空 id 不崩")
check(JSSandboxStore.prefix == "jsSandbox.", "★ 键前缀")

// ── ⑧ 定时巡检（Core/SourcePatrol.swift）──
let patrol = UserDefaults(suiteName: "p3rest-patrol-" + UUID().uuidString)!
check(!SourcePatrol.isEnabled(defaults: patrol), "★ 定时巡检默认关")
check(SourcePatrol.intervalHours(defaults: patrol) == 24, "★ 默认 24 小时")
check(!SourcePatrol.due(now: Date(), defaults: patrol), "★ 没开 => 不跑")
check(SourcePatrol.intervalChoices == [6, 12, 24, 72], "★ 四档间隔")
check(SourcePatrol.clampInterval(0) == 1 && SourcePatrol.clampInterval(9999) == 168, "★ 间隔夹 1…168")
patrol.set(true, forKey: SourcePatrol.enabledKey)
check(SourcePatrol.due(now: Date(), defaults: patrol), "★ 开了 + 从没跑过 => 该跑")
let now = Date(timeIntervalSince1970: 1_800_000_000)
SourcePatrol.setLastRun(now, defaults: patrol)
check(SourcePatrol.lastRun(defaults: patrol)?.timeIntervalSince1970 == now.timeIntervalSince1970, "★ 上次跑的时间能存能读")
check(!SourcePatrol.due(now: now.addingTimeInterval(3600), defaults: patrol), "★ 跑过 1 小时 => 还没到点")
check(SourcePatrol.due(now: now.addingTimeInterval(24 * 3600 + 1), defaults: patrol), "★ 过 24 小时 => 到点")
check(SourcePatrol.secondsUntilNext(now: now, defaults: patrol) == 24 * 3600, "★ 刚跑完 => 还有 24 小时")
check(SourcePatrol.nextRunText(now: now.addingTimeInterval(3 * 3600 + 20 * 60), defaults: patrol).contains("还有 20 小时"), "★ 人话：还有 N 小时")
check(SourcePatrol.nextRunText(now: now.addingTimeInterval(25 * 3600), defaults: patrol).contains("到点了"), "★ 到点的人话")
patrol.set(6, forKey: SourcePatrol.intervalKey)
check(SourcePatrol.intervalHours(defaults: patrol) == 6, "★ 改 6 小时生效")
SourcePatrol.setLastSummary("巡检 40 个源 · 正常 38 · 失效 2（新增 1）", defaults: patrol)
check(SourcePatrol.lastSummary(defaults: patrol).contains("失效 2"), "★ 上次结果能存能读")
check(SourcePatrol.summary(total: 40, ok: 38, dead: 2, newDead: 1) == "巡检 40 个源 · 正常 38 · 失效 2（新增 1）", "★ 摘要格式")
check(SourcePatrol.summary(total: 40, ok: 40, dead: 0, newDead: 0) == "巡检 40 个源 · 正常 40 · 失效 0", "★ 没新增就不带括号")

print("")
print("通过 " + String(pass) + " / 失败 " + String(fail))
exit(fail == 0 ? 0 : 1)
