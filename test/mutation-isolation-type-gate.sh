#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **变异测试：隔离类型门禁必须抓得住「隔离被静默擦除」**（2026-11-29）⭐⭐⭐⭐⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-isolation-type-gate.sh
#
# ⚠️⚠️⚠️ **为什么要有这个** ⭐⭐⭐⭐⭐
#   真机 build335：「点开始阅读」闪退。
#   · 上一版门禁（钉「闭包体写法」）**被真机证伪** ⇒ 门禁钉错了东西 ⇒ 门禁再绿也没用 ⭐⭐⭐
#   · 这一版门禁钉的是「**隔离必须由类型承载**」，并用 **Swift 编译器当裁判** ⭐⭐⭐
#   ⇒ 但**门禁若没牙齿，改回去就等于没修** ⇒ 必须证明它能红 ⭐⭐⭐
#
# ⭐⭐⭐ **每个变异都对应一种「把 build335 的坑改回来」的方式**：
#   ① 参数类型退回 nonisolated   ⇒ 编译器插 assumeIsolated 桥接 thunk ⇒ 后台线程炸
#   ② 槽位类型退回 nonisolated   ⇒ 赋值处再插一次擦除
#   ③ 去掉主线程跳转             ⇒ 后台队列直调 @MainActor 闭包
#   ④ 闭包里套 `Task { @MainActor in }` ⇒ Swift 6.2 继承 executor ⇒ 仍在后台队列
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/isolation-type-gate.test.js"
VOICE="LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift"

TMP="$(mktemp -d)"
cp "$VOICE" "$TMP/voice.bak"
restore() { cp "$TMP/voice.bak" "$VOICE"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

echo "=== 变异测试：隔离类型门禁必须抓得住「隔离被静默擦除」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -25 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

echo "▶ [②] 变异 A：observe 参数类型退回 nonisolated @Sendable（= build335 的形态）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift"
s = open(p, encoding="utf-8").read()
old = "func observe(_ observer: @escaping @MainActor @Sendable (Snapshot) -> Void) {"
new = "func observe(_ observer: @escaping @Sendable (Snapshot) -> Void) {"
assert old in s, "没找到 observe 的参数声明（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new))
print("     （参数类型已退回 nonisolated）")
PY
if node "$GATE" > "$TMP/mutA.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「隔离必须由类型承载」被钉住"
  grep -E "✗" "$TMP/mutA.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [③] 变异 B：观察者槽位类型退回 nonisolated @Sendable"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift"
s = open(p, encoding="utf-8").read()
old = "private var observer: (@MainActor @Sendable (Snapshot) -> Void)?"
new = "private var observer: (@Sendable (Snapshot) -> Void)?"
assert old in s, "没找到观察者槽位声明（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new))
print("     （槽位类型已退回 nonisolated）")
PY
if node "$GATE" > "$TMP/mutB.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「槽位也要承载隔离」被钉住"
  grep -E "✗" "$TMP/mutB.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [④] 变异 C：notify 里去掉主线程跳转（后台队列直调 @MainActor 闭包）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift"
s = open(p, encoding="utf-8").read()
old = "        DispatchQueue.main.async { observer(snapshot) }"
new = "        observer(snapshot)"
assert old in s, "没找到 notify 的主线程跳转（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new))
print("     （已去掉主线程跳转）")
PY
if node "$GATE" > "$TMP/mutC.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「调用点必须切主线程」被钉住"
  grep -E "✗" "$TMP/mutC.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑤] 变异 D：闭包里套 Task { @MainActor in }（Swift 6.2 会继承 executor）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/LocalVoiceStore.swift"
s = open(p, encoding="utf-8").read()
old = "            self.apply(snapshot)"
new = "            Task { @MainActor in self.apply(snapshot) }"
assert old in s, "没找到 init 里的 apply 调用（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new))
print("     （已套上 Task { @MainActor in }）")
PY
if node "$GATE" > "$TMP/mutD.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「不许用 Task { @MainActor in }」被钉住"
  grep -E "✗" "$TMP/mutD.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑥] 复原后必须恢复绿"
restore
if node "$GATE" > "$TMP/after.txt" 2>&1; then
  ok 0 "复原后门禁恢复绿"
else
  ok 1 "复原后门禁仍红 ⇒ 变异没复原干净"
  tail -25 "$TMP/after.txt" | sed 's/^/     /'
fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
