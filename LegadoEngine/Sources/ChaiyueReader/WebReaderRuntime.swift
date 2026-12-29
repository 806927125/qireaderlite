#if os(iOS)
// ⭐⭐⭐⭐⭐ **自柴阅 App/Sources/Media/Comic 搬运的网页阅读运行时**（柴阅阅读器整包 vendor）⭐⭐⭐⭐⭐
//
// ⚠️ **许可**：柴阅（github.com/Lincb522/Chaiyue）= **GPL-3.0** ⇒ 本文件是柴阅源码 ⭐⭐⭐
//
// ⚠️⚠️ **与上游的 diff**（**2026-12-13 新增** ⇒ 去掉下面这些才能回到柴阅原样）⭐⭐⭐
//   ① **「命令去处的精确偏移是真相，量出来的页首是派生」**（用户「重进回到第一页」的真根因）⭐⭐⭐
//      · 开书时字体还没到 ⇒ `pageOf` 用替身字体量会**偏早一页**
//        ⇒ 若按量出来的页首记进度 ⇒ 重进就**倒退** ⭐⭐⭐
//      · `pinSpot(offset)`：把**命令去处**的精确偏移钉成真相
//        ⇒ 字体到达重排后 anchor 仍回到这里 ⭐⭐⭐
//      （原则搬自参考项目 Yuedu-reader：偏移是真相、页码是派生）⭐⭐⭐
//   ② **网页主题划词（与普通主题同一套选中）**（2026-12-24 起；build 1054 改「原生菜单 + 手柄」）⭐⭐⭐
//      · baseCSS 关掉原生 `-webkit-user-select`（否则长按弹 WebKit 系统菜单：拷贝/查询/翻译）
//      · `R.selectWord` 自己做选区：Range + 自绘高亮层 `#pickhl`（range.getClientRects 的矩形；同普通主题 tint 0xE0A100）
//        + 两个可拖手柄 `#pickhl b`（拖端点扩选/缩选）
//      · 菜单**不在页内画**：选区（text / chapter / offset / length / 矩形）`post('selection', …)` 给原生
//        ⇒ 原生 `WebSelectionMenu`（UIEditMenuInteraction）+ `TextSelectionMenu` = **跟普通主题同一个 UIMenu**
//      · 长按检测也在 JS（`lpTimer` 420ms）⇒ 不依赖原生卷页手势，**所有翻页模式**都能划词 ⭐⭐⭐
//   ②b **上滑返回/合书冻结正文**（build 1055）：`R.freeze(true)` ⇒ relayout / flush / setChapters / configure 全排队
//      ⇒ 退场途中字体/图片异步到位也不重排（文字/页码固定不动）⭐⭐⭐
//   ②c **页首偏移校正**（build 1057）：可见页首若量到上一页（半行空隙吸附）⇒ 用 firstOffsetOfPage 二分校正
//      （本页第一个字的稳定偏移）⇒ 退出第 N 页重进还是第 N 页 ⭐⭐⭐
//   ②d **页码锚**（build 1061 · 2026-12-29 用户：「参照物可以改成左下角的页码啊，退出记住第几章第几页」）：
//      · report 把左下角页码（与页脚 context() 同口径）随 position 报给原生
//      · 宿主的 focus.page ⇒ apply/pendingFocus → rebuild → goTo(…, page) 直接翻到第 page 页（不再靠偏移反推）
//      · spot.page 钉住 ⇒ 字体 / 图片到位重排（rebuild(anchor)）仍回这一页；用户自己翻页后 remember() 释放 ⭐⭐⭐
//   ③ **汉字注音**（2026-12-27 · build 1033）：基础样式里加 `.qr-py` 两条 ——
//      span 相对定位 + `::before { content: attr(data-py) }` 把拼音画在字上方
//      ⚠️ 拼音是**CSS 生成内容** ⇒ 不进 textContent ⇒ 偏移/划词/复制不受影响 ⭐（这里**不要**改成 <ruby>）
import Foundation

/// 网页模式的页面骨架与分页运行时。
///
/// 翻页模式：`#viewport` 铺满整页。覆盖和平移时它是横向滚动容器（按页吸附）；仿真时由原生把整页截图卷过去，网页自己不滚动。
/// 上一章、本章、下一章各是一个 `.chapter`，按 CSS 多栏分页后并排放在 `#track` 上，跨章翻页与章内翻页一样连续；
/// 当前章另带 `id="chapter"`。段落带 `data-o`（章内稳定偏移）与 `data-len`，进度、书签、朗读按稳定偏移与原生模式互通。
enum WebReaderRuntime {
    /// 页面骨架。主题样式表在基础样式之后，基础样式全部用 `:where()` 包住（特异度为 0），主题随便写都盖得过
    static func shell(css: String, js: String, html: String, fontFaces: String) -> String {
        let safeCSS = css.replacingOccurrences(of: "</style", with: "<\\/style", options: .caseInsensitive)
        let safeJS = js.replacingOccurrences(of: "</script", with: "<\\/script", options: .caseInsensitive)
        return """
        <!doctype html>
        <html lang="zh-Hans">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no, viewport-fit=cover">
        <meta name="color-scheme" content="light dark">
        <style id="font-faces">\(fontFaces)</style>
        <style>\(baseCSS)</style>
        <style id="theme-style">\(safeCSS)</style>
        <style>\(typographyCSS)</style>
        </head>
        <body>
        <div class="page" id="page">
          <div id="decor">\(html)</div>
          <div class="header" id="header"><span class="left"></span><span class="center"></span><span class="right"></span></div>
          <div id="viewport"><div id="track"><div id="snaps"></div></div></div>
          <div class="footer" id="footer"><span class="left"></span><span class="center"></span><span class="right"></span></div>
        </div>
        <script>\(runtimeJS)</script>
        <script>
        \(safeJS)
        </script>
        <script>window.reader.__boot();</script>
        </body>
        </html>
        """
    }

    /// 排在主题样式表之后：正文的字体、字号、行高始终跟排版面板走（章名等装饰仍可用主题字体）
    /// 排在主题之后，正文排版跟阅读器走。标点挤压、避头尾、中西文间距只作用在段落上，章名留给主题
    static let typographyCSS = """
    .chapter { font-family: var(--reader-font) !important; font-size: var(--reader-font-size) !important; line-height: var(--reader-line-height) !important; }
    .chapter p {
      font-family: inherit !important; line-height: inherit !important;
      line-break: strict; overflow-wrap: break-word;
      text-spacing-trim: space-all;
      text-autospace: ideograph-alpha ideograph-numeric;
    }
    """

