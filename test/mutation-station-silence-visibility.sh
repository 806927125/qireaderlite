#!/usr/bin/env bash
# 变异测试：站方静默门禁必须抓得住「把修复改回去」（2026-12-04）
# ⚠️ 会真的改源码 ⇒ 跑完自动复原
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/station-silence-visibility.test.js
RS=LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift
AU=LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift
AD=QiReaderLite/Core/ChaiyueKindsAdapter.swift
BE=QiReaderLite/Core/LegadoEngineBackend.swift
SV=QiReaderLite/Core/SourceService.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $RS $BAK/rs; cp $AU $BAK/au; cp $AD $BAK/ad; cp $BE $BAK/be; cp $SV $BAK/sv
restore() { cp $BAK/rs $RS; cp $BAK/au $AU; cp $BAK/ad $AD; cp $BAK/be $BE; cp $BAK/sv $SV; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：站方静默门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift'
s=open(p,encoding='utf-8').read()
old=r'                    env.log(source.key, "ajax(\(url)) HTTP \(res.status)（第\(attempt)次）：\(head)")'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'                    _ = head',1))
print('     (非 2xx 不再记日志)')
PY
echo '▶ 变异 A：非 2xx 不记日志'
run_mutation '变异 A' '非2xx日志' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift'
s=open(p,encoding='utf-8').read()
old='        let maxAttempts = 2'
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'        let maxAttempts = 1',1))
print('     (不再重试)')
PY
echo '▶ 变异 B：不再重试'
run_mutation '变异 B' '重试' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/Core/ChaiyueKindsAdapter.swift'
s=open(p,encoding='utf-8').read()
old='                    out.titles.append(title)'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'                    _ = title',1))
print('     (适配层不留站方原话)')
PY
echo '▶ 变异 C：适配层不留站方原话'
run_mutation '变异 C' 'titles' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='QiReaderLite/Core/LegadoEngineBackend.swift'
s=open(p,encoding='utf-8').read()
old=', "__titles": norm.titles'
assert old in s, 'anchor d'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (后端不往上传 __titles)')
PY
echo '▶ 变异 D：后端不传 __titles'
run_mutation '变异 D' '__titles' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='QiReaderLite/Core/SourceService.swift'
s=open(p,encoding='utf-8').read()
old=r'（站方正常是几十上百个 ⇒ 说明站方的分类没出来）\(stationWords)\(hint)'
assert old in s, 'anchor e'
new=r'（站方正常是几十上百个 ⇒ 说明站方的分类没出来）\(hint)'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (提示里不摆站方原话)')
PY
echo '▶ 变异 E：提示里不摆站方原话'
run_mutation '变异 E' '站方原话' $TMP/e.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
