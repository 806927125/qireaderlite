#!/usr/bin/env node
/**
 * 门禁：P1 收尾 + P2 余项（build 1045）
 *
 *   ① 聚合搜索同名多源合并（Core/SearchMerge.swift + SearchView）
 *   ② 离线词典（Core/OfflineDict.swift + Resources/OfflineDict.txt + DictionaryScreen）
 *   ③ 主题字体商店（Core/ThemeFontStore.swift + ThemeFontStoreScreen）
 *   ④ 朗读进阶（Core/SpeechEnhanced.swift + SpeechEnhanceSheet + 朗读设置入口）
 *   ⑤ 门禁登记
 */
const fs = require('fs');
const path = require('path');
const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✓', m); } else { fail++; console.log('  ✗', m); } };

console.log('── ① 聚合搜索 · 同名多源合并 ──');
const sm = read('QiReaderLite/Core/SearchMerge.swift');
ok(/struct SearchSourceHit: Hashable, Identifiable/.test(sm) && /enum SearchMerge/.test(sm), 'SearchMerge 在 Core（纯 Foundation）');
ok(/static func key\(name: String, author: String\) -> String/.test(sm) && /return a\.isEmpty \? n : n \+ "\|" \+ a/.test(sm), '同名键 = 书名（+ 作者）都归一化');
ok(/static func group\(_ books: \[Book\], latency: \[String: Int\] = \[:\]\) -> \[String: \[SearchSourceHit\]\]/.test(sm) && /if !list\.contains\(where: \{ \$0\.sourceURL == b\.origin \}\)/.test(sm), 'group：按书名归并，同源重复只留第一条');
ok(/case let \(x\?, y\?\): return x < y/.test(sm) && /case \(_\?, nil\): return true/.test(sm), 'sorted：耗时升序，没耗时的排最后');
ok(/static func summary\(_ hits: \[SearchSourceHit\]\) -> String/.test(sm) && /个源/.test(sm) && /最快/.test(sm), 'summary：「N 个源 · 最快 xx ms」');
ok(/static func line\(_ hit: SearchSourceHit\) -> String/.test(sm) && /unknownWordCount/.test(sm) && /unknownLatency/.test(sm), 'line：源名 · 字数 · 耗时（缺了写未知）');
const search = read('QiReaderLite/Features/Search/SearchView.swift');
ok(/@State private var hitsByKey: \[String: \[SearchSourceHit\]\] = \[:\]/.test(search)
   && /@State private var expandedKeys: Set<String> = \[\]/.test(search)
   && /@State private var latencyBySource: \[String: Int\] = \[:\]/.test(search), '状态：归并表 / 展开集合 / 各源耗时');
ok(/private func foldedRow\(_ b: Book, index i: Int\) -> some View/.test(search)
   && /let hits = hitsByKey\[key\] \?\? \[SearchMerge\.hit\(b, latency: latencyBySource\)\]/.test(search), 'foldedRow：拿归并表里这一行的所有源（没有退化成自己一条）');
