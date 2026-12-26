#!/usr/bin/env node
/**
 * 门禁：手写批注（build 1034）
 *
 *   ① 纯逻辑：Core/ReaderInk.swift（键 / 落盘 / 去抖 / 增删 / 上限）
 *   ② vendor：AppModel.readerPage（当前页透给宿主）+ ReaderContainer 发布 + ReaderModel.pageStableStart
 *   ③ vendor 入口：更多菜单「手写批注」→ ReaderAIAction.onInk
 *   ④ 宿主：ChaiyueReaderScreen 接钩子 + 盖 InkLayer + 编辑时关掉上滑返回；InkNoteLayer 画布/工具条/落盘
 *   ⑤ 门禁登记
 */
const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..');
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');

let pass = 0, fail = 0;
const ok = (c, m) => {
  if (c) { pass++; console.log('  ✓', m); }
  else { fail++; console.log('  ✗', m); }
};

console.log('── ① 纯逻辑（Core/ReaderInk.swift）──');
const core = read('QiReaderLite/Core/ReaderInk.swift');
ok(/struct InkPoint: Codable, Hashable/.test(core) && /struct InkStroke: Codable, Hashable/.test(core), 'InkPoint / InkStroke 可编码');
ok(/static func key\(book: String, chapter: Int, startOffset: Int\) -> String/.test(core), '键 = 书|章|本页起点');
ok(/static func parseKey\(_ key: String\)/.test(core), '键能拆回去（排查/门禁）');
ok(/static func decode\(_ data: Data\) -> \[String: \[InkStroke\]\]/.test(core), 'decode（坏 JSON ⇒ 空）');
ok(/static func encode\(_ map: \[String: \[InkStroke\]\]\) -> Data/.test(core), 'encode（sortedKeys 稳定）');
ok(/static func simplify\(/.test(core) && /minDistance/.test(core), '采样去抖 simplify');
ok(/static func append\(/.test(core) && /static func undoLast\(/.test(core) && /static func clear\(/.test(core), 'append / undoLast / clear');
ok(/static func removeBook\(/.test(core), 'removeBook（按书清）');
ok(/maxStrokesPerPage = 400/.test(core) && /maxPointsPerStroke = 4000/.test(core), '一页 400 笔 / 一笔 4000 点封顶');
ok(/static func clamp\(/.test(core), 'clamp 归一到 0…1');

console.log('── ② vendor：当前页透给宿主 ──');
const app = read('LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift');
ok(/public struct ReaderPageInfo: Equatable/.test(app), 'ReaderPageInfo（章/页/本页起点）');
ok(/public var readerPage = ReaderPageInfo\(\)/.test(app), 'AppModel.readerPage（public）');
const container = read('LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift');
ok(/onChange\(of: model\?\.pointer\) \{ _, _ in publishReaderPage\(\) \}/.test(container), 'pointer 变了就发布');
ok(/onChange\(of: model\?\.version\) \{ _, _ in publishReaderPage\(\) \}/.test(container), 'version 变了就发布');
ok(/private func publishReaderPage\(\)/.test(container) && /app\.readerPage = info/.test(container), 'publishReaderPage 写进 app.readerPage');
ok(/model\.pageStableStart\(chapter: chapter, page: page\)/.test(container), '起点用 pageStableStart');
const model = read('LegadoEngine/Sources/ChaiyueReader/ReaderModel.swift');
ok(/func pageStableStart\(chapter: Int, page: Int\) -> Int/.test(model), 'ReaderModel.pageStableStart');
ok(/stableRange\(ofPage: min\(max\(0, page\), layout\.pageCount - 1\)\)\.lowerBound/.test(model), '起点 = 该页稳定区间下界');
ok(/guard let layout = layouts\[chapter\], layout\.pageCount > 0 else \{ return 0 \}/.test(model), '没排版 ⇒ 0（不崩）');

console.log('── ③ vendor：更多菜单入口 ──');
const sel = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
ok(/nonisolated\(unsafe\) public static var onInk: \(\(\) -> Void\)\?/.test(sel), 'ReaderAIAction.onInk 钩子在');
const chrome = read('LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift');
ok(/Label\("手写批注"/.test(chrome), '更多菜单有「手写批注」');
ok(/if let hook = ReaderAIAction\.onInk/.test(chrome) && /hook\(\)/.test(chrome), '点了调 ReaderAIAction.onInk');
ok(/island\.show\("pencil\.tip"/.test(chrome), '没接钩子 ⇒ island 提示（不静默）');

console.log('── ④ 宿主接线 ──');
const screen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
ok(/@ObservedObject private var inkEdit = InkEditCenter\.shared/.test(screen), '盯 InkEditCenter.editing');
ok(/ReaderAIAction\.onInk = \{ InkEditCenter\.shared\.editing = true \}/.test(screen), 'onAppear 接钩子 ⇒ 开画板');
ok(/ReaderAIAction\.onInk = nil/.test(screen) && /InkEditCenter\.shared\.editing = false/.test(screen), 'onDisappear 摘钩子 + 关画板');
ok(/InkLayer\(key: inkKeyNow\)/.test(screen), '盖一层 InkLayer');
ok(/&& !inkEdit\.editing\) \{ host\.app\.readerCloseRequest \+= 1 \}/.test(screen), '手写时关掉上滑返回（不然画着画着退出去了）');
ok(/private var inkKeyNow: String/.test(screen) && /InkNoteCore\.key\(book: book\.id, chapter: page\.chapter, startOffset: page\.startOffset\)/.test(screen), '键 = InkNoteCore.key(书, 章, 本页起点)');
ok(/host\?\.app\.readerPage/.test(screen), '读 vendor 透出来的 app.readerPage');

const layer = read('QiReaderLite/Features/Reader/Chaiyue/InkNoteLayer.swift');
ok(/final class InkEditCenter: ObservableObject/.test(layer) && /@Published var editing = false/.test(layer), 'InkEditCenter.editing');
ok(/final class InkNoteStore: ObservableObject/.test(layer), 'InkNoteStore（落盘仓）');
ok(/InkNoteCore\.decode\(/.test(layer) && /InkNoteCore\.encode\(map\)\.write\(to: fileURL/.test(layer), '读盘 decode / 写盘 encode（atomic）');
ok(/AppPaths\.documents\.appendingPathComponent\("reader_ink\.json"\)/.test(layer), '存在 Documents/reader_ink.json');
ok(/struct InkCanvas: View/.test(layer) && /DragGesture\(minimumDistance: 0\)/.test(layer), '画布：DragGesture(0) 手指画');
ok(/allowsHitTesting\(false\)/.test(layer), '不编辑时只读（不拦点按）');
ok(/struct InkToolbar: View/.test(layer) && /Text\("完成"\)/.test(layer), '工具条有「完成」');
ok(/InkPalette\.count/.test(layer) && /static let names = \["墨黑", "朱红", "靛蓝"\]/.test(layer), '三种颜色（墨黑/朱红/靛蓝）');
ok(/store\.append\(stroke, for: key\)/.test(layer) && /store\.undoLast\(for: key\)/.test(layer) && /store\.clear\(for: key\)/.test(layer), '落到 store：append / undoLast / clear');
ok(/struct InkLayer: View/.test(layer) && /edit\.editing \|\| !saved\.isEmpty/.test(layer), 'InkLayer：编辑中或本页有笔迹才显示');

console.log('── ⑤ 门禁登记 ──');
const vdr = read('test/vendor-diff-registration.test.js');
ok(/pageStableStart/.test(vdr) && /publishReaderPage/.test(vdr) && /onInk/.test(vdr) && /readerPage/.test(vdr), 'vendor 登记：ReaderModel/ReaderContainer/TextSelection/ReaderChrome');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/ReaderInk\.swift/.test(lcg), 'Linux 编译门禁清单含 ReaderInk.swift');
const rst = read('test/run-swift-tests.sh');
ok(/test\/reader-ink-test\.swift/.test(rst), 'swift 原生层门禁注册 reader-ink-test');
const rag = read('test/run-all-gates.sh');
ok(/reader-ink:test\/reader-ink\.test\.js/.test(rag), '全量门禁 node 列表登记 reader-ink');
ok(/mutation-reader-ink\.sh/.test(rag), '全量门禁变异循环登记 mutation-reader-ink.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
