#!/usr/bin/env bash
# ============================================================
# 变异测试：P3 剩余六项（build 1044）
#
#   swift 探针（tests/p3-rest-test.swift）+ node 结构门禁（test/p3-rest.test.js）
#   每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
#
#   ① 反爬冷却默认改关         ② 反爬状态码认不出
#   ③ 实验室 isOn 回默认改走假   ④ 网页调试器上限去掉
#   ⑤ 模板自检不报缺字段       ⑥ 广告清理不删「包含模式」的行
#   ⑦ 学广告不限章数         ⑧ 白名单不管后缀伪造
#   ⑨ 巡检 due 永远为真       ⑩ BookSource 不读 concurrentRate
#   ⑪ 影视宿主不拦联网权限     ⑫ 实验室开关不管入口
#   ⑬ 书源页不跑定时巡检       ⑭ 模板骨架缺 ruleToc
#   ⑮ SourceStore 不写并发率     ⑯ 图片引擎不礼让
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
CORE_FILES=(
  QiReaderLite/Core/RateLimitPolicy.swift
  QiReaderLite/Core/LabsFlags.swift
  QiReaderLite/Core/WebDebugLog.swift
  QiReaderLite/Core/SourceTemplates.swift
  QiReaderLite/Core/AdPatternLearner.swift
  QiReaderLite/Core/JSSandboxPolicy.swift
  QiReaderLite/Core/SourcePatrol.swift
)
OTHER_FILES=(
  QiReaderLite/Core/BookSource.swift
  QiReaderLite/Core/Store.swift
  QiReaderLite/Core/VideoJSRuntime.swift
  QiReaderLite/Core/ImageEngine.swift
  QiReaderLite/Features/Settings/SettingsView.swift
  QiReaderLite/Features/Sources/SourcesView.swift
  QiReaderLite/Resources/SourceTemplates.json
)
for f in "${CORE_FILES[@]}" "${OTHER_FILES[@]}"; do
  mkdir -p "$TMP/bak/$(dirname "$f")"
  cp "$f" "$TMP/bak/$f"
done
restore() {
  for f in "${CORE_FILES[@]}" "${OTHER_FILES[@]}"; do
    cp "$TMP/bak/$f" "$f"
  done
}
trap 'restore; rm -rf "$TMP"' EXIT

SWIFTC=""
for c in /workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/bin/swiftc /workspace/.toolchain/swift/usr/bin/swiftc "$(command -v swiftc || true)"; do
  [ -x "$c" ] && SWIFTC="$c" && break
done
if [ -z "$SWIFTC" ]; then echo "⚠️ 没找到 swiftc ⇒ 跳过"; exit 0; fi
export LD_LIBRARY_PATH="/workspace/.toolchain/swift/usr/lib/swift/linux:/workspace/.toolchain/swift-6.3-RELEASE-ubuntu22.04/usr/lib/swift/linux:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/p3-rest-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" "${CORE_FILES[@]}" -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/p3-rest.test.js > "$TMP/gate.txt" 2>&1; }

mpatch() {
  python3 - "$1" "$2" "$3" <<'AAAA'
import sys
p, old, new = sys.argv[1], sys.argv[2], sys.argv[3]
s = open(p, encoding='utf-8').read()
if old not in s:
    print('MUTATION_TARGET_MISSING', file=sys.stderr)
    sys.exit(3)
open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
AAAA
}

