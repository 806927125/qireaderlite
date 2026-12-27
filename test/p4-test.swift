import Foundation

// =============================================================================
// P4（build 1046）纯逻辑门禁：
//   迁移 / 配置分享码 / 进度码 / 剪贴板识别 / EPUB / 加密备份 / 录制生成草稿
//   全部纯 Foundation => 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}
func has(_ d: Data, _ s: String) -> Bool { d.range(of: Data(s.utf8)) != nil }
/// JSONSerialization 会把 / 写成 \/ ⇒ 把草稿还原再查
func unesc(_ s: String) -> String { s.replacingOccurrences(of: "\\/", with: "/") }

// ── ① 迁移（Core/MigrationImport.swift）──
let backup: [String: Any] = [
    "bookSource": [
        ["bookSourceUrl": "https://a.com", "bookSourceName": "源A"],
        ["bookSourceUrl": "https://b.com", "bookSourceName": "源B"],
    ],
    "bookshelf": [
        ["name": "剑来", "author": "烽火戏诸侯", "bookUrl": "https://a.com/1", "origin": "https://a.com",
         "durChapterIndex": 120, "durChapterTitle": "第一百二十章"],
        ["name": "雪中", "bookUrl": "https://c.com/2"],
        ["name": "", "bookUrl": "https://x.com"],
    ],
    "bookmark": [[:], [:] ],
    "readRecord": [[:] ],
]
let backupData = try! JSONSerialization.data(withJSONObject: backup)
let plan = MigrationImport.parse(backupData)
check(plan?.sourcesJSON.count == 2, "★ 书源 2 个")
check(plan?.shelf.count == 2, "★ 书架 2 本（缺书名的那条丢掉）")
check(plan?.shelf.first?.name == "剑来" && plan?.shelf.first?.chapterIndex == 120 && plan?.shelf.first?.chapterTitle == "第一百二十章", "★ 章号 / 章名带过来")
check(plan?.shelf.last?.author == "" && plan?.shelf.last?.chapterIndex == 0, "★ 缺作者 / 缺章号 => 默认")
check(plan?.bookmarkCount == 2 && plan?.readRecordCount == 1, "★ 书签 / 阅读记录计数")
let arrSrc = try! JSONSerialization.data(withJSONObject: [["bookSourceUrl": "https://x.com", "bookSourceName": "X"]])
check(MigrationImport.parse(arrSrc)?.sourcesJSON.count == 1, "★ 单文件书源数组也认")
let arrShelf = try! JSONSerialization.data(withJSONObject: [["name": "A", "bookUrl": "https://a/1"]])
check(MigrationImport.parse(arrShelf)?.shelf.count == 1, "★ 单文件书架数组也认")
check(MigrationImport.parse(Data("not json".utf8)) == nil, "★ 不是 JSON => nil")
check(MigrationImport.parse(Data("{}".utf8)) == nil, "★ 空对象 => nil（没东西可迁）")
check(MigrationImport.summary(sources: 3, shelf: 5) == "迁移完成：书源 3 个 · 书架 5 本（进度按章号带过来）", "★ 摘要文案")

// ── ② 配置分享码（Core/ShareCode.swift）──
let settings = ["reader.fontSize": "21", "reader.font": "2", "speech.rate": "0.6",
                "ai.key": "sk-secret", "webdav.pass": "pw", "reader.lightTheme": "green"]
let code = ShareCode.encode(settings)
check(code?.hasPrefix("QY1:") == true, "★ 前缀 QY1:")
check(code?.contains("sk-secret") == false && code?.contains("pw") == false, "★ 敏感值不进码（都转 base64 了）")
let decoded = ShareCode.decode(code ?? "")
check(decoded?["reader.fontSize"] == "21" && decoded?["reader.font"] == "2" && decoded?["speech.rate"] == "0.6", "★ 能解回白名单键")
check(decoded?["ai.key"] == nil && decoded?["webdav.pass"] == nil, "★ 解出来也没有白名单外的键")
check(ShareCode.filter(["reader.fontSize": "1", "x": "2"]).keys.sorted() == ["reader.fontSize"], "★ filter 只留白名单")
check(ShareCode.allowedKeys.contains("reader.fontSize") && !ShareCode.allowedKeys.contains("ai.key") && !ShareCode.allowedKeys.contains("webdav.pass"), "★ 白名单不含 AI Key / WebDAV 密码")
let tail = (code ?? "").split(separator: ":").last ?? ""
check(ShareCode.decode("QY1:00000000:" + tail) == nil, "★ 校验位不对 => nil")
check(ShareCode.decode("QY2:" + String((code ?? "").dropFirst(4))) == nil, "★ 前缀不对 => nil")
check(ShareCode.decode("随便一段话") == nil, "★ 不是码 => nil")
check(ShareCode.encode(["ai.key": "sk-only"]) == nil, "★ 只有白名单外的键 => 不给生成")
check(ShareCode.fnv1a(Data()) == "811c9dc5", "★ FNV-1a 空串 = 811c9dc5")

