#!/usr/bin/env bash
# 变异测试：cookie 写回门禁必须抓得住「把真凶修复改回去」（2026-12-04）
# ⚠️ 会真的改源码 ⇒ 跑之前先 commit；跑完自动复原
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/cookie-jar-writeback.test.js
AU=LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift
RS=LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $AU $BAK/au; cp $RS $BAK/rs
restore() { cp $BAK/au $AU; cp $BAK/rs $RS; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：cookie 写回门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift'
s=open(p,encoding='utf-8').read()
old='        guard !response.setCookies.isEmpty else { return }'
assert old in s, 'anchor a'
new='        guard session.source.enabledCookieJar, !response.setCookies.isEmpty else { return }'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (AnalyzeUrl 写回重新加上 enabledCookieJar 这道门)')
PY
echo '▶ 变异 A：AnalyzeUrl 写回重新加门'
run_mutation '变异 A' 'AnalyzeUrl加门' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift'
s=open(p,encoding='utf-8').read()
old='        if !res.setCookies.isEmpty {'
assert old in s, 'anchor b'
new='        if !res.setCookies.isEmpty && source.enabledCookieJar {'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (RuleSession 写回重新加上 enabledCookieJar 这道门)')
PY
echo '▶ 变异 B：RuleSession 写回重新加门'
run_mutation '变异 B' 'RuleSession加门' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Network/AnalyzeUrl.swift'
s=open(p,encoding='utf-8').read()
old='        session.env.cookies.replaceCookie(url: domain, cookie: response.setCookies.joined(separator: "; "))'
assert old in s, 'anchor c'
new='        _ = response.setCookies'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (AnalyzeUrl 不再写回 cookie)')
PY
echo '▶ 变异 C：AnalyzeUrl 删掉写回'
run_mutation '变异 C' 'AnalyzeUrl删写回' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift'
s=open(p,encoding='utf-8').read()
old='            env.cookies.replaceCookie(url: url, cookie: res.setCookies.joined(separator: "; "))'
assert old in s, 'anchor d'
new='            _ = res.setCookies'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (RuleSession 不再写回 cookie)')
PY
echo '▶ 变异 D：RuleSession 删掉写回'
run_mutation '变异 D' 'RuleSession删写回' $TMP/d.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
