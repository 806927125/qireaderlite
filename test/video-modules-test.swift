import Foundation

// =============================================================================
// 影视来源（build 1027）：模块包 / 模型 / 宿主工具（preserveIntegers / URL / 媒体载荷 / HTML 树）
//   纯 Foundation（VideoModules.swift + VideoHostTools.swift + VideoHTMLTree.swift）
//   ⇒ 沙盒 swiftc 真编真跑；JS 宿主（VideoJSRuntime.swift）只在 Apple 上编，不在这里
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── ① 模块包（真资源：QiReaderLite/Resources/VideoModules.json）──
let resourceURL = URL(fileURLWithPath: "QiReaderLite/Resources/VideoModules.json")
let data = (try? Data(contentsOf: resourceURL)) ?? Data()
check(data.count > 100_000, "★ 模块资源在（>100KB）")
let pack = VideoModulePack.decode(data)
let usable = pack.usable
check(usable.count == 25, "★ 25 个模块全在（含黄果 3 个：红果自己那套另算）")
let ids = usable.map(\.id)
check(Set(ids).count == ids.count, "★ id 不重复（ForEach 撞 id 会闪退）")
for want in ["huangguo-video", "huangguo-old", "huangguoai"] {
    check(ids.contains(want), "★ 黄果模块还在：\(want)")
}
for want in ["lzzy", "bfzy", "guipian", "ikanbot", "yeguo"] {
    check(ids.contains(want), "★ 其他模块在：\(want)")
}
check(usable.allSatisfy { $0.code.contains("module.exports") }, "★ 每个模块的 code 都有 module.exports")
check(usable.allSatisfy { !$0.name.isEmpty }, "★ 每个模块都有中文名")
check(usable.filter { $0.adult }.count >= 12, "★ adult 标记跟着 manifest 走（≥12 个）")
check(usable.first { $0.id == "lzzy" }?.baseUrl.contains("lziapi") == true, "★ baseUrl 读到了（lzzy）")
check(usable.first { $0.id == "lzzy" }?.capabilities.contains("search") == true, "★ capabilities 读到了（lzzy: search）")

// 缺 code / 没 id 的模块会被丢掉
var broken: [String: Any] = ["id": "nope", "name": "没源码", "code": "console.log(1)"]
check(VideoModuleEntry(json: broken) == nil, "★ 没 module.exports 的模块不算数")
broken["code"] = "module.exports = {}"
broken["id"] = ""
check(VideoModuleEntry(json: broken) == nil, "★ 没 id 的模块不算数")

// 坏 JSON ⇒ 空包（不崩）
check(VideoModulePack.decode(Data("not json".utf8)).modules.isEmpty, "★ 坏 JSON ⇒ 空包")

// 重复 id ⇒ 只留一个
let dup = VideoModulePack.decode(Data("""
{"format":1,"modules":[{"id":"a","name":"A","code":"module.exports = {}"},{"id":"a","name":"A2","code":"module.exports = {}"}]}
""".utf8))
check(dup.usable.count == 1 && dup.usable[0].name == "A", "★ 重复 id ⇒ 只留第一个")

// ── ② 模型解析（宽松取值）──
let dramaJSON: [String: Any] = ["id": "lzzy:123", "source": "lzzy", "sourceId": "123", "title": "测试片",
                                "cover": "https://img/a.jpg", "desc": "简介", "remark": "HD",
                                "categoryName": "电影", "tags": ["2024", "中国大陆"], "totalEpisode": 12]
let drama = VideoDrama(json: dramaJSON, source: "lzzy")
check(drama?.title == "测试片", "★ drama 标题")
check(drama?.totalEpisode == "12", "★ 数字字段也能当字符串读（totalEpisode 12 ⇒ \"12\"）")
check(drama?.tags.count == 2, "★ tags 数组")
let noTitle = VideoDrama(json: ["id": "x"], source: "lzzy")
check(noTitle == nil, "★ 没标题的条目直接丢（不渲染空卡片）")
let fallbackTitle = VideoDrama(json: ["name": "只有 name", "sourceId": "9"], source: "lzzy")
check(fallbackTitle?.title == "只有 name", "★ title 缺 ⇒ 用 name 兜底")

let pageJSON: [String: Any] = ["items": [dramaJSON, ["title": "第二部", "sourceId": "124"]], "hasMore": true]
let page = VideoCatalogPage(json: pageJSON, source: "lzzy")
check(page.items.count == 2, "★ 列表页 2 条")
check(page.hasMore == true, "★ hasMore 读到了")
check(VideoCatalogPage(json: [:], source: "x").items.isEmpty, "★ 空 JSON ⇒ 空列表")

