#!/usr/bin/env bash
# ============================================================
# 轻阅原生层（Core/ 纯 Foundation）的**真跑**测试
#
# 跑法：bash test/run-swift-tests.sh
#
# 为什么要有这个：`Core/` 是纯 Foundation 层（不 import WebKit/SwiftUI）→
# 在 Linux 沙盒里能真编真跑 → 改完 3 秒出结果，不用等 CI。
# 这也是「引擎能力一律用 Swift 写」能落地的**前提**：
# 能力写在 Swift 里，就得能在沙盒里验。
#
# 依赖：Swift toolchain（沙盒里下到 /tmp/swift，或用系统 swiftc）
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

SWIFTC=""
# ⚠️⚠️ **沙盒会把 /tmp 清掉**（2026-10-21 踩过：/tmp/swift 没了 →
#    Swift 层门禁**静默跳过** → 「全绿」其实是没跑 ⇒ 一行 Swift 代码都没被验过）。
# ⇒ 所以：**先找 /tmp，再找 workspace 里的常驻位置**，还不行就自动建软链。
for c in /tmp/swift/usr/bin/swiftc \
         "$(dirname "$(dirname "$0")")/../.toolchain/swift/usr/bin/swiftc" \
         "$(command -v swiftc || true)"; do
  [ -x "$c" ] && { SWIFTC="$c"; break; }
done
# 找到 workspace 里的但 /tmp/swift 不存在 ⇒ 建软链，让下面那段 LD_LIBRARY_PATH 生效
if [ -n "$SWIFTC" ] && [ ! -x /tmp/swift/usr/bin/swiftc ]; then
  WLIB="$(cd "$(dirname "$(dirname "$SWIFTC")")" && pwd)"
  if [ -d "$WLIB" ]; then
    mkdir -p /tmp 2>/dev/null
    ln -sfn "$WLIB" /tmp/swift 2>/dev/null || true
  fi
fi
# ⚠️ 沙盒下 swiftc 是**动态链**的：libswiftCore.so 在 /tmp/swift/usr/lib/swift/linux
#    不设这个环境变量 → `error while loading shared libraries: libswiftCore.so`
if [ -d /tmp/swift/usr/lib/swift/linux ]; then
  export LD_LIBRARY_PATH="/tmp/swift/usr/lib/swift/linux:${LD_LIBRARY_PATH:-}"
fi
if [ -z "$SWIFTC" ]; then
  echo "⚠️  没找到 swiftc → 跳过 Swift 原生层测试"
  echo "   （沙盒里下工具链：https://download.swift.org/swift-6.1.2-release/debian12/swift-6.1.2-RELEASE/swift-6.1.2-RELEASE-debian12.tar.gz）"
  exit 0
fi

# 门禁 ⑤ 要读仓库里的源码（断言原生请求层真的调了 AnalyzeUrl）
export QR_REPO_DIR="$(pwd)"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# ⚠️ swiftc 编译多个文件时，入口文件必须叫 main.swift（顶层代码限制）
cp test/legado-compat-test.swift "$TMP/main.swift"

echo "=== 编译 Core/LegadoCompat.swift（swiftc 真编）==="
if ! "$SWIFTC" -O "$TMP/main.swift" QiReaderLite/Core/LegadoCompat.swift -o "$TMP/compat-test" 2>"$TMP/err.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"

echo
"$TMP/compat-test" | tee "$TMP/out1.txt"
rc=${PIPESTATUS[0]}
SP=0; SF=0
_sum() {  # $1=输出文件 → 把「通过 N / 失败 M」加进 SP/SF
  local n m
  n=$(grep -oE '通过 [0-9]+' "$1" | tail -1 | grep -oE '[0-9]+' || echo 0)
  m=$(grep -oE '失败 [0-9]+' "$1" | tail -1 | grep -oE '[0-9]+' || echo 0)
  SP=$((SP + ${n:-0})); SF=$((SF + ${m:-0}))
}
_sum "$TMP/out1.txt"

# ── 第二组：URL 规则（Core/AnalyzeUrl.swift）─────────────────
# ⚠️ 栖阅的 URL 规则是**原生 Swift**；轻阅原来放 JS → 沙盒和真机两套实现 → 栽过两次。
#    放 Core/ 就是为了沙盒 swiftc 能真编真跑。
echo
echo "=== 编译 Core/AnalyzeUrl.swift（swiftc 真编）==="
# ⚠️ 入口文件**必须叫 main.swift**（Swift 顶层代码限制）→ 单独一个目录
mkdir -p "$TMP/url"
cp test/analyze-url-test.swift "$TMP/url/main.swift"
if ! "$SWIFTC" -O "$TMP/url/main.swift" QiReaderLite/Core/AnalyzeUrl.swift -o "$TMP/url-test" 2>"$TMP/err2.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err2.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/url-test" | tee "$TMP/out2.txt"
rc2=${PIPESTATUS[0]}
[ $rc2 -ne 0 ] && rc=$rc2
_sum "$TMP/out2.txt"

# ── 第三组：书籍 URL 规范化（Core/Book.swift）───────────────
# ⚠️ data:/blob:/ 自定义 scheme **必须原样返回** ——
#    `URL(string:).absoluteString` 会把 `,{"type":"x"}` 百分号编码 →
#    引擎的 `,{` 后缀剥离失效 → 聚合源详情页整条规则静默失效（真机专属的坑）。
echo
echo "=== 编译 Core/Book.swift（swiftc 真编）==="
mkdir -p "$TMP/book"
cp test/book-url-test.swift "$TMP/book/main.swift"
if ! "$SWIFTC" -O "$TMP/book/main.swift" QiReaderLite/Core/Book.swift QiReaderLite/Core/AnalyzeUrl.swift -o "$TMP/book-test" 2>"$TMP/err3.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err3.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/book-test" | tee "$TMP/out3.txt"
rc3=${PIPESTATUS[0]}
[ $rc3 -ne 0 ] && rc=$rc3
_sum "$TMP/out3.txt"

# ── 第四组：书源变量合并（Core/SourceVariables.swift）────────
# ⭐ 站方的 `getArguments` 只在变量串为空时才给默认表 ⇒ 只写一项就把
#    server/tab/sources/proxy 全丢掉 ⇒ 真机「目录 0 章」的根因之一。
echo
echo "=== 编译 Core/SourceVariables.swift（swiftc 真编）==="
mkdir -p "$TMP/vars"
cp test/vars-merge-test.swift "$TMP/vars/main.swift"
if ! "$SWIFTC" -O "$TMP/vars/main.swift" QiReaderLite/Core/SourceVariables.swift QiReaderLite/Core/SourceStateMerge.swift QiReaderLite/Core/StationVarForm.swift QiReaderLite/Core/EngineLog.swift QiReaderLite/Core/LoginKeychain.swift -o "$TMP/vars-test" 2>"$TMP/err4.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/vars-test" | tee "$TMP/out4.txt"
rc4=${PIPESTATUS[0]}
[ $rc4 -ne 0 ] && rc=$rc4
_sum "$TMP/out4.txt"

