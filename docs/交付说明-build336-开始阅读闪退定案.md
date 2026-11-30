# 交付说明 build336 —— 「点开始阅读闪退」**根因改写**（推翻 build335 的旧定案）

> 真机反馈（2026-11-28 13:09）：**点击开始阅读闪退**（文字书 / 漫画书都崩）
> build335 交付后**仍然闪退** ⇒ ⇒ **build335 的定案是错的** ⇒ 本轮把它彻底查清并改对 ⭐⭐⭐

---

## 0. ⭐⭐⭐ **先说结论：build335 错在哪**

build335 的定案是「`Task { @MainActor in … }` 在 Swift 6.2+ 继承当前 executor ⇒ 跑在后台队列 ⇒ 断言炸」，
修法是「把 `Task { @MainActor in }` 换成 `DispatchQueue.main.async { … }`」。

**这个修法没有打在崩溃点上** —— 证据：

| 证据 | 结果 |
|---|---|
| build334 与 build335 的真机 `.ips` | **栈帧逐帧完全相同** ⇒ 改的那一行**根本不在崩溃路径上** ⭐⭐⭐ |
| build335 真机二进制反查（自写 Mach-O 解析 `LC_SYMTAB` / `LC_FUNCTION_STARTS`） | 崩溃地址 `0x1001BD82C` 落在 **`observe` 的重抽象 thunk**（`observe...U0_` @ `0x1001BD7C0`），**不在** LocalVoiceStore 的 observer 闭包体（`0x1001BAA90`）⭐⭐⭐ |

⇒ ⇒ **崩的是「类型被擦除」的那一层，不是「闭包体里写了什么」** ⭐⭐⭐
⇒ ⇒ 上一版门禁（钉「闭包体写法」）**钉错了东西** ⇒ 门禁再绿也拦不住 ⇒ 本轮一并换掉 ⭐⭐⭐

---

## 1. ⭐⭐⭐ **真正的根因（沙盒已复现 + 二进制实证）**

```
LocalVoiceStore（我们包里开了 -default-isolation MainActor ⇒ 整个类 @MainActor 隔离）
    ↓ init 里注册闭包
transfer.observe { snapshot in self.apply(snapshot) }
    ↑ 这个闭包字面量在 @MainActor 上下文里形成 ⇒ **它是 @MainActor 闭包**
    ↓ 但 observe 的参数类型是
func observe(_ observer: @escaping @Sendable (Snapshot) -> Void)   ← nonisolated！
    ↑ **类型不匹配** ⇒ 编译器必须做「隔离擦除」
```

**六步链条**（每一步都有实证）：

1. `LocalVoiceStore` 是 **@MainActor 隔离**（包开了 `-default-isolation MainActor`）⭐⭐⭐
2. ⇒ 它创建的 observer 闭包是 **@MainActor 闭包** ⭐⭐⭐
3. ⇒ 但 `observe` 的参数类型是 **nonisolated `@Sendable`** ⇒ **类型不匹配** ⭐⭐⭐
4. ⇒ 编译器为此插入一个 **`assumeIsolated` 桥接 thunk**（把 @MainActor 擦成 nonisolated）⭐⭐⭐
   —— **Swift 6.1.2 直接拒绝这个转换**（报错：`converting function value of type '@MainActor @Sendable (Snapshot) -> ()' to '@Sendable (Snapshot) -> Void' loses global actor 'MainActor'`）⭐⭐⭐
   —— **Swift 6.2 + `-default-isolation MainActor` 放行了它**，代价是插一个**运行时隔离检查**（SIL 里的 `@isolated(any)`）⭐⭐⭐
5. ⇒ 而 `VoicePackTransfer` 的方法全跑在**后台 `OperationQueue`**（QOS UTILITY）上 ⇒ thunk 在**后台线程**执行 ⭐⭐⭐
6. ⇒ `assumeIsolated` 发现「当前不在 MainActor 上」⇒ 💥 **`_dispatch_assert_queue_fail`** ⇒ `EXC_BREAKPOINT` / `SIGTRAP` ⇒ **闪退** ⭐⭐⭐
   —— 正好对上真机 `.ips` 的 `_swift_task_checkIsolatedSwift` + `_dispatch_assert_queue_fail` ⭐⭐⭐

> ⭐⭐⭐ **为什么「文字书和漫画书都崩」**：
> `AppModel(library:)` 的**默认参数**会构造 `LocalVoiceStore()` ⇒ **每次打开阅读器都会构造它**
> ⇒ 两种书都崩 ⇒ **共因就在这里** ⭐⭐⭐