// ── ③ 进度码（Core/ProgressCode.swift）──
let payload = ReadingProgressPayload(bookName: "剑来", author: "烽火戏诸侯", origin: "https://a.com",
                                     chapterIndex: 120, chapterTitle: "春风得意", ratio: 0.3)
let pcode = ProgressCode.encode(payload) ?? ""
check(pcode.hasPrefix("QYP1:"), "★ 前缀 QYP1:")
let pd = ProgressCode.decode(pcode)
check(pd?.bookName == "剑来" && pd?.chapterIndex == 120 && pd?.chapterTitle == "春风得意" && (pd?.ratio ?? 0) == 0.3, "★ 编解码往返")
let ptail = pcode.split(separator: ":").last ?? ""
check(ProgressCode.decode("QYP1:00000000:" + ptail) == nil, "★ 校验不过 => nil")
check(ProgressCode.decode("垃圾") == nil, "★ 不是码 => nil")
check(ProgressCode.summary(payload) == "剑来 · 第 121 章 春风得意（30%）", "★ 摘要文案")
let noRatio = ReadingProgressPayload(bookName: "A", author: "", origin: "", chapterIndex: 0, chapterTitle: "", ratio: 0)
check(ProgressCode.summary(noRatio) == "A · 第 1 章", "★ 没章名 / 比例就不加尾巴")

// ── ④ 剪贴板识别（Core/ClipboardDetect.swift）──
check(ClipboardDetect.detect("  ") == .none, "★ 空 => none")
check(ClipboardDetect.detect(code ?? "") == .shareCode, "★ 分享码认出来")
check(ClipboardDetect.detect(pcode) == .progressCode, "★ 进度码认出来")
check(ClipboardDetect.detect("{\"bookSourceUrl\":\"https://a.com\",\"bookSourceName\":\"X\"}") == .sourceJSON, "★ 书源 JSON 认出来")
check(ClipboardDetect.detect("https://example.com/book/1") == .bookLink, "★ 普通链接认成 bookLink")
check(ClipboardDetect.detect("今天吃什么") == .none, "★ 普通文字 => none")
check(ClipboardDetect.prompt(.shareCode)?.contains("分享码") == true, "★ 分享码给弹窗文案")
check(ClipboardDetect.prompt(.progressCode)?.contains("进度码") == true, "★ 进度码给弹窗文案")
check(ClipboardDetect.prompt(.sourceJSON)?.contains("书源 JSON") == true, "★ 书源 JSON 给弹窗文案")
check(ClipboardDetect.prompt(.bookLink) == nil && ClipboardDetect.prompt(.none) == nil, "★ 普通链接 / 普通文本不弹窗")
check(ClipboardDetect.isHandled(.shareCode) && !ClipboardDetect.isHandled(.bookLink), "★ isHandled 只认要弹窗的")

// ── ⑤ EPUB（Core/EPUBBuilder.swift）──
check(EPUBBuilder.crc32(Data("123456789".utf8)) == 0xCBF43926, "★ CRC32 标准向量（123456789 => CBF43926）")
check(EPUBBuilder.escapeXML("a<b>&\"'") == "a&lt;b&gt;&amp;&quot;&#39;", "★ XML 转义")
let epub = EPUBBuilder.build(title: "剑来", author: "烽火戏诸侯",
                             chapters: [.init(title: "第一章", text: "第一段\n第二段"), .init(title: "第二章", text: "正文")])
check(epub.count > 400, "★ 生成了字节")
check(Array(epub.prefix(4)) == [0x50, 0x4b, 0x03, 0x04], "★ ZIP 开头 PK\u{3}\u{4}")
check(has(epub, "mimetype") && has(epub, "application/epub+zip"), "★ mimetype 条目 + 内容")
check(has(epub, "OEBPS/content.opf") && has(epub, "OEBPS/nav.xhtml"), "★ 含 content.opf 和 nav.xhtml")
check(has(epub, "剑来") && has(epub, "烽火戏诸侯"), "★ 书名 / 作者进元数据")
check(has(epub, "ch1.xhtml") && has(epub, "ch2.xhtml"), "★ 每章一个 xhtml")
check(has(epub, "第一段") && has(epub, "<p>"), "★ 正文切成 <p>")
check(Array(epub.suffix(22).prefix(4)) == [0x50, 0x4b, 0x05, 0x06], "★ 末尾是 EOCD 记录")
check(EPUBBuilder.paragraphs("a\n\n b \n") == ["a", "b"], "★ paragraphs 去空行去空白")

