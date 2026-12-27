import Foundation

// =============================================================================
// P4 补余（build 1047）纯逻辑门禁：RSS 解析 / 书源市场解析 / 深链路由
//   纯 Foundation => 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("FAIL " + m) }
}

// ── ① RSS（Core/RSSFeed.swift）──
let rss = """
<?xml version="1.0"?>
<rss version="2.0"><channel>
<title>我的博客</title>
<link>https://blog.example.com</link>
<description>写点东西</description>
<item>
  <title>A &amp; B</title>
  <link>https://blog.example.com/post/1</link>
  <pubDate>Mon, 01 Jan 2026 08:00:00 +0800</pubDate>
  <description><p>Hello <b>world</b></p></description>
  <content:encoded><![CDATA[<p>Full <i>content</i> here</p>]]></content:encoded>
</item>
<item>
  <title>第二篇</title>
  <link>https://blog.example.com/post/2</link>
  <description>只有摘要</description>
</item>
</channel></rss>
"""
let feed = RSSFeedParser.parse(rss)
check(feed != nil, "★ 能解析 RSS")
check(feed?.title == "我的博客", "★ 频道标题")
check(feed?.items.count == 2, "★ 两条 item")
check(feed?.items.first?.title == "A & B", "★ 标题实体解码（&amp;）")
check(feed?.items.first?.link == "https://blog.example.com/post/1", "★ 链接")
check(feed?.items.first?.date == "Mon, 01 Jan 2026 08:00:00 +0800", "★ pubDate")
check(feed?.items.first?.summary == "Hello world", "★ 摘要去 HTML")
check(feed?.items.first?.content == "Full content here", "★ CDATA 脱壳 + 去标签")
check(feed?.items.last?.content == "只有摘要", "★ 没 content 就回退 summary")
check(feed?.description == "写点东西", "★ 频道描述")
let atom = """
<feed><title>原子</title><link href="https://a.example"/>
<entry><title>E1</title><link href="https://a.example/e1"/><updated>2026-01-01</updated><summary>摘要文字</summary></entry>
</feed>
"""
let af = RSSFeedParser.parse(atom)
check(af?.title == "原子" && af?.items.count == 1, "★ Atom 也认（entry）")
check(af?.items.first?.link == "https://a.example/e1", "★ Atom 的 link href")
check(af?.items.first?.date == "2026-01-01", "★ Atom 的 updated 当日储")
check(RSSFeedParser.parse("这不是 feed") == nil, "★ 不是 feed => nil")
check(RSSFeedParser.decodeEntities("&#x4E2D;&#25991;") == "中文", "★ 十六进制 + 十进制数字实体")
check(RSSFeedParser.blocks("item", in: "<items>x</items>").isEmpty, "★ <items> 不会被当成 <item>")
check(RSSFeedParser.stripHTML("<p>a<br/>b</p>") == "a b", "★ 去标签压空白")

let rsSuite = UserDefaults(suiteName: "p4b-rss-" + UUID().uuidString)!
check(RSSStore.list(defaults: rsSuite).isEmpty, "★ 默认没订阅")
_ = RSSStore.add(url: "https://blog.example.com/feed.xml", title: "我的博客", defaults: rsSuite)
check(RSSStore.list(defaults: rsSuite).count == 1 && RSSStore.list(defaults: rsSuite).first?.title == "我的博客", "★ 加订阅")
_ = RSSStore.add(url: "https://blog.example.com/feed.xml", title: "重复的", defaults: rsSuite)
check(RSSStore.list(defaults: rsSuite).count == 1, "★ 同一个地址只留一条（新标题盖旧的）")
check(RSSStore.list(defaults: rsSuite).first?.title == "重复的", "★ 新标题生效")
_ = RSSStore.add(url: "", defaults: rsSuite)
check(RSSStore.list(defaults: rsSuite).count == 1, "★ 空地址不加")
_ = RSSStore.remove(url: "https://blog.example.com/feed.xml", defaults: rsSuite)
check(RSSStore.list(defaults: rsSuite).isEmpty, "★ 删订阅")

