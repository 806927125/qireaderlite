#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐⭐⭐⭐⭐ **变异测试：阅读器启动隔离门禁必须抓得住「把坑改回来」**（2026-11-30）⭐⭐⭐⭐⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-reader-startup-isolation.sh
#
# ⚠️⚠️⚠️ **为什么要有这个** ⭐⭐⭐⭐⭐
#   真机 build335：「点开始阅读」闪退 ⇒ 上一版门禁钉「闭包体写法」被真机**证伪** ⭐⭐⭐
#   ⇒ 门禁若没牙齿，改回去就等于没修 ⇒ **必须证明它能红** ⭐⭐⭐
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把 build335 的坑改回来」的方式**：
#   ① 把 `LocalVoiceStore()` 放回 AppModel 的默认参数 ⇒ 语音包又回到「点开始阅读」的启动链上
#   ② 把 voiceStore 改回存储属性 ⇒ 又变成「构造即建」
#   ③ 去掉 SystemVoiceEngine 的 nonisolated ⇒ 后台队列上调它 ⇒ 隔离擦除 ⇒ 后台线程炸
#   ④ 去掉 PCMCollector 的 nonisolated ⇒ 系统回调线程上调它 ⇒ 隔离擦除 ⇒ 后台线程炸
#   ⑤ 给一个没登记的文件加后台回调 ⇒ 绕过登记制 ⇒ 门禁必须红
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/reader-startup-isolation.test.js"
APPMODEL="LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift"
LOCALVOICE="LegadoEngine/Sources/ChaiyueReader/LocalVoice.swift"
EXTRA="LegadoEngine/Sources/ChaiyueReader/Shims/Support/DesignIcons.swift"

TMP="$(mktemp -d)"
cp "$APPMODEL" "$TMP/appmodel.bak"
cp "$LOCALVOICE" "$TMP/localvoice.bak"
cp "$EXTRA" "$TMP/designicons.bak"
restore() {
  cp "$TMP/appmodel.bak" "$APPMODEL"
  cp "$TMP/localvoice.bak" "$LOCALVOICE"
  cp "$TMP/designicons.bak" "$EXTRA"
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

echo "=== 变异测试：阅读器启动隔离门禁必须抓得住「把坑改回来」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -25 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

echo "▶ [②] 变异 A：把 LocalVoiceStore() 放回 AppModel 的默认参数（语音包又回到启动链上）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift"
s = open(p, encoding="utf-8").read()
old = "                voices: VoiceCatalog = VoiceCatalog(),\n"
new = "                voices: VoiceCatalog = VoiceCatalog(),\n                voiceStore: LocalVoiceStore = LocalVoiceStore(),\n"
assert old in s, "没找到 voices 默认参数（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （默认参数已放回 LocalVoiceStore()）")
PY
if node "$GATE" > "$TMP/mutA.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「语音包子系统不许挂在启动链上」被钉住"
  grep -E "✗" "$TMP/mutA.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [③] 变异 B：把 voiceStore 改回存储属性（构造即建）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Shims/AppModel.swift"
s = open(p, encoding="utf-8").read()
old = """    @ObservationIgnored private var _voiceStore: LocalVoiceStore?
    var voiceStore: LocalVoiceStore {
        if let _voiceStore { return _voiceStore }
        let made = LocalVoiceStore()
        _voiceStore = made
        return made
    }"""
new = """    let voiceStore: LocalVoiceStore = LocalVoiceStore()"""
assert old in s, "没找到 voiceStore 的懒加载实现（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （已改回存储属性）")
PY
if node "$GATE" > "$TMP/mutB.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「voiceStore 必须是懒加载」被钉住"
  grep -E "✗" "$TMP/mutB.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [④] 变异 C：去掉 SystemVoiceEngine 的 nonisolated（后台队列上调它 ⇒ 擦除）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/LocalVoice.swift"
s = open(p, encoding="utf-8").read()
old = "nonisolated final class SystemVoiceEngine: @unchecked Sendable {"
new = "final class SystemVoiceEngine: @unchecked Sendable {"
assert old in s, "没找到 SystemVoiceEngine 的声明（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （nonisolated 已去掉）")
PY
if node "$GATE" > "$TMP/mutC.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「后台线程上被调的类型不许带 @MainActor」被钉住"
  grep -E "✗" "$TMP/mutC.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑤] 变异 D：去掉 PCMCollector 的类级 nonisolated（系统回调线程上调它 ⇒ 擦除）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/LocalVoice.swift"
s = open(p, encoding="utf-8").read()
old = "nonisolated private final class PCMCollector: @unchecked Sendable {"
new = "private final class PCMCollector: @unchecked Sendable {"
assert old in s, "没找到 PCMCollector 的声明（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （PCMCollector 的类级 nonisolated 已去掉）")
PY
if node "$GATE" > "$TMP/mutD.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「系统回调线程上的类型不许带 @MainActor」被钉住"
  grep -E "✗" "$TMP/mutD.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑥] 变异 E：给没登记的文件加一个后台回调（绕过登记制）"
python3 - <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Shims/Support/DesignIcons.swift"
s = open(p, encoding="utf-8").read()
s = s + "\n\n// 变异用：偷偷加一个后台回调\nfunc __mutationBackgroundCallback() {\n    DispatchQueue.global(qos: .utility).async {\n        _ = 1\n    }\n}\n"
open(p, "w", encoding="utf-8").write(s)
print("     （已在未登记文件里加后台回调）")
PY
if node "$GATE" > "$TMP/mutE.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「后台回调点必须显式登记」被钉住"
  grep -E "✗" "$TMP/mutE.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑦] 复原后必须恢复绿"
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
