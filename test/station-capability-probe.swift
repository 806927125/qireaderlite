// ⭐⭐⭐⭐⭐ **柴阅 store 映射层的【行为级】探针**（2026-11-30）⭐⭐⭐⭐⭐
//
// 跑法（由 test/station-capability-audit.test.js 编译并执行）：
//   swiftc -swift-version 5 ChaiyueStoreMapping.swift station-capability-probe.swift -o probe
//
// ⚠️⚠️⚠️ **为什么要【行为级】而不是文本匹配** ⭐⭐⭐⭐⭐
//   这一层（柴阅 store 键 ⇄ 轻阅槽）是移植里**最容易出错**的地方：
//   漏映射 ⇒ 解锁态存不下来 ⇒ 下次又是未解锁 ⇒ **发现页 0 分类**
//   （这正是 build297–302 反复踩的坑）⇒ ⇒ **必须有门禁** ⭐⭐⭐
//   而「漏映射」是**语义错**，文本匹配抓不到 ⇒ ⇒ **必须真跑** ⭐⭐⭐
//
// ⚠️ **为什么能单独编译**：`ChaiyueStoreMapping.swift` **只 import Foundation**
//   ⇒ 不依赖任何包 ⇒ Linux 沙盒里 `swiftc` 直接编 ⇒ 门禁 3 秒就能验 ⭐⭐⭐
import Foundation

var failures = 0
var checks = 0

func check(_ name: String, _ cond: Bool, _ detail: String = "") {
    checks += 1
    if cond {
        print("OK   \(name)")
    } else {
        failures += 1
        print("BAD  \(name)\(detail.isEmpty ? "" : "  → \(detail)")")
    }
}

// ── CASE 名单（供门禁比对宿主 switch 是否漏 case）──
print("CASE stationVariable")
print("CASE sourceVar")
print("CASE loginInfo")
print("CASE loginHeader")
print("CASE deviceID")
print("CASE plainCache")
print("CASE opaque")

// ── ① 键路由：每个前缀 ⇒ 对应的 Slot ──────────────────────────────
if case .deviceID = ChaiyueStoreMapping.slot(forChaiyueKey: "__deviceID") {
    check("设备ID键（无 cache_ 前缀）不被当缓存", true)
} else {
    check("设备ID键（无 cache_ 前缀）不被当缓存", false, "被路由成别的槽了")
}

if case .stationVariable(let k) = ChaiyueStoreMapping.slot(forChaiyueKey: "cache_sourceVariable_https://a.com/s") {
    check("站方变量（整串）路由正确", k == "https://a.com/s", "得到 \(k)")
} else {
    check("站方变量（整串）路由正确", false)
}

if case .loginInfo(let k) = ChaiyueStoreMapping.slot(forChaiyueKey: "cache_userInfo_https://a.com/s") {
    check("登录信息路由正确", k == "https://a.com/s", "得到 \(k)")
} else {
    check("登录信息路由正确", false)
}

if case .loginHeader(let k) = ChaiyueStoreMapping.slot(forChaiyueKey: "cache_loginHeader_https://a.com/s") {
    check("登录头路由正确", k == "https://a.com/s", "得到 \(k)")
} else {
    check("登录头路由正确", false)
}

if case .plainCache(let k) = ChaiyueStoreMapping.slot(forChaiyueKey: "cache_anything_else") {
    check("普通缓存路由正确", k == "cache_anything_else", "得到 \(k)")
} else {
    check("普通缓存路由正确", false)
}

if case .opaque(let k) = ChaiyueStoreMapping.slot(forChaiyueKey: "some_other_namespace_key") {
    check("非 cache_ 命名空间原样透传", k == "some_other_namespace_key", "得到 \(k)")
} else {
    check("非 cache_ 命名空间原样透传", false)
}

// ── ② ⭐⭐⭐ 书源变量：**从最后一个下划线切**（源 URL 里可能含下划线）⭐⭐⭐
if case .sourceVar(let src, let name) =
    ChaiyueStoreMapping.slot(forChaiyueKey: "cache_v_https://a.com/x_y_token") {
    check("书源变量按【最后一个】下划线切分（源 URL 含下划线时不错）",
          src == "https://a.com/x_y" && name == "token",
          "得到 源=\(src) 名=\(name)")
} else {
    check("书源变量按【最后一个】下划线切分（源 URL 含下划线时不错）", false)
}

