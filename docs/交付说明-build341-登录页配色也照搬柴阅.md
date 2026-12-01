# 交付说明 · build341 —— 登录页**配色**也照搬柴阅（浅色玻璃 + 明黄）

> build 号 **340 → 341** ｜ 交付物：`QingYue-build341.zip` / `QingYue-build341-noprov.zip`
> 日期：2026-12-01 ｜ 上一版：build340（结构照搬柴阅，配色仍是轻阅深色）

---

## 0. 一句话

**build340 只搬了结构、配色还是轻阅的深色 ⇒ 登录页成了「柴阅表单 + 轻阅深色卡片」两套皮。**
这一版**连配色一起换成柴阅**：浅色玻璃 + 明黄 accent + 柴阅的衬线大标题 ⇒ **整页就是柴阅那套 UI**。

---

## 1. ⭐⭐⭐⭐⭐ **具体换了哪些色**

| 位置 | 之前（build340） | **现在（build341）** |
|---|---|---|
| 页面底色 | `PageBackdrop()`（轻阅深色插画） | **`palette.bg`**（柴阅 `Tok.bg` = F7F4EF 浅米色）⭐⭐⭐ |
| 环境配色 | 随 App 走**深色**（轻阅根部强制 `.dark`） | **强制 `.preferredColorScheme(.light)`** ⇒ 柴阅动态色取浅色那套 ⭐⭐⭐⭐⭐ |
| 卡片 | `glassCard`（轻阅深色玻璃） | **`palette.card`**（FFFEFC）+ `palette.separator` 描边 ⭐⭐⭐ |
| 正文 | `Theme.ink` | `palette.field` ⭐⭐⭐ |
| 次要文字 | `Theme.sub` | `palette.secondary` ⭐⭐⭐ |
| 强调 / 主按钮 | `Theme.accent`（青色） | **`palette.accent`（明黄 FFD508）** ⭐⭐⭐⭐⭐ |
| 次级按钮 | 轻阅玻璃胶囊 | `ChaiyueActionButtonStyle`（buttonFill 底 + field 字）⭐⭐⭐ |

⇒ ⇒ **整个登录页里一处 `Theme.` / `glassCard` / `PageBackdrop` 都不剩**（门禁现在逐字盯着这条）⭐⭐⭐⭐⭐

⭐ **柴阅的配色从哪来**：包里本来就有公开的 `ChaiyueLoginPalette.chaiyue`（柴阅原版 8 个色），这一版又补了 **页面底色 `bg`（= `Tok.bg`）与卡片底色 `card`（= `Tok.card`）**，并从门面转出给宿主用（宿主不能 `import ChaiyueReader`，会模型撞名）⭐⭐⭐

---

## 2. ✅ 结构（build340 已做，这版保留）

```
衬线大标题（源名）
┌ 一行「变量设置」  图标 + 文字 + 右侧 `>` ┐   ← 点它展开/收起
┌─ 当前状态 ───────────── 点击复制 ─┐
│ 【结论】… 令牌：有效 …                │   ← 带 ────── 分隔线的多行
│ ────── 登录中心 ────── 未填写          │
└ [检测登录状态] [重置引擎] [退出登录] ┘   ← 三个动作收在这张卡里
站方返回 / 番茄 sessionid（需要时才出现）
        ┌──── 底部吸底大按钮「登录」 ────┐  ← 柴阅的 AccentButton（明黄）
```

---

## 3. ⭐⭐⭐⭐⭐ **门禁**：`reader-login-ui`（**38 项** + 变异 **8 项**）

新增的一组（②B）专盯「**不许两套皮**」：

