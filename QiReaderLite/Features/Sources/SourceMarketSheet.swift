import SwiftUI

// ⭐⭐⭐ 书源市场（build 1047 · P4 补余项）⭐⭐⭐
//
// 轻阅没有自己的后端 ⇒ 市场地址由用户自己填（存在 market.url）；拉一份 JSON 目录 ⇒ 按分组一键导入
// 解析在 Core/SourceMarket.swift（纯 Foundation）

struct SourceMarketSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: SourceStore
    @AppStorage(SourceMarket.urlKey) private var savedURL = ""
    @State private var urlText = ""
    @State private var entries: [MarketEntry] = []
    @State private var busy = false
    @State private var note = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    urlCard
                    if !entries.isEmpty { listCard }
                    if !note.isEmpty {
                        Text(note).font(.system(size: 12)).foregroundStyle(Theme.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("说明：书源市场 = 一份 JSON 目录（{ markets: [ { name, description, sources: [书源…] } ] }，也吃纯书源数组）。地址自己填、存在本机；拉下来按分组导入（走书源导入同一套新增/更新口径）。")
                        .font(.system(size: 11)).foregroundStyle(Theme.sub)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            .navigationTitle("书源市场")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .onAppear { if urlText.isEmpty { urlText = savedURL } }
        }
    }

    private var urlCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("市场地址")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 8) {
                TextField("https://…/market.json", text: $urlText)
                    .font(.system(size: 12, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(8)
                    .background(Terminal.glass2, in: .rect(cornerRadius: 8))
                Button(busy ? "拉取中…" : "拉取") { fetch() }
                    .font(.system(size: 13, weight: .semibold))
                    .disabled(busy || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(SourceMarket.summary(entries))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub)
                .padding(.top, 12).padding(.bottom, 4)
            ForEach(Array(entries.enumerated()), id: \.element.id) { idx, e in
                if idx > 0 { divider }
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(e.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        Text("\(e.count) 个").font(.system(size: 11)).foregroundStyle(Theme.sub)
                        Spacer(minLength: 0)
                    }
                    if !e.detail.isEmpty {
                        Text(e.detail).font(.system(size: 11)).foregroundStyle(Theme.sub).lineLimit(2)
                    }
                    Button {
                        importEntry(e)
                    } label: {
                        Label("导入这一组", systemImage: "square.and.arrow.down")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.accent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.vertical, 10)
            }
        }
        .padding(.horizontal, 14)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private var divider: some View {
        Rectangle().fill(Theme.line).frame(height: 1)
    }

    private func fetch() {
        let u = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard SourceMarket.isMarketURL(u), let url = URL(string: u) else {
            note = "市场地址得是 http:// 或 https:// 开头"
            return
        }
        savedURL = u
        busy = true
        note = "正在拉市场…"
        Task {
            defer { busy = false }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let list = SourceMarket.parse(data)
                entries = list
                note = list.isEmpty ? "拉到了，但里面没有可导入的书源" : SourceMarket.summary(list)
            } catch {
                note = "拉取失败：\(error.localizedDescription)"
            }
        }
    }

    private func importEntry(_ e: MarketEntry) {
        guard let data = try? JSONSerialization.data(withJSONObject: e.sources),
              // ⭐⭐⭐ build 1059：导入流程必须 archive:false（解析时就存档 ⇒ 污染判定基准）⭐⭐⭐
              let parsed = try? BookSourceParser.parse(data, archive: false) else {
            note = "这一组解析不了"
            return
        }
        let raw = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
        let stats = store.importSources(parsed, raws: BookSourceParser.rawDicts(from: raw))
        note = "已导入「\(e.name)」：\(stats.summary)"
        Toast.show(note)
    }
}
