#!/usr/bin/env bash
# 变异测试：java.util 容器门禁必须抓得住「把垫片改回去」（2026-12-04）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/java-util-collections.test.js
JP=LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $JP $BAK/jp
restore() { cp $BAK/jp $JP; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：java.util 容器门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -25 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift'
s=open(p,encoding='utf-8').read()
old='            ArrayList: JArrayList, LinkedList: JArrayList, Vector: JArrayList,'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'            LinkedList: JArrayList, Vector: JArrayList,',1))
print('     (java.util 里去掉 ArrayList ⇒ 回到真机那条报错)')
PY
echo '▶ 变异 A：去掉 ArrayList'
run_mutation '变异 A' 'ArrayList' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift'
s=open(p,encoding='utf-8').read()
old="        __juOwn(a, 'clear', function () { a.length = 0; });"
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,"        __juOwn(a, 'clear', function () {});",1))
print('     (clear 不再清空)')
PY
echo '▶ 变异 B：clear 失效'
run_mutation '变异 B' 'clear' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift'
s=open(p,encoding='utf-8').read()
old="          util: __juProxy('java.util', {"
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'          util: ({',1))
print('     (java.util 不再套未知类兜底)')
PY
echo '▶ 变异 C：去掉未知类兜底'
run_mutation '变异 C' '兜底' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift'
s=open(p,encoding='utf-8').read()
old='          construct: function () { __juWarn(at); return inst; },'
assert old in s, 'anchor d'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (桩不再可 new ⇒ 站方那句又炸)')
PY
echo '▶ 变异 D：桩不可 new'
run_mutation '变异 D' '可new' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/JS/JSPrelude.swift'
s=open(p,encoding='utf-8').read()
old="        m('add', function (v) { if (a.indexOf(v) >= 0) return false; a.push(v); return true; });"
assert old in s, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,"        m('add', function (v) { a.push(v); return true; });",1))
print('     (HashSet 不再去重)')
PY
echo '▶ 变异 E：HashSet 不去重'
run_mutation '变异 E' '去重' $TMP/e.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -25 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
