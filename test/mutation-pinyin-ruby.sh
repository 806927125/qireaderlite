#!/usr/bin/env bash
# ============================================================
# 变异测试：汉字注音（build 1033）
#
#   ① 网页 HTML 不转义            ② 所有字符都注音（不筛汉字）
#   ③ isAnnotatable 放宽到所有字   ④ 读音表不校验 base
#   ⑤ 空读音当有读音                ⑥ drawRuby 调用被删（node 门禁）
#   ⑦ 没装读音表（node 门禁）        ⑧ 设置页没有注音开关（node 门禁）
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/PinyinTable.swift "$TMP/table.bak"
cp QiReaderLite/Core/PinyinRuby.swift "$TMP/ruby.bak"
cp LegadoEngine/Sources/ChaiyueReaderKit/ChapterPaginator.swift "$TMP/pag.bak"
cp QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift "$TMP/screen.bak"
cp QiReaderLite/Features/Settings/SettingsScreens.swift "$TMP/settings.bak"
restore() {
  cp "$TMP/table.bak" QiReaderLite/Core/PinyinTable.swift
  cp "$TMP/ruby.bak" QiReaderLite/Core/PinyinRuby.swift
  cp "$TMP/pag.bak" LegadoEngine/Sources/ChaiyueReaderKit/ChapterPaginator.swift
  cp "$TMP/screen.bak" QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift
  cp "$TMP/settings.bak" QiReaderLite/Features/Settings/SettingsScreens.swift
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
  cp test/pinyin-ruby-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/PinyinTable.swift QiReaderLite/Core/PinyinRuby.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/pinyin-ruby.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：汉字注音 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：网页 HTML 不转义"
mpatch QiReaderLite/Core/PinyinRuby.swift 'out += escapeHTML(String(ch))' 'out += String(ch) // mutated: 不转义' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：非汉字也注音（区间不筛）"
mpatch QiReaderLite/Core/PinyinRuby.swift 'if isAnnotatable(ch), let r = reading(ch) {' 'if let r = reading(ch) ?? Optional("x") { // mutated: 不筛汉字' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：isAnnotatable 一律 true"
mpatch QiReaderLite/Core/PinyinRuby.swift 'return scalar.value >= 0x4E00 && scalar.value <= 0x9FFF' 'return scalar.value >= 0 // mutated: 所有字都注音' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：读音表不校验 base"
mpatch QiReaderLite/Core/PinyinTable.swift 'base == PinyinTable.base' 'base > 0 // mutated: 不校验 base' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：空读音当有读音"
mpatch QiReaderLite/Core/PinyinTable.swift 'let text = table[Int(value - base)]
        return text.isEmpty ? nil : text' 'let text = table[Int(value - base)]
        return text // mutated: 空串也算有读音' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：draw 里不调 drawRuby"
mpatch LegadoEngine/Sources/ChaiyueReaderKit/ChapterPaginator.swift 'drawRuby(page: page, origin: origin)' '// mutated: 不画注音' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：进阅读器不装读音表"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift 'ReaderPinyin.install { PinyinRuby.ranges($0) }' '// mutated: 不装读音表' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：设置页没有注音开关"
mpatch QiReaderLite/Features/Settings/SettingsScreens.swift 'title: "汉字注音"' 'title: "发音标注" // mutated: 改标题' || ok 1 "变异 H 找不到目标"
if node_gate; then ok 1 "变异 H 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
