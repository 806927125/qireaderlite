#!/usr/bin/env bash
# ============================================================
# 轻阅 Lite 全量门禁
#
# 跑法：bash test/run-all-gates.sh
#
# ⚠️⚠️ 这个脚本存在的理由：**崩了的门禁不产汇总行**。
#
#   以前每次都只 grep「通过 N / 失败 M」这一行 →
#   崩了的文件没有汇总行 → **输出为空** → 被当成「没问题」→ 假绿。
#   实测：reader-settings 从 build133 到 build142 一直是崩的，
#   假绿了 10 个 build 都没人发现（崩在第 608 行的 ReferenceError）。
#
#   所以这里的顺序是**先判崩溃，再读汇总行**：
#     ① 跑
#     ② 输出里有 ReferenceError / SyntaxError / ENOENT / Error: → 判「崩」
#     ③ 崩了 → 算失败（哪怕没有汇总行）
#     ④ 没崩但**没有汇总行** → 也算失败（可疑：可能提前 return 了）
#     ⑤ 最后才读汇总行
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

# 有些门禁依赖本机文件（书源 JSON），没有就自己跳过 —— 那是「跳过」不是「通过」
declare -a GATES=(
  "engine-package-deps:test/engine-package-deps.test.js"
  "engine-apple-api:test/engine-apple-api.test.js"
  # ⭐⭐⭐⭐⭐ **变异对照**（2026-11-19 实证）：证明上面那条门禁**可证伪**
  #   ⇒ 上一版门禁**断言了错误结论** ⇒ 门禁一直绿 + CI 一直红 ⇒ 两个都对不了 ⭐⭐⭐
  #   ⇒ 变异＝把实现改坏 ⇒ 门禁**必须红** ⇒ 否则那条断言就是摆设 ⭐⭐⭐
  # ⚠️ **engine-apple-api-mutation 已删**（2026-11-21）：变异全针对**旧引擎**的 `Crypto.swift`
  #   （compression_stream / CCPadding…）⇒ 旧引擎已换成柴阅 ⇒ **前提消失** ⭐⭐⭐
  # ⭐⭐⭐⭐⭐ **App 侧类型撞名 / 引用不存在的类型**（2026-11-19 CI build296 实证）
  #   ⇒ `EngineLogPanel.swift` 里的类被错命名成 `EngineLog` ⇒ 和 `EngineLog.swift` 的 enum 撞名
  #      ⇒ 满屏「cannot find 'EngineLogPanel'」⇒ **沙盒完全看不见**（那个文件 import UIKit ⇒ 只留了 stub）⭐⭐⭐
  #   ⇒ 现在静态扫全工程源码 ⇒ 撞名 / 引用不存在的 `X.shared` **3 秒就抓** ⭐⭐⭐
  "app-type-sanity:test/app-type-sanity.test.js"
  # ⭐⭐⭐⭐⭐ **App 流畅度两条主干**（2026-12-13 性能优化）⭐⭐⭐⭐⭐
  #   ① 封面：NSCache 缩样缓存 + 同址合流 + ImageIO 后台缩样（别回退成每次重下+全尺寸解码）
  #   ② 日志：NSLog + 落盘在后台串行队列（别回退成主线程磁盘 I/O）
  "app-smoothness:test/app-smoothness.test.js"
  # ⭐⭐⭐⭐⭐ **loginHeader 槽的归属**（2026-11-24 真机「Token 格式错误」真凶）⭐⭐⭐⭐⭐
  #   ⇒ 站方的 token 与宿主的「Cookie: sessionid=…」（番茄兜底）**抢同一个槽**⭐⭐⭐
  #   ⇒ ⇒ 番茄那次写把 token 冲掉 ⇒ ⇒ 站方解不出 base64 ⇒ ⇒ 回「Token 格式错误」⭐⭐⭐
  #   ⇒ 现在：**番茄兜底不再写那个槽** + 每个 op **自愈**清掉宿主旧格式 ⭐⭐⭐
  #   ⇒ 且 cookie 快照**真被引擎吃掉**（站方 `cookie.getCookie(...)` 才有值）⭐⭐⭐
  "login-header-slot:test/login-header-slot.test.js"
  # ⭐⭐⭐⭐⭐ **cookie 写回不许再看 enabledCookieJar**（2026-12-04 真机「重启掉登录」真凶）⭐⭐⭐⭐⭐
  #   ⇒ 站方源 enabledCookieJar=false ⇒ 站方种的 cookie 全被丢掉 ⇒ 重启必掉登录
  #   ⇒ 修复 = 两处写回一律写回；字段本身保留（柴阅语义）⇒ 门禁 + 变异一起钉住 ⭐⭐⭐
  "cookie-jar-writeback:test/cookie-jar-writeback.test.js"
  # ⭐⭐⭐⭐⭐ **站方「没给分类」不许静默**（2026-12-04 真机「切到漫画/听书/视频只剩 1 个分类」实证）⭐⭐⭐⭐⭐
  #   ⇒ 非 2xx 必记日志 + GET 失败再试一次 + 站方原话（如「当前来源暂发现页未开发」）摆进提示 ⭐⭐⭐
  "station-silence:test/station-silence-visibility.test.js"
  # ⭐⭐⭐⭐⭐ **没有 loginUi 的源必须能「网页登录」**（2026-12-04 用户：「他们直接进网页登录的，这种应该要弹出登录浏览器」）⭐⭐⭐⭐⭐
  #   ⇒ 柴阅 login(formData:) 空表单直接 return / runLogin() 没有 login() 就抛 ⇒ 这类源一个登录入口都没有 ⭐⭐⭐
  "web-login-without-ui:test/web-login-without-ui.test.js"
  # ⭐⭐⭐⭐⭐ **Packages.java.util 容器必须真的能用**（2026-12-04 真机：new Packages.java.util.ArrayList() 炸掉整个 jsLib）⭐⭐⭐⭐⭐
  #   ⇒ 把两段 prelude 抽出来在 Node 里**真跑** + 未知类必须降级（可 new 的桩）⭐⭐⭐
  "java-util-collections:test/java-util-collections.test.js"
  # ⭐⭐⭐⭐⭐ **站方变量写【标量 token】必须留着**（2026-12-04 真机：UAA「获取Token」后「查询Token」永远查不到）⭐⭐⭐⭐⭐
  #   ⇒ 判空不能看「能不能解成 map」（标量 token 解不出 map ⇒ 被当成站方清空 ⇒ token 被清掉）⭐⭐⭐
  "station-variable-scalar:test/station-variable-scalar.test.js"
  # ★★★★★ **站方变量的【形态与守卫】不许退化**（2026-12-05 补登记）★★★★★
  #   ⇒ 这条门禁以前**没登记进全量** ⇒ 它的红没人看见 ⇒ 孤儿门禁★★★★★
  #   ⇒ 2026-12-05：5 条假红已清（过期协议 __sourceVariableChanged / 读错文件 / 取样锚点撞 clearVars）★★★★★
  "source-variable-shape:test/source-variable-shape.test.js"
  # ★★★★★ **登录态检测的整条链不许再断**（2026-12-05 用户问「登录状态检测是不是过时了」）★★★★★
  #   ⇒ 消费端读的键 != 引擎真返回的键（msgs/ok/error）=> 面板永远「不确定」★★★★★
  #   ⇒ 站方只用 java.toast 报登录结果 => 原文从来没被收回来★★★★★
  "login-status-probe:test/login-status-probe.test.js"
  # ★★★★★ **网页登录之后必须告诉用户「cookie 有没有拿到」**（2026-12-05 用户原话）★★★★★
  #   ⇒ 关掉浏览器要弹结果窗；登录过程中有实时状态条；下滑关掉也同步★★★★★
  "browser-cookie-result:test/browser-cookie-result.test.js"
  # ⭐⭐⭐⭐⭐ **Menu 的 label 不许叠系统玻璃**（2026-12-04 用户：「分类胶囊的怎么双层玻璃，应该要单层玻璃的」）⭐⭐⭐⭐⭐
  #   ⇒ iOS 26 的系统按钮样式本身就是一层玻璃 ⇒ Menu + 我们自己的 glassCapsule() = 双层 ⭐⭐⭐
  "glass-single-layer:test/glass-single-layer.test.js"
  # ★★★★★ **玻璃通透度滑块必须真的有用**（2026-12-06 用户：「玻璃通透度不够」）★★★★★
  #   ⇒ 各处写死的白纱下限把滑块架空了（滑块调到 0 也照样盖一层白纱）★★★★★
  "glass-transparency:test/glass-transparency.test.js"
  # ★★★★★ **文件选择必须走 UIKit 的 UIDocumentPickerViewController**（2026-12-06 用户：「点了没反应」）★★★★★
  #   ⇒ SwiftUI 的 .fileImporter 在**真机 iPhone** 上「选择器弹得出来，但点文件没反应、回调不触发」
  #   ⇒ 四处导入（书源 / 主题包 / 主题素材 / 壁纸）统一走 Core/FilePicker.swift；全工程零 .fileImporter ★★★★★
  "file-picker-uikit:test/file-picker-uikit.test.js"
  # ★★★★★ **滑动流畅度优化 —— 不许靠砍动画来换性能**（2026-12-06 用户：「有时候滑动会卡顿」+「不要砍动画效果哈」）★★★★★
  #   ⇒ 背景光球 drawingGroup（渐变只光栅化一次）+ 水波翻页 init 不再白填 16.8MB
  #   ⇒ 同时钉住「漂移动画不许删」★★★★★
  "scroll-perf-keep-animation:test/scroll-perf-keep-animation.test.js"
  # ⭐⭐⭐⭐⭐ 背景 CA 直驱（build 1052 · 2026-12-27）：不砍动画 + 主线程零逐帧 + 质量升级（三球相位/双星错相/辉光呼吸）
  "backdrop-ca:test/backdrop-ca.test.js"
  # ★★★★★ **四类动效真的接上了，而且不许把性能吃回来**（2026-12-06 用户：「往 app 里多加一些动画效果」· 强度「明显」）★★★★★
  #   ⇒ 卡片入场 / 放大转场 / 按压回弹 + 图标弹跳 / 数字滚动 + 骨架高光
  #   ⇒ 铁律：动效只用图层变换（不许 .blur / drawingGroup）；「减弱动态效果」开着就全关 ★★★★★
  "motion-effects:test/motion-effects.test.js"
  # ★★★★★ **动画「全部拉满」三件套**（2026-12-16 用户：「动画性能和动画效果给我 全部拉满」）★★★★★
  #   ⇒ ProMotion 120Hz（plist 键）+ 滚动闸门 ScrollGate（滚动冻结背景、松手无缝续播）
  #   ⇒ 发现页/书架/榜单三个主滚动容器都接上；onDisappear 必须解除计数 ★★★★★
  "motion-max:test/motion-max.test.js"
  # ★★★★★ **四个新功能的关键接线**（2026-12-16 用户拍板：「1.书架追更通知 2.一键换源 3.书源订阅 4.app 锁（联通 faceid）」）★★★★★
  #   ⇒ 追更：Optional 字段（旧库不炸）+ 首查只记基线 + 看书即消 + BG 注册在 App.init + plist 硬声明
  #   ⇒ 换源：ChapterMatcher 进度迁移 + 正章⇄整表下标换算不许混 + 原地落库不清进度
  #   ⇒ 订阅：archive:false 三态导入 + 启动自动刷 >24h + raw 域名提示
  #   ⇒ App 锁：冷启动/.inactive 即锁 + .deviceOwnerAuthentication 降级链 + 开关先验证 + 锁屏盖开屏 ★★★★★
  "shelf-features:test/shelf-features.test.js"
  # ★★★★★ **私密书架 + 书架真进度**（2026-12-16 用户：「1.私密书架 2.书架上的书阅读进度不会动」）★★★★★
  #   ⇒ 私密：Optional 字段 + 普通书架全剔掉 + 进门系统验证 + 离开重锁 + 追更通知不露书名
  #   ⇒ 进度：以前书架卡百分比写死 0 ⇒ 现在 (读到章+1)/总章数，卡/环/条三处吃真值 ★★★★★
  "private-shelf-and-progress:test/private-shelf-and-progress.test.js"
  # ★★★★★ **批1 四功能**（2026-12-16 用户「都要」⇒ 18 个功能分 5 批）★★★★★
  #   ⇒ 自动翻页：.task(id:) 驱动 + onTurnRequest 共用钩子 + 菜单/朗读让路 + 1...30 秒夹取
  #   ⇒ 时长统计：end() 立刻落盘（原版 flush 没人调）+ 两边日期口径一致 + 诚实热力图
  #   ⇒ 书架分组：Optional 字段 + 重命名同步成员书 + 删组不删书 + 仍只排一次序
  #   ⇒ 聚合搜索：全局去重后按书源分节 + 节 id 用 origin 不用源名 ★★★★★
  "auto-turn-stats-groups-search:test/auto-turn-stats-groups-search.test.js"
  # ★★★★★ **批2 四功能**（2026-12-16 用户「都要」）★★★★★
  #   ⇒ 划线批注：稳定偏移 + 长按菜单「划线」+ 批注面板跳页 + spokenRects 同一绘制通道
  #   ⇒ 繁简转换：会话吃持久化选择（以前写死 .none）+ updateConversion 缓存重处理 + 三态循环
  #   ⇒ 批量管理：编辑勾选 + 全选按筛选 + 批量移组/私密/读完 + 删除必须确认
  #   ⇒ 搜索历史：去重置顶封顶 12 + 点击即搜 + 可清空 ★★★★★
  "annotate-convert-batch-history:test/annotate-convert-batch-history.test.js"
  # ★★★★★ **批3 四功能**（2026-12-16 用户「都要」）★★★★★
  #   ⇒ 正文净化：规则仓（内置5条+自定义+坏正则拒绝）+ 宿主接上（以前恒 []）+ 面板改动即时重处理
  #   ⇒ 书源测速：启用源并发≤4 + 发现优先搜索兜底 + 延迟升序红黄绿 + 关面板即取消
  #   ⇒ 排版预设：四档字号+行距一键套 + 恰好匹配才高亮 + 面板加高不挤条
  #   ⇒ 音量键翻页：隐藏 MPVolumeView + KVO + 回拨基线 + 朗读/菜单让路 + 合书停监听 ★★★★★
  "purify-speedtest-presets-volumeturn:test/purify-speedtest-presets-volumeturn.test.js"
  # ★★★★★ **开屏动画必须照原型逐字还原**（2026-12-06 用户：「按照这个做个开屏动画，要青绿米白的这个」）★★★★★
  #   ⇒ 时间线表（delay/duration/曲线）+ 三套配色数值 + 书页线稿控制点，一个字不许改
  #   ⇒ 驱动方式必须是 TimelineView(.animation)：用 withAnimation 驱动时钟会丢中间关键帧 ★★★★★
  "splash-animation:test/splash-animation.test.js"
  # ★★★★★ **顶栏边缘必须是【柔和模糊】，不许是硬边色带**（2026-12-06 用户：「27 就变成这样了，说是要改个 api」）★★★★★
  #   ⇒ iOS 27 把顶栏背景色带带回来了，系统在自定义 toolbarBackground 之上再画边缘效果
  #   ⇒ 正解 = .scrollEdgeEffectStyle(.soft, for: .top)（.hard = 线性近乎不透明 = 硬边）★★★★★
  "navbar-scroll-edge-soft:test/navbar-scroll-edge-soft.test.js"
  # ★★★★★ **window 底色必须是主题色，不许是系统白**（2026-12-06 用户：「返回的时候周围有白框」）★★★★★
  #   ⇒ iOS 26/27 转场把页面渲染成内缩圆角卡片，四周露出的是 UIWindow.backgroundColor
  #   ⇒ 浅色模式下系统默认是白 ⇒ 一圈白框；设成 Terminal.pageTop ★★★★★
  "window-backdrop:test/window-backdrop.test.js"
  # ★★★★★ **朗读不许「连试都不试」就判死刑**（2026-12-06 用户：「朗读 ogg/webm 不支持」）★★★★★
  #   ⇒ 原来 isNativelyPlayable 硬拦 ogg/webm；现在先让 AVFoundation 自己嗅，失败再退系统语音 ★★★★★
  "tts-container-fallback:test/tts-container-fallback.test.js"
  # ★★★★★ **发现页：筛选要悬浮 + 分类页要有返回按钮与手势 + 分类按钮要液态玻璃**（2026-12-05）★★★★★
  "explore-floating-and-category-glass:test/explore-floating-and-category-glass.test.js"
  # ★★★★★ **批量选中导出 + 两套内置主题包（蜡笔小新/海贼王）+ 筛选条不再跳中间**（2026-12-05）★★★★★
  "sources-batch-export-and-themes:test/sources-batch-export-and-themes.test.js"
  # ⭐⭐⭐⭐⭐ **书山适配版的改名隔离必须【完整】且【可复现】**（2026-11-24 真机「切平台无效」实证）⭐⭐⭐⭐⭐
  #   ⇒ 站方的筛选 action 是**字符串** ⇒ 改名（按 AST 改）**漏掉了里面的调用** ⭐⭐⭐
  #   ⇒ 引擎里符号未定义 ⇒ ReferenceError ⇒ **筛选静默失效**（切到 QQ 阅读，分类还在番茄）⭐⭐⭐
  #   ⇒ 门禁①：适配版必须能由脚本从原源**原样重新生成**（手改也会被抓到）⭐⭐⭐
  #   ⇒ 门禁②：适配版里不许残留「旧名调用点」（判据是**调用点**，URL 里的名字不算）⭐⭐⭐
  "shushan-rename-calls:test/shushan-rename-call-sites.test.js"
  # ⭐⭐⭐⭐⭐ **「星澜终端」皮肤的约定**（2026-11-24 用户给 HTML 原型后换肤）⭐⭐⭐⭐⭐
  #   ⇒ ① 换肤只改 Theme/Terminal 一处（页面里不许硬编码颜色 ⇒ 不会漂）⭐⭐⭐
  #   ⇒ ② ⭐⭐⭐⭐⭐ **发现页的筛选键必须保留**（用户明确要求！）⭐⭐⭐⭐⭐
  #      （筛选键 = 切平台/性别/模式的唯一入口 ⇒ 弄没了用户又会遇到「切了没反应」）⭐⭐⭐
  #   ⇒ ③ 玻璃白纱默认必须是「通透」而不是「乳白」（深色底上 38% 白纱会糊成一片白）⭐⭐⭐
  "terminal-theme:test/terminal-theme.test.js"
  # ⭐⭐⭐⭐⭐ **规则分段必须 trim**（2026-12-05 真机「漫画源目录只剩 1 章」根因）⭐⭐⭐⭐⭐
  #   ⇒ 规则按 `||` / `&&` / `%%` 拆成多段时，分隔符前的空格会粘在属性名上（"href "）
  #   ⇒ 属性查不到 ⇒ 整条规则返回空 ⇒ 章节 url 全兜底成同一个 ⇒ 按 url 去重后只剩 1 章 ⭐⭐⭐
  "rule-segment-trim:test/rule-segment-trim.test.js"
  # ⭐⭐⭐⭐⭐ **正文阅读页的「柴阅皮肤」**（2026-11-25 用户：「我要全搬柴阅的」）⭐⭐⭐⭐⭐
  #   ⇒ 四套皮肤（宣纸/晴窗/星夜/烛灯）+ 一页的页眉页脚 + 章节号装饰 + 排版默认值 ⭐⭐⭐
  "reader-skin-chaiyue:test/reader-skin-chaiyue.test.js"
  # ⭐⭐⭐⭐⭐ **沙盒语法门禁**（2026-11-25 build322 实证：括号剥错 ⇒ 烧了一轮 CI）⭐⭐⭐⭐⭐
  #   ⇒ `swiftc -parse` **只查语法**（不需要 SwiftUI/UIKit）⇒ Linux 沙盒就能查全量 App 源码 ⭐⭐⭐
  #   ⇒ 15 秒扫 67 个文件 ⇒ **语法错不再跑到 CI 才发现** ⭐⭐⭐
  #   ⚠️ 它**抓不到类型错** ⇒ CI 仍然要跑（那是唯一能验类型的东西）⭐⭐⭐
  #   ⚠️ **必须用 `.test.js` 包一层**：runner 是 `node "$file"` ⇒ `.sh` 会被当 JS 解析 ⭐⭐⭐
  "syntax-parse:test/syntax-parse-gate.test.js"
  # ⭐⭐⭐⭐⭐ **站方 exploreUrl 的分类归一化：旧引擎 JS ⇔ 新 Swift 双实现对拍**
  #   （2026-11-19 真机 build296 实证：换装新引擎丢了「先求值 @js: 的 exploreUrl」⇒ 分类 url 为空
  #     ⇒ `url 解析失败: ` ⇒ LegadoError 错误 1 ⇒ **发现页整个用不了**⭐⭐⭐）
  #   ⇒ oracle = git 里**已删的旧引擎**（0b5c481^）的 normalizeKinds/filterParamKey/absolutize
  #   ⇒ 新 Swift 实现（App 真文件）必须**逐字段一致** ⇒ 抄歪了立刻红 ⭐⭐⭐
  # ⭐⭐⭐⭐⭐ **workflow YAML 合法性**（2026-11-19 CI run 468 实证）
  #   ⇒ step name 里写了裸 `@js:` ⇒ **`@` 是 YAML 保留指示符** ⇒ **整个 workflow 解析失败** ⭐⭐⭐
  #   ⇒ 症状 = **CI 立刻失败、且一个 job 都没有**（`jobs: []`）⇒ 什么都看不见 ⇒ 最难查的一类 ⭐⭐⭐
  #   ⇒ 本地 3 秒 parse 一遍 ⇒ 当场报「哪个文件哪一行」⭐⭐⭐
  # ⭐⭐⭐⭐⭐ **站方变量通道**（2026-11-19 真机 build297 实证）
  #   ⇒ 真机：发现页从「LegadoError 1」变成「只解析出 0 个分类」⇒ **求值通了、站方交白卷**⭐⭐⭐
  #   ⇒ 根因 = 引擎的 `srcGet` 读 `BookSource.variable` 那一格，而 App 灌的是 `__variable`（**另一格**）
  #     ⇒ 站方 JS 读 `source.get("nhAuthed")` 恒空 ⇒ `nhAuth()` 恒 false ⇒ **主动交白卷**⭐⭐⭐
  #   ⇒ ⚠️ **本条已换**：宿主不再灌/回传变量（柴阅自己持久化）⇒ 改由 `chaiyue-port-contract` 钉 ⭐⭐⭐
  # ⭐⭐⭐⭐⭐ **Apple-only 块的类型错**（2026-11-19 CI build300 实证）
  #   ⇒ 那段代码在 `#if canImport(JavaScriptCore) && !os(Linux)` 里 ⇒ **Linux 沙盒门禁编不到** ⭐⭐⭐
  #   ⇒ 我把方法加在【嵌套的 Session】里、调用点却写 `Self.` ⇒ Apple 平台编译失败 ⭐⭐⭐
  #   ⇒ 静态扫 `Self.<方法>` 的作用域归属 ⇒ **3 秒抓**（不用等 CI 5 分钟）⭐⭐⭐
  "apple-only-typecheck:test/apple-only-typecheck.test.js"
  # ⭐⭐⭐⭐⭐ **「0 个分类」的诊断提示必须【有依据】**（2026-11-19 真机双源对照，用户直接指出「你弄反了」）
  #   ⇒ 🍅大灰狼（**没有** nhAuth 门禁）被误报成「多半是门禁没解锁」⭐⭐⭐
  #   ⇒ 而 🍒NovelHub（**真有**门禁）反而没说（因为查错了槽）⭐⭐⭐
  #   ⇒ 现在：① 依据【源自己的 jsLib】判有没有门禁 ② 解锁态查【两个】槽 ⭐⭐⭐
  "explore-diagnose-hint:test/explore-diagnose-hint.test.js"
  # ⭐⭐⭐⭐⭐ **整源密码门禁的整链复现**（①表单值→loginInfo→②unlockAll→③落槽→④灌引擎→⑤合并→⑥nhAuth 放行）⭐⭐⭐
  #   ⇒ 每环【真跑】（用产物 jsLib 里抽出的站方真身）⇒ 断在哪一环一目了然 ⭐⭐⭐
  "auth-gate-chain:test/auth-gate-chain.test.js"
  # ⭐⭐⭐⭐⭐ **柴阅移植契约**（2026-11-21）⭐⭐⭐
  #   ⇒ 钉死：包结构 / 柴阅两套语义 / 宿主走 WebBook / 不再回传变量 / store 映射 / kinds 适配 ⭐⭐⭐
  "chaiyue-port-contract:test/chaiyue-port-contract.test.js"
  # ⭐⭐⭐⭐⭐ **发现页筛选栏的「选中 ⇒ 生效」整条链**（2026-11-21 真机「筛选键没用」实证）⭐⭐⭐
  #   ⇒ 三个静默断点：① infoMap 没传 ② 柴阅 exploreKinds 命中缓存 ③ App 侧 kindsCache 不失效 ⭐⭐⭐
  "filter-action-wiring:test/filter-action-wiring.test.js"
  # ⭐⭐⭐⭐⭐ **筛选变量的【写入 ⇒ 站方读回】必须【真跑】**（2026-11-21 真机「筛选键没用」二次实证）⭐⭐⭐
  #   ⇒ 上一轮只补了 `infoMap` ⇒ 没生效 ⇒ 因为 UI 走的是「轻阅自己写 paramKey」那条路 ⭐⭐⭐
  #   ⇒ 而站方 exploreUrl 读的是站方变量整串里的 **`src`** ⇒ 轻阅写的 `find_source` **它不读** ⭐⭐⭐
  #   ⇒ 本门禁用 **swiftc 编 App 的真文件** 真跑一遍「写入 → 站方读回」⇒ 门禁变红 ⇒ App 一定有问题 ⭐⭐⭐
  "filter-var-roundtrip:test/filter-var-roundtrip.test.js"
  # ⭐⭐⭐⭐⭐ **登录面板的「行」必须能求值出来**（2026-11-21 真机「登录界面没按钮」实证）⭐⭐⭐
  #   ⇒ 站方 loginUi 常是 `@js:` 薄壳 ⇒ 静态解析失败 ⇒ 面板空白 ⇒ **一个按钮都没有** ⭐⭐⭐
  #   ⇒ 柴阅的 `resolveLoginRows` 会求值它 ⇒ 行拿得到（★ 真跑探针在 CI 上验）⭐⭐⭐
  "login-rows-wiring:test/login-rows-wiring.test.js"
  # ⭐⭐⭐⭐⭐ **登录配套设施（柴阅 ReaderPlatform）必须真的接上**（2026-11-21 移植）⭐⭐⭐
  #   ⇒ 柴阅把「浏览器/验证码/后台渲染/toast」交给宿主 ⇒ 轻阅之前**没实现** ⇒ **静默失败** ⭐⭐⭐
  #   ⇒ 聚合源的「🍅番茄登录 / 🔐注册书源 / 🏝用户后台」全是浏览器流程 ⇒ 浏览器不工作 ⇒ **登录永远失败** ⭐⭐⭐
  "login-platform-wiring:test/login-platform-wiring.test.js"
  # ⭐⭐⭐⭐⭐ **explore 的「0 本」必须能【定责】**（2026-11-21 真机「书单 0 本」实证）⭐⭐⭐
  #   ⇒ 以前只有一句「书单 0 本」⇒ 分不清「站方没数据 / 规则没匹配上 / URL 错了」⭐⭐⭐
  #   ⇒ 现在：引擎在**同一次请求**里带回诊断 ⇒ UI 的提示**带原因** ⇒ 一眼定责 ⭐⭐⭐
  "explore-diag-attribution:test/explore-diag-attribution.test.js"
  # ⭐⭐⭐⭐⭐ **条件编译块的 import 完整性**（2026-11-21 移植柴阅的真实事故）⭐⭐⭐
  #   ⇒ 柴阅的 `Digests` 拆文件时漏了 `import CommonCrypto` ⇒ **Linux 沙盒编不到** ⭐⭐⭐
  #   ⇒ 沙盒门禁全绿 ⇒ 直到 CI 才报「cannot find 'CC_SHA224' in scope」⭐⭐⭐
  #   ⇒ 正解：**静态扫**（用了某框架的符号 ⇒ 该文件必须 import 它）⇒ Apple-only 错误也能在沙盒抓 ⭐⭐⭐
  "conditional-import-gate:test/conditional-import-gate.test.js"
  "workflow-yaml-gate:test/workflow-yaml-gate.test.js"
  # ⚠️ **explore-kinds-parity 已删**（2026-11-21）：它是【旧引擎 normalizeKinds 的 oracle 对拍】⭐⭐⭐
  #   ⇒ 旧引擎已换成柴阅 ⇒ **对拍对象不存在了** ⇒ 前提消失 ⇒ 删 ⭐⭐⭐
  #   ⇒ 覆盖改由：① 柴阅自带的权威测试（CI 上跑）② `chaiyue-port-contract` 钉契约 ⭐⭐⭐
  "explore-paging-glass:test/explore-paging-glass.test.js"
  # ⭐⭐⭐⭐ **适配规则库（热更新）**（2026-12-25 用户：「为什么不能热更新 app 规则，建个临时规则库更新进去不行吗」）
  #   ⇒ 远端 sources/qireaderlite-compat.json 的 pre/post 脚本，引擎在 JSPrelude 之后 / jsLib 之后执行
  #   ⇒ 真跑 prelude + pre + 假 jsLib + post：Build / okhttp 覆盖 / java.* 默认值必须生效；接线与指纹也钉住 ⭐⭐⭐⭐
  "source-compat:test/source-compat.test.js"
  # ⭐⭐⭐⭐⭐ **书源工具箱**（规则调试器 + AI 书源生成器 + 规则库安全网）（2026-12-25）
  #   ⇒ 引擎有 ruleDebug/ruleFetch 出口、宿主有 op、UI 有入口、AI 生成器能解能校验
  #   ⇒ 远端规则库每条都必须带签名（改了不重签 ⇒ 门禁红）
  "source-toolbox:test/source-toolbox.test.js"
  "video-sources:test/video-sources.test.js"
  "video-login:test/video-login.test.js"
  "pinyin-ruby:test/pinyin-ruby.test.js"
  "reader-ink:test/reader-ink.test.js"
  "reader-change-source:test/reader-change-source.test.js"
  "eye-care:test/eye-care.test.js"
  "background-tasks:test/background-tasks.test.js"
  "notice-center:test/notice-center.test.js"
  "auto-update-download:test/auto-update-download.test.js"
  "p3-rest:test/p3-rest.test.js"
  "p1p2-rest:test/p1p2-rest.test.js"
  "p4:test/p4.test.js"
  "p4b:test/p4b.test.js"
  "live-activity:test/live-activity.test.js"
  "share-extension:test/share-extension.test.js"
  "ai-source-tools:test/ai-source-tools.test.js"
  # ⭐⭐⭐⭐⭐ **站方能力面体检 + 柴阅 store 映射层的【行为级】验证**（2026-11-30 重建）⭐⭐⭐⭐⭐
  #   用户要求（2026-10-27）：「以后这种源能直接用，别只有这几个源能用」⇒ **不能逐源适配**
  #   ⇒ 拿真实语料（125 源 + 聚合源）扫出「站方用到的 API 面」⇒ 跟实现对账 ⇒ 缺口必须登记 ⭐⭐⭐
  #   ⚠️⚠️ **为什么重建**：老版扫的是**老引擎的 JS**（`QiReaderLite/Resources/engine/*.js`）
  #     ⇒ 那些文件在 **build331 清老引擎残留时已被物理删除** ⇒ 老门禁从此每次都崩在 ENOENT
  #     ⇒ 而且**它没注册进本文件** ⇒ ⇒ **这条链的审计事实上死了半年，没人发现** ⭐⭐⭐⭐⭐
  #   ⇒ 现在实现面改扫**柴阅的 Swift 实现**（权威）+ **真编真跑**验映射层 + **宿主 Slot 覆盖完备性**
  #     （Slot case 名单由**编译出的探针**给 ⇒ 加了新 case 立刻被抓 ⇒ 守住 build297–302 那个坑）⭐⭐⭐
  "station-capability-audit:test/station-capability-audit.test.js"
  # ⭐⭐⭐⭐⭐ **站方线路（sourceHosts）+ 401 鉴权引导 + 自检面板的「假错误」**（2026-11-30）⭐⭐⭐⭐⭐
  #   真机自检面板实锤：「新引擎跑「sourceHosts」失败：engineFailed("新引擎不支持「sourceHosts」这个操作")」
  #   ⇒ **柴阅没有这个 op** ⇒ 宿主还在调老引擎的 op ⇒ `try?` 吞掉 ⇒
  #     **线路测速 / 自动挑快线路 / 登录面板选线 三处静默残废** ⇒ 站方线路挂了也没法换 ⭐⭐⭐
  #   ⇒ 修：用柴阅**公开的 `web.evalJS`** 跑一次 jsLib ⇒ 读到站方的线路量（hosts 数组 / getHosts()）⭐⭐⭐
  #   ⇒ 另：401/403 的归因必须带**可操作的下一步**（去该源登录面板取 token）⇒ 判定抽到
  #     `ExploreDiagnostics`（纯逻辑 ⇒ **门禁真跑** ⇒ 不会假绿）⭐⭐⭐⭐⭐
  #   ⇒ 另：封面「已取消」不再判成「失败」⇒ 自检面板的错误计数干净下来⭐⭐⭐
  "source-host-token:test/source-host-token.test.js"
  # ⭐⭐⭐⭐⭐ **登录界面必须是【柴阅形态】，且轻阅的能力一个都不许丢**（2026-12-01）⭐⭐⭐⭐⭐
  #   用户原话：「把登录界面的 ui 搬搬完啊，怎么只有按钮搬了，还有登录界面那些以前的东西全删了」
  #   ⇒ 事实：柴阅的 `LoginForm` 是**整页**（大标题 + 卡片 + 按钮网格 + 底部吸底主按钮条），
  #     而轻阅只 vendor 了**表单那一块** ⇒ 外面套着自己的壳（NavigationStack + 导航标题 + 「好」）
  #     ⇒ 两个标题、底部条不吸底、嵌套滚动 ⭐⭐⭐
  #   ⇒ 修：柴阅表单成为**唯一滚动容器**，轻阅的能力走三个插槽（extraActions / extraCards / bottomLeading）
  #   ⇒ 插槽在包里**默认空** ⇒ 柴阅原版行为一字不变 ⭐⭐⭐
  "reader-login-ui:test/reader-login-ui.test.js"
  # ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **登录页的【书源事件总线】必须整条接通**（2026-12-01）⭐⭐⭐⭐⭐⭐⭐⭐⭐
  #   用户现象：「登录界面有些按钮是进去子菜单的」⇒ 点平台按钮**没反应** ⇒ 要重进登录才切得过去⭐⭐⭐
  #   根因（三段链）：① 站方 `nhMenuGo` ⇒ `source.put(nhMenuTag)` + `java.reLoginView()` + `java.upUiData()`
  #     ② 引擎：`upUiData` 是**安卓的名字**（柴阅只注册 `upLoginData` ⇒ 站方那句抛异常且被 try/catch 吞掉）
  #     ③ 宿主：**从来没注册过引擎事件回调** ⇒ 通知打到空气 ⇒ 登录页不换行 ⭐⭐⭐
  #   ⇒ 修：引擎补 `upUiData` 别名 + 宿主 `LoginEventBus` + 登录页监听（重画行 / 写表单值）⭐⭐⭐
  #   ⇒ 门禁：**行为级**（Linux 编 Swift 真跑总线 ⇒ 计数必须单调递增）+ 10 条变异对照 ⭐⭐⭐
  "login-event-bus:test/login-event-bus.test.js"
  # ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **登录态不能被并发的 op 吃掉**（2026-12-01 真机实证）⭐⭐⭐⭐⭐⭐⭐⭐⭐
  #   用户现象：「有些书源登录是有了，但是是概率性的，第二次点进去又变回原样了」⭐⭐⭐
  #   ⇒ 根因：柴阅的 `state.loginInfo`/`.variable` setter **无条件整份写穿** ⇒ 登录页同时跑好几个 op
  #     ⇒ **先开始的 op 后结束 ⇒ 旧快照盖掉新值** ⇒ 表现正好是「概率性」⭐⭐⭐
  #   ⇒ 修：写穿改成【按键级保守合并】（旧快照吃不掉新登录态；站方 logout 仍生效）⭐⭐⭐
  #   ⇒ 门禁**行为级**（Linux 编 Swift 真跑合并逻辑）+ 4 条变异对照 ⭐⭐⭐
  "login-state-persistence:test/login-state-persistence.test.js"
  "reader-settings:test/reader-settings.test.js"
  "reader-api-surface:test/reader-api-surface.test.js"
  # ⭐⭐⭐⭐⭐ **正文阅读界面 = 柴阅那套**（2026-11-25 接柴阅阅读器）⭐⭐⭐⭐⭐
  #   ⇒ 老阅读器（我们自研的原生分页 / 滚动 / WebView）**整套删掉** ⇒ 正文界面全部用柴阅的 ⭐⭐⭐
  #   ⇒ 这条门禁是**双向**的：① 老阅读器符号 0 命中 ② 柴阅阅读器必须在 ③ 门禁能红（变异对照）⭐⭐⭐
  # ⭐⭐⭐⭐⭐ **老引擎的残留不许回来**（2026-11-26 用户「把老的引擎代码全删了，只留柴阅的」）⭐⭐⭐⭐⭐
  #   已删：`LegadoEngine/Reference/`（老引擎 LegadoR 的逆向产物）+ 老引擎的 README
  #   ⇒ 门禁钉住「删干净」这件事 ⇒ 下次谁把老东西拷回来，门禁立刻红 ⭐⭐⭐
  "engine-no-legacy:test/engine-no-legacy.test.js"
  # ⭐⭐⭐⭐⭐ **浏览器/验证码必须浮在【阅读器】之上**（2026-11-27 真机「段评要先回详情页」）⭐⭐⭐⭐⭐
  #   根 View 的 sheet 被 fullScreenCover（阅读器）压住 ⇒ 浏览器看不见 ⇒ 必须由阅读器那层承载
  "browser-on-reader:test/browser-on-reader.test.js"
  # ⭐⭐⭐⭐⭐ **柴阅阅读器的【平台守卫】必须自洽**（2026-11-26 CI333c 实锤）⭐⭐⭐⭐⭐
  #   `LegadoEngine` 依赖 `ChaiyueReader` ⇒ macOS/Linux 上也编该模块 ⇒
  #   ⇒ 暴露「无守卫文件引用了有守卫文件里的类型」⇒ iOS 界面层平时看不见 ⇒ 只有静态扫描能提前抓
  # ⭐⭐⭐⭐⭐ **登录页必须是【柴阅的登录表单】**（2026-11-27 用户「登录的 ui 也适配柴阅」）⭐⭐⭐⭐⭐
  #   柴阅的观感（卡片化输入项 / 按钮网格 / 图标语义 / 底部主按钮 / 网页登录）+
  #   **轻阅的真机修复一个都不能丢**（落盘 / 番茄兜底 / 退出登录 / 引擎急救 / 状态检测 / 站方原文）
  "reader-chaiyue-login:test/reader-chaiyue-login.test.js"
  # ⭐⭐⭐⭐⭐ **阅读器启动链不许有「必崩写法」**（2026-11-28 · 真机「点开始阅读闪退」）⭐⭐⭐⭐⭐
  "reader-launch-hardening:test/reader-launch-hardening.test.js"
  # ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **【隔离铁律】跨隔离边界的闭包参数，隔离必须由【类型】承载**（2026-11-29）⭐⭐⭐⭐⭐⭐⭐⭐⭐
  #   真机 build335 闪退的**真正根因**：@MainActor 闭包被塞进 nonisolated `@Sendable` 参数
  #   ⇒ 编译器插 `assumeIsolated` 桥接 thunk ⇒ 在后台 `OperationQueue` 上执行 ⇒ 隔离断言炸 ⇒ 💥 闪退 ⭐⭐⭐
  #   ⇒ 这条门禁**用 Swift 编译器当裁判**：危险形态必须编译不过 / 生产形态 SIL 里必须 0 处 `@isolated(any)` ⭐⭐⭐
  #   ⇒ 上一版门禁钉的是「闭包体写法」，**已被真机证伪** ⇒ 这条是它的替代品 ⭐⭐⭐
  "isolation-type-gate:test/isolation-type-gate.test.js"
  # ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **阅读器启动链不许再挂「后台回调型子系统」**（2026-11-30）⭐⭐⭐⭐⭐⭐⭐⭐⭐
  #   build335 闪退的**共因层**：`AppModel.init` 的**默认参数**构造 `LocalVoiceStore()`
  #   ⇒ 一个跟「读书」毫无关系的**语音包下载器**被挂在读书的启动链上 ⇒ 它炸，阅读器就炸 ⭐⭐⭐
  #   ⇒ build337 把它改成**懒加载** ⇒ 语音包子系统**彻底离开**「点开始阅读」的启动路径 ⭐⭐⭐⭐⭐
  #   ⇒ 另拆两处同款地雷（`SystemVoiceEngine` / `PCMCollector` 在后台线程上被调 ⇒ 必须 nonisolated）⭐⭐⭐
  #   ⇒ 判据由 **Swift 编译器当裁判**（与生产同款 `-default-isolation MainActor`）⭐⭐⭐⭐⭐
  "reader-startup-isolation:test/reader-startup-isolation.test.js"
  "reader-platform-guards:test/reader-platform-guards.test.js"
  "reader-chaiyue-host:test/reader-chaiyue-host.test.js"
  # ⭐⭐⭐⭐⭐ **柴阅的【图标资源】与【外观切换】必须真的能用**（2026-11-26 真机反馈）⭐⭐⭐⭐⭐
  #   ① 悬浮栏图标全没了 / 主题小页纸糊了 ⇒ 柴阅图标是**自绘资源**（`cy.*.symbolset` + `Theme-*`）
  #      ⇒ 只搬 Swift 源码、没搬资源 ⇒ 那个图标就空白 ⇒ 门禁钉「资源与 IconNames 一一对应」
  #   ② 日/夜切不动、③ 浅色主题切不动 ⇒ 根因同一个：轻阅根部强制深色 vs 柴阅的外观切换**打架**
  #      ⇒ 门禁钉「apply() 不改窗口」+「宿主阅读器施加 preferredColorScheme」
  "reader-chaiyue-assets-appearance:test/reader-chaiyue-assets-appearance.test.js"
  # ⭐⭐⭐⭐⭐ **柴阅的【内置主题包】**（2026-11-26 用户拍板「要」）⭐⭐⭐⭐⭐
  #   7 个 .chaiyuetheme（11 MB）⇒ 柴阅上游自己没给「一键装」的界面 ⇒ 轻阅新增这一栏
  #   ⇒ 门禁钉「包在 / 找得到 / 装得进 / 点得着」四条，缺一条这功能就是坏的
  "reader-chaiyue-preset-themes:test/reader-chaiyue-preset-themes.test.js"
  # ★★★★★ **柴阅主题功能（编辑器+管理）+ 发现页改版 + 全局主题**（2026-12-05）★★★★★
  "theme-editor-and-global-theme:test/theme-editor-and-global-theme.test.js"
  # ⭐⭐⭐⭐⭐ **柴阅的【漫画阅读器】**（2026-11-26 用户「把漫画阅读器也搬过来」）⭐⭐⭐⭐⭐
  #   漫画的图 = 章节正文里的 <img> ⇒ 数据链本来就通；缺的是界面层 + 「站方 book.type 被丢掉」这个断点
  #   ⇒ 门禁钉「文件在 / 宿主能开 / 启动通道 / 会话能造 / type 不丢 / 详情页分流」六条
  "reader-chaiyue-comic:test/reader-chaiyue-comic.test.js"
  "reader-pageturn:test/reader-pageturn.test.js"
  # ★★★★★ **翻页预览动画 + 错位图标 + 阅读器返回手势**（2026-12-05 用户报的三件事）★★★★★
  #   ⇒ 错位三条带要显示页面对应那一截；水波波前必须 Animatable；左缘返回手势★★★★★
  "reader-preview-and-backgesture:test/reader-preview-and-backgesture.test.js"
  # ⭐⭐⭐ 2026-12-06 用户：「详情页进阅读界面加个转场动画」+「打开书本一样的动画」+「上滑返回退出动画也要有」·「缩小飞回封面」
  "reader-open-close-flight:test/reader-open-close-flight.test.js"
  # ⭐⭐⭐ 2026-12-06 用户：「页面进出动画也要有」（全部 push 页面）· 发现页那套【不许动】
  "page-zoom-transitions:test/page-zoom-transitions.test.js"
  # ⭐⭐⭐ 2026-12-06 用户：「搜索框有bug，打字会自动断掉」（发现页那个搜索框）· Material 打断输入法 + 打字时别重排卡片
  "glass-text-input:test/glass-text-input.test.js"
  # ⭐⭐⭐ 2026-12-08 用户：「漫画阅读，滑动感觉有点不顺畅」· 条漫 + 一顿一顿（掉帧）
  "comic-scroll-smoothness:test/comic-scroll-smoothness.test.js"
  # ⭐⭐⭐⭐⭐ 2026-12-10 用户：「漫客栈图片出不来」⇒ 取图必须看得见 + 不会无限转圈（诊断 + 超时）
  "comic-image-diagnostics:test/comic-image-diagnostics.test.js"
  # ⭐⭐⭐⭐⭐ 2026-12-10 用户：「漫客栈图片出不来」⇒ 书源侧：图片必须带站方登录 Cookie（LOGINSIGN）
  #   ⇒ 源级 header 只在正文请求时命中 mkz 域名 ⇒ 取图（走图床域名）拿不到登录态 ⇒ 付费章的图被拒
  "novelhub-mkz-image-cookie:test/novelhub-mkz-image-cookie.test.js"
  # ★★★★★ 2026-12-10 用户三条：① 引擎改名「流光引擎」（去掉柴阅等字样）
  #   ② 阅读页日夜切换【两个方向都要有动画】（原来只有日间→夜间有）
  #   ③ 退出阅读弹「是否加入书架」，加入后保存阅读进度
  "reader-exit-shelf-theme:test/reader-exit-shelf-theme.test.js"
  # ★★★★★ 2026-12-10 用户：「搜索页面的 ui 没适配」⇒ 搜索页必须与发现页同一套玻璃设计
  "search-page-glass-ui:test/search-page-glass-ui.test.js"
  # ⭐⭐⭐ 2026-12-07 用户：「七猫平台正文没有了…发现页翻页也没了」⇒ 七猫接口被站方改了（源侧修）
  "novelhub-qm-paging:test/novelhub-qm-paging.test.js"
  # ⭐⭐⭐⭐⭐ **请求头合并必须大小写不敏感**（2026-12-09 真机「七猫正文常年接口无响应」真凶）⭐⭐⭐⭐⭐
  #   ⇒ 登录头槽的 authorization 与 URL 后缀的 AUTHORIZATION 并存 ⇒ 谁上线看字典遍历顺序（随机）
  #   ⇒ 七猫签名把 AUTHORIZATION=（空）算进去 ⇒ 带上登录 token 就「验签失败」⇒ 正文拿不到 content
  "header-case-collision:test/header-case-collision.test.js"
  # ⭐⭐⭐⭐⭐ **切平台不许把分类缓存清光**（2026-12-09 真机「平台之间切换太慢」）⭐⭐⭐⭐⭐
  #   ⇒ 缓存本来就按平台分键 ⇒ 整源清空 ⇒ 切回访问过的平台也白等 20 秒
  #   ⇒ 这条门禁钉住：键含筛选签名 / 不整源清 / 不 force / 不清空列表 / 失败要清空
  "explore-platform-switch-speed:test/explore-platform-switch-speed.test.js"
  # ⭐⭐⭐⭐⭐ **清单第 15/18 条：温会话复用 + 发现页首屏并行测速**（2026-12-14）⭐⭐⭐⭐⭐
  #   15（高风险）：op 间复用 JSContext ⇒ 必须钉死「按源串行 / op 间清状态 / jsLib 变了丢上下文 /
  #     异常换新会话 / 超时·重置弃用 worker / 排队任务立刻失败」——少一条就是串状态或卡死
  #   18：测速不再挡住 loadKinds；`pingHostsFirstOK` 首个 ok 立即取消其余；后台两轮计分继续修正
  "warm-session-first-ok:test/warm-session-first-ok.test.js"
  # ⭐⭐⭐⭐⭐ **URL 后缀明确给了鉴权头 ⇒ 凭据记忆不许覆盖**（build435 真机「连发现页都没了」的回归）⭐⭐⭐⭐⭐
  #   ⇒ 后缀的空 AUTHORIZATION 被登录头槽的 token 顶掉 ⇒ 七猫验签必失败 ⇒ 发现页/目录/正文全空
  "credential-memory-upstream-parity:test/credential-memory-upstream-parity.test.js"
  # ⭐⭐⭐⭐⭐ **JavaImporter 导进 with 作用域的类必须真的齐**（2026-12-09 真机「七猫正文解密失败」真凶）⭐⭐⭐⭐⭐
  #   ⇒ 我们给 java/java.lang/java.util 套了 __juProxy ⇒ importInto 的 `if (c.__javaName)` 命中桩函数
  #   ⇒ 跳过 for-in ⇒ Base64 / Arrays / String 全丢 ⇒ with 作用域里引用错 ⇒ 解密失败
  #   ⇒ 这条门禁**真跑**：抽 packages 段在 Node 里真导入 + 真做一次 AES-128-CBC 往返
  "java-importer-with-scope:test/java-importer-with-scope.test.js"
  # ⭐⭐⭐⭐⭐ **Hutool StrUtil 必须够用**（2026-12-09 真机「番茄四合一」4 个分类 JSON Parse error: Unexpected EOF）⭐⭐⭐⭐⭐
  #   ⇒ xGorgon 算签名要 StrUtil.reverse ⇒ 垫片没有 ⇒ 落桩返回空串 ⇒ 签名变垃圾 ⇒ 服务器回空体
  #   ⇒ 这条门禁**真跑**：抽 packages 段真导入 + 真算 X-Gorgon + 与 node crypto 参考实现逐字比对 + 真变异
  "hutool-strutil-xgorgon:test/hutool-strutil-xgorgon.test.js"
  # ⚠️⚠️ **reader-native-paging / paging-algorithm 已删**（2026-11-25）⭐⭐⭐
  #   ⇒ 它们钉的是**我们自己那套**分页器（`ReaderPaginator` / `PagedChapterPager`）⭐⭐⭐
  #   ⇒ 那套实现整套删掉了 ⇒ 门禁的前提消失 ⇒ 删（不是放宽）⭐⭐⭐
  #   ⇒ 翻页/排版的覆盖改由：① 柴阅包侧的权威实现 ② `reader-pageturn` + `reader-skin-chaiyue` 钉契约 ⭐⭐⭐
  # ⭐⭐⭐ **主线程门禁**（2026-10-25 真机闪退）：非 @MainActor 的函数碰 UIKit ⇒ 后台线程调到就崩
  "mainactor-ui-guard:test/mainactor-ui-guard.test.js"
  "real-timeout-guard:test/real-timeout-guard.test.js"
  # ⭐⭐⭐⭐⭐ **登录头槽：形态 + 合并优先级**（2026-12-11 真机「登录还是有 bug」根因）⭐⭐⭐⭐⭐
  #   症状：卷云漫记·书影篇 发现页 **403**，而源方面板显示「Token:已就绪 (245)」⇒ 看着像登录成功却读不到数据
  #   根因三条叠加：① 登录头槽【最后】合 ⇒ 槽里**旧值**盖掉源方刚取到的**新 token**
  #             ② 同一个槽**三套语义**（引擎只认 JSON 头表 / 宿主探针只认「名称: 值」行 / 诊断只认裸 token）
  #             ③ 诊断不分形态 ⇒ 对头表误报「不是合法 base64」⇒ 把人带偏
  #   这条门禁钉死：**源级 header 压过登录头槽** + 两份形态判定都在 + 探针与引擎同规则 + 诊断分形态
  "login-header-merge-order:test/login-header-merge-order.test.js"
  # ⭐⭐⭐⭐⭐ **登录框架五件套**（2026-12-11 · 对照 Leaflow）⭐⭐⭐⭐⭐
  #   ① 协议化登录服务层 ② 登录头可视化（可看/可删）③ 网页登录观察 Cookie
  #   ④ 独立登录 WebView（每次新建）⑤ 日志脱敏（唯一出口）
  "login-framework-parity:test/login-framework-parity.test.js"
  # ⭐⭐⭐⭐⭐ **验证码弹窗必须真的把图画出来**（2026-12-12 真机：弹窗把 data URL 当文本显示）⭐⭐⭐⭐⭐
  #   ⇒ 旧实现把 imageURL 塞进 alert.message ⇒ 用户看到一长串 base64 ⇒ 「验证码是啥都不知道」
  "verification-code-dialog:test/verification-code-dialog.test.js"
  # ⭐⭐⭐⭐⭐ **登录体验补全五处**（2026-12-12）：refreshExplore 真刷发现页 / 登录头可编辑 /
  #   打开面板自动检测 / 登录后自动检测 / 验证码带 UA+Referer 且 data URL 不给「换一张」
  "login-polish:test/login-polish.test.js"
  # ⭐⭐⭐⭐⭐ **登录动作的站方反馈不许被丢**（2026-12-12 真机：UAA 点模式按钮全都没反应）⭐⭐⭐⭐⭐
  #   ⇒ 引擎 op 不收 toast + 宿主读错键（messages vs msgs）⇒ 两个洞
  "login-action-feedback:test/login-action-feedback.test.js"
  # ⭐⭐⭐⭐⭐ **漫画滑动的主线程预算**（2026-12-12 用户：「你现在滑动有掉帧」）⭐⭐⭐⭐⭐
  #   ⇒ 比例到手不再整条 reload（标脏 + 合并 + 增量）· 预取按可见窗口去重
  "comic-scroll-layout-budget:test/comic-scroll-layout-budget.test.js"
  # ⭐⭐⭐⭐⭐ **书架的阅读进度要续得上**（2026-12-12 用户：「书架的书不会保存阅读进度」）⭐⭐⭐⭐⭐
  #   ⇒ 覆盖柴阅书架仓时把【章内位置】抹成 0 ⇒ 章对了位置没了 ⇒ 每次回到章首
  "reader-progress-resume:test/reader-progress-resume.test.js"
  # ⭐⭐⭐⭐⭐ **重进书本要回到退出时的页**（2026-12-13 应用层三处竞态：伪回调/丢重建/保护失效）
  "reader-progress-restore-page:test/reader-progress-restore-page.test.js"
  # ⭐⭐⭐⭐⭐ **进度存得准 + 书架点书直接进正文**（2026-12-13 用户两条反馈）
  "reader-shelf-direct-and-exact-resume:test/reader-shelf-direct-and-exact-resume.test.js"
  # ⭐⭐⭐⭐⭐ **Linux 编译门禁**（改了 Core/ 沙盒却全绿 ⇒ 因为它**根本没被编过**）
  #   ⇒ 现在 swiftc 真编 + **链真引擎** ⇒ 3 秒抓到 ⇒ 不用等 5 分钟 CI
  "linux-compile:test/linux-compile-gate.test.js"
  # ⭐⭐⭐⭐⭐ **书山聚合适配门禁**（2026-11-23）
  #   ⇒ 钉死「顶层符号隔离化」的 7 条断言（引用计数守恒 / 幂等 / 非 JS 字段未误改 …）⭐⭐⭐
  #   ⇒ 探针（真引擎真跑）在 **CI（macOS）** 上跑 ⇒ 这里只守**静态**性质 ⭐⭐⭐
  "shushan-adapt:test/shushan-adapt.test.js"
  # ⭐⭐⭐⭐⭐ **Hutool 垫层（`Packages.cn.hutool.*`）必须真的能用**（2026-12-03 真机实证）⭐⭐⭐⭐⭐
  #   真机症状：登录页报 `JS 错误：TypeError: undefined is not an object (evaluating 'Packages.cn.hutool')`
  #   ⇒ 站方新版 jsLib 用了 `Packages.cn.hutool.*` ⇒ 引擎的 Packages 少了 `cn` 这一层
  #   ⇒ **不是个别方法失效，是整个 jsLib 求值中断** ⇒ 站方登录逻辑全废
  #   ⇒ 本门禁**把 JSPrelude.swift 里的前奏脚本原文抽出来在 Node 里真跑**
  #   ⇒ 真值来自 Node crypto（不是被测代码自证）⇒ 摘要/HMAC/AES/base64 逐个对真值
  #   ⇒ 外加：未知 Hutool API 必须降级（不许打死 jsLib）+ 原有五个前缀不许被改坏
  "packages-hutool:test/packages-hutool.test.js"
  # ⭐⭐⭐⭐⭐ **发现页「分类」胶囊上的人头图标＝【这个书源有登录选项】**（2026-12-03 用户截图）⭐⭐⭐⭐⭐
  #   ⇒ 判据抽成 Core 的纯函数（SourceLoginOptions）⇒ 发现页图标与详情页「登录」行**共用一份** ⇒ 不会漂
  #   ⇒ 门禁：静态（图标在胶囊里/在文字左边/有条件）+ ★ 真跑真值表（6 格）⭐⭐⭐
  "explore-login-badge:test/explore-login-badge.test.js"
  # ⭐⭐⭐⭐⭐⭐⭐ **凭据必须落进【源变量】**（2026-12-03 用户「token 都要保存进源变量里」）⭐⭐⭐⭐⭐⭐⭐
  #   ⇒ 旧实现只在「站方变量是标量」时补写、且**写死 token 键** ⇒ **只有 UAA 能用**
  #   ⇒ 别的源（NovelHub 读 nhUaaToken…）⇒ 令牌没进源变量 ⇒ **重启后掉登录** ⭐⭐⭐
  #   ⇒ 现在：落点键由**站方 jsLib 实际读的凭据键**决定 + **每种形态都落** + 登录信息也落 ⭐⭐⭐
  #   ⇒ 门禁：★ 真跑真值表 + ★ **拿真实书源**逐个验「凭据键全覆盖」⭐⭐⭐
  # ⭐⭐⭐⭐⭐⭐⭐ **书源变量【每项一键】+ 凭据键让位 + 自动迁移**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
  #   ⇒ 用户原话：「把轻阅自己的关于登录的设置比如源变量这些全部删掉，把柴阅的都搬过来」
  #   ⇒ 书源变量从「一整份 JSON map」改成**柴阅那样「每项一个键」** ⇒ 整份覆盖/截断/合并冲突**结构上消失**⭐⭐⭐
  #   ⇒ 顺带：① 保守合并**对凭据键让位**（换了令牌能写进盘）② 老键**自动迁移**（老用户不用重新登录）⭐⭐⭐
  "source-storage-unify:test/source-storage-unify.test.js"
  # ⭐⭐⭐⭐⭐ **批4 四功能**（2026-12-16 用户「都要」）⭐⭐⭐⭐⭐
  #   ① 本地导入 TXT/EPUB（编码探测/分章兜底/EPUB 解包/书架直读/文件分流）
  #   ② 横屏双页（双栏排版/偶数页对齐/右栏绘制点击/设置暴露）
  #   ③ 猜你喜欢（最近读过的作者→同源搜书→剔书架已有；行有 cardAppear）
  #   ④ 书源二维码（生成容量守卫/相机扫码/相册识码兜底/导入同一条路）
  "batch4-local-dual-guess-qr:test/batch4-local-dual-guess-qr.test.js"
  # ⭐⭐⭐⭐⭐ **批5 两功能**（2026-12-16 用户「都要」）⭐⭐⭐⭐⭐
  #   ① WebDAV 备份恢复（协议动作/信封验明正身/原子落盘/二次确认/本地兜底）
  #   ② 桌面小组件（真 WidgetKit target/App Group 两侧一致/快照+重载/嵌入 PlugIns）
  "batch5-webdav-widget:test/batch5-webdav-widget.test.js"
  # ⭐⭐⭐⭐⭐ **三条翻页 bug 修复**（2026-12-16 真机 build891「自动/音量键/横屏翻页不奏效」）⭐⭐⭐⭐⭐
  #   ① 翻页钩子防丢（原生 update 重接 + 网页拆毁不清钩子）② 音量键监听加固 ③ 诊断日志
  "turn-hook-volume-landscape-fix:test/turn-hook-volume-landscape-fix.test.js"
  # ⭐⭐⭐⭐⭐ **自动翻页条按钮点得动 + 横屏支持取证**（2026-12-16 build892 真机反馈）⭐⭐⭐⭐⭐
  #   ① 热区 contentShape 在 padding 之前（命中区不吞控制条）② readerAutoTurnVisible 双保险 ③ 横屏配置+无转向锁
  "autoturn-bar-hittable:test/autoturn-bar-hittable.test.js"
  # ⭐⭐⭐⭐⭐ **横屏双页「开关直转」**（2026-12-16 用户：「开启直接进横屏双页，关掉回到竖屏」）⭐⭐⭐⭐⭐
  #   ① requestGeometryUpdate 开⇒横/关⇒竖 ② 开关变化/开书/合书三处接线 ③ 双栏判定与开关 UI 不坏
  "dualpage-orientation-switch:test/dualpage-orientation-switch.test.js"
  # ⭐⭐⭐⭐⭐ **本地书路径「沙盒搬家」兜底**（2026-12-16 真机「本地阅读正文出不来」）⭐⭐⭐⭐⭐
  #   升级/重装后容器 UUID 变 ⇒ 旧绝对路径失效 ⇒ resolvedURL 按文件名回 root 兜底
  "local-book-path-relocate:test/local-book-path-relocate.test.js"
  # ⭐⭐⭐⭐⭐ **全源搜索并发上限**（2026-12-16 真机「搜索全部书源死机闪退」）⭐⭐⭐⭐⭐
  #   每源一 Task 全量并发 ⇒ 同步引擎阻塞几百条 GCD 线程 ⇒ 线程爆炸被系统杀
  #   ⇒ 滑动窗口 3 并发 + 边搜边上屏 + 进度 x/y
  "search-all-sources-concurrency:test/search-all-sources-concurrency.test.js"
  # ⭐⭐⭐⭐⭐ **批6 三件套**（2026-12-17 用户拍板：点击区域自定义 / 书源健康看板 / 页眉页脚自定义）⭐⭐⭐⭐⭐
  #   ① 三区动作按设置分发（老开关优先）② 健康档案+3并发检测+搜索跳过失效源 ③ 槽位组合（脚本优先）④ 同键零桥接
  "batch6-tapzones-health-chrome:test/batch6-tapzones-health-chrome.test.js"
  # ⭐⭐⭐⭐⭐ **批6 真机两条回归**（2026-12-17：网页主题点击区域不生效 / 跟随系统不跟随）⭐⭐⭐⭐⭐
  #   ① 三区设置下发进 JS cfg，R.hit/tap 都按 zoneAct 分发 ② plist 删 UIUserInterfaceStyle=Light ③ runtime JS 语法
  "batch6fix-webtap-systemscheme:test/batch6fix-webtap-systemscheme.test.js"
  # ⭐⭐⭐⭐⭐ **宿主 cookie 罐落盘 + 启动回灌**（2026-12-17 真机「网页登录重启掉登录」真凶）⭐⭐⭐⭐⭐
  #   起点 ywkey/ywguid 是会话 cookie ⇒ HTTPCookieStorage 只存内存 ⇒ 重启即失
  #   ⇒ 每次写罐后整罐序列化落盘（persist）+ 启动回灌（restore）⇒ 门禁 + 变异一起钉住 ⭐⭐⭐
  "cookie-jar-persistence:test/cookie-jar-persistence.test.js"
  "cookie-pin-csrf:test/cookie-pin-csrf.test.js"
  # ⭐⭐⭐⭐⭐ **loginInfo 槽物理形态 = 单密文**（2026-12-17 build905「Token 那栏会掉」）⭐⭐⭐⭐⭐
  #   ⇒ 明文/双密文就地归一；readSlot 透传密文给引擎；writeSlot 先解再写穿；
  #   ⇒ loginInfo(for:) 解密后解析；setLoginInfoValue 加密落盘（正则钉 + 变异8全红）⭐⭐⭐
  "login-info-cipher-form:test/login-info-cipher-form.test.js"
  # ⭐⭐⭐⭐⭐ **进源上锁（app 锁）**（2026-12-17 build907 用户：「我想要进源上锁，app锁」）⭐⭐⭐⭐⭐
  #   ⇒ 发现页点书源卡片 ⇒ 锁门（SourceEntryLockView）⇒ 应用锁开着先过 Face ID/Touch ID/密码；
  #   ⇒ 没过验证 ExploreView 不实例化；zoom/cardAppear 原样；退后台重新上锁（正则钉 + 变异11全红）⭐⭐⭐
  "source-entry-lock:test/source-entry-lock.test.js"
  # ⭐⭐⭐⭐⭐ **段评三症修复**（2026-12-17 build908 用户：「点了没反应 / 弹窗加载不了 / 标识都没有」）⭐⭐⭐⭐⭐
  #   ⇒ 气泡认 onClick、img 的 onClick 属性合成点按脚本；浏览器首次加载带书源登录头（浮层+完整两条链）；
  #   ⇒ 地址剥 ,{选项} + 百分号编码兜底（正则钉 + 行为模拟 + 变异9全红）⭐⭐⭐
  "paragraph-comment-fixes:test/paragraph-comment-fixes.test.js"
  # ⭐⭐⭐⭐⭐ **书源编辑器**（2026-12-18 用户拍板：「1.书源编辑器」）⭐⭐⭐⭐⭐
  #   ⇒ app 内改 JSON（原档优先/等宽/关纠错）+ 保存与导入同一条路（archive:false + importSources）
  #   ⇒ 单源守卫 + 换URL删旧 + 保存并测试闭环 + 两条入口带 store（正则钉 + 行为模拟 + 变异）⭐⭐⭐
  "source-editor:test/source-editor.test.js"
  # ⭐⭐⭐⭐⭐ **每日金句**（2026-12-18 用户拍板：「2.书架每日金句，点击切换按钮切换」）⭐⭐⭐⭐⭐
  #   ⇒ 池≥30 + 双取模索引 + 翻日偏移归零 + 书架卡片弹簧过渡（动画不砍）
  #   ⇒ 正则钉 + current/advance 真值表真跑 + 变异 ⭐⭐⭐
  "daily-quote:test/daily-quote.test.js"
  # ⭐⭐⭐⭐⭐ **每日金句 · AI 即兴**（2026-12-18 用户拍板：「那内置个小型 ai 随机生成呗」）⭐⭐⭐⭐⭐
  #   ⇒ 系统端侧 FoundationModels（零包体）+ 可用性守卫 + 失败/老设备无缝回落本地池
  #   ⇒ 不署名真人 + 输出净化/当天缓存真值表真跑 + 书架弹簧动画两条路 + 变异 ⭐⭐⭐
  "quote-ai:test/quote-ai.test.js"
  # ⭐⭐⭐⭐⭐ **每日金句 · 在线一言**（2026-12-18 用户拍板：「那就做 1 吧」）⭐⭐⭐⭐⭐
  #   ⇒ 国行实证 deviceNotEligible（Apple 智能走千问扩展）⇒ 在线一言（Hitokoto）优先
  #   ⇒ 三级链：在线 ⇒ AI ⇒ 本地池；出处/净化/当天缓存真值表真跑 + 书架接线 + 变异 ⭐⭐⭐
  "quote-remote:test/quote-remote.test.js"
  # ⭐⭐⭐⭐⭐ **段评协议补全**（2026-12-18 用户：「段评有多少协议，全部补全」）⭐⭐⭐⭐⭐
  #   ⇒ 标记协议 7 种钉住 + java.qread（轻阅读探针）+ startBrowserDp 分流阅读浮层
  #   ⇒ source.putLoginInfoMap 合并路 + 站方 jsLib 沙盒真跑 + 体检台账一致 + 变异 ⭐⭐⭐
  "paragraph-comment-protocols:test/paragraph-comment-protocols.test.js"
  # ⭐⭐⭐⭐⭐ **NovelHub（Nvoe）UAA 自动续期适配**（2026-12-19 用户：「Nvoe 这个书源里面的 uaa 自动续期适配一下」）⭐⭐⭐⭐⭐
  #   ⇒ 引擎认 URL 选项 requestTimeout（秒，>0 生效；未指定保持全局 30s）⇒ UAA 搜索慢线 6s 快速失败，
  #     失败驱动的「重领令牌 + 重试原请求」才有预算跑；真源续期链 vm 沙盒真跑（401/403空体/自动登录/关开关）+ 变异 ⭐⭐⭐
  "uaa-auto-renew:test/uaa-auto-renew.test.js"
  # ⭐⭐⭐⭐⭐ **NovelHub 全量源发现页提速适配**（2026-12-19 用户：「这个源好好适配一下，发现页加载进不去很慢很慢」）⭐⭐⭐⭐⭐
  #   ⇒ 引擎认 URL 选项 timeout（秒，requestTimeout 优先）+ 源级 header timeout（毫秒→秒兜底）+ buildRequest 优先级；
  #     真源发现页默认「全部」零联网即开（爱丽丝/起点探针收窄到仅本平台），vm 沙盒真跑 exploreUrl + 变异 ⭐⭐⭐
  "novelhub-explore-speed:test/novelhub-explore-speed.test.js"
  # ⭐⭐⭐⭐⭐ **发现页死线探针不许翻倍干等**（2026-12-19 用户 build932 后仍报「打开加载还是很慢，只有这个源」+32s 录屏）⭐⭐⭐⭐⭐
  #   ⇒ 引擎超时单独归类 RuleError.timeout（HTTP 按 NSURLErrorTimedOut 分流）+ java.ajax 超时不重试
  #     （其余 GET 失败照旧重试一次，站方静默语义不变）；真源 /discovestyle 与七猫动态分类探针带 timeout:6，
  #     vm 真跑：死线一次失败立刻换线钉活线、全死 12s 预算收手回静态 + 变异 ⭐⭐⭐
  "ajax-timeout-no-retry:test/ajax-timeout-no-retry.test.js"
  # ⭐⭐⭐⭐⭐ **发现页书单先行**（2026-12-19 用户 build933 后：「点进去还是要加载十几秒，最少先把进去的那个平台加载出来先，然后再慢慢加载别的」）⭐⭐⭐⭐⭐
  #   ⇒ 每源持久化上次选中分类；进页/换源先并行拉该分类的书（首屏=书单一个请求），分类/筛选后台补齐；
  #     分类失败不抹已出的书；busy 双旗不提前撤骨架；行为模拟并行 vs 串行首屏时刻 + 变异 ⭐⭐⭐
  "explore-books-first:test/explore-books-first.test.js"
  # ⭐⭐⭐⭐⭐ **发现页整套 UI 先行**（2026-12-19 用户澄清：「先把一个平台加载好先，筛选键这些都要加载完才出来」）⭐⭐⭐⭐⭐
  #   ⇒ 分类+筛选+选中落盘（键=kindsCacheKey）；进页/换源/切平台立刻摆出当前平台整套 UI，
  #     站方 JS 后台补齐；切平台 kickoff 带 selected 守卫；行为模拟筛选键 t=0 可见 + 变异 ⭐⭐⭐
  "explore-ui-first:test/explore-ui-first.test.js"
  # ⭐⭐⭐⭐⭐ **红果短剧接入 + App 播放通道**（2026-12-19 用户：「这个是红果的接口，你看下能接入吗，可以的话在导航栏再开一栏」；
  #   后「给我替换成 zfdang/hongguo-open-player 吧，现在这个点击播放提示匿名额度不够」）⭐⭐⭐⭐⭐
  #   ⇒ 目录/分集留 SDK 0.4.1；播放换 zfdang App 通道纯 Swift 移植（ttEncrypt 注册 + Argus/Ladon 签名取址
  #     + 全线路空响应换设备重试 + CENC 整集解密 + 缓存 4 集 + 预取下一集）；第五栏「短剧」动画不砍；
  #     常量/结构钉死 + 换设备/选流/白名单/缓存行为模拟 + swiftc 真编译向量对拍 + 变异 ⭐⭐⭐
  "hongguo-tab:test/hongguo-tab.test.js"
  # ⭐⭐⭐⭐⭐ **NovelHub 切平台/进页卡死闪退**（2026-12-19 用户：「nove 那个书源有时候切换平台或进去会导致 app 卡死闪退」）⭐⭐⭐
  #   根因：站方变量形态静态扫描（1.08M 字符 jsLib ⇒ 0.27s/次）被 @MainActor 的 seed 每 op 重跑
  #   ⇒ 切平台 ≥4 op 连发 ⇒ 主线程秒级冻结 ⇒ watchdog 0x8BADF00D 杀 App ⭐⭐⭐
  #   ⇒ 扫描结果缓存（O(1) 快路径 + invalidate 连带清）+ 首扫后台预热 + 调用点顺序钉死；
  #     swiftc 真编译 + 真源 jsLib 扫描计数 + 编译变异 ⭐⭐⭐
  "novelhub-station-var-cache:test/novelhub-station-var-cache.test.js"
  # ⭐⭐⭐⭐⭐ **NovelHub 进发现页卡死闪退（第二轮）**（2026-12-20 用户：「进发现页还是会卡死闪退…
  #   我切后台之前 app 已经卡死了，点啥都没反应」⇒ 主线程被阻塞 ⇒ watchdog 杀 ⇒ 冷启动）⭐⭐⭐
  #   ⇒ ① ExploreView.withTimeout 旧 TaskGroup 超时形同虚设 ⇒ 真 TimeoutGate 闸门
  #     ② 退后台/内存告警 ⇒ dropAllSessions（优雅退役 ⇒ 防 jetsam）
  #   ⇒ 调用点正则 + 变异 + swiftc 真编译（卡死 work 准时超时 / 池退役语义）+ 编译变异 ⭐⭐⭐
  "novelhub-background-reclaim:test/novelhub-background-reclaim.test.js"
  # ⭐⭐⭐⭐⭐ **UserDefaults 热路径**（同上根因链的主修）：migrateLegacyVarsIfNeeded 每次
  #   source.get 都 dictionaryRepresentation 全量复制（NovelHub 每 op 几十上百次 × 几 MB）
  #   ⇒ malloc 风暴 + 锁争用 ⇒ 主线程冻死 ⭐⭐⭐
  #   ⇒ 迁移守卫（每源每启动一次）+ noteKeyWritten 键成员缓存 + 签名/引擎枚举走缓存
  #     + explore.kinds 磁盘缓存上限 16 + 备份恢复 resetMigrationGuard
  #   ⇒ 正则 + 变异 + swiftc 真编译真 SourceVariables 行为真跑（8MB defaults 300 读 < 2s）
  #     + 编译变异（删守卫 / note 空操作 ⇒ 必须红）⭐⭐⭐
  "userdefaults-hotpath:test/userdefaults-hotpath.test.js"
  # ⭐⭐⭐⭐⭐ **MotionEngine 动画引擎 G1–G7**（2026-12-20 动画引擎 1B）⭐⭐⭐⭐⭐
  #   ⇒ 8 单元签名/引擎接入/两条踩坑修法（G1）+ withAnimation 白名单（G2）
  #     + 默认 full/阈值（G3）+ 禁 blur/drawingGroup（G4）+ Trace 全覆盖（G5）
  #     + CA 登记表/1A 全关/隔一帧提交（G6）+ 纯逻辑层 swiftc 真编真跑（G7）
  #   ⇒ 既有动画四门禁保持绿不削弱；本门禁是加的 ⭐⭐⭐
  "motion-engine:test/motion-engine.test.js"
  # ⭐⭐⭐⭐⭐ **柴阅 vendor 改动必须登记 diff**（2026-12-15）⭐⭐⭐⭐⭐
  #   ⇒ 清单里的每个 vendor 文件头注释都要有登记段 + 提到关键标识 ⇒ 「头注释说谎」也红
  "vendor-diff-registration:test/vendor-diff-registration.test.js"
  # ⭐⭐⭐⭐⭐ **图片 / 纹理引擎（ImageEngine）**（2026-12-21 · ①）⭐⭐⭐⭐⭐
  #   ⇒ 像素预算按屏宽推 / 两级缓存 / 预取去重 / CoverLoader 只剩门面
  "image-engine:test/image-engine.test.js"
  # ⭐⭐⭐⭐⭐ **观测引擎（Observability）**（2026-12-21 · ③）⭐⭐⭐⭐⭐
  #   ⇒ 五域一条时间线 + 发布构建零明细 + 热路径节流
  "observability:test/observability.test.js"
  # ⭐⭐⭐⭐⭐ **线路调度引擎（HostScheduler）**（2026-12-21 · ②）⭐⭐⭐⭐⭐
  #   ⇒ 线路健康表 + 选线按健康排序 + 连挂进冷却
  "host-scheduler:test/host-scheduler.test.js"
  # ⭐⭐⭐⭐⭐ **登录凭据存 Keychain**（2026-07 · 移植 Yuedu-reader）⭐⭐⭐⭐⭐
  #   ⇒ 「网页登录后登录信息保存不了，尤其重启后」的根因：以前落在 UserDefaults
  "login-keychain-persistence:test/login-keychain-persistence.test.js"
  # ⭐⭐⭐ **书源视频播放**（2026-12-21）：解析器四形态 + 播放页 + 两个入口分流 + 不引柴阅短剧页
  "source-video-player:test/source-video-player.test.js"
  # ⭐⭐⭐⭐⭐ **AI 接入 · DeepSeek**（2026-12-24 用户：「那就接入你的 DeepSeek 吧」）⭐⭐⭐⭐⭐
  #   ⇒ OpenAI 兼容 /chat/completions（默认 api.deepseek.com/v1 · deepseek-chat）
  #   ⇒ Key 只存 Keychain（不进 UserDefaults/日志）、没开/没 key 不发请求、划词解释输入截断 1200 字
  #   ⇒ 设置页入口 + AI 设置页（开关/预设/Key/测试连接）+ 阅读器划词钩子（vendor 登记）
  "ai-deepseek:test/ai-deepseek.test.js"
  # ⭐⭐⭐⭐⭐ **网页主题划词菜单**（2026-12-24 用户：「正文长按文字弹出的是系统的窗口」= 网页主题不适配）⭐⭐⭐⭐⭐
  #   ⇒ baseCSS 关原生 user-select + 自己算 Range/CSS Highlight + 页内 #pickmenu（AI 解释/复制/划线）
  #   ⇒ post('textAction') ⇒ Swift 复用原生 TextAction；长按在 JS（lpTimer 420ms）⇒ 各翻页模式都有效
  "web-theme-pick:test/web-theme-pick.test.js"
  # ⭐⭐⭐⭐⭐ 网页主题合书不重排 + 进度必落盘（build 1054 · 2026-12-28 用户上滑返回报告）
  "web-theme-progress:test/web-theme-progress.test.js"
  # ⭐⭐⭐⭐⭐ 网页主题「退出记住第几章第几页，重进直接翻到那一页」（build 1061 · 2026-12-29）
  "web-theme-page-anchor:test/web-theme-page-anchor.test.js"
  # ⭐⭐⭐⭐⭐ 粘贴/导入新代码必须能覆盖旧源（build 1059 · 用户「覆盖不了旧源，提示未变」）
  "source-import-overwrite:test/source-import-overwrite.test.js"
  # ⭐⭐⭐⭐⭐ 搬 Leaflow 的调试页（build 1065 · 用户：「把你自己的这套去掉，检测全操它的」）⇒ SourceDebugView/ViewModel/Logger/DebugCapture
  "source-debug:test/source-debug.test.js"
  # ⭐⭐⭐⭐⭐ Leaflow 测试模块原样移植（build 1071 · 用户：「测试模块包括它的 ui」）⇒ SourceFullTestView.swift
  "source-fulltest:test/source-fulltest.test.js"
  # ⭐⭐⭐⭐⭐ 缓存好的书离线也能开（build 1073 · 用户：「缓存好的书籍，没有网络的情况下会跳转到详情页…」）
  "offline-open-cache:test/offline-open-cache.test.js"
  # ⭐⭐⭐⭐⭐ 少数分类 ≠ 结果坏（build 1074 · 用户：「类型切换完，小筛选键总是出不来，分类按钮也点不开」）
  "explore-few-kinds:test/explore-few-kinds.test.js"
  # ⭐⭐⭐⭐⭐ 详情页：类型加「视频」档 + 目录卡片移到简介下面 + 元数据补全改百度（build 1080）
  "detail-video-and-toc:test/detail-video-and-toc.test.js"
  # ⭐⭐⭐⭐⭐ 书源页：+ 工具面板（替代 24 项系统 Menu）+ 书源卡片逐个弹（build 1081）
  "source-tools-and-stagger:test/source-tools-and-stagger.test.js"
  # ⭐⭐⭐⭐⭐ 更新日志「新版本有什么」+ 首次启动新手引导 3 步（build 1083）
  "whatsnew-onboarding:test/whatsnew-onboarding.test.js"
  # ⭐⭐⭐⭐⭐ 统一骨架屏 + 听书源播放页（build 1084）
  "skeleton-audio:test/skeleton-audio.test.js"
  # ⭐⭐⭐⭐⭐ 书源体检落盘不占主线程（build 1085 · 滑动卡死根因）
  "health-save-perf:test/health-save-perf.test.js"
  # ⭐⭐⭐⭐⭐ 合并源（App 端虚拟聚合源，发现页「平台」切子源）+ build 1087
  "aggregate-source:test/aggregate-source.test.js"
  # ⭐⭐⭐⭐⭐ 健康看板检测不卡（检测中不重排/不拷贝 + 体检不写分类缓存）+ build 1090
  "health-check-jank:test/health-check-jank.test.js"
  # ⭐⭐⭐⭐⭐ 全局主题补全（预设强调色 / 壁纸遮罩可调 / 内置壁纸 10 套）+ build 1092
  "app-theme-plus:test/app-theme-plus.test.js"
  # ⭐⭐⭐⭐⭐ 栖阅主题包（.qitheme）导入：背景/强调色/深浅遮罩/字体/Tab 图标 + build 1093
  "qitheme-import:test/qitheme-import.test.js"
)
TOTAL_PASS=0
TOTAL_FAIL=0
CRASHED=()
NOSUMMARY=()
FAILED=()
SKIPPED=()

