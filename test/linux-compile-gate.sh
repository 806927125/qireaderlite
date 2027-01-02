#!/usr/bin/env bash
# ⭐⭐⭐⭐⭐ **Linux 编译门禁：让 App 侧 `Core/` 的关键文件在沙盒里被 swiftc 真编译**
#
# ⚠️⚠️⚠️ **为什么必须有这个**（2026-10-25 build253 CI 失败事故）：
#   我改了 `SourceService.swift`（新增 `withRealTimeout`）⇒ **沙盒门禁全绿**
#   ⇒ 但沙盒的 swift 门禁**根本没编这个文件**（只编 LegadoCompat / AnalyzeUrl / Book …）
#   ⇒ 于是**多了一个 `}`** 也没人发现 ⇒ 推到 CI ⇒ **BUILD FAILED**（白等一轮 CI）⭐⭐⭐
#
# ⇒ 教训：**「门禁全绿」≠「我改的文件被编过」** ⇒ 改完必须问「这个文件在门禁里吗」⭐⭐⭐
#
# ⭐ **stub 原则**：只给**签名**，**不许给实现**
#   ⇒ 这样「多一个 `}`」「类型写错」「方法不存在」「泛型函数里嵌套类型」都会**真编译报错** ⭐⭐⭐
#   ⇒ 一旦给 stub 写实现 ⇒ 变成「用假实现验真代码」⇒ 失去意义 ⇒ 禁止 ⭐
#
# ⭐⭐⭐ **stub 挡住的东西**（2026-10-25 实证，两个都是真 bug）：
#   ① 多一个 `}` ⇒ `extraneous '}' at top level` ⇒ CI 挂
#   ② `final class Gate` 写在**泛型函数**里 ⇒ `type 'Gate' cannot be nested in generic function`
#      ⇒ CI 挂（这个是 Swift 语言规则 ⇒ 沙盒 3 秒就能抓到 ⇒ 不用等 5 分钟 CI）⭐⭐⭐
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

# ── 找 swiftc（和 run-swift-tests.sh 用同一份逻辑 ⇒ 单一真相）──
SWIFTC=""
for c in "${SWIFT:-}/usr/bin/swiftc" /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc \
         /workspace/.toolchain/swift/usr/bin/swiftc /usr/bin/swiftc /usr/local/bin/swiftc; do
  [ -n "$c" ] && [ -x "$c" ] && { SWIFTC="$c"; break; }
done
if [ -z "$SWIFTC" ]; then
  echo "⚠️ 跳过：没找到 swiftc（Linux 编译门禁跑不了）"
  exit 0
fi

# ⭐⭐⭐⭐⭐ **swift 驱动必须和 swiftc 来自【同一个工具链】**（2026-11-29 实测）⭐⭐⭐⭐⭐
#   ⇒ 原来这里调的是**裸 `swift`**（靠 PATH）⇒ 而 SWIFTC 是上面【按优先级找】的
#   ⇒ ⇒ 两者可能**不是同一个版本** ⇒ 用 6.1.2 的 swiftc + 6.3 的 swift（或反过来）⇒ 行为诡异 ⭐⭐⭐
#   ⇒ ⇒ **Swift 6.1.2 不认 `-default-isolation`**（引擎包用这个 flag）⇒
#      ⇒ 引擎包编译失败 ⇒ **整条 Linux 编译门禁红**（2026-11-29 实锤）⭐⭐⭐
#   ⇒ ⇒ 现在：**从 SWIFTC 推导出 swift 驱动** ⇒ 单一真相 ⇒ 两者必然同版本 ⭐⭐⭐
SWIFT_BIN_DIR="$(cd "$(dirname "$SWIFTC")" && pwd)"
SWIFT_DRIVER="$SWIFT_BIN_DIR/swift"
if [ ! -x "$SWIFT_DRIVER" ]; then
  echo "⚠️ 跳过：找到 swiftc（$SWIFTC）但同目录没有 swift 驱动 ⇒ 编不了包"
  exit 0
fi
# ⚠️ swiftc 是动态链的 ⇒ 不设 LD_LIBRARY_PATH 会报 libswiftCore.so 找不到
SWIFT_LIB_DIR="$SWIFT_BIN_DIR/../lib/swift/linux"
if [ -d "$SWIFT_LIB_DIR" ]; then
  export LD_LIBRARY_PATH="$SWIFT_LIB_DIR:${LD_LIBRARY_PATH:-}"
fi
echo "  （工具链：$("$SWIFTC" --version 2>/dev/null | head -1)）"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ⭐ 入口文件**必须叫 main.swift**（Swift 顶层代码限制）
cp test/linux-compile-stubs.swift "$TMP/main.swift"

