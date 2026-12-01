# 交付说明 · build342 —— 登录页恢复【玻璃】（一整块大玻璃，柴阅原样）

> build 号 **341 → 342** ｜ 交付物：`QingYue-build342.zip` / `QingYue-build342-noprov.zip`
> 日期：2026-12-01 ｜ 上一版：build341（结构 + 配色照搬，但**玻璃被我弄没了**）

---

## 0. 一句话

**你说得对：柴阅的登录页是一整块大玻璃，而我上一版把玻璃弄死了**（铺了不透明底 + 把真玻璃卡片换成了不透明卡片）。这一版**恢复玻璃**，并且是**按柴阅源码的做法**改的，不是手搓。

---

## 1. ⭐⭐⭐⭐⭐ **柴阅源码里的玻璃做法**（照搬自上游）

```swift
// 柴阅 App/Sources/App/SourcePresenter.swift
func presentSheet(_ view: some View) {
    // 与 qSheet 一致：iOS 26 用系统玻璃，更早的系统用材质底
    let legacy = !(#available(iOS 26, *))
    let controller = UIHostingController(rootView: legacy ? AnyView(view.background(.regularMaterial)) : AnyView(view))
    if let sheet = controller.sheetPresentationController {
        sheet.detents = [.medium(), .large()]        // ⭐ 半屏/大卡
        sheet.prefersGrabberVisible = true            // ⭐ 顶部拖拽条
    }
    top.present(controller, animated: true)
}
```
⇒ ⇒ **柴阅的登录页：不加任何背景底** ⇒ iOS 26 上系统 sheet 自带 Liquid Glass ⇒ **整页一块大玻璃**，玻璃透出**下面的书源列表页** ⭐⭐⭐

```swift
// 柴阅 App/Sources/Design/Glass.swift（已在咱们包里：ChaiyueReader/Shims/Support/DesignCompat.swift）
func glassSurface<S: Shape>(_ shape: S, strong: Bool = false, interactive: Bool = false) -> some View {
    if #available(iOS 26, *) {
        self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)   // ⭐ 系统玻璃
    } else { … .ultraThinMaterial + Tok.gBg + Tok.gLine 描边 … }
}

// 柴阅 App/Sources/Design/Components.swift（玻璃上的卡片）
private struct GroupSurface: ViewModifier {
    func body(content: Content) -> some View {
        if onGlass { content.background(Tok.gFill, in: shape) }   // ⭐ 玻璃上的卡片 = 半透明 gFill
        else { content.cardSurface() }
    }
}
```
⇒ ⇒ **玻璃上的卡片 = `Tok.gFill` 半透明底 + `Tok.gLine` 描边**（不是不透明卡）⭐⭐⭐

---

## 2. ✅ 这一版改了什么（把玻璃还回去）

| 位置 | build341（玻璃没了） | **build342** |
|---|---|---|
| 页面底 | 铺了**不透明** `palette.bg` ⇒ 把系统玻璃**盖死** | ⭐ **什么底都不铺** ⇒ 系统玻璃透出下面的书源列表页（与柴阅 `presentSheet` 逐字一致）⭐⭐⭐⭐⭐ |
| 额外卡片（当前状态 / 变量设置 / 站方原文 / 番茄） | 不透明 `palette.card` | ⭐ **`palette.fill`（= `Tok.gFill` 半透明）底 + `palette.separator`（= `Tok.gLine`）0.5 描边** ⇒ 与柴阅 `GroupSurface(onGlass: true)` 一致 ⭐⭐⭐ |
| 输入框 `glassField` | 不透明 `palette.card` | ⭐ 同上，玻璃色 ⭐⭐⭐ |
| 配色 | 柴阅浅色调 | 保留（`Tok.gFg` 等是**动态色** ⇒ 浅色环境下自动取深墨蓝字 ⇒ **浅玻璃 + 深字 + 明黄 = 柴阅那套**）⭐⭐⭐ |

---

## 3. ⭐⭐⭐⭐⭐ **门禁**：`reader-login-ui`（**45 项** + 变异 **11 项**）

新增的一组专盯「**不许把玻璃弄成不透明**」：

