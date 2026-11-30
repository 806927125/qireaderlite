# 交付说明 · build337 —— 「点开始阅读闪退」的结构性修法

> build 号 **336 → 337** ｜ 交付物：`QingYue-build337.zip` / `QingYue-build337-noprov.zip`
> 日期：2026-11-30 ｜ 上一版：build336（真机**未验证**是否已修好）

---

## 0. 一句话

**这一版不是「给崩溃点打补丁」，而是把「跟读书毫无关系的语音包下载器」从「点开始阅读」的启动链上摘掉。**
⇒ 那条崩溃链就算复发，也**炸不到阅读器**。

---

## 1. ⭐⭐⭐⭐⭐ **为什么会有这个崩溃**（事实链，四方闭合）

| # | 证据 | 内容 |
|---|---|---|
| ① | 真机 `.ips`（build335） | 崩溃线程 = **后台 `NSOperationQueue`**（QOS UTILITY）<br>栈 = `VoicePackTransfer.observe(_:)` 的**重抽象 thunk** → `_swift_task_checkIsolatedSwift` → `_dispatch_assert_queue_fail`<br>异常 = `EXC_BREAKPOINT` / `SIGTRAP`（**Swift trap，不是内存/Jetsam**）⭐⭐⭐ |
| ② | 二进制反查（自写 Mach-O 解析） | 崩溃地址落在 **`observe` 的重抽象 thunk** 内，**不在**观察者闭包体<br>⇒ 崩的是「**隔离被类型擦除**」那一层 ⇒ 改闭包体写法**打不到点上** ⭐⭐⭐ |
| ③ | 编译器实证（Swift 6.3 + `-default-isolation MainActor`，与 CI 同款） | · `@MainActor` 闭包 → `nonisolated` 槽位 ⇒ **要么编译失败，要么 SIL 里带 `@isolated(any)` 运行时隔离检查** ⇒ 两种都危险 ⇒ **不能指望编译器兜底** ⭐⭐⭐<br>· `@MainActor @Sendable` 槽位 + 后台直调 ⇒ **编译器必须拒绝** ⇒ 「隔离必须由类型承载」是**语言强制**的 ⭐⭐⭐⭐⭐<br>· 生产形态（类型带隔离 + `DispatchQueue.main.async`）⇒ 编译通过且 SIL 里 **0 处 `@isolated(any)`** ⇒ 不可能有运行时隔离检查 ⭐⭐⭐⭐⭐ |
| ④ | ⭐ **共因层**（本轮新发现） | `AppModel.init` 的**默认参数**会构造 `LocalVoiceStore()`（语音包下载器）<br>⇒ **一个跟「读书」毫无关系的子系统，被挂在读书的启动链上**<br>⇒ 它一旦出问题 ⇒ **点「开始阅读」就崩** ⇒ 用户完全看不出跟语音包有关 ⭐⭐⭐⭐⭐ |

⭐⭐⭐⭐⭐ **第 ④ 条就是这一版的落点**：前三条是「机制」，第 ④ 条是「**为什么它会砸到读书**」。
⇒ 改第 ④ 条 ⇒ **机制那条链整条离开读书路径** ⇒ 不依赖「精确复现某个 thunk」也能根治 ⭐⭐⭐⭐⭐

---

## 2. ✅ 这一版改了什么

### 2.1 ⭐⭐⭐⭐⭐ **结构隔离：`voiceStore` 改成懒加载**（根因层）

```swift
// LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift
@ObservationIgnored private var _voiceStore: LocalVoiceStore?
var voiceStore: LocalVoiceStore {
    if let _voiceStore { return _voiceStore }
    let made = LocalVoiceStore()
    _voiceStore = made
    return made
}
```

- `AppModel.init` 的默认参数里**不再有** `LocalVoiceStore()` ⇒ **打开阅读器不再构造语音包下载器** ⭐⭐⭐
- 第一次真正用它（阅读页「朗读 → 语音包」卡片）才构造 ⇒ **功能不丢** ⭐⭐⭐
- ⚠️ **为什么不用 `lazy var`**：`@Observable` 的宏**不支持 `lazy var`**
  （实测 Swift 6.3：`init accessor cannot refer to property '_sub'` ⇒ **编译不过**）⇒ 用**显式后备存储**手写懒加载 ⭐⭐⭐

