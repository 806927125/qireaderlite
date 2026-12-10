import Foundation

// ⭐⭐⭐⭐⭐ 门禁：**`loginHeader` 槽的自愈**（2026-11-24 真机「Token 格式错误」真凶）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **真机链路**（书山聚合 v6 发现页 toast「Token 格式错误」）⭐⭐⭐：
//   ① 站方把 **token 本身** 存进 `loginHeader`（`source.putLoginHeader(token)`）⭐⭐⭐
//   ② 宿主 UI 的「🍅番茄 sessionid」兜底**也**写**同一个槽**（`"Cookie: sessionid=xxx"`）⭐⭐⭐
//   ③ ⇒ **番茄那次写把 token 冲掉** ⇒ ⇒ 站方把整串当 token 发出去 ⭐⭐⭐
//   ④ ⇒ 站方解不出 base64 ⇒ ⇒ 回「**Token 格式错误**」⭐⭐⭐⭐⭐
//
// ⭐⭐⭐ **本门禁验的是「自愈」**：用户的设备上**已经被污染了**（槽里是 `"Cookie: …"`）⭐⭐⭐
//   ⇒ 必须**不用重装源、不用重登**就能自己恢复 ⇒ ⇒ 每个 op 都要清一次 ⭐⭐⭐
//   ⇒ 而**站方自己的 token（裸 base64）绝不能被清掉** ⭐⭐⭐

var pass = 0
var fail = 0
func ok(_ cond: Bool, _ msg: String) {
    if cond { pass += 1; print("  ✓ \(msg)") }
    else { fail += 1; print("  ✗ \(msg)") }
}

let url = "https://probe.example/source"

// ── ① 宿主旧格式 ⇒ 必须被清掉 ───────────────────────────────────
SourceVariables.setLoginHeader("Cookie: sessionid=746ae55b0ff1d7daf54c9fc1c860a62d", for: url)
ok(SourceVariables.loginHeader(for: url).hasPrefix("Cookie: "), "先放一个宿主旧格式的值")
ok(SourceVariables.isLegacyCookieLoginHeader(SourceVariables.loginHeader(for: url)), "判据说它是旧格式")
ok(SourceVariables.clearLegacyCookieLoginHeader(for: url), "⭐ 自愈：报告「清掉了」")
ok(SourceVariables.loginHeader(for: url).isEmpty, "⭐ 自愈：槽里空了（站方下次拿到的就是空）")

// ── ② ⭐⭐⭐ 站方自己的 token **绝不能**被误清 ────────────────────
let realToken = "QUJDREVGR0hJSktM"
SourceVariables.setLoginHeader(realToken, for: url)
ok(!SourceVariables.clearLegacyCookieLoginHeader(for: url), "⭐ 站方 token 不该被当成旧格式")
ok(SourceVariables.loginHeader(for: url) == realToken, "⭐ 站方 token 原样还在")

// ── ③ 别的形态也不能误判（JSON 形态的 loginHeader 是合法用法）────
let jsonHeader = "{\"Authorization\":\"Bearer abc\"}"
SourceVariables.setLoginHeader(jsonHeader, for: url)
ok(!SourceVariables.clearLegacyCookieLoginHeader(for: url), "⭐ JSON 形态的 loginHeader 不该被清")
ok(SourceVariables.loginHeader(for: url) == jsonHeader, "⭐ JSON 形态原样还在")

// ── ④ 空值不报错 ────────────────────────────────────────────────
SourceVariables.setLoginHeader("", for: url)
ok(!SourceVariables.clearLegacyCookieLoginHeader(for: url), "空值不该报「清掉了」")
ok(SourceVariables.loginHeader(for: url).isEmpty, "空值就是空")

// ── ⑤ ⭐ 清理后，源 URL 为空时也不能崩 ──────────────────────────
ok(!SourceVariables.clearLegacyCookieLoginHeader(for: ""), "空 sourceUrl 不崩、也不报告清理")

// ── ⑥ ⭐⭐⭐ **token 存了多久**（2026-12-11 真机「面板说已就绪却 403」）────
//   ⇒ 症状：面板显示「Token:已就绪」但站方回 **403** ⇒ 用户只会反复重试 ⇒ 不知道是**过期**了
//   ⇒ 聚合源令牌常见 **3 天**有效期 ⇒ 槽里必须记下「**值变了**的时刻」⇒ 提示才能说「存了 N 天」⭐⭐⭐
SourceVariables.setLoginHeader("tok-new", for: url)
ok(SourceVariables.loginHeaderAge(for: url) != nil, "⭐ 写进槽 ⇒ 记下了时刻（年龄可查）")
// ⚠️⚠️ **同一个值再写一遍 ⇒ 时刻不许被刷新** ⭐⭐⭐
//   否则每个 op 把同一个值回写一遍 ⇒ 时刻永远是「刚刚」⇒ 年龄永远是 0 ⇒ 这条提示就成了摆设⭐⭐⭐
let atKey = "cache_loginHeaderAt_" + url
UserDefaults.standard.set(Date().timeIntervalSince1970 - 5 * 86400, forKey: atKey)
SourceVariables.setLoginHeader("tok-new", for: url)          // 同值回写
let ageAfter = SourceVariables.loginHeaderAge(for: url) ?? 0
ok(ageAfter > 4 * 86400, "⭐⭐⭐ 同值回写 ⇒ 时刻不被刷新（年龄仍是 5 天，不是 0）")
// 值变了 ⇒ 时刻刷新（= token 刚刷新过）
SourceVariables.setLoginHeader("tok-newer", for: url)
ok((SourceVariables.loginHeaderAge(for: url) ?? 999) < 60, "⭐⭐⭐ 值变了 ⇒ 时刻刷新（年龄归零 ⇒ token 刚拿到）")
// 清空 ⇒ 时刻也清掉（不许留个旧年龄骗人）
SourceVariables.setLoginHeader("", for: url)
ok(SourceVariables.loginHeaderAge(for: url) == nil, "⭐ 清空槽 ⇒ 时刻也清掉")

print(pass > 0 && fail == 0 ? "ALL PASS" : "HAS FAILURE")
exit(fail == 0 ? 0 : 1)
