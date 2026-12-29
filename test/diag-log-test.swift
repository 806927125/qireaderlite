import Foundation

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) { if c { pass += 1; print("  ✓", m) } else { fail += 1; print("  ✗", m) } }

// ① 解析 `[HH:mm:ss.SSS] [步骤] 内容`
let e1 = DiagLogParser.parse(line: "[18:47:28.945] [搜索] [searchBook] 0 本 ⇒ 判定=规则未匹配")
ok(e1.time == "18:47:28.945", "① 解析时间戳")
ok(e1.module == "搜索", "① 解析模块（步骤）")
ok(e1.message.hasPrefix("[searchBook] 0 本"), "① 内容原样")
ok(e1.level == .debug, "① 普通行 ⇒ 调试级")

// ② 级别判定
ok(DiagLogParser.parse(line: "[10:00:00.000] [引擎] 新引擎跑「search」失败：超时").level == .error, "② 失败/超时 ⇒ 错误")
ok(DiagLogParser.parse(line: "[10:00:00.000] [引擎] ⚠️ 站方 JS 死循环").level == .warning, "② ⚠️/警告 ⇒ 警告")
ok(DiagLogParser.parse(line: "[10:00:00.000] [引擎] ℹ️ 登录头形态：头表").level == .info, "② ℹ️ ⇒ 信息")
ok(DiagLogParser.parse(line: "[10:00:00.000] [引擎] [引擎] 主链路使用新 Swift 引擎").level == .info, "② [引擎] 开头 ⇒ 信息")
ok(DiagLogParser.level(of: "❌ 非法") == .error, "② ❌ ⇒ 错误")
ok(DiagLogParser.level(of: "结果不可信：书单 0 本") == .warning, "② 不可信 ⇒ 警告")

// ③ 解析不成格式的行（兜底）
let e2 = DiagLogParser.parse(line: "随便一条没有时间戳的日志")
ok(e2.time == "" && e2.module == "通用", "③ 没时间戳/模块 ⇒ 兜底 通用")
ok(e2.message == "随便一条没有时间戳的日志", "③ 内容不丢")
let e3 = DiagLogParser.parse(line: "[10:00:00.000] 没有括号模块")
ok(e3.module == "通用" && e3.time == "10:00:00.000", "③ 时间戳有、模块缺 ⇒ 通用")

// ④ 筛选 + counts
let entries = DiagLogParser.parse(lines: [
    "[10:00:00.000] [搜索] 开始搜索 都市",
    "[10:00:00.100] [搜索] ⚠️ 结果不可信：书单 0 本",
    "[10:00:00.200] [引擎] 新引擎跑「search」失败：超时",
    "[10:00:01.000] [目录] 共 589 章",
])
let counts = DiagLogParser.counts(entries)
ok(entries.count == 4, "④ parse(lines:) 条数")
ok(counts[.warning] == 1 && counts[.error] == 1 && (counts[.info] ?? 0) == 0 && counts[.debug] == 2, "④ counts 分级计数")
ok(DiagLogParser.filter(entries, level: nil).count == 4, "④ level nil ⇒ 全部")
ok(DiagLogParser.filter(entries, level: .warning).count == 1, "④ 只筛警告")
ok(DiagLogParser.filter(entries, level: nil, keyword: "目录").count == 1, "④ 关键词命中模块")
ok(DiagLogParser.filter(entries, level: nil, keyword: "超时").count == 1, "④ 关键词命中内容")
ok(DiagLogParser.filter(entries, level: .warning, keyword: "超时").count == 0, "④ 级别 + 关键词 同时生效")
ok(DiagLogParser.filter(entries, level: nil, keyword: "  目录 ").count == 1, "④ 关键词去空白")
ok(DiagLogParser.filter(entries, level: nil, keyword: "目录").first?.message == "共 589 章", "④ 过滤后顺序不变")

// ⑤ line 格式（与 Leaflow 系统日志同款）
ok(entries[1].line == "[10:00:00.100] ⚠️ [搜索] ⚠️ 结果不可信：书单 0 本", "⑤ line = [时间] emoji [模块] 内容")
ok(DiagLevel.allCases.map { $0.emoji } == ["🔍", "ℹ️", "⚠️", "❌"], "⑤ 四级 emoji（🔍/ℹ️/⚠️/❌）")

// ⑥ JS 控制台缓冲（上限 200）
JSConsoleLog.clear()
for i in 0..<205 { JSConsoleLog.add(sourceKey: "k", message: "log\(i)") }
ok(JSConsoleLog.count() == 200, "⑥ JS 控制台上限 200 条")
ok(JSConsoleLog.all().first == "log5", "⑥ 只留最近的")
JSConsoleLog.clear()
ok(JSConsoleLog.count() == 0, "⑥ clear")

// ⑦ 页源码捕获
SourcePageCapture.clear()
SourcePageCapture.store(kind: "search", url: "https://a/s?k=1", finalURL: "https://a/s?k=1", status: "200", body: "<html>search</html>")
SourcePageCapture.store(kind: "toc", url: "https://a/toc", finalURL: "", status: "200", body: "目录页")
ok(SourcePageCapture.page("search")?.body == "<html>search</html>", "⑦ 存 search 页源码")
ok(SourcePageCapture.page("toc")?.finalURL == "https://a/toc", "⑦ finalURL 空 ⇒ 回落 url")
ok(SourcePageCapture.page("content") == nil, "⑦ 没采过的阶段 ⇒ nil（菜单置灰）")
SourcePageCapture.store(kind: "search", url: "https://a/s?k=2", finalURL: "https://a/s?k=2", status: "200", body: "<html>2</html>")
ok(SourcePageCapture.page("search")?.body == "<html>2</html>", "⑦ 同阶段只留最后一次")
SourcePageCapture.store(kind: "toc", url: "", finalURL: "", status: "", body: "")
ok(SourcePageCapture.page("toc")?.body == "目录页", "⑦ 空 body 不覆盖")
SourcePageCapture.store(kind: "", url: "u", finalURL: "u", status: "200", body: "x")
ok(SourcePageCapture.page("") == nil, "⑦ 空 kind 不存")
ok(SourcePageCapture.kinds == ["search", "discover", "detail", "toc", "content"], "⑦ 五阶段 kind 顺序")
SourcePageCapture.clear()
ok(SourcePageCapture.page("search") == nil, "⑦ clear")

print("\n\(fail == 0 ? "✅" : "❌") 通过 \(pass) / 失败 \(fail)\n")
exit(fail == 0 ? 0 : 1)
