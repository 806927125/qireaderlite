import Foundation

// ⭐⭐⭐⭐⭐ **门禁：登录头槽的「形态判定 + 注入规则」**（2026-12-11 真机「登录还是有 bug」根因）⭐⭐⭐⭐⭐
//
// ⚠️⚠️⚠️ **这个文件会被编译两次** ⭐⭐⭐：
//   ① 引擎侧：`LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift`（权威实现）
//   ② 宿主侧：`QiReaderLite/Core/LoginHeaderShape.swift`（宿主副本）
//   ⇒ 两份跑**同一份语料** ⇒ 输出必须**逐字相同**（run-swift-tests.sh 里 diff）⭐⭐⭐
//   ⇒ 否则又是「三套语义」的老毛病：宿主探针算出的头 ≠ 引擎真机发的头 ⭐⭐⭐
//   ⇒ 用户看到的就是「自检说已登录、真机却 403」⇒ 白折腾 ⭐⭐⭐
//
// ⭐⭐⭐ **钉死的语义**（站方的三种写法都要认）：
//   · JSON 头表 `{"authorization":"Bearer x"}` ⇒ **注入**成请求头
//   · 头部行 `Cookie: sessionid=…` ⇒ **注入**成请求头
//   · 裸凭据（站方 token 本体 / JWT / 带引号）⇒ **不注入**（没有头名 ⇒ 乱猜会把凭据发到错域名）
//     ⇒ 站方自己的 header JS 用 `source.getLoginHeader()` 取（那是唯一知道站方要什么头的地方）⭐⭐⭐

var pass = 0
var fail = 0
func ok(_ cond: Bool, _ msg: String) {
    if cond { pass += 1; print("  ✓ \(msg)") }
    else { fail += 1; print("  ✗ \(msg)") }
}

/// 语料：形态 → 期望注入的头名（**有序** ⇒ 两份实现逐字可比）
struct Case {
    let raw: String?
    let label: String
    let kind: String
    let injected: [String]
}

let cases: [Case] = [
    Case(raw: nil, label: "nil", kind: "empty", injected: []),
    Case(raw: "", label: "空串", kind: "empty", injected: []),
    Case(raw: "   \n  ", label: "纯空白", kind: "empty", injected: []),
    Case(raw: "{\"authorization\":\"Bearer x\"}", label: "JSON头表", kind: "jsonMap", injected: ["authorization"]),
    Case(raw: "{\"Cookie\":\"sessionid=1\"}", label: "JSON头表Cookie", kind: "jsonMap", injected: ["Cookie"]),
    Case(raw: "Cookie: sessionid=1", label: "头部行", kind: "headerLines", injected: ["Cookie"]),
    Case(raw: "Cookie: sessionid=1\nAuthorization: Bearer y", label: "头部行两个", kind: "headerLines", injected: ["Authorization", "Cookie"]),
    Case(raw: "QUJDREVGR0hJSktM", label: "裸base64", kind: "token", injected: []),
    Case(raw: "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig", label: "JWT", kind: "token", injected: []),
    Case(raw: "\"QUJDREVGR0hJSktM\"", label: "带引号的token", kind: "token", injected: []),
]

for c in cases {
    let kind = LoginHeaderShape.classify(c.raw).rawValue
    let map = LoginHeaderShape.headerMap(c.raw)
    let keys = map.keys.sorted()
    ok(kind == c.kind, "「\(c.label)」形态 = \(c.kind)（实际 \(kind)）")
    ok(keys == c.injected, "「\(c.label)」注入的头 = \(c.injected)（实际 \(keys)）")
    // ⭐⭐⭐ 描述里**不许出现凭据内容**（日志会落盘）⭐⭐⭐
    let d = LoginHeaderShape.describe(c.raw)
    if let raw = c.raw, !raw.isEmpty {
        ok(!d.contains(raw), "「\(c.label)」的描述不含凭据内容")
    }
    // ⭐⭐⭐ 规范行：两份实现必须逐字相同（run-swift-tests.sh 里 diff 两份输出）⭐⭐⭐
    print("CASE \(c.label) | \(kind) | \(keys.joined(separator: ",")) | \(d)")
}

// ── ⭐⭐⭐ 裸凭据**不许**变成请求头（最关键的一条）⭐⭐⭐
//   ⇒ 栖阅 §9.2 说「自动注入到每次请求头」，但裸 token 没有头名 ⇒ 硬猜会把凭据发到**错的域名**⭐⭐⭐
ok(LoginHeaderShape.headerMap("QUJDREVGR0hJSktM").isEmpty, "⭐⭐⭐ 裸凭据不注入成请求头（没有头名 ⇒ 不乱猜）")
ok(LoginHeaderShape.headerMap("Cookie: sessionid=1")["Cookie"] == "sessionid=1", "⭐⭐⭐ 头部行会注入成请求头")
ok(LoginHeaderShape.headerMap("{\"authorization\":\"Bearer x\"}")["authorization"] == "Bearer x", "⭐⭐⭐ JSON 头表会注入成请求头")

print("\n\(fail == 0 ? "✅" : "❌") 通过 \(pass) / 失败 \(fail)")
exit(fail == 0 ? 0 : 1)