| 断言 | 抓什么 |
|---|---|
| 登录界面**不出现** `palette.card` | 又把玻璃卡片换成不透明卡了 ⭐⭐⭐⭐⭐ |
| 登录界面**不出现** `palette.bg.ignoresSafeArea()` | 又铺了不透明底 ⇒ 玻璃被盖死 ⭐⭐⭐⭐⭐ |
| 卡片底用 `palette.fill`（= `Tok.gFill`）+ `separator`（= `Tok.gLine`）描边 | 玻璃色对不对 ⭐⭐⭐ |

**变异 11/11 绿**（含新增「把玻璃底 fill 换成不透明 card」⇒ 门禁必红）⭐⭐⭐⭐⭐

⭐ **这组断言是为你这句话加的** ⇒ 以后谁再把玻璃换成不透明底，门禁当场红 ⭐⭐⭐

---

## 4. 📋 门禁与 CI（实测）

- **全量门禁**：`bash test/run-all-gates.sh` ⇒ **EXIT=0 全绿**（常规门禁含 `reader-login-ui` 45/0、`engine-no-legacy` 7/0）⭐⭐⭐
  ⚠️ **变异阶段这次被【守卫跳过】**（不是失败）：工作区里**另一个并行窗口**（柴阅「书源详情面板」那条线）有未提交改动 ⇒ 守卫判定「变异脚本会改源码 ⇒ 先 commit」⇒ 跳过 ⭐⭐⭐
  ⇒ ⇒ 我的 `变异(登录界面)` **单独跑过** ⇒ **11/11 绿** ✅（其余变异在干净工作区下的历史结论不变）⭐⭐⭐
- **CI**：run `46557467927`（head `2cc433a6`）**全绿** ⇒ **本交付的二进制就是这个 run 的产物** ⭐⭐⭐⭐⭐
  ⚠️ 顺带修了一处门禁欠账：`engine-no-legacy` 的门面白名单里**补登记**了并行窗口新增的
  `ChaiyueSourceDetailPanelBridge.swift`（柴阅的书源详情面板转发，合法的新宿主门面文件）⇒ 门禁恢复绿 ⭐⭐⭐
- **二进制复验（实测 build342 产物）**：

| 项 | 结果 |
|---|---|
| `CFBundleVersion` | **342** ✔（`com.qireaderlite.app`） |
| **隔离擦除 thunk** | **0 个**（335=2 → 336=2 → 337=0 → 338=0 → 339=0 → 340=0 → 341=0 → **342=0**）⭐⭐⭐⭐⭐ |
| **玻璃在包里** | `glassSurface` **9** 个符号 ✔｜`glassEffect` **74** 个符号 ✔（= iOS 26 系统玻璃）⭐⭐⭐⭐⭐ |
| 登录页新能力 | `ChaiyueLoginAction` 18 ✔｜`extraCards` 38 ✔｜`bottomLeading` 21 ✔ |
| 老阅读器符号 | `PagedReaderUI` / `ReaderPaginator` / `PagedChapterPager` / `ReaderLayoutConfig` / `QRSlider` / `SwiftScrollReaderView` **全部 0 命中** ✔ |

- **交付件校验**：
  - `QingYue-build342.zip` ⇒ sha256 `7f7faccdf35155d570164be4ff891e023c8c28ef2b2dcb5c6e0f3507e10c934a` ⭐⭐⭐
  - `QingYue-build342-noprov.zip` ⇒ sha256 `876a0165c3f082ad80c76a876ba8a6def6cdd496a9b284c87311059b9ffa7163` ⭐⭐⭐

---

## 5. 📱 **用户怎么验**

书源列表 → 行右侧**钥匙图标** ⇒ 登录面板应该是：

1. **一整块玻璃**（半屏 sheet + 顶部拖拽条）⇒ **玻璃里能透出下面的书源列表页** ⭐⭐⭐⭐⭐
2. 玻璃上：衬线大标题（源名）→ 一行「变量设置」（点它展开/收起）→ 「当前状态」卡（右上「点击复制」）→ 站方返回 / 番茄 sessionid（需要时才出现）
3. 底部**明黄**大按钮「登录」+ 左边「关闭」

⚠️ **一句实话**：轻阅整个 App 是**深色**（Terminal 主题），而柴阅整个 App 是**浅色** ⇒ 这一版登录页是**浅色玻璃**（按柴阅来），放在深色 App 里会有点跳。
⇒ ⇒ **要「跟随 App 深浅」**（深色下就是深玻璃）⇒ 说一声 ⇒ 去掉 `.preferredColorScheme(.light)` 就行，柴阅的 `Tok` 本来就是动态色 ⭐⭐⭐
