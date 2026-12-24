#!/usr/bin/env bash
# ⭐⭐⭐ 变异测试：MotionEngine 动画引擎门禁（2026-12-20 动画引擎 1B/2A/2B/2C/950 修复）⭐⭐⭐
#   十八个变异 = 十八种「把引擎改回去/改坏」：
#     A 删 CardAppear 的引擎调用 / B 删隔一帧 / C 改 cardAppear 签名
#     D 往 ExploreView 塞 withAnimation / E 阈值改 0（恒定降档）
#     F 给引擎加 .blur / G 删一条 Trace 打点 / H 把 cardEnter 塞进 CA 登记表
#     I 改坏 reduceMotion ⇒ instant 规则 / J 摘 BlockAppear 的 CA 分支（2A）
#     K 让未登记 kind 碰 CA（2A）/ L 写死 transformOnly=false（2B）
#     M transformOnly 分支挂回 opacity（2B）/ N 短路单 kind 回退通道（2C 行为件）
#     O instant 不置 nil 曲线（2C 行为件）/ P 宿主解析拆掉 hasContent（950 根因）
#     Q 把 tabBump 塞回 caEnabled（950 真机回退被撤销）
#     R transformOnly 分支把上浮加回去（2026-12-24 用户：「先出现再往上弹」）
#   每个变异后门禁**必须红**；复原后必须绿。
# ⚠️ 会真的改源码 ⇒ 跑之前必须 commit（run-all-gates 有脏树守卫）
set -uo pipefail
cd "$(dirname "$0")/.."
GATE=test/motion-engine.test.js
MO=QiReaderLite/App/Motion.swift
PO=QiReaderLite/App/MotionPolicy.swift
EN=QiReaderLite/App/MotionEngine.swift
CA=QiReaderLite/App/MotionBackendCoreAnimation.swift
EV=QiReaderLite/Features/Explore/ExploreView.swift
TMP=$(mktemp -d); BAK=$TMP/b; mkdir -p $BAK
cp $MO $BAK/mo; cp $PO $BAK/po; cp $EN $BAK/en; cp $CA $BAK/ca; cp $EV $BAK/ev
restore() { cp $BAK/mo $MO; cp $BAK/po $PO; cp $BAK/en $EN; cp $BAK/ca $CA; cp $BAK/ev $EV; }
trap 'restore; rm -rf $TMP' EXIT
pass=0; fail=0
ok() { if [ "$1" = 0 ]; then pass=$((pass+1)); echo '  ✓' $2; else fail=$((fail+1)); echo '  ✗' $2; fi; }
run_mutation() {
  python3 "$3" || { ok 1 "$1：变异脚本自己跑挂了"; return; }
  if node $GATE > $TMP/out.txt 2>&1; then ok 1 "$1 后门禁还是绿的（假绿）";
  else ok 0 "$1 后门禁红了"; grep -E '✗' $TMP/out.txt | head -3 | sed 's/^/     /'; fi
  restore
}
echo '=== 变异测试：MotionEngine 动画引擎 G1–G7 ==='
if node $GATE > $TMP/base.txt 2>&1; then ok 0 '基线：门禁通过'; else ok 1 '基线不绿'; tail -20 $TMP/base.txt; echo "通过 $pass / 失败 $fail"; exit 1; fi

cat > $TMP/a.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='        let decision = MotionEngine.play(kind: .cardEnter, animation: anim)\n'
assert old in s, 'anchor a'
open(p,'w',encoding='utf-8').write(s.replace(old,'',1))
print('     (CardAppear 不再经过引擎 ⇒ G1 必须红)')
PY
echo '▶ 变异 A：删 CardAppear 的 MotionEngine 调用'
run_mutation '变异 A' 'G1 引擎接入' $TMP/a.py

