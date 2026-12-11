import SwiftUI

/// ⭐⭐⭐⭐⭐ **登录头编辑器**（2026-12-12 · 补 Leaflow 的 `_loginHeaderText`）⭐⭐⭐⭐⭐
///
/// ⚠️⚠️ **粘进来什么就原样存什么**（站方 token / JSON 头表 / 头部行都行）⭐⭐⭐
///   ⚠️ 唯一要提醒的是 **「Cookie: …」= 宿主旧格式** ⇒ 每个 op 的自愈都会清掉它
///     ⇒ 要放 Cookie 请写成 **JSON 头表** `{"Cookie":"…"}`（这才是引擎认的形态）⭐⭐⭐
struct LoginHeaderEditorSheet: View {
    let initial: String
    let onSave: (String) -> Void
    let onCancel: () -> Void

    @State private var text = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text("粘进来什么就原样存什么：站方 token / JSON 头表 / 头部行都行。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 160)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).stroke(.quaternary))
                Text("当前形态：" + LoginHeaderShape.describe(text))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if text.hasPrefix("Cookie: ") {
                    Text("⚠️「Cookie: …」是宿主旧格式 ⇒ 每个操作都会被自愈清掉。"
                         + "要放 Cookie 请写成 JSON 头表：{\"Cookie\":\"…\"}")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
            .navigationTitle("编辑登录头")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { onCancel() } }
                ToolbarItem(placement: .confirmationAction) { Button("保存") { onSave(text) } }
            }
            .onAppear { text = initial }
        }
    }
}
