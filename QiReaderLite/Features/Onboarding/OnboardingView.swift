import SwiftUI

// ⭐⭐⭐⭐⭐ **首次启动新手引导（3 步）**（build 1083 · 用户 2027-01-01 点单第 5 条）⭐⭐⭐⭐⭐
//   · 步骤文案在 OnboardingStore.steps（纯逻辑 ⇒ 沙盒真跑）
//   · 右上「跳过」；最后一步「开始使用」⇒ OnboardingStore.markDone()
struct OnboardingView: View {
    var onDone: () -> Void
    @State private var index = 0

    private var steps: [OnboardingStore.Step] { OnboardingStore.steps }

    var body: some View {
        ZStack {
            PageBackdrop()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button("跳过") { finish() }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.sub)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .glassCard(cornerRadius: 999)
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                TabView(selection: $index) {
                    ForEach(steps) { s in
                        VStack(spacing: 16) {
                            Image(systemName: s.icon)
                                .font(.system(size: 44, weight: .semibold))
                                .foregroundStyle(Theme.accent)
                                .frame(width: 96, height: 96)
                                .glassCard(cornerRadius: 24)
                            Text(s.title)
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(Theme.ink)
                            Text(s.body)
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.ink.opacity(0.82))
                                .multilineTextAlignment(.center)
                                .lineSpacing(4)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 28)
                        }
                        .tag(s.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))

                Button(action: next) {
                    Text(index + 1 >= steps.count ? "开始使用" : "下一步")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .foregroundStyle(.white)
                        .background(
                            RoundedRectangle(cornerRadius: 999, style: .continuous)
                                .fill(Theme.accent)
                        )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 24)
                .padding(.bottom, 26)
            }
        }
    }

    private func next() {
        if index + 1 < steps.count {
            withAnimation(Motion.spring()) { index += 1 }
        } else {
            finish()
        }
    }

    private func finish() {
        OnboardingStore.markDone()
        onDone()
    }
}