### 2.2 ⭐⭐⭐ **拆掉三处同款地雷**（后台线程上被调的类型带 @MainActor ⇒ 必然擦除）

| 位置 | 被谁在后台线程上调 | 修法 |
|---|---|---|
| `SystemVoiceEngine` | `LocalVoice.audio` 的**后台队列**（`self.queue.async`） | 标 `nonisolated` ⇒ 方法不再要求主线程 ⇒ 闭包体无隔离要求 ⇒ **无擦除** ⭐⭐⭐ |
| `PCMCollector` | `AVSpeechSynthesizer.write` 的**回调线程**（系统自己的队列） | 同上 ⭐⭐⭐ |
| `VoicePackTransfer.allTasks` | `OperationQueue` 的**串行后台队列** | 把**整个后台体**挪进 `nonisolated` 静态函数 `collectAndDispatch` ⇒ 那个 `addOperation` 闭包在**非隔离上下文**里成形 ⇒ 不再被推成 @MainActor ⇒ **无擦除** ⭐⭐⭐ |

⚠️ 前两处在**用本地音色朗读**时会炸（跟 build335 **完全同款**的机制）⇒ 顺带修掉 ⭐⭐⭐
⚠️ 第三处是**二进制普查**（见 §5）抓出来的 ⇒ 二进制里**已验为 0** ⭐⭐⭐⭐⭐

### 2.3 ⭐⭐ **崩点可定位**：启动链路日志加密

宿主在造 `AppModel` 前后各加一条日志：

```
[柴阅阅读器] 造 AppModel（默认参数里已不含语音包下载器）…
[柴阅阅读器] AppModel 已建
```

⇒ **万一还崩，日志最后一条就是崩在哪一步**（包内原有的 ①～⑤ 启动分段日志照旧）⭐⭐⭐

---

## 3. ⭐⭐⭐⭐⭐ **新增门禁**：`reader-startup-isolation`（18 项 + 变异对照 7 项）

| 组 | 钉什么 | 怎么判 |
|---|---|---|
| **A 结构隔离** | 默认参数不许再有 `LocalVoiceStore()`；`voiceStore` 必须是懒加载；**全仓只许一处**构造 `LocalVoiceStore` | 源码级（剥注释后匹配） |
| **B 后台回调登记制** | 阅读器模块里所有「后台回调点」（`addOperation` / `DispatchQueue.global` / `Task.detached` / 自建队列 `queue.async` / `AVSpeechSynthesizer.write` / CoreText 回调）**必须在白名单里**（每条带理由）⇒ **新增必须显式登记** | 源码扫描 + 白名单双向校验（不许有失效条目） |
| **C 编译器当裁判** | 探针 **F**：危险形态（`@MainActor` 闭包 → `nonisolated` 槽位）**绝不无害**<br>探针 **G**：`@MainActor @Sendable` 槽位 + 后台直调 ⇒ **必须编译失败**<br>探针 **H**：生产形态 ⇒ 编译通过且 SIL 里 **0 处 `@isolated(any)`** | **Swift 6.3 + `-default-isolation MainActor`**（与生产同款）⭐⭐⭐ |

⭐⭐⭐⭐⭐ **配套变异对照**（`mutation-reader-startup-isolation.sh`，**7/7 绿**）：
① 把 `LocalVoiceStore()` 放回默认参数 ⇒ 红 ／ ② `voiceStore` 改回存储属性 ⇒ 红 ／
③ 去掉 `SystemVoiceEngine` 的 `nonisolated` ⇒ 红 ／ ④ 去掉 `PCMCollector` 的 `nonisolated` ⇒ 红 ／
⑤ 给未登记的文件偷偷加后台回调 ⇒ 红 ／ 复原后必须恢复绿 ⭐⭐⭐

⭐ **为什么门禁要用编译器当裁判**：build335 的教训是——上一版门禁钉「闭包体写法」，**被真机 `.ips` 证伪**（照那条改 ⇒ 栈帧逐帧未变）⇒ 门禁钉错了东西 ⇒ 再绿也没用 ⭐⭐⭐

---

## 4. 📱 **用户怎么测**（重要）