    static let baseCSS = """
    :root { --progress: 0; --chapter-progress: 0; --battery: 1; --safe-top: 47px; --safe-bottom: 34px; }
    :where(html, body) {
      margin: 0; padding: 0; height: 100%; overflow: hidden;
      -webkit-text-size-adjust: 100%; -webkit-tap-highlight-color: transparent;
      -webkit-touch-callout: none;
      /* 【改造·新增】网页主题划词（build 1054）：关掉原生长按选区 ⇒ 不弹系统菜单（菜单由原生弹，同普通主题） */
      -webkit-user-select: none; user-select: none;
    }
    :where(body) {
      font-family: var(--reader-font); font-size: var(--reader-font-size);
      line-height: var(--reader-line-height); color: var(--reader-ink); background-color: var(--reader-paper);
    }
    /* 【改造·新增】网页主题划词高亮 + 手柄（build 975 起；build 1054 = 与普通主题同一套选中）：
       原生 user-select 关掉 ⇒ 不弹 WebKit 系统菜单；高亮/手柄自绘（颜色 = 普通主题 TextSelection 的 tint 0xE0A100）；
       菜单交给原生 UIEditMenuInteraction（与普通主题同一个 UIMenu）⇒ 页内不再画 #pickmenu ⭐⭐⭐ */
    #pickhl { position: fixed; inset: 0; z-index: 29; pointer-events: none; display: none; }
    #pickhl i { position: absolute; background: rgba(224, 161, 0, 0.28); border-radius: 2px; }
    /* 起点 / 终点手柄：2pt 竖线 + 圆钮（圆钮起点在上、终点在下，跟系统一致）；::before 扩大可点区域 */
    #pickhl b { position: absolute; display: none; width: 2px; background: rgb(224, 161, 0); border-radius: 1px;
      pointer-events: auto; touch-action: none; }
    #pickhl b::before { content: ''; position: absolute; left: -18px; right: -18px; top: -20px; bottom: -20px; }
    #pickhl b::after { content: ''; position: absolute; left: -5px; width: 12px; height: 12px; border-radius: 50%;
      background: rgb(224, 161, 0); box-shadow: 0 1px 3px rgba(0, 0, 0, .28); }
    #pickhl b.l::after { top: -12px; }
    #pickhl b.r::after { bottom: -12px; }
    :where(.page) {
      position: fixed; inset: 0; overflow: hidden; box-sizing: border-box;
      padding: 30px 26px 25px; background-color: var(--reader-paper); color: inherit;
      background-size: cover; background-position: center;
    }
    :where(#decor) { position: absolute; inset: 0; pointer-events: none; }
    #viewport { position: absolute; inset: 0; overflow: hidden; scrollbar-width: none; overscroll-behavior: contain; }
    #viewport::-webkit-scrollbar { display: none; }
    #viewport { --progress: 0; --chapter-progress: 0; --battery: 1; will-change: scroll-position; }
    .paged #viewport { overflow-x: scroll; overflow-y: hidden; scroll-snap-type: x mandatory; }
    /* 仿真由盖在上面的系统卷页负责。挡住手指把正文拖走，选字和页码条仍可点；程序里改 scrollLeft 不受影响 */
    .curl.paged #viewport { overflow: hidden; scroll-snap-type: none; }
    /* 水波同理：翻页动画由原生盖在上面放，正文不被手指拖走 */
    .wave.paged #viewport { overflow: hidden; scroll-snap-type: none; }
    /* 覆盖与「无」：正文不许被手指拖走。覆盖由原生把整个网页滑进来；无是直接跳 */
    .cover.paged #viewport { overflow: hidden; scroll-snap-type: none; }
    .still.paged #viewport { overflow: hidden; scroll-snap-type: none; }
    /* 错位（横条水波）：正文不许被手指拖走，18 条横带由原生覆盖层画 */
    .stagger.paged #viewport { overflow: hidden; scroll-snap-type: none; }
    .scroll-mode #viewport { overflow-x: hidden; overflow-y: auto; }
    .static #viewport { overflow: hidden; }
    #track { position: relative; min-height: 100%; }
    .paged #track { height: 100%; }
    #snaps { position: absolute; top: 0; left: 0; width: 0; height: 1px; pointer-events: none; }
    #snaps > i { position: absolute; top: 0; width: 1px; height: 1px; scroll-snap-align: start; scroll-snap-stop: always; }
    :where(.chapter) { box-sizing: border-box; }
    :where(.chapter p) {
      margin: 0 0 var(--reader-para); text-indent: var(--reader-indent); text-align: var(--reader-align);
      letter-spacing: var(--reader-kern); white-space: pre-wrap; line-break: strict; overflow-wrap: break-word;
      text-spacing-trim: space-all; orphans: 1; widows: 1;
    }
    :where(.chap-head) { break-inside: avoid; margin-bottom: 34px; }
    :where(.chap-no) {
      font-size: .68em; letter-spacing: .15em; color: var(--reader-secondary); margin: 11px 0 10px; line-height: 1.3;
    }
    :where(.chap-title) { font-size: 1.4em; font-weight: 700; letter-spacing: 1.5px; margin: 0; line-height: 1.35; }
    :where(.chapter figure) { margin: 0 0 var(--reader-para); text-align: center; break-inside: avoid; }
    :where(.chapter figure img) { max-width: 100%; max-height: calc(var(--reader-page-height) - 8px); object-fit: contain; }
    /* ⭐ build 1054：行内小图**固定 1em 宽**（一个稳定字符位）⇒ 图片加载完成不再撑宽行/不触发重排 */
    :where(.chapter img.inline) { height: 1em; width: 1em; object-fit: contain; vertical-align: -.12em; }
    /* 【build930】段评总开关关闭：段评卡片 figure 高度收零（data-o 仍在，偏移换算不动）；行内段评小图宽高收零 */
    .chapter figure.cmt-off { height: 0; margin: 0; overflow: hidden; }
    .chapter img.inline.cmt-hide { width: 0; height: 0; vertical-align: 0; }
    :where(.comment) {
      display: inline-block; min-width: 1.2em; padding: 0 .4em; margin-left: .3em; border-radius: .8em;
      font-size: .62em; line-height: 1.6; text-indent: 0; vertical-align: .2em; text-align: center;
      color: var(--reader-secondary); border: 1px solid currentColor;
    }
    /* ⭐ 轻阅加的（build 1033 · 汉字注音）：span 相对定位 + ::before 把拼音画在字上方 —— 生成内容，不进文字 */
    .qr-py { position: relative; }
    .qr-py::before {
      content: attr(data-py); position: absolute; left: 50%; bottom: 100%; transform: translateX(-50%);
      font-size: .46em; line-height: 1; letter-spacing: 0; white-space: nowrap;
      pointer-events: none; -webkit-user-select: none; user-select: none; opacity: .62;
    }
    :where(.header, .footer) {
      position: absolute; display: flex; justify-content: space-between; align-items: center;
      font-size: 11px; line-height: 14px; letter-spacing: .5px; color: var(--reader-secondary);
      white-space: nowrap; pointer-events: none; font-family: -apple-system, "PingFang SC", sans-serif;
    }
    :where(.header, .footer) > .center { position: absolute; left: 50%; transform: translateX(-50%); }
    :where(.header, .footer) > span { overflow: hidden; text-overflow: ellipsis; max-width: 60%; }
    :where(.placeholder) {
      display: flex; flex-direction: column; align-items: center; justify-content: center; gap: 14px;
      height: var(--reader-page-height); text-align: center; color: var(--reader-secondary); font-size: 15px;
    }
    :where(.placeholder) b { font-size: 20px; color: var(--reader-ink); font-weight: 600; }
    :where(.placeholder) button {
      font: inherit; color: var(--reader-ink); background: rgba(127,127,127,.14); border: 0;
      border-radius: 20px; padding: 9px 26px;
    }
    :where(.chap-end) { padding: 3em 0 40vh; text-align: center; font-size: 13px; color: var(--reader-secondary); text-indent: 0; }
    .paged .chap-end { display: none; }
    :where([data-scrub]) { container-type: inline-size; }
    :where([data-scrub-ticks]) { position: absolute; inset: 0; pointer-events: none; }
    :where([data-scrub-ticks] > i) { position: absolute; top: 50%; left: calc(var(--k) * 100%); }
    #scrub-hit { position: absolute; z-index: 5; touch-action: none; -webkit-user-select: none; user-select: none; background: rgba(0,0,0,.002); will-change: transform; }
    #scrub-hit[hidden] { display: none; }
    :where(#scrub-tip) {
      position: absolute; z-index: 6; box-sizing: border-box; width: min(232px, 70vw); padding: 9px 12px 10px;
      border-radius: 14px; background: var(--reader-paper); color: var(--reader-ink);
      box-shadow: 0 8px 28px rgba(0,0,0,.18), 0 0 0 .5px rgba(0,0,0,.1);
      font: 12px/1.5 -apple-system, "PingFang SC", sans-serif; text-indent: 0; pointer-events: none;
      opacity: 0; transform: translate(-50%, 8px) scale(.96); transform-origin: 50% 100%;
      transition: opacity .16s, transform .22s cubic-bezier(.3, 1.3, .5, 1);
    }
    :where(#scrub-tip) b { display: block; font-size: 13px; font-weight: 600; margin-bottom: 2px; font-variant-numeric: tabular-nums; }
    :where(#scrub-tip) span {
      display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; color: var(--reader-secondary);
    }
    .scrubbing #scrub-tip { opacity: 1; transform: translate(-50%, 0) scale(1); }
    ::highlight(speak) { background-color: var(--reader-mark); }
    """

    /// 分页运行时：`window.reader` 由原生调用，`webkit.messageHandlers.reader` 回传事件
    static let runtimeJS = #"""
    (function () {
      'use strict';
      const post = (type, data) => {
        try { webkit.messageHandlers.reader.postMessage(Object.assign({ type: type }, data || {})); } catch (e) {}
      };
      window.__reportError = e => post('error', { message: String(e && e.message || e) + (e && e.line ? '（第 ' + e.line + ' 行）' : '') });
      window.addEventListener('error', e => post('error', { message: (e.message || '脚本错误') + (e.lineno ? '（第 ' + e.lineno + ' 行）' : '') }));
      console.log = function () { post('log', { message: Array.prototype.map.call(arguments, String).join(' ') }); };
      console.error = console.warn = console.log;

      const R = window.reader = {};
      const $ = id => document.getElementById(id);
      /// 停在章末的稳定偏移（原生按「超过章长」处理）
      const END = 1 << 30;
      let page, viewport, track, snaps, headerEl, footerEl, fontStyle, decorEl;
      let cfg = { mode: 'page', turn: 'slide', safeTop: 47, safeBottom: 34, menu: false, tapBoth: false, interactive: true, tapLeft: 'previous', tapCenter: 'menu', tapRight: 'next', vars: {} };
      /// 仿真翻页截下一页时为 true：滚动只为截图，不上报阅读位置，也不改当前章
      let quiet = false;
      /// 仍有效的截图代号。作废后，晚到的 arm / hold / jump 不准再把正文拖走
      let minShot = 0, shotToken = 0;
      /// 用户真正在读的位置。截图滚到邻页时 cur 不变，重排也回到这里，避免章节乱跳
      let spot = null;
      /// 定位失败时用来取消过期的重试
      let pin = 0;
      /// 按章序排列：{ index, key, meta, el, start（首页在轨道上的页号）, count, fromEnd（占位页是从后一章翻回来的） }
      let chapters = [];
      let cur = null;
      let W = 1, H = 1, padL = 0, padR = 0, textTop = 0, textBottom = 0, total = 1, shown = -1, shownCh = null;
      /// 手指按着或滚动没停时不动排版，新内容与重排排队到停稳后
      let touching = false, scrolling = false, scrollTimer = 0, queued = null, dirty = false;
      /// ⭐ build 1055：上滑返回/合书期间冻结正文（重排 / 推章 / 配置 全排队，解冻后补上）
      let frozen = false, frozenCfg = null;
      let reportTimer = 0;
      /// 定位目标那一章还是占位页时先记住偏移，等正文到了再定位过去
      let pendingFocus = null;

      const hook = name => typeof window[name] === 'function' ? window[name] : null;
      const call = (fn, args) => { try { return fn.apply(null, args); } catch (e) { window.__reportError(e); return null; } };
      const paged = () => cfg.mode !== 'scroll';
      const busy = () => touching || scrolling;
      const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v));

      // MARK: 布局

      function measure() {
        const cs = getComputedStyle(page);
        const num = v => parseFloat(v) || 0;
        const top = Math.max(cfg.safeTop, 24), bottom = Math.max(cfg.safeBottom, 12);
        padL = num(cs.paddingLeft);
        padR = num(cs.paddingRight);
        headerEl.style.top = top + 'px';
        footerEl.style.bottom = (bottom + 1) + 'px';
        [headerEl, footerEl].forEach(el => { el.style.left = padL + 'px'; el.style.right = padR + 'px'; });
        textTop = top + num(cs.paddingTop);
        textBottom = bottom + 15 + num(cs.paddingBottom) - 4;
        page.style.setProperty('--safe-top', top + 'px');
        page.style.setProperty('--safe-bottom', bottom + 'px');
        page.style.setProperty('--text-top', textTop + 'px');
        page.style.setProperty('--text-bottom', textBottom + 'px');
        W = Math.max(1, Math.round(page.clientWidth));
        H = Math.max(1, Math.round(page.clientHeight - textTop - textBottom));
        document.documentElement.style.setProperty('--reader-page-height', H + 'px');
        page.classList.toggle('paged', paged());
        page.classList.toggle('scroll-mode', !paged());
        page.classList.toggle('static', !cfg.interactive);
        page.classList.toggle('curl', paged() && cfg.turn === 'curl');
        page.classList.toggle('wave', paged() && cfg.turn === 'wave');
        page.classList.toggle('cover', paged() && cfg.turn === 'cover');
        page.classList.toggle('still', paged() && cfg.turn === 'none');
        page.classList.toggle('stagger', paged() && cfg.turn === 'stagger');
        viewport.style.top = paged() ? '0' : textTop + 'px';
        viewport.style.bottom = paged() ? '0' : textBottom + 'px';
      }

      function layout() {
        measure();
        if (!paged()) {
          chapters.forEach(ch => {
            ch.el.style.cssText = ch === cur ? 'position:relative;padding:0 ' + padR + 'px 0 ' + padL + 'px' : 'display:none';
            ch.start = 0;
            ch.count = 1;
          });
          total = 1;
          track.style.width = '';
          snaps.innerHTML = '';
          placeScrub();
          return;
        }
        const gap = padL + padR, colW = Math.max(1, W - gap);
        let start = 0;
        chapters.forEach(ch => {
          ch.el.style.cssText = 'position:absolute;top:' + textTop + 'px;left:' + (start * W + padL) + 'px;width:' + colW
            + 'px;height:' + H + 'px;column-width:' + colW + 'px;column-gap:' + gap + 'px;column-fill:auto';
          ch.start = start;
          // 多栏宽度理论值是整数页。floor 比 round 稳，差一两个像素不会多出一页、把章界挤歪
          ch.count = ch.meta.placeholder ? 1 : Math.max(1, Math.floor((ch.el.scrollWidth + gap) / W + 0.02));
          start += ch.count;
        });
        total = Math.max(1, start);
        track.style.width = total * W + 'px';
        let marks = '';
        for (let i = 0; i < total; i++) marks += '<i style="left:' + i * W + 'px"></i>';
        snaps.innerHTML = marks;
        placeScrub();
      }

