#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：站方线路 + 401 引导门禁必须抓得住「把修复改回去」**（2026-11-30）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-source-host-token.sh
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把修复改回去」的方式**：
#   ① 删掉 `case "sourceHosts"`            ⇒ 线路功能又静默残废（= 真机那时的状态）
#   ② 把 JS 里的线路变量名改错             ⇒ **JS 探针真跑**时抓不到（文本匹配抓不到）
#   ③ 把 401/403 的判定改坏               ⇒ **行为级探针**抓不到 ⇒ 文案退化（文本匹配抓不到）
#   ④ 把封面「已取消」改回「请求失败」     ⇒ 自检面板的错误计数又被污染
#   ⑤ 宿主归因绕过 ExploreDiagnostics      ⇒ 判定被架空
#   ⑥ 当前线路改成只读书源变量            ⇒ 丢掉柴阅口径
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/source-host-token.test.js"
BACKEND="QiReaderLite/Core/LegadoEngineBackend.swift"
SERVICE="QiReaderLite/Core/SourceService.swift"
APP="QiReaderLite/App/QiReaderLiteApp.swift"
DIAG="QiReaderLite/Core/ExploreDiagnostics.swift"
VARS="QiReaderLite/Core/SourceVariables.swift"

TMP="$(mktemp -d)"
for f in "$BACKEND" "$SERVICE" "$APP" "$DIAG" "$VARS"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  for f in "$BACKEND" "$SERVICE" "$APP" "$DIAG" "$VARS"; do cp "$TMP/$(basename "$f").bak" "$f"; done
}
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

echo "=== 变异测试：站方线路 + 401 引导门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

echo "▶ [②] 变异 A：删掉 case \"sourceHosts\"（线路功能又静默残废）"
python3 - <<'PY'
p = "QiReaderLite/Core/LegadoEngineBackend.swift"
s = open(p, encoding="utf-8").read()
old = '        case "sourceHosts":'
assert old in s, "没找到 case sourceHosts（变异脚本与代码不同步）"
s = s.replace(old, '        case "sourceHostsDisabled":', 1)
open(p, "w", encoding="utf-8").write(s)
print("     （sourceHosts 分支已改名 ⇒ 宿主调不到）")
PY
if node "$GATE" > "$TMP/mutA.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「sourceHosts op 必须存在」被钉住"
  grep -E "✗" "$TMP/mutA.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [③] 变异 B：把 JS 里的线路变量名改错（hosts → hostz）"
python3 - <<'PY'
p = "QiReaderLite/Core/LegadoEngineBackend.swift"
s = open(p, encoding="utf-8").read()
old = "var names = ['hosts', 'host',"
new = "var names = ['hostz', 'hosty',"
assert old in s, "没找到线路变量名清单（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （hosts/host 变量名已改错 ⇒ 取不到线路）")
PY
if node "$GATE" > "$TMP/mutB.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「JS 真跑」抓到了取不到线路（文本匹配抓不到）"
  grep -E "✗" "$TMP/mutB.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [④] 变异 C：把 401/403 的判定改坏（★ 这一条必须靠【行为级】抓）"
python3 - <<'PY'
p = "QiReaderLite/Core/ExploreDiagnostics.swift"
s = open(p, encoding="utf-8").read()
old = "        return code == 401 || code == 403"
new = "        return code >= 500"
assert old in s, "没找到 isAuthRequired 的判定（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （401/403 不再判为「要鉴权」了）")
PY
if node "$GATE" > "$TMP/mutC.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「401 必须带下一步引导」被【行为级探针】钉住（文本匹配抓不到）"
  grep -E "✗|BAD" "$TMP/mutC.txt" | head -4 | sed 's/^/     /'
fi
restore

echo "▶ [⑤] 变异 D：把封面「已取消」改回「请求失败：已取消」"
python3 - <<'PY'
p = "QiReaderLite/App/QiReaderLiteApp.swift"
s = open(p, encoding="utf-8").read()
old = 'engineLog("[封面] 请求已取消（视图已离开，正常）")'
new = 'engineLog("[封面] 请求失败：已取消")'
assert old in s, "没找到封面取消日志（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （又改回「请求失败：已取消」）")
PY
if node "$GATE" > "$TMP/mutD.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「取消≠失败」被钉住"
  grep -E "✗" "$TMP/mutD.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑥] 变异 E：宿主归因绕过 ExploreDiagnostics（判定被架空）"
python3 - <<'PY'
p = "QiReaderLite/Core/SourceService.swift"
s = open(p, encoding="utf-8").read()
old = "ExploreDiagnostics.reason(statusCode:"
new = "unusedDiagnosticsReason(statusCode:"
assert old in s, "没找到 ExploreDiagnostics.reason 调用（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （宿主不再走 ExploreDiagnostics）")
PY
if node "$GATE" > "$TMP/mutE.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「宿主必须走那个判定」被钉住"
  grep -E "✗" "$TMP/mutE.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑦] 变异 F：当前线路改成只读书源变量（丢掉柴阅口径）"
python3 - <<'PY'
p = "QiReaderLite/Core/SourceVariables.swift"
s = open(p, encoding="utf-8").read()
old = """        if let sv = stationVarObject(for: sourceUrl)["server"] as? String {
            let t = sv.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
        }"""
assert old in s, "没找到 currentLine 的站方变量优先段（变异脚本与代码不同步）"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （站方变量优先已去掉 ⇒ 只剩书源变量）")
PY
if node "$GATE" > "$TMP/mutF.txt" 2>&1; then
  ok 1 "⭐⭐⭐ **变异后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
else
  ok 0 "⭐ 变异后门禁红了 ⇒ 「当前线路必须是柴阅口径」被钉住"
  grep -E "✗" "$TMP/mutF.txt" | head -3 | sed 's/^/     /'
fi
restore

echo "▶ [⑧] 复原后必须恢复绿"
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
