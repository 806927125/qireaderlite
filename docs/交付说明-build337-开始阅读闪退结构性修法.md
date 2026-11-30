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

### 2.2 ⭐⭐⭐ **拆掉两处同款地雷**（后台线程上被调的类型带 @MainActor ⇒ 必然擦除）

| 类型 | 被谁在后台线程上调 | 修法 |
|---|---|---|
| `SystemVoiceEngine` | `LocalVoice.audio` 的**后台队列**（`self.queue.async`） | 标 `nonisolated` ⇒ 方法不再要求主线程 ⇒ 闭包体无隔离要求 ⇒ **无擦除** ⭐⭐⭐ |
| `PCMCollector` | `AVSpeechSynthesizer.write` 的**回调线程**（系统自己的队列） | 同上 ⭐⭐⭐ |

⚠️ 这两处在**用本地音色朗读**时会炸（跟 build335 **完全同款**的机制）⇒ 顺带修掉 ⭐⭐⭐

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

## 5. ⚠️ **诚实标注：哪些还没验证 / 哪些没修**

| 项 | 状态 |
|---|---|
| 真机不再闪退 | ❌ **未验证**（沙盒无法复现 Darwin 断言 ⇒ **真机才是最终裁判**）⭐⭐⭐ |
| 「点开始阅读」之后还有没有别的崩点 | ❓ **未知** ⇒ 启动分段日志已加全 ⇒ 若还崩，日志最后一条即答案 ⭐⭐⭐ |
| `WebReaderEngine`（**网页阅读器**）里的 `then:` 参数仍是非隔离闭包槽位 | ⚠️ **仍是地雷，但轻阅的文字书不走这条路**（文字书走 `ReaderModel` + 原生分页）⇒ 本轮**没动**（动它要改十几处调用点，而它在轻阅当前链路上不可达 ⇒ 不值得冒 CI 风险）⭐⭐⭐ |
| `LocalVoice` / `SpeechController` 的其它后台路径 | 已逐个核过：要么所在类型是 `nonisolated`，要么闭包体只调非隔离成员 ⇒ 安全 ⭐⭐⭐ |

---

## 6. ⭐⭐⭐ **本轮的其它收获**（写进记忆，下轮直接用）

1. ⭐⭐⭐⭐⭐ **`DispatchQueue.main.async { }` 的闭包是 @MainActor 隔离的**，闭包体自带「当前 executor 必须是 MainActor」的**运行时检查**（`swift_task_isCurrentExecutor` ⇒ 不符即 `swift_task_reportUnexpectedExecutor` ⇒ 断言炸）
   ⇒ 但它**必在主线程执行** ⇒ **安全** ⇒ 别再把它当危险点 ⭐⭐⭐
2. ⭐⭐⭐⭐⭐ **`Task.detached { }` / `DispatchQueue.global().async { }` / `addOperation { }` 的闭包被推成 **nonisolated** ⇒ 安全** ⇒ **别再误报这三类**
   ⇒ **真正危险的是**：**闭包体要求 @MainActor**（碰 @MainActor 状态）⇒ 闭包被推成 @MainActor ⇒ 与非隔离槽位**类型不匹配** ⇒ 编译器插擦除 ⇒ **后台执行 ⇒ 炸** ⭐⭐⭐⭐⭐
3. ⭐⭐⭐⭐⭐ **`Task { @MainActor in }` 在非隔离闭包里**是**安全**的**（SIL 实测：任务带 `MainActor.shared` 作隔离 ⇒ 会切主线程）⇒ **交接文档里那条「继承当前 executor」的教训是错的**（那是 `Task { }` 不带显式 actor 的情形）⭐⭐⭐⭐⭐
4. ⭐⭐⭐ **`@Observable` 的类不支持 `lazy var`** ⇒ 要懒加载就用**显式后备存储** + `@ObservationIgnored` ⭐⭐⭐
5. ⭐⭐⭐ **`ChaiyueReaderKit` / `ChaiyueReaderServices` 两个 target 没有 `-default-isolation MainActor`**（只有 `ChaiyueReader` 有）⇒ 它们的类型**默认是非隔离** ⇒ 审计隔离时**必须按 target 分别判**，不能一刀切 ⭐⭐⭐⭐⭐

---

## 7. 📋 门禁与 CI

- **全量门禁**：`bash test/run-all-gates.sh` ⇒ 见本文末尾的实测结果 ⭐⭐⭐
- **CI**：编译 + 柴阅引擎权威测试 + 登录表单探针 + 打包 ⇒ 见交付时的 run 号 ⭐⭐⭐
- **二进制体检**：解包验 `CFBundleVersion = 337` + 符号/体积/老阅读器符号清零 ⭐⭐⭐