# ⭐⭐⭐ **要编的 App 侧文件**（纯 Foundation 的那些 + 需要 stub 的那些）
#   ⚠️ 改这个列表时 ⇒ 同步更新门禁注释 ⇒ 免得「以为编了其实没编」⭐
FILES=(
  # ⭐⭐⭐⭐⭐ **`LegadoEngineBackend.swift` 也要编**（2026-10-25 补）
  #   ⚠️⚠️ 之前它**被 stub 掉** ⇒ 它的**类型错**沙盒抓不到
  #   （`ServiceError` 作用域那个错就是这么漏到 CI 的）⭐⭐⭐
  #   ⇒ 现在链**真引擎**编 ⇒ 它的类型错 3 秒就能抓 ⭐⭐⭐
  "QiReaderLite/Core/LegadoEngineBackend.swift"
  # ⭐⭐⭐ **柴阅移植的新文件**（2026-11-21）⇒ 必须进编译清单 ⇒ 否则类型错抓不到 ⭐⭐⭐
  "QiReaderLite/Core/ChaiyueRuntime.swift"
  "QiReaderLite/Core/ChaiyueKindsAdapter.swift"
  # ⭐⭐⭐⭐⭐ **`LegadoEngineProbe.swift` 也要编**（2026-11-21 移植柴阅实证）⭐⭐⭐
  #   ⇒ 它是**第二个** import 引擎的宿主文件 ⇒ 之前**没进清单** ⇒ 它的类型错漏到 CI 才报 ⭐⭐⭐
  #   ⇒ （旧引擎的 `AnalyzeRule` 在柴阅里是 internal ⇒ 探针编不过 ⇒ Apple 编译失败）⭐⭐⭐
  #   ⇒ **教训**：宿主里凡 import 引擎的文件，**全部**要进编译清单 ⭐⭐⭐
  "QiReaderLite/Core/LegadoEngineProbe.swift"
  # ⭐⭐⭐⭐⭐ **`ExploreKindsNormalizer.swift`**（2026-11-19 build296 真机实证）
  #   ⇒ 站方 exploreUrl 的分类归一化（**只依赖 Foundation** ⇒ 沙盒能编能跑）
  #   ⇒ 独立成文件 ⇒ 对拍门禁能【直接编它】⇒ App 与门禁同源 ⇒ 永不漂 ⭐⭐⭐
  "QiReaderLite/Core/ExploreKindsNormalizer.swift"
  "QiReaderLite/Core/SourceDiag.swift"         # ⭐⭐⭐ 引擎诊断 → 人话（2026-12-25：空结果要说「为啥空」）
  "QiReaderLite/Core/SourceStaticCheck.swift"  # ⭐⭐⭐ 书源静态检测（规则缺失 / jsLib 语法；JavaScriptCore 只在 iOS 用）
  "QiReaderLite/Core/AISourceFix.swift"       # ⭐⭐⭐ AI 修源 / 适配补丁共用的「点路径写回」（纯 Foundation）
  "QiReaderLite/Core/SourcePatch.swift"        # ⭐⭐⭐ 适配补丁（热更新）：解析 / 匹配 / 应用（纯 Foundation）
  "QiReaderLite/Core/SourceCompat.swift"       # ⭐⭐⭐ 适配规则库（热更新）：远端 compat JSON 解析（纯 Foundation）
  "QiReaderLite/Core/CompatSignature.swift"      # ⭐⭐⭐⭐ 规则库签名（HMAC-SHA256，纯 Foundation）
  "QiReaderLite/Core/AISourceGen.swift"         # ⭐⭐⭐⭐ AI 书源生成器：解析 + 校验（纯 Foundation）
  "QiReaderLite/Core/RegexTool.swift"           # ⭐⭐⭐⭐ 正则生成器（纯 Foundation）
  "QiReaderLite/Core/AIFixConversation.swift"   # ⭐⭐⭐⭐ 多轮对话式 AI 修源存储（纯 Foundation）
  "QiReaderLite/Core/SourceTestCase.swift"      # ⭐⭐⭐⭐ 书源固定用例回归（2026-12-26「全做」P0）
  "QiReaderLite/Core/SourceSnapshotStore.swift" # ⭐⭐⭐⭐ 书源自动快照（2026-12-26「全做」P0）
  "QiReaderLite/Core/ResponseCache.swift"        # ⭐⭐⭐⭐ 响应缓存层（2026-12-26「全做」P0）
  "QiReaderLite/Core/CaptureStore.swift"         # ⭐⭐⭐⭐ 抓包快照/离线回放（2026-12-26「全做」P0）
  "QiReaderLite/Core/DiagBundle.swift"           # ⭐⭐⭐⭐ 诊断包（2026-12-26「全做」P0）
  "QiReaderLite/Core/SourceQuality.swift"        # ⭐⭐⭐⭐ P1：目录体检/正文完整性/搜索容错（纯 Foundation）
  "QiReaderLite/Core/MetadataEnrich.swift"       # ⭐⭐⭐⭐ P1：元数据补全（百度百科搜索页候选）
  "QiReaderLite/Core/WhatsNew.swift"             # ⭐⭐⭐ build 1083：更新日志 + 新手引导纯逻辑
  "QiReaderLite/Core/AggregateSource.swift"      # ⭐⭐⭐ build 1087：合并源（虚拟聚合源）纯逻辑
  "QiReaderLite/Core/QiThemeManifest.swift"      # ⭐⭐⭐ build 1093：栖阅 .qitheme 主题包清单解析（纯 Foundation）
  "QiReaderLite/Core/ChapterLayout.swift"        # ⭐⭐⭐⭐ P1：章节整理（排序/合并/拆分/刷新对齐，纯 Foundation）
  "QiReaderLite/Core/BookTextSearch.swift"       # ⭐⭐⭐⭐ P2：书内搜索（正文/标题命中 + 片段 + 大小格式化，纯 Foundation）
  "QiReaderLite/Core/BookQA.swift"               # ⭐⭐⭐⭐ P2：AI 整本问答（关键词检索 + 片段挑选 + 提示词，纯 Foundation）
  "QiReaderLite/Core/ChapterSummaryStore.swift"  # ⭐⭐⭐⭐ P2：章节摘要存档（时间线对齐，纯 Foundation）
  "QiReaderLite/Core/QuoteCard.swift"            # ⭐⭐⭐⭐ P2：书摘卡片文本规整（纯 Foundation）
  "QiReaderLite/Core/ReadingReport.swift"        # ⭐⭐⭐⭐ P2：年度阅读报告 + 每日阅读目标（纯 Foundation）
  "QiReaderLite/Core/TeenMode.swift"             # ⭐⭐⭐⭐ P2：青少年模式（加盐哈希密码 / 时长上限 / 开书拦截，纯 Foundation）
  "QiReaderLite/Core/VocabStore.swift"           # ⭐⭐⭐⭐ P2：生词本（规整 / 去重 / 上限 / 导出，纯 Foundation）
  "QiReaderLite/Core/OfflineMirror.swift"        # ⭐⭐⭐⭐ P2：离线镜像快照（编解码 / 格式校验 / 目录对齐，纯 Foundation）
  "QiReaderLite/Core/CoverTone.swift"            # ⭐⭐⭐⭐ P2：封面取色（主色加权 / 规整成按钮色 / hex 往返，纯 Foundation）
  "QiReaderLite/Core/ReaderNotes.swift"          # ⭐⭐⭐⭐ P2：批注本（同 key 读批注 / 删 / 改想法 / 导出 Markdown，纯 Foundation）
  # ⭐⭐⭐⭐ 影视来源（build 1027 · 合入 hongguo-android-cast）：纯 Foundation 的那一半
  #   ⇒ 模块包 + 模型 / 宿主工具（preserveIntegers、URL、媒体载荷）/ HTML 树
  #   ⇒ JS 宿主（VideoJSRuntime.swift）只在 Apple 上编 ⇒ **不在清单里**
  # ⭐⭐⭐ 汉字注音（build 1033）：读音表 + 注音区间/网页 span（纯 Foundation）
  # ⭐⭐⭐ 手写批注（build 1034）：笔迹的纯逻辑（键/落盘/去抖/增删，纯 Foundation）
  "QiReaderLite/Core/ReaderInk.swift"
  # ⭐⭐⭐ 用眼提醒（build 1037）：间隔/锚点/到期判定（纯 Foundation）
  "QiReaderLite/Core/EyeCare.swift"
  # ⭐⭐⭐ 后台任务中心（build 1038）：任务看板状态机（纯 Foundation）
  "QiReaderLite/Core/BackgroundTaskBoard.swift"
  # ⭐⭐⭐ 通知中心（build 1039）：通知看板（合并去重/未读/上限，纯 Foundation）
  "QiReaderLite/Core/AppNotice.swift"
  # ⭐⭐⭐ 自动追更下载（build 1043）：开关/上限/补章计划（纯 Foundation）
  "QiReaderLite/Core/AutoUpdateDownload.swift"
  # ⭐⭐⭐ P3 剩余六项（build 1044）：限速与反爬 / 实验室 / 网页调试器 / 模板库 / 广告学习 / JS 沙盒 / 定时巡检
  #   ⇒ 全纯 Foundation ⇒ 沙盒里能 typecheck 能真跑
  "QiReaderLite/Core/RateLimitPolicy.swift"
  "QiReaderLite/Core/LabsFlags.swift"
  "QiReaderLite/Core/WebDebugLog.swift"
  "QiReaderLite/Core/SourceTemplates.swift"
  "QiReaderLite/Core/AdPatternLearner.swift"
  "QiReaderLite/Core/JSSandboxPolicy.swift"
  "QiReaderLite/Core/SourcePatrol.swift"
  # ⭐⭐⭐ P1 收尾 + P2 余项（build 1045）：搜索同名合并 / 离线词典 / 主题字体商店 / 朗读进阶
  "QiReaderLite/Core/SearchMerge.swift"
  "QiReaderLite/Core/OfflineDict.swift"
  "QiReaderLite/Core/ThemeFontStore.swift"
  "QiReaderLite/Core/SpeechEnhanced.swift"
  # ⭐⭐⭐ P4（build 1046）：迁移 / 分享码 / 进度码 / 剪贴板 / EPUB / 加密备份 / 录制草稿（+ 复用 HongguoCrypto）
  "QiReaderLite/Core/MigrationImport.swift"
  "QiReaderLite/Core/ShareCode.swift"
  "QiReaderLite/Core/ProgressCode.swift"
  "QiReaderLite/Core/ClipboardDetect.swift"
  "QiReaderLite/Core/EPUBBuilder.swift"
  "QiReaderLite/Core/EncryptedBackup.swift"
  "QiReaderLite/Core/RecordedSourceGen.swift"
  "QiReaderLite/Core/HongguoCrypto.swift"
  # ⭐⭐⭐ P4 补余（build 1047）：RSS 解析 / 书源市场 / 深链路由
  "QiReaderLite/Core/RSSFeed.swift"
  "QiReaderLite/Core/SourceMarket.swift"
  "QiReaderLite/Core/DeepLinkRoute.swift"
  # ⭐⭐⭐ 灵动岛（build 1048）：进度 / 文案纯逻辑
  "QiReaderLite/Core/ReaderLiveProgress.swift"
  # ⭐⭐⭐ AI 修源 · 工具调用（build 1051）：工具清单 / 解析 tool_calls / 压文本（纯逻辑）
  "QiReaderLite/Core/AISourceTools.swift"
  # ⭐⭐⭐⭐ 深空背景运动学（build 1052）：CA 直驱的幅度/周期/相位（纯 Foundation）
  "QiReaderLite/Core/BackdropMotion.swift"
  # ⭐⭐⭐⭐ 搬 Leaflow 的诊断（build 1065）：Logger / DebugCapture / 事件类型 / 页源码捕获（纯 Foundation）
  "QiReaderLite/Core/LeaflowLockedState.swift"
  "QiReaderLite/Core/DiagLogger.swift"
  "QiReaderLite/Core/DebugCapture.swift"
  "QiReaderLite/Core/SourceDebugTypes.swift"
  "QiReaderLite/Core/SourcePageCapture.swift"
  "QiReaderLite/Core/PinyinTable.swift"
  "QiReaderLite/Core/PinyinRuby.swift"
  # ⭐⭐⭐ 影视来源登录（build 1041）：cookie 拆并存 + 登录页地址（纯 Foundation）
  "QiReaderLite/Core/VideoLogin.swift"
  "QiReaderLite/Core/VideoModules.swift"
  "QiReaderLite/Core/VideoHostTools.swift"
  "QiReaderLite/Core/VideoHTMLTree.swift"
  "QiReaderLite/Core/SourceService.swift"      # ⭐⭐⭐ 本次事故的主角（引擎调用的入口）
  "QiReaderLite/Core/HostHealth.swift"          # ⭐⭐⭐ 线路调度引擎（2026-12-21 · ②）
  "QiReaderLite/Core/ObsEvent.swift"             # ⭐⭐⭐ 观测引擎（2026-12-21 · ③）· 纯 Foundation ⇒ Linux 能编
  "QiReaderLite/Core/LoginKeychain.swift"        # ⭐⭐⭐ 登录凭据 Keychain（沙盒走 canImport 兜底分支）
  "QiReaderLite/Core/ExploreDiagnostics.swift" # ⭐⭐⭐ 探索页归因判定（纯逻辑 ⇒ 门禁也能真跑它）
  "QiReaderLite/Core/BookSource.swift"
  "QiReaderLite/Core/Book.swift"
  "QiReaderLite/Core/SourceVariables.swift"
  # ★★★★★ **LoginStatus.swift 也要编**（2026-12-05 CI 实锤）★★★★★
  #   ⇒ 它只 import Foundation ⇒ 沙盒能 typecheck ⇒ 它的类型错 3 秒就能抓 ★★★★★
  #   ⇒ 2026-12-05 那一发 CI 就是因为它的 if let 绑定了一个非可选 String 而挂的 ★★★★★
  "QiReaderLite/Core/LoginStatus.swift"
  # ★★★★★ **LoginOpQueue.swift 也要编**（2026-12-05 门禁自检抓到）★★★★★
  #   ⇒ SourceService 引用它 3 处 ⇒ 不进清单就报 cannot find in scope ★★★★★
  #   ⇒ 它是纯 Foundation 的 actor ⇒ 沙盒能编 ★★★★★
  "QiReaderLite/Core/LoginOpQueue.swift"
  # ⭐⭐⭐ 写穿合并的纯逻辑（沙盒能编 ⇒ 门禁能真跑）
  "QiReaderLite/Core/SourceStateMerge.swift"
  "QiReaderLite/Core/StationVarForm.swift"
  "QiReaderLite/Core/SourceDictCache.swift"
  # ⭐⭐⭐⭐⭐ **TokenFingerprint.swift**（2026-11-24 真机「Token 格式错误」）
  #   ⇒ 纯 Foundation ⇒ 沙盒能编能跑 ⇒ 「token 是不是合法 base64」**当天就能验** ⭐⭐⭐
  "QiReaderLite/Core/TokenFingerprint.swift"
  # ⭐⭐⭐⭐⭐ **LoginHeaderShape.swift**（2026-12-11 真机「登录还是有 bug」）⭐⭐⭐⭐⭐
  #   ⇒ TokenFingerprint / LoginStatus / SourceService 都引用它 ⇒ 不进清单就报 cannot find in scope ⭐⭐⭐
  #   ⇒ 纯 Foundation ⇒ 沙盒能编能跑 ⇒ 形态判定（头表 / 头部行 / 裸凭据）**当天就能验**⭐⭐⭐
  "QiReaderLite/Core/LoginHeaderShape.swift"
  # ⭐⭐⭐ **登录服务层 + 日志脱敏**（2026-12-11 · 对照 Leaflow）⭐⭐⭐
  #   ⇒ 纯 Foundation ⇒ 沙盒能 typecheck ⇒ 协议签名写错 3 秒抓 ⭐⭐⭐
  "QiReaderLite/Core/LoginServicing.swift"
  "QiReaderLite/Core/LogRedactor.swift"
  # ⭐⭐⭐ **验证码图片地址解析**（2026-12-12）⇒ 纯 Foundation ⇒ 沙盒能 typecheck ⭐⭐⭐
  "QiReaderLite/Core/VerificationImage.swift"
  "QiReaderLite/Core/SourceRawArchive.swift"
  # ⭐⭐⭐⭐⭐ **SourceImportDiff.swift**（2026-11-23 真机「有书源时导不进去」）
  #   ⇒ 纯 Foundation ⇒ **沙盒能编能跑** ⇒ 导入的「有没有变化」判定**当天就能验** ⭐⭐⭐
  #   ⇒ ⚠️ 逻辑若放在 `Store.swift`（import SwiftUI）⇒ **沙盒编不到 ⇒ 等于没有门禁** ⭐⭐⭐
  "QiReaderLite/Core/SourceImportDiff.swift"
  "QiReaderLite/Core/LegadoCompat.swift"
  "QiReaderLite/Core/ServiceError.swift"      # ⭐⭐⭐ 错误类型独立文件 ⇒ 两组都能编
  # ⭐ **`EngineLog.swift`**（纯 Foundation 的日志出口）⇒ 真文件可编 ⭐⭐⭐
  # ⚠️ **`EngineLogPanel.swift` 不在这儿**：它 import UIKit ⇒ Linux 编不到
  #   ⇒ 走 `test/linux-compile-stubs.swift` 里的 **同名 stub**（只给签名）⭐⭐⭐
  "QiReaderLite/Core/EngineLog.swift"
  # ⭐ **`HostKit.swift`**（纯 Foundation：请求头编解码 / cookie 罐 / 缓存 / 沙盒 FS）⭐⭐⭐
  "QiReaderLite/Core/HostKit.swift"
  # ⭐⭐⭐ **`StableHash.swift`**（2026-12-13 性能优化）
  #   ⇒ HostKit / Store 的缓存文件名都靠它 ⇒ 不进清单 ⇒ 它的类型错只能等 CI ⭐⭐⭐
  "QiReaderLite/Core/StableHash.swift"
  "QiReaderLite/Core/AppPaths.swift"
  "QiReaderLite/Core/AnalyzeUrl.swift"
)

