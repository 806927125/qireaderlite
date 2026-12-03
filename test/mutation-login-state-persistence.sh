#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **变异测试：登录态持久化门禁必须抓得住「把修复改回去」**（2026-12-01）⭐⭐⭐⭐⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-login-state-persistence.sh
#
# ⚠️⚠️ **每个变异都对应一种「把修复改回去」**（都真发生过）：
#   ① 写穿改回**整份覆盖**   ⇒ 并发的旧快照吃掉新登录态 ⇒「概率性丢失」回来了 ⭐⭐⭐
#   ② 合并规则改成**采纳引擎** ⇒ 旧快照照样覆盖 ⇒ 现象没修好 ⭐⭐⭐
#   ③ 合并规则改成**保守过头**（连站方新增的键都不采纳）⇒ 登录/解锁态写不进去 ⭐⭐⭐
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/login-state-persistence.test.js"
RUNTIME="QiReaderLite/Core/ChaiyueRuntime.swift"
MERGE="QiReaderLite/Core/SourceStateMerge.swift"

TMP="$(mktemp -d)"
FILES=("$RUNTIME" "$MERGE")
# ⚠️⭐⭐⭐ **凡是被变异改过的文件都必须进这个名单**（2026-12-01 实锤踩坑两次：漏一个 ⇒ 变异后没还原 ⇒ 后面全乱）⭐⭐⭐
FILES+=("QiReaderLite/Core/SourceVariables.swift")
for f in "${FILES[@]}"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  for f in "${FILES[@]}"; do cp "$TMP/$(basename "$f").bak" "$f"; done
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本文件
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; return; }
  if node "$GATE" > "$TMP/out.txt" 2>&1; then
    ok 1 "⭐⭐⭐ **$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  else
    ok 0 "⭐ $1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$TMP/out.txt" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：登录态持久化门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Core/ChaiyueRuntime.swift"
s = open(p, encoding="utf-8").read()
old = "            SourceVariables.mergeLoginInfoJSON(value ?? \"\", for: sourceKey)"
new = "            SourceVariables.setLoginInfoJSON(value ?? \"\", for: sourceKey)"
assert old in s, "没找到 mergeLoginInfoJSON 调用"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （登录信息写穿改回整份覆盖 ⇒ 并发旧快照会吃掉登录态）")
PY
echo "▶ [②] 变异 A：登录信息写穿改回整份覆盖"
run_mutation "变异 A" "「写穿必须按键级合并」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "QiReaderLite/Core/ChaiyueRuntime.swift"
s = open(p, encoding="utf-8").read()
old = "            SourceVariables.mergeStationVariable(value ?? \"\", for: sourceKey)"
new = "            SourceVariables.setVariable(value ?? \"\", for: sourceKey)"
assert old in s, "没找到 mergeStationVariable 调用"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （站方变量写穿改回整份覆盖）")
PY
echo "▶ [③] 变异 B：站方变量写穿改回整份覆盖"
run_mutation "变异 B" "「写穿必须按键级合并」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Core/SourceStateMerge.swift"
s = open(p, encoding="utf-8").read()
old = """            if let cur = local[k] {
                if cur == v { continue }        // 同值 ⇒ 不动
                continue                       // 两边都非空且不同 ⇒ **保留本地**（★核心）
            }"""
new = """            if let cur = local[k] {
                if cur == v { continue }        // 同值 ⇒ 不动
                out[k] = v                      // ★ 变异：改成采纳引擎（旧快照照样覆盖）
                continue
            }"""
assert old in s, "没找到合并规则的「保留本地」"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （合并规则改成采纳引擎 ⇒ 旧快照照样吃掉新登录态）")
PY
echo "▶ [④] 变异 C：合并规则改成【采纳引擎】（★ 只有行为级真跑才抓得到）"
run_mutation "变异 C" "「旧快照必须吃不掉新登录态」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "QiReaderLite/Core/SourceStateMerge.swift"
s = open(p, encoding="utf-8").read()
old = """            out[k] = v                         // 本地没有 ⇒ 采纳"""
new = """            continue                           // ★ 变异：连站方新增的键都不采纳"""
assert old in s, "没找到「本地没有 ⇒ 采纳」"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （站方新增的键也不采纳 ⇒ 登录/解锁态写不进去）")
PY
echo "▶ [⑤] 变异 D：站方新增的键也不采纳（保守过头）"
run_mutation "变异 D" "「站方新增的键必须被采纳」" "$TMP/mD.py"

cat > "$TMP/mN.py" <<'PY'
p = "QiReaderLite/Core/SourceVariables.swift"
s = open(p, encoding="utf-8").read()
old = """            guard SourceStateMerge.varsWriteAcceptable(incoming: v, limit: maxVarsLength) else {
                NSLog("[vars] 拒绝存超长变量项"""
new = """            guard SourceStateMerge.varsWriteAcceptable(incoming: v, limit: maxVarsLength) else {
                UserDefaults.standard.set("", forKey: itemVarsPrefix + sourceUrl + "." + name)
                NSLog("[vars] 拒绝存超长变量项"""
assert old in s, "没找到书源变量的超长分支"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （超长又改成清空 ⇒ 令牌/口令会被清掉）")
PY
echo "▶ [⑦] 变异 N：超长又改成【清空】（★ 真机实证过的错）"
run_mutation "变异 N" "「超长只拒收，原值保留」" "$TMP/mN.py"

cat > "$TMP/mO.py" <<'PY'
p = "QiReaderLite/Core/SourceVariables.swift"
lines = open(p, encoding="utf-8").read().splitlines(keepends=True)
out = [l for l in lines if "varsLock.lock()" not in l and "defer { varsLock.unlock() }" not in l]
assert len(out) < len(lines), "no varsLock.lock()"
open(p, "w", encoding="utf-8").write("".join(out))
print("     (lock removed)")
PY
echo "▶ [⑧] 变异 O：单项写入不加锁（读-改-写竞态）"
run_mutation "变异 O" "「单项写入必须原子」" "$TMP/mO.py"

cat > "$TMP/mP.py" <<'PY'
p = "QiReaderLite/Core/SourceVariables.swift"
lines = open(p, encoding="utf-8").read().splitlines(keepends=True)
out = []
for l in lines:
    if "return SourceStateMerge.mergeVarsPreservingUser(userJSON: vars(for: sourceUrl)," in l:
        out.append("        let merged = mergeVars(userJSON: vars(for: sourceUrl), defaults: defaultVars(for: sourceUrl))\n")
        out.append("        return String(merged.prefix(Self.maxVarsLength))\n")
    elif "defaults: defaultVars(for: sourceUrl)," in l or "limit: Self.maxVarsLength)" in l:
        continue
    else:
        out.append(l)
assert any("String(merged.prefix" in l for l in out), "替换失败"
open(p, "w", encoding="utf-8").write("".join(out))
print("     (merged 又改回按字符串截断)")
PY
echo "▶ [⑨] 变异 P：变量合并改回按字符串截断（★ 概率性丢失的真正来源）"
run_mutation "变异 P" "「变量合并必须先保用户变量」" "$TMP/mP.py"

echo "▶ [⑥] 复原后必须恢复绿"
restore
if node "$GATE" > "$TMP/after.txt" 2>&1; then
  ok 0 "复原后门禁恢复绿"
else
  ok 1 "复原后门禁仍红 ⇒ 变异没复原干净"
  tail -30 "$TMP/after.txt" | sed 's/^/     /'
fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