printf "%-24s %-22s %s\n" "门禁" "结果" "备注"
printf "%s\n" "────────────────────────────────────────────────────"

for entry in "${GATES[@]}"; do
  name="${entry%%:*}"
  file="${entry#*:}"
  if [ ! -f "$file" ]; then
    printf "%-24s %-22s %s\n" "$name" "缺文件" "$file"
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("$name")
    continue
  fi

  # 活体测试（打真服务器）会偶发抖动 → 失败重试一次再判
  out="$(node "$file" 2>&1)"
  rc=$?
  case "$name" in
    live-*|fq-login)
      if [ "$rc" -ne 0 ]; then
        sleep 5
        out="$(node "$file" 2>&1)"
        rc=$?
      fi
      ;;
  esac

  # ① 先判崩溃（崩了就不会有汇总行）
  #    ⚠️ 不能拿 "Error" 裸匹配 —— 测试用例名里就有「→ Error」这种字样
  #    （jsoup-xpath 的 '[xpath] $$$$ → Error'），会把好门禁误判成崩了。
  #    只认**真异常**的样子：xxxError: / 行首 Error: / ENOENT:
  crash="$(printf '%s' "$out" \
    | grep -oE '(ReferenceError|SyntaxError|TypeError|RangeError|ENOENT|Cannot find module)[^\\n]{0,80}' \
    | head -1)"
  if [ -z "$crash" ]; then
    crash="$(printf '%s' "$out" | grep -oE '^[[:space:]]*Error:[^\\n]{0,80}' | head -1 | sed 's/^[[:space:]]*//')"
  fi
  if [ -n "$crash" ]; then
    printf "%-24s %-22s %s\n" "$name" "💥 崩了" "$(printf '%s' "$crash" | cut -c1-60)"
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    CRASHED+=("$name")
    continue
  fi

  # ② 读汇总行
  #    格式有好几种，统一认「通过数」和「失败数」这一对：
  #       通过 48 / 失败 0        （jsoup-xpath 等）
  #       37 通过 / 0 失败        （e2e / rules）
  #       通过 20 失败 0          （engine-packages 等）
  read -r p f <<< "$(printf '%s' "$out" | python3 test/parse-summary.py)"

  if [ -z "${p:-}" ]; then
    # ③ 没有汇总行 → 可疑，不算通过
    skipped="$(printf '%s' "$out" | grep -c '跳过\|skip' || true)"
    if [ "$skipped" -gt 0 ]; then
      printf "%-24s %-22s %s\n" "$name" "⏭ 跳过" "没有汇总行（站方抖动/缺本机依赖）"
      SKIPPED+=("$name")
    else
      printf "%-24s %-22s %s\n" "$name" "⚠️ 无汇总" "疑似提前退出"
      TOTAL_FAIL=$((TOTAL_FAIL+1))
      NOSUMMARY+=("$name")
    fi
    continue
  fi

  TOTAL_PASS=$((TOTAL_PASS + p))
  # ⭐⭐⭐ **「通过 0 项」= 门禁在演戏**（2026-10-24 真机教训）
  #   一条断言都没跑 ⇒ 它什么都没验 ⇒ 却显示成 ✅ ⇒ **假绿**
  #   （真机炸出「登录界面没了 / 打开登录卡死」时，沙盒里好几个门禁正是 0 项通过 ⭐⭐⭐）
  #   ⇒ 现在：**0 项 ⇒ 判失败**（宁可红，也别假装验过）⭐
  #   ⚠️ **但要分清两种 0 项**：
  #     ① 门禁自己**明说**「站方限流/环境不行，本次跳过」⇒ 那是**环境跳过**（不算门禁坏）
  #     ② 一声不吭地 0 项 ⇒ 门禁坏了（断言被清空了 / 文件没跑到）⇒ **失败** ⭐
  if [ "$p" -eq 0 ] && [ "$f" -eq 0 ]; then
    if printf '%s' "$out" | grep -q '跳过\|skip'; then
      printf "%-24s %-22s %s\n" "$name" "⏭ 环境跳过" "0 项（门禁明说环境不行 ⇒ 没验到，不算通过）"
      SKIPPED+=("$name")
    else
      printf "%-24s %-22s %s\n" "$name" "⚠️ 空门禁" "通过 0 项（一条断言都没跑 ⇒ 没验到）"
      TOTAL_FAIL=$((TOTAL_FAIL+1))
      FAILED+=("$name")
    fi
    continue
  fi
  if [ "$f" -gt 0 ] || [ "$rc" -ne 0 ]; then
    printf "%-24s %-22s %s\n" "$name" "❌ 有失败" "通过 $p / 失败 $f"
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("$name")
  else
    printf "%-24s %-22s %s\n" "$name" "✅" "通过 $p / 失败 $f"
  fi