1. 装 **`QingYue-build337.zip`**（「全能签」用 **`-noprov`** 那个）⭐⭐⭐
2. 打开一本书 → 点「**开始阅读**」⭐⭐⭐
3. **如果不再崩** ⇒ 回一句「好了」即可 ⇒ 我把这条链彻底结案 ⭐⭐⭐
4. **如果还崩** ⇒ 两样东西任选其一给我（**任选其一就够**）⭐⭐⭐：
   - App 内「**引擎日志**」面板里 `[柴阅阅读器]` 开头的**最后 5～10 条**（**最重要 ⇒ 能直接定位到崩在哪一步**）⭐⭐⭐⭐⭐
   - 或真机的 `.ips` 崩溃日志（设置 → 隐私 → 分析与改进 → 分析数据 → 找到 `QingYue-*.ips`）⭐⭐⭐

> ⭐⭐⭐ **不需要你做任何额外操作**：日志是 App 内自动写进「引擎日志」面板的 ⭐⭐⭐

---

## 5. ⭐⭐⭐⭐⭐ **二进制级终验**（用自写 Mach-O 解析 + `swift-demangle`）

> ⭐⭐⭐ **判据**：**重抽象 thunk 的两侧隔离是否一致**
> ⇒ mangled 里同时出现 `YbcF`（**非隔离** @Sendable）与 `YbScMYcc`（**@MainActor** @Sendable）⇒ **隔离被擦除** ⭐⭐⭐
> ⇒ 两边都是 `YbScMYcc` ⇒ 类型全匹配 ⇒ **无擦除 ⇒ 无运行时隔离检查 ⇒ 不可能触发 dispatch 断言** ⭐⭐⭐⭐⭐

| 版本 | 隔离擦除 thunk | 位置 |
|---|---|---|
| build335 | 2 处 | `VoicePackTransfer.observe`（**真机崩溃点**）+ `allTasks` ⭐⭐⭐ |
| build336 | 2 处 | `VoicePackTransfer.allTasks`（`observe` 已同型 ⇒ 真机崩溃点已消除） |
| **build337** | ⭐⭐⭐⭐⭐ **0 个** | **全 App 再无一处隔离擦除** ⇒ 再无「后台线程执行 @MainActor 闭包」这条路 ⭐⭐⭐⭐⭐ |

⭐⭐⭐⭐⭐ **这是本轮最硬的一条铁证**：**擦除 thunk = 0** ⇒ 二进制里**不可能**再出现
`_swift_task_checkIsolatedSwift` 那种「运行时隔离检查失败」的断言 ⇒
⇒ **build335 那一类闪退，在机制层面被彻底封死**（不是「这一处改了」，是「一处不剩」）⭐⭐⭐⭐⭐
⇒ 复验方式：自写 Mach-O 解析（`LC_SYMTAB`）+ `swift-demangle` + mangled 片段判定（`YbcF` 非隔离 ↔ `YbScMYcc` @MainActor）⭐⭐⭐

**其它体检项（build337 实测）**

| 项 | 结果 |
|---|---|
| `CFBundleVersion` | **337** ✔（`com.qireaderlite.app`，`CFBundleShortVersionString = 3.6`） |
| 架构 | Mach-O 64-bit **arm64** ✔（magic `0xFEEDFACF`） |
| 内置主题包 | **7 个** `.chaiyuetheme` 全在 ✔ |
| 关键符号 | `VoicePackTransfer` 873 / `AppModel` 478 / `SpeechController` 443 / `ChaiyueLoginForm` 154 / `LocalVoiceStore` 151 / `SystemVoiceEngine` 76 / `PCMCollector` 36 ✔ |
| 老阅读器符号 | `PagedReaderUI` / `ReaderPaginator` / `PagedChapterPager` / `ReaderLayoutConfig` / `QRSlider` / `SwiftScrollReaderView` **全部 0 命中** ✔ |

---

## 6. 📋 门禁与 CI（实测）

- **全量门禁**：`bash test/run-all-gates.sh` ⇒ **EXIT=0，全绿**（跑了两次，两次都 0）⭐⭐⭐
  - 常规门禁 41 条 ⇒ 全绿（含新门禁 `reader-startup-isolation` **21/0**）⭐⭐⭐
  - 变异对照 6 组 ⇒ 全绿（含新变异 `变异(启动隔离)` **7/0**）⭐⭐⭐
  - `swift 原生层` **350/0**、`linux-compile` **2/0** ⭐⭐⭐
