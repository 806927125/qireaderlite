import Foundation

// =============================================================================
// 汉字注音（build 1033）：读音表 / 原生区间 / 网页 span（纯 Foundation）
//   Core/PinyinTable.swift + Core/PinyinRuby.swift ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── ① 资源在 & 真读得到 ──
let url = URL(fileURLWithPath: "QiReaderLite/Resources/PinyinTable.json")
let data = (try? Data(contentsOf: url)) ?? Data()
check(data.count > 50_000, "★ 读音表资源在（>50KB）")
let table = PinyinTable.decode(data)
check(table != nil, "★ 资源能解析")
check(table?.count == PinyinTable.span, "★ 基本区字数对得上（20992）")
// ⚠️ 沙盒里是命令行可执行文件，没有 Bundle.main 资源 ⇒ 用注入的表测（iOS 上 Bundle.main 会拿到同一个文件）
let tbl = table ?? []
check(!tbl.isEmpty, "★ 表解析出来不空")

// ── ② 常用字读音 ──
check(PinyinTable.reading(for: "汉", in: tbl) == "hàn", "★ 汉 ⇒ hàn")
check(PinyinTable.reading(for: "字", in: tbl) == "zì", "★ 字 ⇒ zì")
check(PinyinTable.reading(for: "了", in: tbl) == "le", "★ 了 ⇒ le（多音字取最常用）")
check(PinyinTable.reading(for: "行", in: tbl) == "xíng", "★ 行 ⇒ xíng")
check(PinyinTable.reading(for: "重", in: tbl) == "zhòng", "★ 重 ⇒ zhòng")
check(PinyinTable.reading(for: "〇") == "líng", "★ 〇 ⇒ líng（不在基本区，单独补）")
check(PinyinTable.reading(for: "A", in: tbl) == nil, "★ 拉丁字母不注音")
check(PinyinTable.reading(for: "，", in: tbl) == nil, "★ 标点不注音")
check(PinyinTable.reading(for: "𠮷", in: tbl) == nil, "★ 基本区外的字（扩展 B）不注音")
var holeTable = [String](repeating: "x", count: PinyinTable.span)
holeTable[0x6C49 - Int(PinyinTable.base)] = ""
check(PinyinTable.reading(for: "汉", in: holeTable) == nil, "★ 注入表里空串 ⇒ 没读音（表够长但这一格是空的）")

// ── ③ 坏资源不崩 ──
check(PinyinTable.decode(Data("not json".utf8)) == nil, "★ 坏 JSON ⇒ nil")
check(PinyinTable.decode(Data("{\"base\":19968,\"count\":3,\"readings\":\"a,b\"}".utf8)) == nil, "★ 条数不够 ⇒ nil（不许错位）")
check(PinyinTable.decode(Data("{\"base\":1,\"count\":1,\"readings\":\"a\"}".utf8)) == nil, "★ base 不是基本区 ⇒ nil")
let tiny = PinyinTable.decode(Data("{\"base\":19968,\"count\":2,\"readings\":\"hàn,,\"}".utf8))
check(tiny?.count == 2 && tiny?[0] == "hàn" && tiny?[1] == "", "★ 尾随逗号不丢项（空串 = 没收录）")

// ── ④ 哪些字要注音 ──
check(PinyinRuby.isAnnotatable("汉"), "★ 汉字要注音")
check(PinyinRuby.isAnnotatable("〇"), "★ 〇 要注音")
check(!PinyinRuby.isAnnotatable("a") && !PinyinRuby.isAnnotatable("1") && !PinyinRuby.isAnnotatable("，") && !PinyinRuby.isAnnotatable(" "), "★ 字母/数字/标点/空格不注音")

// ── ⑤ 原生区间（UTF-16 下标，跟 attributed string 对齐）──
let ranges = PinyinRuby.ranges("汉A字") { PinyinTable.reading(for: $0, in: tbl) }
check(ranges.count == 2, "★ 汉A字 ⇒ 2 个注音区间")
check(ranges.first?.0 == NSRange(location: 0, length: 1) && ranges.first?.1 == "hàn", "★ 第 1 个：位置 0 长 1 读 hàn")
check(ranges.count > 1 && ranges[1].0 == NSRange(location: 2, length: 1) && ranges[1].1 == "zì", "★ 第 2 个：位置 2（跳过 A）长 1 读 zì")
let astral = PinyinRuby.ranges("𠮷汉") { PinyinTable.reading(for: $0, in: tbl) }
check(astral.count == 1 && astral.first?.0 == NSRange(location: 2, length: 1), "★ 代理对占 2 个 UTF-16 ⇒ 后面的汉在位置 2")
check(PinyinRuby.ranges("") { PinyinTable.reading(for: $0, in: tbl) }.isEmpty, "★ 空串 ⇒ 空区间")
let custom = PinyinRuby.ranges("汉字") { $0 == "汉" ? "hàn" : nil }
check(custom.count == 1 && custom.first?.1 == "hàn", "★ 注音函数可注入（只有 汉 有读音）")

// ── ⑥ 网页 span（不进文字内容 ⇒ 偏移不变）──
let html = PinyinRuby.webHTML("汉A字") { PinyinTable.reading(for: $0, in: tbl) }
check(html == "<span class=\"qr-py\" data-py=\"hàn\">汉</span>A<span class=\"qr-py\" data-py=\"zì\">字</span>", "★ 网页 HTML：汉字包 span，非汉字原样")
check(!html.contains("hàn</") && html.contains("data-py=\"hàn\""), "★ 拼音只在 data-py 属性里（没进文字）")
check(PinyinRuby.webHTML("汉") { PinyinTable.reading(for: $0, in: tbl) } == #"<span class="qr-py" data-py="hàn">汉</span>"#, "★ 单个字也包")
check(PinyinRuby.webHTML("A&B") == "A&amp;B", "★ HTML 转义（&）")
check(PinyinRuby.webHTML("<b>") == "&lt;b&gt;", "★ HTML 转义（< >）")
check(PinyinRuby.webHTML("\"x\"") == "&quot;x&quot;", "★ HTML 转义（引号）")
check(PinyinRuby.webHTML("a'b") == "a&#39;b", "★ HTML 转义（单引号）")

// 把 span 扒掉后必须逐字等于原文（这就是「偏移不变」的机器证明）
func stripSpans(_ s: String) -> String {
    var out = s
    while let r = out.range(of: "<span class=\"qr-py\" data-py=\"", options: .literal) {
        // 去掉到第一个 ">" 为止（含 >）
        if let close = out[r.lowerBound...].firstIndex(of: ">") {
            out.removeSubrange(r.lowerBound...close)
        } else { break }
    }
    return out.replacingOccurrences(of: "</span>", with: "")
        .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
        .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
}
let sample = "他说：“汉字注音，行不行？A1 测试。”"
check(stripSpans(PinyinRuby.webHTML(sample) { PinyinTable.reading(for: $0, in: tbl) }) == sample, "★ 扒掉 span（+反转义）逐字等于原文 ⇒ 偏移/划词/复制不变")

// 多注音字也一个字都不多不少
let long = "魑魅魍魉，饕餮之徒；龌龊。"
check(stripSpans(PinyinRuby.webHTML(long) { PinyinTable.reading(for: $0, in: tbl) }) == long, "★ 生僻字长句同样逐字对得上")
let annotated = PinyinRuby.ranges(long) { PinyinTable.reading(for: $0, in: tbl) }
check(annotated.count == 10, "★ 生僻字长句 10 个字都有读音（魑魅魍魉饕餮之徒龌龊）→ \(annotated.count)")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
