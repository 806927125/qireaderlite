#!/usr/bin/env bash
# ============================================================
# 变异测试：阅读器内换源（build 1036）
#
#   ① 面板退回空实现            ② 宿主不注册 changeSource 钩子
#   ③ ReaderContainer 不换 identity ④ app.reader 换新书不跟着换
#   ⑤ 换源成功不落库              ⑥ 不先取目录
#   ⑦ 适配层丢 tocUrl
#
# 每一种改坏都必须让 node 门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp LegadoEngine/Sources/ChaiyueReader/Shims/AppLayerSheets.swift "$TMP/shim.bak"
cp QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift "$TMP/screen.bak"
cp QiReaderLite/Features/Reader/Chaiyue/ReaderChangeSourceSheet.swift "$TMP/sheet.bak"
cp QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift "$TMP/adapter.bak"
restore() {
  cp "$TMP/shim.bak" LegadoEngine/Sources/ChaiyueReader/Shims/AppLayerSheets.swift
  cp "$TMP/screen.bak" QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift
  cp "$TMP/sheet.bak" QiReaderLite/Features/Reader/Chaiyue/ReaderChangeSourceSheet.swift
  cp "$TMP/adapter.bak" QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

node_gate() { node test/reader-change-source.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：阅读器内换源 ==="
echo "▶ [①] 基线"
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：面板退回空实现"
mpatch LegadoEngine/Sources/ChaiyueReader/Shims/AppLayerSheets.swift 'if let build = ReaderAIAction.changeSource {' 'if false, let build = ReaderAIAction.changeSource { // mutated' || ok 1 "变异 A 找不到目标"
if node_gate; then ok 1 "变异 A 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：宿主不注册钩子"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift 'ReaderAIAction.changeSource = { [weak host] chaiyueBook, onChanged in' '// mutated: 不注册钩子' || ok 1 "变异 B 找不到目标"
if node_gate; then ok 1 "变异 B 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：ReaderContainer 不换 identity"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift '.id(launch.id)' '// mutated: 不换 identity' || ok 1 "变异 C 找不到目标"
if node_gate; then ok 1 "变异 C 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：app.reader 换新书不跟着换"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift 'newValue.id != launch?.id' 'false // mutated: 不跟新书' || ok 1 "变异 D 找不到目标"
if node_gate; then ok 1 "变异 D 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：换源成功不落库"
mpatch QiReaderLite/Features/Reader/Chaiyue/ReaderChangeSourceSheet.swift 'item.book = newBook' '// mutated: 不换书' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：不先取目录"
mpatch QiReaderLite/Features/Reader/Chaiyue/ReaderChangeSourceSheet.swift 'SourceService.shared.tocDetailed(' 'SourceService.shared.mutatedToc(' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：适配层丢源名（qiBook 里那个赋值）"
# ⚠️ 别拿 book.tocUrl = b.tocUrl 当靶子：正向转换 book(_ b: Book…) 里也有一处同款 ⇒ replace(…,1) 会改错地方
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderAdapter.swift 'book.sourceName = b.originName' '// mutated: 丢源名' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 复原后必须恢复绿"
if node_gate; then ok 0 "复原后门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