if case .sourceVar(let src, let name) = ChaiyueStoreMapping.slot(forChaiyueKey: "cache_v_https://a.com/s_tok") {
    check("书源变量普通切分正确", src == "https://a.com/s" && name == "tok", "得到 源=\(src) 名=\(name)")
} else {
    check("书源变量普通切分正确", false)
}

// ⚠️⭐⭐⭐ **【已知歧义】变量名本身含下划线 ⇒ 键格式无法区分「源 URL 含下划线」与「变量名含下划线」**
//   ⇒ 柴阅上游**同款**：它自己生成键也是 `cache_v_<源URL>_<名>` ⇒ 读回时同样有歧义 ⭐⭐⭐
//   ⇒ 轻阅**沿用同一行为**（两端口径一致 ⇒ 不会「写进去读不出来」）⭐⭐⭐
//   ⇒ 真实影响极小：**枚举路径**（柴阅 `keys(withPrefix:)`）是「全量枚举 + 前缀过滤」
//     ⇒ **不切前缀 ⇒ 无歧义** ⇒ 由 Node 门禁另作断言（见 keys-with-prefix 检查）⭐⭐⭐
//   ⇒ 这里**钉住当前行为**，防止有人无意改成「切第一个」⇒ 那会把**源 URL 的下划线**切错 ⭐⭐⭐
if case .sourceVar(let src, let name) = ChaiyueStoreMapping.slot(forChaiyueKey: "cache_v_https://a.com/s_a_b") {
    check("变量名含下划线时切的是【最后一个】下划线（与柴阅上游同款的已知歧义）",
          src == "https://a.com/s_a" && name == "b",
          "得到 源=\(src) 名=\(name)")
} else {
    check("变量名含下划线时切的是【最后一个】下划线（与柴阅上游同款的已知歧义）", false)
}

// ── ③ deadline 前缀：柴阅存 `deadline\u{1}value`，轻阅槽存纯值 ──────
let sep = "\u{1}"
check("stripDeadlinePrefix 剥掉 deadline 前缀",
      ChaiyueStoreMapping.stripDeadlinePrefix("123\(sep)abc") == "abc")
check("stripDeadlinePrefix 对纯值原样返回",
      ChaiyueStoreMapping.stripDeadlinePrefix("abc") == "abc")
check("addDeadlinePrefix 补回 0\u{1}（0 = 永久）",
      ChaiyueStoreMapping.addDeadlinePrefix("abc") == "0\(sep)abc")
check("剥/补互逆",
      ChaiyueStoreMapping.stripDeadlinePrefix(ChaiyueStoreMapping.addDeadlinePrefix("abc")) == "abc")

// ── ④ ⭐ 书源变量写入：**只改一项**，保留 map 里的其它项 ─────────────
let map0 = ["a": "1", "token": "old", "z": "9"]
let map1 = ChaiyueStoreMapping.applyingSourceVar("token", "new", intoMap: map0)
check("书源变量写入只改一项（保留其它项）",
      map1["token"] == "new" && map1["a"] == "1" && map1["z"] == "9" && map1.count == 3,
      "得到 \(map1)")
let map2 = ChaiyueStoreMapping.applyingSourceVar("token", "", intoMap: map0)
check("写空值 = 删掉该项（其它项仍在）",
      map2["token"] == nil && map2["a"] == "1" && map2.count == 2, "得到 \(map2)")
check("书源变量名不做变换（恒等）", ChaiyueStoreMapping.sourceVarItemName("x_y") == "x_y")

// ── ⑤ 前缀常量必须是柴阅真实用的那几个（防改名漂移）───────────────
check("cache 前缀 = cache_", ChaiyueStoreMapping.cachePrefix == "cache_")
check("站方变量前缀 = sourceVariable_", ChaiyueStoreMapping.stationVariablePrefix == "sourceVariable_")
check("书源变量前缀 = v_", ChaiyueStoreMapping.sourceVarPrefix == "v_")
check("登录信息前缀 = userInfo_", ChaiyueStoreMapping.loginInfoPrefix == "userInfo_")
check("登录头前缀 = loginHeader_", ChaiyueStoreMapping.loginHeaderPrefix == "loginHeader_")
check("设备ID键 = __deviceID", ChaiyueStoreMapping.deviceIDKey == "__deviceID")

print("SUMMARY checks=\(checks) failures=\(failures)")
exit(failures == 0 ? 0 : 1)
