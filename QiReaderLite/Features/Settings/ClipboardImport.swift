import Foundation
import UIKit

// ⭐⭐⭐ 剪贴板里的东西 → 导入（build 1046 · 2026-12-27「全做」清单 P4 第 4 项）⭐⭐⭐
//
// App 回前台时看一眼剪贴板（只认 书源 JSON / 配置分享码 / 进度码）⇒ 顶部弹个小条问要不要导入
//   · 判定逻辑在 Core/ClipboardDetect.swift（纯 Foundation，沙盒真测）
//   · 写入动作在这里：书源进源仓、分享码进设置、进度码改书架进度

@MainActor
enum ClipboardImport {
    /// 读剪贴板（没内容就 nil）
    static func readText() -> String? {
        let pb = UIPasteboard.general
        guard pb.hasStrings else { return nil }
        return pb.string
    }

    /// 处理一条剪贴板文本；返回给用户看的一句话
    static func handle(_ text: String, kind: ClipboardKind, store: SourceStore, library: LibraryStore) -> String {
        switch kind {
        case .sourceJSON:
            // ⭐⭐⭐ build 1059：导入流程必须 archive:false（解析时就存档 ⇒ 污染判定基准 ⇒ 永远「未变」）⭐⭐⭐
            guard let data = text.data(using: .utf8), let parsed = try? BookSourceParser.parse(data, archive: false) else {
                return "这份书源 JSON 解不开"
            }
            let raw = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            let stats = store.importSources(parsed, raws: BookSourceParser.rawDicts(from: raw))
            return "已导入书源：\(stats.summary)"
        case .shareCode:
            guard let dict = ShareCode.decode(text) else { return "这条分享码不对（格式或校验没过）" }
            let n = ShareCodeSupport.apply(dict)
            return "已导入 \(n) 项设置"
        case .progressCode:
            guard let p = ProgressCode.decode(text) else { return "这条进度码不对（格式或校验没过）" }
            let target = library.items.first {
                $0.book.name == p.bookName && (p.author.isEmpty || $0.book.author == p.author)
            } ?? library.items.first { !p.origin.isEmpty && $0.book.origin == p.origin && $0.book.name == p.bookName }
            guard let item = target else { return "书架上没有《\(p.bookName)》—— 先把这本书加进书架" }
            library.saveProgress(bookID: item.book.id, chapterIndex: p.chapterIndex, ratio: p.ratio,
                                 chapterTitle: p.chapterTitle, chapterPos: 0, chapterURL: "")
            return "已把《\(p.bookName)》的进度改到第 \(p.chapterIndex + 1) 章"
        case .bookLink, .none:
            return ""
        }
    }
}
