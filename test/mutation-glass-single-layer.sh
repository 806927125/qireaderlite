#!/usr/bin/env bash
# 变异测试：顶栏单层玻璃 + 筛选胶囊原样 门禁（2026-12-04）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/glass-single-layer.test.js
EV=QiReaderLite/Features/Explore/ExploreView.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $EV $BAK/ev
restore() { cp $BAK/ev $EV; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -3 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：顶栏单层玻璃 / 筛选胶囊原样 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='QiReaderLite/Features/Explore/ExploreView.swift'
s=open(p,encoding='utf-8').read()
old='    }\n\n    var body: some View {'
assert old in s, 'anchor a'
new='        .liquidGlass(cornerRadius: 999)\n    }\n\n    var body: some View {'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (又给顶栏叠上我们自己的玻璃 ⇒ 变双层)')
PY
echo '▶ 变异 A：顶栏去掉 sharedBackgroundVisibility'
run_mutation '变异 A' 'toolbar系统玻璃' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='QiReaderLite/Features/Explore/ExploreView.swift'
s=open(p,encoding='utf-8').read()
old='        return Menu {\n'
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'        return Button {\n',1))
print('     (筛选胶囊又被改成 Button ⇒ 用户明确不让改)')
PY
echo '▶ 变异 B：筛选胶囊改成 Button'
run_mutation '变异 B' '筛选原样' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/Features/Explore/ExploreView.swift'
s=open(p,encoding='utf-8').read()
old='            .glassCapsule()\n'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (筛选胶囊的玻璃被删)')
PY
echo '▶ 变异 C：删掉筛选胶囊的玻璃'
run_mutation '变异 C' '胶囊玻璃' $TMP/c.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
