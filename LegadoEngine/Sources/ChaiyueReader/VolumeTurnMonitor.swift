#if os(iOS)
// ⭐⭐⭐⭐⭐ **【改造·新增】音量键翻页监听器**（2026-12-16 用户拍板：「音量键翻页」）⭐⭐⭐⭐⭐
//
//   原理（阅读器通用做法）：
//   · 往窗口里塞一个**隐藏的 MPVolumeView** ⇒ 系统音量 HUD 不再弹出 ⭐⭐⭐
//   · KVO 监听 AVAudioSession.outputVolume ⇒ 音量+ = 下一页 / 音量- = 上一页 ⭐⭐⭐
//   · 每次触发后把音量**拨回基线** ⇒ 连续按键每次都有效（不会顶到 0/1 后失灵）⭐⭐⭐
//   · `shouldIntercept` 为 false 时（朗读中）放行音量本职 ⇒ 不跟朗读抢音量 ⭐⭐⭐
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
        baseline = session.outputVolume
        observation = session.observe(\.outputVolume, options: [.new]) { [weak self] _, change in
            let value = change.newValue ?? 0
            Task { @MainActor [weak self] in
                self?.volumeChanged(value)
            }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        observation?.invalidate()
        observation = nil
        volumeView.removeFromSuperview()
        // 不 setActive(false)：朗读可能正用同一个会话，停用会把声音掐掉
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
        onTurn?(delta > 0)
        resetToBaseline()
    }

    /// 把系统音量拨回基线（走 MPVolumeView 内部的 UISlider，私有但稳定的通用做法）
    private func resetToBaseline() {
        guard let slider = volumeView.subviews.compactMap({ $0 as? UISlider }).first else { return }
        resetting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            slider.value = self.baseline
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.resetting = false
            }
        }
    }
}
#endif  // #if os(iOS)