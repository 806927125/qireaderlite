import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// =============================================================================
// ⭐⭐⭐⭐⭐ **元数据补全**（2026-12-26「全做」P1）⭐⭐⭐⭐⭐
//   · 用书名 + 作者去 Google Books / Open Library 找候选（封面 / 作者 / 简介）
//   · 用户点一个候选 ⇒ 写回书架的 Book（author / intro / coverUrl）
//   · 纯 Foundation（URLSession + JSONSerialization）⇒ 沙盒能真编真跑
// =============================================================================

struct MetadataCandidate: Equatable, Identifiable {
    var id: String { "\(sourceName)|\(title)|\(authors)" }
    let sourceName: String
    let title: String
    let authors: String
    let intro: String
    let coverURL: String
    let publisher: String
    let year: String
}

enum MetadataEnrich {
    static func search(title: String, author: String) async -> [MetadataCandidate] {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return [] }
        var out: [MetadataCandidate] = []
        out += await searchGoogleBooks(title: t, author: author)
        if out.count < 3 { out += await searchOpenLibrary(title: t, author: author) }
        // 去重（封面/标题相同的）
        var seen = Set<String>()
        return out.filter { c in seen.insert(c.title + "|" + c.authors + "|" + c.coverURL).inserted }
    }

    private static func searchGoogleBooks(title: String, author: String) async -> [MetadataCandidate] {
        var q = "intitle:" + title
        let a = author.trimmingCharacters(in: .whitespacesAndNewlines)
        if !a.isEmpty { q += "+inauthor:" + a }
        guard let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://www.googleapis.com/books/v1/volumes?q=\(enc)&maxResults=8&langRestrict=zh") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["items"] as? [[String: Any]] else { return [] }
        var out: [MetadataCandidate] = []
        for it in items {
            guard let vi = it["volumeInfo"] as? [String: Any] else { continue }
            let name = (vi["title"] as? String) ?? ""
            guard !name.isEmpty else { continue }
            let authors = (vi["authors"] as? [String])?.joined(separator: " / ") ?? ""
            let intro = (vi["description"] as? String) ?? ""
            let links = vi["imageLinks"] as? [String: Any]
            var cover = (links?["thumbnail"] as? String) ?? (links?["smallThumbnail"] as? String) ?? ""
            if cover.hasPrefix("http://") { cover = "https://" + cover.dropFirst(7) }
            let publisher = (vi["publisher"] as? String) ?? ""
            let date = (vi["publishedDate"] as? String) ?? ""
            let year = String(date.prefix(4))
            out.append(MetadataCandidate(sourceName: "Google Books", title: name, authors: authors,
                                         intro: intro, coverURL: cover, publisher: publisher, year: year))
        }
        return out
    }

    private static func searchOpenLibrary(title: String, author: String) async -> [MetadataCandidate] {
        let a = author.trimmingCharacters(in: .whitespacesAndNewlines)
        var comps = URLComponents(string: "https://openlibrary.org/search.json")
        var items = [URLQueryItem(name: "title", value: title), URLQueryItem(name: "limit", value: "5")]
        if !a.isEmpty { items.append(URLQueryItem(name: "author", value: a)) }
        comps?.queryItems = items
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = obj["docs"] as? [[String: Any]] else { return [] }
        var out: [MetadataCandidate] = []
        for d in docs.prefix(5) {
            let name = (d["title"] as? String) ?? ""
            guard !name.isEmpty else { continue }
            let authors = (d["author_name"] as? [String])?.joined(separator: " / ") ?? ""
            let year = d["first_publish_year"].map { String(describing: $0) } ?? ""
            let coverId = d["cover_i"].map { String(describing: $0) } ?? ""
            let cover = coverId.isEmpty ? "" : "https://covers.openlibrary.org/b/id/\(coverId)-L.jpg"
            out.append(MetadataCandidate(sourceName: "Open Library", title: name, authors: authors,
                                         intro: "", coverURL: cover, publisher: "", year: year))
        }
        return out
    }
}
