#!/usr/bin/env bash
# 变异测试：cookie 落盘门禁必须抓得住「把真凶修复改回去」（2026-12-17）
# ⚠️ 会真的改源码 ⇒ 跑之前先 commit；跑完自动复原
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/cookie-jar-persistence.test.js
HK=QiReaderLite/Core/HostKit.swift
AP=QiReaderLite/Core/AppPaths.swift
BR=QiReaderLite/Features/Browser/BrowserSheet.swift
VS=QiReaderLite/Features/Sources/SourceVariablesSheet.swift
LS=QiReaderLite/Features/Sources/SourceLoginSheet.swift
APP=QiReaderLite/App/QiReaderLiteApp.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
for f in "$HK" "$AP" "$BR" "$VS" "$LS" "$APP"; do cp "$f" "$BAK/$(basename "$f")"; done
restore() { for f in "$HK" "$AP" "$BR" "$VS" "$LS" "$APP"; do cp "$BAK/$(basename "$f")" "$f"; done; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：cookie 落盘门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='QiReaderLite/App/QiReaderLiteApp.swift'
s=open(p,encoding='utf-8').read()
old='        CookieJar.restore()'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'        // CookieJar.restore() 被删',1))
print('     (App.init 不再回灌 cookie ⇒ 重启又掉登录)')
PY
echo '▶ 变异 A：删掉启动回灌'
run_mutation '变异 A' '删启动回灌' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='QiReaderLite/Features/Browser/BrowserSheet.swift'
s=open(p,encoding='utf-8').read()
old='        CookieJar.persist()\n        return (parts.joined(separator: "; "), names)'
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'        return (parts.joined(separator: "; "), names)',1))
print('     (浏览器同步 cookie 后不落盘 ⇒ 会话 cookie 重启丢)')
PY
echo '▶ 变异 B：浏览器写罐后不落盘'
run_mutation '变异 B' '浏览器不落盘' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/Core/HostKit.swift'
s=open(p,encoding='utf-8').read()
old='                                            for: u, mainDocumentURL: nil)\n        persist()'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'                                            for: u, mainDocumentURL: nil)',1))
print('     (CookieJar.set 写罐后不落盘)')
PY
echo '▶ 变异 C：CookieJar.set 不落盘'
run_mutation '变异 C' 'set不落盘' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='QiReaderLite/Core/HostKit.swift'
s=open(p,encoding='utf-8').read()
# 删掉 restore 里的过期跳过（复活死 cookie）—— 只改第二处（restore 那处）
old='            guard let c = HTTPCookie(properties: props) else { continue }\n            if let exp = c.expiresDate, exp <= now { continue }'
assert old in s, 'anchor d'
open(p,'w',encoding='utf-8').write(s.replace(old,'            guard let c = HTTPCookie(properties: props) else { continue }',1))
print('     (restore 不再跳过已过期 cookie ⇒ 死 cookie 复活)')
PY
echo '▶ 变异 D：restore 复活死 cookie'
run_mutation '变异 D' 'restore复活死cookie' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='QiReaderLite/Core/AppPaths.swift'
s=open(p,encoding='utf-8').read()
old='    static var cookieJarFile: URL { documents.appendingPathComponent("cookie_jar.plist") }'
assert old in s, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,'    // cookieJarFile 被删',1))
print('     (AppPaths 没有落盘路径)')
PY
echo '▶ 变异 E：删掉落盘路径'
run_mutation '变异 E' '删落盘路径' $TMP/e.py

cat > $TMP/f.py <<'PY'
p='QiReaderLite/Features/Sources/SourceLoginSheet.swift'
s=open(p,encoding='utf-8').read()
old='            HTTPCookieStorage.shared.setCookie(c)\n            CookieJar.persist()'
assert old in s, 'anchor f'
open(p,'w',encoding='utf-8').write(s.replace(old,'            HTTPCookieStorage.shared.setCookie(c)',1))
print('     (登录面板写番茄 cookie 后不落盘)')
PY
echo '▶ 变异 F：登录面板写罐不落盘'
run_mutation '变异 F' '登录面板不落盘' $TMP/f.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0