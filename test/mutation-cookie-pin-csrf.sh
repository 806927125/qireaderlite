#!/usr/bin/env bash
# 变异测试：cookie 钉住门禁必须抓得住「把真凶修复改回去」（2026-12-17）
# ⚠️ 会真的改源码 ⇒ 跑之前先 commit；跑完自动复原
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/cookie-pin-csrf.test.js
CS=LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift
JO=LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift
WB=LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $CS $BAK/cs; cp $JO $BAK/jo; cp $WB $BAK/wb
restore() { cp $BAK/cs $CS; cp $BAK/jo $JO; cp $BAK/wb $WB; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：cookie 钉住门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift'
s=open(p,encoding='utf-8').read()
old='        store.set(cookie.isBlank ? nil : cookie, forKey: pinnedKey(url))'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (setCookie 不再写钉住表)')
PY
echo '▶ 变异 A：setCookie 删钉住'
run_mutation '变异 A' 'setCookie删钉住' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift'
s=open(p,encoding='utf-8').read()
old='''        let pinned = store.string(forKey: pinnedKey(url)) ?? ""
        if !pinned.isBlank {
            merged = Self.merge(merged, Self.cookieToMap(pinned))
        }
'''
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (replaceCookie 不再读钉住表 ⇒ 后台合并又能覆盖站方值)')
PY
echo '▶ 变异 B：replaceCookie 删钉住覆盖'
run_mutation '变异 B' 'replaceCookie删钉住' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift'
s=open(p,encoding='utf-8').read()
old='            merged = Self.merge(merged, Self.cookieToMap(pinned))'
assert old in s, 'anchor c'
new='            merged = Self.merge(Self.cookieToMap(pinned), merged)'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (钉住合并顺序反转 ⇒ 新值反而覆盖钉住值)')
PY
echo '▶ 变异 C：钉住合并顺序反转'
run_mutation '变异 C' '顺序反转' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/JS/JSObjects.swift'
s=open(p,encoding='utf-8').read()
old='store.replaceCookieBySource(url: url, cookie: JSRuntime.stringArgument(cookie) ?? "")'
assert old in s, 'anchor d'
new='store.replaceCookie(url: url, cookie: JSRuntime.stringArgument(cookie) ?? "")'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (JS cookie.replaceCookie 退回普通合并 ⇒ 显式写不再钉住)')
PY
echo '▶ 变异 D：JS replaceCookie 退回普通合并'
run_mutation '变异 D' 'JS退回普通合并' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift'
s=open(p,encoding='utf-8').read()
old='''        store.set(nil, forKey: pinnedKey(url))
        store.set(nil, forKey: Self.pinnedPrefix + url)
'''
assert old in s, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (removeCookie 不清钉住表 ⇒ 退出登录清不干净)')
PY
echo '▶ 变异 E：removeCookie 不清钉住'
run_mutation '变异 E' 'removeCookie不清钉住' $TMP/e.py

cat > $TMP/f.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Engine/WebBook.swift'
s=open(p,encoding='utf-8').read()
old='let stamp = environment.loginStamp(source.bookSourceUrl) + "\\u{2}ck2\\u{2}"'
assert old in s, 'anchor f'
new='let stamp = environment.loginStamp(source.bookSourceUrl) + "\\u{2}"'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (exploreKinds stamp 去掉版本盐 ⇒ 升级后不重跑发现页 JS)')
PY
echo '▶ 变异 F：stamp 去版本盐'
run_mutation '变异 F' 'stamp去盐' $TMP/f.py

cat > $TMP/g.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Storage/CookieStore.swift'
s=open(p,encoding='utf-8').read()
old='        store.set(Self.mapToCookie(merged), forKey: domainKey(url))\n    }\n\n    /// 站方 JS `cookie.replaceCookie`'
assert old in s, 'anchor g'
new='        setCookie(url: url, cookie: Self.mapToCookie(merged))\n    }\n\n    /// 站方 JS `cookie.replaceCookie`'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (replaceCookie 内部转调 setCookie ⇒ 后台写误钉住)')
PY
echo '▶ 变异 G：replaceCookie 转调 setCookie'
run_mutation '变异 G' '后台写误钉住' $TMP/g.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0