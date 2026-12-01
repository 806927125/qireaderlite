# 交付说明 · build343 —— 登录页接上【书源事件总线】⇒ 站方二级菜单切得过去

> build 号 **342 → 343** ｜ 交付物：`QingYue-build343.zip` / `QingYue-build343-noprov.zip`
> 日期：2026-12-01 ｜ 上一版：build342（登录页恢复玻璃 · 柴阅原样）
> 本版 = **接手「另一个并行窗口」那条线**（柴阅书源详情面板 + 源变量面板 + 登录事件总线）

---

## 0. 一句话

你说的「**登录界面有些按钮是进去子菜单的**」——点了没反应、要重进登录才切得过去——**真凶找到了**：站方脚本换菜单靠 `java.reLoginView()`，而轻阅**从来没注册过引擎的事件回调**，通知打到空气。这一版把这条链接上：**引擎补 `upUiData` 别名 → 宿主接住事件 → 登录页收到就换行**。

顺带做两件事：**「变量设置」挪回书源详情面板**（层级归位，和你截图里的一致），以及**修一条长期假绿的门禁**（详见第 4 节，这条挺重要）。

---

## 1. ⭐⭐⭐⭐⭐ **根因：三段链，每一段都静默失效**

你截图里那个登录页，平台按钮（UAA / 爱丽丝 / 大灰狼系…）点下去**什么都不发生**。查下来是这条链：

| 段 | 本来该怎样 | 实际 | 症状 |
|---|---|---|---|
| ① **站方脚本** | `nhMenuGo(tag)` ⇒ `source.put("nhMenuTag", tag)`（写进登录信息，落盘）＋ `java.reLoginView()`（要求重画）＋ `java.upUiData(...)`（往表单写值） | 正常 | — |
| ② **引擎** | `JavaBridge` 把 `reLoginView` / `upLoginData` 注册进 `java` | ⭐ **安卓/Legado 的名字是 `upUiData`**，柴阅只注册了 `upLoginData` ⇒ 站方那句**抛异常** ⇒ 而站方自己 `try/catch` **把异常吞了** ⇒ 外面什么都看不到 | 静默 |
| ③ **宿主** | 注册引擎事件回调 ⇒ 登录页收到就换行 | ⭐ **从来没注册过** ⇒ `.notify(.reLoginView)` **打到空气** ⇒ 登录页不换行 | **点了没反应** |

站方那段代码是这么写的（NovelHub 源里）：

```js
function nhMenuGo(tag) {
  try { source.put("nhMenuTag", String(tag || "main")); } catch (e) { }
  try { java.reLoginView(); } catch (e2) { }
}
```

⇒ `nhMenuTag` 落在**书源变量**里（落盘）⇒ 所以「重新求值一遍 `loginUi`」就能拿到新的子菜单 —— **前提是宿主真的重画了** ⭐⭐⭐

---

## 2. ✅ 这一版改了什么

### ① 引擎侧：`java.upUiData` 作为 `upLoginData` 的**别名**注册

`LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift`

```swift
private static let loginExtensionNames = ["reLoginView", "upLoginData", "upUiData"]
…
for name in ["upLoginData", "upUiData"] {     // ⭐ 同一个循环 ⇒ 行为逐字一致
    Self.define(java, name) { … session.env.notify(.upLoginData(data: changed, sourceKey: session.source.key)) … }
}
```

⚠️ 退出登录上下文时按**同一个名单**删属性 ⇒ `upUiData` 也不会残留。

### ② 宿主侧：注册引擎事件回调 → 交 `LoginEventBus`

`QiReaderLite/Core/ChaiyueRuntime.swift`（`installUI()` 里）：

```swift
environment.setEventHandler { event in
    Task { @MainActor in LoginEventBus.shared.handle(event) }
}
```

`QiReaderLite/Core/LoginEventBus.swift`（新增）：`reloadTick` / `reloadKey`（重画）/ `data` / `dataKey`（写值）。