> ⭐⭐⭐⭐⭐ **可复用的判据（以后照这条查）**：
> **「后台队列会调的闭包参数」⇒ 其隔离性必须与【调用点】一致；不一致 ⇒ 编译器插 `assumeIsolated` 桥接 thunk ⇒ 在后台线程炸** ⭐⭐⭐⭐⭐
> ⚠️ **只改闭包【内部】写法没用** ⇒ 要改的是【参数 / 槽位的类型** ⭐⭐⭐

---

## 2. ⭐⭐⭐ **修法（落在【类型】上，不是落在写法上）**

`LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift`：

| # | 位置 | 改前（build335，会崩） | 改后（build336） |
|---|---|---|---|
| ① | 观察者**槽位** | `(@Sendable (Snapshot) -> Void)?` | `(@MainActor @Sendable (Snapshot) -> Void)?` |
| ② | `observe` **参数** | `@escaping @Sendable (Snapshot) -> Void` | `@escaping @MainActor @Sendable (Snapshot) -> Void` |
| ③ | `notify`（**后台线程**） | `observer?(Snapshot(...))` ← 直调 | `DispatchQueue.main.async { observer(snapshot) }` ← **显式切主线程** |
| ④ | `init`（**@MainActor**） | `DispatchQueue.main.async { self.apply(snapshot) }` | `self.apply(snapshot)` ← **类型完全匹配 ⇒ 无 thunk** |

⇒ ①② 让**调用方的 @MainActor 闭包与参数类型完全匹配** ⇒ **编译器不再需要桥接 thunk** ⭐⭐⭐
⇒ ③ 让**后台队列上的调用点显式切主线程** ⇒ 主线程上调 @MainActor 闭包天然合法 ⭐⭐⭐

**宿主侧同源问题**（`QiReaderLite/Core/SourceService.swift`，宿主是 Swift 5.9 ⇒ 那里是**数据竞争**不是闪退 ⇒ 按最小改动修）：

| # | 位置 | 改法 |
|---|---|---|
| ⑤ | `noteStuckThread()` | 后台定时器线程 ⇒ 日志写入改 `DispatchQueue.main.async { … }` |
| ⑥ | `withRealTimeout` 的 `onTimeout` | 计数改用**自己的锁**（原来无锁 ⇒ 数据竞争）；日志改 `DispatchQueue.main.async`；**不用 `DispatchQueue.main.sync`**（那会让后台线程阻塞在主线程上 ⇒ 有死锁风险）⭐⭐⭐ |

---

## 3. ⭐⭐⭐ **门禁换血（这次是「编译器当裁判」）**

**新增** `test/isolation-type-gate.test.js`（**23 项**）—— 它**不用文本匹配**，而是**从真源码抽取观察者的类型**生成最小复刻，交给 **Swift 编译器**判：

| 探针 | 形态 | 期望 | 证明 |
|---|---|---|---|
| **A** | 生产同形（@MainActor 类型 + 主线程跳转） | 编译通过 | 修法可用 ⭐⭐⭐ |
| **B** | 同类型但**去掉主线程跳转** | **编译失败** | 隔离真在**类型**里 ⇒ 编译器强制跳转 ⭐⭐⭐ |
| **C** | nonisolated 类型 + 后台直调 | 编译通过 | **编译器根本不拦**这种写法 ⇒ 不能指望编译器 ⭐⭐⭐ |
| **D** | @MainActor 闭包 → nonisolated 参数（= build335 的擦除） | 编译被拒 **或** SIL 带 `@isolated(any)` | **绝不无害** ⭐⭐⭐ |
| **E** | @MainActor 闭包 → @MainActor 参数（= 生产） | 编译通过 **且 SIL 里 0 处 `@isolated(any)`** | **没有运行时隔离检查 ⇒ 不可能再触发 `_swift_task_checkIsolatedSwift`** ⭐⭐⭐ |

⭐ **判据闭合**：`B 不过 + C 过` ⇒ 「编译通过与否」**只取决于类型有没有 `@MainActor`**
⭐ **机制钉死**：`E` 0 处运行时检查 vs `D` 有 ⇒ 真机崩溃的那条路被**堵死**

**变异对照** `test/mutation-isolation-type-gate.sh`（**6/6**）：4 种变异
（参数退回 nonisolated / 槽位退回 nonisolated / 去掉主线程跳转 / 套 `Task { @MainActor in }`）⇒ 门禁必须红 ⇒ 复原必须绿 ⭐⭐⭐

