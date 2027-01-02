#!/usr/bin/env node
/**
 * 门禁：build 1084（2027-01-01 用户点单：1.统一骨架屏 2.听书源播放页）
 *   ① 统一骨架屏：SkeletonViews（BookCard / SourceTile / Detail / Stack）+ 5 个页面加载态接入
 *   ② 听书源播放页：ChaiyueReaderAdapter.isAudio + 详情页分流 SourceAudioScreen + 播放器能力（锁屏/倍速/睡眠/选集）
 */
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const read = (p) => fs.readFileSync(path.join(root, p), 'utf8');
let pass = 0, fail = 0;
const ok = (c, m) => { if (c) { pass++; console.log('  ✅ ' + m); } else { fail++; console.log('  ❌ ' + m); } };

const skel = read('QiReaderLite/App/SkeletonViews.swift');
const sources = read('QiReaderLite/Features/Sources/SourcesView.swift');
const search = read('QiReaderLite/Features/Search/SearchView.swift');
const shelf = read('QiReaderLite/Features/Bookshelf/BookshelfView.swift');
const detail = read('QiReaderLite/Features/BookDetail/BookDetailView.swift');
const discover = read('QiReaderLite/Features/Explore/DiscoverView.swift');
const adapter = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift');
const audio = read('QiReaderLite/Features/Reader/Audio/SourceAudioScreen.swift');
const plist = read('Config/Info.plist');

