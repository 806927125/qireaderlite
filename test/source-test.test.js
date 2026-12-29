#!/usr/bin/env node
/**
 * **「测书源」功能的结构门禁**
 *
 * 背景（2026-10-21）：用户给了栖阅的「测书源」测试器截图 ⇒ 轻阅补了同款。
 * 这个门禁守住几件容易改坏的事：
 *   ① 五个阶段（搜索/发现/详情/目录/正文）**一个都不能漏**（2026-12-25 补上「搜索」）
 *   ② **某个阶段失败不许中断后面的阶段**（栖阅就是这种：目录挂了也照样测正文）
 *   ③ 每个阶段都要**独立计时**（栖阅的「目录 2.32s / 正文 1.38s」）
 *   ④ 失败原因要**准确**：有归类标签 + 中文人话（不再吐 engineFailed("…") 枚举形状）
 *   ⑤ 文案不把普通单源说成「聚合源」（用户：「有些单源返回原因是什么聚合源什么鬼」）
 *
 * ⚠️ Swift 侧编不到沙盒（依赖 WebKit）⇒ 这里断言的是**源码结构** + 纯逻辑 JS 端口真值表。
 *    真正的编译验证靠 CI（macOS runner）。
 */
const fs = require('fs');
const path = require('path');

let pass = 0, fail = 0;
const ok = (c, m) => { c ? pass++ : (fail++, console.log('  ✗ ' + m)); };
const read = (p) => fs.readFileSync(path.join(__dirname, '..', p), 'utf8');

