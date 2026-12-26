#!/usr/bin/env node
/**
 * 门禁：汉字注音（build 1033）
 *
 * 盯四件事：
 *   ① 读音表资源（Resources/PinyinTable.json）+ 宿主纯函数（PinyinTable / PinyinRuby）
 *   ② vendor 排图层：ReaderRuby 钩子 + ChapterLayout.draw 里真调了 drawRuby
 *   ③ vendor 网页主题：chapter() 里走 rubyHTML，且**不是** <ruby>（拼音不进 textContent）+ CSS qr-py
 *   ④ 宿主接线：进阅读器装读音表（ReaderPinyin.install）+ 设置页开关（reader.pinyin）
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

console.log('── ① 读音表 + 宿主纯函数 ──');
const pack = JSON.parse(read('QiReaderLite/Resources/PinyinTable.json'));
ok(pack.format === 1 && pack.base === 19968 && pack.count === 20992, '读音表：基本区 U+4E00 起、20992 字');
const tokens = pack.readings.split(',');
ok(tokens.length === pack.count, '读音串条数 = count（不能错位）');
ok(tokens.filter((t) => t.length > 0).length > 20000, '至少 2 万字有读音');
ok(tokens[0x6C49 - 0x4E00] === 'hàn', '汉 ⇒ hàn');
ok(tokens[0x5B57 - 0x4E00] === 'zì', '字 ⇒ zì');

const table = read('QiReaderLite/Core/PinyinTable.swift');
ok(/static func decode\(_ data: Data\) -> \[String\]\?/.test(table), 'PinyinTable.decode（坏资源 ⇒ nil，门禁能测）');
ok(/static func reading\(for char: Character\) -> String\?/.test(table), 'PinyinTable.reading(for:)');
ok(/static let span: Int = 0x9FFF - 0x4E00 \+ 1/.test(table), '基本区范围写成常量（与资源同一口径）');
ok(/"〇": "líng"/.test(table), '〇 单独补（不在基本区）');
ok(!/CFStringTransform\(/.test(table), '不调 CFStringTransform（Apple 专属 ⇒ 沙盒测不到；注释里提名字不算）');

const ruby = read('QiReaderLite/Core/PinyinRuby.swift');
ok(/static func isAnnotatable\(_ char: Character\) -> Bool/.test(ruby), 'PinyinRuby.isAnnotatable');
ok(/static func ranges\(_ text: String\) -> \[\(NSRange, String\)\]/.test(ruby), 'PinyinRuby.ranges（原生用，UTF-16 区间）');
ok(/static func webHTML\(_ text: String\) -> String/.test(ruby), 'PinyinRuby.webHTML（网页用）');
ok(/qr-py/.test(ruby) && /data-py/.test(ruby), '网页 HTML 用 span + data-py');
ok(!/["']<ruby/.test(ruby), '网页路不产出 <ruby> 标签（<rt> 会进文字内容 ⇒ 偏移串行；注释里提不算）');
ok(/&amp;/.test(ruby) && /&lt;/.test(ruby) && /&quot;/.test(ruby) && /&#39;/.test(ruby), 'HTML 转义（& < > 引号）');

console.log('── ② vendor 排图层（原生主题）──');
const hook = read('LegadoEngine/Sources/ChaiyueReaderKit/ReaderRuby.swift');
ok(/public enum ReaderRuby/.test(hook), 'ReaderRuby 钩子在（ChaiyueReaderKit）');
ok(/defaultsKey = "reader\.pinyin"/.test(hook), '开关键 = reader.pinyin（跟宿主设置页同一把）');
ok(/nonisolated\(unsafe\) public static var readings/.test(hook), '读音表是 nonisolated(unsafe) 静态（Swift 6 能过）');
ok(/public static var isEnabled: Bool/.test(hook), 'isEnabled（没注读音表 ⇒ 也算关）');

const pag = read('LegadoEngine/Sources/ChaiyueReaderKit/ChapterPaginator.swift');
ok(/与上游的 diff/.test(pag), 'ChapterPaginator 头注释有 diff 登记');
ok(/drawRuby\(page: page, origin: origin\)/.test(pag), 'ChapterLayout.draw 里真调了 drawRuby');
ok(/func drawRuby\(page: Int, origin: CGPoint\)/.test(pag), 'drawRuby 方法在');
ok(/guard ReaderRuby\.isEnabled, let readings = ReaderRuby\.readings/.test(pag), '没开/没注读音表 ⇒ 直接返回');
ok(/boundingRect\(forGlyphRange: glyphs, in: container\)/.test(pag), '按每个字的矩形算位置');
ok(/text\.draw\(at:/.test(pag), '拼音是自己在字上方画的（不靠 CTRubyAnnotation）');
ok(/NSIntersectionRange\(range, pageRange\)\.length > 0/.test(pag), '只画当前页里的字');

console.log('── ③ vendor 网页主题 ──');
const eng = read('LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift');
ok(/body \+= rubyHTML\(part\)/.test(eng), 'chapter() 里文字走 rubyHTML(part)');
ok(!/body \+= escape\(part\)/.test(eng), '原来的 escape(part) 已被替换（不许回退）');
ok(/static func rubyHTML\(_ text: String\) -> String/.test(eng), 'rubyHTML 方法在');
ok(/guard ReaderRuby\.isEnabled, let marks = ReaderRuby\.readings\?\(text\)/.test(eng), '关着/没注 ⇒ 退化成 escape（跟上游一样）');
ok(/<span class=\\"qr-py\\" data-py=/.test(eng), '网页主题用 span + data-py');
ok(!/"<ruby/.test(eng) && !/'<ruby/.test(eng), '网页主题不用 <ruby> 标签（注释里提名字不算）');
const rt = read('LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift');
ok(/\.qr-py \{ position: relative; \}/.test(rt), 'CSS：.qr-py 相对定位');
ok(/content: attr\(data-py\)/.test(rt) && /bottom: 100%/.test(rt), 'CSS：::before 读 data-py 画在字上方');
ok(/user-select: none/.test(rt) && /pointer-events: none/.test(rt), 'CSS：拼音不拦点按/不被选中');

console.log('── ④ 宿主接线 ──');
const bridge = read('LegadoEngine/Sources/ChaiyueReader/ReaderPinyinBridge.swift');
ok(/public enum ReaderPinyin/.test(bridge) && /public static func install\(readings:/.test(bridge), 'ReaderPinyin.install（宿主可调）');
ok(/ReaderRuby\.readings = readings/.test(bridge), 'install 真把读音表写进 ReaderRuby');
const screen = read('QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift');
ok(/ReaderPinyin\.install \{ PinyinRuby\.ranges\(\$0\) \}/.test(screen), '进阅读器时装读音表（prepare 里）');
const settings = read('QiReaderLite/Features/Settings/SettingsScreens.swift');
ok(/@AppStorage\("reader\.pinyin"\) private var pinyinRuby: Bool = false/.test(settings), '设置页：@AppStorage(reader.pinyin) 默认关');
ok(/title: "汉字注音"/.test(settings) && /isOn: \$pinyinRuby/.test(settings), '设置页：汉字注音 开关行');

console.log('── ⑤ 门禁登记 ──');
const vdr = read('test/vendor-diff-registration.test.js');
ok(/ChapterPaginator\.swift/.test(vdr) && /drawRuby/.test(vdr) && /ReaderRuby/.test(vdr), 'vendor 登记：ChapterPaginator + drawRuby/ReaderRuby');
ok(/rubyHTML/.test(vdr) && /qr-py/.test(vdr), 'vendor 登记：WebReaderEngine rubyHTML / WebReaderRuntime qr-py');
const lcg = read('test/linux-compile-gate.sh');
ok(/QiReaderLite\/Core\/PinyinTable\.swift/.test(lcg) && /QiReaderLite\/Core\/PinyinRuby\.swift/.test(lcg), 'Linux 编译门禁清单含 PinyinTable / PinyinRuby');
const rst = read('test/run-swift-tests.sh');
ok(/test\/pinyin-ruby-test\.swift/.test(rst), 'swift 原生层门禁注册 pinyin-ruby-test');
const rag = read('test/run-all-gates.sh');
ok(/pinyin-ruby:test\/pinyin-ruby\.test\.js/.test(rag), '全量门禁 node 列表登记 pinyin-ruby');
ok(/mutation-pinyin-ruby\.sh/.test(rag), '全量门禁变异循环登记 mutation-pinyin-ruby.sh');

console.log('\n通过 ' + pass + ' / 失败 ' + fail);
process.exit(fail ? 1 : 0);
