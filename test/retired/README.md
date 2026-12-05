# test/retired —— 已退役组件的门禁（2026-12-05 归档）

这些门禁测的是**已经不存在的组件** ⇒ 跑起来必红（引用已删文件）⇒ 归档而不是删掉，
留个出处，方便以后想复活时翻。

| 文件 | 测的东西 | 为什么退役 |
|---|---|---|
| `sextant-filter.test.js` | 栖阅同款（Sextant）过滤表达式求值器 | 求值器在老 JS 引擎里（`QiReaderLite/Resources/engine/sextant-filter.js`）⇒ 换柴阅引擎后连文件一起删了 ⇒ **当前 App 不支持那套过滤 DSL**（`ChaiyueModels.BookSource` 与 App 侧都没有 filter 字段）
| `request-timeout-budget.test.js` | JS 侧等待时间要覆盖原生侧最坏耗时 | 测的是老 JS 引擎的 `java-api.js` 资源
| `station-var-bridge.test.js` | 站方变量感知的 source 接线 | 测的是老 WebView 引擎 `QiReaderLite/Engine/WebViewJSExecutor.swift`
| `webview-bridge-contract.test.js` | 新引擎链路（WebViewJSExecutor）桥接契约 | 同上（老 WebView 引擎已退役，现在是柴阅 Swift 引擎）
| `explore-kinds-parity.test.js` | 旧引擎 JS ⇔ 新 Swift 的分类归一化对拍 | oracle 文件 `test/explore-kinds-parity.js` 随旧引擎一起删了 ⇒ 这条已改由 `chaiyue-port-contract` 钉
| `mutation-station-var.test.js` | 变异测试（站方变量） | 它去调一个不存在的 `var.sh` ⇒ 脚本自己就崩了

⚠️ **注意**：`sextant-filter` 归档 = **栖阅那套过滤表达式在当前版本里没有实现**。
哪天要补这个功能，从这里把用例捞出来，对着柴阅引擎的规则层重写。
