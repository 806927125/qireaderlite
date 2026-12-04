#!/usr/bin/env bash
# 变异测试：翻页方式（柴阅五种 + 水波：原生路径 + 网页主题路径）门禁（2026-12-04）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/reader-pageturn.test.js
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
FILES="LegadoEngine/Sources/ChaiyueReaderKit/ReaderStyle.swift LegadoEngine/Sources/ChaiyueReader/ReaderSettings.swift LegadoEngine/Sources/ChaiyueReader/StylePanel.swift LegadoEngine/Sources/ChaiyueReader/PagerController.swift LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift"
for f in $FILES; do cp "$f" "$BAK/$(basename $f)"; done
restore() { for f in $FILES; do cp "$BAK/$(basename $f)" "$f"; done; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -3 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：翻页方式（柴阅五种 + 水波）==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/ReaderSettings.swift'
s=open(p,encoding='utf-8').read()
old='[.curl, .wave, .slide, .scroll, .none, .vertical]'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'[.curl, .slide, .scroll, .none, .vertical]',1))
print('     (选项顺序里把水波删了 ⇒ 面板上根本没有水波)')
PY
echo '▶ 变异 A：选项顺序里删掉水波'
run_mutation '变异 A' 'ordered' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/PagerController.swift'
s=open(p,encoding='utf-8').read()
old='if style == .wave {'
assert s.count(old) == 2, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'if false {',1))
print('     (点按翻页不再走水波 ⇒ 退回平移)')
PY
echo '▶ 变异 B：点按翻页不走水波'
run_mutation '变异 B' '点按接线' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='CIFilter.displacementDistortion()'
assert s.count(old) == 1, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'CIFilter.blendWithMask()',1))
print('     (去掉波前推挤 ⇒ 只剩一道硬边擦除，不是水波)')
PY
echo '▶ 变异 C：去掉波前推挤'
run_mutation '变异 C' '位移滤镜' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReaderKit/ReaderStyle.swift'
s=open(p,encoding='utf-8').read()
old='    case wave\n'
assert s.count(old) == 1, 'anchor d'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (枚举里的水波没了 ⇒ 站方/设置页都拿不到)')
PY
echo '▶ 变异 D：枚举里删掉水波'
run_mutation '变异 D' '枚举' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/StylePanel.swift'
s=open(p,encoding='utf-8').read()
old='case .wave:'
assert s.count(old) == 1, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,'case .curl:',1))
print('     (缩略图预览不再认水波 ⇒ 编译期 switch 漏 case)')
PY
echo '▶ 变异 E：缩略图预览不认水波'
run_mutation '变异 E' '预览' $TMP/e.py

cat > $TMP/f.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='CADisplayLink(target: self'
assert s.count(old) == 1, 'anchor f'
open(p,'w',encoding='utf-8').write(s.replace(old,'Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in }',1))
print('     (不再逐帧驱动 ⇒ 变成一次性动画)')
PY
echo '▶ 变异 F：水波不再逐帧'
run_mutation '变异 F' '逐帧' $TMP/f.py

cat > $TMP/g.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift'
s=open(p,encoding='utf-8').read()
old="if (cfg.turn === 'wave') return post('wave', { forward: !!forward, to: target });"
assert s.count(old) == 1, 'anchor g'
open(p,'w',encoding='utf-8').write(s.replace(old,"if (false) return post('wave', { forward: !!forward, to: target });",1))
print('     (网页主题里点按不再通知原生 ⇒ 又退回平移)')
PY
echo '▶ 变异 G：网页主题点按不走水波'
run_mutation '变异 G' '网页点按' $TMP/g.py

cat > $TMP/h.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift'
s=open(p,encoding='utf-8').read()
old='settings.pageStyle == .wave ? "wave" : '
assert s.count(old) == 1, 'anchor h'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (网页阅读器不再把水波这一档告诉网页 ⇒ 走平移)')
PY
echo '▶ 变异 H：网页阅读器不认水波'
run_mutation '变异 H' '网页配置' $TMP/h.py

