#!/usr/bin/env bash
# ============================================================
# 变异测试：后台任务中心（build 1038）
#
#   ① 新任务不是排队中        ② 完成不补满进度
#   ③ 清历史把在跑的也清了    ④ 历史不削到上限
#   ⑤ 测速不记进度（node）    ⑥ 下载行不能暂停（node）    ⑦ 设置页没有入口（node）
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/BackgroundTaskBoard.swift "$TMP/board.bak"
cp QiReaderLite/Features/Sources/SourceSpeedTestView.swift "$TMP/speed.bak"
cp QiReaderLite/Features/Settings/TaskCenterScreen.swift "$TMP/ui.bak"
cp QiReaderLite/Features/Settings/SettingsView.swift "$TMP/sv.bak"
restore() {
  cp "$TMP/board.bak" QiReaderLite/Core/BackgroundTaskBoard.swift
  cp "$TMP/speed.bak" QiReaderLite/Features/Sources/SourceSpeedTestView.swift
  cp "$TMP/ui.bak" QiReaderLite/Features/Settings/TaskCenterScreen.swift
  cp "$TMP/sv.bak" QiReaderLite/Features/Settings/SettingsView.swift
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
  cp test/background-tasks-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/BackgroundTaskBoard.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/background-tasks.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：后台任务中心 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：新任务直接就是跑着"
mpatch QiReaderLite/Core/BackgroundTaskBoard.swift 'total: max(0, total), done: 0, state: .queued,' 'total: max(0, total), done: 0, state: .running,' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：完成不补满进度"
mpatch QiReaderLite/Core/BackgroundTaskBoard.swift 'if ok, tasks[i].total > 0 { tasks[i].done = tasks[i].total }' '// mutated: 不补满' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：清历史把在跑的也清了"
mpatch QiReaderLite/Core/BackgroundTaskBoard.swift 'tasks.removeAll { !$0.state.isActive }' 'tasks.removeAll() // mutated: 全清' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：历史不削到上限"
mpatch QiReaderLite/Core/BackgroundTaskBoard.swift 'guard finished.count > limit else { return }' 'return // mutated: 不削历史' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：测速不记进度"
mpatch QiReaderLite/Features/Sources/SourceSpeedTestView.swift 'BackgroundTaskCenter.shared.progress(taskID, done: done)' '// mutated: 不记进度' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：下载行不能暂停"
mpatch QiReaderLite/Features/Settings/TaskCenterScreen.swift 'Button("暂停") { offline.manager.pause(task.bookUrl) }' 'Button("暂停") { /* mutated */ }' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：设置页没有入口"
mpatch QiReaderLite/Features/Settings/SettingsView.swift 'TaskCenterScreen()' 'EmptyView() // mutated' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
