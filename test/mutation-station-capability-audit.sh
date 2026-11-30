#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **变异测试：站方能力体检门禁必须抓得住「把能力改坏」**（2026-11-30）⭐⭐⭐⭐⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-station-capability-audit.sh
#
# ⚠️⚠️⚠️ **为什么必须有这个** ⭐⭐⭐⭐⭐
#   这道门禁的前身（扫老引擎 JS）自 build331 起就**崩在 ENOENT**，而且**没注册进总门禁**
#   ⇒ ⇒ **半年没人发现它已经死了** ⭐⭐⭐⭐⭐
#   ⇒ ⇒ 这类「门禁自己烂掉」的故障，**只有变异对照能提前暴露**：它证明「门禁还活着且有牙齿」
#      （而不是「门禁红着」—— 没人看红不红）⭐⭐⭐⭐⭐
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把能力改坏」的方式**：
#   ① 宿主少处理一个 Slot case ⇒ 映射不完备 ⇒ 解锁态存不下来 ⇒ 发现页 0 分类（build297–302 的坑）
#   ② 映射层把「切最后一个下划线」改成「切第一个」⇒ 源 URL 含下划线时切错槽
#   ③ 引擎删掉一个站方在用的 API ⇒ 出现【未登记缺口】⇒ 对账必须红
#   ④ 映射层的 deadline 前缀不剥 ⇒ 轻阅槽里存进带前缀的串 ⇒ UI 读出来带垃圾
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/station-capability-audit.test.js"
RUNTIME="QiReaderLite/Core/ChaiyueRuntime.swift"
MAPPING="LegadoEngine/Sources/ChaiyueEngine/Compat/ChaiyueStoreMapping.swift"
BRIDGE="LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift"

TMP="$(mktemp -d)"
for f in "$RUNTIME" "$MAPPING" "$BRIDGE"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  cp "$TMP/$(basename "$RUNTIME").bak" "$RUNTIME"
  cp "$TMP/$(basename "$MAPPING").bak" "$MAPPING"
  cp "$TMP/$(basename "$BRIDGE").bak" "$BRIDGE"
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

echo "=== 变异测试：站方能力体检门禁必须抓得住「把能力改坏」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

echo "▶ [②] 变异 A：宿主 readSlot 少处理一个 Slot case（映射不完备）"
python3 - <<'PY'
p = "QiReaderLite/Core/ChaiyueRuntime.swift"
s = open(p, encoding="utf-8").read()
old = """        case .loginHeader(let sourceKey):
            let v = SourceVariables.loginHeader(for: sourceKey)
            return v.isEmpty ? nil : v
"""
assert old in s, "没找到 readSlot 的 loginHeader 分支（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （已删掉 readSlot 的 .loginHeader 分支）")
PY
if node "$GATE" > "$TMP/mutA.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「宿主映射完备性」被钉住"
  grep -E "✗" "$TMP/mutA.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [③] 变异 B：映射层把「切最后一个下划线」改成「切第一个」（源 URL 含下划线时切错槽）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Compat/ChaiyueStoreMapping.swift"
s = open(p, encoding="utf-8").read()
old = 'guard let sep = rest.lastIndex(of: "_") else {'
new = 'guard let sep = rest.firstIndex(of: "_") else {'
assert old in s, "没找到 lastIndex（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （已改成 firstIndex）")
PY
if node "$GATE" > "$TMP/mutB.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「切分规则」被行为级探针钉住"
  grep -E "✗|BAD" "$TMP/mutB.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [④] 变异 C：引擎删掉一个站方在用的 API（java.digestHex）⇒ 应出现未登记缺口"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift"
s = open(p, encoding="utf-8").read()
old = 'd("digestHex")'
new = 'd("digestHex__mutated")'
assert old in s, "没找到 digestHex 注册（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （java.digestHex 已不再暴露）")
PY
if node "$GATE" > "$TMP/mutC.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「能力面缺口必须登记」被钉住"
  grep -E "✗|未登记" "$TMP/mutC.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑤] 变异 D：映射层不剥 deadline 前缀（轻阅槽里会存进带前缀的串）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/Compat/ChaiyueStoreMapping.swift"
s = open(p, encoding="utf-8").read()
# ⚠️ 必须【能编译】的变异 ⇒ 才证明是【行为级探针】抓的，而不是编译器兜的 ⭐⭐⭐
old = 'return String(raw[raw.index(after: sep)...])'
new = 'return String(raw[raw.startIndex...])'
assert old in s, "没找到 stripDeadlinePrefix 的前缀剥除（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （已不剥前缀）")
PY
if node "$GATE" > "$TMP/mutD.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「deadline 前缀」被行为级探针钉住"
  grep -E "✗|BAD" "$TMP/mutD.txt" | head -3 | sed 's/^/     /'
fi
restore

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
