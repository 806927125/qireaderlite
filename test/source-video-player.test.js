#!/usr/bin/env node
/**
 * 门禁：书源视频播放（2026-12-21 · 视频源播放功能）
 *
 * ① 解析器四种形态（裸 URL / ,{…} 后缀 / JSON / HTML 兜底）+ 只收 http/https/file
 * ② 播放页：VideoPlayer + AVPlayer、播完自动下一集、错误可见可重试、进度写回、不自己发网络请求
 * ③ 入口接线：详情页 + 书架直开都按 mediaKind == .video 分流
 * ④ 铁律：播放页不 import ChaiyueReader（柴阅没搬短剧页 ⇒ 宿主自建，别引 vendor）；解析器保持纯逻辑
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const resolver = read('QiReaderLite/Features/Reader/Video/VideoURLResolver.swift');
const screen = read('QiReaderLite/Features/Reader/Video/SourceVideoScreen.swift');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
const launcher = read('QiReaderLite/Features/Bookshelf/ShelfReaderLauncher.swift');

console.log('\n── ① 解析器 ──');
{
  ok(/^import Foundation$/m.test(resolver), '① 解析器只 import Foundation（沙盒 swiftc 可真编）');
  ok(resolver.includes('headerJSON') && resolver.includes('firstIndex(of: ",")'), '① 拆 Legado 的 ,{…} 请求头后缀');
  ok(resolver.includes('JSONSerialization'), '① 支持站方返回 JSON');
  ok(resolver.includes('scanVideoLink'), '① 兜底：正文里扫 .mp4 / .m3u8');
  ok(resolver.includes('"http"') && resolver.includes('"https"') && resolver.includes('"file"'), '① 只收 http/https/file');
}

console.log('\n── ② 播放页 ──');
{
  ok(screen.includes('import AVKit') && screen.includes('VideoPlayer(player: player)'), '② 用 AVKit 的 VideoPlayer + AVPlayer（红果同款）');
  ok(screen.includes('AVPlayerItem.didPlayToEndTimeNotification') && screen.includes('play(index + 1)'), '② 播完自动下一集');
  ok(screen.includes('errorText') && screen.includes('重试'), '② 错误可见 + 可重试');
  ok(screen.includes('library.saveProgress'), '② 进度写回（接着上次看）');
  ok(screen.includes('SourceService.shared.content'), '② 取流走 SourceService.content（不自己发请求）');
  ok(screen.includes('AVURLAssetHTTPHeaderFieldsKey'), '② 站方请求头带进 AVURLAsset');
}

console.log('\n── ③ 入口接线 ──');
{
  ok(detail.includes('detectedIsVideo') && detail.includes('SourceVideoScreen('), '③ 详情页按 mediaKind == .video 分流');
  ok(launcher.includes('isVideo') && launcher.includes('SourceVideoScreen('), '③ 书架直开也分流');
  ok(detail.includes('== .video') && launcher.includes('== .video'), '③ 判定用柴阅那一份真相（Book.mediaKind）');
}

console.log('\n── ④ 铁律 ──');
{
  ok(!screen.includes('import ChaiyueReader'), '④ 播放页不 import ChaiyueReader（柴阅没搬短剧页）');
  ok(!resolver.includes('import UIKit') && !resolver.includes('import SwiftUI'), '④ 解析器保持纯逻辑');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
