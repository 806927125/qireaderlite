#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐⭐⭐ **变异测试：凭据落源变量门禁必须抓得住「把修复改回去」**（2026-12-03）⭐⭐⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-credential-vault.sh
#
# ⭐⭐⭐⭐⭐⭐⭐ **每个变异都对应一种「把修复改回去」的方式**：
#   ① 落点键写死回 `token`        ⇒ 只有 UAA 能用（★ 用户反馈的故障态）
#   ② map 形态整份塞进源变量      ⇒ 污染线路表
#   ③ 覆盖站方自己写的值           ⇒ 把站方的令牌冲掉
#   ④ 什么键都算凭据              ⇒ 把「已登录标志」也写坏
#   ⑤ 退回「只落标量形态」        ⇒ map 形态的源又走不到 ⇒ 掉登录
#   ⑥ 登录信息不落源变量          ⇒ 走 loginInfo 的源又掉登录
#   ⑦ 算了但不落盘                ⇒ 看着改了、其实没写进去
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/credential-vault.test.js"
VARS="QiReaderLite/Core/SourceVariables.swift"
VAULT="QiReaderLite/Core/CredentialVault.swift"
SERVICE="QiReaderLite/Core/SourceService.swift"

TMP="$(mktemp -d)"
BAK="$TMP/backup"; mkdir -p "$BAK"
cp "$VARS" "$BAK/vars.swift"
cp "$VAULT" "$BAK/vault.swift"
cp "$SERVICE" "$BAK/service.swift"
restore() {
  cp "$BAK/vars.swift" "$VARS"
  cp "$BAK/vault.swift" "$VAULT"
  cp "$BAK/service.swift" "$SERVICE"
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

echo "=== 变异测试：凭据落源变量门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Core/CredentialVault.swift"
s = open(p, encoding="utf-8").read()
old = "        let keys = credentialKeys(inJsLib: jsLib)\n        return keys.isEmpty ? [\"token\"] : keys"
assert old in s, "没找到 targetKeys"
new = "        return [\"token\"]   // （变异：落点键写死回 token）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （落点键写死回 token ⇒ 只有 UAA 能用）")
PY
echo "▶ [②] 变异 A：落点键写死回 token"
run_mutation "变异 A" "「落点键必须按站方实际读的键」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "QiReaderLite/Core/CredentialVault.swift"
s = open(p, encoding="utf-8").read()
old = "        let map = SourceStateMerge.decodeStringMap(text)\n        if map.isEmpty {"
assert old in s, "没找到 map 判定"
new = "        let map: [String: String] = [:]   // （变异：map 也整份当凭据）\n        if map.isEmpty {"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （map 形态整份塞进源变量 ⇒ 污染线路表）")
PY
echo "▶ [③] 变异 B：map 形态整份塞进源变量"
run_mutation "变异 B" "「map 形态只许挑凭据项」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Core/CredentialVault.swift"
s = open(p, encoding="utf-8").read()
old = "            if let cur = existing[k], !cur.isEmpty, cur != v { continue }\n            out[k] = v"
assert old in s, "没找到不覆盖的守卫"
new = "            out[k] = v   // （变异：不看站方自己写过没有）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （覆盖站方自己写的值 ⇒ 把站方的令牌冲掉）")
PY
echo "▶ [④] 变异 C：覆盖站方自己写的值"
run_mutation "变异 C" "「站方自己写的值优先」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "QiReaderLite/Core/CredentialVault.swift"
s = open(p, encoding="utf-8").read()
old = "    static func looksLikeCredentialKey(_ key: String) -> Bool {\n        SourceStateMerge.looksLikeCredentialKey(key)"
assert old in s, "没找到凭据键判定"
new = "    static func looksLikeCredentialKey(_ key: String) -> Bool {\n        if true { return true }   // （变异：什么键都算凭据）\n        SourceStateMerge.looksLikeCredentialKey(key)"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （什么键都算凭据 ⇒ 连「已登录标志」也写坏）")
PY
echo "▶ [⑤] 变异 D：什么键都算凭据"
run_mutation "变异 D" "「标志位不许当凭据」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
p = "QiReaderLite/Core/SourceVariables.swift"
s = open(p, encoding="utf-8").read()
old = "            mirrorCredentialToVars(current, for: sourceUrl, jsLib: jsLib)"
assert old in s, "没找到自愈那行"
new = "            if !isMapStyleVariable(current) { mirrorCredentialToVars(current, for: sourceUrl, jsLib: jsLib) }   // （变异：只落标量）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （退回「只落标量形态」⇒ map 形态的源又走不到）")
PY
echo "▶ [⑥] 变异 E：退回「只落标量形态」"
run_mutation "变异 E" "「每种形态都要落」" "$TMP/mE.py"

cat > "$TMP/mF.py" <<'PY'
p = "QiReaderLite/Core/SourceService.swift"
s = open(p, encoding="utf-8").read()
old = "                SourceVariables.mirrorLoginInfoCredentials(l, for: source.bookSourceUrl, jsLib: source.jsLib)\n"
assert old in s, "没找到登录信息落源变量那行"
open(p, "w", encoding="utf-8").write(s.replace(old, ""))
print("     （登录信息不落源变量 ⇒ 走 loginInfo 的源又掉登录）")
PY
echo "▶ [⑦] 变异 F：登录信息不落源变量"
run_mutation "变异 F" "「登录信息也要落」" "$TMP/mF.py"

cat > "$TMP/mG.py" <<'PY'
p = "QiReaderLite/Core/SourceVariables.swift"
s = open(p, encoding="utf-8").read()
old = "        for (k, v) in entries { setItemValue(v, name: k, for: sourceUrl) }"
assert old in s, "没找到落盘那行"
new = "        // （变异：算了但不落盘）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （算了但不落盘 ⇒ 看着改了、其实没写进源变量）")
PY
echo "▶ [⑧] 变异 G：算了但不落盘"
run_mutation "变异 G" "「必须真的写进源变量」" "$TMP/mG.py"

echo "▶ [⑨] 复原后必须恢复绿"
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
