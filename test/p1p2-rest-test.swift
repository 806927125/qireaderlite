import Foundation

// =============================================================================
// P1 收尾 + P2 余项（build 1045）纯逻辑门禁：
//   聚合搜索同名多源合并 / 离线词典 / 主题字体商店 / 朗读进阶
//   全部纯 Foundation => 沙盒 swiftc 真编真跑
// =============================================================================

var pass = 0
var fail = 0
func check(_ c: Bool, _ m: String) {
    if c { pass += 1; print("OK " + m) } else { fail += 1; print("BAD " + m) }
}

// ── ① 聚合搜索 · 同名多源合并（Core/SearchMerge.swift）──
var b1 = Book(origin: "https://a.com", bookUrl: "https://a.com/1", name: "剑来")
b1.author = "烽火戏诸侯"; b1.wordCount = "1000 万字"; b1.sourceName = "源A"
var b2 = Book(origin: "https://b.com", bookUrl: "https://b.com/2", name: "剑来")
b2.author = "烽火戏诸侯"; b2.sourceName = "源B"; b2.wordCount = "980 万字"
var b3 = Book(origin: "https://a.com", bookUrl: "https://a.com/9", name: "剑来")
b3.author = "烽火戏诸侯"; b3.sourceName = "源A"
var b4 = Book(origin: "https://c.com", bookUrl: "https://c.com/3", name: "雪中悍刀行")
b4.author = "烽火戏诸侯"; b4.sourceName = "源C"

check(SearchMerge.key(name: " 剑来 ", author: "烽火戏诸侯 ") == "剑来|烽火戏诸侯", "★ 同名键：归一化 + 作者")
check(SearchMerge.key(name: "剑来", author: "") == "剑来", "★ 没作者 => 只按书名")
check(SearchMerge.key(name: "ABC", author: "") == "abc", "★ 英文小写归一化")
check(SearchMerge.key(b1) != SearchMerge.key(b4), "★ 书名不同不归一起")
let grouped = SearchMerge.group([b1, b2, b3, b4], latency: ["https://a.com": 120, "https://b.com": 80, "https://c.com": 300])
check(grouped[SearchMerge.key(b1)]?.count == 2, "★ 同一个源重复出现只留第一条（a 源两条 => 1 条）")
check(grouped.count == 2, "★ 两本书 => 两组")
let hits = grouped[SearchMerge.key(b1)] ?? []
check(hits.count == 2 && hits[0].sourceURL == "https://a.com" && hits[0].latencyMs == 120, "★ 归并保留来源 + 耗时")
let sortedHits = SearchMerge.sorted(hits)
check(sortedHits.first?.sourceURL == "https://b.com" && sortedHits.first?.latencyMs == 80, "★ 展开按耗时升序（快的在前）")
check(SearchMerge.fastestMs(hits) == 80, "★ 最快 80 ms")
check(SearchMerge.summary(hits) == "2 个源 · 最快 80 ms", "★ 摘要：「N 个源 · 最快 xx ms」")
check(SearchMerge.needsExpand(hits), "★ 多个源 => 可展开")
check(!SearchMerge.needsExpand([hits[0]]), "★ 单源 => 不用展开")
check(SearchMerge.line(hits[0]) == "源A · 1000 万字 · 120 ms", "★ 展开行：源名 · 字数 · 耗时")
let unknownHit = SearchSourceHit(sourceURL: "u", sourceName: "源X", bookUrl: "b", wordCount: "", lastChapter: "", latencyMs: nil)
check(SearchMerge.line(unknownHit) == "源X · 字数未知 · 耗时未知", "★ 缺字数 / 耗时写未知")
let noLatency = SearchMerge.sorted([SearchSourceHit(sourceURL: "z", sourceName: "源Z", bookUrl: "z", wordCount: "", lastChapter: "", latencyMs: nil), hits[0]])
check(noLatency.first?.sourceURL == "https://a.com", "★ 没耗时的排最后")

