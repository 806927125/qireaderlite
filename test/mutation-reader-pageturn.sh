#!/usr/bin/env bash
# 变异测试：翻页方式（柴阅五种 + 水波：原生路径 + 网页主题路径）门禁（2026-12-04 重做）
# ⚠️ 水波这一轮改成 CPU 逐像素渲染 + 跟手，变异锚点全部跟着换
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/reader-pageturn.test.js
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
FILES="LegadoEngine/Sources/ChaiyueReaderKit/ReaderStyle.swift LegadoEngine/Sources/ChaiyueReader/ReaderSettings.swift LegadoEngine/Sources/ChaiyueReader/StylePanel.swift LegadoEngine/Sources/ChaiyueReader/PagerController.swift LegadoEngine/Sources/ChaiyueReader/WaveTurnView.swift LegadoEngine/Sources/ChaiyueReader/StaggerTurnView.swift LegadoEngine/Sources/ChaiyueReader/WebReaderRuntime.swift LegadoEngine/Sources/ChaiyueReader/WebReaderEngine.swift"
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
mut() { # $1 标签  $2 说明  $3 文件  $4 旧  $5 新
  printf '%s' "$4" > $TMP/old.txt
  printf '%s' "$5" > $TMP/new.txt
  cat > $TMP/m.py <<'PY'
import io, sys
p = sys.argv[1]
old = io.open(sys.argv[2], encoding='utf-8').read()
new = io.open(sys.argv[3], encoding='utf-8').read()
s = io.open(p, encoding='utf-8').read()
assert s.count(old) >= 1, 'anchor not found'
io.open(p, 'w', encoding='utf-8').write(s.replace(old, new, 1))
PY
  echo "▶ $1"
  if python3 $TMP/m.py "$3" $TMP/old.txt $TMP/new.txt; then
    if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
    else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -3 | sed 's/^/     /'; fi
  else
    ok 1 "$1：变异脚本自己跑挂了"
  fi
  echo "     ($2)"
  restore
}

echo '=== 变异测试：翻页方式（柴阅五种 + 水波）==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

SRC=LegadoEngine/Sources/ChaiyueReader
mut '变异 A' '选项顺序里把水波删了 ⇒ 面板上根本没有水波' \
  "$SRC/ReaderSettings.swift" '[.curl, .wave, .stagger, .slide, .scroll, .none, .vertical]' '[.curl, .stagger, .slide, .scroll, .none, .vertical]'