# ⭐⭐⭐⭐⭐ **组 B：要链【真引擎】编的文件**（2026-10-25 补）
#   ⚠️⚠️ **为什么单独一组**：`LegadoEngineBackend.swift` import `LegadoCore`
#   ⇒ 光靠 stub 隔不掉 ⇒ 必须链**真引擎的 SPM 产物** ⇒ 它的类型错才能被抓到 ⭐⭐⭐
#   ⇒ 之前它被 stub 掉 ⇒ `ServiceError` 作用域那个错**沙盒完全看不见** ⭐⭐⭐
FILES_ENGINE=(
  "QiReaderLite/Core/LegadoEngineBackend.swift"
  # ⭐⭐⭐ **柴阅移植的新文件**（2026-11-21）⇒ 必须进编译清单 ⇒ 否则类型错抓不到 ⭐⭐⭐
  "QiReaderLite/Core/ChaiyueRuntime.swift"
  "QiReaderLite/Core/ChaiyueKindsAdapter.swift"
  # ⭐⭐⭐⭐⭐ **`LegadoEngineProbe.swift` 也要编**（2026-11-21 移植柴阅实证）⭐⭐⭐
  #   ⇒ 它是**第二个** import 引擎的宿主文件 ⇒ 之前**没进清单** ⇒ 它的类型错漏到 CI 才报 ⭐⭐⭐
  #   ⇒ （旧引擎的 `AnalyzeRule` 在柴阅里是 internal ⇒ 探针编不过 ⇒ Apple 编译失败）⭐⭐⭐
  #   ⇒ **教训**：宿主里凡 import 引擎的文件，**全部**要进编译清单 ⭐⭐⭐
  "QiReaderLite/Core/LegadoEngineProbe.swift"
)

