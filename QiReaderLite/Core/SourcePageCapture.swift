import Foundation

/// 页源码捕获（五阶段原始响应）—— 引擎诊断出口 `__源文` ⇒ `LegadoEngineBackend.takeSource` ⇒ 存这里
enum SourcePageCapture {
    struct Page: Identifiable, Equatable, Sendable {
        var id: String { kind }
        /// search / discover / detail / toc / content
        let kind: String
        let url: String
        let finalURL: String
        let status: String
        let body: String
        var bytes: Int { body.utf8.count }
    }

    static let kinds = ["search", "discover", "detail", "toc", "content"]

    private static let lock = NSLock()
    private static var pages: [String: Page] = [:]

    static func store(kind: String, url: String, finalURL: String, status: String, body: String) {
        guard !kind.isEmpty, !body.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        pages[kind] = Page(kind: kind, url: url, finalURL: finalURL.isEmpty ? url : finalURL, status: status, body: body)
    }

    static func page(_ kind: String) -> Page? {
        lock.lock(); defer { lock.unlock() }
        return pages[kind]
    }

    static func clear() {
        lock.lock(); defer { lock.unlock() }
        pages.removeAll()
    }
}
