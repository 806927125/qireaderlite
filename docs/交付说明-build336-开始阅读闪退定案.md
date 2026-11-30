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

## 5. 交付

- build 号：**335 → 336**
- 产物：`QingYue-build336.zip`（内含 ipa）⇒ 解包验 **`CFBundleVersion = 336`** ✔
- ⚠️ **build 号 CI 不会自动 +1** ⇒ 手动改 `QiReaderLite.xcodeproj/project.pbxproj` 两处 `CURRENT_PROJECT_VERSION` ⭐⭐⭐