done

printf "%s\n" "────────────────────────────────────────────────────"

# ── 变异测试（shell 层）：⭐⭐⭐ **规则分段 trim**（2026-12-05 漫画源根因）──
if git diff --quiet -- LegadoEngine/ 2>/dev/null; then
  if bash test/mutation-rule-segment-trim.sh > /tmp/mutation-trim.out 2>&1; then
    printf "%-24s %-22s %s\n" "变异(规则分段trim)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-trim.out | tail -1)"
    MP="$(grep -oE '通过 [0-9]+' /tmp/mutation-trim.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
  else
    printf "%-24s %-22s %s\n" "变异(规则分段trim)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-trim.out | tail -1)"
    grep -E "✗" /tmp/mutation-trim.out | head -5
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("变异(规则分段trim)")
  fi
else
  printf "%-24s %-22s %s\n" "变异(规则分段trim)" "⚠️ 跳过" "LegadoEngine/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(规则分段trim)")
fi

# ── 变异测试（shell 层）：⭐⭐⭐ **引擎替换契约**（2026-11-19）──
#   ⇒ 把新引擎接线的「变量回传 / op 接线 / SPM 依赖」改坏 ⇒ 门禁必须红（证明门禁有牙齿）⭐⭐⭐
#   ⇒ 变异脚本会**真的改源码** ⇒ 跑之前必须 commit（否则改坏的东西会留在工作区）⭐⭐⭐
if git diff --quiet -- QiReaderLite/ 2>/dev/null; then
  if bash test/mutation-engine-replacement.sh > /tmp/mutation-repl.out 2>&1; then
    printf "%-24s %-22s %s\n" "变异(引擎替换)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-repl.out | tail -1)"
    MP="$(grep -oE '通过 [0-9]+' /tmp/mutation-repl.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
  else
    printf "%-24s %-22s %s\n" "变异(引擎替换)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-repl.out | tail -1)"
    grep -E "✗" /tmp/mutation-repl.out | head -5
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("变异(引擎替换)")
  fi
