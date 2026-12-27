#!/usr/bin/env bash
# ============================================================
# 变异测试：影视来源登录（build 1041）
#
#   ① merge 不覆盖同名         ② 登录页地址拼错
#   ③ 抓取不带登录 cookie（node）④ 观察到的 cookie 不落盘（node）
#   ⑤ 详情页没有「去登录」（node）⑥ 首页工具栏没有登录按钮（node）
#
# 每一种改坏都必须让探针/门禁变红 ⇒ 否则那条断言是摆设
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

TMP="$(mktemp -d)"
cp QiReaderLite/Core/VideoLogin.swift "$TMP/core.bak"
cp QiReaderLite/Core/VideoJSRuntime.swift "$TMP/rt.bak"
cp QiReaderLite/Features/Video/VideoLoginSheet.swift "$TMP/sheet.bak"
cp QiReaderLite/Features/Video/VideoDetailView.swift "$TMP/detail.bak"
cp QiReaderLite/Features/Video/VideoHomeView.swift "$TMP/home.bak"
restore() {
  cp "$TMP/core.bak" QiReaderLite/Core/VideoLogin.swift
  cp "$TMP/rt.bak" QiReaderLite/Core/VideoJSRuntime.swift
  cp "$TMP/sheet.bak" QiReaderLite/Features/Video/VideoLoginSheet.swift
  cp "$TMP/detail.bak" QiReaderLite/Features/Video/VideoDetailView.swift
  cp "$TMP/home.bak" QiReaderLite/Features/Video/VideoHomeView.swift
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
  cp test/video-login-test.swift "$TMP/b/main.swift"
  if ! "$SWIFTC" -O "$TMP/b/main.swift" QiReaderLite/Core/VideoLogin.swift -o "$TMP/b/t" > "$TMP/b/err.txt" 2>&1; then
    echo "     （编译失败）"; sed -n 1,6p "$TMP/b/err.txt" | sed 's/^/     /'; return 2
  fi
  "$TMP/b/t" > "$TMP/b/out.txt" 2>&1
  return $?
}

node_gate() { node test/video-login.test.js > "$TMP/gate.txt" 2>&1; }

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

echo "=== 变异测试：影视来源登录 ==="
echo "▶ [①] 基线（swift 探针 + node 门禁）"
if build_and_run; then ok 0 "基线：swift 探针通过"; else ok 1 "基线：swift 探针本来就不绿"; tail -20 "$TMP/b/out.txt" | sed 's/^/     /'; exit 1; fi
if node_gate; then ok 0 "基线：node 门禁通过"; else ok 1 "基线：node 门禁本来就不绿"; tail -20 "$TMP/gate.txt" | sed 's/^/     /'; exit 1; fi

echo "▶ [②] 变异 A：merge 不覆盖同名"
mpatch QiReaderLite/Core/VideoLogin.swift 'if pairs[i].1 != value { pairs[i] = (name, value); changed += 1 }' 'if false { pairs[i] = (name, value); changed += 1 } // mutated' || ok 1 "变异 A 找不到目标"
if build_and_run; then ok 1 "变异 A 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 A 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [③] 变异 B：登录页地址拼错"
# ⚠️ 靶子要带上下文：文件头注释里也有 /index.php/user/login（replace 1 会改到注释）
mpatch QiReaderLite/Core/VideoLogin.swift 'return base + "/index.php/user/login"' 'return base + "/user/login"' || ok 1 "变异 B 找不到目标"
if build_and_run; then ok 1 "变异 B 后探针仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 B 后探针红了"; grep -E '^BAD' "$TMP/b/out.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [④] 变异 C：抓取不带登录 cookie"
mpatch QiReaderLite/Core/VideoJSRuntime.swift 'if !login.isEmpty {
            if let existing = headers["cookie"], !existing.isEmpty { headers["cookie"] = existing + "; " + login }
            else { headers["cookie"] = login }
        }' '// mutated: 不带登录态' || ok 1 "变异 C 找不到目标"
if node_gate; then ok 1 "变异 C 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 C 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑤] 变异 D：观察到的 cookie 不落盘"
mpatch QiReaderLite/Features/Video/VideoLoginSheet.swift 'let changed = store.merge(cookie, for: moduleId)
                if changed > 0 { onCookie(changed) }' '// mutated: 不落盘' || ok 1 "变异 D 找不到目标"
if node_gate; then ok 1 "变异 D 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 D 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑥] 变异 E：详情页没有「去登录」"
mpatch QiReaderLite/Features/Video/VideoDetailView.swift 'Button("去登录") {' 'Button("重试") { // mutated' || ok 1 "变异 E 找不到目标"
if node_gate; then ok 1 "变异 E 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 E 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑦] 变异 F：首页工具栏没有登录按钮"
mpatch QiReaderLite/Features/Video/VideoHomeView.swift 'ToolbarItem(placement: .topBarTrailing) { loginButton }' '// mutated: 没有登录按钮' || ok 1 "变异 F 找不到目标"
if node_gate; then ok 1 "变异 F 后 node 门禁仍绿 ⇒ 假绿"; else ok 0 "⭐ 变异 F 后 node 门禁红了"; grep -E '✗' "$TMP/gate.txt" | head -2 | sed 's/^/     /'; fi
restore

echo "▶ [⑧] 复原后必须恢复绿"
if build_and_run && node_gate; then ok 0 "复原后探针 + 门禁恢复绿"; else ok 1 "复原后仍红"; fi

echo
echo "通过 $pass / 失败 $fail"
[ "$fail" -eq 0 ] || exit 1
exit 0