cat > $TMP/b.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {'
assert old in s, 'anchor b'
open(p,'w',encoding='utf-8').write(s.replace(old,'{',1))
print('     (CardAppear 隔一帧被删 ⇒ 滚动事务里动画被吞 ⇒ G1/I4① 必须红)')
PY
echo '▶ 变异 B：删 CardAppear 的 asyncAfter 0.02'
run_mutation '变异 B' 'G1 隔一帧' $TMP/b.py

cat > $TMP/c.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='rise: CGFloat = 26'
assert old in s, 'anchor c'
open(p,'w',encoding='utf-8').write(s.replace(old,'rise: CGFloat = 27',1))
print('     (cardAppear 公开签名被改 ⇒ I3/G1 必须红)')
PY
echo '▶ 变异 C：改 cardAppear 签名'
run_mutation '变异 C' 'G1 签名' $TMP/c.py

cat > $TMP/d.py <<'PY'
p='QiReaderLite/Features/Explore/ExploreView.swift'
s=open(p,encoding='utf-8').read()
old='import SwiftUI'
assert old in s, 'anchor d'
new=old+'\nfunc _mutWA() { withAnimation { } }'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (白名单外出现 withAnimation ⇒ G2 必须红)')
PY
echo '▶ 变异 D：往 ExploreView 塞 withAnimation'
run_mutation '变异 D' 'G2 白名单' $TMP/d.py

cat > $TMP/e.py <<'PY'
p='QiReaderLite/App/MotionPolicy.swift'
s=open(p,encoding='utf-8').read()
old='static let dropThreshold = 0.25'
assert old in s, 'anchor e'
open(p,'w',encoding='utf-8').write(s.replace(old,'static let dropThreshold = 0.0',1))
print('     (阈值 0 ⇒ 恒定降档 ⇒ G3 静态 + 探针① 必须红)')
PY
echo '▶ 变异 E：dropThreshold 改 0（恒定降档）'
run_mutation '变异 E' 'G3 默认 full' $TMP/e.py

cat > $TMP/f.py <<'PY'
p='QiReaderLite/App/MotionEngine.swift'
s=open(p,encoding='utf-8').read()
s+='\nextension View { func _mutBlur() -> some View { blur(radius: 2) } }\n'
open(p,'w',encoding='utf-8').write(s)
print('     (引擎里出现 .blur ⇒ I2/G4 必须红)')
PY
echo '▶ 变异 F：给引擎加 .blur'
run_mutation '变异 F' 'G4 禁 blur' $TMP/f.py

cat > $TMP/g.py <<'PY'
p='QiReaderLite/App/MotionEngine.swift'
s=open(p,encoding='utf-8').read()
old='''        let cost = Date().timeIntervalSince(start)
        MotionTrace.shared.record(kind: kind, tier: r.tier, backend: r.backend, cost: cost)
'''
new='''        let cost = Date().timeIntervalSince(start)
'''
assert old in s, 'anchor g'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (正常路径不打点 ⇒ G5 必须红)')
PY
echo '▶ 变异 G：删一条 Trace 打点'
run_mutation '变异 G' 'G5 打点覆盖' $TMP/g.py

cat > $TMP/h.py <<'PY'
p='QiReaderLite/App/MotionPolicy.swift'
s=open(p,encoding='utf-8').read()
old='[.blockEnter, .tabBump, .shimmer]'
assert old in s, 'anchor h'
open(p,'w',encoding='utf-8').write(s.replace(old,'[.blockEnter, .tabBump, .shimmer, .cardEnter]',1))
print('     (cardEnter 被塞进 CA 登记表 ⇒ G6 静态 + 探针⑥ 必须红)')
PY
echo '▶ 变异 H：把 cardEnter 塞进 CA 登记表'
run_mutation '变异 H' 'G6 登记表' $TMP/h.py

cat > $TMP/i.py <<'PY'
p='QiReaderLite/App/MotionPolicy.swift'
s=open(p,encoding='utf-8').read()
old='if inputs.reduceMotion { return (.instant, .swiftUI) }'
assert old in s, 'anchor i'
open(p,'w',encoding='utf-8').write(s.replace(old,'if inputs.reduceMotion { return (.full, .swiftUI) }',1))
print('     (无障碍不再全关 ⇒ I5/G7 探针② 必须红)')
PY
echo '▶ 变异 I：改坏 reduceMotion ⇒ instant 规则'
run_mutation '变异 I' 'G7 无障碍规则' $TMP/i.py

cat > $TMP/j.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='if decision.backend == .coreAnimation {'
assert old in s, 'anchor j'
open(p,'w',encoding='utf-8').write(s.replace(old,'if false {',1))
print('     (BlockAppear 的 CA 分支被摘 ⇒ 2A 接线 ⇒ G6 必须红)')
PY
echo '▶ 变异 J：摘掉 BlockAppear 的 CA 分支'
run_mutation '变异 J' 'G6 2A 接线' $TMP/j.py

cat > $TMP/k.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='        let decision = MotionEngine.play(kind: .cardEnter, animation: anim)\n'
assert old in s, 'anchor k'
new=old+'        let _ = decision.backend == .coreAnimation\n'
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (未登记的 cardEnter 碰了 CA ⇒ G6 防半成品 ⇒ 必须红)')
PY
echo '▶ 变异 K：让未登记 kind（cardEnter）碰 CA'
run_mutation '变异 K' 'G6 未登记不碰 CA' $TMP/k.py

cat > $TMP/l.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='transformOnly = decision.tier == .transformOnly && MotionEngine.flags.cardTransformOnly'
assert old in s, 'anchor l'
open(p,'w',encoding='utf-8').write(s.replace(old,'transformOnly = false',1))
print('     (transformOnly 判定被写死 false ⇒ 2B 实时判定 ⇒ 必须红)')
PY
echo '▶ 变异 L：写死 transformOnly = false'
run_mutation '变异 L' '2B 实时判定' $TMP/l.py

cat > $TMP/m.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='''            triggers(content
                .scaleEffect(shown ? 1 : startScale))'''
assert old in s, 'anchor m'
new='''            triggers(content
                .opacity(shown ? 1 : 0)
                .scaleEffect(shown ? 1 : startScale))'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (transformOnly 分支又挂回 opacity ⇒ 离屏合成组回来了 ⇒ 必须红)')
PY
echo '▶ 变异 M：transformOnly 分支挂回 opacity'
run_mutation '变异 M' '2B 去 opacity' $TMP/m.py

cat > $TMP/r.py <<'PY'
p='QiReaderLite/App/Motion.swift'
s=open(p,encoding='utf-8').read()
old='''            triggers(content
                .scaleEffect(shown ? 1 : startScale))'''
assert old in s, 'anchor r'
new='''            triggers(content
                .offset(y: shown ? 0 : rise)
                .scaleEffect(shown ? 1 : startScale))'''
open(p,'w',encoding='utf-8').write(s.replace(old,new,1))
print('     (transformOnly 分支又把上浮 offset 加回去 ⇒ 又变成「先出现再往上弹」⇒ 必须红)')
PY
echo '▶ 变异 R：transformOnly 分支把上浮加回去（2026-12-24 用户反馈）'
run_mutation '变异 R' '先出现再往上弹' $TMP/r.py

cat > $TMP/n.py <<'PY'
p='QiReaderLite/App/MotionEngine.swift'
s=open(p,encoding='utf-8').read()
old='guard flags.enabledKinds.contains(kind) else {'
assert old in s, 'anchor n'
open(p,'w',encoding='utf-8').write(s.replace(old,'guard flags.enabledKinds.contains(kind) || true else {',1))
print('     (单 kind 回退通道被短路 ⇒ 摘掉 enabledKinds 也降档 ⇒ 2C 探针⑤ 必须红)')
PY
echo '▶ 变异 N：短路单 kind 回退通道（|| true）'
run_mutation '变异 N' '2C 回退通道' $TMP/n.py

cat > $TMP/o.py <<'PY'
p='QiReaderLite/App/MotionEngine.swift'
s=open(p,encoding='utf-8').read()
old='anim = nil'
assert old in s, 'anchor o'
open(p,'w',encoding='utf-8').write(s.replace(old,'anim = animation',1))
print('     (instant 不再置 nil 曲线 ⇒ 极端降档/无障碍仍带动画 ⇒ 2C 探针⑥⑦ 必须红)')
PY
echo '▶ 变异 O：instant 不置 nil 曲线'
run_mutation '变异 O' '2C instant 置 nil' $TMP/o.py

cat > $TMP/p.py <<'PY'
p='QiReaderLite/App/MotionBackendCoreAnimation.swift'
s=open(p,encoding='utf-8').read()
old=', hasContent(v) {'
assert old in s, 'anchor p'
open(p,'w',encoding='utf-8').write(s.replace(old,' {',1))
print('     (宿主解析回到光尺寸匹配 ⇒ 空容器当宿主 = 949 根因 ⇒ 宿主探针① 必须红)')
PY
echo '▶ 变异 P：宿主解析拆掉 hasContent（回到 949 缺陷）'
run_mutation '变异 P' '950 宿主有内容' $TMP/p.py

cat > $TMP/q.py <<'PY'
p='QiReaderLite/App/MotionEngine.swift'
s=open(p,encoding='utf-8').read()
old='var caEnabled: Set<MotionKind> = [.blockEnter, .shimmer]'
assert old in s, 'anchor q'
open(p,'w',encoding='utf-8').write(s.replace(old,'var caEnabled: Set<MotionKind> = [.blockEnter, .tabBump, .shimmer]',1))
print('     (tabBump 被塞回 caEnabled ⇒ 949 真机回退被撤销 ⇒ G6 钉 + 探针② 必须红)')
PY
echo '▶ 变异 Q：把 tabBump 塞回 caEnabled'
run_mutation '变异 Q' '950 tabBump 回退' $TMP/q.py

echo '▶ 复原后必须恢复绿'
restore
if node $GATE > $TMP/after.txt 2>&1; then ok 0 '复原后门禁恢复绿'; else ok 1 '复原后仍红'; tail -20 $TMP/after.txt; fi
echo
echo "通过 $pass / 失败 $fail"
[ $fail -eq 0 ] || exit 1
exit 0