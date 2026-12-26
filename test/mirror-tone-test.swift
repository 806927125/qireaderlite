import Foundation

// =============================================================================
// 离线镜像（OfflineMirrorCodec）+ 封面取色（CoverToneMath）行为探针
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── OfflineMirrorCodec.make ──
let m = OfflineMirrorCodec.make(bookUrl: "u://book", bookName: "长夜", chapters: [
    (title: "第2章", index: 2, text: "正文二"),
    (title: "第1章", index: 0, text: "正文一"),
    (title: "空的", index: 1, text: "   "),
    (title: "第3章", index: 3, text: "正文三"),
], createdAt: 100)
check(m.format == "qireaderlite-offline-mirror" && m.version == 1, "★ 镜像带格式头 + 版本")
check(m.bookUrl == "u://book" && m.bookName == "长夜" && m.createdAt == 100, "★ 镜像带书信息 + 导出时间")
check(m.chapters.count == 3 && m.chapters.map { $0.index } == [0, 2, 3], "★ 去掉空正文 + 按整表下标排序")
check(m.chapters.first?.title == "第1章" && m.chapters.first?.text == "正文一", "★ 章节带标题 + 正文")

// ── encode / decode ──
let data = OfflineMirrorCodec.encode(m)
check(data != nil, "★ encode 出数据")
let back = data.flatMap { OfflineMirrorCodec.decode($0) }
check(back == m, "★ encode → decode 往返一致")
check(OfflineMirrorCodec.encode(m) == data, "★ sortedKeys ⇒ 同一份镜像字节稳定（可对拍/去重）")
check(OfflineMirrorCodec.decode(Data("not json".utf8)) == nil, "★ 非 JSON ⇒ nil")
if let data, let s = String(data: data, encoding: .utf8) {
    let badFormat = s.replacingOccurrences(of: "qireaderlite-offline-mirror", with: "something-else")
    check(OfflineMirrorCodec.decode(Data(badFormat.utf8)) == nil, "★ 格式头不对 ⇒ nil")
    let badVer = s.replacingOccurrences(of: "\"version\":1", with: "\"version\":99")
    check(OfflineMirrorCodec.decode(Data(badVer.utf8)) == nil || !badVer.contains("99"), "★ 版本不对 ⇒ nil（或 JSON 结构不匹配也是 nil）")
}
let empty = OfflineMirror(bookUrl: "u", bookName: "b", createdAt: 0, chapters: [])
check(OfflineMirrorCodec.decode(OfflineMirrorCodec.encode(empty) ?? Data()) == nil, "★ 一章都没有 ⇒ nil")

// ── match（按当前目录对齐）──
let cur: [(index: Int, title: String)] = [(0, "第1章"), (1, "第2章"), (2, "第3章")]
let mirror: [OfflineMirrorChapter] = [
    OfflineMirrorChapter(title: "第2章", index: 1, text: "t2"),     // index+title 都对
    OfflineMirrorChapter(title: "第1章", index: 9, text: "t1"),     // index 不对 ⇒ 按标题找到 0
    OfflineMirrorChapter(title: "不存在", index: 5, text: "tx"),     // 对不上 ⇒ 跳过
    OfflineMirrorChapter(title: "第2章", index: 7, text: "dup"),   // 第 2 章已用过 ⇒ 跳过
]
let matched = OfflineMirrorCodec.match(mirror: mirror, current: cur)
check(matched.count == 2, "★ 对齐：2 章对上（index 错但标题对的也算；对不上/重复的跳过）")
check(matched[0].wholeIndex == 1 && matched[0].text == "t2", "★ 第一行：index+title 都对 ⇒ 原下标")
check(matched[1].wholeIndex == 0 && matched[1].text == "t1", "★ 第二行：index 不对 ⇒ 按标题找到第 0 章")
let cur2: [(index: Int, title: String)] = [(0, "改名了"), (1, "第2章"), (2, "第1章")]
let matched2 = OfflineMirrorCodec.match(mirror: [OfflineMirrorChapter(title: "第1章", index: 0, text: "x")], current: cur2)
check(matched2.count == 1 && matched2[0].wholeIndex == 2, "★ index 撞了但标题不同 ⇒ 不吃 index，按标题找到第 2 章")