# ── 第四组之二：**站方变量的形态 + 污染迁移**（Core/SourceVariables.swift）──
# ⭐⭐⭐⭐⭐ 2026-10-27 真机复盘：✿UAA「获取 token」⇒ 403 无效JWT
#   ⇒ 站方变量里躺着的不是 token，是**宿主灌进去的一份 map**
#   ⇒ 三个根因：① 证据**自证**（回传时值没变也当证据）② 证据的键没有版本（旧的自证证据还在）
#              ③ 迁移挂在**选线**那条链上（✿UAA 压根没有线路 ⇒ 永远走不到）⭐⭐⭐
echo
echo "=== 编译 Core/SourceVariables.swift（站方变量形态）==="
mkdir -p "$TMP/form"
cp test/station-var-form-test.swift "$TMP/form/main.swift"
if ! "$SWIFTC" -O "$TMP/form/main.swift" QiReaderLite/Core/SourceVariables.swift QiReaderLite/Core/SourceStateMerge.swift QiReaderLite/Core/StationVarForm.swift QiReaderLite/Core/EngineLog.swift QiReaderLite/Core/LoginKeychain.swift -o "$TMP/form-test" 2>"$TMP/err4e.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4e.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/form-test" | tee "$TMP/out4e.txt"
rc4e=${PIPESTATUS[0]}
[ $rc4e -ne 0 ] && rc=$rc4e
_sum "$TMP/out4e.txt"

# ── 第四组之二：**书源导入补齐**（Core/BookSource.swift）────────
# ⭐⭐⭐ 2026-10-24 真机：「登录界面整没了」的根因就在这个文件里
#   `BookSource.init(from:)` 是**白名单解码** ⇒ 模型后加的字段（`loginUi` 是 build153 才加的）
#   ⇒ **老版本存下来的源，存储里根本没这个键** ⇒ 登录面板永远说「loginUi 是空的」
#   ⇒ 站方 19 个登录按钮 + 邮箱/密码输入框**一起消失**
# ⇒ 修法：导入时用**原始 JSON**（权威）把模型缺的字段补上
# ⇒ 这组门禁钉死它：把实现改坏 ⇒ 必须红
echo
echo "=== 编译 Core/BookSource.swift（swiftc 真编）==="
mkdir -p "$TMP/import"
cp test/source-import-patch-test.swift "$TMP/import/main.swift"
if ! "$SWIFTC" -O "$TMP/import/main.swift" QiReaderLite/Core/BookSource.swift QiReaderLite/Core/SourceRawArchive.swift -o "$TMP/import-test" 2>"$TMP/err4b.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4b.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/import-test" | tee "$TMP/out4b.txt"
rc4b=${PIPESTATUS[0]}
[ $rc4b -ne 0 ] && rc=$rc4b
_sum "$TMP/out4b.txt"

# ── 第四组之二之三：**书源导入「新增/更新/未变」判定**（2026-11-23）────
# ⭐⭐⭐⭐⭐ 用户真机反馈：「同个要看**有没有变化**，**有变化就是要更新书源**，
#   现在是**有书源的情况下导不进去**」⭐⭐⭐
#   ⇒ 旧实现只返回**「新增条数」** ⇒ 已有源更新时返回 **0** ⇒ Toast「导入 0 个书源」
#     ⇒ **源其实已被替换** ⇒ **用户以为没导进去** ⭐⭐⭐
# ⇒ 判定逻辑放在**纯 Foundation** 的 `Core/SourceImportDiff.swift` ⇒ ⇒ 沙盒能**真编真跑** ⭐⭐⭐
#   ⚠️ 若放 `Store.swift`（import SwiftUI）⇒ **沙盒编不到 ⇒ 等于没有门禁** ⭐⭐⭐
echo
echo "=== 编译 Core/SourceImportDiff.swift（书源导入判定，swiftc 真编）==="
mkdir -p "$TMP/diff"
cp test/source-import-diff-test.swift "$TMP/diff/main.swift"
if ! "$SWIFTC" -O "$TMP/diff/main.swift" \
      QiReaderLite/Core/SourceImportDiff.swift \
      QiReaderLite/Core/BookSource.swift \
      QiReaderLite/Core/SourceRawArchive.swift \
      -o "$TMP/diff-test" 2>"$TMP/err4d.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4d.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/diff-test" | tee "$TMP/out4d.txt"
rc4d=${PIPESTATUS[0]}
[ $rc4d -ne 0 ] && rc=$rc4d
_sum "$TMP/out4d.txt"

# ── 第四组之二之二：**站方变量的形态静态判定**（Core/StationVarForm.swift）────
# ⭐⭐⭐⭐⭐ 2026-10-27 真机复盘：手机上**已经躺着的旧污染**第一次 op 之前永远判不出来
#   ⇒ 静态扫描站方 jsLib ⇒ 装机第一次跑就知道这一格是 map 还是凭据 ⇒ 污染能清掉
#   ⇒ 断言对象是**仓库里的真源**（不是 mock）⇒ mock 会跟着实现一起漂 ⇒ 门禁白做
echo
echo "=== 编译 Core/StationVarForm.swift（站方变量形态）==="
mkdir -p "$TMP/form"
cp test/station-var-form-test.swift "$TMP/form/main.swift"
if ! "$SWIFTC" -O "$TMP/form/main.swift" \
      QiReaderLite/Core/StationVarForm.swift \
      QiReaderLite/Core/SourceVariables.swift \
        QiReaderLite/Core/LoginKeychain.swift \
      QiReaderLite/Core/SourceStateMerge.swift \
      QiReaderLite/Core/EngineLog.swift \
      -o "$TMP/form-test" 2>"$TMP/err4f.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4f.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/form-test" | tee "$TMP/out4f.txt"
rc4f=${PIPESTATUS[0]}
[ $rc4f -ne 0 ] && rc=$rc4f
_sum "$TMP/out4f.txt"

# ── 第四组之三：**源字典缓存**（Core/SourceDictCache.swift）────
# ⭐⭐⭐ 2026-10-24 真机「app 死机」的真凶（崩溃日志 0x8BADF00D 实证）：
#   每个 op 都把整个源（大灰狼 158KB）编码 + Foundation 解析一遍
#   ⇒ 每次 op 几 MB 的分配 ⇒ **主线程在 malloc 锁上被拖死** ⇒ iOS watchdog 杀进程
# ⇒ 这组门禁钉死「同一个源只编码一次」
echo
echo "=== 编译 Core/SourceDictCache.swift（swiftc 真编）==="
mkdir -p "$TMP/dictcache"
cp test/source-dict-cache-test.swift "$TMP/dictcache/main.swift"
# ⚠️ 2026-12-21 补：**StationVarForm.swift 也要带上**
#   ⇒ `SourceDictCache.swift` 用了 `StationVarFormScanner`（build940 引入）⇒ 漏了它这组编不过 ⭐⭐⭐
if ! "$SWIFTC" -O "$TMP/dictcache/main.swift" QiReaderLite/Core/BookSource.swift QiReaderLite/Core/SourceRawArchive.swift QiReaderLite/Core/SourceDictCache.swift QiReaderLite/Core/StationVarForm.swift -o "$TMP/dictcache-test" 2>"$TMP/err4c.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4c.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/dictcache-test" | tee "$TMP/out4c.txt"
rc4c=${PIPESTATUS[0]}
[ $rc4c -ne 0 ] && rc=$rc4c
_sum "$TMP/out4c.txt"

# ── 第四组之四：简介的 HTML 清洗（2026-10-25 真机：`<p></p>` 露在详情页上）──
# ⭐⭐⭐ 纯 Foundation ⇒ 沙盒能真编真跑 ⇒ 3 秒反馈
echo
echo "=== 编译 Core/IntroHTMLCleaner.swift（swiftc 真编）==="
mkdir -p "$TMP/intro"
cp test/intro-html-cleaner-test.swift "$TMP/intro/main.swift"
if ! "$SWIFTC" -O "$TMP/intro/main.swift" QiReaderLite/Core/IntroHTMLCleaner.swift -o "$TMP/intro-test" 2>"$TMP/err4d.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4d.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/intro-test" | tee "$TMP/out4d.txt"
rc4d=${PIPESTATUS[0]}
[ $rc4d -ne 0 ] && rc=$rc4d
_sum "$TMP/out4d.txt"

