#!/usr/bin/env bash
# ============================================================
# 变异测试：灵动岛 / 锁屏实时活动（build 1048）
#
#   swift 探针（test/live-activity-test.swift）+ node 结构门禁（test/live-activity.test.js）
#
#   ① 进度不夹 0…1        ② 没章数也除（NaN）      ③ 章号文案从 0 开始
#   ④ 不查系统权限        ⑤ 小组件不是 DynamicIsland  ⑥ 翻章不更新
#   ⑦ plist 实时活动开关关了
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
SWIFT_FILES=(
  QiReaderLite/Core/ReaderLiveProgress.swift
)
OTHER_FILES=(
  QiReaderLite/Features/Reader/Chaiyue/ReaderLiveActivity.swift
  QiReaderLiteWidget/ReaderLiveActivityWidget.swift
  QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift
  Config/Info.plist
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
  cp test/live-activity-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" "${SWIFT_FILES[@]}" -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  timeout 60 "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/live-activity.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：灵动岛 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：进度不夹 0…1"
mpatch QiReaderLite/Core/ReaderLiveProgress.swift 'return min(1, max(0, done / Double(count)))' 'return done / Double(count)' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：没章数也除（NaN）"
mpatch QiReaderLite/Core/ReaderLiveProgress.swift 'guard count > 0 else { return 0 }' 'guard count >= 0 else { return 0 }' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：章号文案从 0 开始"
mpatch QiReaderLite/Core/ReaderLiveProgress.swift 'String(max(0, index) + 1) + "/" + String(max(1, count))' 'String(index) + "/" + String(count)' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：不查系统权限"
mpatch QiReaderLite/Features/Reader/Chaiyue/ReaderLiveActivity.swift 'guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }' '// mutated' || ok 1 "变异 D 找不到目标"
if node_gate; then ok 1 "变异 D 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：小组件不是 DynamicIsland"
mpatch QiReaderLiteWidget/ReaderLiveActivityWidget.swift 'DynamicIsland {' 'DynamicIslandX {' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：翻章不更新"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift 'ReaderLiveActivity.update(chapterTitle: liveChapterTitle, chapterIndex: liveChapterIndex,' '// mutated' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：plist 实时活动开关关了"
mpatch Config/Info.plist '<key>NSSupportsLiveActivities</key>
	<true/>' '<key>NSSupportsLiveActivities</key>
	<false/>' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
