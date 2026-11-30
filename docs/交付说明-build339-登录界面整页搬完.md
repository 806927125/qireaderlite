# 交付说明 · build339 —— 登录界面**整页**搬成柴阅形态（能力一个不丢）

> build 号 **338 → 339** ｜ 交付物：`QingYue-build339.zip` / `QingYue-build339-noprov.zip`
> 日期：2026-12-01 ｜ 上一版：build338（站方线路 + 401 鉴权引导）

---

## 0. 一句话

**你那句「怎么只有按钮搬了」是对的——之前只搬了表单那一块。** 这一版把**整页**换成柴阅的登录界面（柴阅自己的大标题、卡片、按钮网格、**底部吸底主按钮条**），而**轻阅原来那些能力一个都没删**，只是改走插槽进了柴阅的布局。

---

## 1. ⭐⭐⭐⭐⭐ **查出来的事实：之前到底差在哪**

柴阅上游的登录界面本体是 `App/Sources/Screens/Sources/SourceSheet.swift` 里的 **`LoginForm`**：

| 柴阅的整页观感 | 轻阅之前 |
|---|---|
| **大标题**（衬线 24、`Tok.fFg`、水平 24、顶部 28） | ❌ 没有（轻阅用的是导航标题） |
| **连续输入项合成一张卡片**（`CardGroup`，分隔内缩 18） | ✅ 已有 |
| **连续按钮排成网格**（列数取站方 `flexBasisPercent`） | ✅ 已有 |
| **底部吸底主按钮条**（`BottomBar` + `AccentButton`） | ⚠️ 有，但**被塞在滚动流里 ⇒ 不吸底** |
| 唯一的 `ScrollView` | ❌ 轻阅又套了一层 ⇒ **嵌套滚动** |
| `.environment(\.onGlass, true)` + 半屏/大卡 sheet | ❌ 轻阅外面还套着 `NavigationStack` + 导航标题「登录」+ 右上角「好」 |

⇒ ⇒ 结果就是：**两个标题**（柴阅的大标题 + 轻阅的导航标题）、**底部主按钮条不吸底**、**嵌套滚动** ⇒ 观感根本不是柴阅那样 ⇒ 「怎么只有按钮搬了」⭐⭐⭐⭐⭐

⭐ **而轻阅的能力（站方原文 / 书源变量 / 番茄兜底 / 登录状态检测 / 退出登录 / 引擎急救）其实都还在**，只是**风格不统一**：一堆旧玻璃卡片挂在柴阅表单下面 ⇒ 这一版把它们**收进柴阅的布局**里 ⇒ **观感统一 + 功能一个不丢** ⭐⭐⭐⭐⭐

---

## 2. ✅ 这一版改了什么

### 2.1 ⭐⭐⭐⭐⭐ **插槽化扩展**（不污染柴阅原版）

在包内 `ChaiyueLoginForm` 上加三个**默认空**的扩展插槽：

| 插槽 | 作用 | 轻阅放了什么 |
|---|---|---|
| `extraActions: [ChaiyueLoginAction]` | 进**按钮网格**（与站方按钮同一套观感：圆角 16 / 行高 50 / 图标+文字） | 退出登录 / 检测登录状态 / 重置引擎 ⭐⭐⭐ |
| `extraCards: AnyView?` | 进**表单下方的同一滚动流** | 站方原文 / 书源变量 / 番茄 sessionid / 登录状态检测 / 检测结果 ⭐⭐⭐ |
| `bottomLeading: AnyView?` | 进**底部主按钮条左侧** | 「关闭」（替代原来右上角那个「好」）⭐⭐⭐ |

⇒ **默认空 ⇒ 柴阅原版行为一字不变**（扩展是轻阅自己的，不动上游语义）⭐⭐⭐

### 2.2 ⭐⭐⭐ **宿主侧：整层旧壳删掉**

```
ZStack {
    PageBackdrop()                    // 轻阅的玻璃底（保留）
    ChaiyueLoginFormBridge(            // ⭐ 柴阅表单 = 唯一的滚动容器
        …  extraActions: loginActions,
           extraCards: AnyView(extraCards),
           bottomLeading: AnyView(closeButton) )
}
```

⇒ 删掉：`NavigationStack` / `navigationTitle("登录")` / 右上角「好」/ **外层 `ScrollView`** ⇒ ⇒ **两个标题没了、底部条吸底了、嵌套滚动没了** ⭐⭐⭐⭐⭐

### 2.3 顺手清掉的脏东西