# ── 第四组之五：**登录头指纹**（2026-11-24 真机「Token 格式错误」）────
# ⭐⭐⭐ 判据来自**站方服务器的真实判定表**（沙盒直连实测）⭐⭐⭐：
#   token 非 base64（带引号 / JSON 包着 / 站方的 'none' 兜底）⇒ 站方必然回「Token 格式错误」
# ⇒ 这组门禁钉死那个判据 ⇒ 改坏了它门禁必须红 ⭐⭐⭐
echo
echo "=== 编译 Core/TokenFingerprint.swift（swiftc 真编）==="
mkdir -p "$TMP/tokenfp"
cp test/token-fingerprint-test.swift "$TMP/tokenfp/main.swift"
if ! "$SWIFTC" -O "$TMP/tokenfp/main.swift" QiReaderLite/Core/TokenFingerprint.swift QiReaderLite/Core/LoginHeaderShape.swift -o "$TMP/tokenfp-test" 2>"$TMP/err4e.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4e.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/tokenfp-test" | tee "$TMP/out4e.txt"
rc4e=${PIPESTATUS[0]}
[ $rc4e -ne 0 ] && rc=$rc4e
_sum "$TMP/out4e.txt"

# ── 第四组之五之二：**日志脱敏**（2026-12-11 · 照抄 Leaflow）────
# ⭐⭐⭐ 两条同等重要：凭据必须被抹掉 + 我们自己的诊断行不许被误伤 ⭐⭐⭐
echo
# ── 规则库安全网（灰度/按源开关/单条禁用/签名校验）────
# ⭐⭐⭐⭐ 2026-12-25 用户：「热更新与规则的安全网 1-4」
# ⇒ 纯 Foundation（哈希 + UserDefaults）⇒ 沙盒 swiftc 真编真跑 ⭐⭐⭐
# ⇒ HMAC-SHA256 用标准向量钉死（改坏实现 ⇒ 门禁红）⭐⭐⭐
echo
# ── 正则生成器 + 多轮对话存储（2026-12-25）────
echo
echo "=== 编译 Core/RegexTool.swift + Core/AIFixConversation.swift（swiftc 真编）==="
mkdir -p "$TMP/tbcore"
cp test/toolbox-core-test.swift "$TMP/tbcore/main.swift"
if ! "$SWIFTC" -O "$TMP/tbcore/main.swift" QiReaderLite/Core/RegexTool.swift QiReaderLite/Core/AIFixConversation.swift QiReaderLite/Core/CompatSignature.swift -o "$TMP/tbcore-test" 2>"$TMP/errtbcore.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errtbcore.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/tbcore-test" | tee "$TMP/outtbcore.txt"
rctbcore=${PIPESTATUS[0]}
[ $rctbcore -ne 0 ] && rc=$rctbcore
_sum "$TMP/outtbcore.txt"

# ── 章节整理（排序 / 合并 / 拆分 / 刷新对齐 / 进度迁移）（2026-12-26「全做」P1）────
# ⭐⭐⭐⭐ 合并章的 url 自描述成员（base64url JSON）⇒ 纯 Foundation ⇒ 沙盒 swiftc 真编真跑 ⭐⭐⭐
echo
echo "=== 编译 Core/ChapterLayout.swift（swiftc 真编）==="
mkdir -p "$TMP/chlayout"
cp test/chapter-layout-test.swift "$TMP/chlayout/main.swift"
if ! "$SWIFTC" -O "$TMP/chlayout/main.swift" QiReaderLite/Core/ChapterLayout.swift QiReaderLite/Core/Book.swift QiReaderLite/Core/AnalyzeUrl.swift -o "$TMP/chlayout-test" 2>"$TMP/errchlayout.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errchlayout.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/chlayout-test" | tee "$TMP/outchlayout.txt"
rcchlayout=${PIPESTATUS[0]}
[ $rcchlayout -ne 0 ] && rc=$rcchlayout
_sum "$TMP/outchlayout.txt"

# ── 书内搜索（BookTextSearch）（2026-12-26「全做」P2）────
# ⭐⭐⭐ 命中计数 / 片段省略号 / 换行压缩 / 不区分大小写 / 标题命中 / 大小格式化（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/BookTextSearch.swift（swiftc 真编）==="
mkdir -p "$TMP/bts"
cp test/book-text-search-test.swift "$TMP/bts/main.swift"
if ! "$SWIFTC" -O "$TMP/bts/main.swift" QiReaderLite/Core/BookTextSearch.swift -o "$TMP/bts-test" 2>"$TMP/errbts.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errbts.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/bts-test" | tee "$TMP/outbts.txt"
rcbts=${PIPESTATUS[0]}
[ $rcbts -ne 0 ] && rc=$rcbts
_sum "$TMP/outbts.txt"

# ── AI 整本问答 + 章节摘要存档（2026-12-26「全做」P2）────
# ⭐⭐⭐ 关键词抽取 / 片段挑选（命中排序、预算、兜底）/ 多轮裁剪 / 摘要落盘与目录对齐（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/BookQA.swift + Core/ChapterSummaryStore.swift（swiftc 真编）==="
mkdir -p "$TMP/bqa"
cp test/book-qa-test.swift "$TMP/bqa/main.swift"
if ! "$SWIFTC" -O "$TMP/bqa/main.swift" QiReaderLite/Core/BookQA.swift QiReaderLite/Core/ChapterSummaryStore.swift -o "$TMP/bqa-test" 2>"$TMP/errbqa.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errbqa.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/bqa-test" | tee "$TMP/outbqa.txt"
rcbqa=${PIPESTATUS[0]}
[ $rcbqa -ne 0 ] && rc=$rcbqa
_sum "$TMP/outbqa.txt"

# ── 书摘卡片文本 + 年度报告/每日目标（2026-12-26「全做」P2）────
# ⭐⭐⭐ 空白规整 / 截断 / 文字版格式 / 目标夹取与进度 / 年度统计（连续天数、最爱月份）（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/QuoteCard.swift + Core/ReadingReport.swift（swiftc 真编）==="
mkdir -p "$TMP/qcr"
cp test/quote-card-report-test.swift "$TMP/qcr/main.swift"
if ! "$SWIFTC" -O "$TMP/qcr/main.swift" QiReaderLite/Core/QuoteCard.swift QiReaderLite/Core/ReadingReport.swift -o "$TMP/qcr-test" 2>"$TMP/errqcr.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errqcr.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/qcr-test" | tee "$TMP/outqcr.txt"
rcqcr=${PIPESTATUS[0]}
[ $rcqcr -ne 0 ] && rc=$rcqcr
_sum "$TMP/outqcr.txt"

# ── 青少年模式 + 生词本（2026-12-26「全做」P2）────
# ⭐⭐⭐ 密码加盐哈希 / 时长上限与拦截 / 生词规整去重导出（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/TeenMode.swift + Core/VocabStore.swift（swiftc 真编）==="
mkdir -p "$TMP/tv"
cp test/teen-vocab-test.swift "$TMP/tv/main.swift"
if ! "$SWIFTC" -O "$TMP/tv/main.swift" QiReaderLite/Core/TeenMode.swift QiReaderLite/Core/VocabStore.swift QiReaderLite/Core/CompatSignature.swift -o "$TMP/tv-test" 2>"$TMP/errtv.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errtv.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/tv-test" | tee "$TMP/outtv.txt"
rctv=${PIPESTATUS[0]}
[ $rctv -ne 0 ] && rc=$rctv
_sum "$TMP/outtv.txt"

