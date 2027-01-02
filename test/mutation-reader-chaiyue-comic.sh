#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：漫画分流门禁必须抓得住「把手动选择改回去」**（2026-12-03）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-reader-chaiyue-comic.sh
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把这次修复改回去」的方式**：
#   ① 「自动」档不再跟站方判定走       ⇒ 手动选择形同虚设
#   ② 详情页不读手动选择               ⇒ 用户选了也没用
#   ③ 三段控件退化成一段               ⇒ 选择器没了
#   ④ 把选择偷偷落盘                   ⇒ 违反用户选的「只本次」
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/reader-chaiyue-comic.test.js"
DETAIL="QiReaderLite/Features/BookDetail/BookDetailView.swift"
MODE="QiReaderLite/Core/ReadModeChoice.swift"

TMP="$(mktemp -d)"
cp "$DETAIL" "$TMP/detail.bak"
cp "$MODE" "$TMP/mode.bak"
restore() { cp "$TMP/detail.bak" "$DETAIL"; cp "$TMP/mode.bak" "$MODE"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本文件
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; return; }
  if node "$GATE" > "$TMP/out.txt" 2>&1; then
    ok 1 "⭐⭐⭐ **$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  else
    ok 0 "⭐ $1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$TMP/out.txt" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：漫画分流门禁必须抓得住「把手动选择改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Core/ReadModeChoice.swift"
s = open(p, encoding="utf-8").read()
old = "if detectedVideo { return .video }"
assert old in s, "没找到 auto 档（视频分支）"
open(p, "w", encoding="utf-8").write(s.replace(old, "if detectedVideo { return .text }", 1))
print("     （「自动」档不再跟站方判定走 ⇒ 手动选择形同虚设）")
PY
echo "▶ [②] 变异 A：「自动」档不再跟站方判定走"
run_mutation "变异 A" "「自动」＝跟站方判定走" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "QiReaderLite/Features/BookDetail/BookDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "readMode.effective(detectedVideo: detectedIsVideo, detectedComic: detectedIsComic,\n                           detectedAudio: detectedIsAudio)"
assert old in s, "没找到 effective 调用"
open(p, "w", encoding="utf-8").write(s.replace(old, "detectedIsComic ? ReadForm.comic : .text", 1))
print("     （详情页不读手动选择 ⇒ 用户选了也没用）")
PY
echo "▶ [③] 变异 B：详情页不读手动选择"
run_mutation "变异 B" "「手动选择必须盖过站方判定」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Features/BookDetail/BookDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "ForEach(ReadModeChoice.allCases, id: \\.self)"
assert old in s, "没找到三段控件"
new = "ForEach([ReadModeChoice.auto], id: \\.self)"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （三段控件退化成一段 ⇒ 选择器没了）")
PY
echo "▶ [④] 变异 C：三段控件退化成一段"
run_mutation "变异 C" "「三档都必须能选」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "QiReaderLite/Features/BookDetail/BookDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "            readMode = mode"
assert old in s, "没找到选择赋值"
new = "            UserDefaults.standard.set(mode.rawValue, forKey: \"qr.readMode\")\n            readMode = mode"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （把选择偷偷落盘 ⇒ 违反用户选的「只本次」）")
PY
echo "▶ [⑤] 变异 D：把选择偷偷落盘"
run_mutation "变异 D" "「只本次，不许落盘」" "$TMP/mD.py"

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
