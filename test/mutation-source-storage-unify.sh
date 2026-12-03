#!/usr/bin/env bash
# ============ 变异测试：存储统一门禁必须抓得住「把修复改回去」 ===========
# 跑法：bash test/mutation-source-storage-unify.sh
# ① setSourceVarItem 改回整份写回 ② 保守合并不再对凭据键让位
# ③ 老键不迁移 ④ 键序不再稳定 ⑤ clear 不清每项一键
set -uo pipefail
cd "$(dirname "$0")/.."

GATE=test/source-storage-unify.test.js
VARS=QiReaderLite/Core/SourceVariables.swift
MERGE=QiReaderLite/Core/SourceStateMerge.swift

TMP=$(mktemp -d)
BAK=$TMP/backup; mkdir -p $BAK
cp $VARS $BAK/vars.swift
cp $MERGE $BAK/merge.swift
restore() { cp $BAK/vars.swift $VARS; cp $BAK/merge.swift $MERGE; }
trap 'restore; rm -rf $TMP' EXIT

pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }

run_mutation() {
  python3 $3 || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then
    ok 1 "$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）"
  else
    ok 0 "$1 后门禁红了 ⇒ $2 被钉住"
    grep -E '✗' $TMP/out.txt | head -3 | sed 's/^/     /'
  fi
  restore
}

echo '=== 变异测试：存储统一门禁必须抓得住「把修复改回去」 ==='
echo '▶ [①] 基线（未变异）'
if node $GATE > $TMP/base.txt 2>&1; then
  ok 0 '基线：门禁通过'
else
  ok 1 '基线：门禁本来就不绿'
  tail -30 $TMP/base.txt | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > $TMP/mA.py <<'PY'
p = 'QiReaderLite/Core/SourceVariables.swift'
s = open(p, encoding='utf-8').read()
old = '        setItemValue(value, name: name, for: sourceUrl)'
assert old in s, 'anchor A'
new = '        var m = SourceStateMerge.mergeVarItem(map: varsMap(for: sourceUrl), name: name, value: value)' + chr(10) + '        setVars(varsJSON(m), for: sourceUrl)'
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
print('     (改回整份写回)')
PY
echo '▶ [②] 变异 A：setSourceVarItem 改回整份写回'
run_mutation '变异 A' '每项一键' $TMP/mA.py

cat > $TMP/mB.py <<'PY'
p = 'QiReaderLite/Core/SourceVariables.swift'
s = open(p, encoding='utf-8').read()
old = '        setItemValue(value, name: name, for: sourceUrl)'
assert old in s, 'anchor B'
open(p, 'w', encoding='utf-8').write(s.replace(old, '        // (变异: 不写这一项)', 1))
print('     (单项根本不写)')
PY
echo '▶ [③] 变异 B：单项根本不写'
run_mutation '变异 B' '单项必须真写进去' $TMP/mB.py

cat > $TMP/mC.py <<'PY'
p = 'QiReaderLite/Core/SourceVariables.swift'
s = open(p, encoding='utf-8').read()
old = '            for (k, v) in map where !v.isEmpty {'
assert old in s, 'anchor C'
new = '            for (k, v) in [String: String]() where !v.isEmpty {'
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
print('     (老键不拆项)')
PY
echo '▶ [④] 变异 C：老键不迁移'
run_mutation '变异 C' '自动迁移' $TMP/mC.py

cat > $TMP/mD.py <<'PY'
p = 'QiReaderLite/Core/SourceVariables.swift'
s = open(p, encoding='utf-8').read()
old = '        let ordered = m.keys.sorted().reduce(into: [String: String]()) { acc, k in acc[k] = m[k]! }'
assert old in s, 'anchor D'
open(p, 'w', encoding='utf-8').write(s.replace(old, '        let ordered = m', 1))
print('     (键序不再稳定)')
PY
echo '▶ [⑤] 变异 D：键序不再稳定'
run_mutation '变异 D' '键序稳定' $TMP/mD.py

cat > $TMP/mE.py <<'PY'
p = 'QiReaderLite/Core/SourceVariables.swift'
s = open(p, encoding='utf-8').read()
old = '        clearVars(for: sourceUrl)                            // ⭐⭐⭐ 每项一键（2026-12-03）⭐⭐⭐'
assert old in s, 'anchor E'
open(p, 'w', encoding='utf-8').write(s.replace(old, '        // (变异: 不清每项一键)', 1))
print('     (clear 不清每项一键)')
PY
echo '▶ [⑥] 变异 E：clear 不清每项一键'
run_mutation '变异 E' 'clear 要清干净' $TMP/mE.py

echo '▶ [⑦] 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then
  ok 0 '复原后门禁恢复绿'
else
  ok 1 '复原后门禁仍红'
  tail -30 $TMP/after.txt | sed 's/^/     /'
fi

echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0