**旧门禁** `test/reader-launch-hardening.test.js`：**26 项**（①~⑥ 原样；⑦⑧ 改成「隔离铁律已迁走 + 那条门禁确实存在且挂在全量清单上」）
**旧变异** `test/mutation-reader-launch-hardening.sh`：**7/7**（新增「把隔离门禁从全量清单摘掉」「删掉隔离门禁文件」两个变异）

---

## 4. ⚠️ **诚实说明（哪些还没被验过）**

| 项 | 状态 |
|---|---|
| 根因链条（.ips + 二进制反查 + 沙盒复现 + 编译器探针） | ✅ **闭合**，每一步都有可复现的实证 |
| 门禁在沙盒里**真编译**判 | ✅ 已验（Swift 6.1.2 + 6.3 都跑过） |
| `ChaiyueReader` target 在**沙盒**里编过 | ✅ 本轮装了 Swift 6.3（支持 `-default-isolation`）⇒ 终于能本地真编 |
| **真机不再闪退** | ❌ **未验证** ⇒ 要用户装了 build336 再点一次「开始阅读」⭐⭐⭐ |
| 「点开始阅读」之后**还有没有别的崩点** | ❓ **未知** ⇒ 所以启动分段日志（build335 加的）保留着 ⇒ 若还崩，把「书源页 → 自检 → 复制」的日志发我 ⇒ 最后一条 = 崩在哪一步 ⭐⭐⭐ |

⚠️ **注意**：本轮**没有**删掉 build335 加的其它加固（①~⑥ 目录强下标 / background session / `as!` / 章号夹紧 / 镜像进度 / 分段日志）⇒ 那些是独立的真实隐患 ⇒ 继续留着 ⭐⭐⭐

---

## 5. ⭐⭐⭐ **二进制级铁证**（build336 真机包 vs build335）

自写 Mach-O 解析（`LC_SYMTAB` + `LC_FUNCTION_STARTS`）对比两版 **`observe` 的重抽象 thunk**：

| | thunk 的 mangled 名 | 含义 |
|---|---|---|
| **build335** | `observe…AC8SnapshotVYbcFyyYbScMYccfU0_` | 左侧 `YbcF`（**非隔离**）→ 右侧 `YbScMYcc`（**@MainActor @Sendable**）⇒ **隔离被擦除** ⇒ thunk 里必须做**运行时隔离检查** ⭐⭐⭐ |
| **build336** | `observe…AC8SnapshotVYbScMYccFyyYbScMYccfU0_` | 左侧 `YbScMYcc` ⇒ 右侧 `YbScMYcc` ⇒ **两侧同型 ⇒ 不再擦除隔离** ⇒ **无运行时隔离检查** ⇒ 💥 **不可能再触发 `_swift_task_checkIsolatedSwift`** ⭐⭐⭐⭐⭐ |

⭐⭐⭐⭐⭐ 交叉验证：用 **Swift 6.3 + `-default-isolation MainActor`**（CI 同款）编最小复刻，
BAD（build335 形态）与 GOOD（build336 形态）的 `observe` 符号名**与真机包逐字同形**
⇒ 判定成立、不是巧合 ⭐⭐⭐

---

## 6. ✅ 交付

- build 号：**335 → 336**（手动改 `QiReaderLite.xcodeproj/project.pbxproj` 两处 `CURRENT_PROJECT_VERSION`；CI **不会**自动 +1）⭐⭐⭐
- **CI**：run `46406082126`（commit `b2dc94a2`）**全绿** ⇒ 柴阅权威测试 + 5 个探针 + 编译 + 打包全过 ⭐⭐⭐
- 产物：`QingYue-build336.zip` / `QingYue-build336-noprov.zip`（「全能签」用后者）⇒ 解包验 **`CFBundleVersion = 336`** ✔

### 二进制体检（实测 · build336）