      let scrubBoxKey = '';
      function publishScrubBox() {
        if (!scrubHit) return;
        const hidden = !!scrubHit.hidden;
        const box = hidden ? 'x' : [scrubHit.style.left, scrubHit.style.top, scrubHit.style.width, scrubHit.style.height].join(',');
        if (box === scrubBoxKey) return;
        scrubBoxKey = box;
        post('scrubbox', hidden ? { hidden: true } : {
          x: parseFloat(scrubHit.style.left) || 0, y: parseFloat(scrubHit.style.top) || 0,
          w: parseFloat(scrubHit.style.width) || 0, h: parseFloat(scrubHit.style.height) || 0, hidden: false
        });
      }

      const pageNow = () => paged() ? clamp(Math.round(viewport.scrollLeft / W), 0, total - 1) : 0;

      function locate(g) {
        for (const ch of chapters) if (g < ch.start + ch.count) return ch;
        return chapters[chapters.length - 1] || null;
      }

      function setCurrent(ch) {
        if (!ch || ch === cur) return;
        if (cur && ch.meta.placeholder) ch.fromEnd = ch.index < cur.index;
        if (pendingFocus && pendingFocus.chapter !== ch.index) pendingFocus = null;
        if (cur) cur.el.removeAttribute('id');
        cur = ch;
        ch.el.id = 'chapter';
      }

      /// commit 为 false 时只挪滚动（截图），不改当前章
      function scrollToPage(g, smooth, commit) {
        g = clamp(g, 0, Math.max(0, total - 1));
        if (smooth) {
          viewport.scrollTo({ left: g * W, behavior: 'smooth' });
          return;
        }
        viewport.scrollLeft = g * W;
        if (commit !== false) {
          setCurrent(locate(g));
          remember();
        }
      }

      // MARK: 偏移

      const blocks = ch => ch.el.querySelectorAll('[data-o]');

      /// 稳定偏移 → 文本里的点 {node, offset}
      function point(ch, offset) {
        let target = null;
        for (const el of blocks(ch)) { if (+el.dataset.o <= offset) target = el; else break; }
        if (!target) return null;
        let remain = Math.min(offset - +target.dataset.o, +target.dataset.len);
        const walker = document.createTreeWalker(target, NodeFilter.SHOW_TEXT | NodeFilter.SHOW_ELEMENT);
        let node, last = null;
        while ((node = walker.nextNode())) {
          if (node.nodeType === 1) {
            if (node.classList.contains('comment')) break;
            if (node.tagName === 'IMG') { if (remain < 1) return { node: node, img: true }; remain -= 1; }
            continue;
          }
          if (node.parentElement.closest('.comment')) break;
          last = node;
          if (remain < node.length) return { node: node, offset: remain };
          remain -= node.length;
        }
        if (last) return { node: last, offset: last.length };
        return { node: target, el: true };
      }

      function rectOf(ch, offset) {
        const p = point(ch, offset);
        if (!p) return null;
        if (p.img || p.el) return p.node.getClientRects()[0] || p.node.getBoundingClientRect();
        const r = document.createRange();
        r.setStart(p.node, p.offset);
        r.setEnd(p.node, Math.min(p.node.length, p.offset + 1));
        const rects = r.getClientRects();
        return rects[0] || r.getBoundingClientRect();
      }

      /// 文本里的点 → 稳定偏移
      function offsetAt(node, inner) {
        const el = (node.nodeType === 1 ? node : node.parentElement).closest('[data-o]');
        if (!el) return null;
        const r = document.createRange();
        r.setStart(el, 0);
        try { r.setEnd(node, inner); } catch (e) { return +el.dataset.o; }
        const images = r.cloneContents().querySelectorAll('img.inline').length;
        return +el.dataset.o + Math.min(+el.dataset.len, r.toString().length + images);
      }

      function caret(ch, cx, cy) {
        const range = document.caretRangeFromPoint(cx, cy);
        if (!range || !ch.el.contains(range.startContainer)) return null;
        return offsetAt(range.startContainer, range.startOffset);
      }

      /// 正文区在屏幕上的范围
      function textRect() {
        if (!paged()) return viewport.getBoundingClientRect();
        return { left: padL, right: W - padR, top: textTop, bottom: textTop + H };
      }

      /// 屏幕上能看到的稳定偏移范围
      function visibleRange(ch) {
        if (ch.meta.placeholder) return ch.fromEnd ? [END, END + 1] : [0, 1];
        const v = textRect();
        let first = null, lastEl = null;
        for (const el of blocks(ch)) {
          const rects = el.getClientRects();
          for (const r of rects) {
            if (r.right > v.left + 1 && r.left < v.right - 1 && r.bottom > v.top + 1 && r.top < v.bottom - 1) {
              if (!first) first = { el: el, r: r };
              lastEl = { el: el, r: r };
            }
          }
          if (first && rects.length && (paged() ? rects[0].left > v.right : rects[0].top > v.bottom)) break;
        }
        if (!first) return null;
        const fr = first.r;
        // ⭐ build 1057（2026-12-28 用户：「退出明明是第五页，重进就变成第 4 页了」）：
        //   页首取字用行高的一半（以前 +6 可能落在半行空隙里 ⇒ caretRangeFromPoint 吸到上一栏行尾
        //   ⇒ 存下来的页首偏移其实是上一页的最后一个字 ⇒ 重进 pageOf 把它算回上一页）
        const lhRaw = parseFloat(getComputedStyle(first.el).lineHeight);
        const dy = (lhRaw > 8 && lhRaw < 90) ? Math.round(lhRaw * 0.55) : 6;
        let start = caret(ch, Math.max(fr.left, v.left) + 2, Math.max(fr.top, v.top) + dy);
        if (start == null || start < +first.el.dataset.o) start = +first.el.dataset.o;
        const lr = lastEl.r;
        let end = caret(ch, Math.min(lr.right, v.right) - 2, Math.min(lr.bottom, v.bottom) - 6);
        if (end == null || end < start) end = +lastEl.el.dataset.o + +lastEl.el.dataset.len;
        // ⭐ 双保险：量出来的页首如果不在当前页（落回上一页）⇒ 用「本页第一个字的稳定偏移」校正
        if (paged() && !ch.meta.placeholder) {
          const local = pageNow() - ch.start;
          const pg = pageOf(ch, start);
          if (pg == null || pg !== local) {
            const exact = firstOffsetOfPage(ch, local);
            if (exact != null) start = Math.min(exact, Math.max(0, end - 1));
          }
        }
        return [start, Math.max(start + 1, end)];
      }

      /// 某一页（本章第 local 页）的**第一个字的稳定偏移**：按「char 落在哪一栏」二分找第一个落在本页的偏移。
      /// ⚠️ 存进度 / 恢复页用它 ⇒ 退出第 N 页重进就是第 N 页（不再差一页）⭐⭐⭐
      function firstOffsetOfPage(ch, local) {
        if (!paged() || !ch || ch.meta.placeholder) return null;
        const len = ch.meta.length || 0;
        if (len <= 0) return null;
        const colOf = function (o) {
          const r = rectOf(ch, o);
          if (!r || (!r.width && !r.height)) return null;
          return Math.floor((r.left + viewport.scrollLeft - padL + 1) / W) - ch.start;
        };
        let lo = 0, hi = len - 1, ans = null;
        while (lo <= hi) {
          const mid = (lo + hi) >> 1;
          const c = colOf(mid);
          if (c == null) { hi = mid - 1; continue; }
          if (c >= local) { ans = mid; hi = mid - 1; } else lo = mid + 1;
        }
        return ans;
      }

      /// 翻页模式：偏移在本章第几页；滚动模式：偏移离顶部的距离。这一帧量不到字时返回 null，调用方不许当成第 0 页
      function pageOf(ch, offset) {
        const r = rectOf(ch, offset);
        if (!r || (!r.width && !r.height)) return null;
        if (!paged()) return r.top - viewport.getBoundingClientRect().top + viewport.scrollTop;
        const g = Math.floor((r.left + viewport.scrollLeft - padL + 1) / W);
        return clamp(g - ch.start, 0, ch.count - 1);
      }

      /// 字体还没排出来时晚一帧再定位。截图进行中先等它结束，不把这次定位丢掉，也不许滚掉正在截的那一页
      function laterGo(token, ch, offset, localHint, tries, waits, page) {
        requestAnimationFrame(() => {
          if (token !== pin || cur !== ch) return;
          if (quiet) {
            if (waits > 90) { dirty = true; return; }
            laterGo(token, ch, offset, localHint, tries, waits + 1, page);
            return;
          }
          goTo(ch, offset, localHint, tries + 1, page);
        });
      }

      /// `page`（1 起）= 宿主记下的**左下角页码**（网页主题退出时记的「第几页」）⇒ 直接翻到这一页；
      /// 不再靠偏移反推页号（量出来的页首可能偏早一页 ⇒ 差一页）⭐⭐⭐ build 1061
      function goTo(ch, offset, localHint, tries, page) {
        if (!ch || quiet) return;
        tries = tries || 0;
        const token = ++pin;
        const length = ch.meta.length || 0;
        const atEnd = !ch.meta.placeholder && length > 0 && offset >= length;
        if (!paged()) {
          if (ch.meta.placeholder || offset <= 0) viewport.scrollTop = 0;
          else if (atEnd) viewport.scrollTop = viewport.scrollHeight;
          else {
            const y = pageOf(ch, offset);
            if (y == null) {
              if (tries < 8) laterGo(token, ch, offset, localHint, tries, 0, page);
              return;
            }
            viewport.scrollTop = Math.max(0, y - 4);
          }
          if (ch.meta.placeholder) remember(); else pinSpot(offset);
          return;
        }
        let local = 0;
        // ⭐ build 1061：有页码 ⇒ 直接翻到第 page 页（local = page - 1）；不知道页码才退回偏移 / 提示
        if (page > 0 && !ch.meta.placeholder) local = clamp(page - 1, 0, Math.max(0, ch.count - 1));
        else if (atEnd) local = ch.count - 1;
        else if (!ch.meta.placeholder && offset > 0) {
          const measured = pageOf(ch, offset);
          if (measured == null) {
            const hint = localHint != null ? localHint : (spot && spot.chapter === ch.index ? spot.local : null);
            if (hint == null && tries < 8) { laterGo(token, ch, offset, localHint, tries, 0, page); return; }
            local = hint == null ? 0 : clamp(hint, 0, ch.count - 1);
          } else local = measured;
        }
        scrollToPage(ch.start + local, false, true);
        // ⭐⭐⭐ 命令去处的精确偏移是真相：开书时字体还没到，pageOf 用替身字体量会偏早一页，
        //   若按量出来的页首记进度 ⇒ 重进倒退。钉住命令偏移，字体到达重排后 anchor 仍回到这里 ⭐⭐⭐
        if (!ch.meta.placeholder) pinSpot(offset);
        // ⭐ build 1061：命令页码也钉进 spot ⇒ 字体 / 图片到位重排（rebuild(anchor)）仍回到这一页
        //   ⚠️ 存 1 起的 page（不是 0 起的 local）⇒ 与 goTo 的「page > 0 ⇒ local = page - 1」同一口径
        if (page > 0 && spot && !ch.meta.placeholder) spot.page = local + 1;
      }

