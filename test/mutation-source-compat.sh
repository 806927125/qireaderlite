#!/usr/bin/env bash
# ============================================================
# 变异测试：适配规则库（热更新）门禁必须抓得住「把修复改回去」
#
#   ① 删掉 pre 里的 Build 垫片（OS.Build 改名）
#   ② 把 post 挪到 pre（jsLib 自带的旧 okhttpPost 会盖掉覆盖层）
#   ③ JSRuntime 不再执行 post
#   ④ RuleSession 不检查 compat 指纹（热更新后还复用旧 JSContext）
#   ⑤ App 启动不再自动检查规则库
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/source-compat.test.js"
JSON="sources/qireaderlite-compat.json"
JSR="LegadoEngine/Sources/ChaiyueEngine/JS/JSRuntime.swift"
RS="LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift"
APP="QiReaderLite/App/QiReaderLiteApp.swift"

TMP="$(mktemp -d)"
for f in "$JSON" "$JSR" "$RS" "$APP"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  for f in "$JSON" "$JSR" "$RS" "$APP"; do cp "$TMP/$(basename "$f").bak" "$f"; done
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

echo "=== 变异测试：适配规则库门禁 ==="
echo "▶ [①] 基线"
if node "$GATE" > "$TMP/base.txt" 2>&1; then ok 0 "基线：门禁通过"; else
  ok 1 "基线：门禁本来就不绿"; tail -30 "$TMP/base.txt" | sed 's/^/     /'; echo "通过 $pass / 失败 $fail"; exit 1
fi

echo "▶ [②] 变异 A：pre 里 Build 垫片改名"
python3 - <<'PY'
p = "sources/qireaderlite-compat.json"
s = open(p, encoding="utf-8").read()
n = s.count("OS.Build")
assert n > 0, "没找到 OS.Build（变异与规则库不同步）"
open(p, "w", encoding="utf-8").write(s.replace("OS.Build", "OS.MutBuild"))
print("     （OS.Build → OS.MutBuild）")
PY
if node "$GATE" > "$TMP/mutA.txt" 2>&1; then ok 1 "变异 A 后门禁还是绿的 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后门禁红了"; grep -E "✗" "$TMP/mutA.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：post 挪进 pre（jsLib 自己会重新定义 okhttpPost）"
python3 - <<'PY'
import json
p = "sources/qireaderlite-compat.json"
d = json.load(open(p, encoding="utf-8"))
e = d["sources"][0]
e["pre"] = e["pre"] + "\n" + e["post"]
e["post"] = ""
open(p, "w", encoding="utf-8").write(json.dumps(d, ensure_ascii=False) + "\n")
print("     （post → pre 尾部）")
PY
if node "$GATE" > "$TMP/mutB.txt" 2>&1; then ok 1 "变异 B 后门禁还是绿的 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后门禁红了"; grep -E "✗" "$TMP/mutB.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：JSRuntime 不执行 post"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JSRuntime.swift"
s = open(p, encoding="utf-8").read()
old = 'applyCompat(compatPost, tag: "post")'
assert old in s, "没找到 applyCompat(compatPost)"
open(p, "w", encoding="utf-8").write(s.replace(old, '// mutated: no post', 1))
PY
if node "$GATE" > "$TMP/mutC.txt" 2>&1; then ok 1 "变异 C 后门禁还是绿的 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后门禁红了"; grep -E "✗" "$TMP/mutC.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：RuleSession 不检查 compat 指纹"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift"
s = open(p, encoding="utf-8").read()
old = "        if let runtime, !runtime.matchesCompat(env.compatScripts(forURL: descriptor.key, name: descriptor.name)) { self.runtime = nil }\n"
assert old in s, "没找到 matchesCompat 那一行"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
PY
if node "$GATE" > "$TMP/mutD.txt" 2>&1; then ok 1 "变异 D 后门禁还是绿的 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后门禁红了"; grep -E "✗" "$TMP/mutD.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：启动不自动检查规则库"
python3 - <<'PY'
p = "QiReaderLite/App/QiReaderLiteApp.swift"
s = open(p, encoding="utf-8").read()
old = "await SourceCompatCenter.shared.refreshIfDue()"
assert old in s, "没找到 refreshIfDue 调用"
open(p, "w", encoding="utf-8").write(s.replace(old, "// mutated: no auto check", 1))
PY
if node "$GATE" > "$TMP/mutE.txt" 2>&1; then ok 1 "变异 E 后门禁还是绿的 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后门禁红了"; grep -E "✗" "$TMP/mutE.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 复原后必须恢复绿"
restore
if node "$GATE" > "$TMP/after.txt" 2>&1; then ok 0 "复原后门禁恢复绿"; else ok 1 "复原后门禁仍红"; tail -20 "$TMP/after.txt" | sed 's/^/     /'; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
