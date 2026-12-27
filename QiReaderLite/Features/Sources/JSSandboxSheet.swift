import SwiftUI

// ⭐⭐⭐ JS 沙盒权限面板（build 1044 · 2026-12-27「全做」清单 P3 第 8 项）⭐⭐⭐
//
// 按来源（书源的 bookSourceUrl / 影视模块的 id）存一份权限档案：
//   · 允许联网（fetch / fetchText）
//   · 允许读写 Cookie
//   · 允许写缓存（cacheSet / saveState）
//   · 域名白名单（空 = 不限制）
//
// ⚠️ 生效范围：本 App 自己跑的 JS 宿主（影视来源模块，VideoJSRuntime）—— 联网 / 缓存 / 白名单在那里是真拦的
//   文字书源的脚本由引擎执行 ⇒ 这里的开关先只当「档案」，不拦引擎里的 java.ajax
//
// 纯逻辑在 Core/JSSandboxPolicy.swift（沙盒门禁真跑）

struct JSSandboxSheet: View {
    let ownerId: String
    var title: String = ""
    @Environment(\.dismiss) private var dismiss
    @State private var policy = JSSandboxPolicy()
    @State private var hostsText = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("允许联网（fetch / fetchText）", isOn: $policy.allowNetwork)
                    Toggle("允许读写 Cookie", isOn: $policy.allowCookies)
                    Toggle("允许写缓存（cacheSet / saveState）", isOn: $policy.allowStorage)
                } header: {
                    Text("这个来源的 JS 能干什么")
                } footer: {
                    Text("关掉联网 ⇒ 这个来源的 JS 一联网就报「联网权限已关」。关掉写缓存 ⇒ 脚本写缓存时不写（不报错）。")
                }

                Section {
                    TextField("只允许这些域名（逗号分隔，留空 = 不限制）", text: $hostsText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("域名白名单")
                } footer: {
                    Text("写了白名单 ⇒ 只允许白名单和它的子域（写了 example.com 即允许 api.example.com）")
                }

                Section {
                    Text("现在的权限：" + policy.summary)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.sub)
                    Button("恢复默认（全开）") {
                        policy = JSSandboxPolicy()
                        hostsText = ""
                        JSSandboxStore.save(policy, for: ownerId)
                        Toast.show("已恢复默认权限")
                    }
                }

                if title.isEmpty == false {
                    Section { Text(title).font(.system(size: 11)).foregroundStyle(Theme.sub) }
                }
            }
            .navigationTitle("JS 沙盒权限")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { save(); dismiss() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                policy = JSSandboxStore.policy(for: ownerId)
                hostsText = policy.allowHosts.joined(separator: ", ")
            }
        }
    }

    private func save() {
        var p = policy
        p.allowHosts = hostsText.split(whereSeparator: { $0 == "," || $0 == "，" || $0 == " " })
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        policy = p
        JSSandboxStore.save(p, for: ownerId)
    }
}