⚠️ **为什么拆成两个 `@Published`**：站方 `nhSay` 的顺序是**先写值、再重画** ⇒ 若塞进同一个信号，SwiftUI 同一轮只发一次 `onChange` ⇒ **后到的那个会被吞掉** ⇒ 拆开才「一条都不丢」。

### ③ 登录页：订阅总线 ⇒ 重画行 + 写表单值

`QiReaderLite/Features/Sources/SourceLoginSheet.swift`

```swift
.onChange(of: bus.reloadTick) { _, _ in
    guard bus.reloadKey == source.bookSourceUrl else { … return }
    Task { @MainActor in await reloadRows() }      // ⭐ 站方刚生成的行必须赢
}
.onChange(of: bus.data) { _, incoming in
    guard bus.dataKey == source.bookSourceUrl else { … return }
    var merged = values
    for (k, v) in incoming { merged[k] = v }         // ⭐ 只写内存、不落盘（柴阅上游同款）
    values = merged
}
```

⚠️ **重画时必须以站方新行为准**（`loadRows(preferStation: true)`）：初次加载是「静态优先」（静态源秒开），但站方明确要求重画时 ⇒ **站方刚生成的行赢** ⇒ 否则还是旧菜单 ⇒ 看起来接了、其实没生效 ⭐⭐⭐

### ④ 层级归位：「变量设置」回到**书源详情面板**

你最新那两张截图里，「变量设置」在**书源详情面板**（搜索 / 发现 / 分组 / 变量设置 / 登录与设置 / 校验），登录页**没有**它 ⇒ 轻阅以前把它塞在登录表单里是**层级放错的** ⇒ 这一版：

- 登录页**删掉**「变量设置」入口行 + 站方变量编辑器（线路测速 / 本地云端 / 站方变量 JSON）
- 那些能力**整块搬进** `QiReaderLite/Features/Sources/SourceVariablesSheet.swift`（书源详情面板 → 变量设置 ⇒ 变量设置 → 变量设置面板）
- **一个能力都没丢**（变量 / 抓取方式 / 线路测速 / 番茄 sessionid 兜底都还在）

### ⑤ 顺手接手并行窗口的另外两件（已完成接线核对）

- **书源详情面板**（`ChaiyueSourceDetailPanel` = 柴阅 `SourceSheet` 的 UI 移植）：点书源行 ⇒ 弹面板；「启用/停用」挪到**左滑手势**（点行不再干这个，免得跟详情面板打架）
- **引擎侧 `upUiData` 别名**（并行窗口已写好，我核对并纳入门禁）
- 宿主 `Store` 补 `setExploreEnabled` / `setGroup`（柴阅面板的「发现」开关与「分组」行**以前没人能改**）

---

## 3. 📋 门禁

### ① 新增：`test/login-event-bus.test.js`（**52 项**）+ `test/mutation-login-event-bus.sh`（**12 项**）

- **① 引擎侧**：`upUiData` 必须注册、与 `upLoginData` 同一个循环、退出时一并删、两种事件都真的发
- **② 宿主侧**：`installUI()` 必须注册回调、切主线程
- **③ 登录页**：必须监听重画 + 写值、按源键过滤、重画时站方行赢、写值真的并进 `values`
- **④ 层级归位**：登录页不许再有「变量设置」/ `varsBox` / `proxyBinding` / `probeLines`；能力必须在 `SourceVariablesSheet` 里
- **⑤ 接线完整性**：书源列表 → 详情面板 → 变量面板 / 登录面板
- **⑥ ⭐⭐⭐ 行为级**：Linux 上**真编真跑** `LoginEventBus`（13 项）⇒ 计数必须单调递增（否则第二次切菜单就失灵）、键路由、后台线程事件也接得住

**变异对照 12/12 绿**（每个变异都对应一种「把修复改回去」：不注册 `upUiData` / 别名拆两份 / 宿主不注册回调 / 登录页不听重画 / 不听写值 / 重画时站方行不赢 / 写值不并进表单值 / 计数不递增 / 「变量设置」又塞回登录页 / 详情面板不接「变量设置」）⭐⭐⭐

### ② 改：`test/reader-login-ui.test.js`（45 项）

