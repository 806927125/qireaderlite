#!/usr/bin/env node
/**
 * 门禁：阅读器内换源（build 1036）
 *
 *   ① vendor 钩子：ReaderAIAction.changeSource + ChangeSourceSheet 走钩子（不再是空实现）
 *   ② 模型：ChaiyueReaderAdapter.qiBook（柴阅书 → 轻阅书）
 *   ③ 宿主面板：ReaderChangeSourceSheet（取目录 / 同步进度 / 换源落库 / 转柴阅书）
 *   ④ 宿主接线：onAppear 注册钩子（带环境对象）/ onDisappear 摘；app.reader 换新书 ⇒ launch 跟着换 + .id(launch.id)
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

console.log('── ① vendor 钩子 ──');
const sel = read('LegadoEngine/Sources/ChaiyueReader/TextSelection.swift');
ok(/nonisolated\(unsafe\) public static var changeSource: \(\(Book, @escaping \(Book\) -> Void\) -> AnyView\)\?/.test(sel), 'ReaderAIAction.changeSource 钩子签名对');
ok(/^import SwiftUI$/m.test(sel), 'TextSelection 里 import SwiftUI（AnyView 要用）');
ok(/changeSource/.test(sel.split('\n').slice(0, 40).join('\n')), '头注释 diff 登记提到 changeSource');
const shim = read('LegadoEngine/Sources/ChaiyueReader/Shims/AppLayerSheets.swift');
ok(/if let build = ReaderAIAction\.changeSource \{/.test(shim) && /build\(book, onChanged\)/.test(shim), 'ChangeSourceSheet 走钩子');
ok(!/Color\.clear\.frame\(width: 0, height: 0\)\s*\n\s*\}\n\n\/\/\/ TXT/.test(shim), 'ChangeSourceSheet 不再是空实现（Color.clear 那版没了）');
ok(/换源面板还没接/.test(shim), '没注册钩子 ⇒ 面板给引导文字（不静默）');

console.log('── ② 模型转换（柴阅书 → 轻阅书）──');
const adapter = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift');
ok(/static func qiBook\(_ b: LegadoEngineHost\.BookModel\) -> Book/.test(adapter), 'ChaiyueReaderAdapter.qiBook 在');
ok(/Book\(origin: b\.origin, bookUrl: b\.bookUrl, name: b\.name\)/.test(adapter), '保 origin/bookUrl/name');
ok(/book\.author = b\.author/.test(adapter) && /book\.tocUrl = b\.tocUrl/.test(adapter) && /book\.sourceName = b\.originName/.test(adapter), '作者/目录地址/源名都搬');
ok(/book\.detailLoaded = true/.test(adapter), 'detailLoaded = true（换源面板不当它没详情）');

console.log('── ③ 宿主换源面板 ──');
const sheet = read('QiReaderLite/Features/Reader/Chaiyue/ReaderChangeSourceSheet.swift');
ok(/struct ReaderChangeSourceSheet: View/.test(sheet), 'ReaderChangeSourceSheet 在');
ok(/SourceSwitchSheet\(book: book, chapters: chapters\) \{ newBook, newChapters, plainIndex, bookType in/.test(sheet), '面板 = 宿主的 SourceSwitchSheet（一键换源）');
ok(/SourceService\.shared\.tocDetailed\(/.test(sheet), '先取当前目录（进度迁移要旧章名对）');
ok(/try await/.test(sheet) && /\.task \{ await prepare\(\) \}/.test(sheet), 'prepare 是 async，在 .task 里跑');
ok(/converted\.plainIndexes\.firstIndex\(of: currentChapter\)/.test(sheet), '整表下标 → 正章节下标（换算走 adapter.chapters）');
ok(/library\.update\(book\.id\) \{ \$0\.lastChapterIndex = plain \}/.test(sheet), '把「读到哪章」同步进书架（换源按它迁进度）');
ok(/item\.book = newBook/.test(sheet) && /item\.lastChapterIndex = plainIndex/.test(sheet) && /item\.readChapters = \[:\]/.test(sheet), '换源成功：书架原地换书 + 进度对齐 + 已读清空');
ok(/ChaiyueReaderAdapter\.book\(/.test(sheet) && /chapterIndex: whole/.test(sheet), '新书转柴阅模型（给整表下标）');
ok(/next\.totalChapterNum = plainCount/.test(sheet) && /next\.durChapterTitle = newChapters\[whole\]\.title/.test(sheet), '总章数 / 当前章名一起给');
ok(/onChanged\(next\)/.test(sheet), '最后回调 vendor 的 onChanged');

console.log('── ④ 宿主接线 ──');
const screen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
ok(/ReaderAIAction\.changeSource = \{ \[weak host\] chaiyueBook, onChanged in/.test(screen), 'onAppear 注册 changeSource 钩子');
ok(/host\?\.app\.readerPage\.chapter \?\? 0/.test(screen), '当前章取 vendor 透出来的 app.readerPage');
ok(/ReaderChangeSourceSheet\(sourceBook: chaiyueBook, currentChapter: chapter\)/.test(screen), '面板拿到（当前书, 当前章）');
ok(/\.environmentObject\(sources\)/.test(screen) && /\.environmentObject\(library\)/.test(screen), '显式塞环境对象（vendor 那边弹的 sheet 不靠继承）');
ok(/ReaderAIAction\.changeSource = nil/.test(screen), 'onDisappear 摘钩子');
ok(/if let host, let launch = launch \?\? host\.launch \{/.test(screen), 'body 用 @State launch（换源后能换一本书）');
ok(/\.id\(launch\.id\)/.test(screen), 'ReaderContainer 换 identity（@State model 才换书）');
ok(/else if let newValue, newValue\.id != launch\?\.id \{/.test(screen) && /launch = newValue/.test(screen), 'app.reader 换成新书 ⇒ 跟着换 launch');

console.log('── ⑤ 门禁登记 ──');
const vdr = read('test/vendor-diff-registration.test.js');
ok(/changeSource/.test(vdr), 'vendor 登记：TextSelection must 加 changeSource');
const rag = read('test/run-all-gates.sh');
ok(/reader-change-source:test\/reader-change-source\.test\.js/.test(rag), '全量门禁 node 列表登记 reader-change-source');
ok(/mutation-reader-change-source\.sh/.test(rag), '全量门禁变异循环登记 mutation-reader-change-source.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