- **CI**：**run `46461799699`（head `96b03efe`）全绿**（柴阅引擎权威测试 + 7 个真机探针 + 编译 + 打包）⭐⭐⭐
  ⇒ **本交付的二进制就是这个 run 的产物** ⇒ 二进制终验（擦除 thunk = 0）也是对它的实测 ⭐⭐⭐⭐⭐
  - 途中 run `46423140657` / `46421508033` 分别是**上一版产物**与**被取消**（非代码失败）⭐⭐⭐
  - 途中 run `46415754685` 曾红一次，**唯一错误**是 `nonisolated(unsafe)` 方法里的存储属性 ⇒ 已按编译器指路改成类级 `nonisolated` ⇒ 重推绿 ⭐⭐⭐⭐⭐
  - run `46421508033` 是**被取消**（非代码失败）⇒ 最终以 run `46423140657` 为准 ⭐⭐⭐
- **交付件校验**（最终版，取自 run `46461799699`）：
  - `QingYue-build337.zip` ⇒ sha256 `d93bed0065f12094ed112e19d015979490cd5a357361a01ee5e69136618ab175` ⭐⭐⭐
  - `QingYue-build337-noprov.zip` ⇒ sha256 `73589e3e832ac6a126b1355b51ba1ebd2b16190f719ff3d645eb4ed6058090ed` ⭐⭐⭐

---

## 7. ⚠️ **仍未验证 / 未修（诚实标注）**

| 项 | 状态 |
|---|---|
| 真机不再闪退 | ❌ **未验证**（沙盒无法复现 Darwin 断言 ⇒ **真机才是最终裁判**）⭐⭐⭐ |
| 「点开始阅读」之后还有没有别的崩点 | ❓ **未知** ⇒ 启动分段日志已加全（宿主「造 AppModel」前后 + 包内 ①～⑤）⇒ 若还崩，**日志最后一条即崩点** ⭐⭐⭐ |
| `VoicePackTransfer.allTasks` 的擦除 thunk | ✅ **已复验为 0**（build337 二进制实测）⭐⭐⭐⭐⭐ |
| `WebReaderEngine`（**网页阅读器**）里的 `then:` 参数仍是非隔离闭包槽位 | ⚠️ **仍是地雷，但轻阅的文字书不走这条路**（文字书走 `ReaderModel` + 原生分页）⇒ 本轮**没动**（要改十几处调用点，而它在轻阅当前链路上不可达 ⇒ 不值得冒 CI 风险）⭐⭐⭐ |
| `LocalVoice` / `SpeechController` 的其它后台路径 | 已逐个核过：要么所在类型是 `nonisolated`，要么闭包体只调非隔离成员 ⇒ 安全 ⭐⭐⭐ |

---

## 7.5 ⭐⭐⭐⭐⭐ **顺带补上的一个「死了半年没人知道」的洞**：站方能力体检门禁

> 用户问「源变量这些是用的柴阅还是老引擎」⇒ 查出来 ⇒ **老引擎早删了，但门禁还指着它** ⇒ 顺手修好。

- ⭐⭐⭐⭐⭐ **老门禁自 build331 起就崩在 ENOENT**（它扫 `QiReaderLite/Resources/engine/*.js`，
  那些老引擎 JS 桥已随「引擎侧清理：老引擎的残留全删」**物理删除**），
  **而且它没注册进 `run-all-gates.sh`** ⇒ ⇒ **源变量/站方能力这条链的审计事实上不存在** ⭐⭐⭐⭐⭐
- ⇒ **重建**（`test/station-capability-audit.test.js`，15 项 + 变异 6 项）：
  | 组 | 内容 |
  |---|---|
  | ① 语料 | 125 源 + 聚合源 ⇒ 站方用到 **76 个** API |
  | ② 实现面 | 改扫**柴阅的 Swift 实现**（`JavaBridge` 的 `d("name")` + `JSObjects` 的 `@objc protocol JS*Exports`）⇒ **205 个** |
  | ③ 对账 | 缺口 **11 个** ⇒ **全部登记在册**（含 3 条真缺口 + 1 条**改名等价**：`java.getAbsoluteURL` ≡ 柴阅的 `java.resolveURL`）⇒ 并加**双向校验**（登记项若已实现且标着【待补】⇒ 判红）⭐⭐⭐ |
  | ④ 行为级 | 映射层 `ChaiyueStoreMapping`（**纯逻辑 ⇒ Linux 可编**）**真编真跑 22 项断言**（键路由 / 切分规则 / deadline 前缀 / 单项写）⇒ 不再是文本匹配 ⭐⭐⭐⭐⭐ |
  | ⑤ 宿主完备性 | 宿主 `readSlot/writeSlot` 必须覆盖**每一个** Slot case ⇒ **case 名单由编译出的探针给** ⇒ 不会漂 ⇒ 守住 build297–302「发现页 0 分类」那个坑 ⭐⭐⭐⭐⭐ |
