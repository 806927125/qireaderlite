import SwiftUI

// ⭐⭐⭐⭐⭐ **书摘分享卡片**（2026-12-26「全做」P2）⭐⭐⭐⭐⭐
//
//  链路：柴阅阅读器划词菜单「书摘卡片」→ vendor 钩子 `ReaderAIAction.onShareCard(摘录, 书名, 章节)`
//        → 宿主 `QuoteCardCenter.shared.request` → 阅读器那一层 .sheet 弹本面板
//        → 卡片预览 + 「分享卡片图片」（ImageRenderer 渲染成图 → 系统分享面板）+ 「复制文字版」
//
//  ⚠️ 不直接写相册（那要 NSPhotoLibraryAddUsageDescription 权限）；走系统分享面板里自带的「存储图像」
//  ⚠️ 本文件只 import SwiftUI ⇒ 不碰柴阅模型（无同名类型冲突）⭐⭐⭐

@MainActor
final class QuoteCardCenter: ObservableObject {
    struct Ask: Identifiable {
        let id = UUID()
        let text: String
        let book: String
        let chapter: String
    }

    static let shared = QuoteCardCenter()
    @Published var ask: Ask?

    /// vendor 钩子调它（划词菜单点「书摘卡片」）
    func request(text: String, book: String, chapter: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        ask = Ask(text: t, book: book, chapter: chapter)
    }
}

struct QuoteCardSheet: View {
    let ask: QuoteCardCenter.Ask
    @Environment(\.dismiss) private var dismiss
    @State private var rendered: UIImage?
    @State private var showShare = false
    @State private var note = ""

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd"
        return f
    }()

    private var bookLine: String {
        let b = QuoteCardFormatter.normalized(ask.book)
        let c = QuoteCardFormatter.normalized(ask.chapter)
        var s = "——《" + (b.isEmpty ? "未命名" : b) + "》"
        if !c.isEmpty { s += " · " + c }
        return s
    }

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                VStack(spacing: 12) {
                    ScrollView {
                        cardView
                            .padding(.horizontal, 18)
                            .padding(.top, 10)
                            .padding(.bottom, 6)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    if !note.isEmpty {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.accent)
                    }
                    HStack(spacing: 12) {
                        Button {
                            renderAndShare()
                        } label: {
                            Label("分享卡片图片", systemImage: "square.and.arrow.up")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        Button {
                            copyText()
                        } label: {
                            Label("复制文字版", systemImage: "doc.on.doc")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(height: 44)
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }
            }
            .navigationTitle("书摘卡片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("关闭") { dismiss() } } }
            .sheet(isPresented: $showShare) {
                if let img = rendered {
                    ShareSheet(items: [img])
                }
            }
        }
    }

    // MARK: 卡片本体（预览 + 渲染成图共用）

    private var cardView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("「" + QuoteCardFormatter.clipped(ask.text) + "」")
                .font(.system(size: 17, weight: .regular, design: .serif))
                .foregroundStyle(Theme.ink)
                .lineSpacing(6)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Rectangle()
                    .fill(Theme.accent)
                    .frame(width: 18, height: 2)
                Text(bookLine)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                    .lineLimit(2)
            }
            HStack {
                Text("轻阅 Lite · 书摘")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.sub.opacity(0.8))
                Spacer()
                Text(Self.dateFormatter.string(from: Date()))
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.sub.opacity(0.8))
            }
        }
        .padding(20)
        .frame(width: 330, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Terminal.glass2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Theme.accent.opacity(0.25), lineWidth: 1)
        )
    }

    // MARK: 动作

    @MainActor
    private func renderAndShare() {
        // 渲染成图：卡片 + 外面一圈底色（分隔清晰），3x 分辨率
        let content = cardView
            .padding(18)
            .background(Color(uiColor: .secondarySystemBackground))
        let renderer = ImageRenderer(content: content)
        renderer.scale = 3
        if let img = renderer.uiImage {
            rendered = img
            showShare = true
            note = ""
        } else {
            note = "生成图片失败，可以先用「复制文字版」"
        }
    }

    private func copyText() {
        UIPasteboard.general.string = QuoteCardFormatter.shareText(text: ask.text, book: ask.book, chapter: ask.chapter)
        note = "已复制文字版书摘"
        Toast.show("已复制书摘")
    }
}
