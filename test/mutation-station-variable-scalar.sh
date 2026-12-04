#!/usr/bin/env bash
# 变异测试：站方变量标量门禁必须抓得住「把修复改回去」（2026-12-04）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/station-variable-scalar.test.js
SV=QiReaderLite/Core/SourceVariables.swift
SM=QiReaderLite/Core/SourceStateMerge.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $SV $BAK/sv; cp $SM $BAK/sm
restore() { cp $BAK/sv $SV; cp $BAK/sm $SM; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -3 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：站方变量标量门禁 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -25 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='QiReaderLite/Core/SourceVariables.swift'
s=open(p,encoding='utf-8').read()
old='            let incomingIsBlank = value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'            let incomingIsBlank = SourceStateMerge.decodeStringMap(value).isEmpty',1))
print('     (判空改回「能不能解成 map」⇒ 标量 token 又会被清掉)')
PY
echo '▶ 变异 A：判空改回 decodeStringMap'
run_mutation '变异 A' '判空' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='QiReaderLite/Core/SourceVariables.swift'
s=open(p,encoding='utf-8').read()
old='''            } else {
                // 标量（token 串）/ 非 map ⇒ 原样整份写
                setVariable(value, for: sourceUrl, origin: .station)
            }'''
assert old in s, 'anchor b'
new='''            } else {
                // 标量（token 串）/ 非 map ⇒ 原样整份写
                setVariable("", for: sourceUrl, origin: .station)
            }'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (标量分支改成清空)')
PY
echo '▶ 变异 B：标量分支清空'
run_mutation '变异 B' '标量写' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/Core/SourceVariables.swift'
s=open(p,encoding='utf-8').read()
old='''            if incomingIsBlank {
                // 站方真的清空了这一格 ⇒ 照旧清空
                setVariable("", for: sourceUrl, origin: .station)'''
assert old in s, 'anchor c'
new='''            if incomingIsBlank {
                // 站方真的清空了这一格 ⇒ 照旧清空
                setVariable(value, for: sourceUrl, origin: .station)'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (站方 logout 不再生效)')
PY
echo '▶ 变异 C：空白分支不clear'
run_mutation '变异 C' '清空' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='QiReaderLite/Core/SourceStateMerge.swift'
s=open(p,encoding='utf-8').read()
old='''    static func mergeMapPreservingLocal(local: [String: String],
                                        incoming: [String: String]) -> [String: String] {
        incoming
    }'''
assert old in s, 'anchor d'
new='''    static func mergeMapPreservingLocal(local: [String: String],
                                        incoming: [String: String]) -> [String: String] {
        var out = local
        for (k, v) in incoming where local[k] == nil { out[k] = v }
        return out
    }'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (map 合并改回「本地赢」)')
PY
echo '▶ 变异 D：map 改回本地赢'
run_mutation '变异 D' 'map写穿' $TMP/d.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -25 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
