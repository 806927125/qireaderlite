import SwiftUI

// ⭐⭐⭐⭐⭐ **青少年模式设置页**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 未开启：设 4 位数字密码（输两次）+ 每日上限 → 「开启青少年模式」
//   · 已开启：看今日剩余 / 调上限（不用密码）/ 输密码关闭
//   · 开启后的效果：AI 全部关闭（AIClient.ask 抛 .teenBlocked）；今日读满上限 ⇒ 开书被拦
struct TeenModeScreen: View {
    @AppStorage(TeenMode.enabledKey) private var enabled = false
    @AppStorage(TeenMode.limitKey) private var limitRaw = 0
    @State private var pin = ""
    @State private var pinConfirm = ""
    @State private var unlockPin = ""
    @State private var note = ""

    private var limit: Int { TeenMode.clampLimit(limitRaw) }
    private let options = [20, 30, 40, 60, 90, 120]

    var body: some View {
        SettingsScreenScaffold(title: "青少年模式",
                               subtitle: "开启后：AI 功能关闭 + 每天阅读到上限就拦着不让开书") {
            if enabled {
                activeCard
            } else {
                setupCard
            }
            rulesCard
        }
    }

    // MARK: 未开启：设密码 + 上限

    private var setupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("设置 4 位数字密码")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
            SecureField("4 位数字密码", text: $pin)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
            SecureField("再输一次确认", text: $pinConfirm)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
            HStack {
                Text("每日阅读上限")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                Spacer()
                Menu {
                    ForEach(options, id: \.self) { m in
                        Button("\(m) 分钟") { limitRaw = m }
                    }
                } label: {
                    Text("\(limitRaw > 0 ? limit : TeenMode.defaultLimit) 分钟 ▾")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            Button {
                enableTapped()
            } label: {
                Label("开启青少年模式", systemImage: "lock.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    // MARK: 已开启：状态 + 调上限 + 关闭

    private var activeCard: some View {
        let left = TeenMode.remainingMinutes(seconds: ReadingTimeLedger.load(), on: Date())
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "lock.fill")
                    .foregroundStyle(Theme.accent)
                Text("已开启 · AI 已关闭")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            }
            Text("每日上限 \(limit) 分钟 · 今日还剩 \(max(0, left)) 分钟")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            HStack {
                Text("调整每日上限")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                Spacer()
                Menu {
                    ForEach(options, id: \.self) { m in
                        Button("\(m) 分钟") { TeenMode.setLimit(m) }
                    }
                } label: {
                    Text("\(limit) 分钟 ▾")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            Divider()
            Text("关闭青少年模式（要输密码）")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
            SecureField("输入 4 位密码", text: $unlockPin)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
            Button(role: .destructive) {
                if TeenMode.disable(pin: unlockPin) {
                    unlockPin = ""
                    note = ""
                    Toast.show("已关闭青少年模式")
                } else {
                    note = "密码不对，关不掉"
                }
            } label: {
                Label("关闭青少年模式", systemImage: "lock.open")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
            }
            .buttonStyle(.bordered)
            if !note.isEmpty {
                Text(note)
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private var rulesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("开启后会发生什么")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text("① AI 功能全部关闭：整本问答 / 本章小结 / AI 解释 / AI 修源都会提示「青少年模式已开启」\n② 每天读满上限后：详情页「开始阅读」和书架点书都会被拦下，提示明天再来\n③ 关闭要输密码；每日上限可以直接调")
                .font(.system(size: 12))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 16)
    }

    private func enableTapped() {
        guard TeenMode.validPin(pin) else {
            note = "密码要 4 位数字"
            return
        }
        guard pin == pinConfirm else {
            note = "两次输入的密码不一样"
            return
        }
        let target = limitRaw > 0 ? limit : TeenMode.defaultLimit
        if TeenMode.enable(pin: pin, limitMinutes: target) {
            pin = ""
            pinConfirm = ""
            note = ""
            Toast.show("青少年模式已开启")
        } else {
            note = "开启失败：密码不合法"
        }
    }
}
