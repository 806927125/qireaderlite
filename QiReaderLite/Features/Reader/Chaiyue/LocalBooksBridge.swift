import Foundation
import UIKit
import UniformTypeIdentifiers
import LegadoEngine
import ChaiyueReader

// ⭐⭐⭐⭐⭐ **本地导入（TXT/EPUB）的宿主桥**（2026-12-16 用户拍板：「本地导入」）⭐⭐⭐⭐⭐
//
// ⚠️ 命名纪律：本文件 import ChaiyueReader ⇒ 柴阅的 Book/BookChapter 进了命名空间
//   ⇒ 宿主类型一律写 QiBook / QiChapter；柴阅类型一律写 LegadoEngineHost.BookModel / .ChapterModel ⭐⭐⭐
//
// 链路：文件选择器 / 「文件」App 送进来 ⇒ 拷进沙盒 LocalBooks 目录 ⇒ 解析目录验证
//   ⇒ 入轻阅书架（origin = loc_book）⇒ 书架点书走 ShelfReaderLauncher 的本地分支
//   ⇒ 阅读器正文走 BookContentService 的 isLocal 分支（LocalBookStore）⭐⭐⭐
@MainActor
enum LocalBooksBridge {

    /// 全 App 共用一份本地书仓（解析缓存共享：导入时验证过的书，开书不用再解析一遍）
    static let store = LocalBookStore(root: AppPaths.chaiyueDir.appendingPathComponent("LocalBooks", isDirectory: true))

    /// 本地书的目录（柴阅章 → 宿主章；url 用下标字符串，正文按 index 回查字节偏移）
    static func hostChapters(for book: QiBook) throws -> [QiChapter] {
        var model = LegadoEngineHost.BookModel(bookUrl: book.bookUrl)
        model.origin = "loc_book"
        model.name = book.name
        return try store.chapters(for: model).map {
            QiChapter(url: $0.url, title: $0.title, index: $0.index)
        }
    }

    /// 导入一个 TXT/EPUB 文件：拷进沙盒 → 解析验证 → 入书架
    static func importFile(_ url: URL, into library: LibraryStore) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let ext = url.pathExtension.lowercased()
        guard ext == "txt" || ext == "epub" else {
            Toast.show("只支持 TXT / EPUB，这个文件是 .\(ext)")
            return
        }
        do {
            // 同名文件不覆盖（可能是不同的书）⇒ 加序号
            let base = url.deletingPathExtension().lastPathComponent
            var dest = store.root.appendingPathComponent(url.lastPathComponent)
            var n = 1
            while FileManager.default.fileExists(atPath: dest.path) {
                dest = store.root.appendingPathComponent("\(base)-\(n).\(ext)")
                n += 1
            }
            try FileManager.default.copyItem(at: url, to: dest)
            var book = QiBook(origin: "loc_book", bookUrl: dest.path,
                              name: dest.deletingPathExtension().lastPathComponent)
            book.author = "本地导入"
            book.sourceName = "本地书籍"
            book.intro = "从「\(url.lastPathComponent)」导入的本地书（\(ext.uppercased())）"
            // 先解析验证：解析不出目录的书不入架（错误要看得见）
            let chapters = try hostChapters(for: book)
            book.lastChapter = chapters.last?.title ?? ""
            book.detailLoaded = true
            if library.contains(book) {
                Toast.show("《\(book.name)》已经在书架里了")
                return
            }
            _ = library.add(book)
            Toast.show("已导入《\(book.name)》· \(chapters.count) 章")
        } catch {
            Toast.show("导入失败：\(error.localizedDescription)")
        }
    }

    /// 弹文件选择器选 TXT/EPUB（可多选）
    static func pickAndImport(into library: LibraryStore) {
        FilePicker.present(types: [.plainText, .epub], allowsMultiple: true) { urls in
            for u in urls { importFile(u, into: library) }
        }
    }
}