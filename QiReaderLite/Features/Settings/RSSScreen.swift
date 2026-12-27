import SwiftUI

// ⭐⭐⭐ RSS 订阅页（build 1047 · P4 补余项）⭐⭐⭐
//
// 加一个 RSS / Atom 地址 ⇒ 拉一份条目列表 ⇒ 点一条看摘要 / 内容
//   · 解析在 Core/RSSFeed.swift（自己扫标签，纯 Foundation）
//   · 订阅存在本机（rss.subscriptions）

struct RSSScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var subs: [RSSSubscription] = RSSStore.list()
    @State private var feed: RSSFeed?
    @State private var activeURL = ""
    @State private var busy = false
    @State private var note = ""
    @State private var reading: RSSItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    addCard
                    if !subs.isEmpty { subsCard }
                    if let feed { feedCard(feed) }
                    if !note.isEmpty {
                        Text(note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("说明：RSS 订阅 = 把一个博客 / 新闻站的 RSS / Atom 地址加进来，拉一份条目列表看；正文用 feed 里带的摘要或内容（不抓原网页）。订阅只存在本机。")
                        .font(.system(size: 11)).foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("RSS 订阅")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .sheet(item: $reading) { item in RSSItemSheet(item: item) }
        }
    }

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("加一个订阅地址")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 8) {
                TextField("https://example.com/feed.xml", text: $urlText)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                Button(busy ? "拉取中…" : "订阅") { addAndLoad() }
                    .font(.system(size: 13, weight: .semibold))
                    .disabled(busy || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private var subsCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("我的订阅（\(subs.count)）")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
                .padding(.top, 12).padding(.bottom, 4)
            ForEach(Array(subs.enumerated()), id: \.element.id) { idx, s in
                if idx > 0 { divider }
                HStack(spacing: 8) {
                    Button {
                        load(url: s.url)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.title).font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(1)
                            Text(s.url).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.sub).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Button {
                        subs = RSSStore.remove(url: s.url)
                        if activeURL == s.url { feed = nil; activeURL = "" }
                    } label: {
                        Image(systemName: "trash").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func feedCard(_ f: RSSFeed) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(f.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.top, 12)
            if !f.description.isEmpty {
                Text(f.description).font(.system(size: 11)).foregroundStyle(Theme.sub).lineLimit(2)
                    .padding(.top, 2)
            }
            Text("\(f.items.count) 条")
                .font(.system(size: 11)).foregroundStyle(Theme.sub)
                .padding(.bottom, 4)
            if f.items.isEmpty {
                Text("这个 feed 里没有条目")
                    .font(.system(size: 12)).foregroundStyle(Theme.sub).padding(.vertical, 10)
            }
            ForEach(Array(f.items.enumerated()), id: \.element.id) { idx, item in
                if idx > 0 { divider }
                Button {
                    reading = item
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title.isEmpty ? item.link : item.title)
                            .font(.system(size: 14)).foregroundStyle(Theme.ink).lineLimit(2)
                        if !item.date.isEmpty {
                            Text(item.date).font(.system(size: 10)).foregroundStyle(Theme.sub)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }

    private func addAndLoad() {
        let u = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let probe = URL(string: u), let scheme = probe.scheme?.lowercased(),
              scheme == "http" || scheme == "https", probe.host?.isEmpty == false else {
            note = "地址不对（得是 http:// 或 https:// 开头）"
            return
        }
        subs = RSSStore.add(url: u)
        urlText = ""
        load(url: u)
    }

    private func load(url: String) {
        guard let u = URL(string: url) else { note = "地址不对"; return }
        busy = true
        note = "正在拉 \(url)…"
        Task {
            defer { busy = false }
            do {
                let (data, _) = try await URLSession.shared.data(from: u)
                guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                      let f = RSSFeedParser.parse(text) else {
                    note = "拉到了，但不是能认的 RSS / Atom"
                    return
                }
                activeURL = url
                feed = f
                note = "已拉取：\(f.title)（\(f.items.count) 条）"
                if let sub = subs.first(where: { $0.url == url }), sub.title == url || sub.title.isEmpty {
                    subs = RSSStore.add(url: url, title: f.title)
                }
            } catch {
                note = "拉取失败：\(error.localizedDescription)"
            }
        }
    }
}

// MARK: - 单条阅读

struct RSSItemSheet: View {
    let item: RSSItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(item.title.isEmpty ? "（无标题）" : item.title)
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                    if !item.date.isEmpty {
                        Text(item.date).font(.system(size: 11)).foregroundStyle(Theme.sub)
                    }
                    if !item.link.isEmpty {
                        Button {
                            UIPasteboard.general.string = item.link
                            Toast.show("已复制链接")
                        } label: {
                            Label("复制原文链接", systemImage: "link").font(.system(size: 12))
                        }
                        .buttonStyle(.plain)
                    }
                    Text(item.content.isEmpty ? "（这条没有摘要 / 内容）" : item.content)
                        .font(.system(size: 14)).foregroundStyle(Theme.ink.opacity(0.9))
                        .lineSpacing(4)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("条目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
        }
    }
}
