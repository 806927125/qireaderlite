#!/usr/bin/env bash
# ⭐⭐⭐ 变异测试：深空背景 CA 直驱门禁（build 1052 · 2026-12-27）⭐⭐⭐
#   十二个变异 = 十二种「把背景改回去 / 砍动画 / 把每帧活加回来 / 漏掉无障碍」：
#     A 无限循环改一次（repeatCount = 1） / B 摘 autoreverses
#     C 漂移幅度砍成 0（改 layer 的 from/to） / D 把 TimelineView 塞回背景
#     E 无障碍分支短路（if reduce ⇒ if false）/ F 摘掉签名守卫（每帧重挂动画）
#     G 背景又读 ScrollGate（滚动冻结回来）/ H 换掉闪烁星图种子
#     I BackdropMotion 把 driftX 改小 / J BackdropMotion 把三颗相位改成一样
#     K 摘掉缩放动画通道（transform.scale）/ L 不监听无障碍开关变化
#   每个变异后门禁**必须红**；复原后必须绿。
# ⚠️ 会真的改源码 ⇒ 跑之前必须 commit（run-all-gates 有脏树守卫）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/backdrop-ca.test.js
LAYER=QiReaderLite/App/TerminalBackdropLayer.swift
THEME=QiReaderLite/App/TerminalTheme.swift
CORE=QiReaderLite/Core/BackdropMotion.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p "$BAK"
cp "$LAYER" "$BAK/layer"; cp "$THEME" "$BAK/theme"; cp "$CORE" "$BAK/core"
restore() { cp "$BAK/layer" "$LAYER"; cp "$BAK/theme" "$THEME"; cp "$BAK/core" "$CORE"; }
trap 'restore; rm -rf "$TMP"' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > "$TMP/out.txt" 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' "$TMP/out.txt" | head -3 | sed 's/^/     /'; fi
  restore
}

echo '=== 变异测试：深空背景 CA 直驱（test/backdrop-ca.test.js）==='
if node $GATE > "$TMP/base.txt" 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 "$TMP/base.txt"; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > "$TMP/a.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='a.repeatCount = .infinity'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'a.repeatCount = 1',1))
PY
echo '▶ 变异 A：无限循环改一次（动画只播半程）'
run_mutation '变异 A' '② 无限循环' "$TMP/a.py"

cat > "$TMP/b.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='a.autoreverses = true'
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'a.autoreverses = false',1))
PY
echo '▶ 变异 B：摘掉 autoreverses（不折返）'
run_mutation '变异 B' '② autoreverses' "$TMP/b.py"

cat > "$TMP/c.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='to: baseX + CGFloat(BackdropMotion.driftX),'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'to: baseX + CGFloat(0),',1))
PY
echo '▶ 变异 C：把 X 漂移幅度砍成 0'
run_mutation '变异 C' '② 漂移幅度' "$TMP/c.py"

cat > "$TMP/d.py" <<'PY'
p='QiReaderLite/App/TerminalTheme.swift'
s=open(p,encoding='utf-8').read()
old='            TerminalBackdropField(isDark: scheme == .dark)\n                .ignoresSafeArea()'
assert old in s, 'anchor d'
new='            TimelineView(.animation) { _ in EmptyView() }\n                .ignoresSafeArea()'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
PY
echo '▶ 变异 D：把 TimelineView 每帧重算塞回背景'
run_mutation '变异 D' '① 禁 TimelineView' "$TMP/d.py"

cat > "$TMP/e.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='        if reduce {'
assert old in s, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,'        if false {',1))
PY
echo '▶ 变异 E：无障碍分支短路（减弱动态效果不再静态）'
run_mutation '变异 E' '⑤ reduceMotion 分支' "$TMP/e.py"

cat > "$TMP/f.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='        guard sig != lastSignature else { return }\n'
assert old in s, 'anchor f'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
PY
echo '▶ 变异 F：摘掉签名守卫（layout 每次重挂动画）'
run_mutation '变异 F' '⑤ 签名守卫' "$TMP/f.py"

cat > "$TMP/g.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='    private var lastSignature = ""'
assert old in s, 'anchor g'
new=old+'\n    private var pausedByScroll: Bool { ScrollGate.shared.depth > 0 }'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
PY
echo '▶ 变异 G：背景又去读 ScrollGate（滚动冻结回来）'
run_mutation '变异 G' '④ 滚动不冻结' "$TMP/g.py"

cat > "$TMP/h.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='seed: 0x85EBCA6B24C27929'
assert old in s, 'anchor h'
open(p,'w',encoding='utf-8').write(s.replace(old,'seed: 0x11',1))
PY
echo '▶ 变异 H：换掉闪烁星图种子（星点位置变了）'
run_mutation '变异 H' '③ 星图种子' "$TMP/h.py"

cat > "$TMP/i.py" <<'PY'
p='QiReaderLite/Core/BackdropMotion.swift'
s=open(p,encoding='utf-8').read()
old='static let driftX: Double = 26'
assert old in s, 'anchor i'
open(p,'w',encoding='utf-8').write(s.replace(old,'static let driftX: Double = 12',1))
PY
echo '▶ 变异 I：BackdropMotion 把 driftX 砍到 12'
run_mutation '变异 I' '⑥ 幅度单一真相' "$TMP/i.py"

cat > "$TMP/j.py" <<'PY'
p='QiReaderLite/Core/BackdropMotion.swift'
s=open(p,encoding='utf-8').read()
old='static let orbPhases: [Double] = [0.0, 0.34, 0.68]'
assert old in s, 'anchor j'
open(p,'w',encoding='utf-8').write(s.replace(old,'static let orbPhases: [Double] = [0.0, 0.0, 0.0]',1))
PY
echo '▶ 变异 J：三颗光球退回同相位（质量升级被撤）'
run_mutation '变异 J' '⑥ 相位错开' "$TMP/j.py"

cat > "$TMP/k.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='''                l.add(loopAnimation(keyPath: "transform.scale",
                                    from: 1.0,
                                    to: 1.0 + CGFloat(BackdropMotion.scaleRise),
                                    halfDuration: half, offset: offset, begin: now),
                      forKey: "driftScale")
'''
assert old in s, 'anchor k'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
PY
echo '▶ 变异 K：摘掉缩放动画通道（动画被砍）'
run_mutation '变异 K' '② 缩放通道' "$TMP/k.py"

cat > "$TMP/l.py" <<'PY'
p='QiReaderLite/App/TerminalBackdropLayer.swift'
s=open(p,encoding='utf-8').read()
old='name: UIAccessibility.reduceMotionStatusDidChangeNotification,'
assert old in s, 'anchor l'
open(p,'w',encoding='utf-8').write(s.replace(old,'name: Notification.Name("qr.mut"),',1))
PY
echo '▶ 变异 L：不监听无障碍开关变化'
run_mutation '变异 L' '⑤ 无障碍监听' "$TMP/l.py"

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > "$TMP/after.txt" 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 "$TMP/after.txt"; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0