「变量设置」那条断言改成钉**层级归位**（登录页不许有）；能力改查 `SourceVariablesSheet`。

### ③ 改：`test/station-capability-audit.test.js`（15 项）

实现面扫描补上 `define(java: "…")` 与 `loginExtensionNames` ⇒ **`reLoginView` / `upLoginData` / `upUiData` 不再被误登记成缺口**（以前清单说「`reLoginView`【待补】」而它早就实现了 ⇒ **清单在骗人**）。

### ④ ⭐⭐⭐ **CI 实锤的编译错 ⇒ 已修 + 已钉进门禁**

CI 第一轮 run `46592070598` 在「打包」那步红了（编译步骤被 `|| true` 吞了，真正的错在 b.log 里）：

```
ChaiyueSourceDetailPanel.swift:193:29: error: generic parameter 'Value' could not be inferred
ChaiyueSourceDetailPanel.swift:193:68: error: missing argument for parameter 'value' in call
```

**根因不是**详情面板自己写错，而是**我们 vendor 柴阅 `SettingRows.swift` 时漏了上游那一段**：

```swift
// 柴阅上游 App/Sources/Screens/Common/SettingRows.swift
extension SettingRow where Value == EmptyView {
    init(icon: String? = nil, title: String, chevron: Bool = true, tint: Color? = nil) { … value = EmptyView() }
}
```

⇒ 没有它 ⇒ `SettingRow(icon: "key", title: "登录")`（**不传右侧值**）⇒ 泛型 `Value` 推不出来 ⭐⭐⭐
⇒ 正解：**照搬上游那段扩展**（柴阅原版一字不差）⇒ 而不是在自己这边绕 ⭐⭐⭐

CI 第二轮 run `46593747812` 又抓到 **3 类宿主侧错误**（都是新面板里的「柴阅写法」搬到宿主后失效）：

| 错 | 原因 | 修法 |
|---|---|---|
| `value of type 'BookSource' has no member 'groups'` | `groups` 是**柴阅模型**的计算属性；宿主有自己的 `BookSource` | 改用宿主的 `groupPath`（按逗号拆）⇒ 用「、」连接（与柴阅一致） |
| `cannot find 'ChaiyueActionButtonStyle' in scope`（4 处） | 它是 `SourceLoginSheet` 的**嵌套类型** ⇒ 跨文件看不见 | **提到文件级**（新文件 `ChaiyueActionButtonStyle.swift`）⇒ 两个面板共用一份 |
| `'serif' is inaccessible due to 'internal' protection level` | `.serif()` 是**柴阅模块的 internal** 字体扩展 | 改用系统字体 `.system(size: 22, design: .serif)`（观感一致） |

**并把这一类错钉进门禁**（沙盒编不了 SwiftUI ⇒ 只有 CI 能抓 ⇒ 用文本提前钉）：

- `test/login-event-bus.test.js` 新增第 ⑦ 节「柴阅 vendor 完整性」+ 第 ⑧ 节「宿主不许用柴阅 internal API」
  （扫 `.serif(` / `.ui(` / `.num(` / `Tok.` / `Image(icon:` / `.glassCard` / `.glassRow` / `.qSheet` / `.groups` 等 10 类 + 「按钮样式必须是文件级」）⇒ **67 项**
- `test/mutation-login-event-bus.sh` 新增**变异 K**（删掉 vendor 那段扩展）与**变异 L**（宿主又用 `.serif()`）⇒ 门禁必须红（**14/14 绿**）

⚠️ 顺带修**变异脚本自己的一个 bug**：被变异改过的文件没进备份/还原名单 ⇒ 变异 K 跑完**没还原** ⇒ 工作区被改坏 ⇒ 下一个变异在坏基线上跑（实测基线直接红）⇒ 现在 `FILES+=(…)` 补齐，还原已验证 ✓

---

## 4. ⭐⭐⭐⭐⭐ **顺手修了一条【长期假绿】的门禁**（这条你要知道）

跑全量门禁时发现：**`test/run-all-gates.sh` 以前跑完就 `exit 0`** —— 压根没有退出码判断 ⭐⭐⭐

