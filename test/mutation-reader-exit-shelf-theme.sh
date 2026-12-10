#!/usr/bin/env bash
# ============================================================
# ===== 变异测试：引擎改名 / 日夜动画 / 退出加书架 的门禁必须抓得住「改回去」 =====
#
# 跑法：bash test/mutation-reader-exit-shelf-theme.sh
#
# 三个变异 = 三种「把这次需求改回去」：
#   ① 引擎名又出现别的引擎的名字
#   ② 日夜动画又拿窗口的 trait 当 before ⇒ 一个方向又没动画
#   ③ 退出时不问「是否加入书架」了
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/reader-exit-shelf-theme.test.js"
BACKEND="QiReaderLite/Core/EngineBackend.swift"
APPEARANCE="LegadoEngine/Sources/ChaiyueReader/Shims/AppearanceStore.swift"
SCREEN="QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift"

TMP="$(mktemp -d)"
cp "$BACKEND" "$TMP/backend.bak"
cp "$APPEARANCE" "$TMP/appearance.bak"
cp "$SCREEN" "$TMP/screen.bak"
# ⚠️ 备份列表必须覆盖【每一个会被变异改到的文件】（漏一个 ⇒ 变异留在源码里）
restore() { cp "$TMP/backend.bak" "$BACKEND"; cp "$TMP/appearance.bak" "$APPEARANCE"; cp "$TMP/screen.bak" "$SCREEN"; }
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

echo "=== 变异测试：引擎改名 / 日夜动画 / 退出加书架 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Core/EngineBackend.swift"
s = open(p, encoding="utf-8").read()
old = 'case legado = "流光引擎"'
assert old in s, "没找到引擎显示名"
new = 'case legado = "柴阅 Chaiyue（Legado 语义）"'
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （引擎名又出现别的引擎 ⇒ 用户看到的是柴阅）")
PY
echo "▶ [②] 变异 A：引擎名又变回柴阅"
run_mutation "变异 A" "「引擎名统一叫流光引擎」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Shims/AppearanceStore.swift"
s = open(p, encoding="utf-8").read()
old = "let before = Self.readerStyle(oldMode)"
assert old in s, "没找到 before 判定"
new = "let before = window.traitCollection.userInterfaceStyle"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （又拿窗口的 trait 当 before ⇒ 窗口不变 ⇒ 一个方向又没动画）")
PY
echo "▶ [③] 变异 B：before 又拿窗口的 trait"
run_mutation "变异 B" "「日夜切换两个方向都要有动画」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Features/Reader/Chaiyue/ChaiyueReaderScreen.swift"
s = open(p, encoding="utf-8").read()
old = '.alert("加入书架", isPresented: $pendingAddToShelf)'
assert old in s, "没找到退出弹窗"
open(p, "w", encoding="utf-8").write(s.replace(old, ".alert(\"提示\", isPresented: $pendingAddToShelf)", 1))
print("     （退出时不问「是否加入书架」了）")
PY
echo "▶ [④] 变异 C：退出不弹「加入书架」"
run_mutation "变异 C" "「退出阅读要弹是否加入书架」" "$TMP/mC.py"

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
