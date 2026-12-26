#!/usr/bin/env bash
# ============================================================
# 变异测试：手写批注（build 1034）
#
#   ① 键写反（章/起点对调）       ② 落盘不过滤空页
#   ③ 去抖失效（点全留）          ④ 撤到空不删键
#   ⑤ 一页笔数不封顶              ⑥ 宿主没接 onInk（node 门禁）
#   ⑦ 手写时不关掉上滑返回        ⑧ vendor 不发布当前页        ⑨ 更多菜单没有入口
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/ReaderInk.swift "$TMP/ink.bak"
cp QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift "$TMP/screen.bak"
cp LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift "$TMP/container.bak"
cp LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift "$TMP/chrome.bak"
restore() {
  cp "$TMP/ink.bak" QiReaderLite/Core/ReaderInk.swift
  cp "$TMP/screen.bak" QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift
  cp "$TMP/container.bak" LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift
  cp "$TMP/chrome.bak" LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift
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
  cp test/reader-ink-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/ReaderInk.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/reader-ink.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：手写批注 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：键里章/起点写反"
mpatch QiReaderLite/Core/ReaderInk.swift '"\(book)\(separator)\(chapter)\(separator)\(max(0, startOffset))"' '"\(book)\(separator)\(max(0, startOffset))\(separator)\(chapter)"' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：落盘不过滤空页"
mpatch QiReaderLite/Core/ReaderInk.swift 'return map.filter { !$0.key.isEmpty && !$0.value.isEmpty }' 'return map // mutated: 空页也留' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：去抖失效"
mpatch QiReaderLite/Core/ReaderInk.swift 'if dx * dx + dy * dy < limit { continue }' '// mutated: 不去抖' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：撤到空不删键"
mpatch QiReaderLite/Core/ReaderInk.swift 'if list.isEmpty { map.removeValue(forKey: key) } else { map[key] = list }' 'map[key] = list // mutated: 留空数组' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：一页笔数不封顶"
mpatch QiReaderLite/Core/ReaderInk.swift 'if list.count > maxStrokesPerPage { list.removeFirst(list.count - maxStrokesPerPage) }' '// mutated: 不封顶' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：宿主没接 onInk"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift 'ReaderAIAction.onInk = { InkEditCenter.shared.editing = true }' '// mutated: 不接钩子' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：手写时不关掉上滑返回"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift '&& !inkEdit.editing) { host.app.readerCloseRequest += 1 }' ') { host.app.readerCloseRequest += 1 }' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：vendor 不发布当前页"
mpatch LegadoEngine/Sources/ChaiyueReader/ReaderContainer.swift '.onChange(of: model?.pointer) { _, _ in publishReaderPage() }' '// mutated: 不发布当前页' || ok 1 "变异 H 找不到目标"
if node_gate; then ok 1 "变异 H 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 变异 I：更多菜单没有手写批注入口"
mpatch LegadoEngine/Sources/ChaiyueReader/ReaderChrome.swift 'Label("手写批注", icon: "pencil.tip")' 'Label("手写笔记", icon: "pencil.tip")' || ok 1 "变异 I 找不到目标"
if node_gate; then ok 1 "变异 I 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑪] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