# ── 离线镜像快照 + 封面取色（2026-12-26「全做」P2）────
# ⭐⭐⭐ 镜像格式头/往返/目录对齐；主色加权/黑白过滤/按钮色规整/hex 往返（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/OfflineMirror.swift + Core/CoverTone.swift（swiftc 真编）==="
mkdir -p "$TMP/mt"
cp test/mirror-tone-test.swift "$TMP/mt/main.swift"
if ! "$SWIFTC" -O "$TMP/mt/main.swift" QiReaderLite/Core/OfflineMirror.swift QiReaderLite/Core/CoverTone.swift -o "$TMP/mt-test" 2>"$TMP/errmt.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errmt.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/mt-test" | tee "$TMP/outmt.txt"
rcmt=${PIPESTATUS[0]}
[ $rcmt -ne 0 ] && rc=$rcmt
_sum "$TMP/outmt.txt"

# ── 批注本（2026-12-26「全做」P2）────
# ⭐⭐⭐ 同 key 读 vendor 写的批注 / 排序 / 改想法 / 删 / 清空 / 导出 Markdown（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/ReaderNotes.swift（swiftc 真编）==="
mkdir -p "$TMP/rn"
cp test/reader-notes-test.swift "$TMP/rn/main.swift"
if ! "$SWIFTC" -O "$TMP/rn/main.swift" QiReaderLite/Core/ReaderNotes.swift -o "$TMP/rn-test" 2>"$TMP/errrn.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errrn.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/rn-test" | tee "$TMP/outrn.txt"
rcrn=${PIPESTATUS[0]}
[ $rcrn -ne 0 ] && rc=$rcrn
_sum "$TMP/outrn.txt"

# ── AI 修源工具调用（build 1051）──
# ⭐⭐⭐ 工具清单 / 解析 tool_calls / 压文本（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/AISourceTools.swift（swiftc 真编）==="
mkdir -p "$TMP/aitools"
cp test/ai-source-tools-test.swift "$TMP/aitools/main.swift"
if ! "$SWIFTC" -O "$TMP/aitools/main.swift" QiReaderLite/Core/AISourceTools.swift -o "$TMP/aitools-test" 2>"$TMP/erraitools.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/erraitools.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/aitools-test" | tee "$TMP/outaitools.txt"
rcait=${PIPESTATUS[0]}
[ $rcait -ne 0 ] && rc=$rcait
_sum "$TMP/outaitools.txt"

# ── 灵动岛（build 1048）──
# ⭐⭐⭐ 进度 / 文案（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/ReaderLiveProgress.swift（swiftc 真编）==="
mkdir -p "$TMP/la"
cp test/live-activity-test.swift "$TMP/la/main.swift"
if ! "$SWIFTC" -O "$TMP/la/main.swift" QiReaderLite/Core/ReaderLiveProgress.swift -o "$TMP/la-test" 2>"$TMP/errla.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errla.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/la-test" | tee "$TMP/outla.txt"
rcla=${PIPESTATUS[0]}
[ $rcla -ne 0 ] && rc=$rcla
_sum "$TMP/outla.txt"

# ── P4 补余项（build 1047）──
# ⭐⭐⭐ RSS / 书源市场 / 深链路由（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 P4 补余 Core（swiftc 真编）==="
mkdir -p "$TMP/p4b"
cp test/p4b-test.swift "$TMP/p4b/main.swift"
if ! "$SWIFTC" -O "$TMP/p4b/main.swift" \
      QiReaderLite/Core/RSSFeed.swift QiReaderLite/Core/SourceMarket.swift QiReaderLite/Core/DeepLinkRoute.swift \
      -o "$TMP/p4b-test" 2>"$TMP/errp4b.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errp4b.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/p4b-test" | tee "$TMP/outp4b.txt"
rcp4b=${PIPESTATUS[0]}
[ $rcp4b -ne 0 ] && rc=$rcp4b
_sum "$TMP/outp4b.txt"

# ── P4 九项（build 1046）──
# ⭐⭐⭐ 迁移 / 分享码 / 进度码 / 剪贴板 / EPUB / 加密备份 / 录制草稿（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 P4 Core（swiftc 真编）==="
mkdir -p "$TMP/p4"
cp test/p4-test.swift "$TMP/p4/main.swift"
if ! "$SWIFTC" -O "$TMP/p4/main.swift" \
      QiReaderLite/Core/MigrationImport.swift QiReaderLite/Core/ShareCode.swift QiReaderLite/Core/ProgressCode.swift \
      QiReaderLite/Core/ClipboardDetect.swift QiReaderLite/Core/EPUBBuilder.swift QiReaderLite/Core/EncryptedBackup.swift \
      QiReaderLite/Core/RecordedSourceGen.swift QiReaderLite/Core/HongguoCrypto.swift \
      -o "$TMP/p4-test" 2>"$TMP/errp4.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errp4.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/p4-test" | tee "$TMP/outp4.txt"
rcp4=${PIPESTATUS[0]}
[ $rcp4 -ne 0 ] && rc=$rcp4
_sum "$TMP/outp4.txt"

# ── P1 收尾 + P2 余项（build 1045）──
# ⭐⭐⭐ 搜索同名合并 / 离线词典 / 主题字体商店 / 朗读进阶（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 P1+P2 余项 Core（swiftc 真编）==="
mkdir -p "$TMP/p1p2"
cp test/p1p2-rest-test.swift "$TMP/p1p2/main.swift"
if ! "$SWIFTC" -O "$TMP/p1p2/main.swift" \
      QiReaderLite/Core/SearchMerge.swift QiReaderLite/Core/Book.swift QiReaderLite/Core/AnalyzeUrl.swift \
      QiReaderLite/Core/OfflineDict.swift QiReaderLite/Core/ThemeFontStore.swift QiReaderLite/Core/SpeechEnhanced.swift \
      -o "$TMP/p1p2-test" 2>"$TMP/errp1p2.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errp1p2.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/p1p2-test" | tee "$TMP/outp1p2.txt"
rcp12=${PIPESTATUS[0]}
[ $rcp12 -ne 0 ] && rc=$rcp12
_sum "$TMP/outp1p2.txt"

# ── P3 剩余六项（build 1044）──
# ⭐⭐⭐ 限速与反爬 / 实验室 / 网页调试器 / 模板库 / 广告学习 / JS 沙盒 / 定时巡检（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 P3 剩余六项 Core（swiftc 真编）==="
mkdir -p "$TMP/p3rest"
cp test/p3-rest-test.swift "$TMP/p3rest/main.swift"
if ! "$SWIFTC" -O "$TMP/p3rest/main.swift" \
      QiReaderLite/Core/RateLimitPolicy.swift QiReaderLite/Core/LabsFlags.swift \
      QiReaderLite/Core/WebDebugLog.swift QiReaderLite/Core/SourceTemplates.swift \
      QiReaderLite/Core/AdPatternLearner.swift QiReaderLite/Core/JSSandboxPolicy.swift \
      QiReaderLite/Core/SourcePatrol.swift -o "$TMP/p3rest-test" 2>"$TMP/errp3rest.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errp3rest.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/p3rest-test" | tee "$TMP/outp3rest.txt"