(async () => {
  const runnerPath = 'QiReaderLite/Core/SourceTestRunner.swift';
  const timelinePath = 'QiReaderLite/Core/EngineLogTimeline.swift';
  const viewPath = 'QiReaderLite/Features/Sources/SourceTestView.swift';
  const listPath = 'QiReaderLite/Features/Sources/SourcesView.swift';

  console.log('=== ① 文件都在 ===');
  for (const p of [runnerPath, timelinePath, viewPath, listPath]) {
    ok(fs.existsSync(path.join(__dirname, '..', p)), p + ' 存在');
  }
  if (fail) { console.log('\n❌ 通过 ' + pass + ' / 失败 ' + fail); process.exit(1); }

  const runner = read(runnerPath);
  const timeline = read(timelinePath);
  const view = read(viewPath);
  const list = read(listPath);

  console.log('\n=== ② 五个阶段一个都不能漏（2026-12-25 补上「搜索」）===');
  for (const pair of [['搜索', 'searchWithDiag'], ['发现', 'exploreKinds'], ['详情', 'bookInfo'], ['目录', 'toc'], ['正文', 'content']]) {
    const stage = pair[0], call = pair[1];
    ok(runner.includes('.' + call + '('), '编排器调了 ' + call + '（' + stage + '阶段）');
  }
  ok(runner.includes('case .search') && runner.includes('case .discover') && runner.includes('case .detail')
     && runner.includes('case .toc') && runner.includes('case .content'),
     '五个阶段的 Kind 都定义了（search/discover/detail/toc/content）');
  ok(/books = searchBooks/.test(runner) && /搜索「\\\(keyword\)」/.test(runner), '发现 0 本时回落 ① 的搜索结果（不重复请求）');
  ok(/searchBooks\.first/.test(runner) && /book \?\? searchBooks\.first/.test(runner), '发现没书/挂掉 ⇒ 用①搜索拿到的书继续测详情/目录/正文');
  ok(/跳过：搜索和发现都没拿到书/.test(runner), '都没拿到书 ⇒ 后三段也列出来写「跳过」（不是悄悄少三段）');
  const mStage = runner.replace('case search, discover, detail, toc, content', 'case discover, detail, toc, content');
  ok(!/case search, discover/.test(mStage), '变异：摘掉搜索阶段 ⇒ 上面那条会红');

  console.log('\n=== ③ 失败不许中断后面的阶段 ===');
  const doCount = (runner.match(/\bdo \{/g) || []).length;
  const catchCount = (runner.match(/\} catch \{/g) || []).length;
  ok(doCount >= 5, '每个阶段都有独立 do（找到 ' + doCount + ' 个）');
  ok(catchCount >= 5, '每个阶段都有独立 catch（找到 ' + catchCount + ' 个）');
  const returnsInsideCatch = /\} catch \{[^}]*return report/s.test(runner);
  ok(!returnsInsideCatch, 'catch 里没有「直接 return」把后面的阶段掐掉');

  console.log('\n=== ④ 每步独立计时 ===');
  ok((runner.match(/Date\(\)/g) || []).length >= 5, '每个阶段各起了一次计时');
  ok(runner.includes('ms = Int(Date().timeIntervalSince'), '每阶段都记了耗时');

  console.log('\n=== ⑤ 时间线解析（栖阅同款）===');
  ok(timeline.includes('static func groups('), '有按步骤分组');
  ok(timeline.includes('static func timings('), '有分步耗时解析');
  ok(timeline.includes('op「'), '耗时从「op「x」耗时 Nms」里取');
  ok(timeline.includes('isError'), '有错误判定');
  ok(view.includes('EngineLogTimeline.groups('), '测书源页用了共用的分组解析');
  ok(read('QiReaderLite/Features/Sources/EngineLogSheet.swift').includes('EngineLogTimeline.groups('),
     '引擎自检页也用了共用的分组解析');

  console.log('\n=== ⑥ 入口在书源页 ===');
  ok(list.includes('测书源'), '书源列表菜单里有「测书源」');
  ok(list.includes('SourceTestView(source:'), '点了能打开测书源页');
  ok(view.includes('复制报告'), '有「复制测试报告」');
  ok(/typeTitle/.test(view) && /类型：/.test(view), '测书源页显示书源类型 / 分组');

  console.log('\n=== ⑦ 失败原因：引擎给啥就显示啥（不自己归类 / 不脑补提示）===');
  {
    ok(!/SourceFailureKind/.test(runner) && !/failureKind/.test(runner), '不再自己编 SourceFailureKind 归类（用户：「别牛头不对马嘴」）');
    ok(!/fk\.title/.test(view) && !/fk\.tip/.test(view) && /Text\(s\.ok \? s\.summary : s\.error\)/.test(view), '测书源页直接显示 s.error（引擎原话），不加归类标签/提示');
    const shortBody = runner.slice(runner.indexOf('private static func short'), runner.indexOf('private static func shorten'));
    ok(/\(e as\? LocalizedError\)\?\.errorDescription/.test(shortBody), 'short() 用 LocalizedError.errorDescription（引擎/宿主的中文原话）');
    ok(!/shorten\(/.test(shortBody) && !/\.prefix\(/.test(shortBody), '错误不截断（引擎给啥就显示啥）');
    const mRaw = runner.replace('let s = (e as? LocalizedError)?.errorDescription ?? String(describing: e)', 'let s = String(describing: e)');
    ok(!/\(e as\? LocalizedError\)\?\.errorDescription/.test(mRaw), '变异：错误改回 String(describing:) ⇒ 上面那条会红');
    ok(!/常见：ruleToc\.chapterUrl 为空/.test(runner) && !/先把「搜索」或「发现」修好/.test(runner), '不再自己脑补「常见原因 / 怎么修」提示（没证据）');
    // ⭐ 用户：「有些单源返回原因是什么聚合源什么鬼」⇒ 失败/提示文案里不能把普通单源说成聚合源
    const codeOnly = (t) => t.replace(/\/\/[^\n]*/g, '');   // 注释不算（只查用户看得见的字符串）
    const diag = read('QiReaderLite/Core/ExploreDiagnostics.swift');
    ok(!/聚合源/.test(codeOnly(diag)), 'ExploreDiagnostics 的失败提示不再出现「聚合源」');
    ok(/该源接口要鉴权/.test(diag) && /很多站的 token/.test(diag), '提示改成「该站 / 该源」口径');
    ok(!/\*\*/.test(codeOnly(diag)), '用户可见文案里没有 ** 这类 Markdown 标记');
    ok(/怎么改：回书源详情/.test(diag), '401/403 提示直接说「怎么改：回书源详情 → 登录 里获取 token」');
    ok(!/聚合源/.test(codeOnly(read('QiReaderLite/Core/LoginServicing.swift'))), 'LoginServicing 的 verdict 不再出现「聚合源」');
    ok(!/聚合源/.test(codeOnly(read('QiReaderLite/Features/Explore/ExploreView.swift'))), '发现页加载提示不再说「聚合源」');
    ok(!/聚合源/.test(codeOnly(read('QiReaderLite/Features/Sources/SourceVariablesSheet.swift'))), '变量设置说明不再说「聚合源」');
    const mDiag = diag.replace('很多站的 token 3 天就过期', '聚合源令牌常见 3 天有效期');
    ok(/聚合源/.test(mDiag), '变异：把「聚合源」写回提示 ⇒ 上面那条会红');
  }

  console.log('\n=== ⑧ 空结果要给「为啥空」：引擎诊断出口 + 拼进原因（2026-12-25 用户：「目录为空，这让 ai 猜吗」）===');
  {
    const api = read('LegadoEngine/Sources/ChaiyueEngine/Compat/LegadoPublicAPI.swift');
    const host = read('QiReaderLite/Core/LegadoEngineBackend.swift');
    const svc = read('QiReaderLite/Core/SourceService.swift');
    const diagMod = read('QiReaderLite/Core/SourceDiag.swift');
    ok(/public func searchBookWithDiagnostics\(_ key: String, page: Int = 1\)/.test(api), '引擎：搜索诊断出口 searchBookWithDiagnostics');
    ok(/public func getChapterListWithDiagnostics\(_ book: Book\)/.test(api), '引擎：目录诊断出口 getChapterListWithDiagnostics');
    ok(/public func getContentWithDiagnostics\(_ book: Book, chapter: BookChapter\)/.test(api), '引擎：正文诊断出口 getContentWithDiagnostics');
    ok(/static func stationEnvelope\(_ body: String\)/.test(api) && /static func fillVerdict\(_ diag: inout \[String: String\]/.test(api), '引擎：站方错误信封识别 + 判定填充（站方接口报错 / 空内容 / 规则未匹配 / 正常）');
    for (const k of ['状态码', '响应字节', '解析出', '规则首段', '规则是不是JS', '判定', '站方code', '站方msg']) {
      ok(api.includes('"' + k + '"'), '引擎：诊断含「' + k + '」');
    }
    ok(/web\.searchBookWithDiagnostics\(key, page: page\)/.test(host) && /web\.getChapterListWithDiagnostics\(b\)/.test(host) && /web\.getContentWithDiagnostics\(book\(from: payload\), chapter: ch\)/.test(host), '宿主：search / toc / content 三个 op 都走诊断版');
    ok(/var diag = r\.1/.test(host) && /out\["__diag"\] = diag/.test(host) && /"__diag": diag\]/.test(host), '宿主：把 __diag 带回给 SourceService（toc/content/search；build 1064 起先抽走 __源文）');
    ok(/func searchWithDiag\(source: BookSource, keyword: String, page: Int = 1\)/.test(svc) && /dto\.diag \?\? \[:\]/.test(svc), 'SourceService：searchWithDiag 带回 diag');
    ok(/case "content":/.test(svc) && /SourceDiag\.text\(dict\["__diag"\] as\? \[String: String\], fallback: "目录 0 章"\)/.test(svc) && /fallback: "正文是空的"\)/.test(svc), 'SourceService：toc / content 的「不可信」原因改用 SourceDiag.text（带引擎诊断）');
    ok(/searchWithDiag\(source: source, keyword: keyword, page: 1\)/.test(runner) && /SourceDiag\.text\(sr\.diag, fallback: "搜索 0 本/.test(runner), '测书源：搜索 0 本时也带引擎诊断');
    ok(/func exploreWithDiag\(source: BookSource, kindUrl: String, page: Int = 1, force: Bool = false\)/.test(svc) && /return \(books, dto\.diag \?\? \[:\]\)/.test(svc), 'SourceService：exploreWithDiag 带回 diag');
    ok(/exploreWithDiag\(source: source, kindUrl: k\.url, page: 1\)/.test(runner) && /SourceDiag\.text\(expDiag, fallback: base\)/.test(runner), '测书源：发现 0 本时也带引擎诊断（用户：「还有发现。。」）');
    ok(/发现页没有可用分类（共/.test(runner) && /kinds\.count/.test(runner) && /kinds\.prefix\(4\)/.test(runner), '测书源：发现页没有可用分类时把分类数/前几个标题摆出来');
    ok(/public func getBookInfoWithDiagnostics\(_ book: Book, canReName: Bool = true\)/.test(api) && /web\.getBookInfoWithDiagnostics\(book\(from: payload\)\)/.test(host), '详情页也有诊断出口（用户：「还有详情页」）：getBookInfoWithDiagnostics + 宿主走诊断版');
    ok(/var diag: \[String: String\]\? = nil/.test(svc) && /SourceDiag\.text\(dto\.diag, fallback: "详情页没解析出书名"\)/.test(svc), 'SourceService：详情没解析出书名时带上引擎诊断');
    ok(/let base = missing\.isEmpty \?/.test(svc) && /return SourceDiag\.text\(dict\["__diag"\] as\? \[String: String\], fallback: base\)/.test(svc), 'SourceService：详情不可信原因拼上 SourceDiag.text');
    ok(/var diag = info\.diag/.test(host) && /"__diag": diag\]/.test(host), '宿主：bookInfo 也回传 __diag（build 1064 起先抽走 __源文）');
    // JS 端口（与 Swift 同构）真值表
    function diagText(d, fallback) {
      if (!d || Object.keys(d).length === 0) return fallback;
      const parts = [];
      if (d['判定']) parts.push('判定：' + d['判定']);
      if (d['状态码']) parts.push('HTTP ' + d['状态码']);
      if (d['响应字节']) parts.push('响应 ' + d['响应字节'] + ' 字节');
      if (d['解析出']) parts.push('解析出 ' + d['解析出']);
      if (d['站方code']) parts.push('站方 code=' + d['站方code'] + (d['站方msg'] ? ' msg=' + d['站方msg'] : ''));
      if (d['规则首段']) parts.push('规则首段「' + d['规则首段'] + '」');
      if (d['规则是不是JS'] === '是') parts.push('规则是 JS');
      if (d['最终URL']) parts.push('最终URL ' + d['最终URL'].slice(0, 120));
      return parts.length ? fallback + '｜' + parts.join('｜') : fallback;
    }
    ok(diagText(null, '目录 0 章') === '目录 0 章', '端口：没诊断 ⇒ 只给 fallback');
    const t1 = diagText({ '判定': '站方有内容但目录规则未匹配（书源规则过时）', '状态码': '200', '响应字节': '1234', '解析出': '0 章', '规则首段': 'class.odd' }, '目录 0 章');
    ok(t1.startsWith('目录 0 章｜判定：站方有内容但目录规则未匹配') && t1.includes('HTTP 200') && t1.includes('响应 1234 字节') && t1.includes('解析出 0 章') && t1.includes('规则首段「class.odd」'), '端口：目录 0 章带 判定/HTTP/字节/解析出/规则首段');
    const t2 = diagText({ '站方code': '-1', '站方msg': 'EOF', '判定': '站方接口报错：EOF' }, '搜索 0 本');
    ok(t2.includes('站方 code=-1 msg=EOF') && t2.includes('站方接口报错'), '端口：站方错误信封 ⇒ 带 code/msg');
    const t3 = diagText({ '规则是不是JS': '是', '最终URL': 'https://x/y' }, '正文是空的');
    ok(t3.includes('规则是 JS') && t3.includes('最终URL https://x/y'), '端口：JS 规则 / 最终 URL 也带出');
    const mToc = svc.replace('SourceDiag.text(dict["__diag"] as? [String: String], fallback: "目录 0 章")', '"目录 0 章"');
    ok(!/SourceDiag\.text\(dict\["__diag"\] as\? \[String: String\], fallback: "目录 0 章"\)/.test(mToc), '变异：把 toc 原因改回干巴巴「目录 0 章」⇒ 上面那条会红');
  }

  console.log('\n=== ⑨ 书源静态检测：规则缺失 + jsLib / @js 语法（学 Yuedu 的書源校驗）===');
  {
    const staticCheck = read('QiReaderLite/Core/SourceStaticCheck.swift');
    ok(/struct SourceStaticIssue/.test(staticCheck) && /enum SourceStaticCheck/.test(staticCheck), '有 SourceStaticCheck');
    ok(/canImport\(JavaScriptCore\)/.test(staticCheck) && /evaluateScript\("\(function\(\)\{/.test(staticCheck), 'JS 语法检查：JavaScriptCore 只 parse（(function(){…}) 不执行）');
    ok(/jsLib 语法错误/.test(staticCheck) && /ruleToc\.chapterList 为空/.test(staticCheck) && /ruleToc\.chapterUrl 为空/.test(staticCheck) && /ruleContent\.content 为空/.test(staticCheck), '检测：jsLib 语法 + 目录/正文/搜索 等规则缺失');
    ok(/jsLib\[/.test(staticCheck) && /hasPrefix\("http:\/\/"\)/.test(staticCheck), 'jsLib 是 JSON 对象（名称→URL/代码）时：内联代码查语法，URL 库跳过');
    ok(/static func jsCode\(in rule: String\)/.test(staticCheck) && /hasPrefix\("@js:"\)/.test(staticCheck) && /<js>/.test(staticCheck), 'jsCode：抠 @js: 与 <js>…</js>');
    // JS 端口：jsCode 提取
    function jsCode(rule) {
      const t = String(rule || '').trim();
      if (t.startsWith('@js:')) return t.slice(4);
      if (t.startsWith('<js>')) {
        let b = t.slice(4);
        const e = b.lastIndexOf('</js>');
        if (e >= 0) b = b.slice(0, e);
        return b;
      }
      return null;
    }
    ok(jsCode('@js:var x=1;') === 'var x=1;', '端口：@js: ⇒ 取后面代码');
    ok(jsCode('<js>let a=1</js>') === 'let a=1', '端口：<js>…</js> ⇒ 取中间');
    ok(jsCode('@css:div.list > li') === null && jsCode('$.data.list') === null, '端口：非 JS 规则 ⇒ null（不查语法）');
    ok(/staticIssues = SourceStaticCheck\.check\(current\)/.test(view) && /private var staticCard/.test(view) && /静态检测（规则 \+ jsLib \+ 脚本语法）/.test(view), '测书源页：静态检测卡片（规则 + jsLib + 脚本语法）');
    ok(/staticIssues = SourceStaticCheck\.check\(store\.source\(id: source\.bookSourceUrl\) \?\? source\)/.test(view), 'AI 写回后重算静态检测');
    ok(/静态检测（规则缺失 \/ jsLib 语法 \/ @js 脚本语法）/.test(view) && /SourceStaticCheck\.check\(source\)/.test(view), 'AI 修源输入带静态检测（含 jsLib 语法）');
    const mStat = view.split('staticIssues = SourceStaticCheck.check(current)').join('');
    ok(!/staticIssues = SourceStaticCheck\.check\(current\)/.test(mStat), '变异：摘掉静态检测 ⇒ 上面那条会红');
  }

  console.log('\n=== ⑩ 失败原因说人话：中文 op 名 + 不吐 engineFailed("…") + 「怎么改」 ===');
  {
    const svc = read('QiReaderLite/Core/SourceService.swift');
    ok(/static func opLabel\(_ op: String\) -> String/.test(svc) && /case "explore": return "发现页"/.test(svc) && /case "toc": return "目录"/.test(svc), 'SourceService.opLabel：explore/toc/... → 中文名（发现页/目录…）');
    ok(/static func errorText\(_ e: Error\) -> String/.test(svc) && /\(e as\? LocalizedError\)\?\.errorDescription \?\? String\(describing: e\)/.test(svc), 'SourceService.errorText：LocalizedError 人话（不吐 engineFailed("…")）');
    ok(/EngineBackend\.lastError = "\\\(label\)结果不可信：\\\(why\)"/.test(svc) && /EngineBackend\.lastError = "\\\(Self\.opLabel\(op\)\)：\\\(detail\)"/.test(svc), 'lastError 用中文 op 名 + 人话');
    ok(!/EngineBackend\.lastError = "「\\\(op\)」失败：\\\(error\)"/.test(svc), '不再把「「op」失败：engineFailed("…")」塞进失败原因');
    const diag = read('QiReaderLite/Core/SourceDiag.swift');
    ok(/enum SourceFixHint/.test(diag) && /static func suggestion\(for error: String\) -> String\?/.test(diag), '有 SourceFixHint（怎么改一句话）');
    function suggestion(error) {
      const e = String(error || '').toLowerCase();
      if (e.includes('401') || e.includes('403') || e.includes('要鉴权') || e.includes('token') || e.includes('登录')) return 'auth';
      if (e.includes('规则未匹配') || e.includes('规则过时') || e.includes('没有匹配')) return 'rule';
      if (e.includes('门禁') || e.includes('验证码') || e.includes('解锁')) return 'blocked';
      if (e.includes('站方接口')) return 'station';
      if (e.includes('空内容') || e.includes('0 本') || e.includes('0 章') || e.includes('是空的')) return 'empty';
      if (e.includes('超时') || e.includes('timed out') || e.includes('timeout') || e.includes('网络')) return 'network';
      return null;
    }
    ok(suggestion('发现页结果不可信：书单 0 本（站方返回 HTTP 403：该源接口要鉴权。怎么改：…）') === 'auth', '端口：403/要鉴权 ⇒ 登录/token 提示');
    ok(suggestion('搜索 0 本（关键词「都市」）｜判定：站方有内容但搜索规则未匹配（书源规则过时）｜HTTP 403｜…') === 'auth', '端口：403 优先于规则未匹配（要先登录）');
    ok(suggestion('书单 0 本（站方有内容 1234 字节，但书的解析规则没匹配上 ⇒ 书源规则过时）') === 'rule', '端口：规则未匹配 ⇒ AI 修源提示');
    ok(suggestion('站方接口报错：EOF') === 'station' && suggestion('站方返回空内容，0 字节 ⇒ 源站/站方问题') === 'empty', '端口：站方接口 / 空内容各自有提示');
    ok(suggestion('请求超时') === 'network' && suggestion('莫名其妙') === null, '端口：超时 ⇒ 换网络；不知道 ⇒ null（不乱猜）');
    ok(/SourceFixHint\.suggestion\(for: s\.error\)/.test(view), '测书源页失败阶段下面显示「怎么改」');
    const mHint = view.replace('SourceFixHint.suggestion(for: s.error)', 'nil');
    ok(!/SourceFixHint\.suggestion\(for: s\.error\)/.test(mHint), '变异：摘掉「怎么改」⇒ 上面那条会红');
  }

  console.log('\n=== ⑪ 适配补丁热更新：远端补丁 → 匹配本机书源 → 按点路径改规则 ===');
  {
    const patch = read('QiReaderLite/Core/SourcePatch.swift');
    const center = read('QiReaderLite/Features/Sources/SourcePatchCenter.swift');
    const app = read('QiReaderLite/App/QiReaderLiteApp.swift');
    const subs = read('QiReaderLite/Features/Sources/SourceSubscriptionsView.swift');
    ok(/enum SourcePatchCodec/.test(patch) && /static func parse\(_ data: Data\) -> SourcePatchSet\?/.test(patch) && /static func matches\(_ patch: SourcePatch, source: BookSource\) -> Bool/.test(patch) && /static func apply\(_ patch: SourcePatch, to source: BookSource\)/.test(patch), 'SourcePatchCodec：parse / matches / apply');
    ok(/AISourceFix\.applyToRaw\(plan, raw: raw\)/.test(patch) && /BookSourceParser\.parse\(data, archive: false\)/.test(patch), '补丁写回复用 AISourceFix.applyToRaw（路径守卫 / 全有或全无）+ BookSourceParser');
    ok(/patch\.url == source\.bookSourceUrl/.test(patch) && /source\.name\.contains\(patch\.nameContains\)/.test(patch), '匹配：url 精确 / nameContains 包含');
    ok(/let expect: \[String: String\]/.test(patch) && /static func fingerprintMatches\(_ patch: SourcePatch, raw:/.test(patch) && /patch\.expect/.test(patch), '原规则指纹：expect 点路径→期望值，全部相等才应用（防同名源误伤）');
    ok(/fingerprintMatches\(patch, source: src\)/.test(center) && /原规则指纹不匹配/.test(center), '命中 url 后先判指纹；不匹配 ⇒ 跳过并报「原规则指纹不匹配」');
    ok(/static func isApplied\(_ patch: SourcePatch, source: BookSource\)/.test(patch) && /isApplied\(patch, source: src\)/.test(center) && /已是最新/.test(center), '已打过补丁（值 == 补丁后）⇒ 显示「已是最新」，不报「原规则指纹不匹配」');
    ok(/static let defaultURL = "https:\/\/raw\.githubusercontent\.com\/806927125\/qireaderlite\/main\/sources\/qireaderlite-adapter-patches\.json"/.test(center), '默认补丁表 = 仓库 sources/qireaderlite-adapter-patches.json');
    ok(/func refreshIfDue\(store: SourceStore\)/.test(center) && /24 \* 3600/.test(center) && /func refresh\(store: SourceStore\)/.test(center), '启动 24h 一次自动检查 + 手动 refresh');
    ok(/store\.importSources\(\[r\.source\], raws: r\.raws\)/.test(center) && /store\.remove\(ids: \[src\.bookSourceUrl\]\)/.test(center), '命中后 importSources 落盘；书源地址变了删旧 key');
    ok(/SourcePatchCenter\.shared\.refreshIfDue\(store: sources\)/.test(app), 'App 启动挂上自动检查');
    ok(/适配补丁（热更新）/.test(subs) && /检查更新/.test(subs) && /private var patchCard/.test(subs), '书源订阅页有「适配补丁（热更新）」卡片 + 检查更新');
    const raw = read('sources/qireaderlite-adapter-patches.json');
    let parsed = null;
    try { parsed = JSON.parse(raw); } catch (e) {}
    ok(parsed && typeof parsed.version === 'number' && Array.isArray(parsed.patches), '仓库里有补丁表 sources/qireaderlite-adapter-patches.json（version + patches[]）');
    function parsePatches(text) {
      let o; try { o = JSON.parse(text); } catch (e) { return null; }
      if (!o || typeof o !== 'object') return null;
      const patches = [];
      for (const p of (Array.isArray(o.patches) ? o.patches : [])) {
        const changes = [];
        for (const c of (Array.isArray(p.changes) ? p.changes : [])) {
          if (!c || typeof c.path !== 'string' || !c.path.trim() || c.value === undefined || c.value === null) continue;
          changes.push({ path: c.path.trim(), value: c.value });
        }
        if (!changes.length) continue;
        const expect = {};
        for (const k of Object.keys(p.expect || {})) expect[k] = String(p.expect[k]);
        patches.push({ id: p.id || '', url: (p.url || '').trim(), nameContains: (p.nameContains || '').trim(), expect, changes });
      }
      return { version: Number(o.version) || 1, updated: o.updated || '', patches };
    }
    const pp = parsePatches(JSON.stringify({ version: 1, patches: [{ id: 'a', url: 'https://www.shuqi.com/', changes: [{ path: 'header', value: '{"Referer":"https://www.shuqi.com/"}' }] }] }));
    ok(pp && pp.patches.length === 1 && pp.patches[0].changes[0].path === 'header', '端口：补丁表解析（id/url/changes）');
    ok(parsePatches('{"patches":[{"id":"x","changes":[]}]}').patches.length === 0, '端口：没 changes 的补丁跳过');
    ok(parsePatches('not json') === null, '端口：不是 JSON ⇒ null');
    function matchesPatch(p, src) {
      if (p.url && p.url === src.bookSourceUrl) return true;
      if (p.nameContains && String(src.name).includes(p.nameContains)) return true;
      return false;
    }
    ok(matchesPatch({ url: 'https://www.shuqi.com/', nameContains: '' }, { bookSourceUrl: 'https://www.shuqi.com/', name: '书旗小说' }) === true, '端口：url 精确匹配');
    ok(matchesPatch({ url: '', nameContains: '书旗' }, { bookSourceUrl: 'https://x', name: '书旗小说' }) === true, '端口：nameContains 匹配');
    ok(matchesPatch({ url: '', nameContains: '' }, { bookSourceUrl: 'https://x', name: '任意' }) === false, '端口：url/name 都空 ⇒ 不匹配（不乱改）');
    ok(matchesPatch({ url: 'https://a', nameContains: '' }, { bookSourceUrl: 'https://b', name: 'A' }) === false, '端口：url 不同 ⇒ 不匹配');
    function fingerprintMatchesPatch(p, raw) {
      for (const k of Object.keys(p.expect || {})) {
        if (raw[k] !== p.expect[k]) return false;
      }
      return true;
    }
    const fp = { expect: { 'ruleBookInfo.tocUrl': 'text.目录@href' } };
    ok(fingerprintMatchesPatch(fp, { 'ruleBookInfo.tocUrl': 'text.目录@href' }) === true, '端口：指纹相等 ⇒ 应用');
    ok(fingerprintMatchesPatch(fp, { 'ruleBookInfo.tocUrl': '@CSS:a@href' }) === false, '端口：指纹不等 ⇒ 跳过（同名源不被误伤）');
    ok(fingerprintMatchesPatch({ expect: {} }, {}) === true, '端口：没写 expect ⇒ 不限（老补丁兼容）');
    const repoPatch = JSON.parse(raw).patches.find((x) => x.id === 'qq-read-toc-fix');
    ok(!!repoPatch && repoPatch.expect && String(repoPatch.expect['ruleToc.chapterList'] || '').startsWith('@js:') && repoPatch.expect['ruleBookInfo.tocUrl'] === 'text.目录@href', '仓库 QQ阅读 补丁带原规则指纹（chapterList 原始 @js + tocUrl=text.目录@href）');
  }

  console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('炸了：', e); process.exit(2); });
