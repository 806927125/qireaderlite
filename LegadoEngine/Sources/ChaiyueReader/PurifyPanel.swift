#if os(iOS)
// ⭐⭐⭐⭐⭐ **【改造·新增】正文净化面板**（2026-12-16 用户拍板：「正文净化」）⭐⭐⭐⭐⭐
//   · 菜单「净化」打开；内置 5 条广告/推广规则 + 自定义规则，逐条开关 ⭐⭐⭐
//   · 任何改动 ⇒ session.updateReplaceRules ⇒ 从缓存重新处理正文（不重新下载），当前章立刻生效 ⭐⭐⭐
//   · 新增规则：名字 + 正则匹配 + 替换文本（可留空 = 删除匹配内容）；坏正则会被拒绝 ⭐⭐⭐
import ChaiyueReaderKit
import ChaiyueModels
import ChaiyueReaderServices
import SwiftUI

struct PurifyPanel: View {
    @Environment(AppModel.self) private var app
    let model: ReaderModel

    @State private var adding = false
    @State private var newName = ""
    @State private var newPattern = ""
    @State private var newReplacement = ""
    @State private var addFailed = false

    private var store: PurifyRuleStore { PurifyRuleStore.shared }

    var body: some View {
        let theme = model.theme
        VStack(spacing: 0) {
            HStack {
                Text("正文净化")
                    .font(.serif(18))
                    .foregroundStyle(theme.fg)
                Text("\(store.enabledRules.count)/\(store.rules.count) 条生效")
                    .font(.ui(12))
                    .foregroundStyle(theme.fg2)
                Spacer()
                Button {
                    adding = true
                    newName = ""
                    newPattern = ""
                    newReplacement = ""
                } label: {
                    Image(icon: "plus")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.fg2)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
                Button {
                    model.panel = nil
                } label: {
                    Image(icon: "xmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.fg2)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 8)

            if store.rules.isEmpty {
                VStack(spacing: 10) {
                    Image(icon: "sparkles")
                        .font(.system(size: 30))
                        .foregroundStyle(theme.fg2)
                    Text("没有净化规则")
                        .font(.ui(15, .medium))
                        .foregroundStyle(theme.fg)
                    Button("恢复内置规则") {
                        store.resetDefaults()
                        applyRules()
                    }
                    .font(.ui(14, .medium))
                    .foregroundStyle(Tok.accent)
                    .buttonStyle(PressStyle())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.rules) { rule in
                        row(rule)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                    .onDelete { offsets in
                        for i in offsets {
                            store.remove(id: store.rules[i].id)
                        }
                        applyRules()
                    }
                    Section {
                        Button {
                            store.resetDefaults()
                            applyRules()
                        } label: {
                            Label("恢复内置规则", systemImage: "arrow.counterclockwise")
                                .font(.ui(14))
                                .foregroundStyle(Tok.accent)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .background(model.theme.bg)
        .qSheet([.fraction(0.76), .large])
        .alert("新增净化规则", isPresented: $adding) {
            TextField("名字（如：去广告）", text: $newName)
            TextField("正则匹配", text: $newPattern)
            TextField("替换为（留空 = 删除）", text: $newReplacement)
            Button("保存") {
                if store.add(name: newName, pattern: newPattern, replacement: newReplacement) {
                    applyRules()
                } else {
                    addFailed = true
                }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("匹配正文的正则表达式；命中的内容会被替换掉")
        }
        .alert("规则无效", isPresented: $addFailed) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("名字和匹配不能为空，且正则必须能编译通过")
        }
    }

    private func row(_ rule: ReplaceRule) -> some View {
        let theme = model.theme
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(rule.name.isEmpty ? "(未命名)" : rule.name)
                        .font(.ui(15, .medium))
                        .foregroundStyle(theme.fg)
                    if rule.group == "内置净化" {
                        Text("内置")
                            .font(.ui(10, .medium))
                            .foregroundStyle(theme.fg2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(theme.fg.opacity(0.08), in: Capsule())
                    }
                }
                Text(rule.pattern)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.fg2)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: Binding(
                get: { rule.isEnabled },
                set: { on in
                    store.setEnabled(rule.id, on)
                    applyRules()
                }
            ))
            .labelsHidden()
            .tint(Tok.accent)
        }
        .padding(.vertical, 4)
    }

    /// 规则变了 ⇒ 会话从缓存重新处理正文（不重新下载）
    private func applyRules() {
        model.session.updateReplaceRules(store.enabledRules)
    }
}
#endif  // #if os(iOS)