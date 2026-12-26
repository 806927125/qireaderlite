import Foundation

// =============================================================================
// 手写批注的纯逻辑（build 1034）：键 / 落盘 / 去抖 / 增删（Core/ReaderInk.swift）
//   纯 Foundation ⇒ 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

func pt(_ x: Double, _ y: Double) -> InkPoint { InkPoint(x: x, y: y) }
func stroke(_ points: [InkPoint], width: Double = 0.006, color: Int = 0) -> InkStroke {
    InkStroke(points: points, width: width, color: color)
}

// ── ① 键 ──
let k = InkNoteCore.key(book: "u://1??书", chapter: 3, startOffset: 120)
check(k == "u://1??书|3|120", "★ 键 = 书|章|本页起点 → \(k)")
let parsed = InkNoteCore.parseKey(k)
check(parsed?.book == "u://1??书" && parsed?.chapter == 3 && parsed?.startOffset == 120, "★ 键能拆回去")
check(InkNoteCore.parseKey("乱写") == nil, "★ 拆不了的键 ⇒ nil")
check(InkNoteCore.parseKey("|3|120") == nil, "★ 书为空的键 ⇒ nil")
check(InkNoteCore.key(book: "b", chapter: 1, startOffset: -5) == "b|1|0", "★ 起点偏移不为负")

// ── ② 落盘（坏数据不崩）──
var map: [String: [InkStroke]] = [:]
let s1 = stroke([pt(0.1, 0.1), pt(0.2, 0.2), pt(0.3, 0.25)])
check(InkNoteCore.append(s1, to: &map, key: k), "★ append 返回真")
check(map[k]?.count == 1, "★ 加了一笔")
let data = InkNoteCore.encode(map)
let decoded = InkNoteCore.decode(data)
check(decoded[k]?.count == 1, "★ 编码再解码 ⇒ 笔画还在")
check(decoded[k]?.first?.points.count == 3, "★ 点数对得上")
check(decoded[k]?.first?.color == 0 && decoded[k]?.first?.width == 0.006, "★ 颜色/线宽保留")
check(InkNoteCore.decode(Data("not json".utf8)).isEmpty, "★ 坏 JSON ⇒ 空（不崩）")
check(InkNoteCore.decode(InkNoteCore.encode(["a|": [], "b|1|0": [s1]])).keys.count == 1, "★ 空页被过滤掉")

// ── ③ 去抖 / 归一化 ──
let dense = [pt(0.10, 0.10), pt(0.1001, 0.1001), pt(0.1002, 0.1002), pt(0.30, 0.30)]
let slim = InkNoteCore.simplify(dense)
check(slim.count == 2, "★ 太近的点被丢掉 ⇒ 2 个点 → \(slim.count)")
check(InkNoteCore.simplify([pt(0.5, 0.5)]).count == 2, "★ 只点一下 ⇒ 补成两点（画得出圆点）")
check(InkNoteCore.simplify([]).isEmpty, "★ 空 ⇒ 空")
let wild = InkNoteCore.simplify([pt(-1, 2), pt(0.5, -0.3)])
check(wild.allSatisfy { $0.x >= 0 && $0.x <= 1 && $0.y >= 0 && $0.y <= 1 }, "★ 出界的点被夹到 0…1")
check(InkNoteCore.clamp(pt(1.5, -0.2)) == pt(1, 0), "★ clamp")

let oneDot = stroke([pt(0.1, 0.1)])
check(InkNoteCore.append(oneDot, to: &map, key: k), "★ 只点一下也算一笔（补成两点 ⇒ 画成圆点）")
check(map[k]?.count == 2, "★ 加进去后 2 笔")
let thin = stroke([pt(0.4, 0.4), pt(0.5, 0.5)], width: 0.0)
InkNoteCore.append(thin, to: &map, key: k)
check((map[k]?.last?.width ?? 0) >= 0.001, "★ 线宽夹到最小 0.001")
check(map[k]?.count == 3, "★ 现在 3 笔")

// ── ④ 撤销 / 清空 / 按书删 ──
check(InkNoteCore.undoLast(&map, key: k), "★ 撤销一笔")
check(map[k]?.count == 2, "★ 撤销后剩 2 笔")
check(InkNoteCore.undoLast(&map, key: k) && InkNoteCore.undoLast(&map, key: k), "★ 再撤两笔")
check(map[k] == nil, "★ 撤到空 ⇒ 键删掉（不留空数组）")
check(!InkNoteCore.undoLast(&map, key: k), "★ 没笔可撤 ⇒ 返回假")

var map2: [String: [InkStroke]] = [:]
InkNoteCore.append(stroke([pt(0.1, 0.1), pt(0.2, 0.2)]), to: &map2, key: "书A|1|0")
InkNoteCore.append(stroke([pt(0.1, 0.1), pt(0.2, 0.2)]), to: &map2, key: "书A|2|0")
InkNoteCore.append(stroke([pt(0.1, 0.1), pt(0.2, 0.2)]), to: &map2, key: "书B|1|0")
check(InkNoteCore.pageCount(map2) == 3, "★ pageCount = 3")
check(InkNoteCore.clear(&map2, key: "书A|1|0"), "★ 清空一页返回真")
check(map2["书A|1|0"] == nil && InkNoteCore.pageCount(map2) == 2, "★ 清空后那一页没了")
check(InkNoteCore.clear(&map2, key: "没有这页") == false, "★ 清不存在的页 ⇒ 假")
check(InkNoteCore.removeBook("书A", from: &map2) == 1, "★ 按书删：只删掉书A剩下的 1 页 → \(InkNoteCore.pageCount(map2))")
check(map2["书B|1|0"] != nil, "★ 别的书不动")

// ── ⑤ 上限 ──
var big: [String: [InkStroke]] = [:]
let key = "书|9|0"
for i in 0..<(InkNoteCore.maxStrokesPerPage + 20) {
    InkNoteCore.append(stroke([pt(Double(i % 100) / 200 + 0.01, 0.1), pt(Double(i % 100) / 200 + 0.02, 0.2)]), to: &big, key: key)
}
check(big[key]?.count == InkNoteCore.maxStrokesPerPage, "★ 一页最多 \(InkNoteCore.maxStrokesPerPage) 笔（超过丢最老的）")
let huge = stroke((0..<5000).map { pt(Double($0 % 400) / 400, Double($0 % 300) / 300) })
check(InkNoteCore.simplify(huge.points).count <= InkNoteCore.maxPointsPerStroke, "★ 一笔点数封顶")

print("\n通过 \(pass) / 失败 \(fail)")
if fail > 0 { exit(1) }