// ── CoverToneMath.dominant ──
func px(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) -> [UInt8] { [r, g, b, a] }
let transparent = (0..<4).flatMap { _ in px(255, 0, 0, 0) }
check(CoverToneMath.dominant(rgba: transparent, width: 2, height: 2) == nil, "★ 全透明 ⇒ nil")
let blacks = (0..<4).flatMap { _ in px(10, 10, 10) }
check(CoverToneMath.dominant(rgba: blacks, width: 2, height: 2) == nil, "★ 全太黑（黑边）⇒ nil")
let whites = (0..<4).flatMap { _ in px(250, 250, 250) }
check(CoverToneMath.dominant(rgba: whites, width: 2, height: 2) == nil, "★ 全太白（白底）⇒ nil")
let blues = (0..<4).flatMap { _ in px(0, 0, 255) }
let blue = CoverToneMath.dominant(rgba: blues, width: 2, height: 2)
check(blue != nil && (blue?.b ?? 0) > 0.95 && (blue?.r ?? 1) < 0.05, "★ 纯蓝封面 ⇒ 主色蓝")
let mix = (0..<4).flatMap { _ in px(255, 0, 0) } + (0..<4).flatMap { _ in px(128, 128, 128) }
let mixTone = CoverToneMath.dominant(rgba: mix, width: 4, height: 2)
check(mixTone != nil && (mixTone?.r ?? 0) > 0.85 && (mixTone?.g ?? 1) < 0.2, "★ 红 + 灰混合 ⇒ 饱和度加权后偏红（灰不抢）")
let lowAlpha = [px(255, 0, 0, 100), px(255, 0, 0, 100)].flatMap { $0 }
check(CoverToneMath.dominant(rgba: lowAlpha, width: 1, height: 2) == nil, "★ alpha 低于阈值 ⇒ 不算")

// ── fitForButton ──
let grayFit = CoverToneMath.fitForButton(CoverTone(r: 0.5, g: 0.5, b: 0.5))
check(grayFit.r > grayFit.g && abs(grayFit.g - grayFit.b) < 0.001, "★ 灰色 ⇒ 饱和度提到 ≥0.35（有颜色了）")
check(grayFit.luminance <= 0.55, "★ 规整后亮度 ≤ 0.55（白字能读）")
let yellowFit = CoverToneMath.fitForButton(CoverTone(r: 1, g: 1, b: 0))
check(yellowFit.luminance <= 0.501 && yellowFit.prefersLightText, "★ 亮黄 ⇒ 压暗到亮度 ≤0.5（白字可读）")
let whiteFit = CoverToneMath.fitForButton(CoverTone(r: 1, g: 1, b: 1))
check(whiteFit.luminance <= 0.501 && whiteFit.luminance > 0.4, "★ 纯白 ⇒ 压暗到 0.5 附近")
let darkFit = CoverToneMath.fitForButton(CoverTone(r: 0.01, g: 0, b: 0))
check(darkFit.luminance >= 0.05, "★ 几乎全黑 ⇒ 提亮到能看见")

// ── hex / parse ──
let parsed = CoverToneMath.parse(hex: "#3366cc")
check(parsed != nil && abs((parsed?.r ?? 0) - 0.2) < 0.01 && abs((parsed?.g ?? 0) - 0.4) < 0.01 && abs((parsed?.b ?? 0) - 0.8) < 0.01, "★ parse #3366cc")
check(parsed?.hex == "#3366cc", "★ hex 往返")
check(CoverToneMath.parse(hex: "3366CC")?.hex == "#3366cc", "★ 不带 # / 大写也认")
check(CoverToneMath.parse(hex: "bad") == nil && CoverToneMath.parse(hex: "#12345") == nil && CoverToneMath.parse(hex: "#gggggg") == nil, "★ 乱写的 hex ⇒ nil")
check(CoverTone(r: 1.5, g: -1, b: 0.5).hex == "#ff0080", "★ hex 夹到 0...255")
check(CoverTone(r: 0.05, g: 0.05, b: 0.05).prefersLightText && !CoverTone(r: 0.9, g: 0.9, b: 0.9).prefersLightText, "★ 深色底配浅字 / 浅色底配深字")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
