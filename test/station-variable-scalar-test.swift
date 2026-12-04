import Foundation

// ⭐⭐⭐⭐⭐ **真跑：站方变量写【标量 token】必须留着**（2026-12-04 真机实证）⭐⭐⭐⭐⭐
//   真机症状（UAA 四合一）：「获取Token」成功后再点「查询Token」永远报「请输入有效token」
//   根因：mergeStationVariable 用 decodeStringMap(value).isEmpty 判空
//         ⇒ 标量 token 解不出 map ⇒ 被当成「站方清空了这一格」⇒ **token 每次写进去就被清掉**
var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String, _ extra: String = "") {
    if c { pass += 1; print("  ✓ \(m)") }
    else { fail += 1; print("  ✗ \(m)\(extra.isEmpty ? "" : "  → \(extra)")") }
}

let token = "eyJhbGciOiJIUzI1NiJ9." + String(repeating: "a", count: 90)

// ① ⭐ 标量 token 写进去必须还在
let u1 = "https://scalar-1.example/book"
SourceVariables.mergeStationVariable(token, for: u1)
let got1 = SourceVariables.variable(for: u1)
ok(got1 == token, "① 标量 token 写进去原样留着（不被当成空清掉）", "实际长度=\(got1.count)")
ok(got1.count > 60, "① 长度 > 60（站方 queryToken 的判据）", "长度=\(got1.count)")

// ② 站方真的清空（空串 / 纯空白）⇒ 清空
let u2 = "https://scalar-2.example/book"
SourceVariables.mergeStationVariable(token, for: u2)
SourceVariables.mergeStationVariable("", for: u2)
ok(SourceVariables.variable(for: u2).isEmpty, "② 空串 ⇒ 真清空")
SourceVariables.mergeStationVariable(token, for: u2)
SourceVariables.mergeStationVariable("   \n ", for: u2)
ok(SourceVariables.variable(for: u2).isEmpty, "② 纯空白 ⇒ 也算清空")

// ③ map 形态仍整份写穿（柴阅语义）
let u3 = "https://scalar-3.example/book"
SourceVariables.mergeStationVariable("{\"server\":\"a\"}", for: u3)
ok(SourceVariables.variable(for: u3).contains("server"), "③ map 仍能写进去")
SourceVariables.mergeStationVariable("{\"server\":\"b\",\"tab\":\"小说\"}", for: u3)
let m3 = SourceVariables.variable(for: u3)
// ⚠️ 必须精确比 "server":"b"（变异 D 实证：只查 contains("b") 会被 "tab" 里的字母 b 骗过去 ⇒ 假绿）⭐⭐⭐
ok(m3.contains("\"server\":\"b\"") && m3.contains("\"tab\""), "③ map 整份写穿（新值赢）", m3)

// ④ 形态证据：站方写标量 ⇒ 记成 credential（⇒ 宿主不会往这一格塞 map）
let u4 = "https://scalar-4.example/book"
SourceVariables.mergeStationVariable(token, for: u4)
ok(SourceVariables.form(for: u4, jsLib: nil) == .credential, "④ 站方写标量 ⇒ 形态记为 credential")

print("通过 \(pass) / 失败 \(fail)")
exit(fail == 0 ? 0 : 1)
