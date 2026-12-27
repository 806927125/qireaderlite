#!/usr/bin/env bash
# ============================================================
# 变异测试：AI 修源工具调用（build 1051）
#
#   ① 一轮调用不限个数        ② 工具结果不截断
#   ③ required 不填          ④ 提示词轮数写错
#   ⑤ 请求不带 tool_choice    ⑥ 执行器不认 rule_debug
#   ⑦ 回传少了 tool_call_id   ⑧ 面板不按开关走工具循环
#   （build 1053 新增）
#   I 轮数上限退回 5           J 收尾轮又给 tools（收不了尾）
#   K 截断的调用不补 tool 回复  L 不追加收尾提示
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
CORE_FILES=(
  QiReaderLite/Core/AISourceTools.swift
)
OTHER_FILES=(
  QiReaderLite/Core/AIClient.swift
  QiReaderLite/Features/Sources/AISourceToolRunner.swift
  QiReaderLite/Features/Sources/AISourceFixAgent.swift
  QiReaderLite/Features/Sources/AIFixSheet.swift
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
SWIFT_LIB_DIR="$(cd "$(dirname "$SWIFTC")/.." && pwd)/lib/swift/linux"
export LD_LIBRARY_PATH="$SWIFT_LIB_DIR:${LD_LIBRARY_PATH:-}"

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

build_and_run() {
  mkdir -p "$TMP/b"
  cp test/ai-source-tools-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" "${CORE_FILES[@]}" -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  timeout 60 "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/ai-source-tools.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：AI 修源工具 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：一轮调用不限个数"
mpatch QiReaderLite/Core/AISourceTools.swift 'return Array(out.prefix(maxCallsPerRound))' 'return out' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：工具结果不截断"
mpatch QiReaderLite/Core/AISourceTools.swift 'return String(t.prefix(limit)) + "\n…（截断：原文共 " + String(t.count) + " 字）"' 'return t' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：required 不填"
mpatch QiReaderLite/Core/AISourceTools.swift 'if p.required { required.append(p.name) }' '// mutated' || ok 1 "变异 C 找不到目标"
if build_and_run; then ok 1 "变异 C 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：提示词轮数写错"
mpatch QiReaderLite/Core/AISourceTools.swift '最多 30 轮工具调用' '最多 9 轮工具调用' || ok 1 "变异 D 找不到目标"
if build_and_run; then ok 1 "变异 D 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：请求不带 tool_choice"
mpatch QiReaderLite/Core/AIClient.swift 'obj["tool_choice"] = "auto"' '// mutated' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：执行器不认 rule_debug"
mpatch QiReaderLite/Features/Sources/AISourceToolRunner.swift 'case "rule_debug":' 'case "rule_debugX":' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 变异 G：回传少了 tool_call_id"
mpatch QiReaderLite/Features/Sources/AISourceFixAgent.swift 'messages.append(["role": "tool", "tool_call_id": call.id, "content": AISourceTools.digest(result)])' 'messages.append(["role": "tool", "content": AISourceTools.digest(result)])' || ok 1 "变异 G 找不到目标"
if node_gate; then ok 1 "变异 G 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 G 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑨] 变异 H：面板不按开关走工具循环"
mpatch QiReaderLite/Features/Sources/AIFixSheet.swift 'if toolsEnabled {' 'if false {' || ok 1 "变异 H 找不到目标"
if node_gate; then ok 1 "变异 H 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 H 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩b] 变异 I：轮数上限退回 5"
mpatch QiReaderLite/Core/AISourceTools.swift 'static let maxRounds = 30' 'static let maxRounds = 5' || ok 1 "变异 I 找不到目标"
if build_and_run; then ok 1 "变异 I 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 I 后探针红了"; grep -E '^FAIL' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩c] 变异 J：收尾轮又给 tools（模型还能继续调工具 ⇒ 收不了尾）"
mpatch QiReaderLite/Features/Sources/AISourceFixAgent.swift 'let tailMsg = try await AIClient.chatMessage(messages: messages, tools: nil, timeout: 180)' 'let tailMsg = try await AIClient.chatMessage(messages: messages, tools: tools, timeout: 180)' || ok 1 "变异 J 找不到目标"
if node_gate; then ok 1 "变异 J 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 J 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩d] 变异 K：被截断的调用不补 tool 回复（协议缺口）"
mpatch QiReaderLite/Features/Sources/AISourceFixAgent.swift 'for id in AISourceTools.allToolCallIDs(from: msg) where !handled.contains(id) {' 'for id in AISourceTools.allToolCallIDs(from: msg) where !handled.contains(id) && false {' || ok 1 "变异 K 找不到目标"
if node_gate; then ok 1 "变异 K 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 K 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩e] 变异 L：轮数用尽不追加收尾提示（模型不知道要收尾）"
mpatch QiReaderLite/Features/Sources/AISourceFixAgent.swift '            messages.append(["role": "user", "content": AISourceTools.concludePrompt])
' '' || ok 1 "变异 L 找不到目标"
if node_gate; then ok 1 "变异 L 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 L 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑩] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