else
  printf "%-24s %-22s %s\n" "变异(引擎替换)" "⚠️ 跳过" "QiReaderLite/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(引擎替换)")
fi

# ── 变异测试（shell 层）：⭐⭐⭐⭐⭐ **引擎包编译失败必须被抓住**（2026-11-24 build318 实证）──
#   ⇒ 原来的 `swift build … | tail -3` **把引擎的编译失败吞掉了**（管道退出码 = tail 的）⭐⭐⭐
#   ⇒ 门禁拿**旧 .swiftmodule** 继续编 App ⇒ **全绿** ⇒ ⇒ 我改的引擎文件**根本没被编过** ⭐⭐⭐
#   ⇒ ⇒ 同样的错只能等 CI 才发现（build318 就这么挂了一轮）⭐⭐⭐
#   ⇒ 本变异把引擎改坏 ⇒ 门禁**必须红** ⇒ 复原 ⇒ 必须绿 ⭐⭐⭐
# ⚠️⭐⭐⭐ **守卫只看【源码目录】**（2026-11-29）⭐⭐⭐
#   ⇒ `LegadoEngine/Package.resolved` 会被 `swift build` **顺手改格式**（SwiftPM 版本差异）
#   ⇒ 那**不是源码改动** ⇒ 不该把整个 `LegadoEngine/` 判成脏 ⇒ 否则所有引擎侧变异**全被跳过** ⭐⭐⭐
if git diff --quiet -- LegadoEngine/Sources/ LegadoEngine/Package.swift 2>/dev/null; then
  if bash test/mutation-engine-build-gate.sh > /tmp/mutation-engbuild.out 2>&1; then
    printf "%-24s %-22s %s\n" "变异(引擎编译)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-engbuild.out | tail -1)"
    MP="$(grep -oE '通过 [0-9]+' /tmp/mutation-engbuild.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
  else
    printf "%-24s %-22s %s\n" "变异(引擎编译)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-engbuild.out | tail -1)"
    grep -E "✗" /tmp/mutation-engbuild.out | head -5
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("变异(引擎编译)")
  fi
