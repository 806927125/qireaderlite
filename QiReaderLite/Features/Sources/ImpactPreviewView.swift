import SwiftUI

// ⭐⭐⭐⭐⭐ **规则改动影响面预览**（2026-12-26「全做」P0）⭐⭐⭐⭐⭐
//   · 改补丁 / 兼容规则库前，先列出会命中哪些本机书源（按 url / nameContains / 规则指纹）
//   · 补丁：会打上 / 已是最新 / 指纹不符跳过；规则库：生效中 / 已禁用 / 灰度未命中 / 签名不过
struct ImpactPreviewView: View {
    @EnvironmentObject private var store: SourceStore
    @Environment(\.dismiss) private var dismiss

    @State private var loading = true
    @State private var patchLines: [String] = []
    @State private var compatLines: [String] = []
    @State private var errorText = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if loading {
                        ProgressView("计算影响面…")
                    }
                    if !errorText.isEmpty {
                        Text(errorText).font(.system(size: 12)).foregroundStyle(.orange)
                    }
                    section("适配补丁", patchLines)
                    section("兼容规则库", compatLines)
                }
                .padding(14)
            }
            .navigationTitle("影响面预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("好") { dismiss() } } }
            .task { await load() }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ lines: [String]) -> some View {
        Text(title + "（" + String(lines.count) + " 条）")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Theme.ink)
        if lines.isEmpty {
            Text("没有命中本机书源").font(.system(size: 11)).foregroundStyle(Theme.sub)
        } else {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                Text(l)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .background(Terminal.glass2, in: .rect(cornerRadius: 8))
            }
        }
    }

    private func load() async {
        loading = true
        // ① 补丁表
        if let url = URL(string: SourcePatchCenter.shared.patchURL) {
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            if let (data, _) = try? await URLSession.shared.data(for: req), let set = SourcePatchCodec.parse(data) {
                var lines: [String] = []
                for p in set.patches {
                    let hits = store.sources.filter { SourcePatchCodec.matches(p, source: $0) }
                    if hits.isEmpty { continue }
                    for s in hits {
                        let state: String
                        if SourcePatchCodec.fingerprintMatches(p, source: s) { state = "会打补丁" }
                        else if SourcePatchCodec.isApplied(p, source: s) { state = "已是最新" }
                        else { state = "指纹不符 ⇒ 跳过" }
                        lines.append("\(p.id) → 《\(s.name)》 · \(state)")
                    }
                }
                patchLines = lines
            } else {
                errorText = "补丁表拉取失败（先点一次「检查更新」确保本机缓存）"
            }
        }
        // ② 兼容规则库（用当前生效的条目 + 本机书源）
        var lines: [String] = []
        let disabledIDs = SourceCompatLocalStore.disabledEntryIDs()
        let disabledSources = SourceCompatLocalStore.disabledSourceURLs()
        for e in SourceCompatCenter.shared.entries {
            let hits = store.sources.filter { s in
                (!e.url.isEmpty && e.url == s.bookSourceUrl) || (!e.nameContains.isEmpty && s.name.contains(e.nameContains))
            }
            if hits.isEmpty { continue }
            for s in hits {
                let d = SourceCompatSafety.decision(e, sourceURL: s.bookSourceUrl,
                                                     disabledEntryIDs: disabledIDs,
                                                     disabledSourceURLs: disabledSources)
                let state: String
                switch d {
                case .apply: state = "生效中"
                case .disabledByUser: state = "单条已禁用"
                case .sourceOff: state = "该源已关闭规则库"
                case .grayMiss: state = "灰度未命中"
                case .remoteDisabled: state = "远端已停用"
                case .badSignature: state = "签名不过 ⇒ 不执行"
                }
                lines.append("\(e.id.prefix(18)) → 《\(s.name)》 · \(state) · 灰度 \(e.percent)%")
            }
        }
        compatLines = lines
        loading = false
    }
}
