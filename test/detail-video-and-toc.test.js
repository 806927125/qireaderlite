#!/usr/bin/env node
/**
 * 门禁：build 1080 详情页三处（2026-12-31 用户）
 *   ① 类型选择加第四档「视频」：选它 ⇒ 进短剧影视播放页
 *   ② 目录卡片搬到详情页（简介下面）：共 N 章 / 首章 / 最新 / 更新于 + 点开完整目录
 *   ③ 元数据补全改走百度百科（候选来源 + 面板文案）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
const mode = read('QiReaderLite/Core/ReadModeChoice.swift');
const meta = read('QiReaderLite/Core/MetadataEnrich.swift');
const sheet = read('QiReaderLite/Features/BookDetail/MetadataSheet.swift');

console.log('\n── ① 详情页「类型」加「视频」选项 ──');
{
  ok(/case auto, text, comic, video/.test(mode), '① ReadModeChoice 四档（auto / text / comic / video）');
  ok(/case \.video: return "视频"/.test(mode), '① 第四档文案 = 视频');
  ok(/case auto, text, comic, video, audio/.test(mode), '① build 1089 加了第五档 audio（听书）');
  ok(/func effective\(detectedVideo: Bool, detectedComic: Bool, detectedAudio: Bool = false\) -> ReadForm/.test(mode), '① effective 收 视频/漫画/音频 站方判定，返回 ReadForm');
  ok(detail.includes('readMode.effective(detectedVideo: detectedIsVideo, detectedComic: detectedIsComic,\n                           detectedAudio: detectedIsAudio)'), '① 详情页按新 API 求生效形态（含 detectedIsAudio）');
  ok(/if isVideoBook \{[\s\S]{0,160}SourceVideoScreen\(/.test(detail), '① 选「视频」⇒ 进短剧播放页');
  ok(/开始观看/.test(detail), '① 视频书按钮文案「开始观看」');
  // 变异
  const m1 = mode.replace('case auto, text, comic, video, audio', 'case auto, text, comic, audio');
  ok(!/case auto, text, comic, video/.test(m1), '① 变异：没视频档 ⇒ 上面会红');
  const m2 = detail.split('if isVideoBook {').join('if false {');
  ok(!/if isVideoBook \{[\s\S]{0,160}SourceVideoScreen\(/.test(m2), '① 变异：视频分流没了 ⇒ 上面会红');
}

console.log('\n── ② 目录卡片移到详情页（简介下面）──');
{
  ok(detail.includes('private var tocCard: some View'), '② tocCard 存在');
  const introAt = detail.indexOf('                intro\n');
  const tocAt = detail.indexOf('if !chapters.isEmpty { tocCard }');
  ok(introAt >= 0 && tocAt > introAt && tocAt - introAt < 200, '② 目录卡片紧跟在简介后面（用户：「目录能不能移到详情页下面」）');
  ok(/Text\("共 \\\(plain\.count\) 章"\)/.test(detail), '② 卡片头显示「共 N 章」');
  ok(detail.includes('tocRow("首章"') && detail.includes('tocRow("最新"'), '② 首章 / 最新 两行');
  const cardStart = detail.indexOf('private var tocCard');
  const cardEnd = detail.indexOf('private func tocRow');
  ok(cardStart > 0 && cardEnd > cardStart && /showCatalog = true/.test(detail.slice(cardStart, cardEnd)), '② 点卡片打开完整目录（showCatalog）');
  ok(detail.includes('更新于 " + updated'), '② 「更新于 …」');
  ok(/\bupdated != latest\b/.test(detail), '② 去重：lastChapter 与最新章同名时不重复显示');
  // 变异
  const m3 = detail.replace('if !chapters.isEmpty { tocCard }', '');
  ok(!m3.includes('if !chapters.isEmpty { tocCard }'), '② 变异：卡片没了 ⇒ 上面会红');
}

console.log('\n── ③ 元数据补全走百度百科 ──');
{
  ok(meta.includes('baike.baidu.com/search/none?word='), '③ 百度百科搜索页作候选源');
  ok(!meta.includes('googleapis') && !meta.includes('openlibrary'), '③ 不再用 Google Books / Open Library');
  ok(/static func parseSearchPage/.test(meta), '③ 搜索页解析是纯函数（沙盒可测）');
  ok(sheet.includes('百度百科'), '③ 面板文案写明百度百科');
  ok(!sheet.includes('Google Books') && !sheet.includes('Open Library'), '③ 面板不再提 Google Books / Open Library');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