      /// 把「命令去处的精确偏移」钉成真相（goTo 用）。视图摆好后即使量出来的页首偏早，也不许盖掉它
      function pinSpot(offset) {
        if (!cur) return;
        const len = cur.meta.length || 0;
        const off = offset >= len && len > 0 ? END : Math.max(0, offset);
        spot = { chapter: cur.index, offset: off, local: clamp(pageNow() - cur.start, 0, Math.max(0, cur.count - 1)) };
        spot.top = viewport.scrollTop; spot.left = viewport.scrollLeft;
      }

      /// 记下用户正在读的章和页。截图滚动、量不到字时不覆盖
      function remember() {
        if (quiet || !cur) return;
        // ⭐⭐⭐ 视图自上次记下后没动过 ⇒ 别重新量（2026-12-13 「滑到18页重进16页再重进12页」）：
        //   goTo 刚把命令偏移钉成 spot，或字体/主题到达让文字在同一滚动位置下重排 ⇒
        //   此刻量出来的可见页首已经偏早，重新量会把真相盖掉 ⇒ 每开一次书往前棘轮一屏 ⭐⭐⭐
        if (spot && spot.chapter === cur.index && spot.top === viewport.scrollTop && spot.left === viewport.scrollLeft) return;
        if (cur.meta.placeholder) {
          spot = { chapter: cur.index, offset: cur.fromEnd ? END : 0, local: 0 };
          spot.top = viewport.scrollTop; spot.left = viewport.scrollLeft;
          return;
        }
        const r = visibleRange(cur);
        if (!r) return;
        spot = { chapter: cur.index, offset: r[0], local: clamp(pageNow() - cur.start, 0, Math.max(0, cur.count - 1)) };
        // ⭐ 记下当时的滚动坐标：重排后视图没动过 ⇒ 记下的偏移才是真相（见 anchor）
        spot.top = viewport.scrollTop; spot.left = viewport.scrollLeft;
      }

      /// 当前看到的位置，重排后据此回到原处。截图时屏幕上是邻页，必须用记下的位置
      function anchor() {
        if ((quiet || !cur) && spot) return spot;
        if (!cur) return null;
        // ⭐⭐⭐ **视图自上次 remember 后没动过 ⇒ 用记下的偏移，别重新量**（2026-12-13 「滑到18页重进16页再重进12页」）：
        //   字体/主题异步到达 ⇒ 文字在**同一个滚动位置**下面重排 ⇒ 此刻量出来的可见偏移已经漂移
        //   （字变大 ⇒ 同 scrollTop 看到的是更早的文字）⇒ 按量出来的走 ⇒ 每开一次书往前棘轮一屏 ⭐⭐⭐
        //   用户真滚过 ⇒ scrollTop/Left 变了 ⇒ 照常重量，前进/回读不受影响 ⭐⭐⭐
        if (spot && spot.chapter === cur.index && spot.top === viewport.scrollTop && spot.left === viewport.scrollLeft) return spot;
        const r = visibleRange(cur);
        if (!r) return (spot && spot.chapter === cur.index) ? spot : { chapter: cur.index, offset: 0, local: 0 };
        const local = paged() ? clamp(pageNow() - cur.start, 0, Math.max(0, cur.count - 1)) : 0;
        return { chapter: cur.index, offset: r[0], local: local };
      }

      function rebuild(a) {
        const ch = (a && chapters.find(c => c.index === a.chapter)) || (chapters.includes(cur) ? cur : null) || chapters[0] || null;
        if (cur && cur !== ch) cur.el.removeAttribute('id');
        cur = ch;
        if (ch) ch.el.id = 'chapter';
        layout();
        if (ch) goTo(ch, a && a.chapter === ch.index ? a.offset : 0, a && a.chapter === ch.index ? a.local : null, 0, a && a.chapter === ch.index ? a.page : 0);
        shown = -1;
        report();
        // 版式或图片变了，通知原生把盖住的那一页重新截一次。页号没变时 pages 不会再发
        if (cfg.turn === 'curl') post('repaint');
      }

      let relayoutTimer = 0;
      function relayout() {
        clearTimeout(relayoutTimer);
        relayoutTimer = setTimeout(() => {
          if (frozen || busy() || quiet) { dirty = true; return; }
          clearPick();               // 【改造·新增】重排后 Range 会失效 ⇒ 收掉划词（报 inactive ⇒ 原生收菜单）
          rebuild(anchor());
        }, 60);
      }
      R.relayout = relayout;

      /// 停稳后补上排队的内容与重排
      function flush() {
        if (frozen) { dirty = true; return; }   // ⭐ build 1055：冻结期间排队（解冻再补）
        if (queued) {
          const q = queued;
          queued = null;
          dirty = false;
          apply(q[0], q[1]);
        } else if (dirty) {
          dirty = false;
          rebuild(anchor());
        }
      }

      // MARK: 页眉页脚与进度

      /// 屏幕上（过半即算）是哪一章的第几页：翻页模式是轨道页号，滚动模式是第几屏
      function where() {
        if (paged()) { const g = pageNow(); return { ch: locate(g), g: g }; }
        return { ch: cur, g: Math.floor(viewport.scrollTop / Math.max(1, viewport.clientHeight)) };
      }

      function context(ch, g) {
        const m = ch ? ch.meta : {};
        let pageNo = 1, pages = 1, fraction = 1;
        if (ch && paged()) {
          pages = ch.count;
          pageNo = clamp(g - ch.start + 1, 1, pages);
          fraction = pageNo / pages;
        } else if (ch) {
          const vh = Math.max(1, viewport.clientHeight);
          pages = Math.max(1, Math.ceil(viewport.scrollHeight / vh) - 1);
          pageNo = Math.min(pages, g + 1);
          fraction = viewport.scrollHeight > vh ? viewport.scrollTop / (viewport.scrollHeight - vh) : 1;
        }
        const total = Math.max(1, m.chapterCount || 1);
        const d = new Date();
        const pad = n => (n < 10 ? '0' : '') + n;
        return {
          book: m.book || '', author: m.author || '', chapter: m.title || '',
          chapterIndex: m.index || 0, chapterCount: total, page: pageNo, pages: pages,
          percent: Math.min(100, ((m.index || 0) + fraction) / total * 100),
          chapterProgress: Math.min(1, fraction),
          time: pad(d.getHours()) + ':' + pad(d.getMinutes()), battery: m.battery == null ? -1 : m.battery
        };
      }

      function fill(el, value) {
        const spans = el.children;
        const set = (i, t) => { spans[i].textContent = t == null ? '' : String(t); };
        if (value == null) value = {};
        if (typeof value !== 'object') value = { left: value };
        set(0, value.left); set(1, value.center); set(2, value.right);
      }

      const vars = {};
      function setVar(name, value) {
        if (vars[name] === value) return;
        vars[name] = value;
        page.style.setProperty(name, value);
      }

      function fillIfChanged(el, value) {
        const key = JSON.stringify(value);
        if (el.__key === key) return;
        el.__key = key;
        fill(el, value);
      }

      /// 页眉页脚、页面类名与 readerpage 事件。滑动途中过半就换（此时装饰正好淡到最弱），不等停稳
      function chrome() {
        const at = where();
        shown = at.g;
        shownCh = at.ch;
        const ctx = context(at.ch, at.g);
        R.ctx = ctx;
        const h = hook('header'), f = hook('footer');
        let head = h ? call(h, [ctx]) : null;
        let foot = f ? call(f, [ctx]) : null;
        if (head == null) head = { left: ctx.page === 1 ? ctx.book : ctx.chapter };
        if (foot == null) foot = { left: ctx.page + ' / ' + ctx.pages, right: ctx.percent.toFixed(1) + '%' };
        if (!at.ch || at.ch.meta.placeholder) { head = { left: ctx.book }; foot = {}; }
        fillIfChanged(headerEl, head);
        fillIfChanged(footerEl, foot);
        setVar('--progress', (ctx.percent / 100).toFixed(4));
        setVar('--chapter-progress', ctx.chapterProgress.toFixed(4));
        setVar('--battery', ctx.battery < 0 ? '1' : (ctx.battery / 100).toFixed(2));
        if (page.dataset.page !== String(ctx.page)) page.dataset.page = ctx.page;
        if (page.classList.contains('first-page') !== (ctx.page === 1)) page.classList.toggle('first-page', ctx.page === 1);
        if (page.classList.contains('last-page') !== (ctx.page === ctx.pages)) page.classList.toggle('last-page', ctx.page === ctx.pages);
        document.dispatchEvent(new CustomEvent('readerpage', { detail: ctx }));
        motion();
        scrubState();
      }

      /// 每帧只写一个变量 --page-pos（当前页在本章的位置：首页 0、末页 1），而且只写在页码条上：
      /// 自定义属性一变，它所在元素的整棵子树都要重算样式，写在整个装饰层上每帧要多花几倍时间。
      /// 没有页码条的主题只在页码变化时写到 #decor 上
      let posTarget = null, posValue = '';
      function setPos(value) {
        const v = value.toFixed(4);
        const el = scrubEl || decorEl;
        if (!el || (posValue === v && posTarget === el)) return;
        posValue = v;
        posTarget = el;
        el.style.setProperty('--page-pos', v);
      }
      function motion() {
        if (scrub) return;
        const ch = shownCh;
        let pos = 1;
        if (ch && ch.meta.placeholder) pos = 0;
        else if (ch && paged()) {
          const x = scrubEl ? viewport.scrollLeft / W : pageNow();
          pos = ch.count > 1 ? clamp((x - ch.start) / (ch.count - 1), 0, 1) : 1;
        } else if (ch) {
          const max = viewport.scrollHeight - viewport.clientHeight;
          pos = max > 0 ? clamp(viewport.scrollTop / max, 0, 1) : 1;
        }
        setPos(pos);
      }

      let motionFrame = 0;
      function follow() {
        motionFrame = 0;
        const at = where();
        if (at.g !== shown || at.ch !== shownCh) chrome();
        else if (scrubEl) motion();
      }

      // MARK: 页码条（装饰层里带 data-scrub 的元素）

      /// 拖动中：{ ch, n（本章页数）, p（指着第几页，从 0 起）, texts（每页开头的文字） }
      let scrub = null, scrubEl = null, scrubHit = null, scrubTip = null, ticksKey = '';

      /// 本章可以拖到的页数：翻页模式是本章页数，滚动模式按屏算
      function scrubPages(ch) {
        if (!ch || ch.meta.placeholder) return 1;
        if (paged()) return ch.count;
        const vh = Math.max(1, viewport.clientHeight), max = viewport.scrollHeight - vh;
        return max > 0 ? Math.ceil(max / vh) + 1 : 1;
      }

