#!/usr/bin/env bash
# ============================================================
# ===== 变异测试：搜索页玻璃 UI 的门禁必须抓得住「改回去」 =====
#
# 跑法：bash test/mutation-search-page-glass-ui.sh
#
# 四个变异 = 四种「把这次重做改回去」：
#   ① 搜索框的玻璃又带上 Material（⇒ 打断输入法组合，打字会断）
#   ② 结果又用 List（⇒ 玻璃卡片被行背景压住）
#   ③ 书源选择又退回裸图标（⇒ 跟别的页不像）
#   ④ 搜索框又出现两处（⇒ 打字时 TextField 被销毁重建 ⇒ 键盘被关、字被清空）
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/search-page-glass-ui.test.js"
FILE="QiReaderLite/Features/Search/SearchView.swift"

TMP="$(mktemp -d)"
cp "$FILE" "$TMP/view.bak"
restore() { cp "$TMP/view.bak" "$FILE"; }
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

echo "=== 变异测试：搜索页玻璃 UI ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Features/Search/SearchView.swift"
s = open(p, encoding="utf-8").read()
old = "glassCapsule(noMaterial: true)"
assert old in s, "没找到 noMaterial 玻璃"
open(p, "w", encoding="utf-8").write(s.replace(old, "glassCapsule()", 1))
print("     （搜索框的玻璃又带上 Material ⇒ 打断输入法组合）")
PY
echo "▶ [②] 变异 A：搜索框玻璃又带 Material"
run_mutation "变异 A" "「搜索框的玻璃必须 noMaterial」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "QiReaderLite/Features/Search/SearchView.swift"
s = open(p, encoding="utf-8").read()
old = "LazyVStack(spacing: 12)"
assert old in s, "没找到 LazyVStack"
open(p, "w", encoding="utf-8").write(s.replace(old, "List(spacing: 12)", 1))
print("     （结果又用 List ⇒ 玻璃卡片被行背景压住）")
PY
echo "▶ [③] 变异 B：结果又用 List"
run_mutation "变异 B" "「结果必须用 LazyVStack」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Features/Search/SearchView.swift"
s = open(p, encoding="utf-8").read()
old = "Text(currentSourceName)"
assert old in s, "没找到书源名文本"
new = "Image(systemName: \"line.3.horizontal.decrease.circle\")"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （书源选择又退回裸图标）")
PY
echo "▶ [④] 变异 C：书源选择退回裸图标"
run_mutation "变异 C" "「书源选择必须带文字」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "QiReaderLite/Features/Search/SearchView.swift"
s = open(p, encoding="utf-8").read()
old = "    private var sourceCapsule: some View {"
assert old in s, "没找到 sourceCapsule"
new = old + "\n        TextField(\"又来一个\", text: .constant(\"\"))"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （又出现第二个 TextField ⇒ 打字时会被销毁重建）")
PY
echo "▶ [⑤] 变异 D：又多一个 TextField"
run_mutation "变异 D" "「搜索框只渲染一处」" "$TMP/mD.py"

echo "▶ [⑥] 复原后必须恢复绿"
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
