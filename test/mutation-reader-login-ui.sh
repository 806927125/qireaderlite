#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：登录界面门禁必须抓得住「把修复改回去」**（2026-12-01）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-reader-login-ui.sh
#
# ⭐⭐⭐⭐⭐ **每个变异都对应一种「把修复改回去」的方式**：
#   ① 宿主把 `NavigationStack` 那层壳加回来       ⇒ 又变成「两个标题 + 底部条不吸底」
#   ② 把「重置引擎」从「当前状态」卡里删掉        ⇒ **能力丢失**
#   ③ 把包里的 `extraCards` 默认值改成非 nil      ⇒ **污染柴阅原版**
#   ④ 桥接层不透传 `extraCards`                   ⇒ 插槽形同虚设
#   ⑤ 主界面又挂上自有按钮                        ⇒ 柴阅截图里没有它们 ⇒ 观感不统一
#   ⑥ 把包里的 init 里的 extraCards 参数删掉      ⇒ **★ CI640 实锤过的错 ★**
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/reader-login-ui.test.js"
HOST="QiReaderLite/Features/Sources/SourceLoginSheet.swift"
FORM="LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
BRIDGE="LegadoEngine/Sources/LegadoEngine/ChaiyueLoginFormBridge.swift"
DETAIL="QiReaderLite/Features/Sources/SourceDetailView.swift"

TMP="$(mktemp -d)"
for f in "$HOST" "$FORM" "$BRIDGE" "$DETAIL"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  for f in "$HOST" "$FORM" "$BRIDGE" "$DETAIL"; do cp "$TMP/$(basename "$f").bak" "$f"; done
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

