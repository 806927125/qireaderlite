#!/usr/bin/env bash
# ============================================================
# ===== 变异测试：漫客栈图片带 Cookie 的门禁必须抓得住「改回去」 =====
#
# 跑法：bash test/mutation-novelhub-mkz-image-cookie.sh
#
# 三个变异 = 三种「把这次修复改回去」：
#   ① 干脆不带 Cookie        ⇒ 付费章的图照样被图床拒
#   ② 给所有平台的图都带     ⇒ 跨站串 Cookie（站方自己的血泪教训）
#   ③ 没登录也带（空 Cookie）⇒ 反而可能招站方重置会话
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/novelhub-mkz-image-cookie.test.js"
SRC="docs/NovelHub聚合小说-七猫修复版.json"

TMP="$(mktemp -d)"
cp "$SRC" "$TMP/src.bak"
restore() { cp "$TMP/src.bak" "$SRC"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本文件
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; return; }
  if node "$GATE" > "$TMP/out.txt" 2>&1; then
    ok 1 "**$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  else
    ok 0 "$1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$TMP/out.txt" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：漫客栈图片带 Cookie 的门禁必须抓得住「改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
import json
p = "docs/NovelHub聚合小说-七猫修复版.json"
d = json.load(open(p, encoding="utf-8"))
rule = d["ruleContent"]["content"]
mark = "__nhOut = __nhOut.replace("
assert mark in rule, "没找到替换逻辑"
d["ruleContent"]["content"] = rule.replace(mark, "__nhOut = __nhOut; /*", 1)
open(p, "w", encoding="utf-8").write(json.dumps(d, ensure_ascii=False, indent=2))
print("     （干脆不带 Cookie ⇒ 付费章的图照样被图床拒）")
PY
echo "▶ [②] 变异 A：干脆不带 Cookie"
run_mutation "变异 A" "「mkz 的图要带 LOGINSIGN」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
import json
p = "docs/NovelHub聚合小说-七猫修复版.json"
d = json.load(open(p, encoding="utf-8"))
rule = d["ruleContent"]["content"]
old = 'if (u.indexOf("mkzcdn.com") < 0) { return m; }'
assert old in rule, "没找到 mkz 判定"
d["ruleContent"]["content"] = rule.replace(old, "", 1)
open(p, "w", encoding="utf-8").write(json.dumps(d, ensure_ascii=False, indent=2))
print("     （给所有平台的图都带 ⇒ 跨站串 Cookie）")
PY
echo "▶ [③] 变异 B：给所有平台的图都带"
run_mutation "变异 B" "「别的平台的图不许带」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
import json
p = "docs/NovelHub聚合小说-七猫修复版.json"
d = json.load(open(p, encoding="utf-8"))
rule = d["ruleContent"]["content"]
old = 'if (__mgckImg !== "" && __mgckImg !== "null" && __mgckImg !== "undefined") {'
assert old in rule, "没找到登录判定"
new = 'if (true) {'
d["ruleContent"]["content"] = rule.replace(old, new, 1)
open(p, "w", encoding="utf-8").write(json.dumps(d, ensure_ascii=False, indent=2))
print("     （没登录也带 ⇒ 发空 Cookie 反而可能招站方重置）")
PY
echo "▶ [④] 变异 C：没登录也带"
run_mutation "变异 C" "「没登录不许带 LOGINSIGN」" "$TMP/mC.py"

echo "▶ [⑤] 复原后必须恢复绿"
restore
if node "$GATE" > "$TMP/after.txt" 2>&1; then
  ok 0 "复原后门禁恢复绿"
else
  ok 1 "复原后门禁仍红 ⇒ 变异没复原干净"
  tail -30 "$TMP/after.txt" | sed 's/^/     /'
fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
