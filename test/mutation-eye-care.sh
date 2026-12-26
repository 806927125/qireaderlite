#!/usr/bin/env bash
# ============================================================
# 变异测试：用眼提醒（build 1037）
#
#   ① 间隔不夹值（1 分也能设）   ② 关掉开关也提醒
#   ③ 差 1 秒也提醒（边界写错）  ④ 不记锚点（每次都说没到）
#   ⑤ 阅读器里没有循环判（node 门禁）⑥ 切后台不重新起算  ⑦ 设置页没开关
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/EyeCare.swift "$TMP/eye.bak"
cp QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift "$TMP/screen.bak"
cp QiReaderLite/Features/Settings/SettingsScreens.swift "$TMP/settings.bak"
restore() {
  cp "$TMP/eye.bak" QiReaderLite/Core/EyeCare.swift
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
  cp test/eye-care-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/EyeCare.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/eye-care.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：用眼提醒 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：间隔不夹值"
mpatch QiReaderLite/Core/EyeCare.swift 'return min(120, max(5, minutes))' 'return minutes // mutated: 不夹' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：关掉开关也提醒"
mpatch QiReaderLite/Core/EyeCare.swift 'guard enabled else { return false }' '// mutated: 不看开关' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：边界写错（> 而不是 >=）"
mpatch QiReaderLite/Core/EyeCare.swift 'return now - anchor >= minutes * 60' 'return now - anchor > minutes * 60' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：不记锚点"
mpatch QiReaderLite/Core/EyeCare.swift 'defaults.set(now, forKey: anchorKey)' '// mutated: 不写锚点' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：阅读器里没有循环判"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift 'EyeCare.due(now: now, anchor: EyeCare.anchor(),' 'false /* mutated */ && EyeCare.due(now: now, anchor: EyeCare.anchor(),' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：切后台不重新起算"
mpatch QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift '.onChange(of: scenePhase) { _, _ in' '.onChange(of: 0) { _, _ in // mutated' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：设置页没开关"
mpatch QiReaderLite/Features/Settings/SettingsScreens.swift 'title: "用眼提醒"' 'title: "护眼提醒" // mutated' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
