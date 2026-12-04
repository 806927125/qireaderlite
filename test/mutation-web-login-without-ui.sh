#!/usr/bin/env bash
# 变异测试：无表单网页登录门禁必须抓得住「把修复改回去」（2026-12-04）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/web-login-without-ui.test.js
RS=LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift
BE=QiReaderLite/Core/LegadoEngineBackend.swift
SH=QiReaderLite/Features/Sources/SourceLoginSheet.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $RS $BAK/rs; cp $BE $BAK/be; cp $SH $BAK/sh
restore() { cp $BAK/rs $RS; cp $BAK/be $BE; cp $BAK/sh $SH; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：无表单网页登录门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Engine/RuleSession.swift'
s=open(p,encoding='utf-8').read()
old=r'''        let js = loginJs + "\nif(typeof login=='function'){login.apply(this);}"'''
assert old in s, 'anchor a'
new=r'''        let js = loginJs + "\nif(typeof login=='function'){login.apply(this);}else{throw('Function login not implements!!!')}"'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (宽松版改回「没有 login() 就抛」)')
PY
echo '▶ 变异 A：宽松版改回抛错'
run_mutation '变异 A' '宽松版' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='QiReaderLite/Core/LegadoEngineBackend.swift'
s=open(p,encoding='utf-8').read()
old='                try await web.runLoginScript()'
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'                try await web.login(formData: [:])',1))
print('     (loginRun 改回 login(formData:) ⇒ 空表单直接 return)')
PY
echo '▶ 变异 B：loginRun 改回 login(formData:)'
run_mutation '变异 B' 'loginRun' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/Features/Sources/SourceLoginSheet.swift'
s=open(p,encoding='utf-8').read()
old='''                            chaiyueAction(title: "打开登录网页", icon: "safari",
                                          prominent: true, disabled: busy) {
                                self.openWebLogin()
                            }
'''
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (面板上去掉「打开登录网页」按钮)')
PY
echo '▶ 变异 C：去掉「打开登录网页」按钮'
run_mutation '变异 C' '按钮' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='QiReaderLite/Features/Sources/SourceLoginSheet.swift'
s=open(p,encoding='utf-8').read()
old='''        if fields.isEmpty, hasWebLogin {
            openWebLogin()
            return
        }
'''
assert old in s, 'anchor d'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (主「登录」空表单时不转网页登录)')
PY
echo '▶ 变异 D：主登录不转网页登录'
run_mutation '变异 D' 'submit转' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='QiReaderLite/Features/Sources/SourceLoginSheet.swift'
s=open(p,encoding='utf-8').read()
old='                await ChaiyueBrowserOverlayBridge.prepareCookies(url: url, environment: ChaiyueRuntime.environment)'
assert old in s, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,'                _ = url',1))
print('     (开浏览器前不推 cookie ⇒ 登录态回不来)')
PY
echo '▶ 变异 E：不推 cookie'
run_mutation '变异 E' 'cookie' $TMP/e.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
