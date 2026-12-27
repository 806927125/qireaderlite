#!/usr/bin/env bash
# ============================================================
# 变异测试：自动追更下载（build 1043）
#
#   ① 补章不限上限            ② 开关默认开
#   ③ 没接 autoDownload（node）④ 不入离线下载队列（node）
#   ⑤ 设置页没有开关（node）   ⑥ fetchToc 不带目录（node）
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/AutoUpdateDownload.swift "$TMP/core.bak"
cp QiReaderLite/Core/ShelfUpdateCenter.swift "$TMP/shelf.bak"
cp QiReaderLite/Features/Settings/SettingsView.swift "$TMP/sv.bak"
restore() {
  cp "$TMP/core.bak" QiReaderLite/Core/AutoUpdateDownload.swift
  cp "$TMP/shelf.bak" QiReaderLite/Core/ShelfUpdateCenter.swift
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
  cp test/auto-update-download-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/AutoUpdateDownload.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/auto-update-download.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：自动追更下载 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：补章不限上限"
mpatch QiReaderLite/Core/AutoUpdateDownload.swift 'let upper = min(total, seen + clampLimit(limit))' 'let upper = total // mutated: 不限上限' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：开关默认开"
mpatch QiReaderLite/Core/AutoUpdateDownload.swift 'defaults.object(forKey: enabledKey) == nil ? false : defaults.bool(forKey: enabledKey)' 'defaults.object(forKey: enabledKey) == nil ? true : defaults.bool(forKey: enabledKey)' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：没接 autoDownload"
mpatch QiReaderLite/Core/ShelfUpdateCenter.swift 'await autoDownload(pendingDownload)' '// mutated: 不自动下' || ok 1 "变异 C 找不到目标"
if node_gate; then ok 1 "变异 C 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：不入离线下载队列"
mpatch QiReaderLite/Core/ShelfUpdateCenter.swift 'if OfflineCenter.shared.enqueue(book: job.book, chapters: job.chapters, source: job.source) {' 'if false { // mutated: 不入队' || ok 1 "变异 D 找不到目标"
if node_gate; then ok 1 "变异 D 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：设置页没有开关"
mpatch QiReaderLite/Features/Settings/SettingsView.swift 'title: "自动追更下载"' 'title: "自动更新下载" // mutated' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：fetchToc 不带目录"
mpatch QiReaderLite/Core/ShelfUpdateCenter.swift 'return (plain.count, plain.last?.title ?? "", res.chapters)' 'return (plain.count, plain.last?.title ?? "", []) // mutated' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