let chapter = VideoChapter(json: ["id": "lzzy:123:ep-2", "title": "第2集", "currentEpisode": 2], fallbackIndex: 9)
check(chapter?.index == 2, "★ chapter 序号读 currentEpisode")
let chapterNoTitle = VideoChapter(json: ["id": "c1"], fallbackIndex: 5)
check(chapterNoTitle?.title == "第5集", "★ 没标题 ⇒ 「第 N 集」")

// ⭐ build 1042（hanime1 实测）：chapter 的标量字段要留着（resolveMedia 会读 videoUrl / pageUrl / referer）
let hanimeChapter = VideoChapter(json: ["id": "hanime1:123:1", "title": "正片", "currentEpisode": 1,
                                        "videoUrl": "https://hanime1.me/watch?v=123",
                                        "pageUrl": "https://hanime1.me/watch?v=123",
                                        "referer": "https://hanime1.me/",
                                        "meta": ["a": 1], "tags": ["x", "y"], "nothing": NSNull()],
                                 fallbackIndex: 1)
check(hanimeChapter?.extras["videoUrl"] == "https://hanime1.me/watch?v=123", "★ extras 带上 videoUrl（hanime1 强校验）")
check(hanimeChapter?.extras["pageUrl"] == "https://hanime1.me/watch?v=123", "★ extras 带上 pageUrl")
check(hanimeChapter?.extras["referer"] == "https://hanime1.me/", "★ extras 带上 referer")
check(hanimeChapter?.extras["currentEpisode"] == "1", "★ 数字字段字符串化")
check(hanimeChapter?.extras["meta"] == nil && hanimeChapter?.extras["tags"] == nil && hanimeChapter?.extras["nothing"] == nil,
      "★ 嵌套对象/数组/NULL 不进 extras（Hashable 要稳）")
check(hanimeChapter?.id == "hanime1:123:1" && hanimeChapter?.title == "正片", "★ id/title 不受 extras 影响")

let mediaJSON: [String: Any] = ["url": "https://v.com/a.m3u8", "format": "hls", "referer": "https://v.com/",
                                "variants": [["url": "u1", "label": "线路1"], ["url": "u2", "label": "线路2"]]]
let media = VideoMedia(json: mediaJSON)
check(media?.variants.count == 2, "★ 多线路 variants")
check(media?.headers["Referer"] == "https://v.com/", "★ 播放头 Referer 带上了")
check(VideoMedia(json: ["url": ""]) == nil, "★ 没 url 的媒体不算数")

// ── ③ preserveIntegers ──
let raw = "{\"vod_id\":1234567890123456789,\"n\":12,\"s\":\"1234567890123456789\",\"f\":1.5,\"e\":1e5}"
let preserved = VideoHostText.preserveIntegers(raw)
check(preserved.contains("\"vod_id\":\"1234567890123456789\""), "★ 19 位长整数被加引号（JSON.parse 不改值）")
check(preserved.contains("\"n\":12,"), "★ 短整数不动")
check(preserved.contains("\"s\":\"1234567890123456789\""), "★ 字符串里的数字不动")
check(preserved.contains("\"f\":1.5"), "★ 浮点不动")
check(preserved.contains("\"e\":1e5"), "★ 科学计数法不动")
check(VideoHostText.preserveIntegers("{\"a\":123}") == "{\"a\":123}", "★ 普通 JSON 原样返回")

// ── ④ URL 工具 ──
let parsed = VideoURLTools.parse("https://CJ.lziapi.com/api.php/provide/vod/?ac=list&pg=2#top")
check(parsed["scheme"] as? String == "https", "★ scheme")
check(parsed["hostname"] as? String == "cj.lziapi.com", "★ hostname 小写")
check(parsed["host"] as? String == "cj.lziapi.com", "★ host")
check(parsed["path"] as? String == "/api.php/provide/vod/", "★ path")
check(parsed["query"] as? String == "ac=list&pg=2", "★ query")
check(parsed["fragment"] as? String == "top", "★ fragment")
check(VideoURLTools.resolve("https://a.com/dir/p.html", "?x=1") == "https://a.com/dir/p.html?x=1", "★ resolve：?x 掐掉原 query 再拼")
check(VideoURLTools.resolve("https://a.com/dir/p.html", "/api/vod/") == "https://a.com/api/vod/", "★ resolve：绝对路径")
check(VideoURLTools.resolve("https://a.com/dir/p.html", "//cdn.b.com/a.js") == "https://cdn.b.com/a.js", "★ resolve：协议相对")
check(VideoURLTools.resolve("https://a.com/x", "https://b.com/y") == "https://b.com/y", "★ resolve：绝对地址原样")
check(VideoURLTools.origin("https://CJ.lziapi.com/api.php/x?a=1") == "https://cj.lziapi.com", "★ origin")
check(VideoURLTools.isPlayable("https://a.com/1.m3u8?t=1") && VideoURLTools.isPlayable("https://a.com/1.mp4"), "★ 可播地址判定")
check(!VideoURLTools.isPlayable("https://a.com/play.html"), "★ 网页地址不算直链")

