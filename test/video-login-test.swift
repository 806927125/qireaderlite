import Foundation

// =============================================================================
// 影视登录态（build 1041）：Cookie 拆/并/存 / 登录页地址（Core/VideoLogin.swift）
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── ① 拆 cookie 头 ──
let p1 = VideoLoginBook.pairs("user_id=42; user_name=abc; user_check=xyz")
check(p1.count == 3, "★ 拆出 3 对")
check(p1[0].0 == "user_id" && p1[0].1 == "42", "★ 第一对 name=value")
check(p1[2].0 == "user_check" && p1[2].1 == "xyz", "★ 第三对")
check(VideoLoginBook.pairs("a=1; ; b=2").count == 2, "★ 空段丢掉")
check(VideoLoginBook.pairs("= oops; c=3").count == 1, "★ 没名字的段丢掉")
check(VideoLoginBook.header([("a", "1"), ("b", "2")]) == "a=1; b=2", "★ 拼回 cookie 头")

// ── ② 合并 ──
var book = VideoLoginBook()
check(book.merge("user_id=42; user_check=abc", for: "heitao") == 2, "★ 首次合并 2 条")
check(book.hasLogin("heitao"), "★ heitao 已登录")
check(book.cookie(for: "heitao") == "user_id=42; user_check=abc", "★ 头按原样存")
check(book.cookie(for: "lzzy").isEmpty, "★ 别的源不受影响")
check(book.merge("user_id=42; user_check=abc", for: "heitao") == 0, "★ 一模一样 ⇒ 变化 0")
check(book.merge("user_check=def", for: "heitao") == 1, "★ 同名覆盖 ⇒ 变化 1")
check(book.cookie(for: "heitao") == "user_id=42; user_check=def", "★ 覆盖后是新的值")
check(book.merge("phpsessid=s1", for: "heitao") == 1, "★ 新键追加 ⇒ 变化 1")
check(book.cookie(for: "heitao") == "user_id=42; user_check=def; phpsessid=s1", "★ 追加在后")
check(book.merge("", for: "heitao") == 0, "★ 空头 ⇒ 0")
check(book.merge("a=1", for: "") == 0, "★ 空源 id ⇒ 0")
check(book.merge("x=1", for: "lzzy") == 1 && book.loggedInCount == 2, "★ 第二个源也记上 ⇒ 共 2 个已登录")

// ── ③ 清 ──
check(book.clear("lzzy"), "★ 清一个源")
check(!book.hasLogin("lzzy") && book.hasLogin("heitao"), "★ 只清那一个")
check(!book.clear("lzzy"), "★ 再清 ⇒ 假")
check(book.clearAll() == 1, "★ 全清返回 1")
check(book.loggedInCount == 0 && !book.hasLogin("heitao"), "★ 全清后都没了")

// ── ④ 落盘 ──
var b2 = VideoLoginBook()
b2.merge("user_id=7; user_check=q", for: "heitao")
let dec = VideoLoginBook.decode(b2.encoded())
check(dec.cookie(for: "heitao") == "user_id=7; user_check=q", "★ 编码→解码 还在")
check(VideoLoginBook.decode(Data("not json".utf8)).loggedInCount == 0, "★ 坏 JSON ⇒ 空（不崩）")
check(b2.loggedInIds == ["heitao"], "★ loggedInIds")

// ── ⑤ 登录页地址 ──
check(VideoLogin.loginURL(baseUrl: "https://heitaodj.com") == "https://heitaodj.com/index.php/user/login", "★ 苹果 CMS 标配登录页")
check(VideoLogin.loginURL(baseUrl: "https://heitaodj.com/") == "https://heitaodj.com/index.php/user/login", "★ 尾斜杠不重复")
check(VideoLogin.loginURL(baseUrl: "  https://x.com///  ") == "https://x.com/index.php/user/login", "★ 多个斜杠也削掉")
check(VideoLogin.loginURL(baseUrl: "").isEmpty, "★ 空 baseUrl ⇒ 空（不出登录入口）")
check(VideoLogin.loginURL(baseUrl: "ftp://x").isEmpty, "★ 不是 http 的不要")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
