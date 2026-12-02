# 交付说明 · build352 —— 玻璃底边真正延伸到屏底

> build 号 **351 → 352** ｜ 交付物：`QingYue-build352.zip` / `QingYue-build352-noprov.zip`
> 日期：2026-12-02 ｜ 上一版：build351（**玻璃底边没修好，实测无效**）

---

## 0. 一句话

你 14:10 那张截图我量了：**那条横切「分享」行的高光线，位置和 build351 一模一样**（都在屏幕 95.68%）⇒ ⇒ **build351 的改法根本没起作用** ⇒ ⇒ 这一版换了**真正管用的机制**：不再改布局，**直接改玻璃本身的形状** ⇒ 底边落到物理屏底 ⭐⭐⭐

## 1. ⭐⭐⭐ build351 为什么没生效（关键）

`liquidGlass` 的玻璃形状 = **被修饰视图的 frame**（`glassEffect(g, in: shape)`）⇒
而 `.ignoresSafeArea` **只改布局、不改形状** ⇒ ⇒ 底边高光线**原地不动** ⇒ 看着像改了，其实没改 ⭐⭐⭐⭐⭐

⇒ 正解：给 `LiquidGlass` 加 **`bleedBottom`** ⇒
- 玻璃形状改成 `UnevenRoundedRectangle(底角 0)` ⇒ **根本没有底边高光线** ⇒ 不会再横切任何一行 ⭐⭐⭐
- 玻璃层自己 `ignoresSafeArea` ⇒ 一路铺到物理屏底 ⇒ 与柴阅一致（柴阅实测**无此横线**）⭐⭐⭐⭐⭐
- `GlassRim` / `GlassInnerStroke` 两层描边**同步改**（否则描边还在）⭐⭐⭐

## 2. 📋 门禁与实测

- `test/reader-login-ui.test.js` **70 项**（②F 改钉 `bleedBottom` + 否定断言「不许退回无效的 ignoresSafeArea 写法」）
- `test/mutation-reader-login-ui.sh` **19/19 绿**（新增变异 **T**：退回 build351 的无效写法 ⇒ 必须红）
- ⭐⭐⭐ **全量门禁 47/47 绿**
- 沙盒 `swiftc -parse`（三个改动文件）：**通过**
- CI run `46848202395`：**全绿**
- 二进制复验：`CFBundleVersion=352`、**`BleedBottomGlass` 在新包 34 处 / 旧包 0 处** ⇒ 改动真进包 ⭐⭐⭐

## 3. ⚠️ 三轮编译错（我的锅，已全部修掉）

| # | 编译错 | 原因 | 修法 |
|---|---|---|---|
| ① | `argument 'bottomLeadingRadius' must precede argument 'topTrailingRadius'` | `UnevenRoundedRectangle` 参数顺序写错 | 改回 **topLeading → bottomLeading → bottomTrailing → topTrailing**（照仓库里已编译通过的 `ReaderChrome.swift`）|
| ② | `return statements do not have matching underlying types` | `? :` 两支类型不同（`.ignoresSafeArea` 改了类型）| 改成**同一条修饰链上无条件**加 |
| ③ | `type '()' cannot conform to 'View'` | `@ViewBuilder` 函数体里混了 `let` / `if` 赋值 | 分支**包成独立 View**（`BleedBottomGlass`）+ 描边层补 `@ViewBuilder` |

⇒ ⚠️ **教训**：`swiftc -parse` **只查语法、不查类型** ⇒ 这三个错本地全绿、只有 CI 编译才炸（每轮 20 分钟，连炸三轮）
⇒ ⭐ **已写进本地自证法**：Linux 没有 SwiftUI 模块 ⇒ 用**等价 result builder**（SwiftUI 的 `@ViewBuilder` = `@resultBuilder` + `_ConditionalContent`）把 if/else 结构照抄进 `swiftc -typecheck` ⇒ **几分钟验完，不用等 CI**

### ⭐⭐⭐ 顺手修了两个脚本自身的 bug

- 变异脚本里多了一个 `PY`（heredoc 结束符重复）⇒ bash 每次打印 `PY: command not found` 但**不报错退出** ⇒ 掩盖了后面一个变异失败 ⇒ 已删（**以后跑 `bash -n` 语法体检**）
- 变异 M 的锚点写死整行（含参数）⇒ 我给玻璃加了参数 ⇒ 锚点失配 ⇒ 变异脚本自己跑挂 ⇒ 改成**按行匹配**

## 4. ⚠️ 未验证（诚实标注）

- **真机**：玻璃底边是否已真正落到屏底、那条高光线是否消失 ⇒ **只能你装上看** ⭐⭐⭐
- 这一版**仍然不钉死档位**（你原话「不要默认大卡啊」）⇒ 半屏/大卡两档照旧、照柴阅上游 ⭐⭐⭐

## 5. 📦 交付物

- `QingYue-build352.zip`（含 IPA）
- `QingYue-build352-noprov.zip`（去掉伪造描述文件，给全能签自己签）