rcp3=${PIPESTATUS[0]}
[ $rcp3 -ne 0 ] && rc=$rcp3
_sum "$TMP/outp3rest.txt"

# ── 自动追更下载（build 1043）────
# ⭐⭐⭐ 开关/上限/补章计划（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/AutoUpdateDownload.swift（swiftc 真编）==="
mkdir -p "$TMP/autoupd"
cp test/auto-update-download-test.swift "$TMP/autoupd/main.swift"
if ! "$SWIFTC" -O "$TMP/autoupd/main.swift" QiReaderLite/Core/AutoUpdateDownload.swift -o "$TMP/autoupd-test" 2>"$TMP/errautoupd.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errautoupd.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/autoupd-test" | tee "$TMP/outautoupd.txt"
rcau=${PIPESTATUS[0]}
[ $rcau -ne 0 ] && rc=$rcau
_sum "$TMP/outautoupd.txt"

# ── 通知中心（build 1039）────
# ⭐⭐⭐ 通知看板：发/合并去重/未读已读/删清/上限（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/AppNotice.swift（swiftc 真编）==="
mkdir -p "$TMP/notice"
cp test/notice-board-test.swift "$TMP/notice/main.swift"
if ! "$SWIFTC" -O "$TMP/notice/main.swift" QiReaderLite/Core/AppNotice.swift -o "$TMP/notice-test" 2>"$TMP/errnotice.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errnotice.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/notice-test" | tee "$TMP/outnotice.txt"
rcnt=${PIPESTATUS[0]}
[ $rcnt -ne 0 ] && rc=$rcnt
_sum "$TMP/outnotice.txt"

# ── 后台任务中心（build 1038）────
# ⭐⭐⭐ 任务看板状态机：入队/开跑/进度/完成/暂停/继续/取消/重试/历史（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/BackgroundTaskBoard.swift（swiftc 真编）==="
mkdir -p "$TMP/bt"
cp test/background-tasks-test.swift "$TMP/bt/main.swift"
if ! "$SWIFTC" -O "$TMP/bt/main.swift" QiReaderLite/Core/BackgroundTaskBoard.swift -o "$TMP/bt-test" 2>"$TMP/errbt.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errbt.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/bt-test" | tee "$TMP/outbt.txt"
rcbt=${PIPESTATUS[0]}
[ $rcbt -ne 0 ] && rc=$rcbt
_sum "$TMP/outbt.txt"

# ── 用眼提醒（build 1037）────
# ⭐⭐⭐ 阅读器里连续看满 20 分钟 → 弹卡片让抬头歇会儿（纯 Foundation 的判定）⭐⭐⭐
echo
echo "=== 编译 Core/EyeCare.swift（swiftc 真编）==="
mkdir -p "$TMP/eye"
cp test/eye-care-test.swift "$TMP/eye/main.swift"
if ! "$SWIFTC" -O "$TMP/eye/main.swift" QiReaderLite/Core/EyeCare.swift -o "$TMP/eye-test" 2>"$TMP/erreyecare.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/erreyecare.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/eye-test" | tee "$TMP/outeyecare.txt"
rceye=${PIPESTATUS[0]}
[ $rceye -ne 0 ] && rc=$rceye
_sum "$TMP/outeyecare.txt"

# ── 手写批注（build 1034）────
# ⭐⭐⭐ 笔迹的纯逻辑：键 / 落盘 / 去抖 / 增删 / 上限（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/ReaderInk.swift（swiftc 真编）==="
mkdir -p "$TMP/ink"
cp test/reader-ink-test.swift "$TMP/ink/main.swift"
if ! "$SWIFTC" -O "$TMP/ink/main.swift" QiReaderLite/Core/ReaderInk.swift -o "$TMP/ink-test" 2>"$TMP/errink.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errink.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/ink-test" | tee "$TMP/outink.txt"
rcink=${PIPESTATUS[0]}
[ $rcink -ne 0 ] && rc=$rcink
_sum "$TMP/outink.txt"

# ── 汉字注音（build 1033）────
# ⭐⭐⭐ 读音表解析 / 原生区间（UTF-16）/ 网页 span（不进文字内容）（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/PinyinTable.swift + Core/PinyinRuby.swift（swiftc 真编）==="
mkdir -p "$TMP/pinyin"
cp test/pinyin-ruby-test.swift "$TMP/pinyin/main.swift"
if ! "$SWIFTC" -O "$TMP/pinyin/main.swift" \
      QiReaderLite/Core/PinyinTable.swift \
      QiReaderLite/Core/PinyinRuby.swift \
      -o "$TMP/pinyin-test" 2>"$TMP/errpinyin.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errpinyin.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/pinyin-test" | tee "$TMP/outpinyin.txt"
rcpy=${PIPESTATUS[0]}
[ $rcpy -ne 0 ] && rc=$rcpy
_sum "$TMP/outpinyin.txt"

# ── 影视来源登录（build 1041）────
# ⭐⭐⭐ Cookie 拆/并/存 + 登录页地址（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/VideoLogin.swift（swiftc 真编）==="
mkdir -p "$TMP/vlog"
cp test/video-login-test.swift "$TMP/vlog/main.swift"
if ! "$SWIFTC" -O "$TMP/vlog/main.swift" QiReaderLite/Core/VideoLogin.swift -o "$TMP/vlog-test" 2>"$TMP/errvlog.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errvlog.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/vlog-test" | tee "$TMP/outvlog.txt"
rcvl=${PIPESTATUS[0]}
[ $rcvl -ne 0 ] && rc=$rcvl
_sum "$TMP/outvlog.txt"

# ── 影视来源（build 1027 · 合入 hongguo-android-cast）────
# ⭐⭐⭐ 模块包 25 个 / 模型宽松解析 / preserveIntegers / URL / 媒体载荷 / HTML 树（纯 Foundation）⭐⭐⭐
echo
echo "=== 编译 Core/VideoModules.swift + VideoHostTools.swift + VideoHTMLTree.swift（swiftc 真编）==="
mkdir -p "$TMP/video"
cp test/video-modules-test.swift "$TMP/video/main.swift"
if ! "$SWIFTC" -O "$TMP/video/main.swift" \
      QiReaderLite/Core/VideoModules.swift \
      QiReaderLite/Core/VideoHostTools.swift \
      QiReaderLite/Core/VideoHTMLTree.swift \
      -o "$TMP/video-test" 2>"$TMP/errvideo.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errvideo.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/video-test" | tee "$TMP/outvideo.txt"
rcvd=${PIPESTATUS[0]}
[ $rcvd -ne 0 ] && rc=$rcvd
_sum "$TMP/outvideo.txt"

echo "=== 编译 Core/SourceCompat.swift + Core/CompatSignature.swift（swiftc 真编）==="
mkdir -p "$TMP/compat"
cp test/compat-safety-test.swift "$TMP/compat/main.swift"
if ! "$SWIFTC" -O "$TMP/compat/main.swift" QiReaderLite/Core/SourceCompat.swift QiReaderLite/Core/CompatSignature.swift -o "$TMP/compat-test" 2>"$TMP/errcompat.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/errcompat.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/compat-test" | tee "$TMP/outcompat.txt"
rccompat=${PIPESTATUS[0]}
[ $rccompat -ne 0 ] && rc=$rccompat
_sum "$TMP/outcompat.txt"