// ── ② 书源市场（Core/SourceMarket.swift）──
let mkA: [String: Any] = ["markets": [
    ["name": "都市一组", "description": "看都市的", "sources": [
        ["bookSourceUrl": "https://a1.example", "bookSourceName": "A1"],
        ["bookSourceUrl": "https://a2.example", "bookSourceName": "A2"],
    ]],
    ["name": "空组", "sources": [["foo": "bar"]], ],
    ["name": "玄幻一组", "sources": [["bookSourceUrl": "https://b1.example", "bookSourceName": "B1"]]],
]]
let ea = SourceMarket.parse(try! JSONSerialization.data(withJSONObject: mkA))
check(ea.count == 2, "★ 形状 A：空组丢掉，剩 2 组")
check(ea.first?.name == "都市一组" && ea.first?.detail == "看都市的" && ea.first?.count == 2, "★ 分组名字 / 说明 / 数量")
check(SourceMarket.summary(ea) == "2 个分组 · 共 3 个书源", "★ 摘要")
let arrGroups: [[String: Any]] = [["name": "组一", "sources": [["bookSourceUrl": "https://c.example", "bookSourceName": "C"]]]]
check(SourceMarket.parse(try! JSONSerialization.data(withJSONObject: arrGroups)).count == 1, "★ 形状 B：顶层分组数组")
let arrSources: [[String: Any]] = [
    ["bookSourceUrl": "https://d1.example", "bookSourceName": "D1", "bookSourceComment": "挺好用"],
    ["bookSourceUrl": "https://d2.example", "bookSourceName": "D2"],
]
let ec = SourceMarket.parse(try! JSONSerialization.data(withJSONObject: arrSources))
check(ec.count == 2 && ec.first?.count == 1, "★ 形状 C：纯书源数组 => 每个一个入口")
check(ec.first?.name == "D1" && ec.first?.detail == "挺好用", "★ 书源入口名字 / 说明")
check(SourceMarket.parse(Data("not json".utf8)).isEmpty, "★ 不是 JSON => 空")
check(SourceMarket.parse(Data("{\"foo\":1}".utf8)).isEmpty, "★ 没书源 => 空")
check(SourceMarket.summary([]) == "市场里没有可导入的书源", "★ 空的摘要文案")
check(SourceMarket.isMarketURL("https://x.com/m.json") && !SourceMarket.isMarketURL("ftp://x") && !SourceMarket.isMarketURL("x.com"), "★ isMarketURL")

// ── ③ 深链路由（Core/DeepLinkRoute.swift）──
check(DeepLink.route(for: "qireaderlite://search?q=剑来") == .search("剑来"), "★ 搜索深链（q=）")
check(DeepLink.route(for: "qireaderlite://search?keyword=abc") == .search("abc"), "★ 搜索深链（keyword=）")
check(DeepLink.route(for: "qireaderlite://search") == .search(""), "★ 搜索深链没带词 => 空串（只切 tab）")
check(DeepLink.route(for: "qireaderlite://book?id=b1") == .book("b1"), "★ 开书深链")
check(DeepLink.route(for: "qireaderlite://home") == .home, "★ 首页深链")
// ⭐ 分享扩展（build 1050）：share?text=
check(DeepLink.route(for: "qireaderlite://share?text=hello%20world") == .share("hello world"), "★ 分享文字深链")
check(DeepLink.route(for: "qireaderlite://share") == .share(""), "★ 分享深链没带文字 => 空串")
check(DeepLink.route(for: URL(string: "qireaderlite://share?text=x")!) == .share("x"), "★ URL 版分享深链")
check(DeepLink.route(for: "https://example.com") == nil, "★ 别的 scheme => nil")
check(DeepLink.route(for: "qireaderlite://unknown") == nil, "★ 不认的 host => nil")
check(DeepLink.route(for: URL(string: "qireaderlite://book?id=x")!) == .book("x"), "★ URL 版一样")
check(DeepLink.scheme == "qireaderlite", "★ scheme 固定")

print("")
print("通过 " + String(pass) + " / 失败 " + String(fail))
exit(fail == 0 ? 0 : 1)