⇒ 于是「**全量门禁 EXIT=0 全绿**」这句话**永远为真**，跟失败数毫无关系 ⇒ **假绿** ⭐⭐⭐
⇒ 实测：build342 的交付说明里写「全量门禁 EXIT=0 全绿」，而实际有 **3 个门禁是红的** ⇒ 那句「全绿」**不实** ⭐⭐⭐

**这一版**：

- 门禁脚本**有失败就 `exit 1`**，并打印「总计 / 失败项 / 崩溃项 / 跳过项」⇒ 「EXIT=0」从此才有意义 ⭐⭐⭐
- 三个红门禁的**陈旧断言**一并归位（代码早改了、断言没跟 ⇒ 门禁一直红）：
  - `login-rows-wiring`：「退出登录」按钮（build340 起改成「当前状态」卡里的 `chaiyueAction`）+ 新增「重画时站方行赢」这条语义
  - `explore-diag-attribution`：判定文案 build338 起搬进纯逻辑层 `ExploreDiagnostics.swift` ⇒ 断言改查那层
  - `explore-paging-glass`：登录页 build339~343 换成柴阅玻璃表单 ⇒ 老断言钉的是轻阅自己那套 ⇒ 改钉「柴阅玻璃 + 不铺不透明底 + 卡片用玻璃色」

---

## 5. ⚠️ **未验证 / 待你真机确认**（如实标注）

| 项 | 状态 |
|---|---|
| **真机点平台按钮能切子菜单** | ⭐ **沙盒编不了 iOS ⇒ 只能靠 CI 编包 + 你真机验**。链路的每一环都做了代码级核对（站方 `nhMenuTag` 落盘 ⇒ 新会话能读到 ⇒ 重画拿到新菜单），但**没有真机跑过** ⭐⭐⭐ |
| 站方「📌 当前状态（点击复制）」那一行能显示出站方写的内容 | 依赖 `upUiData` 别名 + 总线写值（已实现）⇒ **未真机验证** |
| 「变量设置」挪回详情面板后的观感 | 逻辑已改（能力整块搬走）⇒ **未真机验证** |
| CI 编译 | 见第 6 节 |

---

## 6. 📦 交付物与 CI

- `QingYue-build343.zip`（内含 IPA，可直接装机）
- `QingYue-build343-noprov.zip`（去掉描述文件，给想自己签名的场合）
- CI：`main` 推送触发（出 IPA + 跑柴阅引擎的权威测试 + 三个真引擎探针）

**本版实测数据**：

| 项 | 结果 |
|---|---|
| 全量门禁（**最终代码**上跑的） | ⭐ **总计 通过 2415 / 失败 0 / 跳过 0 · EXIT=0**（★ 这次退出码是**有意义**的：脚本已修成「有失败就 exit 1」）⭐⭐⭐ |
| CI run `46624606632` | ⭐ **全绿**（柴阅引擎权威测试 + 5 个真引擎探针 + iOS 编译 + 打包）⇒ **交付产物出自此 run** ⭐⭐⭐ |
| CI run `46627115597` | ⭐ **全绿**（只推了一次门禁判据微调，**App 代码未变**）⭐⭐⭐ |
| 二进制复验 | `CFBundleVersion = 343`；**隔离擦除 thunk = 0**；`glassSurface` 9 符号 / `glassEffect` 74 符号（玻璃完好）；`LoginEventBus` 92 符号；`upUiData` 字面量在二进制里（别名已编译进去）⭐⭐⭐ |
| 新界面进包 | `ChaiyueSourceDetailPanel` 192 / `SourceDetailView` 146 / `SourceVariablesSheet` 177 / `ChaiyueActionButtonStyle` 123 个符号 ⇒ 三个新面板**确实编进 App target** ⭐⭐⭐ |

⚠️ CI 跑的是 **iOS 目标编译**（沙盒只能编 Linux 那部分）⇒ **SwiftUI 层的类型错只有 CI 能抓** ⇒ 这一版的 UI 改动以 CI 结果为准（本次 CI 连抓 **2 轮**编译错，都已修并钉进门禁）。