echo "=== 编译 Core/LogRedactor.swift（swiftc 真编）==="
mkdir -p "$TMP/redact"
cp test/log-redactor-test.swift "$TMP/redact/main.swift"
if ! "$SWIFTC" -O "$TMP/redact/main.swift" QiReaderLite/Core/LogRedactor.swift -o "$TMP/redact-test" 2>"$TMP/err4e2.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4e2.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/redact-test" | tee "$TMP/out4e2.txt"
rc4e2=${PIPESTATUS[0]}
[ $rc4e2 -ne 0 ] && rc=$rc4e2
_sum "$TMP/out4e2.txt"

# ── 第四组之五之三：**验证码图片地址解析**（2026-12-12 真机：弹窗把 data URL 当文本显示）────
# ⭐⭐⭐ 真值自造（不用手抄截图里的片段 ⇒ 那是截断的、不是合法 base64 ⇒ 会假红）⭐⭐⭐
echo
echo "=== 编译 Core/VerificationImage.swift（swiftc 真编）==="
mkdir -p "$TMP/vi"
cp test/verification-image-test.swift "$TMP/vi/main.swift"
if ! "$SWIFTC" -O "$TMP/vi/main.swift" QiReaderLite/Core/VerificationImage.swift -o "$TMP/vi-test" 2>"$TMP/err4e3.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4e3.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/vi-test" | tee "$TMP/out4e3.txt"
rc4e3=${PIPESTATUS[0]}
[ $rc4e3 -ne 0 ] && rc=$rc4e3
_sum "$TMP/out4e3.txt"

# ── 第四组之六：**loginHeader 槽的自愈**（2026-11-24 真机「Token 格式错误」真凶）────
# ⭐⭐⭐ 站方的 token 与宿主的「Cookie: …」抢同一个槽 ⇒ 番茄那次写把 token 冲掉
#   ⇒ 站方解不出 base64 ⇒ 「Token 格式错误」
# ⇒ 这组门禁钉死「自愈」：用户的设备不用重装源就能恢复，且**站方 token 绝不能被误清**⭐⭐⭐
echo
echo "=== 编译 Core/SourceVariables.swift（登录头自愈，swiftc 真编）==="
mkdir -p "$TMP/lhs"
cp test/login-header-selfheal-test.swift "$TMP/lhs/main.swift"
if ! "$SWIFTC" -O "$TMP/lhs/main.swift" \
      QiReaderLite/Core/SourceVariables.swift \
        QiReaderLite/Core/LoginKeychain.swift \
      QiReaderLite/Core/SourceStateMerge.swift \
      QiReaderLite/Core/StationVarForm.swift \
      QiReaderLite/Core/EngineLog.swift \
      -o "$TMP/lhs-test" 2>"$TMP/err4f2.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err4f2.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/lhs-test" | tee "$TMP/out4f2.txt"
rc4f2=${PIPESTATUS[0]}
[ $rc4f2 -ne 0 ] && rc=$rc4f2
_sum "$TMP/out4f2.txt"

