import SwiftUI

// ⭐⭐⭐⭐⭐ **一键导出诊断包**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
struct DiagBundleView: View {
    let source: BookSource
    let report: SourceTestReport?
    let logs: [String]
    let issues: [SourceStaticIssue]

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var fileURL: URL?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            UIPasteboard.general.string = text
                            Toast.show("已复制诊断包")
                        } label: {
                            Label("复制全部", systemImage: "doc.on.doc")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        if let fileURL {
                            ShareLink(item: fileURL) {
                                Label("分享文件", systemImage: "square.and.arrow.up")
                            }
                            .font(.system(size: 13, weight: .semibold))
                        }
                    }
                    Text(text)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Theme.sub)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(14)
            }
            .navigationTitle("诊断包")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .onAppear {
                guard text.isEmpty else { return }
                let compatText = SourceCompatLocalStore.promptText(forURL: source.bookSourceUrl)
                text = DiagBundle.build(source: source,
                                        reportText: report?.reportText() ?? "",
                                        logs: logs,
                                        issues: issues,
                                        compatText: compatText,
                                        snapshotCount: SourceSnapshotStore.load(for: source.bookSourceUrl).count,
                                        captureCount: CaptureStore.load(for: source.bookSourceUrl).count)
                fileURL = DiagBundle.writeFile(text, name: source.name.isEmpty ? source.bookSourceUrl : source.name)
            }
        }
    }
}
