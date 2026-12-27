import SwiftUI

// ⭐⭐⭐ 实验室页（build 1044 · 2026-12-27「全做」清单 P3 第 5 项）⭐⭐⭐
//
// 新功能先在这里挂号；关掉 ⇒ 对应入口在设置 / 书源页里就藏起来
//   （不是假开关：入口判断读的是同一份 flags —— Core/LabsFlags.swift）

struct LabsScreen: View {
    @AppStorage(LabsFlags.key("rateLimit")) private var rateLimit = LabsFlags.defaultOn("rateLimit")
    @AppStorage(LabsFlags.key("sourcePatrol")) private var sourcePatrol = LabsFlags.defaultOn("sourcePatrol")
    @AppStorage(LabsFlags.key("sourceTemplates")) private var sourceTemplates = LabsFlags.defaultOn("sourceTemplates")
    @AppStorage(LabsFlags.key("adLearning")) private var adLearning = LabsFlags.defaultOn("adLearning")
    @AppStorage(LabsFlags.key("webDebugger")) private var webDebugger = LabsFlags.defaultOn("webDebugger")
    @AppStorage(LabsFlags.key("jsSandbox")) private var jsSandbox = LabsFlags.defaultOn("jsSandbox")

    private var activeCount: Int {
        [rateLimit, sourcePatrol, sourceTemplates, adLearning, webDebugger, jsSandbox].filter { $0 }.count
    }

    var body: some View {
        SettingsScreenScaffold(title: "实验室", subtitle: "新功能先在这里挂号：关掉 ⇒ 对应入口在界面里藏起来") {
            VStack(spacing: 0) {
                SettingsToggleRow(icon: "speedometer", title: "限速与反爬",
                                  subtitle: "统一请求间隔（写进书源并发率）+ 遇 403/429 自动冷却",
                                  isOn: $rateLimit, tint: Theme.tagBlue)
                divider
                SettingsToggleRow(icon: "stethoscope", title: "定时巡检",
                                  subtitle: "隔一段时间自动跑一轮书源体检，结果进通知中心",
                                  isOn: $sourcePatrol, tint: Theme.tagGreen)
                divider
                SettingsToggleRow(icon: "square.stack.3d.up", title: "书源模板库",
                                  subtitle: "内置几套规则骨架，照着改就能写新书源",
                                  isOn: $sourceTemplates, tint: Theme.tagPurple)
                divider
                SettingsToggleRow(icon: "scissors", title: "广告模式学习",
                                  subtitle: "从已缓存章节里学出重复的广告行，一键清掉",
                                  isOn: $adLearning, tint: Theme.tagOrange)
                divider
                SettingsToggleRow(icon: "ladybug", title: "网页调试器",
                                  subtitle: "内置网页 + 控制台日志 + 请求（状态码 / 耗时）",
                                  isOn: $webDebugger, tint: Theme.tagBlue)
                divider
                SettingsToggleRow(icon: "lock.shield", title: "JS 沙盒权限",
                                  subtitle: "按来源管 JS 能干什么：联网 / Cookie / 缓存",
                                  isOn: $jsSandbox, tint: Theme.tagPurple)
                divider
                Button {
                    rateLimit = LabsFlags.defaultOn("rateLimit")
                    sourcePatrol = LabsFlags.defaultOn("sourcePatrol")
                    sourceTemplates = LabsFlags.defaultOn("sourceTemplates")
                    adLearning = LabsFlags.defaultOn("adLearning")
                    webDebugger = LabsFlags.defaultOn("webDebugger")
                    jsSandbox = LabsFlags.defaultOn("jsSandbox")
                    Toast.show("实验室已恢复默认")
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.counterclockwise").font(.system(size: 14)).foregroundStyle(Theme.accent)
                        Text("恢复默认（全部打开）").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.accent)
                        Spacer(minLength: 6)
                    }
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            HStack(spacing: 6) {
                Text("现在开着 \(activeCount) / \(LabsFlags.all.count) 项")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                Spacer()
            }
            .padding(.horizontal, 4)

            Text("关掉某项 ⇒ 它在设置页 / 书源页的入口就不显示了（入口判断读的是同一份 flags，不是假开关）。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}