| 项 | 结果 |
|---|---|
| `CFBundleVersion` | **336** ✔（`com.qireaderlite.app`） |
| 架构 | Mach-O 64-bit **arm64** ✔（magic `0xFEEDFACF`） |
| `Assets.car` | **2,156,888 B**（与 build325/326 同级）✔ |
| 内置主题包 | **7 个** `.chaiyuetheme` 全在（`ChaiyueThemes.bundle/Themes/`）✔ |
| 关键符号 | `VoicePackTransfer` 885 / `LocalVoiceStore` 158 / `ChaiyueLoginForm` 154 / `ChaiyueBrowserOverlay` 24 / `MediaSession` 290 / `SpeechController` 443 ✔（与 build335 逐项一致 ⇒ 无功能回退）✔ |
| 老阅读器符号 | `PagedReaderUI` / `ReaderPaginator` / `PagedChapterPager` / `ReaderLayoutConfig` / `QRSlider` / `SwiftScrollReaderView` **全部 0 命中** ✔ |
| 体积 | 可执行文件 **21.50 MB** / IPA **18.58 MB** / 交付 zip **18.52 MB** |

---

## 7. ⭐⭐⭐ **本轮顺手修好的【既有红灯】**（不修就没法说「全绿」）

| # | 问题 | 后果 | 修法 |
|---|---|---|---|
| ① | **Linux 编译门禁自 build324 起一直红** | 引擎包用 `-default-isolation MainActor` ⇒ **Swift 6.1.2 不认** ⇒ 引擎编不过 ⇒ 整条门禁红 ⇒ 沙盒层面完全验不到引擎 ⭐⭐⭐ | 门禁改成**从 swiftc 推导 swift 驱动**（单一真相）⇒ 装 **Swift 6.3** ⇒ 通 ⭐⭐⭐ |
| ② | 3 个 vendored 文件的 `import SwiftUI` 是**残留** | 一个 SwiftUI 符号都没用 ⇒ Linux 上 `no such module 'SwiftUI'` ⇒ 整个 target 编不过 ⭐⭐⭐ | 改条件 import（Apple 行为零变化）⇒ 另补 `import Foundation`（`CharacterSet` 之前靠 SwiftUI 转发）⭐⭐⭐ |
| ③ | `SourceLoginSheet` 真用 SwiftUI | 同上 ⇒ 整份 `#if os(iOS)` ⭐⭐⭐ | 与 `ReaderChrome.swift` 的既有约定一致 ⭐⭐⭐ |
| ④ | 4 条门禁断言被**柴阅迁移**弄陈旧 | `terminal-theme` / `login-rows-wiring` / `login-platform-wiring` / `real-timeout-guard` ⇒ **永远红** ⇒ 「交付前只认可全绿」形同虚设 ⭐⭐⭐ | 改成钉【当前真实契约】/【规则】而不是【变量名】⇒ 4 条都有变异对照 ⭐⭐⭐ |
| ⑤ | **引擎侧变异脚本被 `Package.resolved` 挡住** | `swift build` 顺手改格式 ⇒ 守卫判成脏 ⇒ **三条引擎侧变异全被跳过**（显示「⚠️ 跳过」）⇒ 变异对照形同虚设 ⭐⭐⭐ | 守卫只盯 `LegadoEngine/Sources/` + 门禁 build 后**还原** `Package.resolved` ⇒ 三条**真跑** ⭐⭐⭐ |
| ⑥ | **推送脚本只推【最后一个 commit】的文件** | 跨 4 个 commit 时 ⇒ 前 3 个 commit 的文件**全没推上去** ⇒ 远端「文件都在、内容是旧的」⇒ **CI 在编错代码** ⭐⭐⭐⭐⭐ | 改成**逐文件比 blob sha**（与 commit 数无关）⇒ 并加**内容级核对**（旧核对只查文件在不在 ⇒ 内容旧了照样报 ✅）⭐⭐⭐⭐⭐ |

⭐⭐⭐⭐⭐ ⑥ 那条是本轮最险的一个：**第一次推送后 CI 编的是旧代码**，靠「远端 blob sha ≠ 本地」才发现 ⇒ 已取消该 run 并重推 ⭐⭐⭐

---

## 8. ⚠️ **仍未验证的（诚实标注）**

- **真机不再闪退** ⇒ ❌ **未验证** ⇒ 要用户装 build336 再点一次「开始阅读」⭐⭐⭐
- 「点开始阅读」之后**还有没有别的崩点** ⇒ ❓ **未知** ⇒ build335 加的**启动分段日志**保留着 ⇒
  若还崩：**书源页 → 自检 → 复制** ⇒ 日志最后一条 = 崩在哪一步 ⭐⭐⭐
- **Darwin 断言无法在沙盒复现**（`dispatch_assert_queue` 是 Darwin 专有）⇒
  沙盒只能靠**类型级 + SIL 级 + 二进制级**三重取证 ⇒ **真机仍是最终裁判** ⭐⭐⭐