// ── ⑥ 加密备份（Core/EncryptedBackup.swift + HongguoCrypto）──
let plain = Data("{\"app\":\"qireaderlite\",\"files\":{}}".utf8)
let salt: [UInt8] = Array(repeating: 7, count: 16)
let blob = EncryptedBackup.encrypt(plain, password: "hunter2", salt: salt, iterations: 64)
check(Array((blob ?? Data()).prefix(4)) == EncryptedBackup.magic, "★ 魔数 QYB1 在")
check(EncryptedBackup.decrypt(blob ?? Data(), password: "hunter2", iterations: 64) == plain, "★ 密码对 => 解回原文")
check(EncryptedBackup.decrypt(blob ?? Data(), password: "wrong", iterations: 64) == nil, "★ 密码错 => nil（不吐垃圾）")
check(EncryptedBackup.decrypt(Data("xxxx".utf8), password: "hunter2") == nil, "★ 不是加密备份 => nil")
check(EncryptedBackup.encrypt(plain, password: "", salt: salt, iterations: 64) == nil, "★ 空密码 => 不加密")
let randomBlob = EncryptedBackup.encrypt(plain, password: "p") ?? Data()
check(Array(randomBlob.prefix(4)) == EncryptedBackup.magic && EncryptedBackup.decrypt(randomBlob, password: "p") == plain, "★ 随机盐也能解回")
let txt = EncryptedBackup.encodeText(plain, password: "pw") ?? ""
check(txt.hasPrefix("QYB1:") && EncryptedBackup.decodeText(txt, password: "pw") == plain, "★ 文本形式往返")
check(EncryptedBackup.decodeText(txt, password: "pw2") == nil, "★ 文本密码错 => nil")
let k1 = EncryptedBackup.deriveKey(password: "pw", salt: salt, iterations: 8)
let k2 = EncryptedBackup.deriveKey(password: "pw", salt: salt, iterations: 8)
check(k1.count == 16 && k1 == k2, "★ 密钥派生确定 + 16 字节")
check(k1 != EncryptedBackup.deriveKey(password: "pw!", salt: salt, iterations: 8), "★ 密码不同 => 密钥不同")

// ── ⑦ 录制 → 书源草稿（Core/RecordedSourceGen.swift）──
let reqs: [RecordedSourceGen.Req] = [
    RecordedSourceGen.Req(kind: "fetch", method: "GET", url: "https://m.example.com/api/search?keyword=abc", body: ""),
    RecordedSourceGen.Req(kind: "xhr", method: "GET", url: "https://m.example.com/api/toc?id=1", body: ""),
]
check(RecordedSourceGen.origin("https://m.example.com/api/search?x=1") == "https://m.example.com", "★ origin 取到域名")
check(RecordedSourceGen.host("https://m.example.com/x") == "m.example.com", "★ host")
check(RecordedSourceGen.searchRequest(in: reqs)?.url.contains("/api/search") == true, "★ 认出搜索请求")
check(RecordedSourceGen.templatize("https://m.example.com/api/search?keyword=abc&page=2") == "https://m.example.com/api/search?keyword={{key}}&page=2", "★ keyword 换成 {{key}}（花括号没被编码）")
check(RecordedSourceGen.templatizeBody("keyword=abc&page=1") == "keyword={{key}}&page=1", "★ body 里的 keyword 也换")
let draft = RecordedSourceGen.draft(siteURL: "https://m.example.com", requests: reqs)
check(draft.confidence == 3, "★ 认出搜索 + 域名可得 => 3 颗星")
check(has(Data(unesc(draft.json).utf8), "https://m.example.com"), "★ 草稿里 bookSourceUrl 是站点域名")
check(has(Data(unesc(draft.json).utf8), "{{key}}") && has(Data(unesc(draft.json).utf8), "/api/search"), "★ 草稿 searchUrl 带 /api/search 与 {{key}}")
check(has(Data(unesc(draft.json).utf8), "$.data.list[*]"), "★ 带 /api/ => JSON 模板")
check(draft.notes.count >= 2, "★ 带改造提示")
let post = [RecordedSourceGen.Req(kind: "fetch", method: "POST", url: "https://b.example.com/search", body: "keyword=abc&page=1")]
let draft2 = RecordedSourceGen.draft(siteURL: "https://b.example.com", requests: post)
check(has(Data(draft2.json.utf8), "POST") && has(Data(draft2.json.utf8), "keyword={{key}}"), "★ POST 搜索 => method POST + body 模板")
let draft3 = RecordedSourceGen.draft(siteURL: "", requests: [])
check(has(Data(unesc(draft3.json).utf8), "/search?keyword={{key}}"), "★ 没认出搜索 => 兜底 searchUrl")
check(draft3.notes.contains { $0.contains("没从录到的请求里认出搜索接口") }, "★ 兜底时提醒改")
check(draft3.confidence == 1, "★ 啥都没有 => 1 颗星")

print("")
print("通过 " + String(pass) + " / 失败 " + String(fail))
exit(fail == 0 ? 0 : 1)
