#!/usr/bin/env bash
# ============================================================
# 变异测试：影视来源（build 1027 · 合入 hongguo-android-cast）
#
#   ① 模块包去重去掉            ② 标题兜底断掉
#   ③ 大整数不再加引号          ④ 媒体格式推断写死 mp4
#   ⑤ HTML 树丢 attrs           ⑥ 不自动闭合 li
#   ⑦ 宿主缺一个方法（node 门禁） ⑧ 顶栏又冒出「平台」按钮（node 门禁）
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/VideoModules.swift "$TMP/modules.bak"
cp QiReaderLite/Core/VideoHostTools.swift "$TMP/tools.bak"
cp QiReaderLite/Core/VideoHTMLTree.swift "$TMP/tree.bak"
cp QiReaderLite/Core/VideoJSRuntime.swift "$TMP/runtime.bak"
cp QiReaderLite/Features/Explore/ExploreView.swift "$TMP/explore.bak"
restore() {
  cp "$TMP/modules.bak" QiReaderLite/Core/VideoModules.swift
  cp "$TMP/tools.bak" QiReaderLite/Core/VideoHostTools.swift
  cp "$TMP/tree.bak" QiReaderLite/Core/VideoHTMLTree.swift
  cp "$TMP/runtime.bak" QiReaderLite/Core/VideoJSRuntime.swift
  cp "$TMP/explore.bak" QiReaderLite/Features/Explore/ExploreView.swift
}
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
export LD_LIBRARY_PATH="/workspace/.toolchain/swift/usr/lib/swift/linux:/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/lib/swift/linux:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/video-modules-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/VideoModules.swift QiReaderLite/Core/VideoHostTools.swift QiReaderLite/Core/VideoHTMLTree.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/video-sources.test.js > "$TMP/gate.txt" 2>&1; }

mpatch() {  # $1 文件 $2 旧串 $3 新串
  python3 - "$1" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(p, encoding='utf-8').read()
if old not in s:
    print('MUTATION_TARGET_MISSING', file=sys.stderr)
    sys.exit(3)
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
PY
}

echo "=== 变异测试：影视来源 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：模块包不去重"
mpatch QiReaderLite/Core/VideoModules.swift 'if !seen.insert(entry.id).inserted { continue }' '// mutated: 不去重' || { ok 1 "变异 A 找不到目标"; }
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：标题兜底断掉"
mpatch QiReaderLite/Core/VideoModules.swift 'VideoJSON.string(json["title"]).isEmpty
            ? VideoJSON.string(json["name"]) : VideoJSON.string(json["title"])' 'VideoJSON.string(json["title"])' || { ok 1 "变异 B 找不到目标"; }
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：大整数不加引号"
mpatch QiReaderLite/Core/VideoHostTools.swift 'if tokenLen > 17 || abs((Double(num) ?? 0)) > 9007199254740991 {' 'if false { // mutated: 不再保护大整数' || { ok 1 "变异 C 找不到目标"; }
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：媒体格式写死 mp4"
mpatch QiReaderLite/Core/VideoHostTools.swift 'format = path.contains(".m3u8") ? "hls" : "mp4"' 'format = "mp4" // mutated: 写死 mp4' || { ok 1 "变异 D 找不到目标"; }
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：HTML 树丢 attrs"
mpatch QiReaderLite/Core/VideoHTMLTree.swift 'if !attrs.isEmpty { out["attrs"] = attrs }' '// mutated: 不写 attrs' || { ok 1 "变异 E 找不到目标"; }
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：不自动闭合 li"
mpatch QiReaderLite/Core/VideoHTMLTree.swift 'if let closes = autoClose[tag], let top = stack.last?.tag, closes.contains(top) {' 'if false, let closes = autoClose[tag], let top = stack.last?.tag, closes.contains(top) { // mutated' || { ok 1 "变异 F 找不到目标"; }
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：宿主少实现一个方法（cacheGet）"
mpatch QiReaderLite/Core/VideoJSRuntime.swift 'define("cacheGet") { a, ctx in' 'define("cacheGetDisabled") { a, ctx in' || { ok 1 "变异 G 找不到目标"; }
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：把顶栏「平台」按钮加回来（下面行里已经有了 ⇒ 顶栏不该再有）"
mpatch QiReaderLite/Features/Explore/ExploreView.swift 'ToolbarItem(placement: .topBarTrailing) {' 'ToolbarItem(placement: .topBarLeading) { Text("平台") }
            ToolbarItem(placement: .topBarTrailing) {' || { ok 1 "变异 H 找不到目标"; }
if node_gate; then ok 1 "变异 H 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨b] 变异 I：影视首页改回 NavigationLink(value:)（二级页静默不动）"
cp QiReaderLite/Features/Video/VideoHomeView.swift "$TMP/home.bak"
mpatch QiReaderLite/Features/Video/VideoHomeView.swift 'Button { picked = drama } label: { card(drama) }' 'NavigationLink(value: drama) { card(drama) }' || { ok 1 "变异 I 找不到目标"; }
if node_gate; then ok 1 "变异 I 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
cp "$TMP/home.bak" QiReaderLite/Features/Video/VideoHomeView.swift

echo "▶ [⑨c] 变异 J：resolveMedia 不带 chapter 的 videoUrl/pageUrl（hanime1 实测）"
cp QiReaderLite/Features/Video/VideoDetailView.swift "$TMP/detail.bak"
mpatch QiReaderLite/Features/Video/VideoDetailView.swift 'chapterExtras: chapter.extras' 'chapterExtras: [:]' || { ok 1 "变异 J 找不到目标"; }
if node_gate; then ok 1 "变异 J 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 J 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
cp "$TMP/detail.bak" QiReaderLite/Features/Video/VideoDetailView.swift

echo "▶ [⑩] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
