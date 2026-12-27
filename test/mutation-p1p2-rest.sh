#!/usr/bin/env bash
# ============================================================
# 变异测试：P1 收尾 + P2 余项（build 1045）
#
#   swift 探针（test/p1p2-rest-test.swift）+ node 结构门禁（test/p1p2-rest.test.js）
#
#   ① 同源重复不去重        ② 展开不按耗时排
#   ③ 词典精确命中丢了        ④ 词典前缀变 contains
#   ⑤ 主题取槽不分深浅        ⑥ 音色排序不管质量
#   ⑦ 搜索页不用 foldedRow    ⑧ 不记各源耗时
#   ⑨ 设置页没挂商店          ⑩ 词典资源后缀写错
#   ⑪ 商店选主题不写深色槽      ⑫ 朗读设置没接面板
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
CORE_FILES=(
  QiReaderLite/Core/SearchMerge.swift
  QiReaderLite/Core/OfflineDict.swift
  QiReaderLite/Core/ThemeFontStore.swift
  QiReaderLite/Core/SpeechEnhanced.swift
  QiReaderLite/Core/Book.swift
  QiReaderLite/Core/AnalyzeUrl.swift
)
OTHER_FILES=(
  QiReaderLite/Features/Search/SearchView.swift
  QiReaderLite/Features/Settings/SettingsView.swift
  QiReaderLite/Features/Settings/ThemeFontStoreScreen.swift
  QiReaderLite/Features/Settings/SpeechSettingsScreen.swift
)
for f in "${CORE_FILES[@]}" "${OTHER_FILES[@]}"; do
  mkdir -p "$TMP/bak/$(dirname "$f")"
  cp "$f" "$TMP/bak/$f"
done
restore() {
  for f in "${CORE_FILES[@]}" "${OTHER_FILES[@]}"; do
    cp "$TMP/bak/$f" "$f"
  done
}
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
# ⭐ lib 目录必须跟 SWIFTC 同版本（build 1045 实证：6.3 编译器 + 6.1.2 lib ⇒ Book.swift 那个探针 segfault）
SWIFT_LIB_DIR="$(cd "$(dirname "$SWIFTC")/.." && pwd)/lib/swift/linux"
export LD_LIBRARY_PATH="$SWIFT_LIB_DIR:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/p1p2-rest-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" "${CORE_FILES[@]}" -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/p1p2-rest.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：P1 收尾 + P2 余项 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：同源重复不去重"
mpatch QiReaderLite/Core/SearchMerge.swift 'if !list.contains(where: { $0.sourceURL == b.origin })' 'if true' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：展开不按耗时排"
mpatch QiReaderLite/Core/SearchMerge.swift 'case let (x?, y?): return x < y' 'case let (x?, y?): return x > y' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：词典精确命中丢了"
mpatch QiReaderLite/Core/OfflineDict.swift 'let exact = entries.first { $0.word == q }' 'let exact: OfflineDictEntry? = nil' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：词典前缀变 contains"
mpatch QiReaderLite/Core/OfflineDict.swift 'let hits = entries.filter { $0.word.hasPrefix(q) }' 'let hits = entries.filter { $0.word.contains(q) }' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：主题取槽不分深浅"
mpatch QiReaderLite/Core/ThemeFontStore.swift 'return slotIsLight ? light : dark' 'return light' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：音色排序不管质量"
mpatch QiReaderLite/Core/SpeechEnhanced.swift 'if a.quality != b.quality { return a.quality > b.quality }' 'if a.quality != b.quality { return a.quality < b.quality }' || ok 1 "变异 F 找不到目标"
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：搜索页不用 foldedRow"
mpatch QiReaderLite/Features/Search/SearchView.swift 'foldedRow(b, index: i)' 'resultRow(b, index: i)' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：不记各源耗时"
mpatch QiReaderLite/Features/Search/SearchView.swift 'latency[url] = ms' '' || ok 1 "变异 H 找不到目标"
if node_gate; then ok 1 "变异 H 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 变异 I：设置页没挂商店"
mpatch QiReaderLite/Features/Settings/SettingsView.swift 'ThemeFontStoreScreen()' 'EmptyView()' || ok 1 "变异 I 找不到目标"
if node_gate; then ok 1 "变异 I 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑪] 变异 J：词典资源后缀写错"
mpatch QiReaderLite/Core/OfflineDict.swift 'withExtension: "txt"' 'withExtension: "json"' || ok 1 "变异 J 找不到目标"
if node_gate; then ok 1 "变异 J 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 J 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑫] 变异 K：商店选主题不写深色槽"
mpatch QiReaderLite/Features/Settings/ThemeFontStoreScreen.swift 'if slotIsLight { lightTheme = e.id } else { darkTheme = e.id }' 'lightTheme = e.id' || ok 1 "变异 K 找不到目标"
if node_gate; then ok 1 "变异 K 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 K 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑬] 变异 L：朗读设置没接面板"
mpatch QiReaderLite/Features/Settings/SpeechSettingsScreen.swift '.sheet(isPresented: $showEnhance) { SpeechEnhanceSheet() }' '// mutated' || ok 1 "变异 L 找不到目标"
if node_gate; then ok 1 "变异 L 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 L 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑭] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
