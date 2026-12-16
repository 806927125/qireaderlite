#if os(iOS)
// ⭐⭐⭐⭐⭐ **【改造·新增】音量键翻页监听器**（2026-12-16 用户拍板：「音量键翻页」）⭐⭐⭐⭐⭐
//
//   原理（阅读器通用做法）：
//   · 往窗口里塞一个**隐藏的 MPVolumeView** ⇒ 系统音量 HUD 不再弹出 ⭐⭐⭐
//   · KVO 监听 AVAudioSession.outputVolume ⇒ 音量+ = 下一页 / 音量- = 上一页 ⭐⭐⭐
//   · 每次触发后把音量**拨回基线** ⇒ 连续按键每次都有效（不会顶到 0/1 后失灵）⭐⭐⭐
//   · `shouldIntercept` 为 false 时（朗读中）放行音量本职 ⇒ 不跟朗读抢音量 ⭐⭐⭐
//
// ⭐⭐⭐ 【改造·修复】2026-12-16 真机「音量键翻页没用」三处加固 ⭐⭐⭐
//   ① 回拨用的 UISlider 改**递归**找（新系统它不一定在 MPVolumeView 的直接子视图里 ⇒ 找不到就不回拨 ⇒ 顶到 0/1 失灵）
//   ② 基线夹在 0.1...0.9（用户音量本来就在 0/1 时，第一次按键没有变化量 ⇒ KVO 不触发 ⇒ 永远翻不动）
//   ③ 回前台 / 音频会话被打断后**重新激活**（会话被系统停用 ⇒ outputVolume 的 KVO 不再触发）
import AVFAudio
import MediaPlayer
import SwiftUI

@MainActor
final class VolumeTurnMonitor {
    /// 音量+ ⇒ true（下一页）；音量- ⇒ false（上一页）
    var onTurn: ((Bool) -> Void)?
    /// 返回 false 时本次音量变化放行（只更新基线，不翻页、不回拨）
    var shouldIntercept: () -> Bool = { true }

    private let volumeView = MPVolumeView(frame: CGRect(x: -2000, y: -2000, width: 1, height: 1))
    private var observation: NSKeyValueObservation?
    private var baseline: Float = 0.5
    private var resetting = false
    private(set) var running = false
    private var foregroundObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?

    func start() {
        guard !running else { return }
        running = true
        // 隐藏音量 HUD：MPVolumeView 必须在窗口层级里才生效
        if let window = AppearanceStore.keyWindow {
            volumeView.alpha = 0.01
            window.addSubview(volumeView)
        }
        let session = AVAudioSession.sharedInstance()
        // .playback + mixWithOthers：不打断朗读/后台音乐（.ambient 会把正在朗读的声道掐掉）
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)
        // 【改造·修复】基线避开 0/1：本来就在边界时第一次按键没有变化量 ⇒ KVO 不触发 ⇒ 翻不动
        baseline = min(0.9, max(0.1, session.outputVolume))
        resetToBaseline()
        ChaiyueLogBridge.log("[音量翻页] 启动 · 系统音量=\(session.outputVolume) · 基线=\(baseline) · 会话激活=\(session.isOtherAudioPlaying ? "他人占用" : "正常")")
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            let value = change.newValue ?? 0
            Task { @MainActor [weak self] in
                self?.volumeChanged(value)
            }
        }
        // 【改造·修复】回前台 / 打断结束 ⇒ 重新激活会话（被系统停用后 KVO 不再触发）
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.reactivate() }
        }
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] note in
            guard let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw), type == .ended else { return }
            Task { @MainActor in self?.reactivate() }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        observation?.invalidate()
        observation = nil
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        foregroundObserver = nil
        interruptionObserver = nil
        volumeView.removeFromSuperview()
        // 不 setActive(false)：朗读可能正用同一个会话，停用会把声音掐掉
    }

    /// 重新激活会话并校正基线（回前台 / 打断结束）
    private func reactivate() {
        guard running else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: [.mixWithOthers])
        try? session.setActive(true)
        baseline = min(0.9, max(0.1, session.outputVolume))
        ChaiyueLogBridge.log("[音量翻页] 重新激活会话 · 基线=\(baseline)")
    }

    private func volumeChanged(_ value: Float) {
        guard running, !resetting else { return }
        let delta = value - baseline
        // 阈值挡掉系统微小抖动；回拨引发的变化由 resetting 挡掉
        guard abs(delta) > 0.001 else { return }
        guard shouldIntercept() else {
            baseline = value
            return
        }
        ChaiyueLogBridge.log("[音量翻页] 触发 · 音量=\(value) · 方向=\(delta > 0 ? "下一页" : "上一页")")
        onTurn?(delta > 0)
        resetToBaseline()
    }

    /// 把系统音量拨回基线（走 MPVolumeView 内部的 UISlider，私有但稳定的通用做法）
    private func resetToBaseline() {
        // 【改造·修复】递归找 UISlider：新系统它可能嵌在子容器里，直接子视图找不到 ⇒ 不回拨 ⇒ 顶到边界失灵
        guard let slider = Self.findSlider(in: volumeView) else {
            ChaiyueLogBridge.log("[音量翻页] 警告：没找到音量滑杆（无法回拨基线）")
            return
        }
        resetting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            slider.value = self.baseline
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.resetting = false
            }
        }
    }

    /// 递归查找 MPVolumeView 内部的 UISlider
    private static func findSlider(in view: UIView) -> UISlider? {
        for sub in view.subviews {
            if let slider = sub as? UISlider { return slider }
            if let found = findSlider(in: sub) { return found }
        }
        return nil
    }
}
#endif  // #if os(iOS)