mut '变异 B' '点按翻页不再走水波 ⇒ 退回平移' \
  "$SRC/PagerController.swift" 'if style == .wave {
            runWave(target: target, forward: forward)' 'if false {
            runWave(target: target, forward: forward)'
mut '变异 C' '旧页不再被吸向波前 ⇒ 波前左侧纹丝不动，没有水波' \
  "$SRC/WaveTurnView.swift" 'tabDxOld[i] = Int32((-sgn * pullOld' 'tabDxOld[i] = Int32((0 * pullOld'
mut '变异 D' '枚举里的水波没了 ⇒ 站方/设置页都拿不到' \
  'LegadoEngine/Sources/ChaiyueReaderKit/ReaderStyle.swift' '    case wave
' ''
mut '变异 E' '缩略图预览不再认水波 ⇒ 编译期 switch 漏 case' \
  "$SRC/StylePanel.swift" 'case .wave:' 'case .curl:'
mut '变异 F' '不再逐帧驱动 ⇒ 变成一次性动画' \
  "$SRC/WaveTurnView.swift" 'CADisplayLink(target: self' 'Timer.scheduledTimer(withTimeInterval: 0.016, repeats: true) { _ in }'
mut '变异 G' '网页主题里点按不再通知原生 ⇒ 又退回平移' \
  "$SRC/WebReaderRuntime.swift" "if (cfg.turn === 'wave') return post('wave'" "if (false) return post('wave'"
mut '变异 H' '网页阅读器不再把水波这一档告诉网页 ⇒ 走平移' \
  "$SRC/WebReaderEngine.swift" 'settings.pageStyle == .wave ? "wave" : ' ''
mut '变异 I' '水波请求不带目标页号 ⇒ 原生不知道让网页滚到哪一页' \
  "$SRC/WebReaderRuntime.swift" "post('wave', { forward: !!forward, to: target })" "post('wave', { forward: !!forward })"
mut '变异 J' '原生不再接网页的水波请求 ⇒ 静默无动画' \
  "$SRC/WebReaderEngine.swift" 'case "wave":' 'case "waveX":'
mut '变异 K' '渲染又回到主线程 ⇒ 每帧十几毫秒、只剩 6~7 帧' \
  "$SRC/WaveTurnView.swift" 'renderQueue.async' 'DispatchQueue.main.async'
mut '变异 L' '拖动时波前不再跟手指 ⇒ 退回「不跟手」' \
  "$SRC/PagerController.swift" 'waveView?.drag(to: waveFront)' ''
mut '变异 M' '松手不再决定补完还是退回 ⇒ 拖到一半就卡住' \
  "$SRC/PagerController.swift" 'waveView.release(commit:' 'waveView.finishNow(); _ = ('
mut '变异 X' '取消时也翻页 ⇒ 拖回起点页码却变了' \
  "$SRC/PagerController.swift" 'waveView = nil
            // 拖回起点就是取消：页码不能动
            if committed {
                topPage.configure(target, model: model)
                model.didShow(target)
            }' 'waveView = nil
            // 拖回起点就是取消：页码不能动
            if true {
                topPage.configure(target, model: model)
                model.didShow(target)
            }'
mut '变异 Y' '取消时网页落回目标页 ⇒ 停在截图用的邻页' \
  "$SRC/WebReaderEngine.swift" 'engine.call("land", waveFrom)' 'engine.call("land", waveTarget ?? 0)'
mut '变异 Z' '截图看门狗把慢拖掐掉 ⇒ 拖到一半水波没了' \
  "$SRC/WebReaderEngine.swift" 'self.waveBusy, self.waveView == nil else { return }' 'self.waveBusy else { return }'
mut '变异 L2' '拖动路径不建逐帧驱动 ⇒ 松手后没人推进，盖层永远留着' \
  "$SRC/WaveTurnView.swift" '        guard !done else { return }
        ensureLink()
        settling = false' '        guard !done else { return }
        settling = false'
mut '变异 C1' '覆盖又映射回 slide ⇒ 覆盖变平移' \
  "$SRC/WebReaderEngine.swift" 'settings.pageStyle == .slide ? "cover" : "slide"' 'settings.pageStyle == .slide ? "slide" : "slide"'
mut '变异 C2' '旧页又垫回网页下面 ⇒ 变成新页滑进来盖住旧页（方向反了）' \
  "$SRC/WebReaderEngine.swift" 'host.view.addSubview(cover)
                self.coverView = cover' 'host.view.insertSubview(cover, belowSubview: self.engine.webView)
                self.coverView = cover'
mut '变异 C4' '补完时旧页不滑出屏幕 ⇒ 卡在半路' \
  "$SRC/WebReaderEngine.swift" 'commit ? (coverForward ? -width : width) : 0' 'commit ? 0 : 0'
mut '变异 C3' '「无」的兜底去掉 ⇒ 横向一划没反应' \
  "$SRC/WebReaderRuntime.swift" "cfg.turn === 'wave' || cfg.turn === 'none'" "cfg.turn === 'wave'"
mut '变异 S2' '暗线又放宽到 0.06 ⇒ 整条压暗带 16.7% 屏宽' \
  "$SRC/WaveTurnView.swift" 'let shadeEnv = 0.010' 'let shadeEnv = 0.06'
mut '变异 G1' '错位从选项顺序里删了 ⇒ 面板上根本没有错位' \
  "$SRC/ReaderSettings.swift" '[.curl, .wave, .stagger, .slide, .scroll, .none, .vertical]' '[.curl, .wave, .slide, .scroll, .none, .vertical]'

mut '变异 G2' '错位的延迟公式改掉 ⇒ 各带不再错开起跑' \
  "$SRC/StaggerTurnView.swift" '0.03 + y * 0.34 + sin(Double(i) * 1.33) * 0.12 + sin(y * 6.2) * 0.05' '0.03'

mut '变异 G3' '错位拖动路径不建逐帧驱动 ⇒ 松手后没人推进，盖层永远留着' \
  "$SRC/StaggerTurnView.swift" '    private func ensureLink() {' '    private func ensureLinkDisabled() {'
mut '变异 G4' '网页运行时不再认错位这一档 ⇒ 退回平移' \
  "$SRC/WebReaderRuntime.swift" "if (cfg.turn === 'stagger') return post('stagger'" "if (false) return post('stagger'"

mut '变异 N' '波前方向反了 ⇒ 前进时新页从左边揭开，和参考视频正好相反' \
  "$SRC/WaveTurnView.swift" 'startFront = forward ? 1.0 : 0.0' 'startFront = forward ? 0.0 : 1.0'
mut '变异 O' '新页位移方向和旧页一样了 ⇒ 波前两侧不再被吸向波前' \
  "$SRC/WaveTurnView.swift" 'tabDxNew[i] = Int32((sgn * pullNew' 'tabDxNew[i] = Int32((-sgn * pullNew'
mut '变异 P' '末段位移不收 0 ⇒ 最后一帧不是新页原图，翻完会跳一下' \
  "$SRC/WaveTurnView.swift" 'let amp = smooth(dir * (front - endFront) / 0.35)' 'let amp = 1.0'
mut '变异 Q' '时长退回 0.4 秒 ⇒ 太快，参考视频里一次是 1.1~1.35 秒' \
  "$SRC/WaveTurnView.swift" 'fullDuration: Double = 1.2' 'fullDuration: Double = 0.4'
mut '变异 R' '纵向水波没了 ⇒ 文字和页脚进度条不再荡起来，只剩横向推挤' \
  "$SRC/WaveTurnView.swift" 'sin(2 * Double.pi * u / rippleLen - phase)' 'sin(0.0)'
mut '变异 S' '波前那道暗线没了 ⇒ 少一层水面的波峰' \
  "$SRC/WaveTurnView.swift" 'tabShade[i] = Int32(min(max(shade * 256, 0), 256))' 'tabShade[i] = 256'
mut '变异 T' '网页拖动不再告诉原生「这是跟手」' \
  "$SRC/WebReaderRuntime.swift" "phase: 'drag'" "phase: 'tap'"
mut '变异 U' '原生不接跟手消息 ⇒ 拖动时波前不动' \
  "$SRC/WebReaderEngine.swift" 'case "waveDrag":' 'case "waveDragX":'
mut '变异 V' '像素预算放到 900 万 ⇒ 每帧取样几十毫秒，动画掉成几帧' \
  "$SRC/WaveTurnView.swift" '1_400_000' '9_000_000'
mut '变异 W' '又把那个真机上位移为 0 的滤镜请回来 ⇒ 回到「只有软边擦除」' \
  "$SRC/WaveTurnView.swift" 'let out = outPixels' 'let _ = CIFilter.displacementDistortion()
        let out = outPixels'

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