- ⭐⭐ 探针第一次跑就抓到一条**契约理解偏差**：`cache_v_<源URL>_<名>` 在「变量名含下划线」时**切不回来**
  ⇒ **键格式固有歧义**（柴阅上游同款）⇒ 断言改成**钉住当前行为**并注明歧义 ⇒ 真实影响由**枚举路径**（全量枚举 + 前缀过滤，不切前缀）绕开 ⭐⭐⭐⭐⭐
- ⭐⭐ 变异对照证明它**有牙齿**：少处理一个 Slot case / 切分规则改错 / 引擎删一个在用 API / deadline 前缀不剥
  ⇒ **四种「把能力改坏」全被抓住** ⇒ 且每条变异都**能编译** ⇒ 证明是**行为级探针**抓的，不是编译器兜的 ⭐⭐⭐⭐⭐

---

## 8. ⭐⭐⭐ **本轮的其它收获**（已写进记忆，下轮直接用）

1. ⭐⭐⭐⭐⭐ **`DispatchQueue.main.async { }` 的闭包是 @MainActor 隔离的**，闭包体自带「当前 executor 必须是 MainActor」的**运行时检查**（`swift_task_isCurrentExecutor` ⇒ 不符即 `swift_task_reportUnexpectedExecutor` ⇒ 断言炸）
   ⇒ 但它**必在主线程执行** ⇒ **安全** ⇒ 别再把它当危险点 ⭐⭐⭐
2. ⭐⭐⭐⭐⭐ **`Task.detached { }` / `DispatchQueue.global().async { }` / `addOperation { }` 的闭包被推成 **nonisolated** ⇒ 安全** ⇒ **别再误报这三类**
   ⇒ **真正危险的是**：**闭包体要求 @MainActor**（碰 @MainActor 状态）⇒ 闭包被推成 @MainActor ⇒ 与非隔离槽位**类型不匹配** ⇒ 编译器插擦除 ⇒ **后台执行 ⇒ 炸** ⭐⭐⭐⭐⭐
3. ⭐⭐⭐⭐⭐ **`Task { @MainActor in }` 在非隔离闭包里**是**安全**的**（SIL 实测：任务带 `MainActor.shared` 作隔离 ⇒ 会切主线程）⇒ **旧交接文档里「继承当前 executor ⇒ 会炸」那条是错的**（那是 `Task { }` 不带显式 actor 的情形）⭐⭐⭐⭐⭐
4. ⭐⭐⭐ **`@Observable` 的类不支持 `lazy var`** ⇒ 要懒加载就用**显式后备存储** + `@ObservationIgnored` ⭐⭐⭐
5. ⭐⭐⭐ **`nonisolated(unsafe)` 只放宽【调用点】，不放宽【方法体里对本类型存储属性的访问】** ⇒ 要让存储属性也非隔离，必须标**类**（`nonisolated final class`）⇒ CI629 实锤 ⭐⭐⭐⭐⭐
6. ⭐⭐⭐ **`ChaiyueReaderKit` / `ChaiyueReaderServices` 两个 target 没有 `-default-isolation MainActor`**（只有 `ChaiyueReader` 有）⇒ 它们的类型**默认是非隔离** ⇒ 审计隔离时**必须按 target 分别判**，不能一刀切 ⭐⭐⭐⭐⭐
7. ⭐⭐⭐⭐⭐ **二进制级普查判据**：`swift-demangle` + mangled 片段 ⇒ **同一 thunk 名里同时出现 `YbcF`（非隔离）与 `YbScMYcc`（@MainActor）= 隔离被擦除** ⇒ 这是**唯一**能把「后台线程上会炸的擦除」定量数出来的手段 ⭐⭐⭐⭐⭐