echo "=== 变异测试：登录界面门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = "            ChaiyueLoginFormBridge(rows: loginRows,"
new = "            NavigationStack {\n            ChaiyueLoginFormBridge(rows: loginRows,"
assert old in s, "没找到表单调用"
s = s.replace(old, new, 1)
old2 = "                .onChange(of: bus.reloadTick) { _, _ in"
new2 = "                .navigationTitle(\"登录\")\n                .onChange(of: bus.reloadTick) { _, _ in"
assert old2 in s, "没找到监听那行"
s = s.replace(old2, new2, 1)
open(p, "w", encoding="utf-8").write(s)
print("     （NavigationStack 壳 + 导航标题已加回来）")
PY
echo "▶ [②] 变异 A：宿主把 NavigationStack 那层壳加回来"
run_mutation "变异 A" "「整页必须是柴阅的」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = """                    chaiyueAction(title: "重置引擎", icon: "arrow.clockwise", disabled: busy) {
                        self.resetEngine()
                    }
"""
assert old in s, "没找到「重置引擎」按钮"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （「重置引擎」被删了）")
PY
echo "▶ [③] 变异 B：把「重置引擎」从「当前状态」卡里删掉（能力丢失）"
run_mutation "变异 B" "「轻阅的能力一个都不许丢」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
s = open(p, encoding="utf-8").read()
old = "    public var extraCards: AnyView? = nil"
new = "    public var extraCards: AnyView? = AnyView(Text(\"x\"))"
assert old in s, "没找到 extraCards 默认值"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （extraCards 默认值已改成非 nil）")
PY
echo "▶ [④] 变异 C：把包里的 extraCards 默认值改成非 nil（污染柴阅原版）"
run_mutation "变异 C" "「插槽默认空 ⇒ 柴阅原版不变」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "LegadoEngine/Sources/LegadoEngine/ChaiyueLoginFormBridge.swift"
s = open(p, encoding="utf-8").read()
old = "                         extraCards: extraCards,"
new = "                         extraCards: nil,"
assert old in s, "没找到桥接层的透传"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （桥接层不透传 extraCards 了）")
PY
echo "▶ [⑤] 变异 D：桥接层不透传 extraCards（插槽形同虚设）"
run_mutation "变异 D" "「桥接层必须透传插槽」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = "    private var loginActions: [ChaiyueLoginAction] { [] }"
new = """    private var loginActions: [ChaiyueLoginAction] {
        [ChaiyueLoginAction(title: "重置引擎", icon: "arrow.clockwise") { self.resetEngine() }]
    }"""
assert old in s, "没找到 loginActions"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （主界面又挂了自有按钮）")
PY
echo "▶ [⑥] 变异 E：主界面又挂上自有按钮（柴阅截图里没有它们）"
run_mutation "变异 E" "「主界面只剩柴阅那套」" "$TMP/mE.py"

cat > "$TMP/mF.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
s = open(p, encoding="utf-8").read()
old = "                extraCards: AnyView? = nil,\n"
assert old in s, "没找到 init 里的 extraCards 参数"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （init 里的 extraCards 参数已删）")
PY
echo "▶ [⑦] 变异 F：把包里的 init 里的 extraCards 参数删掉（★ CI640 实锤过的错）"
run_mutation "变异 F" "「插槽必须写进 init」" "$TMP/mF.py"

cat > "$TMP/mG.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
s = open(p, encoding="utf-8").read()
old = "                bg: Color, card: Color) {"
new = "                bg: Color = Tok.bg, card: Color = Tok.card) {"
assert old in s, "没找到 init 的 bg/card 参数"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （init 的 bg/card 改成默认值引用 Tok ⇒ public API 引用 internal 类型 ⇒ CI645 那类错）")
PY
echo "▶ [⑧] 变异 G：把 init 的 bg/card 改成【默认值引用 Tok】（★ CI645 实锤过的错）"
run_mutation "变异 G" "「public API 不许引用 internal 类型」" "$TMP/mG.py"

cat > "$TMP/mH.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = """        let p = ChaiyueLoginPalette.chaiyue"""
new = """        let p = palette"""
assert old in s, "没找到 glassField 里的静态配色"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （文件级 extension 改用实例成员 palette ⇒ 拿不到 ⇒ CI646 那类错）")
PY
echo "▶ [⑨] 变异 H：文件级 extension 里改用实例成员 palette（★ CI646 实锤过的错）"
run_mutation "变异 H" "「文件级 extension 拿不到实例成员」" "$TMP/mH.py"

cat > "$TMP/mI.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
n = s.count("palette.fill")
assert n > 0, "没找到 palette.fill"
open(p, "w", encoding="utf-8").write(s.replace("palette.fill", "palette.card"))
print("     （玻璃底 fill 换成不透明 card ⇒ 玻璃没了）")
PY
echo "▶ [⑩] 变异 I：把玻璃底 fill 换成不透明 card（★ 用户点破过的错）"
run_mutation "变异 I" "「登录界面必须是玻璃」" "$TMP/mI.py"

cat > "$TMP/mJ.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/ChaiyueLoginForm.swift"
s = open(p, encoding="utf-8").read()
old = "        .environment(\\.onGlass, true)\n"
assert old in s, "没找到 onGlass 那行"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （登录表单的 onGlass 被删了 ⇒ 表单卡片变不透明卡 ⇒ 不是「一块大玻璃」）")
PY
echo "▶ [⑫] 变异 J：删掉登录表单的 onGlass（★ 用户点破过：柴阅是一块大玻璃）"
run_mutation "变异 J" "「表单卡片必须是玻璃上的玻璃」" "$TMP/mJ.py"

cat > "$TMP/mK.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = "        .presentationDetents([.medium, .large])\n"
assert old in s, "没找到宿主登录页的 detents"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （宿主登录页不再声明半屏/大卡 ⇒ 满屏 ⇒ 不像柴阅那块玻璃）")
PY
echo "▶ [⑬] 变异 K：删掉宿主登录页的半屏/大卡"
run_mutation "变异 K" "「登录页要能拖成半屏」" "$TMP/mK.py"

cat > "$TMP/mL.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "        .presentationDetents([.medium, .large])\n"
assert old in s, "没找到详情面板的 detents"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （详情面板不再声明半屏/大卡）")
PY
echo "▶ [⑭] 变异 L：删掉详情面板的半屏/大卡"
run_mutation "变异 L" "「详情面板也要是柴阅那块大玻璃」" "$TMP/mL.py"

cat > "$TMP/mM.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
lines = open(p, encoding="utf-8").read().splitlines(keepends=True)
# ⚠️ 按【行】匹配（不吃参数差异）⇒ 以后玻璃加参数也不会让这个变异锚点失配 ⭐⭐⭐
out = [l for l in lines if not (".liquidGlass(cornerRadius: 38, variant: .clear" in l)]
assert len(out) < len(lines), "没找到详情面板的外层玻璃"
open(p, "w", encoding="utf-8").write("".join(out))
print("     （详情面板外面那层玻璃被删了 ⇒ 又变回浅色不透明底）")
PY
echo "▶ [⑮] 变异 M：详情面板外面那层玻璃被删掉"
run_mutation "变异 M" "「外面那一层也要是玻璃」" "$TMP/mM.py"

cat > "$TMP/mQ.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
lines = open(p, encoding="utf-8").read().splitlines(keepends=True)
out = [l.replace("        .frame(maxWidth: .infinity)", "        .frame(maxWidth: .infinity, maxHeight: .infinity)") for l in lines]
assert any("maxHeight" in l for l in out), "no frame line"
open(p, "w", encoding="utf-8").write("".join(out))
print("     (glass stretched to full height again)")
PY
echo "▶ [⑫] 变异 Q：玻璃又改成铺满（★ 用户截图实证过的 bug）"
run_mutation "变异 Q" "「玻璃要贴合内容高度」" "$TMP/mQ.py"

cat > "$TMP/mR.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "        .liquidGlass(cornerRadius: 38, variant: .clear, minVeil: 0, bleedBottom: true)\n"
assert old in s, "没找到详情面板的 bleedBottom 玻璃"
new = "        .liquidGlass(cornerRadius: 38, variant: .clear, minVeil: 0)\n"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     (玻璃底边又停在安全区上沿 ⇒ 横切在内容行中间)")
PY
echo "▶ [⑬] 变异 R：玻璃底边又停在安全区上沿（★ 2026-12-02 用户截图实证过的 bug）"
run_mutation "变异 R" "「玻璃底边要跟面板底对齐」" "$TMP/mR.py"

cat > "$TMP/mT.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "        .liquidGlass(cornerRadius: 38, variant: .clear, minVeil: 0, bleedBottom: true)\n"
assert old in s, "没找到详情面板的 bleedBottom 玻璃"
new = ("        .ignoresSafeArea(.container, edges: .bottom)\n"
       "        .liquidGlass(cornerRadius: 38, variant: .clear, minVeil: 0)\n")
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     (退回 build351 的无效写法 ⇒ 看着对、其实底边不动)")
PY
echo "▶ [⑮] 变异 T：退回「内容加 ignoresSafeArea」的无效写法（★ build351 实锤无效）"
run_mutation "变异 T" "「别用无效的 ignoresSafeArea 写法」" "$TMP/mT.py"

cat > "$TMP/mS.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
s = open(p, encoding="utf-8").read()
old = "        .presentationDetents([.medium, .large])\n"
assert old in s, "没找到详情面板的 detents"
new = "        .presentationDetents([.medium, .large], selection: $detent)\n"
s = s.replace(old, new, 1)
old2 = "    @State private var checkNote: String? = nil\n"
assert old2 in s, "没找到 checkNote 那行"
new2 = old2 + "    @State private var detent: PresentationDetent = .large\n"
s = s.replace(old2, new2, 1)
open(p, "w", encoding="utf-8").write(s)
print("     (又钉死了默认大卡 ⇒ 用户明确否掉的方向)")
PY
echo "▶ [⑭] 变异 S：又把档位钉死成默认大卡（★ 用户原话「不要默认大卡啊」）"
run_mutation "变异 S" "「不钉死大卡」" "$TMP/mS.py"

echo "▶ [⑪] 复原后必须恢复绿"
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
