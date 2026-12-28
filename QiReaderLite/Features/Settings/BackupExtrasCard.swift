import SwiftUI
import UniformTypeIdentifiers

// ⭐⭐⭐ 备份页扩展卡（build 1046 · P4）：迁移 / 配置分享码 / 加密备份 ⭐⭐⭐
//
// 三行：
//   ① 从阅读 / Legado 备份迁移（选 JSON → 书源 + 书架 + 章号进度）
//   ② 配置分享码（导出 / 粘贴导入）
//   ③ 加密备份（密码加密导出 / 导入 —— 包装的就是普通备份那份 payload）

struct BackupExtrasCard: View {
    @EnvironmentObject private var store: SourceStore
    @EnvironmentObject private var library: LibraryStore

    @State private var showShareCode = false
    @State private var migrateNote: String?
    @State private var pwdMode: PwdMode?
    @State private var pwdText = ""
    @State private var pendingEncrypted: Data?
    @State private var exportURL: URL?
    @State private var errText: String?

    private enum PwdMode: String, Identifiable {
        case export, importFile
        var id: String { rawValue }
        var title: String { self == .export ? "设置备份密码" : "输入备份密码" }
    }

    var body: some View {
        VStack(spacing: 0) {
            SettingsRow(icon: "tray.and.arrow.down", title: "从「阅读」备份迁移",
                        subtitle: "选备份 JSON：书源 + 书架 + 章号进度一起搬",
                        tint: Theme.tagPurple) {
                migrate()
            }
            divider
            SettingsRow(icon: "barcode", title: "配置分享码",
                        subtitle: "把字号/主题/字体/开关压成一条码（不含密码 / Key）",
                        tint: Theme.tagBlue) {
                showShareCode = true
            }
            divider
            SettingsRow(icon: "lock.doc", title: "加密备份（密码）导出",
                        subtitle: "导出前设个密码，别人拿到文件也打不开",
                        tint: Theme.tagOrange) {
                pwdText = ""
                pwdMode = .export
            }
            divider
            SettingsRow(icon: "lock.open.doc", title: "加密备份 导入",
                        subtitle: "选加密后的备份文件，输密码还原",
                        tint: Theme.tagOrange) {
                pickEncryptedFile()
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
        .sheet(isPresented: $showShareCode) { ShareCodeSheet() }
        .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) {
            if let u = exportURL { ShareSheet(items: [u]) }
        }
        .alert(pwdMode?.title ?? "", isPresented: Binding(
            get: { pwdMode != nil }, set: { if !$0 { pwdMode = nil } })) {
            SecureField("密码", text: $pwdText)
            Button("取消", role: .cancel) { pendingEncrypted = nil }
            Button("确定") { runPasswordAction() }
        } message: {
            Text(pwdMode == .export ? "备份文件用这个密码加密（忘了就打不开）" : "输加密备份时设的密码")
        }
        .alert("提示", isPresented: Binding(get: { migrateNote != nil }, set: { if !$0 { migrateNote = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(migrateNote ?? "") }
        .alert("出错了", isPresented: Binding(get: { errText != nil }, set: { if !$0 { errText = nil } })) {
            Button("知道了", role: .cancel) {}
        } message: { Text(errText ?? "") }
    }

    private var divider: some View {
        Rectangle().fill(Theme.ink.opacity(0.07)).frame(height: 1).padding(.leading, 36)
    }

    // MARK: - ① 迁移

    private func migrate() {
        FilePicker.present(types: [.json], onPick: { urls in
            guard let u = urls.first, let data = try? Data(contentsOf: u) else { return }
            do {
                try applyMigration(data)
            } catch {
                errText = error.localizedDescription
            }
        })
    }

    private func applyMigration(_ data: Data) throws {
        guard let plan = MigrationImport.parse(data) else {
            throw ServiceError.engineFailed("这不是阅读的备份（没找到书源或书架）")
        }
        var importedSources = 0
        if !plan.sourcesJSON.isEmpty,
           let sData = try? JSONSerialization.data(withJSONObject: plan.sourcesJSON),
           // ⭐⭐⭐ build 1059：迁移导入必须 archive:false（解析时就存档 ⇒ 污染判定基准）⭐⭐⭐
           let parsed = try? BookSourceParser.parse(sData, archive: false) {
            let raw = (try? JSONSerialization.jsonObject(with: sData, options: [.fragmentsAllowed]))
            let stats = store.importSources(parsed, raws: BookSourceParser.rawDicts(from: raw))
            importedSources = stats.added + stats.updated
        }
        var importedShelf = 0
        for mb in plan.shelf {
            var b = Book(origin: mb.origin, bookUrl: mb.bookUrl, name: mb.name)
            b.author = mb.author
            let item = library.add(b)
            if mb.chapterIndex > 0 {
                library.saveProgress(bookID: item.book.id, chapterIndex: mb.chapterIndex, ratio: 0,
                                     chapterTitle: mb.chapterTitle, chapterPos: 0, chapterURL: "")
            }
            importedShelf += 1
        }
        migrateNote = MigrationImport.summary(sources: importedSources, shelf: importedShelf)
    }

    // MARK: - ③ 加密备份

    private func pickEncryptedFile() {
        FilePicker.present(types: [.data, .json, .plainText], onPick: { urls in
            guard let u = urls.first, let data = try? Data(contentsOf: u) else { return }
            // 两种形式都吃：二进制文件（QYB1 魔数）或 文本（QYB1:…）
            if data.count > EncryptedBackup.magic.count, Array(data.prefix(4)) == EncryptedBackup.magic {
                pendingEncrypted = data
                pwdText = ""
                pwdMode = .importFile
            } else if let text = String(data: data, encoding: .utf8), text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix(EncryptedBackup.prefix) {
                pendingEncrypted = Data(text.utf8)
                pwdText = ""
                pwdMode = .importFile
            } else {
                errText = "这不像加密备份（开头没有 QYB1 标记）"
            }
        })
    }

    private func runPasswordAction() {
        let mode = pwdMode
        let pwd = pwdText
        pwdMode = nil
        guard !pwd.isEmpty else { errText = "密码不能是空的"; return }
        switch mode {
        case .export:
            guard let payload = try? WebDAVBackup.makePayload(),
                  let blob = EncryptedBackup.encrypt(payload, password: pwd) else {
                errText = "生成加密备份失败"; return
            }
            let fmt = DateFormatter(); fmt.dateFormat = "yyyyMMdd-HHmmss"
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("轻阅加密备份-\(fmt.string(from: Date())).qyb")
            do {
                try blob.write(to: url, options: .atomic)
                exportURL = url
            } catch { errText = error.localizedDescription }
        case .importFile:
            guard let blob = pendingEncrypted else { errText = "没选到文件"; return }
            pendingEncrypted = nil
            let plain: Data?
            if blob.count > 4, Array(blob.prefix(4)) == EncryptedBackup.magic {
                plain = EncryptedBackup.decrypt(blob, password: pwd)
            } else {
                plain = EncryptedBackup.decodeText(String(data: blob, encoding: .utf8) ?? "", password: pwd)
            }
            guard let plain else { errText = "密码不对，或者文件坏了"; return }
            do {
                let summary = try WebDAVBackup.restore(plain)
                migrateNote = summary + "，重启 App 生效"
            } catch { errText = error.localizedDescription }
        case nil:
            break
        }
    }
}

// MARK: - 配置分享码面板

struct ShareCodeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var myCode = ""
    @State private var importText = ""
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("我这份设置的分享码")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        Text(myCode.isEmpty ? "（还没生成）" : myCode)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .textSelection(.enabled)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                        HStack(spacing: 10) {
                            Button {
                                myCode = ShareCode.encode(ShareCodeSupport.collect()) ?? ""
                                note = myCode.isEmpty ? "当前没存过可分享的设置" : "已按你现在的设置生成"
                            } label: {
                                Label("按当前设置生成", systemImage: "wand.and.stars")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            Button {
                                UIPasteboard.general.string = myCode
                                Toast.show("已复制分享码")
                            } label: {
                                Label("复制", systemImage: "doc.on.doc")
                                    .font(.system(size: 13, weight: .medium))
                            }
                            .disabled(myCode.isEmpty)
                        }
                    }
                    .padding(14)
                    .glassCard(cornerRadius: 16, strong: true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("导入别人的分享码")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        TextEditor(text: $importText)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(minHeight: 80)
                            .padding(6)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                        Button {
                            guard let dict = ShareCode.decode(importText) else {
                                note = "这条码不对（格式或校验没过）"
                                return
                            }
                            let n = ShareCodeSupport.apply(dict)
                            note = "已导入 \(n) 项设置"
                            Toast.show("已导入 \(n) 项设置")
                        } label: {
                            Label("导入这条分享码", systemImage: "square.and.arrow.down")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .disabled(importText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(14)
                    .glassCard(cornerRadius: 16, strong: true)

                    if !note.isEmpty {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                    Text("说明：分享码只带白名单里的设置（字号 / 主题 / 字体 / 语音 / 限速 / 开关…）；AI Key、WebDAV 密码、影视登录 cookie 这些不会进去。")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("配置分享码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .onAppear {
                if myCode.isEmpty { myCode = ShareCode.encode(ShareCodeSupport.collect()) ?? "" }
            }
        }
    }
}
