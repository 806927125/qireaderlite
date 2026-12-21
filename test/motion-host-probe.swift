import Foundation

// ══════════════════════════════════════════════════════════════════
//  CA 宿主解析行为探针（build950 修复：空容器不当宿主）
//  ⚠️ 由 test/motion-engine.test.js 复制为 main.swift，与
//    **抽出的真 resolveHostLayer + hasContent** + UIView/CALayer/UIWindow 桩
//    一起 swiftc 真编真跑。桩只替身 UIKit 层级面——解析逻辑逐字真代码。
//  ⚠️ 钉的行为：background 探针自己的空容器（同尺寸但只包着探针）
//    绝不能当宿主（949 真机「切 tab 动画没了」根因）；找不到 ⇒ nil ⇒ 回退 SwiftUI。
// ══════════════════════════════════════════════════════════════════

var pass = 0, fail = 0
func ok(_ c: Bool, _ m: String) {
    if c { pass += 1; print("  ✓ " + m) } else { fail += 1; print("  ✗ " + m) }
}
func view(_ w: CGFloat, _ h: CGFloat) -> UIView {
    let v = UIView()
    v.bounds = CGRect(x: 0, y: 0, width: w, height: h)
    return v
}
func resolve(_ probe: UIView) -> CALayer? {
    MotionBackendCoreAnimation.resolveHostLayer(from: probe)
}

// ① 空过路容器链（同尺寸、只包探针）必须跳过 ⇒ 找到真正有内容的宿主
let probe1 = view(300, 200)
let bgHost = view(300, 200)      // background 自己的容器：同尺寸但空
let wrapper = view(300, 200)     // 又一层空包装
let contentHost = view(300, 200) // 真宿主：有绘制
contentHost.layer.contents = NSObject()
bgHost.add(probe1); wrapper.add(bgHost); contentHost.add(wrapper)
ok(resolve(probe1) === contentHost.layer,
   "① 空容器链跳过 ⇒ 命中有内容的宿主（949 根因）")

// ② 一路全空直到窗口 ⇒ nil（回退 SwiftUI，绝不动空气）
let probe2 = view(300, 200)
let c1 = view(300, 200), c2 = view(300, 200)
let win2 = UIWindow()
win2.bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
win2.layer.contents = NSObject()
c1.add(probe2); c2.add(c1); win2.add(c2)
ok(resolve(probe2) == nil, "② 全空到窗口 ⇒ nil ⇒ 回退")

// ③ 尺寸不匹配的层（哪怕有内容）必须跳过
let probe3 = view(300, 200)
let big = view(320, 400); big.layer.contents = NSObject()
let host3 = view(300, 200); host3.layer.contents = NSObject()
big.add(probe3); host3.add(big)
ok(resolve(probe3) === host3.layer, "③ 尺寸不匹配跳过 ⇒ 命中同尺寸宿主")

// ④ 窗口层即使尺寸匹配且有内容也绝不拿（防整屏乱动）
let probe4 = view(300, 200)
let win4 = UIWindow()
win4.bounds = CGRect(x: 0, y: 0, width: 300, height: 200)
win4.layer.contents = NSObject()
win4.add(probe4)
ok(resolve(probe4) == nil, "④ 窗口 ⇒ nil（尺寸/内容都不救）")

// ⑤ 多子视图 ⇒ 算有内容（内容 + background 容器同居的宿主）
let probe5 = view(300, 200)
let bg5 = view(300, 200)
let host5 = view(300, 200)
bg5.add(probe5); host5.add(bg5); host5.add(view(10, 10))
ok(resolve(probe5) === host5.layer, "⑤ 多子视图宿主命中")

// ⑥ 多子层 ⇒ 算有内容（SwiftUI 把内容画进兄弟子层）
let probe6 = view(300, 200)
let host6 = view(300, 200)
host6.add(probe6)
host6.layer.sublayers = (host6.layer.sublayers ?? []) + [CALayer()]
ok(resolve(probe6) === host6.layer, "⑥ 多子层宿主命中")

// ⑦ 超过 maxLevels（8 层）⇒ nil（不无限上溯）
let probe7 = view(300, 200)
let inner7 = view(300, 200)
inner7.add(probe7)
var cur7 = inner7
for _ in 0..<8 {
    let v = view(300, 200)
    v.add(cur7)
    cur7 = v
}
let top7 = view(300, 200); top7.layer.contents = NSObject()
top7.add(cur7)   // 真宿主在第 9 层 ⇒ 超界 ⇒ nil
ok(resolve(probe7) == nil, "⑦ 超出 8 层 ⇒ nil ⇒ 回退")

// ⑧ 探针自己没尺寸 ⇒ nil（布局还没完成，不猜）
let probe8 = view(0, 0)
let host8 = view(300, 200); host8.layer.contents = NSObject()
host8.add(probe8)
ok(resolve(probe8) == nil, "⑧ 探针零尺寸 ⇒ nil")

print(fail == 0 ? "HOST_OK \(pass)" : "HOST_FAIL \(fail)")
exit(fail == 0 ? 0 : 1)