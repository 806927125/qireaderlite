import Foundation

// ⭐⭐⭐⭐⭐ 门禁：**日志脱敏**（2026-12-11 · 照抄 Leaflow 的做法）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ 两条**同等重要** ⭐⭐⭐：
//   ① **凭据必须被抹掉**（token / cookie / bearer / sessionid / JSON 里的 token…）
//   ② **我们自己的诊断行不许被误伤**（否则「证据没了」⇒ 排查直接瞎）⭐⭐⭐
//      · `登录头(token)：长度=155 base64=否`（讲的是长度，不是凭据）
//      · `token=有(245字)`（讲的是「有」，不是 token 本体）
//      · `登录头槽里的「Cookie」被源级 header 盖掉了`

var pass = 0
var fail = 0
func ok(_ cond: Bool, _ msg: String, _ detail: String = "") {
    if cond { pass += 1; print("  ✓ \(msg)") }
    else { fail += 1; print("  ✗ \(msg)  → \(detail)") }
}

// ── ① 凭据必须被抹掉 ────────────────────────────────────────────
ok(LogRedactor.redact("token=QUJDREVGR0hJSktM") == "token=***",
   "① token=… ⇒ 抹掉", LogRedactor.redact("token=QUJDREVGR0hJSktM"))
ok(LogRedactor.redact("refresh_token=abcdefghij") == "refresh_token=***",
   "① refresh_token=… ⇒ 抹掉", LogRedactor.redact("refresh_token=abcdefghij"))
ok(LogRedactor.redact("accessToken=abcdefghij") == "accessToken=***",
   "① accessToken=… ⇒ 抹掉", LogRedactor.redact("accessToken=abcdefghij"))
ok(LogRedactor.redact("sessionid=YWJjZA==") == "sessionid=***",
   "① sessionid=… ⇒ 抹掉", LogRedactor.redact("sessionid=YWJjZA=="))
ok(LogRedactor.redact("{\"token\":\"QUJDREVG\"}") == "{\"token\":\"***\"}",
   "① JSON 里的 token ⇒ 抹掉", LogRedactor.redact("{\"token\":\"QUJDREVG\"}"))
ok(LogRedactor.redact("{\"cookie\":\"a=b\"}") == "{\"cookie\":\"***\"}",
   "① JSON 里的 cookie ⇒ 抹掉", LogRedactor.redact("{\"cookie\":\"a=b\"}"))
ok(LogRedactor.redact("Authorization: Bearer eyJhbGciOiJIUzI1NiJ9") == "Authorization: Bearer ***",
   "① Authorization: Bearer … ⇒ 抹掉", LogRedactor.redact("Authorization: Bearer eyJhbGciOiJIUzI1NiJ9"))
ok(LogRedactor.redact("Cookie: sessionid=abc; a=b") == "Cookie: ***",
   "① Cookie: 整行值 ⇒ 抹掉", LogRedactor.redact("Cookie: sessionid=abc; a=b"))
ok(!LogRedactor.redact("站方原话：token=QUJDREVGR0hJSktM 已保存").contains("QUJDREVGR0hJSktM"),
   "① 站方原话里的 token 也不能漏", LogRedactor.redact("站方原话：token=QUJDREVGR0hJSktM 已保存"))

// ── ② ⭐⭐⭐ 我们自己的诊断行不许被误伤 ⭐⭐⭐ ─────────────────────
let diag1 = "登录头(token)：长度=155 base64=否"
ok(LogRedactor.redact(diag1) == diag1, "② 诊断行「长度/base64」原样保留", LogRedactor.redact(diag1))
let diag2 = "[登录] 站方写入的书源变量：aid=1 account_id=2 token=有(245字)"
ok(LogRedactor.redact(diag2) == diag2, "② 诊断行「token=有(245字)」原样保留（讲的是有没有，不是凭据）",
   LogRedactor.redact(diag2))
let diag3 = "⚠️ [登录头] 登录头槽里的「Cookie」被源级 header 盖掉了（源方的值优先）"
ok(LogRedactor.redact(diag3) == diag3, "② 诊断行「「Cookie」被盖掉」原样保留", LogRedactor.redact(diag3))
let diag4 = "ℹ️ [explore] 登录头形态：JSON 头表（头名: authorization）长度=155"
ok(LogRedactor.redact(diag4) == diag4, "② 诊断行「形态 + 头名 + 长度」原样保留", LogRedactor.redact(diag4))

// ── ③ 结构保留（抹值不抹结构）───────────────────────────────────
let r = LogRedactor.redact("loginHeader={\"authorization\":\"Bearer eyJhbGciOiJIUzI1NiJ9\"}")
ok(r.contains("loginHeader=") && r.contains("authorization"), "③ 结构还在（能看出「有个 authorization 头」）", r)
ok(!r.contains("eyJhbGciOiJIUzI1NiJ9"), "③ 值没了", r)

print("\n\(fail == 0 ? "✅" : "❌") 通过 \(pass) / 失败 \(fail)")
exit(fail == 0 ? 0 : 1)
