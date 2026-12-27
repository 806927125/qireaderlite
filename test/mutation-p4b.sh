#!/usr/bin/env bash
# ============================================================
# 变异测试：P4 补余项（build 1047）
#
#   swift 探针（test/p4b-test.swift）+ node 结构门禁（test/p4b.test.js）
#
#   ① CDATA 不脱壳          ② 十六进制实体不认
#   ③ 订阅不去重            ④ 空分组不丢
#   ⑤ 纯书源数组不认        ⑥ q= 参数丢了
#   ⑦ 深链不进路由          ⑧ 不接 pendingBookId 开书
#   ⑨ 私密书也索引          ⑩ 快捷指令不接路由
#   ⑪ 隐私遮罩不生效
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SWIFT_FILES=(
  QiReaderLite/Core/RSSFeed.swift
  QiReaderLite/Core/SourceMarket.swift
  QiReaderLite/Core/DeepLinkRoute.swift
)
OTHER_FILES=(
  QiReaderLite/App/QiReaderLiteApp.swift
  QiReaderLite/Features/Bookshelf/BookshelfView.swift
  QiReaderLite/Features/Shortcuts/AppIntents.swift
  QiReaderLite/Features/Shortcuts/SpotlightIndexer.swift
)
for f in "${SWIFT_FILES[@]}" "${OTHER_FILES[@]}"; do
  mkdir -p "$TMP/bak/$(dirname "$f")"
  cp "$f" "$TMP/bak/$f"
done
restore() {
  for f in "${SWIFT_FILES[@]}" "${OTHER_FILES[@]}"; do
    cp "$TMP/bak/$f" "$f"
  done
}
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
SWIFT_LIB_DIR="$(cd "$(dirname "$SWIFTC")/.." && pwd)/lib/swift/linux"
export LD_LIBRARY_PATH="$SWIFT_LIB_DIR:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/p4b-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" "${SWIFT_FILES[@]}" -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  # ⭐ 防挂死：探针最多跑 120 秒（mutation 把循环改坏时不至于卡住整个变异脚本）
  timeout 120 "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/p4b.test.js > "$TMP/gate.txt" 2>&1; }

mpatch() {
  python3 - "$1" "$2" "$3" <<'AAAA'
import sys
p, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(p, encoding='utf-8').read()
if old not in s:
    print('MUTATION_TARGET_MISSING', file=sys.stderr)
    sys.exit(3)
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
AAAA
}

echo "=== 变异测试：P4 补余项 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：CDATA 不脱壳"
mpatch QiReaderLite/Core/RSSFeed.swift 'let inner = String(t[a.upperBound..<b.lowerBound])' 'let inner = String(t[a.upperBound..<b.lowerBound]) + "X"' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：十六进制实体不认"
mpatch QiReaderLite/Core/RSSFeed.swift 'if num.hasPrefix("x") || num.hasPrefix("X") {' 'if false {' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：订阅不去重"
mpatch QiReaderLite/Core/RSSFeed.swift 'var out = list(defaults: defaults).filter { $0.url != u }' 'var out = list(defaults: defaults)' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：空分组不丢"
mpatch QiReaderLite/Core/SourceMarket.swift 'guard !filtered.isEmpty else { continue }' '// mutated: 空组也留' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：纯书源数组不认"
mpatch QiReaderLite/Core/SourceMarket.swift 'if arr.contains(where: { $0["bookSourceUrl"] != nil }) {' 'if false {' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：q= 参数丢了"
mpatch QiReaderLite/Core/DeepLinkRoute.swift 'let kw = q("q").isEmpty ? q("keyword") : q("q")' 'let kw = q("keyword")' || ok 1 "变异 F 找不到目标"
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：深链不进路由"
mpatch QiReaderLite/App/QiReaderLiteApp.swift 'if AppRouter.shared.handle(url) { return }' '// mutated' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：不接 pendingBookId 开书"
mpatch QiReaderLite/Features/Bookshelf/BookshelfView.swift '.onChange(of: router.pendingBookId) { _, _ in openPendingBook() }' '// mutated' || ok 1 "变异 H 找不到目标"
if node_gate; then ok 1 "变异 H 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 变异 I：私密书也索引"
mpatch QiReaderLite/Features/Shortcuts/SpotlightIndexer.swift 'items.filter { !$0.inPrivateShelf }' 'items' || ok 1 "变异 I 找不到目标"
if node_gate; then ok 1 "变异 I 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑪] 变异 J：快捷指令不接路由"
mpatch QiReaderLite/Features/Shortcuts/AppIntents.swift 'await MainActor.run { AppRouter.shared.apply(.search(kw)) }' '// mutated' || ok 1 "变异 J 找不到目标"
if node_gate; then ok 1 "变异 J 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 J 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑫] 变异 K：隐私遮罩不生效"
mpatch QiReaderLite/App/QiReaderLiteApp.swift 'if privacyShield && scenePhase != .active {' 'if false {' || ok 1 "变异 K 找不到目标"
if node_gate; then ok 1 "变异 K 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 K 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑬] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
