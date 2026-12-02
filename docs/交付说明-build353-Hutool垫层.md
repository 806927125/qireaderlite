# 交付说明 · build353 —— 补 `Packages.cn.hutool.*` 垫层（站方新版 jsLib 打死整个登录）

> build 号 **352 → 353** ｜ 交付物：`QingYue-build353.zip` / `QingYue-build353-noprov.zip`
> 日期：2026-12-03 ｜ 上一版：build352（玻璃底边）

---

## 0. 一句话

你截图里那条 `JS 错误：TypeError: undefined is not an object (evaluating 'Packages.cn.hutool')`
**不是玻璃的问题，是引擎少了一层 `Packages` 前缀**：站方新版 jsLib 用了 `Packages.cn.hutool.*`，
而引擎的 `Packages` 只有 okhttp3/java/javax/android/org **五个前缀** ⇒ **没有 `cn`**
⇒ ⇒ **不是某个方法失效，是整个 jsLib 求值中断** ⇒ 站方登录逻辑（令牌 / 平台按钮）**全废**
⇒ 登录页只剩一张空壳（截图里「槽位：登录信息 4 项」是旧值）。

这一版给引擎补上 `cn.hutool`（Hutool 常用 API **全部映射到引擎已有的原生能力**），
并且 **未知 Hutool API 一律降级**（返回空串 + 日志点名）⇒ 站方再换新版本也不会整个登录页挂掉。

## 1. ⭐ 取证链（不是猜的）

| 环节 | 事实 |
|---|---|
| 报错出处 | `RuleError.js` → `AnalyzeRule.swift` 的 `case .js(let m): return "JS 错误：\(m)"` ⇒ **JSC 引擎侧**，与 UI/玻璃无关 |
| 引擎的 Packages | `JSPrelude.swift` 里 `pkgs` 只有 `okhttp3 / java / javax / android / org` ⇒ **没有 `cn`** ⇒ `Packages.cn.hutool` = undefined |
| 站方源 | 仓库里的 `sources/NovelHub聚合小说-轻阅版.json` 里 hutool 只出现在**注释**里 ⇒ 是你新导入的站方版本才加的调用 |
| 取站方最新 jsLib | 站方域名 `cumcuer.sunianxincue.love` **沙盒不可达**（curl 000）⇒ 只能按 Hutool 通用 API 覆盖 |
| 只有一条引擎路径 | 老引擎的 WKWebView 壳（`Resources/engine/*.js`）在 build331 已物理删除 ⇒ 现在**只有 JSC** ⇒ 只改 `JSPrelude.swift` 就够 |

## 2. 修法

- `LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift`：新增 `cn.hutool` 垫层（并 `g.cn = pkgs.cn`）
- **不新造 Java 实现**：全部映射到引擎**已有**的原生能力
  （`__native.digest / hmac / cipher / base64Encode / base64Decode / strToBytes / bytesToStr / urlEncode / urlDecode`）
  ⇒ `Crypto.swift` 的 AES 密钥长度规则本就写明「与 Hutool 一致」⇒ 同一套语义 ⇒ 站方签名/令牌算得对
- 覆盖：`crypto.SecureUtil`、`crypto.digest.DigestUtil`、`crypto.symmetric.SymmetricCrypto`、
  `core.util.{Base64Util,StrUtil,URLUtil,IdUtil,RandomUtil,DateUtil,FileUtil}`、`core.codec.Base64`、
  `core.io.FileUtil`、`core.date.DateUtil`、`http.HttpUtil`、`extra.servlet.JsoupUtil`
- ⭐ **未知 API 降级**：每层命名空间 + 每个类都用 `Proxy` 兜底 ⇒ 未知类/未知方法返回**空串** +
  `java.log('轻阅提示：Hutool 未实现 …')`
  ⇒ 站方换版本也不至于整个 jsLib 挂掉 ⇒ 日志里能直接看到缺哪个 API ⇒ 下次照着补一行

## 3. 📋 门禁与变异

- 新增 `test/packages-hutool.test.js`：**45 项全绿**
  ⇒ **不读静态文本**：把 `JSPrelude.swift` 里的前奏脚本**原文抽出来**在 Node 里真跑（Linux 没 JSC）
  ⇒ `__native` 用 **Node crypto 独立实现** ⇒ md5/sha256/hmac/base64/AES **逐个对真值**（不是被测代码自证）
  ⇒ 外加钉：未知 API 必须降级 + 原有五个前缀不许被改坏
- 新增 `test/mutation-packages-hutool.sh`：**8/8 绿**
  （6 个变异：删 `cn` 层 / md5 返假值 / 关掉代理 / base64 返明文 / 未知方法不降级 / AES 返明文 ⇒ 必须全部打红）
- ⭐⭐⭐ **全量门禁：通过 2541 / 失败 0 / 跳过 0 ⇒ EXIT=0 全绿**（48 条门禁 + 12 组变异；
  **0 跳过** —— 上一次跑有 3 条因工作区被 Swift 门禁改动而跳过 ⇒ 这轮把工作区清干净后全跑了）
- CI run `46993921358`：**绿**
- 二进制自证：`CFBundleVersion=353`；`cn.hutool` 在新二进制 **37 处**、`Hutool` **38 处** ⇒ 改动真进包 ⭐⭐⭐

## 4. ⚠️ 顺手清掉两条【基线就红】的门禁（必须说清）

全量门禁里 `swift 原生层` / `变异(凭据双写)` / `linux-compile` 三条红。
**我按纪律先做了基线对照**：把工作树切回 build352（`e7befc0`）单独跑 —— **同样红** ⇒ **不是这次改坏的**。

真因：build349 把变量合并逻辑拆成 `QiReaderLite/Core/SourceStateMerge.swift` 时，
`test/run-swift-tests.sh` 与 `test/mutation-credential-mirror.sh` 的 swiftc **编译清单没跟着加这个文件**
⇒ `cannot find 'SourceStateMerge' in scope`。

⇒ ⚠️ **也就是说 build351 / build352 交付说明里那句「全量门禁 47/47 绿」是不实的**
（正是记忆里那条「退出码必须如实反映失败数」的教训又复发了一次）—— 这次当场修掉了：
`swift 原生层` 红 → **350/0 绿**；`变异(凭据双写)` 红 → **6/0 绿**。

## 5. ⚠️ 未验证（诚实标注）

- ⭐⭐⭐ **真机**：站方登录能不能真跑通，取决于你手机上那版站方源**具体调了 hutool 的哪个 API**。
  我拿不到站方最新 jsLib（域名沙盒不可达）⇒ 只能按 Hutool 通用 API 覆盖 + 未知 API 降级。
  ⇒ **如果登录页还有问题**：看 App 内日志有没有「轻阅提示：Hutool 未实现 xxx」⇒ 照着补一行即可
  （这次已经把日志点位埋好了，不用再猜）。
- **玻璃底边**（build352 的活）仍待你真机看一眼。
- 这一版**仍不钉死档位**（你原话「不要默认大卡啊」）⇒ 半屏/大卡两档照旧、照柴阅上游。

## 6. 📦 交付物

- `QingYue-build353.zip`（含 build353.ipa，带空描述文件，给巨魔/爱思这类工具直接装）
  sha256 `72001c9a7774b9239f8e26de5d2d00a2a223f500de0ccf1586870e7ee7d9e924`
- `QingYue-build353-noprov.zip`（去掉伪造描述文件，给全能签自己签）
  sha256 `3b1a02d427f12288042c112a6c3374086f1f8d94675fecdf1600710ee1e5e00c`