# ── 第五组：新引擎适配层（老 JS 引擎 → 自研 Swift 引擎）────
# ⭐⭐⭐ 这组的意义：适配层把两个模型的字段名一一对上
#   ⇒ 对错一个字段 = 「某条规则静默失效」⇒ iOS 真机构建要等 CI ⇒ 这里 3 秒抓错
# ⚠️ 需要本地已编译的 legado-engine（LegadoCore 模块）⇒ 没有就**跳过**（别假绿）
LEGADO_MODULES="${LEGADO_MODULES:-../legado-engine/.build/debug/Modules}"
if [ -f "$LEGADO_MODULES/LegadoCore.swiftmodule" ]; then
  echo
  echo "=== 编译新引擎适配层（swiftc 真编）==="
  mkdir -p "$TMP/engine"
  cp test/engine-backend-test.swift "$TMP/engine/main.swift"
  # ⚠️ 链接要带上 **LegadoCore / SwiftSoup 的目标文件**
  #   （SwiftPM 的 library product 默认是**静态**的 ⇒ 没有 .a/.so 可链 ⇒ 只能链 .o）
  LEGADO_BUILD="${LEGADO_BUILD:-../legado-engine/.build/debug}"
  if ! "$SWIFTC" -O -I "$LEGADO_MODULES" \
        "$TMP/engine/main.swift" \
        test/linux-shims/EngineBackendStubs.swift \
        QiReaderLite/Core/BookSource.swift \
        QiReaderLite/Core/SourceRawArchive.swift \
        QiReaderLite/Core/LegadoCompat.swift \
        QiReaderLite/Core/SourceVariables.swift \
        QiReaderLite/Core/LoginKeychain.swift \
        QiReaderLite/Core/SourceStateMerge.swift \
        QiReaderLite/Core/EngineLog.swift \
        QiReaderLite/Core/StationVarForm.swift \
        QiReaderLite/Core/EngineBackend.swift \
        QiReaderLite/Core/ServiceError.swift \
        QiReaderLite/Core/LegadoEngineBackend.swift \
        "$LEGADO_BUILD"/LegadoCore.build/*.o \
        "$LEGADO_BUILD"/SwiftSoup.build/*.o \
        -o "$TMP/engine-test" 2>"$TMP/err5.txt"; then
    echo "❌ 编译失败："
    cat "$TMP/err5.txt" | head -30
    exit 1
  fi
  echo "✓ 编译通过"
  echo
  "$TMP/engine-test" | tee "$TMP/out5.txt"
  rc5=${PIPESTATUS[0]}
  [ $rc5 -ne 0 ] && rc=$rc5
  _sum "$TMP/out5.txt"
else
  echo
  echo "⚠️  没找到 LegadoCore 模块（$LEGADO_MODULES）⇒ 跳过新引擎适配层的门禁"
fi

# ── 第六组：解锁态 ⇒ 分类能出来（2026-11-10 真机「发现页只剩 1 个分类」）──
#   ⇒ 站方 exploreUrl 首句是 `if (!nhAuth()) { return ""; }`
#   ⇒ 解锁态必须能进【引擎的两个变量盒子】⇒ 否则永远「未解锁」⇒ 交白卷 ⭐⭐⭐
if [ -f "$LEGADO_MODULES/LegadoCore.swiftmodule" ]; then
  echo
  echo "=== 编译「解锁态 ⇒ 分类」门禁（swiftc 真编）==="
  mkdir -p "$TMP/unlock"
  cp test/explore-e2e-real.swift "$TMP/unlock/main.swift"
  if ! "$SWIFTC" -O -I "$LEGADO_MODULES" \
        "$TMP/unlock/main.swift" \
        test/linux-shims/EngineBackendStubs.swift \
        QiReaderLite/Core/BookSource.swift \
        QiReaderLite/Core/SourceRawArchive.swift \
        QiReaderLite/Core/LegadoCompat.swift \
        QiReaderLite/Core/SourceVariables.swift \
        QiReaderLite/Core/LoginKeychain.swift \
        QiReaderLite/Core/SourceStateMerge.swift \
        QiReaderLite/Core/EngineLog.swift \
        QiReaderLite/Core/StationVarForm.swift \
        QiReaderLite/Core/EngineBackend.swift \
        QiReaderLite/Core/ServiceError.swift \
        QiReaderLite/Core/LegadoEngineBackend.swift \
        "$LEGADO_BUILD"/LegadoCore.build/*.o \
        "$LEGADO_BUILD"/SwiftSoup.build/*.o \
        -o "$TMP/unlock-test" 2>"$TMP/err6.txt"; then
    echo "❌ 编译失败："
    cat "$TMP/err6.txt" | head -30
    exit 1
  fi
  echo "✓ 编译通过"
  echo
  "$TMP/unlock-test" | tee "$TMP/out6.txt"
  rc6=${PIPESTATUS[0]}
  [ $rc6 -ne 0 ] && rc=$rc6
  _sum "$TMP/out6.txt"
else
  echo
  echo "⚠️  没找到 LegadoCore 模块 ⇒ 跳过「解锁态 ⇒ 分类」的门禁"
fi

# ── 第四组之七：**登录头槽的形态判定（引擎侧 ⇄ 宿主侧等价）**（2026-12-11 真机「登录还是有 bug」）────
# ⭐⭐⭐⭐⭐ 同一个槽（cache_loginHeader_<源URL>）曾被**三套语义**解读 ⭐⭐⭐：
#   引擎只认 JSON 头表 / 宿主探针只认「名称: 值」行 / 宿主诊断只认裸 token
#   ⇒ 探针发的头 ≠ 真机请求的头 ⇒ 「自检说已登录、真机 403」⇒ 用户白折腾 ⭐⭐⭐
# ⇒ 这组门禁把**两份实现同时编译、跑同一份语料、逐字比对** ⇒ 不会各改各的 ⭐⭐⭐
echo
echo "=== 登录头槽形态：引擎侧 ⇄ 宿主侧等价（swiftc 真编）==="
mkdir -p "$TMP/shape"
cp test/login-header-shape-test.swift "$TMP/shape/main.swift"
if ! "$SWIFTC" -O "$TMP/shape/main.swift" \
      LegadoEngine/Sources/ChaiyueEngine/Support/LoginHeaderShape.swift \
      LegadoEngine/Sources/ChaiyueEngine/Support/LenientJSON.swift \
      LegadoEngine/Sources/ChaiyueEngine/Support/Strings.swift \
      -o "$TMP/shape-engine" 2>"$TMP/err_shape_engine.txt"; then
  echo "❌ 引擎侧编译失败："
  cat "$TMP/err_shape_engine.txt" | head -30
  exit 1
fi
if ! "$SWIFTC" -O "$TMP/shape/main.swift" \
      QiReaderLite/Core/LoginHeaderShape.swift \
      -o "$TMP/shape-host" 2>"$TMP/err_shape_host.txt"; then
  echo "❌ 宿主侧编译失败："
  cat "$TMP/err_shape_host.txt" | head -30
  exit 1
fi
"$TMP/shape-engine" | tee "$TMP/out_shape_engine.txt"
rcS=${PIPESTATUS[0]}
[ $rcS -ne 0 ] && rc=$rcS
_sum "$TMP/out_shape_engine.txt"
"$TMP/shape-host" > "$TMP/out_shape_host.txt"
rcS2=$?
[ $rcS2 -ne 0 ] && rc=$rcS2
if diff -q "$TMP/out_shape_engine.txt" "$TMP/out_shape_host.txt" >/dev/null 2>&1; then
  echo "  ✓ ⭐⭐⭐⭐⭐ 引擎侧与宿主侧的两份形态判定【逐字相同】⇒ 探针与真机用同一套规则"
  SP=$((SP + 1))
else
  echo "  ✗ ⭐⭐⭐⭐⭐ 引擎侧与宿主侧的两份形态判定【不一致】⇒ 探针与真机会算出不同的头"
  echo "--- 差异（前 20 行）---"
  diff "$TMP/out_shape_engine.txt" "$TMP/out_shape_host.txt" | head -20
  SF=$((SF + 1))
fi

# ── 第四组之八：**书源视频地址解析**（视频源播放，2026-12-21）────
# ⭐⭐⭐ 站方 `ruleContent.content` 给视频地址有四种形态：裸 URL / `,{…}` 请求头后缀 /
#   JSON / 正文里混着 HTML ⇒ 解析错 ⇒ 播放页拿不到地址 ⇒ 「视频播不出来」⭐⭐⭐
# ⇒ 解析器刻意做成**纯 Foundation**（不 import UIKit）⇒ 沙盒能真编真跑 ⭐⭐⭐
echo
echo "=== 编译 VideoURLResolver.swift（书源视频地址，swiftc 真编）==="
mkdir -p "$TMP/video"
cp test/video-url-resolver-test.swift "$TMP/video/main.swift"
if ! "$SWIFTC" -O "$TMP/video/main.swift" \
      QiReaderLite/Features/Reader/Video/VideoURLResolver.swift \
      -o "$TMP/video-test" 2>"$TMP/err_video.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_video.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/video-test" | tee "$TMP/out_video.txt"
rcV=${PIPESTATUS[0]}
[ $rcV -ne 0 ] && rc=$rcV
_sum "$TMP/out_video.txt"

# ── 第四组之九：**图片引擎的纯逻辑**（Core/ImagePolicy.swift，2026-12-21）────
# ⭐⭐⭐ 条漫掉帧的真凶之一：按固定 24M 解码 ⇒ 一张长条漫画 96MB ⇒ 内存只装 1~2 张
#   ⇒ 滑过去就重下 + 重解码 ⇒ 现在按**屏宽**推预算（屏宽px²×3）⭐⭐⭐
# ⇒ 这组门禁把「预算公式 / 缓存键 / 磁盘名稳定 / 预取窗口」钉死（沙盒 swiftc 真编真跑）⭐⭐⭐
echo
echo "=== 编译 Core/ImagePolicy.swift（图片引擎纯逻辑，swiftc 真编）==="
mkdir -p "$TMP/imgpolicy"
cp test/image-policy-test.swift "$TMP/imgpolicy/main.swift"
if ! "$SWIFTC" -O "$TMP/imgpolicy/main.swift" \
      QiReaderLite/Core/ImagePolicy.swift \
      -o "$TMP/imgpolicy-test" 2>"$TMP/err_imgpolicy.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_imgpolicy.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/imgpolicy-test" | tee "$TMP/out_imgpolicy.txt"
rcIP=${PIPESTATUS[0]}
[ $rcIP -ne 0 ] && rc=$rcIP
_sum "$TMP/out_imgpolicy.txt"

# ── 第四组之十：**观测总线**（Core/ObsEvent.swift，2026-12-21）────
# ⭐⭐⭐ 帧率/动画/引擎/网络/图片五域**一条时间线** ⇒ 一次卡顿能一屏归因 ⭐⭐⭐
# ⚠️ **必须带 -D DEBUG 编译**：明细环在 #if DEBUG 里（发布构建零明细开销）⇒ 不带就验不到明细路径 ⭐⭐⭐
echo
echo "=== 编译 Core/ObsEvent.swift（观测总线，swiftc 真编）==="
mkdir -p "$TMP/obs"
cp test/obs-bus-test.swift "$TMP/obs/main.swift"
if ! "$SWIFTC" -O -D DEBUG "$TMP/obs/main.swift" \
      QiReaderLite/Core/ObsEvent.swift \
      -o "$TMP/obs-test" 2>"$TMP/err_obs.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_obs.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/obs-test" | tee "$TMP/out_obs.txt"
rcOB=${PIPESTATUS[0]}
[ $rcOB -ne 0 ] && rc=$rcOB
_sum "$TMP/out_obs.txt"

# ── 第四组之十一：**线路健康表**（Core/HostHealth.swift，2026-12-21）────
# ⭐⭐⭐ 几套线路策略并存 ⇒ 「刚才哪条线路好使」这个信息到处都丢 ⇒ 每次重新试错 ⭐⭐⭐
# ⇒ 一张健康表 + 统一入口（连挂进冷却、成功清冷却、选线按健康排序）⭐⭐⭐
echo
echo "=== 编译 Core/HostHealth.swift（线路健康表，swiftc 真编）==="
mkdir -p "$TMP/hosthealth"
cp test/host-health-test.swift "$TMP/hosthealth/main.swift"
if ! "$SWIFTC" -O "$TMP/hosthealth/main.swift" \
      QiReaderLite/Core/HostHealth.swift \
      -o "$TMP/hosthealth-test" 2>"$TMP/err_hosthealth.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_hosthealth.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/hosthealth-test" | tee "$TMP/out_hosthealth.txt"
rcHH=${PIPESTATUS[0]}
[ $rcHH -ne 0 ] && rc=$rcHH
_sum "$TMP/out_hosthealth.txt"

# ── 第四组之十二：**深空背景运动学**（Core/BackdropMotion.swift，build 1052）────
# ⭐⭐⭐ 背景动画改成 CA render server 直驱后，幅度/周期/相位是「动画本体」⇒ 单独探针钉住：
#   26/22pt、1→1.12、星屑 0.18↔0.48 不许砍；三球各自周期+相位、双星错相、辉光 ±8% 呼吸要在
echo
echo "=== 编译 Core/BackdropMotion.swift（背景运动学，swiftc 真编）==="
mkdir -p "$TMP/backdrop"
cp test/backdrop-motion-test.swift "$TMP/backdrop/main.swift"
if ! "$SWIFTC" -O "$TMP/backdrop/main.swift" \
      QiReaderLite/Core/BackdropMotion.swift \
      -o "$TMP/backdrop-test" 2>"$TMP/err_backdrop.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_backdrop.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/backdrop-test" | tee "$TMP/out_backdrop.txt"
rcBD=${PIPESTATUS[0]}
[ $rcBD -ne 0 ] && rc=$rcBD
_sum "$TMP/out_backdrop.txt"

# ── 第四组之十三：**L e a f l o w 诊断移植**（Core/DiagLogger.swift + DebugCapture.swift，build 1065）────
# ⭐⭐⭐ 系统日志分级/捕获（Leaflow Logger 移植）+ DebugCapture（原始响应 / JS console / 解析诊断）
echo
echo "=== 编译 Core/DiagLogger.swift + DebugCapture.swift（Leaflow 诊断移植，swiftc 真编）==="
mkdir -p "$TMP/dcapt"
cp test/debug-capture-test.swift "$TMP/dcapt/main.swift"
if ! "$SWIFTC" -O "$TMP/dcapt/main.swift" \
      QiReaderLite/Core/LeaflowLockedState.swift \
      QiReaderLite/Core/DiagLogger.swift \
      QiReaderLite/Core/DebugCapture.swift \
      QiReaderLite/Core/SourceDebugTypes.swift \
      -o "$TMP/dcapt-test" 2>"$TMP/err_dcapt.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_dcapt.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/dcapt-test" | tee "$TMP/out_dcapt.txt"
rcDC=${PIPESTATUS[0]}
[ $rcDC -ne 0 ] && rc=$rcDC
_sum "$TMP/out_dcapt.txt"

# ── 第四组之十四：**元数据补全（百度百科候选解析）**（Core/MetadataEnrich.swift，build 1080）────
# ⭐⭐⭐ 用户：「元数据补全应该去百度里找候选」⇒ 搜索页纯函数解析（searchList / 标题清洗 / 作者 / 年份）
echo
echo "=== 编译 Core/MetadataEnrich.swift（百度百科候选解析，swiftc 真编）==="
mkdir -p "$TMP/meta"
cp test/metadata-enrich-test.swift "$TMP/meta/main.swift"
if ! "$SWIFTC" -O "$TMP/meta/main.swift" \
      QiReaderLite/Core/MetadataEnrich.swift \
      -o "$TMP/meta-test" 2>"$TMP/err_meta.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_meta.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/meta-test" | tee "$TMP/out_meta.txt"
rcME=${PIPESTATUS[0]}
[ $rcME -ne 0 ] && rc=$rcME
_sum "$TMP/out_meta.txt"

# ── 第四组之十五：**更新日志 + 新手引导的纯逻辑**（Core/WhatsNew.swift，build 1083）────
# ⭐⭐⭐ 用户点单第 4、5 条：升级弹「新版本有什么」/ 首次启动 3 步引导
echo
echo "=== 编译 Core/WhatsNew.swift（更新日志 + 新手引导，swiftc 真编）==="
mkdir -p "$TMP/whatsnew"
cp test/whatsnew-store-test.swift "$TMP/whatsnew/main.swift"
if ! "$SWIFTC" -O "$TMP/whatsnew/main.swift" \
      QiReaderLite/Core/WhatsNew.swift \
      -o "$TMP/whatsnew-test" 2>"$TMP/err_whatsnew.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_whatsnew.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/whatsnew-test" | tee "$TMP/out_whatsnew.txt"
rcWN=${PIPESTATUS[0]}
[ $rcWN -ne 0 ] && rc=$rcWN
_sum "$TMP/out_whatsnew.txt"

# ── 第四组之十六：**合并源（虚拟聚合源）纯逻辑**（Core/AggregateSource.swift，build 1087）────
# ⭐⭐⭐ 用户：「有没有合并源的功能…参考 NovelHub 聚合源，在平台里切换」⇒ 平台下拉选子源
echo
echo "=== 编译 Core/AggregateSource.swift（合并源，swiftc 真编）==="
mkdir -p "$TMP/agg"
cp test/aggregate-source-test.swift "$TMP/agg/main.swift"
if ! "$SWIFTC" -O "$TMP/agg/main.swift" \
      QiReaderLite/Core/AggregateSource.swift \
      -o "$TMP/agg-test" 2>"$TMP/err_agg.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_agg.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/agg-test" | tee "$TMP/out_agg.txt"
rcAG=${PIPESTATUS[0]}
[ $rcAG -ne 0 ] && rc=$rcAG
_sum "$TMP/out_agg.txt"

# ── 第四组之十七：**栖阅主题包（.qitheme）manifest 解析**（Core/QiThemeManifest.swift，build 1093）────
# ⭐⭐⭐ 用户：「你看人家主题做的」⇒ 解析 .qitheme 清单 + 透明度⇒遮罩换算 + 路径后缀匹配
echo
echo "=== 编译 Core/QiThemeManifest.swift（.qitheme 解析，swiftc 真编）==="
mkdir -p "$TMP/qi"
cp test/qi-theme-manifest-test.swift "$TMP/qi/main.swift"
if ! "$SWIFTC" -O "$TMP/qi/main.swift" \
      QiReaderLite/Core/QiThemeManifest.swift \
      -o "$TMP/qi-test" 2>"$TMP/err_qi.txt"; then
  echo "❌ 编译失败："
  cat "$TMP/err_qi.txt" | head -30
  exit 1
fi
echo "✓ 编译通过"
echo
"$TMP/qi-test" | tee "$TMP/out_qi.txt"
rcQI=${PIPESTATUS[0]}
[ $rcQI -ne 0 ] && rc=$rcQI
_sum "$TMP/out_qi.txt"

# ⚠️ 汇总行必须**只有一行**、且是**合并后的总数** ——
#    跑器的汇总解析取「最后一行」⇒ 三组各打一行会把总数算错。
echo
echo "✅ 通过 $SP / 失败 $SF（swift 原生层合并）"
exit $rc