cat > $TMP/i.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift'
s=open(p,encoding='utf-8').read()
old="post('wave', { forward: !!forward, to: target })"
assert s.count(old) == 1, 'anchor i'
open(p,'w',encoding='utf-8').write(s.replace(old,"post('wave', { forward: !!forward })",1))
print('     (水波请求不带目标页号 ⇒ 原生不知道让网页滚到哪一页)')
PY
echo '▶ 变异 I：水波请求不带目标页号'
run_mutation '变异 I' 'waveGo' $TMP/i.py

cat > $TMP/j.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift'
s=open(p,encoding='utf-8').read()
old='case "wave":'
assert s.count(old) == 1, 'anchor j'
open(p,'w',encoding='utf-8').write(s.replace(old,'case "waveX":',1))
print('     (原生不再接网页的水波请求 ⇒ 静默无动画)')
PY
echo '▶ 变异 J：原生不接水波请求'
run_mutation '变异 J' '原生接应' $TMP/j.py

cat > $TMP/k.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='renderQueue.async'
assert s.count(old) == 1, 'anchor k'
open(p,'w',encoding='utf-8').write(s.replace(old,'DispatchQueue.main.async',1))
print('     (渲染又回到主线程 ⇒ 每帧几十毫秒、只剩 6~7 帧)')
PY
echo '▶ 变异 K：渲染回到主线程'
run_mutation '变异 K' '后台渲染' $TMP/k.py

cat > $TMP/l.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='let next = max(shown + 1, min(want, producedIndex()))'
assert s.count(old) == 1, 'anchor l'
open(p,'w',encoding='utf-8').write(s.replace(old,'let next = frameCount - 1',1))
print('     (不再按帧播 ⇒ 直接跳到最后一帧)')
PY
echo '▶ 变异 L：只渲染一帧'
run_mutation '变异 L' '按帧播' $TMP/l.py

cat > $TMP/n.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='forward\n            ? 0.92 - 0.54 * progress - 0.55 * rush * rush\n            : 0.08 + 0.54 * progress + 0.55 * rush * rush'
assert s.count(old) == 1, 'anchor n'
new='forward\n            ? 0.08 + 0.54 * progress + 0.55 * rush * rush\n            : 0.92 - 0.54 * progress - 0.55 * rush * rush'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (方向反了 ⇒ 前进时新页从左边揭开，和参考视频正好相反)')
PY
echo '▶ 变异 N：波前方向反了'
run_mutation '变异 N' '方向' $TMP/n.py

cat > $TMP/o.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='let shiftNew = sgn * pullNew * w * nearNew'
assert s.count(old) == 1, 'anchor o'
open(p,'w',encoding='utf-8').write(s.replace(old,'let shiftNew = -sgn * pullNew * w * nearNew',1))
print('     (新页位移方向和旧页一样了 ⇒ 波前两侧不再被吸向波前，水波感没了)')
PY
echo '▶ 变异 O：新页位移方向反了'
run_mutation '变异 O' '新页位移' $TMP/o.py

cat > $TMP/p.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='let settle = 1 - waveSmoothstep((progress - 0.86) / 0.14)'
assert s.count(old) == 1, 'anchor p'
open(p,'w',encoding='utf-8').write(s.replace(old,'let settle = 1.0',1))
print('     (末段位移不收 0 ⇒ 最后一帧不是新页原图，翻完会跳一下)')
PY
echo '▶ 变异 P：末段不落定'
run_mutation '变异 P' '落定' $TMP/p.py

cat > $TMP/q.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='private let duration: Double = 1.2'
assert s.count(old) == 1, 'anchor q'
open(p,'w',encoding='utf-8').write(s.replace(old,'private let duration: Double = 0.4',1))
print('     (时长退回 0.4 秒 ⇒ 太快，参考视频里一次是 1.1~1.35 秒)')
PY
echo '▶ 变异 Q：时长退回 0.4 秒'
run_mutation '变异 Q' '时长' $TMP/q.py

cat > $TMP/m.py <<'PY'
p='LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift'
s=open(p,encoding='utf-8').read()
old='        shown = next\n'
assert s.count(old) == 1, 'anchor m'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (显示完不推进帧号 ⇒ 永远停在第 1 帧，2 秒后被看门狗收尾)')
PY
echo '▶ 变异 M：显示完不推进帧号'
run_mutation '变异 M' '推进帧号' $TMP/m.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
