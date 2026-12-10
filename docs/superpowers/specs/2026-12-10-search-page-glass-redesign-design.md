# 搜索页 UI 重做 —— 与发现页/书源页统一到同一套玻璃设计（2026-12-10）

## 背景

用户反馈：「搜索页面的 ui 没适配」⇒ 确认是**视觉不统一**：搜索页还停在旧设计语言，
而发现页（DiscoverView）/书源页早就是现在的玻璃设计。

### 现状逐项对照（读代码得出）

| 位置 | 搜索页现在 | App 其它页 |
|---|---|---|
| 页面底 | 无（系统底色） | `PageBackdrop()` |
| 顶部条 | `Divider()` + `Theme.card` 实色条 | 玻璃层 |
| 搜索框 | `Theme.sub.opacity(0.1)` 普通圆角矩形（radius 10） | `glassCapsule(noMaterial: true)` 44pt 大胶囊 |
| 结果列表 | `List`（要靠 `listRowBackground(Color.clear)` 等补丁压住玻璃卡片） | `ScrollView` + `LazyVStack(spacing: 12)` |
| 书源选择 | 裸图标 `line.3.horizontal.decrease.circle` | 文字胶囊 + `chevron.down` |
| 空/错态 | `EmptyHint` / `ErrorHint` 满屏撑开 | 同样组件，放在滚动内容里 |

## 目标

把搜索页改成发现页那一套：**一眼看上去是同一个 App**，且不引入新的动效语言、不改搜索逻辑。

## 方案（用户选定：照发现页 = 方案 A）

### A（采用）大搜索框在内容区顶部，随内容滚走

- 搜索框是滚动区的**第一项**，和结果在**同一个 ScrollView** 里；
- 书源选择做成**带文字的玻璃胶囊**，放在搜索框下面一行；
- 优点：与发现页完全同构；搜索页是「搜完看结果」的页面，搜索框滚走更清爽；
- 代价：滚动到下面时搜索框看不见了（发现页用户已接受）。

### B（未采用）搜索框固定在顶部不滚

- 优点：随时能改关键词；
- 代价：顶部常驻一条玻璃条，与发现页不一致，且占掉一屏高度。

### C（未采用）保持现在一行三控件，只换材质

- 优点：改动最小；
- 代价：输入框被来源图标和按钮挤窄，仍与其它页不像。

## 结构

```
SearchView
├── ZStack
│   ├── PageBackdrop()                    // 壁纸打底
│   └── ScrollView                        // 只有一个滚动容器
│       ├── searchBar                     // 第一项（搜索框只渲染这一处）
│       │   ├── 玻璃大搜索框 44pt（glassCapsule(noMaterial: true)）
│       │   │   ├── 放大镜 icon
│       │   │   ├── TextField("书名或作者")
│       │   │   └── 清除按钮（Pressable）
│       │   └── 次行：书源玻璃胶囊（Menu：全部书源 / 单个源）+ 搜索按钮
│       └── content                       // 结果 / 空态 / 错误态
│           ├── 搜索中（顶部细提示，不遮挡已有结果）
│           ├── 空态 EmptyHint
│           ├── 错误 ErrorHint
│           └── LazyVStack(spacing: 12) + BookRow 玻璃卡片 + cardAppear(i)
```

## 硬性约束（都是踩过的坑，不许退回去）

1. **搜索框只渲染一处** ⇒ 发现页当初两处各放一份，打字时 TextField 被销毁重建，
   键盘被关、字被清空（用户原话「打字会自动断掉」）。⇒ 本次源码里 `TextField` 只能出现一次。
2. **放输入框的玻璃必须 `noMaterial: true`** ⇒ Material 跟动画背景反复重采样，打断输入法组合。
3. **左右留白加在 content 上，不加在 ScrollView 上** ⇒ 否则滚动条被内缩，不贴屏幕边缘。
4. **保留点卡片放大转场**（`pickedBook` + `pageZoomDestination` + `pageZoomSource`）⇒ 现有功能不许丢。
5. **不新增动效语言** ⇒ 只用现成的 `cardAppear`（发现页已在用）+ `Pressable`；不为了「显得新」加新动画。
6. **不动搜索逻辑** ⇒ 并发搜全部书源、`BookDedup` 去重、按书源顺序排序、错误文案，全部原样保留。

## 门禁

新增 `test/search-page-glass-ui.test.js`（静态断言）+ 变异对照：

- 必须用 `PageBackdrop()`；
- 必须用 `glassCapsule(noMaterial: true)`（放输入框的玻璃不许带 Material）；
- 必须用 `LazyVStack`；**不许**再出现 `List(`；
- 书源选择必须是「Menu + 文字 + chevron」，不许退回裸图标；
- 必须保留 `pageZoomDestination` / `pickedBook`；
- 源码里 `TextField` 只能出现一次（搜索框只渲染一处）。

变异：去掉 `noMaterial` / `LazyVStack` 换回 `List` / 书源胶囊换回裸图标 / 多加一个 TextField ⇒ 必须全红。

## 交付

照旧：两个 `.zip`（主包 / 无描述文件包）+ 交付说明 md；版本号 +1。
