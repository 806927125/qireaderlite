import Foundation

// ⭐⭐⭐⭐⭐ **行为探针：规则库安全网**（2026-12-25 用户：「热更新与规则的安全网 1-4」）⭐⭐⭐⭐⭐
//
//   ① 灰度发布：同一 (id+url) 永远同一个桶 ⇒ 灰度可复现、可回退
//   ② 按源开关：用户关掉某源 ⇒ 该源条目一律不生效
//   ③ 单条禁用：按 entry id 禁用 ⇒ 只禁这一条
//   ④ 签名校验：签名不过 ⇒ 条目不执行（防篡改/防误改）
//   ＋ 本地条目 / 历史版本 / 禁用集合 的存取
//
// ⚠️ 纯 Foundation（UserDefaults + 哈希）⇒ 沙盒能 swiftc 真编真跑 ⭐⭐⭐

var pass = 0
var fail = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { pass += 1; print("OK \(msg)") }
    else { fail += 1; print("BAD \(msg)") }
}

// ── ① 灰度分桶可复现 ─────────────────────────────────────────────
let b1 = SourceCompatSafety.grayBucket(id: "qq-read", url: "https://book.qq.com")
let b2 = SourceCompatSafety.grayBucket(id: "qq-read", url: "https://book.qq.com")
check(b1 == b2, "★ 灰度分桶可复现（同一 id+url 同一桶）")
check(b1 >= 0 && b1 < 100, "★ 灰度桶落在 0..99")
check(SourceCompatSafety.grayHit(id: "x", url: "https://a", percent: 100), "★ percent=100 恒命中")
check(SourceCompatSafety.grayHit(id: "x", url: "https://a", percent: 0) == false, "★ percent=0 恒不命中（出事一键关）")
// 同一批 id/url 里，100% 命中、0% 不命中；中间比例只留一部分
let urls = (0..<200).map { i in "https://site\(i).test/book" }
let hits = urls.filter { SourceCompatSafety.grayHit(id: "g", url: $0, percent: 50) }.count
check(hits > 0 && hits < 200, "★ percent=50 只命中一部分（\(hits)/200）")

// ── ② ③ ④ 决策矩阵 ──────────────────────────────────────────────
let entry = SourceCompatEntry(id: "e1", url: "https://book.qq.com", pre: "x", post: "y")
check(SourceCompatSafety.decision(entry, sourceURL: entry.url, disabledEntryIDs: [], disabledSourceURLs: []) == .apply, "★ 默认生效")
check(SourceCompatSafety.decision(entry, sourceURL: entry.url, disabledEntryIDs: ["e1"], disabledSourceURLs: []) == .disabledByUser, "★ 单条禁用（按 id）")
check(SourceCompatSafety.decision(entry, sourceURL: entry.url, disabledEntryIDs: [], disabledSourceURLs: ["https://book.qq.com"]) == .sourceOff, "★ 按源关闭规则库")
let off = SourceCompatEntry(id: "e2", url: "https://x.test", pre: "x", post: "y", enabled: false)
check(SourceCompatSafety.decision(off, sourceURL: off.url, disabledEntryIDs: [], disabledSourceURLs: []) == .remoteDisabled, "★ 远端 enabled=false 不生效")
let gray0 = SourceCompatEntry(id: "e3", url: "https://y.test", pre: "x", post: "y", percent: 0)
check(SourceCompatSafety.decision(gray0, sourceURL: gray0.url, disabledEntryIDs: [], disabledSourceURLs: []) == .grayMiss, "★ 灰度 0% 不生效")

// ── 灰度桶固定值（与 JS 端口 test/source-toolbox.test.js 对齐 ⇒ 三处算法不许漂）────
let fixedBucket = SourceCompatSafety.grayBucket(id: "auto-test", url: "https://book.qq.com")
check(fixedBucket == 92, "★ 灰度桶固定值 = 92（宿主/引擎/JS 三处一致）")

