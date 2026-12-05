#!/usr/bin/env bash
# 变异测试：规则分段 trim 门禁（2026-12-05 · 漫画源「目录只有一章」的根因）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/rule-segment-trim.test.js
EV=LegadoEngine/Sources/ChaiyueEngine/Rule/AnalyzeByJSoup.swift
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
echo '=== 变异测试：规则分段 trim（|| 分隔的空格会粘在属性名上）==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Rule/AnalyzeByJSoup.swift'
s=open(p,encoding='utf-8').read()
old='                temp = resultList(part.trimmedControl)'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'                temp = resultList(part)',1))
print('     (part 不 trim 了 ⇒ 末段属性名带尾空格 ⇒ 属性查不到 ⇒ 整条规则落空)')
PY
echo '▶ 变异 A：getStringList 的 part 不 trim'
run_mutation '变异 A' 'part trim' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Rule/AnalyzeByJSoup.swift'
s=open(p,encoding='utf-8').read()
old='''        let rules = RuleSplitter.split(RuleSplitter.trimLeading(rule), separators: ["@"])
            .parts.map { $0.trimmedControl }'''
assert old in s, 'anchor b'
new='''        let rules = RuleSplitter.split(RuleSplitter.trimLeading(rule), separators: ["@"]).parts'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (resultList 的段不 trim 了 ⇒ 末段属性名带尾空格)')
PY
echo '▶ 变异 B：resultList 的段不 trim'
run_mutation '变异 B' '段 trim' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='LegadoEngine/Sources/ChaiyueEngine/Rule/AnalyzeByJSoup.swift'
s=open(p,encoding='utf-8').read()
old='                    let last = String(part[part.index(after: at)...]).trimmedControl'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'                    let last = String(part[part.index(after: at)...])',1))
print('     (@CSS: 分支的属性名不 trim 了)')
PY
echo '▶ 变异 C：@CSS: 分支的属性名不 trim'
run_mutation '变异 C' 'CSS 分支 trim' $TMP/c.py

echo
echo "通过 $pass / 失败 $fail"
