import SwiftUI
import ChaiyueReader

// ══════════════════════════════════════════════════════════════════
//  ⭐⭐⭐⭐⭐ **朗读设置：在线朗读源**（2026-12-06 用户：「tts 语音这个版还没好」）⭐⭐⭐⭐⭐
//
//  ⚠️ 之前 httpTTS.json 是空的、**也没有任何界面能往里加**
//    ⇒ 阅读页「声音」面板里 enabledEngines 恒为空 ⇒ 只剩系统语音
//    ⇒ 这一页就是补那个入口 ⭐⭐⭐
//
//  柴阅的 HttpTTS 模型（与 Legado 一致）：
//    · url 支持模板变量 {{speakText}} / {{speakSpeed}} + URL 选项
//    · contentType 是**正则**，不匹配就当错误
//    · 还能带 header / jsLib / loginUrl（高级用法走「粘贴 JSON 导入」）
// ══════════════════════════════════════════════════════════════════

struct SpeechSettingsScreen: View {
    /// ⚠️ 不用 @State 包一层：repo 本身是 @Observable，body 里读 repo.engines 就会自动刷新
    private let repo = SpeechSourceStore.shared.repo

    @State private var editing: HttpTTS?
    @State private var showImport = false
    @State private var importText = ""
    @State private var importError: String?
    @State private var message: String?
    /// ⭐ 朗读进阶（build 1045 · P2 余项）：系统音色 + 语速 + 试听
    @State private var showEnhance = false

    var body: some View {
        SettingsScreenScaffold(title: "朗读设置",
                               subtitle: "在线朗读源 —— 加了之后在阅读页「声音」里选") {
            if repo.engines.isEmpty {
                EmptyHint(icon: "waveform",
                          title: "还没有在线朗读源",
                          subtitle: "点下面「新建朗读源」或「粘贴 JSON 导入」\n不加也能用系统语音朗读")
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(repo.engines.enumerated()), id: \.element.id) { index, tts in
                        if index > 0 {
                            Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1).padding(.leading, 36)
                        }
                        row(tts)
                    }
                }
                .padding(.horizontal, 14)
                .glassCard(cornerRadius: 16, strong: true)
            }

            VStack(spacing: 0) {
                Button { editing = HttpTTS(name: "", url: "") } label: {
                    SettingsRowLabel(icon: "plus.circle", title: "新建朗读源",
                                     subtitle: "名称 + 地址（支持 {{speakText}} / {{speakSpeed}}）",
                                     tint: Theme.tagOrange)
                }
                .buttonStyle(.plain)
                Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1).padding(.leading, 36)
                Button { showImport = true } label: {
                    SettingsRowLabel(icon: "doc.on.clipboard", title: "粘贴 JSON 导入",
                                     subtitle: "流光引擎格式的朗读源数组或单对象",
                                     tint: Theme.tagBlue)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            // ⭐ 朗读进阶（build 1045 · P2 余项）：系统音色（按质量排序 + 试听）+ 语速
            VStack(spacing: 0) {
                Button { showEnhance = true } label: {
                    SettingsRowLabel(icon: "waveform.badge.plus", title: "朗读进阶",
                                     subtitle: "系统音色（增强 / 高级语音优先）+ 语速 + 试听",
                                     tint: Theme.tagPurple)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            if let message {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .padding(.horizontal, 4)
            }

            Text("地址模板变量：{{speakText}} = 要读的那句话，{{speakSpeed}} = 语速（5~50，正常 10）。\n返回 mp3 / m4a 最稳；iOS 系统解码不了 Ogg Vorbis / WebM。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .padding(.horizontal, 4)
        }
        .sheet(item: $editing) { tts in
            SpeechSourceEditor(tts: tts) { saved in
                repo.save(saved)
                editing = nil
                message = "已保存「\(saved.name)」"
            }
        }
        .sheet(isPresented: $showEnhance) { SpeechEnhanceSheet() }
        .sheet(isPresented: $showImport) {
            NavigationStack {
                VStack(spacing: 10) {
                    Text("把朗读源 JSON 整段粘进来（数组或单个对象都行）")
                        .font(.caption)
                        .foregroundStyle(Theme.sub)
                    TextEditor(text: $importText)
                        .font(.system(size: 12, design: .monospaced))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .background(Theme.sub.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        .padding(.horizontal)
                }
                .navigationTitle("导入朗读源")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showImport = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("导入") { runImport() }
                            .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
        .alert("导入失败", isPresented: Binding(get: { importError != nil },
                                              set: { if !$0 { importError = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text(importError ?? "")
        }
    }

    private func row(_ tts: HttpTTS) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagGreen)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(tts.name.isEmpty ? "(未命名)" : tts.name)
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.ink)
                Text(tts.url)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(2)
            }
            Spacer(minLength: 6)
            Toggle("", isOn: Binding(get: { tts.enabled },
                                     set: { repo.setEnabled($0, for: [tts.id]) }))
                .labelsHidden()
                .tint(Theme.accent)
        }
        .padding(.vertical, 11)
        .contentShape(Rectangle())
        .onTapGesture { editing = tts }
        .contextMenu {
            Button { editing = tts } label: { Label("编辑", systemImage: "pencil") }
            Button(role: .destructive) {
                repo.delete([tts.id])
                message = "已删除「\(tts.name)」"
            } label: { Label("删除", systemImage: "trash") }
        }
    }

    private func runImport() {
        let text = importText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = text.data(using: .utf8) else {
            importError = "内容不是合法文本"
            return
        }
        let list: [HttpTTS]
        if let many = try? JSONDecoder().decode([HttpTTS].self, from: data) {
            list = many
        } else if let one = try? JSONDecoder().decode(HttpTTS.self, from: data) {
            list = [one]
        } else {
            importError = "不是合法的朗读源 JSON（数组或单个对象）"
            return
        }
        guard !list.isEmpty else {
            importError = "JSON 里没有朗读源"
            return
        }
        let summary = repo.importEngines(list)
        showImport = false
        importText = ""
        message = "导入完成：新增 \(summary.added) / 更新 \(summary.updated) / 未变 \(summary.unchanged)"
    }
}

/// 新建 / 编辑一个朗读源
private struct SpeechSourceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HttpTTS
    let onSave: (HttpTTS) -> Void

    init(tts: HttpTTS, onSave: @escaping (HttpTTS) -> Void) {
        _draft = State(initialValue: tts)
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本") {
                    TextField("名称", text: $draft.name)
                    TextField("地址（支持 {{speakText}} / {{speakSpeed}}）", text: $draft.url)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(size: 13, design: .monospaced))
                }
                Section("可选") {
                    TextField("期望的 Content-Type（正则）", text: Binding(
                        get: { draft.contentType ?? "" },
                        set: { draft.contentType = $0.isEmpty ? nil : $0 }))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("请求头（每行 key: value 或 JSON）", text: Binding(
                        get: { draft.header ?? "" },
                        set: { draft.header = $0.isEmpty ? nil : $0 }))
                        .font(.system(size: 13, design: .monospaced))
                }
            }
            .navigationTitle(draft.name.isEmpty ? "新建朗读源" : "编辑朗读源")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        onSave(draft)
                        dismiss()
                    }
                    .disabled(draft.name.trimmingCharacters(in: .whitespaces).isEmpty
                              || draft.url.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