else
  printf "%-24s %-22s %s\n" "变异(引擎编译)" "⚠️ 跳过" "LegadoEngine/Sources/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(引擎编译)")
fi

# ── 变异测试（shell 层）：⭐⭐⭐⭐⭐ **登录头槽：形态 + 合并优先级**（2026-12-11 真机「登录还是有 bug」）──
#   ⇒ 四个变异 = 四种「把这次修复改回去」：槽挪回最后合 / 裸凭据也注入 / 探针自己解析 / 诊断不分形态
#   ⇒ 变异脚本会**真的改源码** ⇒ 跑之前必须 commit（否则改坏的东西会留在工作区）⭐⭐⭐
if git diff --quiet -- LegadoEngine/ QiReaderLite/ test/ 2>/dev/null; then
  if bash test/mutation-login-header-merge-order.sh > /tmp/mutation-lh.out 2>&1; then
    printf "%-24s %-22s %s\n" "变异(登录头形态)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-lh.out | tail -1)"
    MP="$(grep -oE '通过 [0-9]+' /tmp/mutation-lh.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
  else
    printf "%-24s %-22s %s\n" "变异(登录头形态)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-lh.out | tail -1)"
    grep -E "✗" /tmp/mutation-lh.out | head -5
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("变异(登录头形态)")
  fi
