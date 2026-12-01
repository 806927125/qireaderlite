#!/usr/bin/env bash
# ============================================================
# ⭐⭐⭐⭐⭐ **变异测试：登录页事件总线门禁必须抓得住「把修复改回去」**（2026-12-01）⭐⭐⭐⭐⭐
#
# 跑法：bash test/mutation-login-event-bus.sh
#
# ⚠️⚠️ **每个变异都对应一种「把修复改回去」的方式**（都曾真的发生过）：
#   ① 引擎不注册 `upUiData`         ⇒ 站方那句抛异常 ⇒ 被站方 try/catch 吞掉 ⇒「点了没反应」
#   ② 两个名字各写一份实现          ⇒ 行为漂移（改一个漏一个）
#   ③ 宿主不注册事件回调            ⇒ 通知打到空气 ⇒ **整条链断在第一段**
#   ④ 登录页不听重画事件            ⇒ 菜单切不过去
#   ⑤ 登录页不听写值事件            ⇒ 站方写的东西看不见
#   ⑥ 重画时站方行不赢              ⇒ 还是旧菜单 ⇒ **看起来接了，其实没生效**
#   ⑦ 写值不并进表单值              ⇒ 站方的「当前状态」永远是空的
#   ⑧ 总线计数不递增                ⇒ 第二次切菜单就失灵（★ 只有真跑才抓得到）
#   ⑨ 「变量设置」又塞回登录页      ⇒ 层级又放错
#   ⑩ 详情面板不接「变量设置」      ⇒ 书源级的事没地方放
# ============================================================
set -uo pipefail
cd "$(dirname "$0")/.."

GATE="test/login-event-bus.test.js"
BRIDGE="LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift"
BUS="QiReaderLite/Core/LoginEventBus.swift"
RUNTIME="QiReaderLite/Core/ChaiyueRuntime.swift"
HOST="QiReaderLite/Features/Sources/SourceLoginSheet.swift"
DETAIL="QiReaderLite/Features/Sources/SourceDetailView.swift"

