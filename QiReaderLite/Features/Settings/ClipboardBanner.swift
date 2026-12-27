import SwiftUI

// ⭐⭐⭐ 剪贴板提示条（build 1046 · P4 第 4 项）⭐⭐⭐
//
// App 回前台时看一眼剪贴板：是书源 JSON / 分享码 / 进度码 ⇒ 顶部弹个小条问要不要导入
//   ⚠️ 不用 alert（根视图已经挂了好几个 alert，容易互相盖）⇒ 自己画一条玻璃卡

struct ClipboardPrompt: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let kind: ClipboardKind
    let message: String
}

struct ClipboardBanner: View {
    let prompt: ClipboardPrompt
    let onImport: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.accent)
                Text(prompt.message)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button("导入") { onImport() }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Spacer()
                Button("忽略") { onDismiss() }
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16, strong: true)
    }
}
