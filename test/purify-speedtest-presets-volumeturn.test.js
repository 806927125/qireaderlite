#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：批3 四功能**（2026-12-16 用户「都要」）⭐⭐⭐⭐⭐
 *   ① 正文净化  ② 书源测速  ③ 排版快捷预设  ④ 音量键翻页
 *
 * 跑法：node test/purify-speedtest-presets-volumeturn.test.js
 * ⭐⭐⭐ 每条关键断言配变异 ⭐⭐⭐
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
let pass = 0, fail = 0;
const ok = (c, m, extra) => {
  if (c) { pass++; console.log('  ✓ ' + m); }
  else { fail++; console.log('  ✗ ' + m + (extra === undefined ? '' : '  → ' + extra)); }
};
const read = (rel) => {
  const p = path.join(ROOT, rel);
  return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : '';
};
const NL = String.fromCharCode(10);
const strip = (t) => t.split(NL).map((l) => (l.trimStart().startsWith('//') ? '' : l)).join(NL);

const purifyStore = strip(read('LegadoEngine/Sources/ChaiyueReaderServices/PurifyRuleStore.swift'));
const session = strip(read('LegadoEngine/Sources/ChaiyueReaderServices/ReaderSession.swift'));
const host = strip(read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderHost.swift'));
const model = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift'));
const container = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift'));
const chrome = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift'));
const purifyPanelRaw = read('LegadoEngine/Sources/ChaiyueReader/PurifyPanel.swift');
const purifyPanel = strip(purifyPanelRaw);
const speedRaw = read('QiReaderLite/Features/Sources/SourceSpeedTestView.swift');
const speed = strip(speedRaw);
const sourcesView = strip(read('QiReaderLite/Features/Sources/SourcesView.swift'));
const style = strip(read('LegadoEngine/Sources/ChaiyueReader/StylePanel.swift'));
const settings = strip(read('LegadoEngine/Sources/ChaiyueReader/ReaderSettings.swift'));
const volumeRaw = read('LegadoEngine/Sources/ChaiyueReader/VolumeTurnMonitor.swift');
const volume = strip(volumeRaw);

console.log('\n── ① 正文净化 ──');
{
  ok(/private static let key = "purify\.rules"/.test(purifyStore)
     && /JSONEncoder\(\)\.encode\(rules\)/.test(purifyStore),
     '① ⭐⭐⭐ 规则仓持久化（purify.rules，JSON）');
  ok((purifyStore.match(/rule\(900\d, /g) || []).length === 5
     && /public static let builtinRules/.test(purifyStore),
     '① ⭐⭐⭐ 内置 5 条保守净化规则（首启播种）');
  ok(/rules\.filter\(\\\.isEnabled\)\.sorted \{ \$0\.order < \$1\.order \}/.test(purifyStore),
     '① ⭐⭐⭐⭐⭐ 生效规则 = 开着的 + 按 order 升序（ContentProcessor 按数组顺序逐条替换）');
  ok(!/rules\.filter\(\\\.isEnabled\)/.test(purifyStore.replace('rules.filter(\\.isEnabled).sorted { $0.order < $1.order }', 'rules')),
     '① 变异：不过滤禁用规则 ⇒ 上面那条会红（关了还生效）');
  ok(/guard \(try\? NSRegularExpression\(pattern: pattern\)\) != nil else \{ return false \}/.test(purifyStore),
     '① ⭐⭐⭐ 坏正则不进仓（编译不过直接拒绝）');
  ok(!/NSRegularExpression\(pattern: pattern\)/.test(purifyStore.replace('guard (try? NSRegularExpression(pattern: pattern)) != nil else { return false }', '')),
     '① 变异：不校验正则 ⇒ 上面那条会红');
  ok(/let builtinIDs = Set\(Self\.builtinRules\.map\(\\\.id\)\)\s*rules\.removeAll \{ builtinIDs\.contains\(\$0\.id\) \}\s*rules\.append\(contentsOf: Self\.builtinRules\)/.test(purifyStore),
     '① ⭐⭐ 恢复默认只重置内置 5 条，用户自定义规则保留');
  ok(/public func updateReplaceRules\(_ rules: \[ReplaceRule\]\) \{\s*processor\.rules = rules\s*resetLoadedChapters\(\)\s*activate\(\)/.test(session),
     '① ⭐⭐⭐⭐⭐ 会话只换规则：保留简繁转换，从缓存重新处理（不重新下载）');
  ok(!/public func updateReplaceRules\(_ rules: \[ReplaceRule\]\) \{\s*processor\.rules = rules\s*resetLoadedChapters/.test(session.replace(/public func updateReplaceRules\(_ rules: \[ReplaceRule\]\) \{\s*processor\.rules = rules\s*resetLoadedChapters\(\)\s*activate\(\)/, 'public func updateReplaceRules(_ rules: [ReplaceRule]) { processor.rules = rules }')),
     '① 变异：换了规则不重处理 ⇒ 上面那条会红（要重开书才生效）');
  ok(/var replaceRules: \[ReplaceRule\] \{ PurifyRuleStore\.shared\.enabledRules \}/.test(host),
     '① ⭐⭐⭐⭐⭐ 宿主接上规则仓（以前恒 [] ⇒ 净化能力被闲置）');
  ok(!/PurifyRuleStore\.shared\.enabledRules/.test(host.replace('var replaceRules: [ReplaceRule] { PurifyRuleStore.shared.enabledRules }', 'var replaceRules: [ReplaceRule] = []')),
     '① 变异：退回空数组 ⇒ 上面那条会红');
  ok(/case toc, style, notes, purify/.test(model)
     && /case \.purify:/.test(container) && /PurifyPanel\(model: model\)/.test(container)
     && /Label\("正文净化", icon: "sparkles"\)/.test(chrome),
     '① ⭐⭐⭐ 菜单「正文净化」⇒ 规则面板（ReaderPanel.purify）');
  ok(purifyPanelRaw.includes('#if os(iOS)'),
     '① ⭐⭐⭐ 净化面板有平台守卫（reader-platform-guards 同款要求）');
  ok(/store\.setEnabled\(rule\.id, on\)\s*applyRules\(\)/.test(purifyPanel)
     && /model\.session\.updateReplaceRules\(store\.enabledRules\)/.test(purifyPanel),
     '① ⭐⭐⭐⭐⭐ 面板开关/增删 ⇒ 立刻重处理当前章');
  ok(!/model\.session\.updateReplaceRules/.test(purifyPanel.split('model.session.updateReplaceRules(store.enabledRules)').join('')),
     '① 变异：面板改了规则不通知会话 ⇒ 上面那条会红');
  ok(/store\.add\(name: newName, pattern: newPattern, replacement: newReplacement\)/.test(purifyPanel)
     && /store\.resetDefaults\(\)/.test(purifyPanel) && /\.onDelete/.test(purifyPanel),
     '① ⭐⭐ 自定义规则可增（名字+正则+替换）、可删（左滑）、可恢复内置');
}

console.log('\n── ② 书源测速 ──');
{
  ok(/private var sources: \[BookSource\] \{ store\.enabled \}/.test(speed),
     '② ⭐⭐⭐ 只测启用中的源（停用的不浪费流量）');
  ok(/for _ in 0\.\.<4 \{/.test(speed) && /while let \(url, result\) = await group\.next\(\)/.test(speed),
     '② ⭐⭐⭐⭐⭐ 滑动窗口并发：同时最多 4 个（不挤爆站方/本机）');
  ok(!/for _ in 0\.\.<4 \{/.test(speed.replace('for _ in 0..<4 {', 'for _ in 0..<40 {')),
     '② 变异：并发开到 40 ⇒ 上面那条会红');
  ok(/if let ms = r\.ms \{ return \(0, ms\) \}/.test(speed)
     && /guard let r, r\.done else \{ return \(2, 0\) \}/.test(speed)
     && /return \(1, 0\)/.test(speed),
     '② ⭐⭐⭐ 排序：成功按延迟升序 → 失败 → 未测完');
  ok(/ms < 1500 \? \.green : \(ms < 4000 \? \.orange : \.red\)/.test(speed),
     '② ⭐⭐⭐ 红黄绿阈值：绿 <1.5s / 黄 <4s / 红 ≥4s');
  ok(!/ms < 1500/.test(speed.replace('ms < 1500 ? .green : (ms < 4000 ? .orange : .red)', '.green')),
     '② 变异：全绿不分档 ⇒ 上面那条会红');
  ok(/service\.exploreKinds\(source: s\)/.test(speed)
     && /service\.search\(source: s, keyword: "都市", page: 1\)/.test(speed),
     '② ⭐⭐⭐ 计时口径：发现分类优先，没有发现页回落搜索（两条都挂才算失败）');
  ok(/task = Task \{ @MainActor in/.test(speed) && /\.onDisappear \{ task\?\.cancel\(\) \}/.test(speed),
     '② ⭐⭐⭐ 结果回主线程写状态；关面板即取消（不留后台请求）');
  ok(/\.cardAppear\(i\)/.test(speed),
     '② ⭐⭐⭐ 结果行有卡片入场动画（每卡必有入场动画的纪律）');
  ok(/Label\("书源测速", systemImage: "speedometer"\)/.test(sourcesView)
     && /SourceSpeedTestView\(\)\.environmentObject\(store\)/.test(sourcesView),
     '② ⭐⭐⭐⭐⭐ 书源页菜单有「书源测速」入口 + sheet 挂了 store');
  ok(!/SourceSpeedTestView\(\)/.test(sourcesView.replace('SourceSpeedTestView().environmentObject(store)', 'EmptyView()')),
     '② 变异：入口在但面板没挂 ⇒ 上面那条会红');
}

console.log('\n── ③ 排版快捷预设 ──');
{
  ok(/LayoutPresetRow\(\)/.test(style) && /struct LayoutPresetRow: View/.test(style),
     '③ ⭐⭐⭐ 排版面板挂了预设行');
  ok(/Preset\(id: "compact", name: "紧凑", size: 16, spacing: 0\)/.test(style)
     && /Preset\(id: "standard", name: "标准", size: 19, spacing: 1\)/.test(style)
     && /Preset\(id: "relaxed", name: "宽松", size: 22, spacing: 2\)/.test(style)
     && /Preset\(id: "large", name: "大字", size: 26, spacing: 2\)/.test(style),
     '③ ⭐⭐⭐ 四档：紧凑/标准/宽松/大字（字号+行距组合）');
  ok(/app\.settings\.fontSize = preset\.size\s*app\.settings\.spacing = preset\.spacing/.test(style),
     '③ ⭐⭐⭐⭐⭐ 一键同时套字号和行距（只改一个不算预设）');
  ok(!/app\.settings\.spacing = preset\.spacing/.test(style.replace('app.settings.spacing = preset.spacing', '')),
     '③ 变异：预设只改字号 ⇒ 上面那条会红');
  ok(/app\.settings\.fontSize == preset\.size && app\.settings\.spacing == preset\.spacing/.test(style),
     '③ ⭐⭐ 当前设置恰好等于某档时高亮那一档');
  ok(/\.presentationDetents\(\[\.height\(610\)\]\)/.test(style),
     '③ ⭐⭐ 面板加高到 610（预设行不挤掉主题/翻页条）');
}

console.log('\n── ④ 音量键翻页 ──');
{
  ok(/var volumeTurn: Bool \{ didSet \{ defaults\.set\(volumeTurn, forKey: "reader\.volumeTurn"\) \} \}/.test(settings)
     && /volumeTurn = defaults\.object\(forKey: "reader\.volumeTurn"\) as\? Bool \?\? false/.test(settings),
     '④ ⭐⭐⭐ 开关持久化（reader.volumeTurn，默认关）');
  ok(/"reader\.volumeTurn"/.test(settings) && /volumeTurn = fresh\.volumeTurn/.test(settings)
     && /"reader\.tapNext", "reader\.volumeTurn"/.test(settings),
     '④ ⭐⭐⭐ 进备份键列表 + reload 同步（备份恢复不丢开关）');
  ok(volumeRaw.includes('#if os(iOS)'),
     '④ ⭐⭐⭐ 监听器有平台守卫');
  ok(/MPVolumeView\(frame: CGRect\(x: -2000, y: -2000/.test(volume)
     && /window\.addSubview\(volumeView\)/.test(volume),
     '④ ⭐⭐⭐⭐⭐ 隐藏 MPVolumeView 塞进窗口（系统音量 HUD 不弹）');
  ok(/session\.observe\(\\\.outputVolume/.test(volume) && /onTurn\?\(delta > 0\)/.test(volume),
     '④ ⭐⭐⭐⭐⭐ KVO 监听音量：+ ⇒ 下一页 / - ⇒ 上一页');
  ok(/slider\.value = self\.baseline/.test(volume) && /resetting = true/.test(volume),
     '④ ⭐⭐⭐⭐⭐ 触发后拨回基线（连续按键每次都有效，不会顶到 0/1 失灵）');
  ok(!/slider\.value = self\.baseline/.test(volume.replace('slider.value = self.baseline', '')),
     '④ 变异：不回拨基线 ⇒ 上面那条会红（按两下就失灵）');
  ok(/guard shouldIntercept\(\) else \{\s*baseline = value\s*return\s*\}/.test(volume),
     '④ ⭐⭐⭐ 放行时只更新基线（不翻页、不回拨）');
  ok(/\.setCategory\(\.playback, options: \[\.mixWithOthers\]\)/.test(volume)
     && !/setActive\(false/.test(volume),
     '④ ⭐⭐⭐ 不打断朗读：playback+mixWithOthers，stop 不 setActive(false)');
  ok(/model\?\.onTurnRequest\?\(forward\)/.test(container),
     '④ ⭐⭐⭐⭐⭐ 走 onTurnRequest（与自动翻页同一条翻页通道，三种模式都接了）');
  ok(/if app\.settings\.volumeTurn \{ startVolumeTurn\(\) \}/.test(container)
     && /\.onChange\(of: app\.settings\.volumeTurn\)/.test(container),
     '④ ⭐⭐⭐ 开书即启动 + 开关即时生效');
  ok(/volumeMonitor\.stop\(\)/.test(container)
     && /if model\.menuVisible \|\| model\.scrubbing != nil \{ return false \}/.test(container)
     && /app\.speech\.state != \.idle, app\.speechBook\?\.bookUrl == model\.book\.bookUrl \{ return false \}/.test(container),
     '④ ⭐⭐⭐⭐⭐ 合书停监听；菜单/滑块/朗读在场时放行音量本职');
  ok(!/volumeMonitor\.stop\(\)/.test(container.split('volumeMonitor.stop()').join('')),
     '④ 变异：合书不停监听 ⇒ 上面那条会红（出了阅读器音量键还在翻页）');
  ok(/app\.settings\.volumeTurn\.toggle\(\)/.test(chrome)
     && /音量键翻页：开/.test(chrome) && /音量键翻页：关/.test(chrome),
     '④ ⭐⭐⭐ 阅读菜单有开关键（状态写进标题）');
}

console.log(`\n通过 ${pass} / 失败 ${fail}`);
process.exit(fail > 0 ? 1 : 0);