echo "=== 变异测试：P3 剩余六项 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：反爬冷却默认改关"
mpatch QiReaderLite/Core/RateLimitPolicy.swift 'defaults.object(forKey: cooldownEnabledKey) == nil ? true : defaults.bool(forKey: cooldownEnabledKey)' 'defaults.object(forKey: cooldownEnabledKey) == nil ? false : defaults.bool(forKey: cooldownEnabledKey)' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：反爬状态码认不出"
mpatch QiReaderLite/Core/RateLimitPolicy.swift 'code == 403 || code == 429 || code == 503' 'false // mutated' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：实验室 isOn 回默认改走假"
mpatch QiReaderLite/Core/LabsFlags.swift 'guard defaults.object(forKey: k) != nil else { return f.defaultOn }' 'guard defaults.object(forKey: k) != nil else { return false }' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：网页调试器上限去掉"
mpatch QiReaderLite/Core/WebDebugLog.swift 'if list.count > maxEntries { list.removeLast(list.count - maxEntries) }' '// mutated: 不限条数' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：模板自检不报缺字段"
mpatch QiReaderLite/Core/SourceTemplates.swift 'problems.append("缺字段 \(key)")' 'problems.append("")' || ok 1 "变异 E 找不到目标"
if build_and_run; then ok 1 "变异 E 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：广告清理不删「包含模式」的行"
mpatch QiReaderLite/Core/AdPatternLearner.swift 'let hit = !line.isEmpty && pats.contains { line == $0 || line.contains($0) }' 'let hit = !line.isEmpty && pats.contains { line == $0 }' || ok 1 "变异 F 找不到目标"
if build_and_run; then ok 1 "变异 F 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：学广告不限章数"
mpatch QiReaderLite/Core/AdPatternLearner.swift 'let rows = docCount.filter { $0.value >= need }' 'let rows = docCount.filter { $0.value >= 1 }' || ok 1 "变异 G 找不到目标"
if build_and_run; then ok 1 "变异 G 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：白名单不管后缀伪造"
mpatch QiReaderLite/Core/JSSandboxPolicy.swift 'return h == a || h.hasSuffix("." + a)' 'return true' || ok 1 "变异 H 找不到目标"
if build_and_run; then ok 1 "变异 H 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 变异 I：巡检 due 永远为真"
mpatch QiReaderLite/Core/SourcePatrol.swift 'return now.timeIntervalSince(last) >= Double(intervalHours(defaults: defaults)) * 3600' 'return true' || ok 1 "变异 I 找不到目标"
if build_and_run; then ok 1 "变异 I 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑪] 变异 J：BookSource 不读 concurrentRate"
mpatch QiReaderLite/Core/BookSource.swift 'concurrentRate = (try? c.decodeIfPresent(String.self, forKey: .concurrentRate)) ?? nil' '' || ok 1 "变异 J 找不到目标"
if node_gate; then ok 1 "变异 J 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 J 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑫] 变异 K：影视宿主不拦联网权限"
mpatch QiReaderLite/Core/VideoJSRuntime.swift 'guard JSSandboxStore.allowsNetwork(id: sourceId, host: host) else' 'guard true else' || ok 1 "变异 K 找不到目标"
if node_gate; then ok 1 "变异 K 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 K 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑬] 变异 L：实验室开关不管入口"
mpatch QiReaderLite/Features/Settings/SettingsView.swift 'if labsRateLimit {' 'if true {' || ok 1 "变异 L 找不到目标"
if node_gate; then ok 1 "变异 L 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 L 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑭] 变异 M：书源页不跑定时巡检"
mpatch QiReaderLite/Features/Sources/SourcesView.swift 'SourcePatrolCenter.shared.runIfDue(store)' '' || ok 1 "变异 M 找不到目标"
if node_gate; then ok 1 "变异 M 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 M 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑮] 变异 N：模板骨架缺 ruleToc"
mpatch QiReaderLite/Resources/SourceTemplates.json '\"ruleToc\": {' '\"ruleTocX\": {' || ok 1 "变异 N 找不到目标"
if node_gate; then ok 1 "变异 N 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 N 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑯] 变异 O：SourceStore 不写并发率"
mpatch QiReaderLite/Core/Store.swift 'sources[i].concurrentRate = rate' '// mutated: 不写并发率' || ok 1 "变异 O 找不到目标"
if node_gate; then ok 1 "变异 O 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 O 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑰] 变异 P：图片引擎不礼让"
mpatch QiReaderLite/Core/ImageEngine.swift 'await HostPacer.shared.waitTurn(host: paceHost)' '_ = paceHost' || ok 1 "变异 P 找不到目标"
if node_gate; then ok 1 "变异 P 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 P 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑱] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