else
  printf "%-24s %-22s %s\n" "变异(登录头形态)" "⚠️ 跳过" "LegadoEngine/ QiReaderLite/ test/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(登录头形态)")
fi

# ── 变异测试（shell 层）：⭐⭐⭐⭐⭐ **登录框架五件套**（2026-12-11 · 对照 Leaflow）──
#   ⇒ 五个变异 = 五种「把这次接的东西改回去」：直连 SourceService / 删掉登录头删除 /
#     浏览器不回报 Cookie / WebView 改共享 / appendLog 不脱敏 ⇒ 必须全红 ⭐⭐⭐
if git diff --quiet -- QiReaderLite/ test/ 2>/dev/null; then
  if bash test/mutation-login-framework-parity.sh > /tmp/mutation-lfp.out 2>&1; then
    printf "%-24s %-22s %s\n" "变异(登录框架)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-lfp.out | tail -1)"
    MP="$(grep -oE '通过 [0-9]+' /tmp/mutation-lfp.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
  else
    printf "%-24s %-22s %s\n" "变异(登录框架)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-lfp.out | tail -1)"
    grep -E "✗" /tmp/mutation-lfp.out | head -5
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("变异(登录框架)")
  fi
else
  printf "%-24s %-22s %s\n" "变异(登录框架)" "⚠️ 跳过" "QiReaderLite/ test/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(登录框架)")
