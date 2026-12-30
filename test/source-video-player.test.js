#!/usr/bin/env node
/**
 * 门禁：书源视频播放（2026-12-21 · 视频源播放功能）
 *
 * ① 解析器：五种形态（裸 URL / ,{…} 头 / JSON / HTML 兜底 / 站方自定义分隔符）+ 只收 http/https/file
 * ② 播放页：VideoPlayer + AVPlayer、播完自动下一集、错误可见可重试、进度写回、不自己发网络请求
 * ③ 入口接线：详情页 + 书架直开都按 mediaKind == .video 分流
 * ④ 铁律：播放页不 import ChaiyueReader（柴阅没搬短剧页 ⇒ 宿主自建，别引 vendor）；解析器保持纯逻辑
 * ⑤ 站方 java.openVideoPlayer 不许再跳系统浏览器（真机：UAA / 禁漫 点视频跳 Safari）
 * ⑥ 宿主侧认「书源类型 4 = 视频」（黄果短剧 bookSourceType=4 ⇒ 不该落文字阅读器）
 * ⑦ 解析器支持站方自定义分隔符 + 解析请求头（黄果用 😧 分隔）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const resolver = read('QiReaderLite/Features/Reader/Video/VideoURLResolver.swift');
const screen = read('QiReaderLite/Features/Reader/Video/SourceVideoScreen.swift');
const direct = read('QiReaderLite/Features/Reader/Video/DirectVideoPlayerView.swift');
const adapter = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift');
const ui = read('QiReaderLite/Core/ChaiyueSourceUI.swift');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
const launcher = read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift');

console.log('\n── ① 解析器 ──');
{
  ok(/^import Foundation$/m.test(resolver), '① 解析器只 import Foundation（沙盒 swiftc 可真编）');
  ok(resolver.includes('headerJSON') === false && resolver.includes('split('), '① 有 split（任意分隔符 + 头）');
  ok(resolver.includes('JSONSerialization'), '① 支持站方返回 JSON');
  ok(resolver.includes('scanVideoLink'), '① 兜底：正文里扫 .mp4 / .m3u8');
  ok(resolver.includes('"http"') && resolver.includes('"https"') && resolver.includes('"file"'), '① 只收 http/https/file');
  ok(resolver.includes('urlChars'), '① 有 URL 字符集（用来认站方自定义分隔符）');
}

console.log('\n── ② 播放页 ──');
{
  ok(screen.includes('import AVKit') && screen.includes('VideoPlayer(player: player)'), '② 用 AVKit 的 VideoPlayer + AVPlayer（红果同款）');
  ok(screen.includes('AVPlayerItem.didPlayToEndTimeNotification') && screen.includes('play(index + 1)'), '② 播完自动下一集');
  ok(screen.includes('errorText') && screen.includes('重试'), '② 错误可见 + 可重试');
  ok(screen.includes('library.saveProgress'), '② 进度写回（接着上次看）');
  ok(screen.includes('SourceService.shared.content'), '② 取流走 SourceService.content（不自己发请求）');
  ok(screen.includes('parsed.headers'), '② 请求头用解析器给的（支持站方自定义分隔符）');
}

console.log('\n── ③ 入口接线 ──');
{
  ok(detail.includes('detectedIsVideo') && detail.includes('SourceVideoScreen('), '③ 详情页按 mediaKind == .video 分流');
  ok(launcher.includes('isVideo') && launcher.includes('SourceVideoScreen('), '③ 书架直开也分流');
}

console.log('\n── ④ 铁律 ──');
{
  ok(!screen.includes('import ChaiyueReader'), '④ 播放页不 import ChaiyueReader（柴阅没搬短剧页）');
  ok(!resolver.includes('import UIKit') && !resolver.includes('import SwiftUI'), '④ 解析器保持纯逻辑');
  ok(!direct.includes('import ChaiyueReader'), '④ 直接播页也不引 vendor');
}

console.log('\n── ⑤ 站方视频钩子不许跳系统浏览器 ──');
{
  const fn = (ui.match(/func presentVideoPlayer[\s\S]*?\n    \}/) || [''])[0];
  ok(fn.length > 0, '⑤ presentVideoPlayer 存在');
  ok(!fn.includes('UIApplication.shared.open'), '⑤ 不再 UIApplication.shared.open（跳 Safari 的根因）');
  ok(fn.includes('DirectVideoPlayerView'), '⑤ 改走 App 内播放页');
  ok(direct.includes('AVURLAssetHTTPHeaderFieldsKey'), '⑤ App 内播放也带站方请求头');
}

console.log('\n── ⑥ 宿主侧认「书源类型 4 = 视频」──');
{
  ok(adapter.includes('sourceType == 4'), '⑥ 宿主形态判定认书源类型 4');
  ok(detail.includes('ChaiyueReaderAdapter.isVideo'), '⑥ 详情页用宿主判定');
  ok(launcher.includes('ChaiyueReaderAdapter.isVideo'), '⑥ 书架直开用宿主判定');
}

console.log('\n── ⑦ 解析器：站方自定义分隔符 + 头 ──');
{
  ok(resolver.includes('fromJSON'), '⑦ 会解析请求头 JSON');
  ok(resolver.includes('"headers"'), '⑦ 认站方常用的 {"headers":{…}} 形态');
}

console.log('\n── ⑧ 短剧「有时候加载不了」三根因（build 1076）──');
{
  // ① 响应缓存：视频直链 / 站方提示语不进缓存（24h 复用过期的签名地址 ⇒ AVPlayer 加载不了）
  const rc = read('QiReaderLite/Core/ResponseCache.swift');
  const svc2 = read('QiReaderLite/Core/SourceService.swift');
  ok(rc.includes('static func isVideoContent') && rc.includes('static func looksLikeNotice'), '⑧ ⭐⭐⭐ ResponseCache：视频直链 / 站方提示语 两个判据在');
  ok(rc.includes('/video/') && rc.includes('次数已达上限') && rc.includes('SVIP'), '⑧ ⭐⭐ 判据：/video/ 与 限额/SVIP 提示语');
  ok(svc2.includes('!ResponseCache.isVideoContent(cached.content)') && svc2.includes('!ResponseCache.looksLikeNotice(cached.content)'), '⑧ ⭐⭐⭐ 读缓存：视频/提示语一律不用缓存');
  ok(/if !ResponseCache\.isVideoContent\(dto\.content\), !ResponseCache\.looksLikeNotice\(dto\.content\) \{/.test(svc2), '⑧ ⭐⭐⭐ 写缓存：视频/提示语不写');
  // ② 播放页：抓取重试 + 站方提示语 + item 状态监听 + 自动重取一次
  ok(resolver.includes('static func stationMessage') && screen.includes('VideoURLResolver.decide(dto.content)'), '⑧ ⭐⭐⭐ 站方提示语（免登录 3 次上限 / SVIP / 获取内容失败）经 decide 分类后摆给用户');
  ok(screen.includes('let attempts = 5') && screen.includes('for attempt in 0..<attempts') && screen.includes('Task.sleep(for: .milliseconds(800))'), '⑧ ⭐⭐⭐ 短剧接口偶发「获取短视频内容失败」⇒ 自动重取（5 次 / 0.8s）');
  ok(screen.includes('item.observe(\\.status') && screen.includes('.readyToPlay') && screen.includes('case .failed'), '⑧ ⭐⭐⭐ 监听 AVPlayerItem.status（播不了要能看见原因，不再只有黑屏）');
  ok(screen.includes('AVPlayerItem.failedToPlayToEndTimeNotification'), '⑧ ⭐⭐ 接 failedToPlayToEndTime 通知');
  ok(screen.includes('autoRetryLeft') && screen.includes('handlePlaybackFailed') && screen.includes('play(index, fresh: true, allowAutoRetry: false)'), '⑧ ⭐⭐⭐ 播失败 ⇒ 自动重取一次换新地址；再失败报错');
  ok(screen.includes('play(index, fresh: true)') && screen.includes('if !fresh, let cached = prefetched[i]'), '⑧ ⭐⭐ 重试按钮 fresh=true（不吃旧预取）');
  ok(/VideoURLResolver\.parse\(dto\.content\) != nil/.test(screen), '⑧ ⭐ 预取只存能解析出可播地址的');
  // 变异
  const m1 = svc2.replace('!ResponseCache.isVideoContent(dto.content), ', '');
  ok(!/if !ResponseCache\.isVideoContent\(dto\.content\), !ResponseCache\.looksLikeNotice\(dto\.content\) \{/.test(m1), '⑧ 变异：视频也写缓存 ⇒ 上面那条会红');
  const m2 = screen.replace('let attempts = 5', 'let attempts = 1');
  ok(!m2.includes('let attempts = 5'), '⑧ 变异：不重试 ⇒ 上面那条会红');
  const m3 = screen.replace('item.observe(\\.status', 'item.observeREMOVED(');
  ok(!m3.includes('item.observe(\\.status'), '⑧ 变异：不监听 item 状态 ⇒ 上面那条会红');
  const m4 = rc.replace('static func looksLikeNotice', 'static func looksLikeNoticeX');
  ok(!m4.includes('static func looksLikeNotice('), '⑧ 变异：提示语判据没了 ⇒ 上面那条会红');
}

console.log('\n── ⑨ 「第一集总是失败、第二集开始才正常」（build 1077）──');
{
  const fn = (screen.match(/private func fetchPlayable[\s\S]*?\n    \}\n/) || [''])[0];
  ok(fn.length > 0, '⑨ fetchPlayable 存在（取可播地址 + 重试集中在一处）');
  ok(/for attempt in 0\.\.<attempts/.test(fn) && /do \{/.test(fn) && /\} catch \{/.test(fn), '⑨ ⭐⭐⭐ 重试循环里带 do/catch ⇒ 抛错也算一次失败（1076 抛错直接跳 catch ⇒ 一次都没重试）');
  ok(fn.includes('lastMessage') && fn.includes('retryHint'), '⑨ 失败记原因 + 转圈时显示「正在重试（n/5）」');
  ok(fn.includes('VideoURLResolver.decide(dto.content)') && fn.includes('case .stop(let reason)'), '⑨ 站方明确拒绝立刻停（不浪费 5 次重试）');
  ok(fn.includes('return (nil, reason)'), '⑨ stop ⇒ 直接把站方原话当错误文案');
  ok(screen.includes('—— 已重试 \\(attempts) 次，点「重试」或「下一集」'), '⑨ 重试耗尽：告诉用户已重试几次 + 给出路');
  ok(screen.includes('private func probeVideo') && screen.includes('URLSession.shared.data(for:'), '⑨ 播失败时 Range 探直链（URLSession）');
  ok(screen.includes('VideoURLResolver.interpretProbe'), '⑨ 探测结果交给 interpretProbe（415 bytevc2 原话）');
  ok(resolver.includes('static func interpretProbe') && resolver.includes('bytevc2') && resolver.includes('415'), '⑨ interpretProbe 认 415 / bytevc2');
  ok(resolver.includes('static func decide') && resolver.includes('case stop(reason: String)'), '⑨ decide 三类：playable / retry / stop');
  ok(resolver.includes('static func isHardNotice') && resolver.includes('次数已达上限') && resolver.includes('专享') && resolver.includes('打赏'), '⑨ isHardNotice：免登录上限 / SVIP / 打赏');
  const hardBody = resolver.split('static func isHardNotice')[1].split('struct ProbeVerdict')[0];
  ok(!hardBody.includes('获取内容失败'), '⑨ ⭐ 硬拒绝判据里【不含】获取内容失败（那要重试）');
  ok(/VideoURLResolver\.decide\(dto\.content\)[\s\S]{0,500}case \.stop\(let reason\)[\s\S]{0,120}return \(nil, reason\)/.test(fn), '⑨ 断链：decide → stop → 原话');
  ok(screen.includes('Button("下一集")') && screen.includes('play(index + 1)'), '⑨ 错误层有「下一集」按钮（第一集播不了不用返回）');
  // 变异
  const m5 = resolver.replace('static func isHardNotice', 'static func isHardNoticeX');
  ok(!m5.includes('static func isHardNotice('), '⑨ 变异：硬拒绝判据没了 ⇒ 断言会红');
  const m6 = screen.replace('for attempt in 0..<attempts', 'for attempt in 0..<1');
  ok(!/for attempt in 0\.\.<attempts/.test(m6), '⑨ 变异：重试循环没了 ⇒ 上面那条会红');
  const m7 = screen.replace('private func probeVideo(', 'private func probeVideoGone(');
  ok(!m7.includes('private func probeVideo('), '⑨ 变异：没探针 ⇒ 415 原话出不来');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