ok(search.includes('foldedRow(b, index: i)') && search.indexOf('foldedRow(b, index: i)') > 0, '分支里真的调用 foldedRow（不是只写了个函数）');
ok(/SearchMerge\.summary\(hits\)/.test(search) && /expandedKeys\.insert\(key\)/.test(search) && /expandedKeys\.remove\(key\)/.test(search), '行下摘要 + 点开展开 / 收起');
ok(/ForEach\(SearchMerge\.sorted\(hits\)\) \{ hit in/.test(search) && /Text\(SearchMerge\.line\(hit\)\)/.test(search), '展开后每个源一行（快的在前）');
ok(/hitsByKey = SearchMerge\.group\(collected, latency: latency\)/.test(search) && /latencyBySource = latency/.test(search), 'publish：边搜边上屏时同步重建归并表 + 耗时');
ok(/latency\[url\] = ms/.test(search) && /withTaskGroup\(of: \(String, Result<\[Book\], Error>, Int\)\.self\)/.test(search), '每个源搜完记一笔耗时');
ok(/let \(url, result, ms\) = r/.test(search) && /let unique = BookDedup\.unique\(results\)/.test(search), '结果带 ms 回来；去重仍是全局的');
ok(!/resultSections\(unique\)/.test(search), '旧的「按源分节」已改为「同名合并」（不然两套并列）');
const ats = read('test/auto-turn-stats-groups-search.test.js');
ok(/同名多源合入一行/.test(ats) && /foldedRow\(b, index: i\)/.test(ats), '旧门禁已改成同名合并的口径');

console.log('── ② 离线词典 ──');
const od = read('QiReaderLite/Core/OfflineDict.swift');
ok(/struct OfflineDictEntry: Hashable/.test(od) && /enum OfflineDict/.test(od), 'OfflineDict 模型 + 逻辑在 Core');
ok(/static func parse\(_ text: String\) -> \[OfflineDictEntry\]/.test(od) && /line\.split\(separator: fieldSeparator, maxSplits: 2/.test(od), 'parse：每行 词\t拼音\t释义（maxSplits 2）');
ok(/static func lookup\(_ keyword: String, in entries: \[OfflineDictEntry\]/.test(od) && /let exact = entries\.first \{ \$0\.word == q \}/.test(od), 'lookup：先精确、再前缀');
ok(/static func search\(_ keyword: String, in entries: \[OfflineDictEntry\]/.test(od) && /\.sorted \{ \(\$0\.word\.count, \$0\.word\) < \(\$1\.word\.count, \$1\.word\) \}/.test(od), 'search：短的词在前，同长度按字序');
ok(/static let maxSuggestions = 30/.test(od), '候选最多 30 条');
ok(/withExtension: "txt"/.test(od) && /OfflineDict/ .test(od), '资源名 OfflineDict.txt');
const dictRaw = read('QiReaderLite/Resources/OfflineDict.txt');
const dictLines = dictRaw.split('\n').filter((l) => l.length > 0);
let badLines = 0, charLines = 0, wordLines = 0;
const dictMap = new Map();
for (const line of dictLines) {
  const p = line.split('\t');
  if (p.length !== 3 || !p[0] || !p[2]) { badLines++; continue; }
  if (p[1]) charLines++; else wordLines++;
  dictMap.set(p[0], p);
}
ok(badLines === 0, '每条都是 3 列（词 / 拼音 / 释义）且释义非空（坏行 ' + badLines + '）');
ok(charLines >= 15000 && wordLines >= 18000, '字 ' + charLines + ' 条 + 词 ' + wordLines + ' 条（都在上限内）');
ok(Buffer.byteLength(dictRaw, 'utf8') > 2000000, '资源大小 > 2MB（确实带上了词表）');
let samplesOK = true; const miss = [];
for (const w of ['汉', '词', '龙', '词典', '小说', '阅读', '字典', '中国']) {
  const e = dictMap.get(w);
  if (!e) { samplesOK = false; miss.push(w); continue; }
  if (w.length === 1 && !e[1]) { samplesOK = false; miss.push(w + '(缺拼音)'); }
  if (w.length > 1 && e[2].length < 4) { samplesOK = false; miss.push(w + '(缺释义)'); }
}
ok(samplesOK, '抽样查得到：汉 / 词 / 龙 / 词典 / 小说 / 阅读 / 字典 / 中国（缺：' + miss.join(',') + '）');
ok(!dictRaw.includes('Legado'), '词表里不出现引擎名');
const dictUI = read('QiReaderLite/Features/Settings/DictionaryScreen.swift');
ok(/struct DictionaryScreen: View/.test(dictUI) && /OfflineDict\.lookup\(keyword\)/.test(dictUI), '离线词典页调 OfflineDict.lookup');
ok(/@State private var exact: OfflineDictEntry\?/.test(dictUI) && /@State private var others: \[OfflineDictEntry\] = \[\]/.test(dictUI), '精确结果 + 其他候选两份状态');
ok(/其他匹配/.test(dictUI) && /onChange\(of: keyword\)/.test(dictUI), '边输边查 + 候选列表');

console.log('── ③ 主题字体商店 ──');
const tf = read('QiReaderLite/Core/ThemeFontStore.swift');
ok(/struct StoreThemeEntry: Hashable, Identifiable/.test(tf) && /struct StoreFontEntry: Hashable, Identifiable/.test(tf), '主题 / 字体条目模型');
ok((tf.match(/StoreThemeEntry\(id: "/g) || []).length === 10, '10 套主题卡片');
ok((tf.match(/isDark: true\)/g) || []).length === 4, '深色 4 套 / 浅色 6 套');
ok((tf.match(/StoreFontEntry\(id: /g) || []).length === 3, '3 款字体（id 0/1/2）');
ok(/static func searchThemes\(_ keyword: String, in list: \[StoreThemeEntry\]\? = nil\) -> \[StoreThemeEntry\]/.test(tf), 'searchThemes 能搜');
ok(/static func currentThemeID\(slotIsLight: Bool, light: String, dark: String, custom: String\) -> String/.test(tf) && /return slotIsLight \? light : dark/.test(tf), 'currentThemeID：按槽取，自定义盖过');
const tfUI = read('QiReaderLite/Features/Settings/ThemeFontStoreScreen.swift');
ok(/struct ThemeFontStoreScreen: View/.test(tfUI) && /ThemeFontStore\.searchThemes\(keyword\)/.test(tfUI), '商店页（主题能搜）');
ok(/ReaderThemeSpec\.find\(e\.id\)/.test(tfUI) && /spec\?\.bg/.test(tfUI) && /spec\?\.fg/.test(tfUI), '卡片用主题自己的色块预览（bg / fg）');
ok(/if slotIsLight \{ lightTheme = e\.id \} else \{ darkTheme = e\.id \}/.test(tfUI), 'applyTheme：只写当前档的槽（浅 / 深各管各）');
ok(/customTheme = ""/.test(tfUI) && /@AppStorage\("reader\.customTheme"\)/.test(tfUI), '选主题顺手清掉自定义主题（否则点了没反应）');
ok(/font = f\.id/.test(tfUI) && /customFont = ""/.test(tfUI) && /@AppStorage\("reader\.customFont"\)/.test(tfUI), '选字体顺手清掉导入字体（同键）');
ok(/ThemeFontStore\.isCurrent\(e\.id/.test(tfUI) && /ThemeFontStore\.slotHint/.test(tfUI), '对勾 + 浅/深提示都走 Core');

console.log('── ④ 朗读进阶 ──');
const se = read('QiReaderLite/Core/SpeechEnhanced.swift');
ok(/struct SpeechVoiceOption: Hashable, Identifiable/.test(se) && /enum SpeechEnhanced/.test(se), '音色选项 + 逻辑在 Core');
ok(/static func sorted\(_ voices: \[SpeechVoiceOption\]\) -> \[SpeechVoiceOption\]/.test(se) && /if a\.quality != b\.quality \{ return a\.quality > b\.quality \}/.test(se), 'sorted：中文优先 → 质量高优先');
ok(/static func summary\(voiceID: String\?, in voices: \[SpeechVoiceOption\]\) -> String/.test(se) && /系统默认/.test(se), 'summary：名字 · 语言 · 质量 / 系统默认');
ok(/static func clampRate\(_ r: Double\) -> Double/.test(se) && /static let defaultRate = 0\.5/.test(se), '语速夹 0.1…0.9，默认 0.5');
ok(/static let voiceKey = "speech\.voice"/.test(se) && /static let rateKey = "speech\.rate"/.test(se), '键跟阅读器一致：speech.voice / speech.rate');
const seu = read('QiReaderLite/Features/Settings/SpeechEnhanceSheet.swift');
ok(/struct SpeechEnhanceSheet: View/.test(seu) && /AVSpeechSynthesisVoice\.speechVoices\(\)/.test(seu), '音色表来自系统');
ok(/@AppStorage\("speech\.voice"\)/.test(seu) && /@AppStorage\("speech\.rate"\)/.test(seu), '读写同键（跟阅读器同步）');
ok(/SpeechEnhanced\.sorted\(voices\)/.test(seu) && /SpeechEnhanced\.summary\(voiceID: voiceID, in: voices\)/.test(seu), '排序 / 摘要都走 Core');
ok(/speaker\.speak\(u\)/.test(seu) && /u\.voice = AVSpeechSynthesisVoice\(identifier: v\.id\)/.test(seu), '点音色能试听（用这个音色）');
ok(/Slider\(value: \$rate, in: SpeechEnhanced\.minRate\.\.\.SpeechEnhanced\.maxRate/.test(seu), '语速滑块同范围');
const sp = read('QiReaderLite/Features/Settings/SpeechSettingsScreen.swift');
ok(/@State private var showEnhance = false/.test(sp) && /title: "朗读进阶"/.test(sp), '朗读设置页有「朗读进阶」入口');
ok(/\.sheet\(isPresented: \$showEnhance\) \{ SpeechEnhanceSheet\(\) \}/.test(sp), '点了能打开面板');

console.log('── ⑤ 设置页入口 + 门禁登记 ──');
const sv = read('QiReaderLite/Features/Settings/SettingsView.swift');
ok(/ThemeFontStoreScreen\(\)/.test(sv) && /pageZoomDestination\("set-store", in: zoomNS\)/.test(sv) && /pageZoomSource\("set-store", in: zoomNS\)/.test(sv), '设置页挂「主题字体商店」（set-store）');
ok(/DictionaryScreen\(\)/.test(sv) && /pageZoomDestination\("set-dict", in: zoomNS\)/.test(sv) && /pageZoomSource\("set-dict", in: zoomNS\)/.test(sv), '设置页挂「离线词典」（set-dict）');
ok(/rowLabel\("bag", "主题字体商店"/.test(sv) && /rowLabel\("character\.book\.closed", "离线词典"/.test(sv), '两个入口的名字在');
const pz = read('test/page-zoom-transitions.test.js');
ok(/set-store/.test(pz) && /set-dict/.test(pz) && /21 个子页/.test(pz), '页面转场门禁：21 个子页（+set-store / set-dict / set-whatsnew）');
const lcg = read('test/linux-compile-gate.sh');
const cores = ['SearchMerge', 'OfflineDict', 'ThemeFontStore', 'SpeechEnhanced'];
ok(cores.every((n) => new RegExp('QiReaderLite/Core/' + n + '\\.swift').test(lcg)), 'Linux 编译门禁清单含 4 个新 Core 文件');
const rst = read('test/run-swift-tests.sh');
ok(/test\/p1p2-rest-test\.swift/.test(rst) && cores.every((n) => rst.includes('Core/' + n + '.swift')), 'swift 原生层门禁注册 p1p2-rest-test + 4 个 Core');
const rag = read('test/run-all-gates.sh');
ok(/p1p2-rest:test\/p1p2-rest\.test\.js/.test(rag), '全量门禁 node 列表登记 p1p2-rest');
ok(/mutation-p1p2-rest\.sh/.test(rag), '全量门禁变异循环登记 mutation-p1p2-rest.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
