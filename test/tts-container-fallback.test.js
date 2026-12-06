#!/usr/bin/env node
/**
 * ⭐⭐⭐⭐⭐ **门禁：朗读不许「连试都不试」就判死刑** ⭐⭐⭐⭐⭐
 *
 * 跑法：node test/tts-container-fallback.test.js
 *
 * 2026-12-06 用户：「朗读 ogg / webm 不支持」
 *
 * ⚠️ 原来：SpeechController.play 用 isNativelyPlayable 硬拦 ogg / webm
 *   ⇒ 系统**连试都不试**就抛 .unsupported
 * ⚠️ 现在：先让 AVFoundation 自己嗅（这两个的 fileTypeHint 本来就是 nil）
 *   · 系统认的容器（Ogg-Opus）⇒ 能播
 *   · 系统真解不了的（Ogg-Vorbis / WebM）⇒ 初始化抛错 ⇒ 落到 fallBack 改用系统语音
 *   ⇒ 无论哪种都不会卡住
 *
 * ⚠️ iOS 原生（AVFoundation + WebKit AudioContext）**都不支持 Ogg Vorbis**
 *   ⇒ 真要播得自带解码器或服务端转码，不在这里赌 ⭐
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
const strip = (t) => t.replace(/\/\*[\s\S]*?\*\//g, ' ').replace(/\/\/[^\n]*/g, ' ');

const speech = strip(read('LegadoEngine/Sources/ChaiyueReader/SpeechController.swift'));
const engine = strip(read('LegadoEngine/Sources/ChaiyueEngine/Engine/HttpTTSEngine.swift'));

console.log('\n── ① 不许再用 isNativelyPlayable 硬拦 ──');
{
  ok(!/guard audio\.format\.isNativelyPlayable/.test(speech),
     '① ⭐⭐⭐ play 里不许再有 isNativelyPlayable 硬拦（系统连试都不试）');
  ok(/try AVAudioPlayer\(data: audio\.data, fileTypeHint: Self\.fileTypeHint\(audio\.format\)\)/.test(speech),
     '① ⭐⭐⭐ 仍然用 fileTypeHint 建播放器（只是不再提前判死刑）');
  ok(/catch \{\s*\n\s*throw SpeechPlaybackError\.unsupportedContainer\(audio\.format\.rawValue\)/.test(speech),
     '① ⭐⭐⭐ 初始化失败 ⇒ 抛 unsupportedContainer（说清是「系统解码不了这个容器」）');
  ok(/case \.ogg, \.webm, \.unknown: nil/.test(speech),
     '① ⭐⭐ ogg / webm / unknown 的 fileTypeHint 是 nil ⇒ 交给系统自己嗅');
  const m1 = speech.replace('case .ogg, .webm, .unknown: nil', 'case .ogg, .webm, .unknown: "public.aac-audio"');
  ok(!/case \.ogg, \.webm, \.unknown: nil/.test(m1),
     '① 变异：给 ogg 硬指一个格式 ⇒ 会被上面那条抓住');
}

console.log('\n── ② 错误文案要说清「为什么 + 怎么办」──');
{
  ok(/case unsupportedContainer\(String\)/.test(speech),
     '② ⭐⭐⭐ 有 unsupportedContainer 错误类型');
  ok(/iOS 系统解码不了/.test(speech) && /已改用系统语音/.test(speech) && /建议换一个返回 mp3 \/ m4a 的朗读源/.test(speech),
     '② ⭐⭐⭐ 文案包含：系统解码不了 + 已改用系统语音 + 建议换朗读源');
  ok(/onOnlineFailure\?\(\(error as\? LocalizedError\)\?\.errorDescription/.test(speech),
     '② ⭐⭐ 错误会通过 onOnlineFailure 抛给宿主（不是静默）');
}

console.log('\n── ③ isNativelyPlayable 降级成「提示」，不是门禁 ──');
{
  // ⚠️ 这条查的是**注释**（剥注释后的 engine 里没有）⇒ 用原文
  const engineRaw = read('LegadoEngine/Sources/ChaiyueEngine/Engine/HttpTTSEngine.swift');
  ok(/只是「已知能播」的提示，不是门禁/.test(engineRaw),
     '③ ⭐⭐ HttpTTSEngine 里注明它只是提示（免得以后又被拿来硬拦）');
  ok(/public var isNativelyPlayable: Bool/.test(engine),
     '③ ⭐ 本身保留（别处可能还要用）');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