// ── ② 离线词典（Core/OfflineDict.swift）──
let sample = "汉\thàn\t汉 (形声。)\n词典\t\t一作辞典”。汇集词语…\n坏行没有制表符\n\n短\tduǎn\t"
let entries = OfflineDict.parse(sample)
check(entries.count == 2, "★ 解析：有效行 2 条（缺列 / 空释义都丢）")
check(entries[0].word == "汉" && entries[0].pinyin == "hàn" && entries[0].explanation == "汉 (形声。)", "★ 字：三列都解对")
check(entries[1].word == "词典" && entries[1].pinyin.isEmpty && entries[1].explanation.hasPrefix("一作辞典"), "★ 词：拼音可以为空")
let exact1 = OfflineDict.lookup("汉", in: entries)
check(exact1.exact?.word == "汉" && exact1.others.isEmpty, "★ 精确命中 => 给 exact")
let pref = OfflineDict.search("词", in: entries)
check(pref.count == 1 && pref[0].word == "词典", "★ 前缀搜")
check(OfflineDict.search("典", in: entries).isEmpty, "★ 不是前缀（只在词中间）=> 不返回")
let whole = OfflineDict.lookup("词", in: entries)
check(whole.exact == nil && whole.others.first?.word == "词典", "★ 没有精确命中 => 给前缀候选")
check(OfflineDict.search(" ", in: entries).isEmpty, "★ 空白 => 空")
check(OfflineDict.lookup("", in: entries).exact == nil, "★ 空词 => nil")
let many = [OfflineDictEntry(word: "词", pinyin: "", explanation: "x"),
            OfflineDictEntry(word: "词语", pinyin: "", explanation: "y"),
            OfflineDictEntry(word: "词句", pinyin: "", explanation: "z"),
            OfflineDictEntry(word: "词汇量", pinyin: "", explanation: "w")]
check(OfflineDict.search("词", in: many).map(\.word) == ["词", "词句", "词语", "词汇量"], "★ 短的词在前（1 字 > 2 字，同长度按字序）")
check(OfflineDict.search("词", in: many, limit: 2).count == 2, "★ limit 生效")
check(OfflineDict.decode(Data(sample.utf8)).count == 2, "★ decode(Data) 与 parse 同口径")
check(OfflineDict.table.isEmpty || OfflineDict.table["汉"] != nil, "★ 沙盒没资源 => 空表不崩（真机上有资源）")

// ── ③ 主题字体商店（Core/ThemeFontStore.swift）──
check(ThemeFontStore.themes.count == 10, "★ 10 套主题卡片")
check(ThemeFontStore.themes.filter { $0.isDark }.count == 4 && ThemeFontStore.themes.filter { !$0.isDark }.count == 6, "★ 浅色 6 / 深色 4")
check(ThemeFontStore.fonts.count == 3 && ThemeFontStore.fonts.map(\.id) == [0, 1, 2], "★ 3 款字体（id 跟 ReaderFontChoice 一致）")
check(Set(ThemeFontStore.themes.map(\.id)).count == 10, "★ 主题 id 不重复")
check(ThemeFontStore.theme("xuan")?.name == "宣纸", "★ 按 id 取主题")
check(ThemeFontStore.font(2)?.name == "楷体", "★ 按 id 取字体")
check(ThemeFontStore.searchThemes("护眼").map(\.id) == ["green"], "★ 搜主题（标签命中）")
check(ThemeFontStore.searchThemes("夜间").count >= 4, "★ 搜主题（名字 / 标签含夜间）")
check(ThemeFontStore.searchThemes("").count == 10, "★ 空词 => 全部")
check(ThemeFontStore.searchThemes("找不到的").isEmpty, "★ 搜不到 => 空")
check(ThemeFontStore.currentThemeID(slotIsLight: true, light: "xuan", dark: "night", custom: "") == "xuan", "★ 浅色档取 lightTheme")
check(ThemeFontStore.currentThemeID(slotIsLight: false, light: "xuan", dark: "night", custom: "") == "night", "★ 深色档取 darkTheme")
check(ThemeFontStore.currentThemeID(slotIsLight: true, light: "xuan", dark: "night", custom: "abc") == "abc", "★ 自定义主题盖过两个槽")
check(ThemeFontStore.isCurrent("night", slotIsLight: false, light: "xuan", dark: "night", custom: ""), "★ 对勾：当前在用")
check(!ThemeFontStore.isCurrent("night", slotIsLight: true, light: "xuan", dark: "night", custom: ""), "★ 浅色档时深色主题不算当前")
check(ThemeFontStore.slotHint(for: ThemeFontStore.theme("xuan")!).contains("浅色"), "★ 提示文字：浅色")
check(ThemeFontStore.slotHint(for: ThemeFontStore.theme("night")!).contains("深色"), "★ 提示文字：深色")

