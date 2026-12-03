#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：发现页人头图标门禁必须抓得住「把修复改回去」**（2026-12-03）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-explore-login-badge.sh
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把这次修复改回去」的方式**：
#   ① 图标变成无条件显示       ⇒ 每个源都挂人头 ⇒ 这个图标就没有意义了
#   ② 把图标整个删掉           ⇒ 功能消失
#   ③ 判据漏掉 loginUi        ⇒ 有些源（只有表单没有地址）会被误判成「不用登录」
#   ④ 详情页改回自己抄一份判据 ⇒ 两边判据漂移（图标与「登录」行对不上）
#   ⑤ ⭐ 人头不再弹登录窗       ⇒ 图标变成摆设（★ 用户「我要的是点人头弹出登录窗」）
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/explore-login-badge.test.js"
EXPLORE="QiReaderLite/Features/Explore/ExploreView.swift"
DETAIL="QiReaderLite/Features/Sources/SourceDetailView.swift"
CORE="QiReaderLite/Core/SourceLoginOptions.swift"

TMP="$(mktemp -d)"
cp "$EXPLORE" "$TMP/explore.bak"
cp "$DETAIL" "$TMP/detail.bak"
cp "$CORE" "$TMP/core.bak"
restore() {
  cp "$TMP/explore.bak" "$EXPLORE"
  cp "$TMP/detail.bak" "$DETAIL"
  cp "$TMP/core.bak" "$CORE"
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

echo "=== 变异测试：发现页人头图标门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Features/Explore/ExploreView.swift"
s = open(p, encoding="utf-8").read()
old = "if currentHasLogin {"
assert old in s, "没找到图标的条件"
open(p, "w", encoding="utf-8").write(s.replace(old, "if true {", 1))
print("     （图标变成无条件显示 ⇒ 每个源都挂人头）")
PY
echo "▶ [②] 变异 A：图标变成无条件显示"
run_mutation "变异 A" "「图标必须有条件」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "QiReaderLite/Features/Explore/ExploreView.swift"
s = open(p, encoding="utf-8").read()
old = """                    if currentHasLogin {
                        Button { showLogin = true } label: {
                            Image(systemName: "person.crop.circle.fill")
                                .font(.system(size: 14))
                                .foregroundStyle(Theme.sub)
                                .padding(.leading, 13)
                                .padding(.trailing, 6)
                                .frame(height: 34)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
"""
assert old in s, "没找到人头按钮块"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （人头图标被整个删掉了）")
PY
echo "▶ [③] 变异 B：把人头图标整个删掉"
run_mutation "变异 B" "「图标必须在分类胶囊里」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Core/SourceLoginOptions.swift"
s = open(p, encoding="utf-8").read()
old = "if let ui = loginUi, !ui.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }"
assert old in s, "没找到 loginUi 判据"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （判据漏掉 loginUi ⇒ 只有表单的源会被误判）")
PY
echo "▶ [④] 变异 C：判据漏掉 loginUi"
run_mutation "变异 C" "「有登录表单也算有登录选项」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "        return SourceLoginOptions.hasLogin(loginUi: s.loginUi, loginUrl: s.loginUrl)"
assert old in s, "没找到共享判据调用"
new = """        if let ui = s.loginUi, !ui.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        if let u = s.loginUrl, !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return false"""
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （详情页改回自己抄一份判据 ⇒ 两边会漂）")
PY
echo "▶ [⑤] 变异 D：详情页改回自己抄一份判据"
run_mutation "变异 D" "「两边必须共用同一份判据」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
p = "QiReaderLite/Features/Explore/ExploreView.swift"
s = open(p, encoding="utf-8").read()
old = "Button { showLogin = true } label: {"
assert old in s, "没找到人头按钮"
new = "Button { showLogin = false } label: {"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （人头点了不弹登录窗 ⇒ 图标变成摆设）")
PY
echo "▶ [⑥] 变异 E：⭐ 人头不再弹登录窗（★ 用户「我要的是点人头弹出登录窗」）"
run_mutation "变异 E" "「点人头必须弹登录窗」" "$TMP/mE.py"

cat > "$TMP/mF.py" <<'PY'
p = "QiReaderLite/Features/Explore/ExploreView.swift"
s = open(p, encoding="utf-8").read()
old = ".sheet(isPresented: $showLogin) {"
assert old in s, "没找到登录窗 sheet"
new = ".sheet(isPresented: .constant(false)) {"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （登录窗 sheet 被摘掉 ⇒ 点了也没反应）")
PY
echo "▶ [⑦] 变异 F：登录窗 sheet 被摘掉"
run_mutation "变异 F" "「登录窗必须真的挂上」" "$TMP/mF.py"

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
