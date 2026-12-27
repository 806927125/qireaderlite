import SwiftUI

// ⭐⭐⭐ 隐私模式遮罩（build 1047 · P4 补余项）⭐⭐⭐
//
// 开了「隐私模式」后：切到后台 / 多任务切换器时盖一层模糊（不锁 App，只是不露内容）
//   · 跟应用锁不同：不用扫脸，回前台直接恢复

struct PrivacyBlurView: View {
    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 28))
                    .foregroundStyle(Theme.sub)
                Text("隐私模式")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Theme.sub)
            }
        }
    }
}