fi

# ── Swift 原生层：swiftc 真编真跑（Core/ 是纯 Foundation → 沙盒里能跑）──
# ⚠️ 这一步是「引擎能力用 Swift 写」能落地的**前提**：
#    能力写在 Swift 里，就得能在沙盒里验（3 秒出结果，不用等 CI）。
# ⚠️⚠️ **别在这里判断 swiftc 在不在**（2026-10-21 踩过）：
#    外层只认 `/tmp/swift/usr/bin/swiftc`，而沙盒**会把 /tmp 清掉**；
#    toolchain 装在 `<repo>/../.toolchain/swift` 时 ⇒ 外层判「没装」⇒ **直接跳过**
#    ⇒ run-swift-tests.sh 根本没被调用 ⇒ 报「全绿」但一行 Swift 都没编 ⭐
#    ⇒ 判断逻辑必须**只有一份** ⇒ 统一交给 run-swift-tests.sh，它自己会明确打印原因。
if bash test/run-swift-tests.sh > /tmp/swift-tests.out 2>&1; then
  if grep -q '没找到 swiftc' /tmp/swift-tests.out; then
    printf "%-24s %-22s %s\n" "swift 原生层" "⚠️ 跳过" "没装 swiftc（见 test/run-swift-tests.sh 里的安装提示）"
    SKIPPED+=("swift-原生层")
  else
    printf "%-24s %-22s %s\n" "swift 原生层" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/swift-tests.out | tail -1)"
    SWIFT_PASS="$(grep -oE '通过 [0-9]+' /tmp/swift-tests.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${SWIFT_PASS:-0}))
  fi
