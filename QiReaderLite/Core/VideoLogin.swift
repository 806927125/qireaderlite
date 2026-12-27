import Foundation

// ⭐⭐⭐ 影视来源登录态（build 1041）⭐⭐⭐
//
// 背景：黑桃（heitao）这类站方把播放页改成「会员专享」⇒ 必须**登录**才给播放配置（player_aaaa）
//   站方登录表单 = POST /index.php/user/login + 图形验证码 ⇒ 表单在 App 里没法自动填 ⇒ **只能在浏览器里登**
//   ⇒ 宿主：内置浏览器登完 → 把 Cookie 头收下来 → 存在这儿 → 之后抓取该源时**带上登录态**
//
// 纯 Foundation（只存/合并 cookie、算登录页地址）⇒ Linux 沙盒能真编真测；
//   交互在 Features/Video/VideoLoginSheet.swift，注入在 VideoJSRuntime.performFetch

/// 一本「来源 id → Cookie 头」
struct VideoLoginBook: Codable, Equatable {
    private(set) var cookies: [String: String] = [:]

    func cookie(for sourceId: String) -> String { cookies[sourceId] ?? "" }
    func hasLogin(_ sourceId: String) -> Bool { !(cookies[sourceId] ?? "").isEmpty }
    var loggedInCount: Int { cookies.values.filter { !$0.isEmpty }.count }
    var loggedInIds: [String] { cookies.filter { !$0.value.isEmpty }.map { $0.key }.sorted() }

    /// 把 "a=1; b=2" 拆成对（空段丢掉；第一段可能带属性也照收，只要含 =）
    static func pairs(_ header: String) -> [(String, String)] {
        var out: [(String, String)] = []
        for part in header.split(separator: ";") {
            let piece = part.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let eq = piece.firstIndex(of: "="), eq != piece.startIndex else { continue }
            let name = String(piece[..<eq]).trimmingCharacters(in: .whitespaces)
            let value = String(piece[piece.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { out.append((name, value)) }
        }
        return out
    }

    static func header(_ pairs: [(String, String)]) -> String {
        pairs.map { "\($0.0)=\($0.1)" }.joined(separator: "; ")
    }

    /// 合并一次 cookie 头（同名覆盖）；返回**新增/变化**的条数（0 = 完全没变）
    @discardableResult
    mutating func merge(_ header: String, for sourceId: String) -> Int {
        guard !sourceId.isEmpty, !header.isEmpty else { return 0 }
        var pairs = VideoLoginBook.pairs(cookies[sourceId] ?? "")
        var changed = 0
        for (name, value) in VideoLoginBook.pairs(header) {
            if let i = pairs.firstIndex(where: { $0.0 == name }) {
                if pairs[i].1 != value { pairs[i] = (name, value); changed += 1 }
            } else {
                pairs.append((name, value)); changed += 1
            }
        }
        guard changed > 0 else { return 0 }
        let joined = VideoLoginBook.header(pairs)
        if joined.isEmpty { cookies.removeValue(forKey: sourceId) } else { cookies[sourceId] = joined }
        return changed
    }

    @discardableResult
    mutating func clear(_ sourceId: String) -> Bool {
        guard cookies[sourceId] != nil else { return false }
        cookies.removeValue(forKey: sourceId)
        return true
    }

    @discardableResult
    mutating func clearAll() -> Int {
        let n = cookies.count
        cookies.removeAll()
        return n
    }

    static func decode(_ data: Data) -> VideoLoginBook {
        guard let book = try? JSONDecoder().decode(VideoLoginBook.self, from: data) else { return VideoLoginBook() }
        return book
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }
}

/// 登录页地址：苹果 CMS（MacCMS V10）标配 = /index.php/user/login；baseUrl 空 ⇒ 空串（不出登录入口）
enum VideoLogin {
    static func loginURL(baseUrl: String) -> String {
        var base = baseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard !base.isEmpty, base.hasPrefix("http") else { return "" }
        return base + "/index.php/user/login"
    }
}