// ── ④ 朗读进阶（Core/SpeechEnhanced.swift）──
let v1 = SpeechVoiceOption(id: "en-1", name: "Samantha", language: "en-US", quality: 3)
let v2 = SpeechVoiceOption(id: "zh-1", name: "婷婷", language: "zh-CN", quality: 1)
let v3 = SpeechVoiceOption(id: "zh-2", name: "李慕白", language: "zh-CN", quality: 2)
let v4 = SpeechVoiceOption(id: "zh-hk", name: "阿康", language: "zh-HK", quality: 3)
let ordered = SpeechEnhanced.sorted([v1, v2, v3, v4])
check(ordered.first?.id == "zh-hk" && ordered.last?.id == "en-1", "★ 中文优先、质量高的在前")
check(ordered.map(\.id) == ["zh-hk", "zh-2", "zh-1", "en-1"], "★ 全序：质量 => 语言 => 名字")
check(SpeechEnhanced.isChinese("zh-CN") && SpeechEnhanced.isChinese("zh") && !SpeechEnhanced.isChinese("en-US"), "★ 中文判定")
check(SpeechEnhanced.current(voiceID: "zh-2", in: [v1, v2, v3])?.name == "李慕白", "★ 当前音色")
check(SpeechEnhanced.current(voiceID: "", in: [v1]) == nil && SpeechEnhanced.current(voiceID: nil, in: [v1]) == nil, "★ 没选 / 空串 => nil")
check(SpeechEnhanced.summary(voiceID: "zh-2", in: [v1, v2, v3]) == "李慕白 · 普通话 · 增强", "★ 摘要：名字 · 语言 · 质量")
check(SpeechEnhanced.summary(voiceID: "", in: [v1]) == "系统默认", "★ 没选 => 系统默认")
check(SpeechEnhanced.summary(voiceID: "gone", in: [v1]) == "系统默认（原音色已不可用）", "★ 选过但设备没有 => 说清楚")
check(SpeechEnhanced.clampRate(0.0) == 0.1 && SpeechEnhanced.clampRate(5) == 0.9 && SpeechEnhanced.clampRate(0.55) == 0.55, "★ 语速夹 0.1…0.9")
check(SpeechEnhanced.rateText(0.5) == "0.50×" && SpeechEnhanced.rateText(9) == "0.90×", "★ 语速文案")
check(SpeechEnhanced.defaultRate == 0.5 && SpeechEnhanced.voiceKey == "speech.voice" && SpeechEnhanced.rateKey == "speech.rate", "★ 默认 0.5 / 键名跟阅读器一致")
check(v3.qualityName == "增强" && v2.languageName == "普通话" && v4.languageName == "粤语", "★ 质量 / 语言人话")

print("")
print("通过 " + String(pass) + " / 失败 " + String(fail))
exit(fail == 0 ? 0 : 1)