else
  printf "%-24s %-22s %s\n" "swift 原生层" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/swift-tests.out | tail -1)"
  grep -E "✗|error:" /tmp/swift-tests.out | head -5
  TOTAL_FAIL=$((TOTAL_FAIL+1))
  FAILED+=("swift-原生层")
fi

printf "%s\n" "────────────────────────────────────────────────────"

# ── 变异测试（shell 层）：把实现改坏 ⇒ 门禁必须红 ──
# ⭐⭐⭐⭐⭐ **「凭据双写」已升级为「凭据落源变量」通则**（2026-12-03）
#   ⇒ 旧的 `mutation-credential-mirror.sh`（钉的是「只落标量 + 写死 token 键」那套）
#     连同它钉的旧行为一起作废（★ 那条旧规则正是「只有那一个源能用」的根因）⭐⭐⭐
#   ⇒ 现在由 `mutation-credential-vault.sh`（在下面那个变异循环里）盯新的通则 ⭐⭐⭐

# ── 变异测试（shell 层）：⭐⭐⭐⭐⭐ **阅读器启动链 / 隔离铁律**（2026-11-29）──
#   ⇒ 上一版门禁钉的是「闭包体写法」，**已被真机 .ips 证伪**（build335 照那条改 ⇒ 栈帧逐帧未变）⭐⭐⭐
#   ⇒ 这一版钉「隔离必须由【类型】承载」，并用 **Swift 编译器当裁判**（危险形态必须编译不过）⭐⭐⭐
#   ⇒ 但门禁若没牙齿，改回去就等于没修 ⇒ 必须证明它能红 ⭐⭐⭐
#   ⚠️ 变异脚本会**真的改源码** ⇒ 跑之前必须 commit（否则改坏的东西会留在工作区）⭐⭐⭐
if git diff --quiet -- LegadoEngine/Sources/ 2>/dev/null; then
  for mv in "启动加固:mutation-reader-launch-hardening.sh" "隔离类型:mutation-isolation-type-gate.sh" "启动隔离:mutation-reader-startup-isolation.sh" "站方能力:mutation-station-capability-audit.sh" "线路与鉴权:mutation-source-host-token.sh" "登录界面:mutation-reader-login-ui.sh" "登录事件:mutation-login-event-bus.sh" "登录态:mutation-login-state-persistence.sh" "Hutool垫层:mutation-packages-hutool.sh" "漫画分流:mutation-reader-chaiyue-comic.sh" "取图诊断:mutation-comic-image-diagnostics.sh" "漫客图Cookie:mutation-novelhub-mkz-image-cookie.sh" "引擎改名与日夜动画:mutation-reader-exit-shelf-theme.sh" "搜索页玻璃UI:mutation-search-page-glass-ui.sh" "发现页图标:mutation-explore-login-badge.sh" "存储统一:mutation-source-storage-unify.sh" "Cookie写回:mutation-cookie-jar-writeback.sh" "站方静默:mutation-station-silence-visibility.sh" "网页登录:mutation-web-login-without-ui.sh" "java.util容器:mutation-java-util-collections.sh" "站方标量:mutation-station-variable-scalar.sh" "单层玻璃:mutation-glass-single-layer.sh" "适配规则库:mutation-source-compat.sh" "安全网:mutation-compat-safety.sh" "章节整理:mutation-chapter-layout.sh" "书内搜索:mutation-book-offline.sh" "AI问答与摘要:mutation-book-qa.sh" "书摘与年度报告:mutation-quote-report.sh" "青少年模式与生词本:mutation-teen-vocab.sh" "离线镜像与取色:mutation-mirror-tone.sh" "批注本:mutation-reader-notes.sh" "影视来源:mutation-video-sources.sh" "影视登录:mutation-video-login.sh" "汉字注音:mutation-pinyin-ruby.sh" "手写批注:mutation-reader-ink.sh" "阅读器换源:mutation-reader-change-source.sh" "用眼提醒:mutation-eye-care.sh" "后台任务:mutation-background-tasks.sh" "通知中心:mutation-notice-center.sh" "自动追更:mutation-auto-update-download.sh" "P3剩余六项:mutation-p3-rest.sh" "P1P2余项:mutation-p1p2-rest.sh" "P4九项:mutation-p4.sh" "P4补余:mutation-p4b.sh" "灵动岛:mutation-live-activity.sh" "分享扩展:mutation-share-extension.sh" "AI修源工具:mutation-ai-source-tools.sh" "背景CA化:mutation-backdrop-ca.sh"; do
    mname="${mv%%:*}"; mfile="${mv#*:}"
    if bash "test/$mfile" > "/tmp/mutation-$mname.out" 2>&1; then
      printf "%-24s %-22s %s\n" "变异($mname)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' "/tmp/mutation-$mname.out" | tail -1)"
      MP="$(grep -oE '通过 [0-9]+' "/tmp/mutation-$mname.out" | tail -1 | grep -oE '[0-9]+')"
      TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
    else
      printf "%-24s %-22s %s\n" "变异($mname)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' "/tmp/mutation-$mname.out" | tail -1)"
      grep -E "✗" "/tmp/mutation-$mname.out" | head -5
      TOTAL_FAIL=$((TOTAL_FAIL+1))
      FAILED+=("变异($mname)")
    fi
  done
else
  printf "%-24s %-22s %s\n" "变异(启动加固)" "⚠️ 跳过" "LegadoEngine/Sources/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(启动加固)")
  printf "%-24s %-22s %s\n" "变异(隔离类型)" "⚠️ 跳过" "LegadoEngine/Sources/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(隔离类型)")
fi

# ── 变异测试（shell 层）：⭐⭐⭐ **MotionEngine 动画引擎**（2026-12-20 动画引擎 1B）──
#   ⇒ 九个变异：删引擎调用/删隔一帧/改签名/白名单外 withAnimation/阈值 0/
#     加 blur/删打点/塞 CA 登记表/改坏无障碍规则 ⇒ 门禁必须逐一红 ⭐⭐⭐
#   ⚠️ 变异脚本会真的改源码 ⇒ 跑之前必须 commit ⭐⭐⭐
if git diff --quiet -- QiReaderLite/ test/ 2>/dev/null; then
  if bash test/mutation-motion-engine.sh > /tmp/mutation-motion.out 2>&1; then
    printf "%-24s %-22s %s\n" "变异(动画引擎)" "✅" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-motion.out | tail -1)"
    MP="$(grep -oE '通过 [0-9]+' /tmp/mutation-motion.out | tail -1 | grep -oE '[0-9]+')"
    TOTAL_PASS=$((TOTAL_PASS + ${MP:-0}))
  else
    printf "%-24s %-22s %s\n" "变异(动画引擎)" "❌ 有失败" "$(grep -oE '通过 [0-9]+ / 失败 [0-9]+' /tmp/mutation-motion.out | tail -1)"
    grep -E "✗" /tmp/mutation-motion.out | head -5
    TOTAL_FAIL=$((TOTAL_FAIL+1))
    FAILED+=("变异(动画引擎)")
  fi
else
  printf "%-24s %-22s %s\n" "变异(动画引擎)" "⚠️ 跳过" "QiReaderLite/ test/ 有未提交改动（变异脚本会改源码 ⇒ 先 commit）"
  SKIPPED+=("变异(动画引擎)")
fi

printf "%s\n" "────────────────────────────────────────────────────"



# ── ⭐⭐⭐⭐⭐ **收尾：退出码必须【如实反映失败数】**（2026-12-01 实证）⭐⭐⭐⭐⭐
#   ⚠️⚠️⚠️ **为什么必须修**（这是一条**假绿**的老毛病）⭐⭐⭐⭐⭐
#   ⇒ 以前这个脚本**跑完就 exit 0**（压根没有退出码判断）⭐⭐⭐
#   ⇒ 于是「全量门禁 EXIT=0」这句话**永远是真的** ⇒ **跟失败数毫无关系** ⭐⭐⭐
#   ⇒ 实测：build342 的交付说明写「全量门禁 EXIT=0 全绿」，
#     而实际上有 **3 个门禁是红的**（`login-rows-wiring` / `explore-diag-attribution` /
#     `explore-paging-glass`）⇒ 那句「全绿」是**不实**的 ⭐⭐⭐
#   ⇒ 正解：**有失败就 exit 1** ⇒ 「EXIT=0」从此才有意义 ⭐⭐⭐
printf "%s\n" "────────────────────────────────────────────────────"
printf "总计：通过 %s / 失败 %s / 跳过 %s\n" "$TOTAL_PASS" "$TOTAL_FAIL" "${#SKIPPED[@]}"
if [ "${#CRASHED[@]}" -gt 0 ]; then
  printf "崩溃：%s\n" "${CRASHED[*]}"
fi
if [ "${#NOSUMMARY[@]}" -gt 0 ]; then
  printf "无汇总行（疑似提前退出）：%s\n" "${NOSUMMARY[*]}"
fi
if [ "$TOTAL_FAIL" -gt 0 ]; then
  printf "❌ 失败项：%s\n" "${FAILED[*]}"
  exit 1
fi
if [ "${#SKIPPED[@]}" -gt 0 ]; then
  printf "⚠️ 跳过项（不算通过）：%s\n" "${SKIPPED[*]}"
fi
printf "✅ 全部通过\n"
exit 0
