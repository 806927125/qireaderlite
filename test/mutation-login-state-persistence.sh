#!/usr/bin/env bash
# 变异测试：登录态门禁必须抓得住「把修复改回去」（2026-12-03 · 柴阅语义版）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/login-state-persistence.test.js
SVC=QiReaderLite/Core/SourceService.swift
MERGE=QiReaderLite/Core/SourceStateMerge.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $SVC $BAK/svc; cp $MERGE $BAK/merge
restore() { cp $BAK/svc $SVC; cp $BAK/merge $MERGE; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -2 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：登录态门禁（柴阅语义）==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='QiReaderLite/Core/SourceService.swift'
s=open(p,encoding='utf-8').read()
old='        if Self.serializedOps.contains(op) {'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'        if false {',1))
print('     (登录 op 不再串行)')
PY
echo '▶ 变异 A：登录 op 不再串行'
run_mutation '变异 A' '串行' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='QiReaderLite/Core/SourceStateMerge.swift'
s=open(p,encoding='utf-8').read()
old='''                                        incoming: [String: String]) -> [String: String] {
        incoming
    }'''
assert old in s, 'anchor b'
new='''                                        incoming: [String: String]) -> [String: String] {
        var out = local
        for (k, v) in incoming where local[k] == nil { out[k] = v }
        return out
    }'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (合并改回「本地赢」)')
PY
echo '▶ 变异 B：合并改回本地赢'
run_mutation '变异 B' '整份写穿' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/Core/SourceService.swift'
s=open(p,encoding='utf-8').read()
old='        let raw = try await LoginOpQueue.shared.run {'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'        let raw = try await Task.detached {',1))
print('     (login 不走队列)')
PY
echo '▶ 变异 C：login 不走队列'
run_mutation '变异 C' 'login排队' $TMP/c.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0