// ── ④ 签名：对了过、错了不过、被改一个字就不过 ────────────────────
let canon = entry.canonical
let sig = CompatSignature.sign(canon)
check(sig.hasPrefix("sha256:"), "★ 签名格式 sha256:<hex>")
check(CompatSignature.verify(sig, canon), "★ 签名校验通过")
check(CompatSignature.verify(sig, entry.canonical + "x") == false, "★ 改一个字签名就不过")
let tampered = SourceCompatEntry(id: "e1", url: "https://book.qq.com", pre: "evil()", post: "y", signature: sig)
check(SourceCompatSafety.signatureOK(tampered) == false, "★ 被篡改的条目签名不过 ⇒ 不执行")
check(SourceCompatSafety.signatureOK(SourceCompatEntry(id: "e1", url: "https://book.qq.com", pre: "x", post: "y")) , "★ 没签名的旧条目兼容放行")
let bad = SourceCompatEntry(id: "e1", url: "https://book.qq.com", pre: "x", post: "y", signature: "sha256:deadbeef")
check(SourceCompatSafety.decision(bad, sourceURL: bad.url, disabledEntryIDs: [], disabledSourceURLs: []) == .badSignature, "★ 签名不过 ⇒ 判定为不执行")

// ── HMAC-SHA256 对齐（RFC 4231 风格自测 + 固定向量）──────────────
check(CompatSignature.hmacSHA256Hex(key: "key", message: "The quick brown fox jumps over the lazy dog")
        == "f7bc83f430538424b13298e6aa6fb143ef4d59a14946175997479dbc2d1a3cd8",
      "★ HMAC-SHA256 标准向量（key/message）")
check(CompatSignature.hmacSHA256Hex(key: "", message: "")
        == "b613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad",
      "★ HMAC-SHA256 空 key/message 向量")

// ── 本地存储：条目 upsert / 禁用集合 / 历史版本 ─────────────────────
let defaults = UserDefaults.standard
defaults.removeObject(forKey: SourceCompatLocalStore.key)
defaults.removeObject(forKey: SourceCompatLocalStore.disabledEntriesKey)
defaults.removeObject(forKey: SourceCompatLocalStore.disabledSourcesKey)
defaults.removeObject(forKey: SourceCompatLocalStore.historyKey)

check(SourceCompatLocalStore.upsert(url: "https://local.test", pre: "pre-script", post: ""), "★ 本地条目写入成功")
check(SourceCompatLocalStore.localEntry(forURL: "https://local.test")?.pre == "pre-script", "★ 本地条目能读回来")
check(SourceCompatLocalStore.upsert(url: "https://local.test", pre: "pre-script2", post: ""), "★ 同 url 再写是覆盖不是追加")
check(SourceCompatLocalStore.load().count == 1, "★ 同 url 覆盖后仍只有一条")
check(SourceCompatLocalStore.upsert(url: "https://local.test", pre: "", post: "") == false, "★ 空脚本不写")

SourceCompatLocalStore.setDisabledEntryIDs(["e1"])
check(SourceCompatLocalStore.disabledEntryIDs().contains("e1"), "★ 单条禁用集合可存取")
SourceCompatLocalStore.setDisabledSourceURLs(["https://x.test"])
check(SourceCompatLocalStore.disabledSourceURLs().contains("https://x.test"), "★ 按源禁用集合可存取")

SourceCompatLocalStore.pushHistory(version: 1, updated: "2026-01-01", raw: "{\"version\":1}")
SourceCompatLocalStore.pushHistory(version: 2, updated: "2026-01-02", raw: "{\"version\":2}")
let hist = SourceCompatLocalStore.history()
check(hist.count == 2, "★ 历史版本存了两条")
check(hist.first?.version == 2, "★ 历史版本新的在前（可回滚到上一版）")
check(SourceCompatLocalStore.history().filter { $0.raw == "{\"version\":1}" }.count == 1, "★ 同一版不重复存")

// ── 解析：兼容旧格式（无 id / 无 percent / 无 signature）────────────
let legacy = #"{"version":1,"sources":[{"url":"https://a.test","pre":"p","post":"q"}]}"#.data(using: .utf8)!
if let set = SourceCompatCodec.parse(legacy), let e = set.entries.first {
    check(e.id.hasPrefix("auto-"), "★ 旧条目自动派生稳定 id")
    check(e.percent == 100 && e.enabled, "★ 旧条目默认全量启用")
    check(e.isSigned == false, "★ 旧条目默认未签名（兼容放行）")
    check(SourceCompatEntry.deriveId(url: "https://a.test", nameContains: "") == e.id, "★ 派生 id 可复现")
} else {
    check(false, "★ 旧格式解析")
}

defaults.removeObject(forKey: SourceCompatLocalStore.key)
defaults.removeObject(forKey: SourceCompatLocalStore.disabledEntriesKey)
defaults.removeObject(forKey: SourceCompatLocalStore.disabledSourcesKey)
defaults.removeObject(forKey: SourceCompatLocalStore.historyKey)

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
