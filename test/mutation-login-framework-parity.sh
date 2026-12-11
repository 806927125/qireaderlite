#!/usr/bin/env bash
# ============================================================
# ===== 变异测试：登录框架五件套的门禁必须抓得住「改回去」 =====
#
# 跑法：bash test/mutation-login-framework-parity.sh
#
# 五个变异 = 五种「把这次接的东西改回去」：
#   ① 面板退回直连 SourceService.shared（服务层白做）
#   ② 删掉登录头的「删除」按钮（可视化白做）
#   ③ 浏览器不再回报观察到的 Cookie（onCookieObserved 白做）
#   ④ 登录 WebView 改成共享实例（独立 WebView 白做）
#   ⑤ appendLog 不脱敏（日志脱敏白做）
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/login-framework-parity.test.js"
SHEET="QiReaderLite/Features/Sources/SourceLoginSheet.swift"
BROWSER="QiReaderLite/Features/Browser/BrowserSheet.swift"
LOGPANEL="QiReaderLite/Core/EngineLogPanel.swift"

TMP="$(mktemp -d)"
cp "$SHEET" "$TMP/sheet.bak"
cp "$BROWSER" "$TMP/browser.bak"
cp "$LOGPANEL" "$TMP/logpanel.bak"
# ⚠️ 备份列表必须覆盖【每一个会被变异改到的文件】（漏一个 ⇒ 变异留在源码里）
restore() { cp "$TMP/sheet.bak" "$SHEET"; cp "$TMP/browser.bak" "$BROWSER"; cp "$TMP/logpanel.bak" "$LOGPANEL"; }
trap 'restore; rm -rf "$TMP"' EXIT

pass=0; fail=0
ok() { if [ "$1" = "0" ]; then pass=$((pass+1)); echo "  ✓ $2"; else fail=$((fail+1)); echo "  ✗ $2"; fi; }

run_mutation() {  # $1=名字 $2=说明 $3=python 脚本
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了（代码与脚本不同步）"; restore; return; }
  if node "$GATE" > "$TMP/out.txt" 2>&1; then
    ok 1 "**$1 后门禁还是绿的 ⇒ 门禁没牙齿（假绿）**"
  else
    ok 0 "$1 后门禁红了 ⇒ $2 被钉住"
    grep -E "✗" "$TMP/out.txt" | head -3 | sed 's/^/     /'
  fi
  restore
}

echo "=== 变异测试：登录框架五件套 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁就红 ⇒ 门禁写错了"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
fi

cat > "$TMP/mA.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Features/Sources/SourceLoginSheet.swift")
s = p.read_text(encoding="utf-8")
old = "let rows = try await loginService.rows(for: source)"
assert old in s, "没找到服务层调用"
p.write_text(s.replace(old, "let rows = try await SourceService.shared.loginRows(source: source)", 1), encoding="utf-8")
print("     （面板退回直连 SourceService.shared）")
PY
echo "▶ [②] 变异 A：面板退回直连 SourceService.shared"
run_mutation "变异 A" "「面板走服务层」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Features/Sources/SourceLoginSheet.swift")
s = p.read_text(encoding="utf-8")
old = "loginService.clearLoginHeader(for: source)"
assert old in s, "没找到删除按钮"
p.write_text(s.replace(old, "_ = source", 1), encoding="utf-8")
print("     （删掉登录头的「删除」能力）")
PY
echo "▶ [③] 变异 B：删掉登录头「删除」"
run_mutation "变异 B" "「登录头可删」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Features/Browser/BrowserSheet.swift")
s = p.read_text(encoding="utf-8")
old = "onCookieObserved(cookie)"
assert old in s, "没找到 cookie 回报"
p.write_text(s.replace(old, "_ = cookie", 1), encoding="utf-8")
print("     （浏览器不再回报观察到的 Cookie）")
PY
echo "▶ [④] 变异 C：浏览器不再回报 Cookie"
run_mutation "变异 C" "「每次数完 cookie 就回报」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Features/Browser/BrowserSheet.swift")
s = p.read_text(encoding="utf-8")
old = "let wv = WKWebView(frame: .zero, configuration: cfg)"
assert old in s, "没找到 WebView 创建"
s = s.replace(old, "static let sharedWebView = WKWebView(frame: .zero, configuration: cfg)\n        let wv = BrowserWebView.sharedWebView", 1)
p.write_text(s, encoding="utf-8")
print("     （登录 WebView 改成共享实例）")
PY
echo "▶ [⑤] 变异 D：登录 WebView 改成共享"
run_mutation "变异 D" "「独立登录 WebView」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
import pathlib
p = pathlib.Path("QiReaderLite/Core/EngineLogPanel.swift")
s = p.read_text(encoding="utf-8")
old = "let safe = LogRedactor.redact(line)"
assert old in s, "没找到脱敏调用"
p.write_text(s.replace(old, "let safe = line", 1), encoding="utf-8")
print("     （appendLog 不再脱敏）")
PY
echo "▶ [⑥] 变异 E：appendLog 不脱敏"
run_mutation "变异 E" "「日志脱敏」" "$TMP/mE.py"

echo "▶ [⑦] 复原后必须恢复绿"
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
