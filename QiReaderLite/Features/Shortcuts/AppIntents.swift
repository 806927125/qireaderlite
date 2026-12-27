import AppIntents

// ⭐⭐⭐ 快捷指令（build 1047 · P4 第 8 项）⭐⭐⭐
//
// App 里注册两个动作（快捷指令 App 搜「轻阅」就能看到）：
//   · 搜书：带一个关键词 ⇒ 打开 App 并直接搜
//   · 继续阅读：打开 App 回书架
//
// 不写 AppShortcutsProvider 的固定短语（少一个 DSL 编译风险）⇒ 用户自己用「快捷指令」拼

struct SearchBooksIntent: AppIntent {
    static let title: LocalizedStringResource = "搜书"
    static let description = IntentDescription("打开轻阅并搜索一个关键词")
    static var openAppWhenRun: Bool = true

    @Parameter(title: "关键词")
    var keyword: String?

    init() {}

    init(keyword: String) { self.keyword = keyword }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let kw = (keyword ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        await MainActor.run { AppRouter.shared.apply(.search(kw)) }
        return .result(dialog: "已打开轻阅")
    }
}

struct ContinueReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "继续阅读"
    static let description = IntentDescription("打开轻阅回到书架，接着读")
    static var openAppWhenRun: Bool = true

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        await MainActor.run { AppRouter.shared.goHome() }
        return .result(dialog: "回到轻阅书架")
    }
}
