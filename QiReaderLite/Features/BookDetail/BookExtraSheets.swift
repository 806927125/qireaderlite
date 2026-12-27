import SwiftUI
import UIKit
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐ 书籍详情页新面板（build 1046 · P4）：传进度二维码 + 导出 EPUB ⭐⭐⭐
//
//   · ProgressQRSheet：把进度编成码 + 生二维码；也能扫别人的码 / 粘贴码导入进度
//   · ExportEPUBSheet：把「已缓存章节」组装成 EPUB → 分享（可发到 Kindle / 图书 App）

struct ProgressQRSheet: View {
    let book: QiBook
    let chapterIndex: Int
    let chapterTitle: String
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var library: LibraryStore

    @State private var code = ""
    @State private var scanned = ""
    @State private var showScanner = false
    @State private var note = ""

    private var payload: ReadingProgressPayload {
        ReadingProgressPayload(bookName: book.name, author: book.author, origin: book.origin,
                               chapterIndex: max(0, chapterIndex), chapterTitle: chapterTitle, ratio: 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("这本书的进度：" + ProgressCode.summary(payload))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        if let img = SourceQRCode.image(from: Data(code.utf8), pointSize: 220) {
                            Image(uiImage: img)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 200, height: 200)
                                .frame(maxWidth: .infinity)
                        }
                        Text(code)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Theme.sub)
                            .textSelection(.enabled)
                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = code
                                Toast.show("已复制进度码")
                            } label: {
                                Label("复制进度码", systemImage: "doc.on.doc").font(.system(size: 13, weight: .medium))
                            }
                            Button {
                                showScanner = true
                            } label: {
                                Label("扫别的手机的码", systemImage: "qrcode.viewfinder").font(.system(size: 13, weight: .medium))
                            }
                        }
                        Text("在另一台手机上：扫这个码，或在「书籍详情 → 传进度二维码」里粘进下面的框")
                            .font(.system(size: 11)).foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(cornerRadius: 16, strong: true)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("粘贴别人的进度码")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
                        TextEditor(text: $scanned)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(minHeight: 70)
                            .padding(6)
                            .background(Terminal.glass2, in: .rect(cornerRadius: 10))
                        Button {
                            importProgress(scanned)
                        } label: {
                            Label("导入这条进度", systemImage: "square.and.arrow.down").font(.system(size: 13, weight: .medium))
                        }
                        .disabled(scanned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if !note.isEmpty {
                            Text(note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                        }
                    }
                    .padding(14)
                    .glassCard(cornerRadius: 16, strong: true)
                }
                .padding(14)
            }
            .navigationTitle("传进度二维码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .onAppear {
                if code.isEmpty { code = ProgressCode.encode(payload) ?? "" }
            }
            .sheet(isPresented: $showScanner) {
                NavigationStack {
                    QRScannerRepresentable(onFound: { text in
                        showScanner = false
                        scanned = text
                        importProgress(text)
                    }, onDenied: {
                        showScanner = false
                        note = "没拿到相机权限，可以从相册截屏后手动粘贴"
                    })
                    .ignoresSafeArea()
                    .navigationTitle("扫码")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { showScanner = false } } }
                }
            }
        }
    }

    private func importProgress(_ text: String) {
        guard let p = ProgressCode.decode(text) else {
            note = "这条码不对（格式或校验没过）"
            return
        }
        let target = library.items.first {
            $0.book.name == p.bookName && (p.author.isEmpty || $0.book.author == p.author)
        }
        guard let item = target else {
            note = "书架上没有《\(p.bookName)》—— 先把这本书加进书架"
            return
        }
        library.saveProgress(bookID: item.book.id, chapterIndex: p.chapterIndex, ratio: p.ratio,
                             chapterTitle: p.chapterTitle, chapterPos: 0, chapterURL: "")
        note = "已把《\(p.bookName)》的进度改到第 \(p.chapterIndex + 1) 章"
        Toast.show(note)
    }
}

// MARK: - 导出 EPUB

struct ExportEPUBSheet: View {
    let book: QiBook
    @Environment(\.dismiss) private var dismiss
    @State private var chapterCount = 0
    @State private var building = false
    @State private var exportURL: URL?
    @State private var note = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("用「已缓存章节」导出一本 EPUB")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(chapterCount > 0 ? "已缓存 \(chapterCount) 章（没缓存的章不会进 EPUB）" : "还没缓存章节 —— 先去「离线下载」把书下几章")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                Button {
                    build()
                } label: {
                    Label(building ? "正在生成…" : "生成 EPUB 并分享", systemImage: "book.closed")
                        .font(.system(size: 14, weight: .medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(building || chapterCount == 0)
                if !note.isEmpty {
                    Text(note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                }
                Text("说明：EPUB 用标准格式（不压缩存储）；分享面板里可以发给「图书」App，或者用邮件发到 Kindle 推送邮箱。")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14)
            .navigationTitle("导出 EPUB")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .onAppear { if chapterCount == 0 { chapterCount = cachedChapterCount() } }
            .sheet(isPresented: Binding(get: { exportURL != nil }, set: { if !$0 { exportURL = nil } })) {
                if let u = exportURL { ShareSheet(items: [u]) }
            }
        }
    }

    private var bookUrl: String { book.cleanBookUrl.isEmpty ? book.bookUrl : book.cleanBookUrl }

    private func loadChapters() -> [EPUBBuilder.Chapter] {
        let store = OfflineCenter.shared.chapterStore
        guard let list = store.loadChapters(bookUrl: bookUrl) else { return [] }
        var out: [EPUBBuilder.Chapter] = []
        for c in list {
            if let text = store.content(bookUrl: bookUrl, chapter: c) {
                out.append(EPUBBuilder.Chapter(title: c.title, text: text))
            }
        }
        return out
    }

    private func cachedChapterCount() -> Int {
        loadChapters().count
    }

    private func build() {
        building = true
        defer { building = false }
        let chapters = loadChapters()
        guard !chapters.isEmpty else { note = "没缓存到正文"; return }
        let data = EPUBBuilder.build(title: book.name, author: book.author, chapters: chapters)
        let safe = book.name.replacingOccurrences(of: "/", with: "_").trimmingCharacters(in: .whitespaces)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent((safe.isEmpty ? "book" : safe) + ".epub")
        do {
            try data.write(to: url, options: .atomic)
            note = "已生成（\(chapters.count) 章 · \(data.count / 1024) KB）"
            exportURL = url
        } catch {
            note = "写文件失败：\(error.localizedDescription)"
        }
    }
}
