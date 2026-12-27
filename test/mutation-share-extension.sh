#!/usr/bin/env bash
# ============================================================
# 变异测试：分享扩展（build 1050）
#
#   ① share 深链被吃掉         ② 分享扩展拼错 host
#   ③ bundle id 写错             ④ AppRouter 不认 .share
#   ⑤ App 不把文字带回搜索        ⑥ 分享扩展 plist 的 extension point 写错
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SWIFT_FILES=(
  QiReaderLite/Core/DeepLinkRoute.swift
  QiReaderLite/Core/RSSFeed.swift
  QiReaderLite/Core/SourceMarket.swift
)
OTHER_FILES=(
  QiReaderLiteShare/ShareViewController.swift
  QiReaderLiteShare/Info.plist
  QiReaderLite/Features/Shortcuts/AppRouter.swift
  QiReaderLite/App/QiReaderLiteApp.swift
  QiReaderLite.xcodeproj/project.pbxproj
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
  timeout 90 "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/share-extension.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：分享扩展 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：share 深链被吃掉"
mpatch QiReaderLite/Core/DeepLinkRoute.swift 'return .share(q("text"))' 'return .home' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：分享扩展拼错 host"
mpatch QiReaderLiteShare/ShareViewController.swift 'comps.host = "share"' 'comps.host = "homes"' || ok 1 "变异 B 找不到目标"
if node_gate; then ok 1 "变异 B 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：嵌入的 appex 指错产物"
mpatch QiReaderLite.xcodeproj/project.pbxproj 'fileRef = FE0000000000000000000051 /* QingYueShare.appex */; settings' 'fileRef = FE0000000000000000000041 /* QingYueShare.appex */; settings' || ok 1 "变异 C 找不到目标"
if node_gate; then ok 1 "变异 C 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：AppRouter 不认 .share"
mpatch QiReaderLite/Features/Shortcuts/AppRouter.swift 'case .share(let text):' 'case .shareOther(let text):' || ok 1 "变异 D 找不到目标"
if node_gate; then ok 1 "变异 D 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：App 不把文字带回搜索"
mpatch QiReaderLite/App/QiReaderLiteApp.swift 'AppRouter.shared.search(String(t.prefix(60)))' '// mutated' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：分享扩展 plist 的 extension point 写错"
mpatch QiReaderLiteShare/Info.plist 'com.apple.share-services' 'com.apple.widgetkit-extension' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
