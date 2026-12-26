import Foundation

// =============================================================================
// 青少年模式（TeenMode）+ 生词本（VocabStore）行为探针
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── TeenMode ──
// 先清干净（门禁与沙盒共用 UserDefaults）
UserDefaults.standard.removeObject(forKey: TeenMode.enabledKey)
UserDefaults.standard.removeObject(forKey: TeenMode.pinHashKey)
UserDefaults.standard.removeObject(forKey: TeenMode.limitKey)

check(TeenMode.validPin("1234") && TeenMode.validPin("0000"), "★ 合法密码：4 位数字")
check(!TeenMode.validPin("123") && !TeenMode.validPin("12345") && !TeenMode.validPin("12a4") && !TeenMode.validPin("１２３４"), "★ 非法密码：位数不对 / 含字母 / 全角数字")
check(TeenMode.hashPin("1234").count == 64 && TeenMode.hashPin("1234") != "1234" && TeenMode.hashPin("1234") != TeenMode.hashPin("1235"), "★ 密码只存加盐 SHA256（64 hex，且不同密码哈希不同）")
check(TeenMode.clampLimit(0) == 40 && TeenMode.clampLimit(5) == 10 && TeenMode.clampLimit(300) == 240 && TeenMode.clampLimit(30) == 30, "★ 上限夹取：0⇒40 / 5⇒10 / 300⇒240 / 30⇒30")
check(!TeenMode.isEnabled && !TeenMode.hasPin, "★ 初始：未开启、无密码")

check(!TeenMode.enable(pin: "12", limitMinutes: 45), "★ 密码不合法 ⇒ 开不了")
check(!TeenMode.isEnabled, "★ 密码不合法后仍未开启")
check(TeenMode.enable(pin: "1234", limitMinutes: 45), "★ 合法密码 ⇒ 开启成功")
check(TeenMode.isEnabled && TeenMode.hasPin, "★ 已开启且有密码")
check(TeenMode.limitMinutes == 45, "★ 上限记下 45 分钟")
check(TeenMode.verify("1234"), "★ 密码对 ⇒ verify 通过")
check(!TeenMode.verify("1111") && !TeenMode.verify("123"), "★ 密码错 / 格式不对 ⇒ verify 不过")
TeenMode.setLimit(300)
check(TeenMode.limitMinutes == 240, "★ 调上限 300 ⇒ 夹到 240")
TeenMode.setLimit(0)
check(TeenMode.limitMinutes == 40, "★ 调上限 0 ⇒ 回到默认 40")
TeenMode.setLimit(40)

let cal = Calendar(identifier: .gregorian)
let day = cal.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 12))!
let k = TeenMode.dayKey(day)
check(k == "2026-01-05", "★ 日期键 yyyy-MM-dd")
check(TeenMode.remainingMinutes(seconds: [k: 1800], on: day) == 10, "★ 读了 30 分钟 / 上限 40 ⇒ 还剩 10")
check(TeenMode.remainingMinutes(seconds: [k: 2700], on: day) == 0, "★ 读超了 ⇒ 还剩 0（不出现负数）")
check(TeenMode.remainingMinutes(seconds: [:], on: day) == 40, "★ 今天还没读 ⇒ 还剩 40")
check(TeenMode.blockReason(seconds: [k: 2400], on: day)?.contains("40") == true, "★ 读满 40 分钟 ⇒ 开书被拦（说人话）")
check(TeenMode.blockReason(seconds: [k: 600], on: day) == nil, "★ 只读 10 分钟 ⇒ 不拦")
check(TeenMode.blockReason(seconds: ["2026-01-04": 99999], on: day) == nil, "★ 昨天读超不影响今天")

check(!TeenMode.disable(pin: "0000") && TeenMode.isEnabled, "★ 关闭要密码：错密码关不掉")
check(TeenMode.disable(pin: "1234"), "★ 对密码 ⇒ 关闭成功")
check(!TeenMode.isEnabled && !TeenMode.hasPin, "★ 关闭后状态清干净")
check(TeenMode.remainingMinutes(seconds: [k: 1800], on: day) == -1, "★ 没开模式 ⇒ 剩余 -1（不限）")
check(TeenMode.blockReason(seconds: [k: 99999], on: day) == nil, "★ 没开模式 ⇒ 永不拦")
check(TeenMode.limitMinutes == 40, "★ 关闭后上限回默认 40")

// ── VocabStore ──
VocabStore.clear()
check(VocabStore.load().isEmpty && UserDefaults.standard.integer(forKey: VocabStore.countKey) == 0, "★ 清空后 0 条")
check(VocabStore.normalize("  foo\n\nbar  ") == "foo bar", "★ 规整：换行/多空格压单空格 + 去首尾")
check(VocabStore.normalize("   ") == "", "★ 全空白 ⇒ 空")
check(VocabStore.normalize(String(repeating: "字", count: 30)).count == 24, "★ 太长（30 字）⇒ 只取 24 字")
check(VocabStore.normalize("abcd", maxLen: 2) == "ab", "★ 自定义 maxLen 生效")
check(!VocabStore.add(word: "   ") && VocabStore.load().isEmpty, "★ 空词条 ⇒ 不入库")

check(VocabStore.add(word: "ephemeral", book: "长夜", chapter: "第1章 开端", time: 100), "★ 加一条词")
check(VocabStore.load().count == 1 && UserDefaults.standard.integer(forKey: VocabStore.countKey) == 1, "★ 入库 1 条 + 计数键同步")
check(VocabStore.load().first?.word == "ephemeral", "★ 读回词条")
check(VocabStore.add(word: "Ephemeral", book: "别的书", chapter: "", time: 200), "★ 同词不同大小写 ⇒ 更新")
let afterDup = VocabStore.load()
check(afterDup.count == 1 && afterDup.first?.time == 200 && afterDup.first?.word == "Ephemeral", "★ 去重（不区分大小写）+ 更新时间")
check(VocabStore.add(word: "第二个词", time: 300), "★ 加第二条")
let two = VocabStore.load()
check(two.count == 2 && two[0].word == "第二个词" && two[1].word == "Ephemeral", "★ 新词排最前（新 → 旧）")
check(VocabStore.contains("EPHEMERAL") && !VocabStore.contains("不存在"), "★ contains 不区分大小写")
VocabStore.remove(word: "ephemeral")
check(VocabStore.load().count == 1 && !VocabStore.contains("ephemeral"), "★ remove 删掉（大小写不敏感）")
VocabStore.clear()
VocabStore.add(word: "apple", book: "书", chapter: "章", time: 1)
VocabStore.add(word: "banana", time: 2)
let exp = VocabStore.exportText()
check(exp == "banana\napple ——《书》 · 章", "★ 导出：一行一条，带书/章；没书的只有词")
for i in 0..<(VocabStore.limit + 5) {
    VocabStore.add(word: "w\(i)", time: Double(i))
}
let full = VocabStore.load()
check(full.count == VocabStore.limit, "★ 超过上限 ⇒ 只留 500 条")
check(full.first?.word == "w\(VocabStore.limit + 4)" && full.last?.word == "w5", "★ 留最新的、丢最旧的")
VocabStore.clear()
check(VocabStore.load().isEmpty && UserDefaults.standard.integer(forKey: VocabStore.countKey) == 0, "★ clear 清空")
check(VocabStore.exportText() == "", "★ 空库导出空串")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