| 断言 | 抓什么 |
|---|---|
| 登录界面里**不出现** `Theme.` | 又混进轻阅深色了 ⭐⭐⭐ |
| **不出现** `glassCard` | 卡片不是柴阅观感 ⭐⭐⭐ |
| **不出现** `PageBackdrop` | 底色还是轻阅深色插画 ⭐⭐⭐ |
| 用的是 `ChaiyueLoginPalette` 且用到 `palette.bg` / `palette.card` | 确实在用柴阅配色 ⭐⭐⭐ |
| 有 `.preferredColorScheme(.light)` | 柴阅动态色取浅色那套 ⭐⭐⭐⭐⭐ |
| 门面转出了 `ChaiyueLoginPalette` | 宿主拿得到 ⭐⭐⭐ |
| 包内 palette 有 `bg = Tok.bg` / `card = Tok.card` | 不会漂 ⭐⭐⭐ |

**变异 8/8 绿**：加回 NavigationStack ／ 删「重置引擎」／ 插槽默认值改成非 nil ／ 桥接层不透传 ／ 主界面加回按钮 ／ 删 init 参数（CI640 那类错）／…

---

## 4. 📋 门禁与 CI（实测）

- **全量门禁**：`bash test/run-all-gates.sh` ⇒ **EXIT=0 全绿**
  （`reader-login-ui` 38/0、`变异(登录界面)` 8/0 …）⭐⭐⭐
- **CI**：run `46548486964`（head `68bdd011`）**全绿** ⇒ **本交付的二进制就是这个 run 的产物** ⭐⭐⭐⭐⭐
- **二进制复验（实测 build341 产物）**：

| 项 | 结果 |
|---|---|
| `CFBundleVersion` | **341** ✔（`com.qireaderlite.app`） |
| **隔离擦除 thunk** | **0 个**（335=2 → 336=2 → 337=0 → 338=0 → 339=0 → 340=0 → **341=0**）⭐⭐⭐⭐⭐ |
| 登录页新能力进包 | `ChaiyueLoginAction` 18 ✔｜`extraCards` 38 ✔｜`bottomLeading` 21 ✔｜`glassField` 2 ✔ |
| 老阅读器符号 | `PagedReaderUI` / `ReaderPaginator` / `PagedChapterPager` / `ReaderLayoutConfig` / `QRSlider` / `SwiftScrollReaderView` **全部 0 命中** ✔ |

- **交付件校验**：
  - `QingYue-build341.zip` ⇒ sha256 `66e168e1879e97274b456936855a758a2999729f58f26a64877c7ec18a0244c2` ⭐⭐⭐
  - `QingYue-build341-noprov.zip` ⇒ sha256 `522487b3376e8910d9c0603f95a54ec8ccfe00ceaee73f3694ef67b8216e0ce6` ⭐⭐⭐

- ⚠️ **途中 CI 抓了我两次**（都是这一版引入的）：
  ① run645：`enum 'Tok' is internal and cannot be referenced from a default argument value`
     ⇒ **public 类型的默认参数属于 API 面 ⇒ 不许引用 internal 类型** ⇒ 改成必填参数 + 在 `chaiyue` 静态量里显式传 ⭐⭐⭐⭐⭐
  ② run646：`cannot find 'palette' in scope`（文件级 `extension View` 拿不到实例成员）
     ⇒ 改用静态的 `ChaiyueLoginPalette.chaiyue` ⭐⭐⭐⭐⭐
  ⇒ ⇒ 两条都**写进了门禁**（42 项）+ 对应变异（G/H）⇒ 这类错以后沙盒就能抓 ⭐⭐⭐⭐⭐

---

## 5. 📱 **用户怎么验**

书源列表 → 行右侧**钥匙图标** ⇒ 登录面板应该是**浅色**的：

1. 衬线大标题（源名）
2. 一行「变量设置」（图标 + 文字 + 右侧 `>`）⇒ 点它展开/收起
3. 「当前状态」卡：右上「点击复制」；卡底部三个动作（检测登录状态 / 重置引擎 / 退出登录）
4. 底部**明黄**大按钮「登录」+ 左边「关闭」

⚠️ **如果你想要「连浅色都随 App 切」**（而不是固定浅色）⇒ 说一声 ⇒ 我把 `.light` 去掉、让 `Tok` 的动态色跟着系统走（那样深色下就是柴阅的深色那套）⭐⭐⭐