`.task` 里**重复了 4 次**的 `variableText = SourceVariables.variable(...)`（2026-10-27 那两次改动叠出来的）⇒ 收成 1 次 ⭐⭐⭐

---

## 3. ⭐⭐⭐⭐⭐ **门禁**：`reader-login-ui`（24 项 + 变异 6 项，已注册进总门禁）

| 组 | 钉什么 |
|---|---|
| ① 整页是柴阅的 | 宿主**不许**再有 `NavigationStack` / `navigationTitle` / 右上角「好」/ 外层 `ScrollView` ⭐⭐⭐ |
| ② 能力一个都不丢 | 三个能力按钮 + 五项卡片**逐个点名**，少一个就红 ⭐⭐⭐ |
| ③ 原版不被污染 | 三个插槽**默认空** + 桥接层**逐个透传**（宿主不能 `import ChaiyueReader` ⇒ 必须转出类型别名）⭐⭐⭐ |

**变异对照 6/6 绿**：把 `NavigationStack` 加回来 / 删掉「重置引擎」/ 把 `extraCards` 默认值改成非 nil / 桥接层不��传 ⇒ **四种「把修复改回去」全被抓住** ⭐⭐⭐⭐⭐

---

## 4. 📋 门禁与 CI

- **全量门禁**：`bash test/run-all-gates.sh` ⇒ **EXIT=0 全绿**（含新门禁 `reader-login-ui` 24/0、`变异(登录界面)` 6/0）⭐⭐⭐
- **CI**：run `46499998201`（head `7ec3153d`）**全绿**（柴阅引擎权威测试 + 7 个真机探针 + 编译 + 打包）⭐⭐⭐
  ⇒ **本交付的二进制就是这个 run 的产物** ⭐⭐⭐⭐⭐
  ⚠️ 途中 run `46496681995` 曾红一次：**唯一错误**是「插槽加了属性却忘了写进 init」
  ⇒ 因为 `ChaiyueLoginForm` 有**自定义 init** ⇒ Swift **不再生成成员wise init**
  ⇒ ⇒ 「extra arguments at positions #7,#8,#9」⇒ **这类错只有 CI 抓得到**（沙盒编不了 iOS 目标）
  ⇒ ⇒ 所以门禁补了「插槽必须写进 init」的断言（24 → **28 项**）+ 变异 E ⭐⭐⭐⭐⭐
- **二进制复验（实测 build339 产物）**：

| 项 | 结果 |
|---|---|
| `CFBundleVersion` | **339** ✔（`com.qireaderlite.app`） |
| **隔离擦除 thunk** | **0 个**（335=2 → 336=2 → 337=0 → 338=0 → **339=0**）⭐⭐⭐⭐⭐ |
| 登录界面新能力进包 | `ChaiyueLoginAction` **18** 个符号 ✔｜`extraCards` 22 ✔｜`extraActions` 21 ✔｜`bottomLeading` 21 ✔ |
| 老阅读器符号 | `PagedReaderUI` / `ReaderPaginator` / `PagedChapterPager` / `ReaderLayoutConfig` / `QRSlider` / `SwiftScrollReaderView` **全部 0 命中** ✔ |

- **交付件校验**：
  - `QingYue-build339.zip` ⇒ sha256 `1fbff694026a3071aaaffc0cfa48105c74765c0ac0dda5ddcc6ac90354c8fc5b` ⭐⭐⭐
  - `QingYue-build339-noprov.zip` ⇒ sha256 `bb452cf4837dfe8f685a678fdbcfb3494ef52be1d07dc0cc7bd79784ecfed4af` ⭐⭐⭐

---

## 5. 📱 **用户怎么验**

1. 装 **`QingYue-build339-noprov.zip`**（全能签用这个）⭐⭐⭐
2. 书源列表 → 点行右侧的**钥匙图标** ⇒ 打开登录面板 ⇒ ⭐⭐⭐
   - **标题只有一个**（柴阅那个大标题，不再有导航标题）
   - **输入项是卡片**、**按钮是网格**
   - **底部是吸底的「登录」主按钮**，**左边是「关闭」**
   - **你的老功能都还在**：退出登录 / 检测登录状态 / 重置引擎（在按钮网格里），站方原文 / 书源变量 / 番茄 sessionid / 登录状态检测（在下方卡片区）⭐⭐⭐⭐⭐
3. 滑动看是否**只有一个滚动容器**（不再双层滚动）⭐⭐⭐

⚠️ **如果你觉得某个老功能不该出现在登录页**（比如「重置引擎」这种救急用的），说一声，我把它挪到设置页或诊断面板 ⭐⭐⭐
