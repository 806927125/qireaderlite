import SwiftUI
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **字体导入区**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//   · 用 vendor 的 FontStore（已公开）：导入 ttf/otf/ttc/zip → 注册到系统 → 出现在阅读器字体分段里
//   · 选中 ⇒ 写 `reader.customFont`（柴阅的导入字体 PostScript 名，优先级高于内置字体）
//   · 删除 ⇒ FontStore.remove（同一文件的字面一起删）；删的是当前选中 ⇒ 回到内置字体
//   ⚠️ 本文件 import ChaiyueReader（要用 FontStore / ImportedFont）⇒ 不碰宿主同名类型 ⭐⭐⭐
struct FontImportSection: View {
    private let store = FontStore.shared
    @AppStorage("reader.customFont") private var customFont = ""
    @State private var busy = false
    @State private var message = ""

    var body: some View {
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                if store.fonts.isEmpty {
                    Text("还没有导入字体。点下面「导入字体文件」选 .ttf / .otf / .ttc（ZIP 里装字体也行）")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                } else {
                    ForEach(Array(store.fonts.enumerated()), id: \.element.id) { index, f in
                        if index > 0 {
                            Rectangle()
                                .fill(Theme.ink.opacity(0.07))
                                .frame(height: 1)
                                .padding(.leading, 36)
                        }
                        row(f)
                    }
                }
                Rectangle()
                    .fill(Theme.ink.opacity(0.07))
                    .frame(height: 1)
                    .padding(.leading, 36)
                Button {
                    pick()
                } label: {
                    SettingsRowLabel(icon: "plus.circle",
                                     title: busy ? "导入中…" : "导入字体文件",
                                     subtitle: "ttf / otf / ttc / zip（ZIP 里的字体也行）",
                                     tint: Theme.tagGreen)
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
            .padding(.horizontal, 14)
            .glassCard(cornerRadius: 16, strong: true)

            if !message.isEmpty {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func row(_ f: ImportedFont) -> some View {
        HStack(spacing: 12) {
            Text("永")
                .font(.custom(f.id, size: 20))
                .foregroundStyle(Theme.ink)
                .frame(width: 34, height: 42)
                .background(Theme.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(f.name)
                .font(.custom(f.id, size: 15))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
            Spacer()
            if customFont == f.id {
                Image(systemName: "checkmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            Button {
                store.remove(f)
                if customFont == f.id { customFont = "" }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.sub)
                    .padding(6)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture { customFont = f.id }
    }

    private func pick() {
        FilePicker.present(types: FontStore.importTypes, allowsMultiple: true, onPick: { urls in
            guard !urls.isEmpty else { return }
            busy = true
            Task { @MainActor in
                do {
                    let added = try await store.importFiles(urls)
                    message = added.isEmpty ? "没找到可用的字体文件（或者已经导入过了）" : "已导入 \(added.count) 个字体，点一下就能用"
                } catch {
                    message = "导入失败：\(error.localizedDescription)"
                }
                busy = false
            }
        })
    }
}