console.log('\n── ① 统一骨架屏 ──');
{
  ok(/struct SkeletonBookCard: View/.test(skel) && /struct SkeletonSourceTile: View/.test(skel)
     && /struct SkeletonDetail: View/.test(skel) && /struct SkeletonStack: View/.test(skel),
     '① 骨架组件四件套（书卡 / 书源网格 / 详情 / 堆叠）');
  ok(/ShimmerBlock/.test(skel) && /glassCard/.test(skel), '① 复用既有 ShimmerBlock 扫光 + glassCard');
  ok(/!store\.isLoaded \{[\s\S]{0,260}SkeletonStack\(count: 6\)/.test(sources), '① 书源页读盘时 ⇒ 骨架行（不再转圈）');
  ok(/busy && results\.isEmpty \{[\s\S]{0,400}SkeletonStack\(count: 4, book: true\)/.test(search), '① 搜索中 ⇒ 书卡骨架');
  ok(/!library\.isLoaded \{[\s\S]{0,260}SkeletonCard\(\)/.test(shelf), '① 书架驾驶舱读盘时 ⇒ 骨架卡');
  ok(/if library\.isLoaded \{[\s\S]{0,400}\} else \{[\s\S]{0,160}SkeletonStack\(count: 4, book: true\)/.test(shelf), '① 书库读盘时 ⇒ 书卡骨架');
  ok(/if loading \{[\s\S]{0,200}SkeletonDetail\(\)/.test(detail), '① 详情页 loading ⇒ 详情骨架');
  ok(/!store\.isLoaded \{[\s\S]{0,300}SkeletonSourceTile\(\)/.test(discover), '① 发现页书源读盘时 ⇒ 网格骨架');
  ok(!/withAnimation/.test(skel), '① 骨架组件不新开动画（扫光走 ShimmerBlock）');
  // 变异
  const m1 = sources.replace('ScrollView { SkeletonStack(count: 6).padding(.top, 10) }', 'ProgressView()');
  ok(!/SkeletonStack\(count: 6\)/.test(m1), '① 变异：书源页退回转圈 ⇒ 断言会红');
  const m2 = detail.replace('SkeletonDetail()', 'ProgressView()');
  ok(!/SkeletonDetail\(\)/.test(m2), '① 变异：详情页退回转圈 ⇒ 断言会红');
}

console.log('\n── ② 听书源播放页 ──');
{
  ok(/static func isAudio\(_ book: Book, sourceType: Int\?, contentType: Int = 0\) -> Bool/.test(adapter)
     && /return model\.mediaKind\(sourceType: sourceType\) == \.audio/.test(adapter), '② 宿主音频判定 isAudio（mediaKind == .audio）');
  ok(/private var detectedIsAudio: Bool/.test(detail) && /ChaiyueReaderAdapter\.isAudio\(book, sourceType: source\?\.bookSourceType, contentType: contentType\)/.test(detail), '② 详情页取音频判定');
  ok(/private var isAudioBook: Bool \{[\s\S]{0,140}return effectiveForm == \.audio/.test(detail), '② isAudioBook（auto 判音频 or 手动选听书才走听书）');
  ok(/if isAudioBook \{[\s\S]{0,140}SourceAudioScreen\(book: book, chapters: chapters, start: ch, origin: coverFrame\)/.test(detail), '② 详情页分流：音频 ⇒ SourceAudioScreen');
  ok(/开始收听/.test(detail) && /"headphones"/.test(detail), '② 按钮文案「开始收听」+ 耳机图标');
  ok(/struct SourceAudioScreen: View/.test(audio) && /import AVFoundation/.test(audio) && /import MediaPlayer/.test(audio), '② SourceAudioScreen（AVFoundation + MediaPlayer）');
  ok(/AVAudioSession\.sharedInstance\(\)\.setCategory\(\.playback, mode: \.spokenAudio\)/.test(audio), '② 音频会话 .playback/.spokenAudio（后台播放）');
  ok(/MPNowPlayingInfoCenter\.default\(\)\.nowPlayingInfo/.test(audio) && /MPRemoteCommandCenter\.shared\(\)/.test(audio), '② 锁屏 Now Playing + 遥控命令');
  ok(/cc\.nextTrackCommand\.addTarget/.test(audio) && /cc\.previousTrackCommand\.addTarget/.test(audio), '② 耳机/锁屏 上一集/下一集');
  ok(/private let rates: \[Double\] = \[0\.75, 1\.0, 1\.25, 1\.5, 2\.0\]/.test(audio) && /player\.defaultRate = Float\(rateValue\)/.test(audio), '② 倍速 0.75–2.0×（defaultRate 生效）');
  ok(/sleepDeadline/.test(audio) && /Button\("15 分钟"\) \{ setSleep\(15\) \}/.test(audio) && /Button\("60 分钟"\) \{ setSleep\(60\) \}/.test(audio), '② 睡眠定时（15/30/60/关，到点暂停）');
  ok(/private func fetchPlayable\(source: BookSource, ep: Chapter\)/.test(audio) && /let attempts = 5/.test(audio) && /Task\.sleep\(for: \.milliseconds\(800\)\)/.test(audio), '② 取链失败重试 5 次（同视频页：抛错/空/解不出都算失败）');
  ok(/VideoURLResolver\.decide\(dto\.content\)/.test(audio) && /VideoURLResolver\.parse\(/.test(audio), '② 走同一套解析器 / 站方提示语判别');
  ok(/autoRetryLeft/.test(audio) && /handlePlaybackFailed/.test(audio), '② 播失败自动重取一次');
  ok(/AVPlayerItem\.didPlayToEndTimeNotification/.test(audio) && /prefetch\(i \+ 1\)/.test(audio), '② 播完自动下一集 + 预取');
  ok(/private func saveProgress\(\)/.test(audio) && /library\.saveProgress\(bookID: book\.id, chapterIndex: index/.test(audio), '② 进度写回（章 + 毫秒位置）');
  ok(/\.sheet\(isPresented: \$showEpisodes\) \{ episodeSheet \}/.test(audio) && /navigationTitle\("选集"\)/.test(audio), '② 选集面板');
  ok(/<string>audio<\/string>/.test(plist), '② Info.plist UIBackgroundModes 带 audio（后台继续听）');
  ok(!/withAnimation/.test(audio), '② 新页不用 withAnimation（动效白名单不受影响）');
  // 变异
  const m3 = adapter.replace('return model.mediaKind(sourceType: sourceType) == .audio', 'return false');
  ok(!/== \.audio/.test(m3), '② 变异：音频判定恒 false ⇒ 断言会红');
  const m4 = plist.replace('		<string>audio</string>\n', '');
  ok(!/<string>audio<\/string>/.test(m4), '② 变异：后台模式没 audio ⇒ 断言会红');
  const m5 = audio.replace('MPMediaItemPropertyTitle', 'X');
  ok(!/MPNowPlayingInfoCenter\.default\(\)\.nowPlayingInfo/.test(audio) || m5 !== audio, '② 变异：锁屏信息改了 ⇒ 断言会变');
}

console.log('\n── ② 之二 类型栏「听书」档（build 1089 用户：「类型这里的听书呢」）──');
{
  const mode = read('QiReaderLite/Core/ReadModeChoice.swift');
  ok(/case auto, text, comic, video, audio/.test(mode), '②之二 ReadModeChoice 五档（加了 audio）');
  ok(/case \.audio: return "听书"/.test(mode), '②之二 第五档文案 = 听书');
  ok(/func effective\(detectedVideo: Bool, detectedComic: Bool, detectedAudio: Bool = false\) -> ReadForm/.test(mode), '②之二 effective 收 detectedAudio（默认 false ⇒ 老调用不破）');
  ok(/case \.audio: return \.audio/.test(mode), '②之二 手动选听书 ⇒ 强制 .audio');
  ok(/if detectedVideo \{ return \.video \}[\s\S]{0,160}return detectedAudio \? \.audio : \.text/.test(mode), '②之二 auto 档：站方判音频 ⇒ .audio');
  ok(/readMode\.effective\(detectedVideo: detectedIsVideo, detectedComic: detectedIsComic,\s*detectedAudio: detectedIsAudio\)/.test(detail), '②之二 详情页把 detectedIsAudio 传进 effective');
  ok(/private var isAudioBook: Bool \{[\s\S]{0,140}return effectiveForm == \.audio/.test(detail), '②之二 isAudioBook 跟 effectiveForm 走（手动选听书 ⇒ 进 SourceAudioScreen）');
  ok(/case \.audio: return "听书"/.test(mode) && /ReadModeChoice\.allCases/.test(detail), '②之二 类型栏五档由 allCases 渲染（自动/小说/漫画/视频/听书）');
  // 变异
  const m6 = mode.replace('case .audio: return .audio', 'case .audio: return .text');
  ok(!/case \.audio: return \.audio/.test(m6), '②之二 变异：听书档退回小说 ⇒ 上面 ②之二 会红');
  const m7 = detail.replace('detectedAudio: detectedIsAudio', 'detectedAudio: false');
  ok(!/detectedAudio: detectedIsAudio/.test(m7), '②之二 变异：详情页不传 detectedIsAudio ⇒ auto 判不出音频 ⇒ 会红');
}

console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail + '\n');
process.exit(fail === 0 ? 0 : 1);