echo "=== 编译 App 侧 Core/（swiftc 真编 ⇒ 抓语法/类型错）==="
# ⭐⭐⭐ **-swift-version 5 + minimal 并发** ⇒ 对齐 Xcode 26.2 的 Swift 5.9 默认
#   ⇒ 沙盒用的 Swift 6.3 更严 ⇒ 不对齐会**误报**（门禁比 CI 还严 ⇒ 没法用）⭐⭐⭐
# ⭐⭐⭐⭐⭐ **typecheck**（不只是 parse ⇒ 能抓类型错误）
#   ⚠️⚠️ **为什么必须 typecheck**：`swiftc -parse` **只查语法** ⇒ 查不出
#   `covariant 'Self' type cannot be referenced from a stored property initializer`
#   这类**类型错误** ⇒ 而它**会让 CI 挂** ⇒ 沙盒必须能抓 ⭐⭐⭐
#   （build254 CI 实证：沙盒全绿 ⇒ CI 挂 ⇒ 白等一轮）⭐⭐⭐
echo "=== typecheck（抓类型错：parse 抓不到）==="
# ⭐⭐⭐ **要链【真引擎】**（`SourceService.swift` 也用 `LegadoEngineBackend`）
#   ⇒ 找不到引擎产物 ⇒ **显式 SKIP**（不许假绿）⭐⭐⭐
ENGINE_DIR="$(pwd)/LegadoEngine"
ENGINE_MODULES=""
find_modules() {
  # ⭐⭐⭐⭐⭐ **顺序很重要**：优先【`swift build` 的默认输出目录】（2026-11-21 实证）⭐⭐⭐
  #   ⚠️⚠️ **旧逻辑先找 `.build/x86_64-unknown-linux-gnu/debug/Modules`**（那是**双目标构建**留下的
  #     **旧产物**）⇒ 宿主链的是**旧 .swiftmodule** ⇒ 新代码**根本没进模块** ⭐⭐⭐
  #     ⇒ 报「cannot find X in scope」⇒ 而门禁自己却绿 ⇒ **假红 + 假绿** ⭐⭐⭐
  for d in "$ENGINE_DIR/.build/debug/Modules" \
           "$ENGINE_DIR/.build/x86_64-unknown-linux-gnu/debug/Modules"; do
    if [ -f "$d/LegadoEngine.swiftmodule" ]; then echo "$d"; return 0; fi
  done
  return 1
}
ENGINE_MODULES="$(find_modules || true)"
# ⭐⭐⭐⭐⭐ **无条件重编引擎**（2026-11-21 移植柴阅实证 ⇒ 又踩了一次）⭐⭐⭐
#   ⚠️⚠️ **旧逻辑只在「找不到产物」时编一次** ⇒ 源码改了也**不重编** ⇒⭐⭐⭐
#     ⇒ 宿主拿的是**旧 .swiftmodule** ⇒ 新代码**根本没进模块** ⇒ 报「cannot find X in scope」⭐⭐⭐
#     ⇒ 而**门禁自己却绿**（因为它编的是旧模块）⇒ **假绿** ⭐⭐⭐
#   ⇒ 现在：**每次都删 build plan + 重编**（约 20s）⇒ 源码改动必然进模块 ⭐⭐⭐
#   ⇒ ⚠️ SwiftPM 的 **build plan（.build/*.yaml）不会自动纳入新加的 .swift 文件** ⭐⭐⭐
if [ -d "$ENGINE_DIR" ]; then
  echo "  （重编本地引擎包 LegadoEngine/ ⇒ 保证改动进模块）"
  if (cd "$ENGINE_DIR" && "$SWIFTC" --version >/dev/null 2>&1); then
    # ⭐⭐⭐ **删 build plan**（SwiftPM 的 plan 不会自动纳入新加的 .swift 文件）⭐⭐⭐
    # ⚠️⚠️⚠️ **2026-11-24 build318 实证：这层原来用 `| tail -3` ⇒ 管道把 `swift build` 的失败吞了** ⭐⭐⭐
    #   ⇒ **引擎包编译失败也不报红** ⇒ 后面拿**旧 .swiftmodule** 继续编 ⇒ **门禁全绿** ⭐⭐⭐
    #   ⇒ 而我改的引擎文件（`AnalyzeUrl.swift`）**根本没被编过** ⇒ **假绿** ⭐⭐⭐
    #   ⇒ 正解：**退出码必须被检查** ⇒ 引擎编不过 ⇒ **门禁必须红** ⭐⭐⭐
    build_engine() {
      (cd "$ENGINE_DIR" && rm -f .build/*.yaml && timeout 900 "$SWIFT_DRIVER" build)
    }
    if build_engine > "$TMP/engine-build.txt" 2>&1; then
      tail -3 "$TMP/engine-build.txt"
      # ⭐⭐⭐ **门禁不该把工作区留脏**（2026-11-29）⭐⭐⭐
      #   `swift build` 会顺手把 `Package.resolved` 改成**当前 SwiftPM 的格式**（`originHash` / identity 改名）
      #   ⇒ 那不是源码改动 ⇒ 还原 ⇒ 否则「引擎侧变异脚本」的脏检查会**把它们全跳过** ⇒ 变异对照形同虚设 ⭐⭐⭐
      if [ -f "$ENGINE_DIR/Package.resolved" ] && ! git diff --quiet -- LegadoEngine/Package.resolved 2>/dev/null; then
        git checkout -- LegadoEngine/Package.resolved 2>/dev/null || true
        echo "  （已还原 swift build 顺手改写的 Package.resolved）"
      fi
    elif grep -q "cannot be imported by the Swift" "$TMP/engine-build.txt"; then
      # ==== 2026-12-05 自愈：工具链换代 ⇒ .build 里的 .swiftmodule 是旧的 ====
      #   症状：module compiled with Swift 6.1.2 cannot be imported by the Swift 6.3 compiler
      #   ⇒ 【不是代码坏了】⇒ 是【陈旧的构建缓存】⇒ 清掉 .build 重编一次
      #   ⇒ 没有这层 ⇒ 换一次工具链，整条 Linux 编译门禁就永久红
      echo "  （检测到工具链换代导致的陈旧 .build ⇒ 清掉重编一次）"
      rm -rf "$ENGINE_DIR/.build"
      if build_engine > "$TMP/engine-build.txt" 2>&1; then
        echo "  ✅ 清掉陈旧 .build 后重编通过"
        tail -3 "$TMP/engine-build.txt"
        if [ -f "$ENGINE_DIR/Package.resolved" ] && ! git diff --quiet -- LegadoEngine/Package.resolved 2>/dev/null; then
          git checkout -- LegadoEngine/Package.resolved 2>/dev/null || true
          echo "  （已还原 swift build 顺手改写的 Package.resolved）"
        fi
      else
        echo "❌ **引擎包编译失败**（清掉陈旧 .build 后仍失败 ⇒ 真编译错）⭐⭐⭐"
        grep -E "error:" "$TMP/engine-build.txt" | head -20 | sed "s/^/     /"
        exit 1
      fi
    else
      echo "❌ **引擎包编译失败**（这层原来吞错 ⇒ 门禁假绿 ⇒ 2026-11-24 build318 实证）⭐⭐⭐"
      grep -E "error:" "$TMP/engine-build.txt" | head -20 | sed 's/^/     /'
      exit 1
    fi
  fi
  ENGINE_MODULES="$(find_modules || true)"
fi
if [ -z "$ENGINE_MODULES" ]; then
  echo "  ⚠️ 跳过：没找到 LegadoEngine 的 SPM 产物（先在 LegadoEngine/ 跑 swift build）"
  echo "     ⇒ 本组**没验到**（不等于通过）"
else
  # ⭐⭐⭐ **Kanna 的 libxml2 是 C 模块** ⇒ 还得给编译器指 modulemap
  #   ⇒ 不给 ⇒ `missing required module 'libxml2'` ⇒ 整组编不了 ⭐⭐⭐
  KANNA_MAP="$(dirname "$(find "$ENGINE_DIR/.build/checkouts/Kanna" -name 'module.modulemap' -path '*Modules*' 2>/dev/null | head -1)")"
  EXTRA_FLAGS=()
  if [ -n "$KANNA_MAP" ] && [ -f "$KANNA_MAP/module.modulemap" ]; then
    # ⚠️ libxml2 的头在 `/usr/include/libxml2` ⇒ 还得给这个 include 路径
    EXTRA_FLAGS=(-Xcc -fmodule-map-file="$KANNA_MAP/module.modulemap"
                 -Xcc -I"$KANNA_MAP" -Xcc -I/usr/include/libxml2)
  fi
  if ! "$SWIFTC" -swift-version 5 -strict-concurrency=minimal -typecheck \
        -I "$ENGINE_MODULES" "${EXTRA_FLAGS[@]}" \
        "$TMP/main.swift" "${FILES[@]}" > "$TMP/tc.txt" 2>&1; then
    echo "❌ typecheck 失败："
    grep -E "error:" "$TMP/tc.txt" | head -20 | sed 's/^/     /'
    exit 1
  fi
  echo "  ✅ typecheck 通过（链了真引擎）"
fi

# ⭐⭐⭐ **`LegadoEngineBackend.swift` 已并入上面那一组**（一起链真引擎编）⭐⭐⭐

# ⭐⭐⭐⭐⭐ **一致性比对**：stub 里的「引擎 revision 片段」必须与 `EngineRevision.generated.swift` 一致
#   ⇒ 改了一边忘了另一边 ⇒ 门禁红（防止两边漂移 ⇒ 假的）⭐⭐⭐
echo "=== 引擎 revision 片段：stub ⇔ EngineRevision.generated.swift 一致性 ==="
RS="QiReaderLite/Core/EngineRevision.generated.swift"
if [ -f "$RS" ]; then
  probe_rev="$(grep -oE 'static let generated: String = .*' "$RS" | head -1)"
  stub_rev="$(grep -oE 'static let generated: String = .*' test/linux-compile-stubs.swift | head -1)"
  if [ -z "$probe_rev" ] || [ -z "$stub_rev" ]; then
    echo "  ✗ ⭐⭐⭐ 找不到 engine revision 的定义（⇒ 有人改了？）"
    exit 1
  fi
  if [ "$probe_rev" != "$stub_rev" ]; then
    echo "  ✗ ⭐⭐⭐⭐⭐ 引擎 revision 片段**两边不一致**（⇒ stub 里验的就不是真代码 ⇒ 假绿）"
    echo "     真代码: $probe_rev"
    echo "     stub  : $stub_rev"
    exit 1
  fi
  echo "  ✅ 一致"
else
  echo "  （找不到 $RS ⇒ 跳过）"
fi

# ⭐⭐⭐ **泛型函数里不许嵌套类型**（Swift 硬规则 ⇒ 编译错误 ⇒ CI 挂）
#   ⇒ 单独扫一遍 ⇒ 因为它是**语言规则**，扫出来 = 100% 会挂 CI（不依赖编译器版本）⭐⭐⭐
echo "=== 泛型函数里不许嵌套类型 ==="
python3 - <<'PY'
import re, sys, pathlib
bad = 0
for p in pathlib.Path('QiReaderLite').rglob('*.swift'):
    lines = p.read_text(encoding='utf-8').split('\n')
    depth = 0
    generic_fn = None
    for i, l in enumerate(lines):
        m = re.match(r'\s*(?:(?:public|private|internal|fileprivate|open|static|final|override|mutating|nonisolated)\s+)*func\s+(\w+)\s*<', l)
        if m and depth == 0:
            generic_fn = (m.group(1), i + 1)
        # 顶层类型/协议/扩展声明
        if re.match(r'^(?:@\w+\s*)*(?:public\s+|private\s+|internal\s+|fileprivate\s+|final\s+)*(?:class|struct|enum|extension|protocol)\b', l):
            generic_fn = None
        if generic_fn:
            nm = re.match(r'\s*(?:(?:final|public|private|internal|fileprivate)\s+)*(class|struct|enum)\s+(\w+)', l)
            if nm:
                print(f"  ✗ {p}:{i+1} 泛型函数 `{generic_fn[0]}`（第 {generic_fn[1]} 行）里嵌套了类型 `{nm.group(2)}`")
                print(f"     ⇒ Swift 报错 `type '{nm.group(2)}' cannot be nested in generic function` ⇒ **CI 必挂**")
                bad += 1
        depth += l.count('{') - l.count('}')
        if depth <= 0:
            depth = 0
if bad:
    print(f"❌ 发现 {bad} 处「泛型函数里嵌套类型」⇒ 移到文件顶层")
    sys.exit(1)
print("✅ 没有")
PY
[ $? -ne 0 ] && exit 1

echo
echo "Linux 编译门禁：通过"