// ── ⑤ 媒体载荷（finishMedia / prepareWebMedia）──
let normalized = VideoMediaPayload.normalize(["url": "https://x.com/v/index.m3u8?t=1", "referer": "https://x.com/",
                                             "variants": [["url": "a", "label": "线路1"]], "junk": "drop"])
check(normalized["format"] as? String == "hls", "★ .m3u8 ⇒ hls")
check(normalized["junk"] == nil, "★ 不认识的字段被丢")
check(normalized["referer"] as? String == "https://x.com/", "★ referer 保留")
check((normalized["variants"] as? [[String: Any]])?.count == 1, "★ variants 保留")
let mp4 = VideoMediaPayload.normalize(["url": "https://x.com/v/a.mp4"])
check(mp4["format"] as? String == "mp4", "★ .mp4 ⇒ mp4")
check(VideoMediaPayload.normalize(["url": "https://x.com/v/a.mp4", "format": "hls"])["format"] as? String == "hls", "★ 站方指定 format 优先")

// ── ⑥ HTML 树（host.parseHtml）──
let html = """
<html><body>
<div class="row video-list">
  <a class="video-link" href="/nv/123.html" title="鬼片A"><img data-original="//img/a.jpg"></a>
  <div class="video-duration">HD&amp;4K</div>
</div>
<script>var now = 'abc'; if (a < b) {}</script>
<!-- 注释不该出现 -->
<ul><li>1<li>2</ul>
<span data-x="a&amp;b">文&#26144;字</span>
</body></html>
"""
let treeJSON = VideoHTMLTree.json(html)
let tree = (try? JSONSerialization.jsonObject(with: Data(treeJSON.utf8))) as? [String: Any] ?? [:]
func findAll(_ node: [String: Any], _ tag: String) -> [[String: Any]] {
    var out: [[String: Any]] = []
    if (node["tag"] as? String) == tag { out.append(node) }
    for child in (node["children"] as? [[String: Any]]) ?? [] { out += findAll(child, tag) }
    return out
}
func attr(_ node: [String: Any], _ name: String) -> String {
    ((node["attrs"] as? [String: Any])?[name] as? String) ?? ""
}
func attrs(_ nodes: [[String: Any]], _ cls: String) -> [[String: Any]] {
    let want = cls.replacingOccurrences(of: "class:", with: "")
    return nodes.filter { (((($0["attrs"] as? [String: Any])?["class"]) as? String) ?? "").split(separator: " ").contains(Substring(want)) }
}
let links = findAll(tree, "a")
check(links.count == 1, "★ 找到 a 标签")
check(attr(links[0], "href") == "/nv/123.html", "★ href 属性")
check(attr(links[0], "title") == "鬼片A", "★ title 属性")
let divs = findAll(tree, "div")
check(divs.count == 2, "★ 两个 div")
check(attrs(divs, "class:video-duration").count == 1, "★ class 属性可匹配")
let img = findAll(tree, "img")
check(attr(img.first ?? [:], "data-original") == "//img/a.jpg", "★ 自闭合标签（img）也是节点")
let scripts = findAll(tree, "script")
check((scripts.first?["children"] as? [[String: Any]])?.first?["text"] as? String == "var now = 'abc'; if (a < b) {}", "★ script 里的内容当纯文本（不被当标签解析）")
let times = findAll(tree, "li")
check(times.count == 2, "★ 两个 li 都在")
let ulChildren = (findAll(tree, "ul").first?["children"] as? [[String: Any]]) ?? []
let liSiblings = ulChildren.filter { ($0["tag"] as? String) == "li" }
check(liSiblings.count == 2, "★ 没写 </li> 也能自动闭合 ⇒ 两个 li 是兄弟而不是嵌套")
check(!treeJSON.contains("注释不该出现"), "★ HTML 注释被跳过")
let spans = findAll(tree, "span")
let spanText = (spans.first?["children"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined() ?? ""
check(spanText == "文" + String(Unicode.Scalar(26144)!) + "字", "★ 数字实体 &#26144; 被解码")
check(attr(spans.first ?? [:], "data-x") == "a&b", "★ 属性里的及号实体被解码")

// 深套 200 层不爆栈
let deep = String(repeating: "<div>", count: 200) + "x" + String(repeating: "</div>", count: 200)
let deepJSON = VideoHTMLTree.json(deep)
check(deepJSON.count > 10 && deepJSON.count < 200_000, "★ 深 200 层 HTML 不崩（有深度上限）")
check(VideoHTMLTree.json("") == "{}", "★ 空 HTML ⇒ {}")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