      function scrubIndex(ch) {
        if (!ch) return 0;
        if (paged()) return clamp(pageNow() - ch.start, 0, ch.count - 1);
        const vh = Math.max(1, viewport.clientHeight), max = viewport.scrollHeight - vh;
        return viewport.scrollTop >= max - 1 ? scrubPages(ch) - 1 : Math.floor(viewport.scrollTop / vh);
      }

      /// 每页开头的一小段文字：段落在多栏里每跨一栏有一个矩形，按矩形高度估算这一栏从第几个字开始
      function pageTexts(ch, n) {
        const out = new Array(n).fill('');
        if (!ch || ch.meta.placeholder) return out;
        const vr = viewport.getBoundingClientRect(), vh = Math.max(1, viewport.clientHeight);
        const at = r => paged()
          ? Math.floor((r.left - vr.left + viewport.scrollLeft - padL + 1) / W) - ch.start
          : Math.floor((r.top - vr.top + viewport.scrollTop) / vh);
        for (const el of blocks(ch)) {
          const rects = Array.from(el.getClientRects()).filter(r => r.height > 0);
          if (!rects.length) continue;
          const text = el.textContent.replace(/\s+/g, ' ');
          const sum = rects.reduce((s, r) => s + r.height, 0);
          let before = 0;
          for (const r of rects) {
            const p = at(r);
            if (p >= 0 && p < n && !out[p]) {
              const from = Math.floor(before / sum * text.length);
              const rest = text.slice(from).replace(/^[\s，。、；：！？,.;:!?”」』）)]+/, '').slice(0, 60);
              out[p] = from > 0 ? '…' + rest : rest;
            }
            before += r.height;
          }
        }
        for (let i = 1; i < n; i++) if (!out[i]) out[i] = out[i - 1];
        return out;
      }

      /// 刻度：每页一个 <i>，style 里的 --k 是位置（0…1）；已读过的带 .read，当前页带 .now。超过 80 页时隔几页画一个
      function paintTicks(ch) {
        const box = scrubEl && scrubEl.querySelector('[data-scrub-ticks]');
        if (!box) return;
        const n = scrubPages(ch), step = Math.max(1, Math.ceil(n / 80));
        const key = (ch ? ch.key : '') + '|' + n + '|' + paged();
        if (key !== ticksKey) {
          ticksKey = key;
          let html = '';
          for (let i = 0; i < n; i += step) html += '<i data-p="' + i + '" style="--k:' + (n > 1 ? i / (n - 1) : 0).toFixed(4) + '"></i>';
          box.innerHTML = html;
        }
        const now = scrub ? scrub.p : scrubIndex(ch);
        for (const t of box.children) {
          const p = +t.dataset.p;
          if (t.classList.contains('read') !== (p < now)) t.classList.toggle('read', p < now);
          if (t.classList.contains('now') !== (p === now)) t.classList.toggle('now', p === now);
        }
      }

      /// 透明的触摸区盖在页码条上（比它高一圈，好按），拖动不会带动正文
      function placeScrub() {
        if (!scrubEl) return;
        const r = scrubEl.getBoundingClientRect(), pr = page.getBoundingClientRect();
        const h = Math.max(44, r.height + 28);
        let top = r.top - pr.top + r.height / 2 - h / 2;
        const bottom = top + h;
        // iOS 上原生滚动区先于网页判断触摸：翻页模式让滚动区的底边停在触摸区上方，两者不重叠，拖页码条才不会变成翻页。
        // 触摸区最多往上伸到正文区底边，不挡正文
        if (paged() && r.top - pr.top >= pr.height - textBottom - 20) {
          top = Math.max(top, pr.height - textBottom);
          viewport.style.bottom = (pr.height - top) + 'px';
        }
        Object.assign(scrubHit.style, {
          left: (r.left - pr.left - 12) + 'px', width: (r.width + 24) + 'px', top: top + 'px', height: Math.max(24, bottom - top) + 'px'
        });
        publishScrubBox();
      }

      function scrubState() {
        if (!scrubEl) return;
        const off = !cfg.interactive || !shownCh || shownCh.meta.placeholder || scrubPages(shownCh) < 2;
        if (scrubHit.hidden !== off) { scrubHit.hidden = off; publishScrubBox(); }
        paintTicks(shownCh);
      }

      function scrubMove(x) {
        const r = scrubEl.getBoundingClientRect();
        const f = clamp((x - r.left) / Math.max(1, r.width), 0, 1);
        const p = Math.round(f * (scrub.n - 1));
        setPos(f);
        scrubEl.style.setProperty('--scrub', f.toFixed(4));
        if (p === scrub.p) return;
        scrub.p = p;
        scrubTip.firstChild.textContent = (p + 1) + ' / ' + scrub.n;
        scrubTip.lastChild.textContent = scrub.texts[p] || '';
        const pr = page.getBoundingClientRect(), half = scrubTip.offsetWidth / 2;
        const cx = r.left - pr.left + (scrub.n > 1 ? p / (scrub.n - 1) : 0) * r.width;
        scrubTip.style.left = clamp(cx, half + 10, W - half - 10) + 'px';
        scrubTip.style.bottom = (pr.bottom - r.top + 14) + 'px';
        paintTicks(scrub.ch);
        post('tick');
        document.dispatchEvent(new CustomEvent('readerscrub', { detail: { active: true, page: p + 1, pages: scrub.n, fraction: f } }));
      }

      function scrubStart(e) {
        e.stopPropagation();
        e.preventDefault();
        const ch = shownCh;
        if (!ch || busy()) return;
        const n = scrubPages(ch);
        scrub = { ch: ch, n: n, p: -1, texts: pageTexts(ch, n) };
        page.classList.add('scrubbing');
        post('scrubbing', { active: true });
        scrubMove(e.touches[0].clientX);
      }

      function scrubDrag(e) {
        e.stopPropagation();
        e.preventDefault();
        if (scrub) scrubMove(e.touches[0].clientX);
      }

      function scrubEnd(e) {
        e.stopPropagation();
        if (!scrub || e.touches.length) return;
        const s = scrub;
        scrub = null;
        page.classList.remove('scrubbing');
        post('scrubbing', { active: false });
        document.dispatchEvent(new CustomEvent('readerscrub', { detail: { active: false, page: s.p + 1, pages: s.n, fraction: s.n > 1 ? s.p / (s.n - 1) : 0 } }));
        if (s.ch !== shownCh) return motion();
        if (paged()) scrollToPage(s.ch.start + s.p, false);
        else viewport.scrollTop = Math.min(viewport.scrollHeight - viewport.clientHeight, s.p * viewport.clientHeight);
        report();
      }

      function setupScrub() {
        scrubEl = decorEl.querySelector('[data-scrub]');
        if (!scrubEl) return;
        scrubHit = document.createElement('div');
        scrubHit.id = 'scrub-hit';
        scrubTip = document.createElement('div');
        scrubTip.id = 'scrub-tip';
        scrubTip.innerHTML = '<b></b><span></span>';
        page.appendChild(scrubHit);
        page.appendChild(scrubTip);
        scrubHit.addEventListener('touchstart', scrubStart, { passive: false });
        scrubHit.addEventListener('touchmove', scrubDrag, { passive: false });
        scrubHit.addEventListener('touchend', scrubEnd);
        scrubHit.addEventListener('touchcancel', scrubEnd);
      }


      function report() {
        if (quiet) return;
        chrome();
        if (!cur) return;
        clearTimeout(reportTimer);
        reportTimer = setTimeout(() => {
          if (quiet || !cur) return;
          if (cur.meta.placeholder) {
            remember();
            const o = cur.fromEnd ? END : 0;
            post('position', { chapter: cur.index, start: o, end: o + 1, page: 1, pages: 1 });
            return;
          }
          const r = visibleRange(cur);
          if (!r) return;
          remember();
          // ⭐⭐⭐ 起点用记下的真相（goTo 钉的命令偏移 / 用户停稳后量的位置），别直接用此刻量的页首：
          //   开书字体未到时视图可能偏早一页，量的页首比命令偏移早 ⇒ 报上去就把进度往前棘轮 ⭐⭐⭐
          const start = (spot && spot.chapter === cur.index) ? spot.offset : r[0];
          // ⭐ build 1061：左下角页码（与页脚 context() 同口径）随 position 报给原生（滚动模式没有页号 ⇒ 0）
          const pg = paged() ? clamp(pageNow() - cur.start + 1, 1, Math.max(1, cur.count)) : 0;
          post('position', { chapter: cur.index, start: start, end: Math.max(start + 1, r[1]), page: pg, pages: cur.count });
        }, 30);
        publishPages();
      }

      /// 进入截图：清掉还没发出的位置，避免定时器在滚到邻页之后把那一章报上去
      function holdQuiet(token) {
        quiet = true;
        if (token) shotToken = +token;
        clearTimeout(reportTimer);
        clearTimeout(scrollTimer);
        scrolling = false;
      }

      function endQuiet() {
        quiet = false;
        if (queued || dirty) flush();
        else report();
      }

      /// 把当前页号告诉原生卷页。quiet 时是在截图，不能把临时页号发出去
      let postedPage = -1, postedTotal = -1;
      function publishPages() {
        if (cfg.turn !== 'curl' || quiet || !paged()) return;
        const index = pageNow();
        if (index === postedPage && total === postedTotal) return;
        postedPage = index;
        postedTotal = total;
        post('pages', { index: index, total: total });
      }
      R.publish = function () { postedPage = -1; publishPages(); };

      // MARK: 翻页

      /// 主题写了 `--page-turn: none` 时，平移点按不播滑动。仿真由阅读器设置决定，不看这个值
      const themeStill = () => getComputedStyle(page).getPropertyValue('--page-turn').trim() === 'none';

      function turn(forward) {
        if (!cur) return;
        if (!paged()) {
          viewport.scrollBy({ top: (forward ? 1 : -1) * viewport.clientHeight * 0.88, behavior: 'smooth' });
          return;
        }
        const target = pageNow() + (forward ? 1 : -1);
        if (target < 0 || target >= total) return post('edge', { dir: forward ? 'next' : 'prev' });
        if (cfg.turn === 'curl') return post('curl', { phase: 'tap', forward: !!forward, from: pageNow(), to: target });
        // 水波：原生先截旧页并盖住，再调 waveGo 让正文瞬间滚到下一页，截完新页才放水波
        if (cfg.turn === 'wave') return post('wave', { forward: !!forward, to: target });
        // 覆盖：新页盖上来、旧页不动。截图和滑动都由原生做（网页自己只负责瞬间滚到目标页）
        if (cfg.turn === 'cover') return post('cover', { forward: !!forward, to: target });
        // 错位（横条水波）：截图和 18 条横带都交给原生
        if (cfg.turn === 'stagger') return post('stagger', { forward: !!forward, to: target });
        const instant = cfg.turn === 'none' || themeStill();
        scrollToPage(target, !instant);
        if (instant) report();
      }

      R.turn = turn;
      R.settle = () => { if (paged()) scrollToPage(pageNow(), true); };
      /// 截下一页时先把正文滚过去，截完再滚回来。token 小于 minShot 的是已经作废的截图，不准再滚
      R.arm = function (on, token) {
        token = +token || 0;
        if (token && token < minShot) return;
        if (on) { holdQuiet(token); return; }
        if (token && shotToken && token !== shotToken) return;
        if (!quiet) return;
        endQuiet();
      };
      R.hold = function (g, token) {
        token = +token || 0;
        if (!quiet || (token && token < minShot)) {
          post('held', { token: token });
          return;
        }
        curlPin = null;
        scrollToPage(g, false, false);
        chrome();
        requestAnimationFrame(function () { requestAnimationFrame(function () { post('held', { token: token }); }); });
      };
      R.jump = function (g, token) {
        token = +token || 0;
        if (!quiet || (token && token < minShot)) return;
        scrollToPage(g, false, false);
        chrome();
      };
      /// 截图被取消。先作废旧代号，再滚回用户真正在读的那一页，然后才许上报位置
      R.abortQuiet = function (min) {
        if (min) minShot = Math.max(minShot, +min || 0);
        clearTimeout(reportTimer);
        clearTimeout(scrollTimer);
        scrolling = false;
        const was = quiet;
        quiet = false;
        if (!was) return;
        if (spot && paged()) {
          const ch = chapters.find(c => c.index === spot.chapter);
          if (ch) goTo(ch, spot.offset, spot.local);
        }
        if (queued || dirty) flush();
        else report();
      };
      /// 轨道尽头才算换章。邻页截图还没好时松手不算到了章界
      R.atEdge = function (forward) {
        if (!paged() || quiet) return false;
        const target = pageNow() + (forward ? 1 : -1);
        return target < 0 || target >= total;
      };
      /// 滚回真正停着的那一页，并恢复位置上报。揭开遮罩前用它，避免揭开时还停在截图用的邻页
      R.rest = function (g) {
        quiet = true;
        scrollToPage(g, false, true);
        quiet = false;
        remember();
        endQuiet();
      };
      R.land = function (g) {
        quiet = true;
        scrollToPage(g, false, true);
        quiet = false;
        remember();
        endQuiet();
      };
      R.edgeGo = function (forward) { post('edge', { dir: forward ? 'next' : 'prev' }); };
      /// 【改造】点击区域自定义（2026-12-17 真机「网页主题不生效」）：
      /// 左/中/右按 cfg.tapLeft/Center/Right 分发（原生同一套设置）；tapBoth 开着左右强制下一页
      function zoneAct(cx) {
        const a = cx < W / 3 ? (cfg.tapBoth ? 'next' : cfg.tapLeft)
                : cx < W * 2 / 3 ? cfg.tapCenter
                : (cfg.tapBoth ? 'next' : cfg.tapRight);
        return a === 'previous' ? 'prev' : a === 'next' ? 'next' : a === 'menu' ? 'menu' : 'none';
      }
      /// 点在系统卷页上时，先问网页这下是翻页、菜单，还是贴纸
      R.hit = function (x, y) {
        // 【改造·新增】划词在场：点别处 = 取消选择（不翻页）；菜单由原生弹（页内不再有 #pickmenu）
        if (hasSelection()) {
          clearPick();
          return 'used';
        }
        const target = document.elementFromPoint(x, y);
        const closest = sel => target && target.closest && target.closest(sel);
        if (closest('#scrub-hit, [data-scrub]')) return 'scrub';
        const comment = closest('[data-comment]');
        if (comment) { post('action', { paragraph: +comment.dataset.comment }); return 'used'; }
        // ⭐⭐⭐ 【改造】图片卡片点按（神评/本章说/行内小图）⇒ image:true（2026-12-17 qimo 网页主题）⭐⭐⭐
        const img = closest('[data-img]');
        if (img) { post('action', { paragraph: +img.dataset.img, position: img.dataset.pos !== undefined ? +img.dataset.pos : -1, image: true }); return 'used'; }
        if (closest('[data-retry]')) { post('retry'); return 'used'; }
        const tap = closest('[data-tap]');
        if (tap) {
          tap.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, clientX: x, clientY: y }));
          return 'used';
        }
        if (closest('a, button, input')) return 'used';
        if (cfg.menu) return 'menu';
        return zoneAct(x);
      };
      // ⭐⭐⭐ 网页主题划词（build 975 起；build 1054 = 「普通主题同款选中」）⭐⭐⭐
      //   ① baseCSS 关掉原生 user-select ⇒ 不弹 WebKit 系统菜单；自己用 Range 算选区（长按 420ms / Swift 卷页都调 selectWord）
      //   ② 高亮 + 两个手柄**自绘**（同普通主题 TextSelection 的 tint 0xE0A100；手柄可以拖端点扩选/缩选）
      //   ③ 菜单**不在页内画**了：选区（文字 / 章 / 稳定偏移 / 屏幕矩形）post('selection') 给原生
      //      ⇒ 原生用 UIEditMenuInteraction 弹**与普通主题同一个 UIMenu**（TextSelectionMenu）
      //   ④ 原生菜单动作走 model.onTextAction（复制 / 划线 / AI 解释 / 书摘卡片 / 加入生词本 / 书签 / 朗读 / 查词 / 分享）
      let pick = null;
      let pickHlEl = null;
      let pickRectsEl = null, pickStartEl = null, pickEndEl = null;
      let pickTimer = 0;
      let pickDrag = null;
      let pickBox = null;

      function rangeRects(range) {
        try {
          return Array.prototype.slice.call(range.getClientRects()).filter(function (rc) { return rc && rc.width >= 1 && rc.height >= 1; });
        } catch (e) { return []; }
      }

      /// 高亮 + 手柄：全部自绘（range.getClientRects 的矩形；build975 证实 ::highlight 在 WKWebView 不显影）
      function paintPick() {
        if (!pickHlEl) {
          pickHlEl = document.createElement('div');
          pickHlEl.id = 'pickhl';
          pickRectsEl = document.createElement('div');
          pickStartEl = document.createElement('b');
          pickStartEl.className = 'l';
          pickEndEl = document.createElement('b');
          pickEndEl.className = 'r';
          pickHlEl.appendChild(pickRectsEl);
          pickHlEl.appendChild(pickStartEl);
          pickHlEl.appendChild(pickEndEl);
          document.body.appendChild(pickHlEl);
          pickHlEl.addEventListener('touchstart', pickHandleStart, { passive: false });
        }
        while (pickRectsEl.firstChild) pickRectsEl.removeChild(pickRectsEl.firstChild);
        pickBox = null;
        if (!pick || !pick.range) {
          pickHlEl.style.display = 'none';
          pickStartEl.style.display = 'none';
          pickEndEl.style.display = 'none';
          return;
        }
        const rects = rangeRects(pick.range);
        const vw = window.innerWidth || W, vh = window.innerHeight || H;
        let first = null, last = null, shown = 0;
        for (const rc of rects) {
          if (rc.right < 0 || rc.left > vw || rc.bottom < 0 || rc.top > vh) continue;
          const d = document.createElement('i');
          d.style.left = rc.left + 'px';
          d.style.top = rc.top + 'px';
          d.style.width = rc.width + 'px';
          d.style.height = rc.height + 'px';
          pickRectsEl.appendChild(d);
          if (!first) first = rc;
          last = rc;
          pickBox = pickBox
            ? { l: Math.min(pickBox.l, rc.left), t: Math.min(pickBox.t, rc.top), r: Math.max(pickBox.r, rc.right), b: Math.max(pickBox.b, rc.bottom) }
            : { l: rc.left, t: rc.top, r: rc.right, b: rc.bottom };
          shown += 1;
        }
        pickHlEl.style.display = shown ? 'block' : 'none';
        if (!shown || !first || !last) return;
        Object.assign(pickStartEl.style, { left: first.left + 'px', top: first.top + 'px', height: first.height + 'px', display: 'block' });
        Object.assign(pickEndEl.style, { left: (last.right - 2) + 'px', top: last.top + 'px', height: last.height + 'px', display: 'block' });
      }

      function clearPick(silent) {
        clearTimeout(pickTimer);
        const had = !!pick;
        pick = null;
        pickDrag = null;
        paintPick();
        if (had && !silent) post('selection', { active: false });
      }

      /// 选区报文（原生据此弹菜单 / 更新菜单位置）
      function postSelection(dragging) {
        if (!pick) return;
        paintPick();
        const b = pickBox || { l: 0, t: 0, r: 0, b: 0 };
        post('selection', {
          active: true, dragging: !!dragging, text: pick.text, chapter: pick.chapter,
          offset: pick.offset, length: pick.length,
          x: b.l, y: b.t, w: Math.max(0, b.r - b.l), h: Math.max(0, b.b - b.t)
        });
      }

      /// 文本里的点 → 稳定偏移（拖手柄跨段落也能算；拿不到返回 null）
      function pickOffsetAt(node, inner) {
        if (!node) return null;
        if (node.nodeType === 3 && node.parentElement && node.parentElement.closest('[data-o]')) {
          return offsetAt(node, inner);
        }
        if (node.nodeType === 1 && node.closest && node.closest('[data-o]')) {
          const el = node.closest('[data-o]');
          const r = document.createRange();
          r.setStart(el, 0);
          try { r.setEnd(node, inner); } catch (e) { return +el.dataset.o; }
          const images = r.cloneContents().querySelectorAll('img.inline').length;
          return +el.dataset.o + Math.min(+el.dataset.len, r.toString().length + images);
        }
        return null;
      }

      /// 拖手柄：起点/终点只动一端（另一端 pickDrag.fixed 钉住）
      function pickHandleStart(e) {
        if (!pick) return;
        const el = e.target && e.target.closest ? e.target.closest('b') : null;
        if (!el) return;
        e.preventDefault();
        e.stopPropagation();
        const isStart = el.classList.contains('l');
        const r = pick.range;
        pickDrag = {
          kind: isStart ? 'start' : 'end',
          fixed: isStart
            ? { node: r.endContainer, offset: r.endOffset }
            : { node: r.startContainer, offset: r.startOffset }
        };
        document.addEventListener('touchmove', pickHandleMoveDoc, { passive: false });
        document.addEventListener('touchend', pickHandleEndDoc);
        document.addEventListener('touchcancel', pickHandleEndDoc);
        postSelection(true);
      }

      function pickHandleMove(e) {
        if (!pick || !pickDrag) return false;
        const t = e.touches && e.touches[0];
        if (!t) return true;
        let range = document.caretRangeFromPoint ? document.caretRangeFromPoint(t.clientX, t.clientY) : null;
        if (!range && document.caretPositionFromPoint) {
          const pos = document.caretPositionFromPoint(t.clientX, t.clientY);
          if (pos) { range = document.createRange(); range.setStart(pos.offsetNode, pos.offset); range.collapse(true); }
        }
        if (!range || !cur || !cur.el.contains(range.startContainer)) return true;
        const cp = { node: range.startContainer, offset: range.startOffset };
        const a = pickDrag.kind === 'start' ? cp : pickDrag.fixed;
        const b = pickDrag.kind === 'start' ? pickDrag.fixed : cp;
        const next = document.createRange();
        try {
          if (a.node === b.node && a.offset > b.offset) {
            next.setStart(b.node, b.offset); next.setEnd(a.node, a.offset);
          } else {
            next.setStart(a.node, a.offset); next.setEnd(b.node, b.offset);
          }
        } catch (e) { return true; }
        const text = next.toString().replace(/\uFFFC/g, '');
        if (!text) return true;
        const so = pickOffsetAt(next.startContainer, next.startOffset);
        const eo = pickOffsetAt(next.endContainer, next.endOffset);
        if (so == null || eo == null || eo <= so) return true;
        pick.range = next;
        pick.text = text;
        pick.offset = so;
        pick.length = Math.max(1, eo - so);
        paintPick();
        return true;
      }

      function pickHandleMoveDoc(e) {
        if (pickHandleMove(e)) e.preventDefault();
      }

      function pickHandleEndDoc() {
        document.removeEventListener('touchmove', pickHandleMoveDoc);
        document.removeEventListener('touchend', pickHandleEndDoc);
        document.removeEventListener('touchcancel', pickHandleEndDoc);
        if (!pickDrag) return;
        pickDrag = null;
        if (pick) postSelection(false);
      }

      /// 词边界：Intl.Segmenter 优先（中文分词）；不行退「连续同类字符」（中文会是一句）
      function pickWordBounds(node, offset) {
        const s = node.data || '';
        if (!s) return null;
        let a = Math.max(0, Math.min(offset, s.length));
        if (a === s.length && a > 0) a -= 1;
        try {
          if (window.Intl && Intl.Segmenter) {
            const seg = new Intl.Segmenter('zh', { granularity: 'word' });
            for (const part of seg.segment(s)) {
              const st = part.index, en = part.index + part.segment.length;
              if (a >= st && a < en) {
                if (!part.isWordLike) break;
                return [st, en];
              }
            }
          }
        } catch (e) {}
        const isW = c => /[\u4e00-\u9fff\u3400-\u4dbf]/.test(c) || /[A-Za-z0-9_]/.test(c);
        if (!isW(s[a])) { if (a > 0 && isW(s[a - 1])) a -= 1; else return null; }
        let b = a + 1;
        while (a > 0 && isW(s[a - 1])) a -= 1;
        while (b < s.length && isW(s[b])) b += 1;
        if (b <= a) return null;
        return [a, b];
      }
      /// 长按选词（我们自己做；Swift 卷页模式调它，JS 的 lpTimer 也调它）
      R.selectWord = function (x, y) {
        const hit = document.elementFromPoint(x, y);
        if (!hit || (hit.closest && hit.closest('#scrub-hit, [data-scrub], [data-tap], button, a'))) return;
        let range = document.caretRangeFromPoint ? document.caretRangeFromPoint(x, y) : null;
        if (!range && document.caretPositionFromPoint) {
          const pos = document.caretPositionFromPoint(x, y);
          if (pos) { range = document.createRange(); range.setStart(pos.offsetNode, pos.offset); range.collapse(true); }
        }
        if (!range) return;
        const node = range.startContainer;
        if (!node || node.nodeType !== 3) return;
        const wb = pickWordBounds(node, range.startOffset);
        if (!wb) return;
        const r = document.createRange();
        try { r.setStart(node, wb[0]); r.setEnd(node, wb[1]); } catch (e) { return; }
        const text = String(r.toString());
        if (!text) return;
        const holder = (node.parentElement || node.parentNode);
        const el = holder && holder.closest ? holder.closest('[data-o]') : null;
        if (!el || !cur) return;
        let off = 0;
        try {
          const pre = document.createRange();
          pre.setStart(el, 0);
          pre.setEnd(node, wb[0]);
          off = pre.toString().length;
        } catch (e) { off = 0; }
        pick = { range: r, text: text, chapter: cur.index,
                 offset: (+el.dataset.o || 0) + off, length: Math.max(1, text.length) };
        postSelection(false);
      };

      /// 原生菜单动作做完 / 原生要求收掉选区时调（post selection {active:false} ⇒ 原生收菜单 + 恢复遮罩）
      R.clearSelection = function () { clearPick(); };

      function hasSelection() { return !!(pick && pick.text); }

      /// 【改造】点按分发与原生一致：左/中/右按设置选动作（zoneAct）；滚动模式仍点按出菜单
      function tap(cx) {
        if (cfg.menu || !paged()) return post('menu');
        const a = zoneAct(cx);
        if (a === 'menu') return post('menu');
        if (a === 'none') return;
        turn(a === 'next');
      }

      let touch = null;
      /// 【改造·新增】网页主题长按定时器（2026-12-24）：按满 420ms 不动 ⇒ 自己划词（不靠原生手势）
      let lpTimer = 0;
      /// 仿真拖动：{ forward, from, to, progress, edge }
      let curl = null;
      /// 卷页手势进行中把正文钉在起始页，避免手指把横向滚动容器带走；截下一页前会放开
      let curlPin = null;
      function onStart(e) {
        touching = e.touches.length > 0;
        if (!cfg.interactive || e.touches.length > 1) { touch = null; return; }
        const t = e.touches[0];
        const el = e.target.nodeType === 1 ? e.target : e.target.parentElement;
        const scrubbing = !!(el && el.closest && el.closest('#scrub-hit, [data-scrub]'));
        touch = { x: t.clientX, y: t.clientY, dx: 0, dy: 0, t: Date.now(), left: viewport.scrollLeft, top: viewport.scrollTop,
                  moved: false, selecting: hasSelection(), scrubbing: scrubbing, wave: false, waveForward: true,
                  cover: false, coverForward: true, stagger: false, staggerForward: true };
        // 【改造·新增】长按 420ms 不动 ⇒ 自己划词（菜单在页内；不靠原生卷页手势）
        clearTimeout(lpTimer);
        const own = touch;
        if (own) lpTimer = setTimeout(() => { if (touch === own && !own.moved) R.selectWord(t.clientX, t.clientY); }, 420);
      }
      /// 水波波前（按页宽归一）：起点在屏边，按手指的位移推
      function waveFront(dx, forward) {
        const base = forward ? 1 : 0;
        return Math.min(1, Math.max(0, base + dx / Math.max(1, W)));
      }
      function onMove(e) {
        if (!touch) return;
        const t = e.touches[0];
        const dx = t.clientX - touch.x;
        touch.dx = dx;
        touch.dy = t.clientY - touch.y;
        if (Math.abs(dx) > 10 || Math.abs(touch.dy) > 10) {
          touch.moved = true;
          clearTimeout(lpTimer);
          if (hasSelection()) clearPick();   // 划词后一滑动就收掉（选区跟着滚会错位）
        }
        // 水波跟手：横向拖动时波前跟着手指走；截图和放水波都交给原生
        if (cfg.turn === 'wave' && !cfg.menu && !touch.scrubbing && !touch.selecting && paged()
            && Math.abs(dx) > 10 && Math.abs(dx) > Math.abs(touch.dy)) {
          if (!touch.wave) {
            const forward = dx < 0;
            const target = pageNow() + (forward ? 1 : -1);
            if (target < 0 || target >= total) return;
            touch.wave = true;
            touch.waveForward = forward;
            post('wave', { forward: forward, to: target, phase: 'drag' });
          }
          post('waveDrag', { front: waveFront(dx, touch.waveForward) });
          return;
        }
        // 覆盖跟手：横向拖动时网页的偏移跟着手指走；截图和滑动都交给原生
        if (cfg.turn === 'cover' && !cfg.menu && !touch.scrubbing && !touch.selecting && paged()
            && Math.abs(dx) > 10 && Math.abs(dx) > Math.abs(touch.dy)) {
          if (!touch.cover) {
            const forward = dx < 0;
            const target = pageNow() + (forward ? 1 : -1);
            if (target < 0 || target >= total) return;
            touch.cover = true;
            touch.coverForward = forward;
            post('cover', { forward: forward, to: target, phase: 'drag' });
          }
          post('coverDrag', { dx: dx / Math.max(1, W) });
          return;
        }
        // 错位跟手：横向拖动时进度跟着手指走（拖满屏宽的 52% = 1）
        if (cfg.turn === 'stagger' && !cfg.menu && !touch.scrubbing && !touch.selecting && paged()
            && Math.abs(dx) > 10 && Math.abs(dx) > Math.abs(touch.dy)) {
          if (!touch.stagger) {
            const forward = dx < 0;
            const target = pageNow() + (forward ? 1 : -1);
            if (target < 0 || target >= total) return;
            touch.stagger = true;
            touch.staggerForward = forward;
            post('stagger', { forward: forward, to: target, phase: 'drag' });
          }
          const span = Math.max(1, W);
          post('staggerDrag', { progress: Math.min(1, Math.max(0, Math.abs(dx) - 5) / (span * 0.52)) });
          return;
        }
        // 仿真由盖在上面的系统卷页跟手。覆盖和平移靠滚动容器自己滑，这里不再卷
      }
      function endCurl() {
        if (!curl) return;
        const drag = curl;
        curl = null;
        curlPin = null;
        if (drag.edge) { if (drag.fire) post('edge', { dir: drag.forward ? 'next' : 'prev' }); return; }
        const dt = Math.max(1, Date.now() - (drag.t || Date.now()));
        const velocity = (drag.forward ? -(drag.dx || 0) : (drag.dx || 0)) / dt * 1000 / Math.max(1, W);
        post('curl', { phase: 'end', progress: drag.progress, velocity: velocity, forward: drag.forward, from: drag.from, to: drag.to });
      }
      function onEnd(e) {
        touching = e.touches.length > 0;
        clearTimeout(lpTimer);
        const tt = touch;
        touch = null;
        if (curl) { endCurl(); return; }
        if (!busy()) flush();
        if (!tt) return;
        if (!paged() && cur && !cur.meta.placeholder) {
          const max = viewport.scrollHeight - viewport.clientHeight;
          if (tt.dy < -70 && tt.top >= max - 2 && cur.meta.hasNext) return post('edge', { dir: 'next' });
          if (tt.dy > 70 && tt.top <= 0 && cur.meta.hasPrev) return post('edge', { dir: 'prev' });
        }
        const scrolled = Math.abs(viewport.scrollLeft - tt.left) > 2 || Math.abs(viewport.scrollTop - tt.top) > 2;
        // 水波跟手：松手才决定补完还是退回（波前已经跟着手指走过一段了）
        if (tt.wave) {
          const front = waveFront(tt.dx, tt.waveForward);
          const done = tt.waveForward ? 1 - front : front;
          const velocity = tt.dx / Math.max(1, Date.now() - tt.t) * 1000;
          const toward = tt.waveForward ? -velocity : velocity;
          const commit = toward > 240 || done + Math.max(0, toward) * 0.2 / Math.max(1, W) > 0.4;
          return post('waveEnd', { front: front, commit: commit });
        }
        // 覆盖跟手：松手才决定盖满还是退回
        if (tt.cover) {
          const span = Math.max(1, W);
          const done = tt.coverForward ? -tt.dx / span : tt.dx / span;
          const velocity = tt.dx / Math.max(1, Date.now() - tt.t) * 1000;
          const toward = tt.coverForward ? -velocity : velocity;
          const commit = toward > 240 || done + Math.max(0, toward) * 0.2 / span > 0.4;
          return post('coverEnd', { dx: tt.dx / span, commit: commit });
        }
        // 错位跟手：松手才决定补完还是退回（参考页 COMMIT_P = 0.32）
        if (tt.stagger) {
          const span = Math.max(1, W);
          const progress = Math.min(1, Math.max(0, Math.abs(tt.dx) - 5) / (span * 0.52));
          const velocity = Math.abs(tt.dx) / Math.max(1, Date.now() - tt.t) * 1000;
          return post('staggerEnd', { progress: progress, commit: progress > 0.32 || velocity > 240 });
        }
        // 水波与「无」兜底：拖得太快、onMove 没来得及认出来时，横向一划还是翻；页码条、选字、菜单打开时都不算
        // 「无」这一档必须走这里：viewport 已经不许滚了，横向一划要直接跳页（点按那条路本来就不播动画）
        if ((cfg.turn === 'wave' || cfg.turn === 'none') && !cfg.menu && tt.moved && !tt.scrubbing && !tt.selecting
            && Math.abs(tt.dx) > 36 && Math.abs(tt.dx) > Math.abs(tt.dy)) return turn(tt.dx < 0);
        if (tt.moved || scrolled || Date.now() - tt.t > 380) return;
        if (tt.selecting || hasSelection()) { clearPick(); return; }
        const target = e.target;
        if (target.closest && target.closest('[data-comment]')) {
          return post('action', { paragraph: +target.closest('[data-comment]').dataset.comment });
        }
        // ⭐⭐⭐ 【改造】图片卡片点按（神评/本章说/行内小图）⇒ image:true（2026-12-17 qimo 网页主题）⭐⭐⭐
        if (target.closest && target.closest('[data-img]')) {
          const el = target.closest('[data-img]');
          return post('action', { paragraph: +el.dataset.img, position: el.dataset.pos !== undefined ? +el.dataset.pos : -1, image: true });
        }
        if (target.closest && target.closest('[data-retry]')) return post('retry');
        if (target.closest && target.closest('a, button, input, [data-tap]')) return;
        // 装饰层在正文滚动区下面：按坐标找到可点的贴纸，替它派发 click
        const under = document.elementsFromPoint(tt.x, tt.y)
          .map(el => el.closest && el.closest('[data-tap]'))
          .find(el => el && !viewport.contains(el));
        if (under) {
          under.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, clientX: tt.x, clientY: tt.y }));
          return;
        }
        tap(tt.x);
      }

      function settled() {
        clearTimeout(scrollTimer);
        scrolling = false;
        if (quiet || touching) return;
        if (paged()) setCurrent(locate(pageNow()));
        flush();
        report();
      }

      /// 滑动途中只更新装饰层（每帧一次）；换章、上报位置、排队的重排都等停稳。截图滚动不排队
      function onScroll() {
        if (quiet) return;
        if (hasSelection()) clearPick();   // 【改造·新增】overlay 不跟着滚 ⇒ 一滚就收
        scrolling = true;
        if (!motionFrame) motionFrame = requestAnimationFrame(follow);
        clearTimeout(scrollTimer);
        scrollTimer = setTimeout(settled, 100);
      }

      // MARK: 原生调用

      R.configure = function (c) {
        if (frozen) { frozenCfg = c; return; }   // ⭐ build 1055：冻结期间先存着，解冻再配
        const a = anchor();
        quiet = false;
        cfg = Object.assign(cfg, c);
        const root = document.documentElement.style;
        Object.keys(cfg.vars || {}).forEach(k => root.setProperty(k, cfg.vars[k]));
        rebuild(a);
      };

      /// ⭐ build 1055：上滑返回/合书期间冻结正文（用户：「你直接把正文固定住不动啊」）
      ///   on=true ⇒ relayout / flush / setChapters / configure 全部排队（dirty/queued/frozenCfg）
      ///   on=false（取消上滑）⇒ 把排队的补上并报一次位置
      R.freeze = function (on) {
        const next = !!on;
        if (next === frozen) return;
        frozen = next;
        if (frozen) return;
        if (frozenCfg) { const c = frozenCfg; frozenCfg = null; R.configure(c); return; }
        if (queued || dirty) flush(); else report();
      };

      R.setMenu = v => { cfg.menu = v; };

      R.setFonts = css => { if (frozen) { dirty = true; return; } fontStyle.textContent = css; relayout(); };

      function classify(el) {
        const fn = hook('paragraphClass');
        if (!fn) return;
        el.querySelectorAll('p[data-i]').forEach(p => {
          const name = call(fn, [p.textContent, +p.dataset.i]);
          if (name) String(name).split(/\s+/).filter(Boolean).forEach(n => p.classList.add(n));
        });
      }

      const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

      function render(ch, item) {
        const el = ch.el;
        el.className = 'chapter';
        el.dataset.chapter = ch.index;
        if (item.placeholder) {
          const p = item.placeholder;
          el.innerHTML = '<div class="placeholder"><b>' + esc(p.title) + '</b><span>' + esc(p.message) + '</span>'
            + (p.failed ? '<button data-retry>重试</button>' : '') + '</div>';
          return;
        }
        el.innerHTML = item.html + (ch.meta.hasNext ? '<div class="chap-end">上拉进入下一章</div>' : '');
        classify(el);
        const ready = hook('chapterReady');
        const m = ch.meta;
        if (ready) call(ready, [el, { index: m.index || 0, title: m.title || '', book: m.book || '', author: m.author || '', chapterCount: m.chapterCount || 1 }]);
        el.querySelectorAll('img').forEach(img => {
          img.decoding = 'async';
          if (!img.complete) img.addEventListener('load', relayout, { once: true });
        });
      }

      /// 换上新的章节窗口（上一章、本章、下一章）。未变的章原样保留，排版后回到原来看到的位置；
      /// `focus.force` 时（打开、目录跳转）改为定位到 focus 指定的偏移
      function apply(list, focus) {
        // ⭐ build 1061：宿主 focus 带的左下角页码（1 起）随 pendingFocus 一起传下去（重进直接翻到这一页）
        if (focus.force) pendingFocus = { chapter: focus.chapter, offset: focus.offset, page: focus.page || 0 };
        let a = focus.force ? pendingFocus : (anchor() || { chapter: focus.chapter, offset: focus.offset, page: focus.page || 0 });
        if (!focus.force && pendingFocus && cur && cur.index === pendingFocus.chapter) a = pendingFocus;
        const old = new Map(chapters.map(c => [c.index, c]));
        const next = [];
        list.forEach(item => {
          const index = item.meta.index;
          const prev = old.get(index);
          old.delete(index);
          if (prev && prev.key === item.key) {
            prev.meta = item.meta;
            next.push(prev);
            return;
          }
          const ch = { index: index, key: item.key, meta: item.meta, el: prev ? prev.el : document.createElement('article'),
                       start: 0, count: 1, fromEnd: prev ? prev.fromEnd : false };
          if (cur === prev) cur = ch;
          render(ch, item);
          next.push(ch);
        });
        old.forEach(c => { if (cur === c) cur = null; c.el.remove(); });
        chapters = next.sort((x, y) => x.index - y.index);
        chapters.forEach(c => { if (c.el.parentNode !== track) track.appendChild(c.el); });
        rebuild(a);
        const target = pendingFocus && chapters.find(c => c.index === pendingFocus.chapter);
        if (target && !target.meta.placeholder) pendingFocus = null;
        applySpeak();
      }

      R.setChapters = function (list, focus) {
        if (frozen || ((busy() || quiet) && !(focus && focus.force))) { queued = [list, focus]; return; }
        if (focus && focus.force) quiet = false;
        queued = null;
        apply(list, focus);
      };

      R.goPage = n => { if (cur) { scrollToPage(cur.start + n, false); report(); } };

      let spoken = null;
      function applySpeak() {
        if (!window.CSS || !CSS.highlights || typeof Highlight === 'undefined') return;
        CSS.highlights.delete('speak');
        const ch = spoken && chapters.find(c => c.index === spoken.chapter);
        if (!ch || ch.meta.placeholder) return;
        const a = point(ch, spoken.start), b = point(ch, spoken.end);
        if (!a || !b || a.img || b.img || a.el || b.el) return;
        const r = document.createRange();
        r.setStart(a.node, a.offset);
        r.setEnd(b.node, b.offset);
        CSS.highlights.set('speak', new Highlight(r));
      }
      R.speak = function (chapter, start, end) {
        spoken = chapter == null ? null : { chapter: chapter, start: start, end: end };
        applySpeak();
      };
      /// 朗读走到当前页之外时翻过去（下一页用动画）
      R.reveal = function (chapter, offset) {
        const ch = chapters.find(c => c.index === chapter);
        if (!ch || ch.meta.placeholder || busy()) return;
        if (!paged()) {
          if (ch !== cur) return;
          const v = viewport.getBoundingClientRect(), r = rectOf(ch, offset);
          const y = pageOf(ch, offset);
          if (r && y != null && (r.top < v.top || r.bottom > v.bottom)) viewport.scrollTo({ top: Math.max(0, y - 40), behavior: 'smooth' });
          return;
        }
        const local = pageOf(ch, offset);
        if (local == null) return;
        const target = ch.start + local, g = pageNow();
        if (target === g) return;
        if (cfg.turn === 'curl' && Math.abs(target - g) === 1) {
          return post('curl', { phase: 'tap', forward: target > g, from: g, to: target });
        }
        if (target === g + 1) scrollToPage(target, true);
        else { scrollToPage(target, false); report(); }
      };

      R.__boot = function () {
        page = $('page'); viewport = $('viewport'); track = $('track'); snaps = $('snaps');
        headerEl = $('header'); footerEl = $('footer'); fontStyle = $('font-faces'); decorEl = $('decor');
        document.addEventListener('touchstart', onStart, { passive: true });
        document.addEventListener('touchmove', onMove, { passive: true });
        document.addEventListener('touchend', onEnd, { passive: true });
        document.addEventListener('touchcancel', e => {
          touching = e.touches.length > 0;
          if (curl) endCurl();
          touch = null;
          if (!busy()) flush();
        });
        let selOn = false;
        document.addEventListener('selectionchange', () => {
          const sel = getSelection();
          const on = !!(sel && !sel.isCollapsed && String(sel).length > 0);
          if (on === selOn) return;
          selOn = on;
          post('selection', { active: on });
        });
        viewport.addEventListener('scroll', onScroll, { passive: true });
        viewport.addEventListener('scrollend', () => { if (scrolling) settled(); });
        window.addEventListener('resize', relayout);
        if (window.matchMedia) matchMedia('(prefers-color-scheme: dark)').addEventListener('change', relayout);
        if (document.fonts) document.fonts.addEventListener('loadingdone', relayout);
        document.querySelectorAll('#decor img').forEach(img => { img.decoding = 'async'; });
        setupScrub();
        setInterval(() => { if (!busy()) chrome(); }, 30000);
        measure();
        post('ready');
      };
    })();
    """#
}
#endif  // #if os(iOS)
