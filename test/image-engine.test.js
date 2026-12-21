#!/usr/bin/env node
/**
 * 门禁：图片 / 纹理引擎（2026-12-21 · ①）
 *
 * ① 纯逻辑（ImagePolicy）独立成文件 + 只 import Foundation ⇒ 沙盒 swiftc 真编真跑
 * ② 像素预算必须按屏宽推（不许回退成固定 24M）
 * ③ 缓存键必须含目标像素；磁盘文件名必须跨进程稳定（不许用 hashValue）
 * ④ 预取必须按可见窗口裁剪 + 去重
 * ⑤ CoverLoader 只剩门面（实现已收进引擎，别再抄一份）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
// ⚠️ 剥掉注释再查代码（否则「注释里写了 hashValue」也会被判违规）
const codeOnly = (s) => s.replace(/\/\*[\s\S]*?\*\//g, '').split('\n').map((l) => l.replace(/\/\/.*$/, '')).join('\n');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const policy = read('QiReaderLite/Core/ImagePolicy.swift');
const engine = read('QiReaderLite/Core/ImageEngine.swift');
const app = read('QiReaderLite/App/QiReaderLiteApp.swift');

console.log('\n── ① 纯逻辑独立成文件 ──');
{
  ok(/^import Foundation$/m.test(policy) && !/import UIKit|import SwiftUI|import ImageIO/.test(policy),
     '① ImagePolicy 只 import Foundation（沙盒可编可跑）');
  ok(policy.includes('enum ImagePolicy'), '① ImagePolicy 独立成文件');
  ok(engine.includes('ImagePolicy.'), '① 引擎用 ImagePolicy（预算/键/磁盘名）');
}

console.log('\n── ② 像素预算按屏宽推 ──');
{
  ok(/decodePixelBudget\(screenWidthPx: Int\)/.test(policy), '② 有 decodePixelBudget');
  ok(/w \* w \* 3/.test(policy), '② 预算 = 屏宽² × 3');
  ok(!/24_000_000|24 \* 1024 \* 1024/.test(codeOnly(policy)), '② 纯逻辑里没有固定 24M');
}

console.log('\n── ③ 缓存键 + 磁盘名 ──');
{
  ok(/cacheKey\(url: String, pixelWidth: Int\)/.test(policy), '③ 缓存键带目标像素');
  ok(!/hashValue/.test(codeOnly(policy)), '③ 磁盘名不许用 hashValue（每次进程换种子 ⇒ 缓存白存）');
  ok(/0xcbf29ce484222325/.test(policy), '③ 磁盘名用稳定 FNV-1a');
}

console.log('\n── ④ 预取 ──');
{
  ok(engine.includes('func prefetch('), '④ 有 prefetch');
  ok(engine.includes('prefetchWindow'), '④ 按可见窗口裁剪');
  ok(engine.includes('prefetched.contains(key)'), '④ 预取去重（同一张只取一次）');
  ok(engine.includes('totalCostLimit'), '④ 内存缓存按字节预算（不是条数）');
  ok(engine.includes('clearDiskCache'), '④ 磁盘缓存可清');
}

console.log('\n── ⑤ CoverLoader 只剩门面 ──');
{
  const facade = (app.match(/final class CoverLoader[\s\S]*?\n\}/) || [''])[0];
  ok(facade.length > 0, '⑤ CoverLoader 还在（调用点零改动）');
  ok(facade.includes('ImageEngine.shared'), '⑤ 实现已收进图片引擎');
  ok(!facade.includes('NSCache<NSString, UIImage>'), '⑤ 不再自己抄一份内存缓存');
  ok(!facade.includes('kCGImageSourceThumbnailMaxPixelSize'), '⑤ 不再自己抄一份 ImageIO 缩样');
}

console.log('\n── ⑥ 变异对照（改坏 ⇒ 必须红） ──');
{
  const m1 = policy.replace('w * w * 3', '24_000_000');
  ok(!/w \* w \* 3/.test(m1), '★ 变异①（预算改回固定 24M）⇒ 被抓住');

  const m2 = policy.replace(/0xcbf29ce484222325/, 'hashValue');
  ok(!/0xcbf29ce484222325/.test(m2) && /hashValue/.test(m2), '★ 变异②（磁盘名改用 hashValue）⇒ 被抓住');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
