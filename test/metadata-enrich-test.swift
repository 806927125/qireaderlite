import Foundation

/// **探针：元数据补全（百度百科候选解析）**（2026-12-31 · 用户「元数据补全应该去百度里找候选」）
///
/// ⚠️ 百度百科搜索结果页的真实 HTML 形态（2026-12-31 实测）：
///   <ul class="search-list" alog-group="g-1" id="searchList">
///     <li><a href="…"><span><em>大梦主</em>_百度百科</span><em class="arrow"></em>
///         <p>《<em>大梦主</em>》是阅文集团白金作家忘语创作的幻想修仙小说，2020年5月20日起…</p></a></li>
///   </ul>
/// ⇒ 解析必须扛：<em> 标签、_百度百科 / - 百度百科 后缀、括号里的补充说明、没有作者的词条
var __passes = 0
var __fails = 0
func check(_ cond: Bool, _ msg: String) {
    if cond { __passes += 1; print("  ✅ " + msg) }
    else { __fails += 1; print("  ❌ " + msg) }
}

let fixture = """
<!DOCTYPE html><html><head><title>搜索结果页</title></head><body>
<div class="main" id="main">
<div class="note">百度百科尚未收录词条"大梦主"，您也可以查看以下与"大梦主"内容相关的词条</div>
<ul class="search-list" alog-group="g-1" id="searchList">
<li>
<a href="http://baike.baidu.com/item/%E5%A4%A7%E6%A2%A6%E4%B8%BB/50157778">
<span><em>大梦主</em>_百度百科</span><em class="arrow"></em>
<p>《<em>大梦主</em>》是阅文集团白金作家忘语创作的幻想修仙小说，2020年5月20日起于起点中文网连载，2022年7月22日完结，全文436万字。</p>
</a>
</li>
<div class="grey"></div>
<li>
<a href="http://baike.baidu.com/item/2">
<span><em>凡人修仙传</em>(忘语创作的长篇网络小说) - 百度百科</span><em class="arrow"></em>
<p>《<em>凡人修仙传</em>》是网络作家忘语的长篇仙侠小说，2008年2月至2013年9月连载于起点中文网。</p>
</a>
</li>
<div class="grey"></div>
<li>
<a href="http://baike.baidu.com/item/3">
<span><em>沈落</em>(小说《大梦主》及其衍生作品中的角色) - 百度百科</span><em class="arrow"></em>
<p>沈落出身富商家庭，自幼体弱多病，为延续性命开始修仙。</p>
</a>
</li>
</ul>
</div></body></html>
"""

print("── ① 解析百度百科搜索结果页 ──")
let list = MetadataEnrich.parseSearchPage(fixture)
check(list.count == 3, "① 三个 <li> 都解析出来（实际 \(list.count)）")
if list.count == 3 {
    check(list[0].sourceName == "百度百科", "① 来源名 = 百度百科")
    check(list[0].title == "大梦主", "① 词条名去掉 _百度百科 后缀（\(list[0].title)）")
    check(list[0].authors == "忘语", "① 从「作家忘语创作」抠出作者（\(list[0].authors)）")
    check(list[0].year == "2020", "① 从「2020年5月」抠出年份（\(list[0].year)）")
    check(!list[0].intro.contains("<"), "① 摘要里的 <em> 标签已去掉")
    check(list[0].intro.contains("大梦主"), "① 摘要正文还在")
    check(list[0].coverURL.isEmpty, "① 搜索页没有封面 ⇒ coverURL 为空（不覆盖原封面）")
    check(list[1].title == "凡人修仙传", "① 带括号说明的标题：取基本名（\(list[1].title)）")
    check(list[1].authors == "忘语", "① 「网络作家忘语的长篇…」⇒ 忘语（\(list[1].authors)）")
    check(list[1].year == "2008", "① 年份 2008（\(list[1].year)）")
    check(list[2].title == "沈落", "① 角色词条也能出候选（\(list[2].title)）")
    check(list[2].authors.isEmpty, "① 摘要里没有作者线索 ⇒ 作者留空（不瞎编）")
}

print("── ② 标题清洗 ──")
let a = MetadataEnrich.splitTitle("大梦主_百度百科")
check(a.base == "大梦主" && a.desc.isEmpty, "② _百度百科 后缀去掉")
let b = MetadataEnrich.splitTitle("凡人修仙传(忘语创作的长篇网络小说) - 百度百科")
check(b.base == "凡人修仙传" && b.desc == "忘语创作的长篇网络小说", "② 括号说明拆到 desc（\(b.base) / \(b.desc)）")
let c = MetadataEnrich.splitTitle("普通词条")
check(c.base == "普通词条" && c.desc.isEmpty, "② 没后缀没括号 ⇒ 原样")

print("── ③ 作者 / 年份抽取 ──")
check(MetadataEnrich.extractAuthor("作者：张三") == "张三", "③ 作者：张三")
check(MetadataEnrich.extractAuthor("作者简介 李四，本名王五") == "李四", "③ 作者简介 李四（跳过空格）")
check(MetadataEnrich.extractAuthor("《X》是网络作家忘语的长篇仙侠小说") == "忘语", "③ 网络作家忘语的那长篇…")
check(MetadataEnrich.extractAuthor("忘语创作的长篇网络小说") == "忘语", "③ 「忘语创作」⇒ 忘语")
check(MetadataEnrich.extractAuthor("完全没有线索的一句话") == "", "③ 没线索 ⇒ 空（不乱填）")
check(MetadataEnrich.extractYear("于2020年5月20日起连载") == "2020", "③ 年份 2020")
check(MetadataEnrich.extractYear("没有年份") == "", "③ 没年份 ⇒ 空")

print("── ④ 不该崩的输入 ──")
check(MetadataEnrich.parseSearchPage("").isEmpty, "④ 空 HTML ⇒ 空数组")
check(MetadataEnrich.parseSearchPage("<html><body>没有结果</body></html>").isEmpty, "④ 没有 searchList ⇒ 空数组")
check(MetadataEnrich.parseSearchPage("<ul class=\"search-list\"><li>坏的</li></ul>").isEmpty, "④ 坏条目跳过（没有 span）")
check(MetadataEnrich.searchListBlock("x").nilCheck, "④ 没有列表 ⇒ nil")
extension Optional { var nilCheck: Bool { self == nil } }

print((__fails == 0 ? "✅ " : "❌ ") + "通过 " + String(__passes) + " / 失败 " + String(__fails))
exit(__fails == 0 ? 0 : 1)
