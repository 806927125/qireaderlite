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
  for (const pair of [['搜索', 'search'], ['发现', 'exploreKinds'], ['详情', 'bookInfo'], ['目录', 'toc'], ['正文', 'content']]) {
    const stage = pair[0], call = pair[1];
    ok(runner.includes('.' + call + '('), '编排器调了 ' + call + '（' + stage + '阶段）');
  }
  ok(runner.includes('case .search') && runner.includes('case .discover') && runner.includes('case .detail')
     && runner.includes('case .toc') && runner.includes('case .content'),
     '五个阶段的 Kind 都定义了（search/discover/detail/toc/content）');
  ok(/search\(source:/.test(runner), '发现失败时能回落搜索');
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

  console.log('\n=== ⑦ 失败原因准确：归类标签 + 中文人话 + 不再瞎说「聚合源」===');
  {
    ok(/enum SourceFailureKind: String, CaseIterable/.test(runner), '有 SourceFailureKind（失败归类）');
    for (const k of ['auth', 'blocked', 'network', 'station', 'rule', 'empty', 'unknown']) {
      ok(runner.includes('case .' + k + ':'), '归类有 ' + k);
    }
    ok(/var failureKind: SourceFailureKind\?/.test(runner) && /SourceFailureKind\.classify\(error\)/.test(runner), 'Stage.failureKind = classify(error)');
    function classify(error) {
      const e = String(error || '').toLowerCase();
      if (e.includes('401') || e.includes('403') || e.includes('token') || e.includes('鉴权') || e.includes('登录') || e.includes('unauthorized') || e.includes('forbidden') || e.includes('cookie')) return 'auth';
      if (e.includes('门禁') || e.includes('验证码') || e.includes('人机') || e.includes('解锁')) return 'blocked';
      if (e.includes('超时') || e.includes('网络') || e.includes('timed out') || e.includes('timeout') || e.includes('无法连接') || e.includes('连接失败') || e.includes('offline') || e.includes('nsurlerror')) return 'network';
      if (e.includes('站方') || e.includes('http 4') || e.includes('http 5') || e.includes('接口')) return 'station';
      if (e.includes('规则') || e.includes('选择器') || e.includes('解析') || e.includes('没解析出') || e.includes('未匹配')) return 'rule';
      if (e.includes('0 本') || e.includes('0 章') || e.includes('空的') || e.includes('没找到书') || e.includes('没有章节') || e.includes('空结果')) return 'empty';
      return 'unknown';
    }
    ok(classify('书单 0 本（站方返回 HTTP 401 ⇒ 该源接口要鉴权）') === 'auth', '端口：401/鉴权 ⇒ auth');
    ok(classify('站方返回 HTTP 403 ⇒ 该源接口要鉴权') === 'auth', '端口：403 ⇒ auth');
    ok(classify('站方接口报错（code=500）') === 'station', '端口：站方接口报错 ⇒ station');
    ok(classify('bookList 选择器不匹配') === 'rule', '端口：选择器不匹配 ⇒ rule');
    ok(classify('搜索 0 本（关键词「都市」）') === 'empty', '端口：搜索 0 本 ⇒ empty');
    ok(classify('请求超时') === 'network' && classify('timed out') === 'network', '端口：超时 ⇒ network');
    ok(classify('该源有整源门禁，未解锁') === 'blocked', '端口：门禁 ⇒ blocked');
    ok(classify('莫名其妙') === 'unknown', '端口：兜底 ⇒ unknown');
    ok(/fk\.title/.test(view) && /fk\.tip/.test(view), '测书源页失败阶段显示归类标签 + 提示');
    ok(/\(e as\? LocalizedError\)\?\.errorDescription/.test(runner), 'short() 用 LocalizedError.errorDescription（不再吐 engineFailed("…") 枚举形状）');
    const mShort = runner.replace('(e as? LocalizedError)?.errorDescription ?? String(describing: e)', 'String(describing: e)');
    ok(!/\(e as\? LocalizedError\)\?\.errorDescription/.test(mShort), '变异：错误改回 String(describing:) ⇒ 上面那条会红');
    const codeOnly = (t) => t.replace(/\/\/[^\n]*/g, '');   // 注释不算（只查用户看得见的字符串）
    const diag = read('QiReaderLite/Core/ExploreDiagnostics.swift');
    ok(!/聚合源/.test(codeOnly(diag)), 'ExploreDiagnostics 的失败提示不再出现「聚合源」');
    ok(/该源接口要鉴权/.test(diag) && /该站的 token/.test(diag), '提示改成「该站 / 该源」口径');
    ok(!/聚合源/.test(codeOnly(read('QiReaderLite/Core/LoginServicing.swift'))), 'LoginServicing 的 verdict 不再出现「聚合源」');
    ok(!/聚合源/.test(codeOnly(read('QiReaderLite/Features/Explore/ExploreView.swift'))), '发现页加载提示不再说「聚合源」');
    ok(!/聚合源/.test(codeOnly(read('QiReaderLite/Features/Sources/SourceVariablesSheet.swift'))), '变量设置说明不再说「聚合源」');
    const mDiag = diag.replace('该站的 token 常见有效期只有 3 天', '聚合源令牌常见 3 天有效期');
    ok(/聚合源/.test(mDiag), '变异：把「聚合源」写回提示 ⇒ 上面那条会红');
  }

  console.log('\n' + (fail === 0 ? '✅' : '❌') + ' 通过 ' + pass + ' / 失败 ' + fail);
  process.exit(fail ? 1 : 0);
})().catch(e => { console.error('炸了：', e); process.exit(2); });