TMP="$(mktemp -d)"
FILES=("$BRIDGE" "$BUS" "$RUNTIME" "$HOST" "$DETAIL")
# ⚠️⭐⭐⭐ **凡是被变异脚本改过的文件，都必须进这个名单**（2026-12-01 实锤）⭐⭐⭐
#   ⇒ 漏一个 ⇒ 变异后**还原不回去** ⇒ 工作区被改坏 ⇒ 下一个变异在坏基线上跑 ⭐⭐⭐
FILES+=("LegadoEngine/Sources/ChaiyueReader/Shims/Support/SettingRows.swift")
FILES+=("QiReaderLite/Features/Sources/SourceVariablesSheet.swift")
FILES+=("QiReaderLite/Features/Sources/SourceLoginSheet.swift")
for f in "${FILES[@]}"; do cp "$f" "$TMP/$(basename "$f").bak"; done
restore() {
  for f in "${FILES[@]}"; do cp "$TMP/$(basename "$f").bak" "$f"; done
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

echo "=== 变异测试：登录页事件总线门禁必须抓得住「把修复改回去」 ==="

echo "▶ [①] 基线（未变异）"
if node "$GATE" > "$TMP/base.txt" 2>&1; then
  ok 0 "基线：门禁通过"
else
  ok 1 "基线：门禁本来就不绿（先修好再来做变异）"
  tail -30 "$TMP/base.txt" | sed 's/^/     /'
  echo "通过 $pass / 失败 $fail"; exit 1
fi

cat > "$TMP/mA.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift"
s = open(p, encoding="utf-8").read()
old = 'loginExtensionNames = ["reLoginView", "upLoginData", "upUiData"]'
new = 'loginExtensionNames = ["reLoginView", "upLoginData"]'
assert old in s, "没找到登录扩展名单"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （upUiData 不注册了 ⇒ 站方那句抛异常 ⇒ 被站方 try/catch 吞掉）")
PY
echo "▶ [②] 变异 A：引擎不注册 upUiData"
run_mutation "变异 A" "「upUiData 必须注册（安卓的名字）」" "$TMP/mA.py"

cat > "$TMP/mB.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueEngine/JS/JavaBridge.swift"
s = open(p, encoding="utf-8").read()
old = 'for name in ["upLoginData", "upUiData"] {'
new = 'for name in ["upLoginData"] {'
assert old in s, "没找到别名注册循环"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （别名注册循环里少了一个名字）")
PY
echo "▶ [③] 变异 B：别名注册循环里少一个名字"
run_mutation "变异 B" "「两个名字必须同一份实现」" "$TMP/mB.py"

cat > "$TMP/mC.py" <<'PY'
p = "QiReaderLite/Core/ChaiyueRuntime.swift"
s = open(p, encoding="utf-8").read()
old = """        environment.setEventHandler { event in
            Task { @MainActor in LoginEventBus.shared.handle(event) }
        }
"""
assert old in s, "没找到事件回调注册"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （宿主不注册事件回调了 ⇒ 通知打到空气）")
PY
echo "▶ [④] 变异 C：宿主不注册引擎事件回调"
run_mutation "变异 C" "「宿主必须接住引擎事件」" "$TMP/mC.py"

cat > "$TMP/mD.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = ".onChange(of: bus.reloadTick)"
assert old in s, "没找到重画监听"
open(p, "w", encoding="utf-8").write(s.replace(old, ".onChange(of: bus.reloadTick + 0)", 1))
print("     （登录页不听重画事件了）")
PY
echo "▶ [⑤] 变异 D：登录页不听重画事件"
run_mutation "变异 D" "「登录页必须监听重画」" "$TMP/mD.py"

cat > "$TMP/mE.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = ".onChange(of: bus.data)"
assert old in s, "没找到写值监听"
open(p, "w", encoding="utf-8").write(s.replace(old, ".onChange(of: bus.data.mapValues { $0 })", 1))
print("     （登录页不听写值事件了）")
PY
echo "▶ [⑥] 变异 E：登录页不听写值事件"
run_mutation "变异 E" "「登录页必须监听写值」" "$TMP/mE.py"

cat > "$TMP/mF.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = "await loadRows(preferStation: true)"
new = "await loadRows(preferStation: false)"
assert old in s, "没找到 reloadRows 的取行调用"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （重画时站方行不赢 ⇒ 还是旧菜单）")
PY
echo "▶ [⑦] 变异 F：重画时站方行不赢（看起来接了，其实没生效）"
run_mutation "变异 F" "「重画必须以站方新行为准」" "$TMP/mF.py"

cat > "$TMP/mG.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = """                    var merged = values
                    for (k, v) in incoming { merged[k] = v }
                    values = merged"""
new = """                    _ = incoming"""
assert old in s, "没找到写值并进 values 的那段"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （站方写进来的值不并进表单值）")
PY
echo "▶ [⑧] 变异 G：写值不并进表单值"
run_mutation "变异 G" "「站方写的东西要看得见」" "$TMP/mG.py"

cat > "$TMP/mH.py" <<'PY'
p = "QiReaderLite/Core/LoginEventBus.swift"
s = open(p, encoding="utf-8").read()
old = """        tick += 1
        return tick"""
new = """        tick += 1
        return 1"""
assert old in s, "没找到 nextTick"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （计数恒为 1 ⇒ 第二次事件被同值吞掉 ⇒ 第二次切菜单失灵）")
PY
echo "▶ [⑨] 变异 H：总线计数不递增（★ 只有行为级真跑才抓得到）"
run_mutation "变异 H" "「计数必须单调递增」" "$TMP/mH.py"

cat > "$TMP/mI.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = """            // ── ① ⭐⭐⭐⭐⭐ **站方的「当前状态」卡**"""
new = """            entryRow(icon: "slider.horizontal.3", title: "变量设置", subtitle: nil, expanded: false) {}
            // ── ① ⭐⭐⭐⭐⭐ **站方的「当前状态」卡**"""
assert old in s, "没找到当前状态卡"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （「变量设置」入口行又塞回登录页了）")
PY
echo "▶ [⑩] 变异 I：「变量设置」又塞回登录页（层级放错）"
run_mutation "变异 I" "「变量设置归书源详情面板」" "$TMP/mI.py"

cat > "$TMP/mJ.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceDetailView.swift"
s = open(p, encoding="utf-8").read()
old = 'title: "变量设置"'
new = 'title: "变量"'
assert old in s, "没找到变量设置行"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （详情面板的「变量设置」行被改名/删了）")
PY
echo "▶ [⑪] 变异 J：详情面板不接「变量设置」"
run_mutation "变异 J" "「书源级的事得有地方放」" "$TMP/mJ.py"

cat > "$TMP/mK.py" <<'PY'
p = "LegadoEngine/Sources/ChaiyueReader/Shims/Support/SettingRows.swift"
s = open(p, encoding="utf-8").read()
old = """extension SettingRow where Value == EmptyView {
    init(icon: String? = nil, title: String, chevron: Bool = true, tint: Color? = nil) {
        self.icon = icon
        self.title = title
        self.chevron = chevron
        self.tint = tint
        value = EmptyView()
    }
}

"""
assert old in s, "没找到 vendor 的 EmptyView 扩展"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （vendor 里那个扩展被删了 ⇒ 「不传右侧值」的行编译不过）")
PY
echo "▶ [⑫] 变异 K：把 vendor 里「不传右侧值」的构造删掉（★ CI 实锤过的错）"
run_mutation "变异 K" "「柴阅 vendor 不能漏段」" "$TMP/mK.py"

cat > "$TMP/mL.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceVariablesSheet.swift"
s = open(p, encoding="utf-8").read()
old = ".font(.system(size: 22, weight: .regular, design: .serif))"
new = ".font(.serif(22))"
assert old in s, "没找到系统字体那行"
open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("     （宿主又用了柴阅 internal 的 .serif(22) ⇒ CI 编译不过）")
PY
echo "▶ [⑬] 变异 L：宿主又用柴阅 internal 的 .serif()（★ CI 实锤过的错）"
run_mutation "变异 L" "「宿主不许用柴阅 internal API」" "$TMP/mL.py"

cat > "$TMP/mM.py" <<'PY'
p = "QiReaderLite/Features/Sources/SourceLoginSheet.swift"
s = open(p, encoding="utf-8").read()
old = '                if ((item["type"] as? String) ?? "") == "label" { return nil }\n'
assert old in s, "没找到跳过 label 那行"
open(p, "w", encoding="utf-8").write(s.replace(old, "", 1))
print("     （静态解析又保留 label 了 ⇒ 登录页会冒出一堆输入框）")
PY
echo "▶ [⑮] 变异 M：静态解析不丢 label 行"
run_mutation "变异 M" "「label 行必须丢掉（与柴阅一致）」" "$TMP/mM.py"

echo "▶ [⑫] 复原后必须恢复绿"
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
