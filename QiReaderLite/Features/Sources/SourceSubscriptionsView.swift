import SwiftUI

// ⭐⭐⭐⭐⭐ **书源订阅管理页**（2026-12-16 用户拍板：「书源订阅」）⭐⭐⭐⭐⭐
//   · 添加 = 贴书源 JSON 直链（GitHub 用 raw 直链）
//   · 每条可单独刷新 / 左滑删除；顶部「全部刷新」
//   · App 启动时自动把超过 24 小时没刷的订阅刷一遍（见 QiReaderLiteApp 的 .task）
struct SourceSubscriptionsView: View {
    @EnvironmentObject private var store: SourceStore
    @ObservedObject private var subs = SourceSubscriptionStore.shared
    @ObservedObject private var patches = SourcePatchCenter.shared
    @ObservedObject private var compat = SourceCompatCenter.shared
    @Environment(\.dismiss) private var dismiss
    @State private var newURL = ""
    @State private var addError: String?
    @State private var busyID: String?
    /// 适配补丁（热更新）地址草稿 —— 2026-12-25 用户：「这些没适配的规则，app 热更新一下」
    @State private var patchURLDraft = ""

    var body: some View {
        NavigationStack {
            ZStack {
                PageBackdrop()
                ScrollView {
                    VStack(spacing: 14) {
                        patchCard
                        compatCard
                        addCard
                        if subs.items.isEmpty {
                            EmptyHint(icon: "antenna.radiowaves.left.and.right",
                                      title: "还没有订阅",
                                      subtitle: "贴一条书源 JSON 直链，站方更新规则后一键同步；每次启动也会自动同步超过一天没刷的订阅")
                                .padding(.top, 30)
                        } else {
                            ForEach(subs.items) { sub in
                                row(sub)
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .navigationTitle("书源订阅")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { patchURLDraft = patches.patchURL }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(subs.refreshing ? "刷新中…" : "全部刷新") {
                        Task { await subs.refreshAll(into: store) }
                    }
                    .disabled(subs.refreshing || subs.items.isEmpty)
                }
            }
            .alert("添加失败", isPresented: Binding(
                get: { addError != nil }, set: { if !$0 { addError = nil } })) {
                Button("好", role: .cancel) {}
            } message: { Text(addError ?? "") }
        }
    }

    /// ⭐ 适配补丁（热更新）卡片（2026-12-25）：书源规则 轻阅 还没适配 / 站方改版 ⇒ 推补丁，不用发新包
    private var patchCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("适配补丁（热更新）", systemImage: "bandage")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if patches.checking { ProgressView().controlSize(.small) }
            }
            Text("某个书源的规则 轻阅 还没适配 / 站方改版时：我们推一条补丁到远端，App 每 24 小时自动检查一次并改本机书源的规则；不用等新包。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            TextField("补丁 JSON 直链（默认官方）", text: $patchURLDraft)
                .font(.system(size: 12, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .onSubmit {
                    patches.setURL(patchURLDraft)
                    Toast.show("补丁地址已保存")
                }
            HStack {
                Toggle("自动检查", isOn: Binding(get: { patches.autoCheck }, set: { patches.autoCheck = $0 }))
                    .font(.system(size: 13))
                    .tint(Theme.accent)
                Spacer()
                Button {
                    patches.setURL(patchURLDraft)
                    Task {
                        let r = await patches.refresh(store: store)
                        Toast.show(r)
                    }
                } label: {
                    Label("检查更新", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
                .disabled(patches.checking)
            }
            if patches.lastCheck != nil || !patches.lastResult.isEmpty {
                Text((patches.lastCheck.map { Self.patchTimeText($0) } ?? "") + (patches.lastResult.isEmpty ? "" : " · " + patches.lastResult))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    /// ⭐ 兼容规则库（热更新）卡片（2026-12-25）：引擎 JS 预置层，补 Packages / java.* / okhttp 这类 API 缺口
    private var compatCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("兼容规则库（热更新）", systemImage: "puzzlepiece.extension")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if compat.checking { ProgressView().controlSize(.small) }
            }
            Text("引擎 JS 预置层：补「引擎没模拟、书源却要用」的 API（如 Packages.android.os.Build、okhttp → java.ajax、java.* 默认值）。它会在书源 jsLib 前后自动执行，更新后不用发新包；只能补 JS/API 层，改不了引擎的 Swift 行为。")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
                .fixedSize(horizontal: false, vertical: true)
            Text(compat.hasLibrary ? "当前：\(compat.loadedSummary)" : "当前：未加载规则库（用内置默认）")
                .font(.system(size: 11))
                .foregroundStyle(Theme.sub)
            HStack {
                Toggle("自动检查", isOn: Binding(get: { compat.autoCheck }, set: { compat.setAutoCheck($0) }))
                    .font(.system(size: 13))
                    .tint(Theme.accent)
                Spacer()
                Button {
                    Task {
                        let r = await compat.refresh()
                        Toast.show(r)
                    }
                } label: {
                    Label("检查规则库更新", systemImage: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                }
                .disabled(compat.checking)
            }
            if compat.lastCheck != nil || !compat.lastResult.isEmpty {
                Text((compat.lastCheck.map { Self.patchTimeText($0) } ?? "") + (compat.lastResult.isEmpty ? "" : " · " + compat.lastResult))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // ⭐⭐⭐⭐⭐ **变更公告**（这次规则库改了什么）
            if compat.remoteVersion > 0 {
                Text("本次规则库：v\(compat.remoteVersion)" + (compat.remoteUpdated.isEmpty ? "" : "（\(compat.remoteUpdated)）")
                     + (compat.remoteNote.isEmpty ? "" : "\n" + compat.remoteNote))
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // ⭐⭐⭐⭐⭐ **安全网：逐条开关 + 灰度/签名状态 + 按源开关**
            if !compat.entries.isEmpty {
                Divider().opacity(0.3)
                Text("安全网：条目开关 / 灰度 / 签名")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                ForEach(compat.entries, id: \.id) { e in
                    compatEntryRow(e)
                }
            }
            // ⭐⭐⭐⭐⭐ **回滚**：本机保留的历史版本
            if !compat.history.isEmpty {
                Divider().opacity(0.3)
                Text("历史版本（可一键回滚）")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.sub)
                ForEach(Array(compat.history.enumerated()), id: \.offset) { idx, h in
                    HStack {
                        Text("v\(h.version)" + (h.updated.isEmpty ? "" : " · " + h.updated) + " · " + Self.patchTimeText(Date(timeIntervalSince1970: h.time)))
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.sub)
                        Spacer()
                        Button("回滚") {
                            Toast.show(compat.rollback(to: h))
                        }
                        .font(.system(size: 12, weight: .semibold))
                    }
                }
            }
        }
        .padding(12)
        .background(Terminal.glass2, in: .rect(cornerRadius: 12))
    }

    /// ⭐ 单条 compat 条目：开关 + 灰度 + 签名 + 按源总开关
    private func compatEntryRow(_ e: SourceCompatEntry) -> some View {
        let decision = compat.decision(for: e)
        let reason: String
        switch decision {
        case .apply: reason = "生效中"
        case .disabledByUser: reason = "已被你禁用"
        case .sourceOff: reason = "该源已关闭规则库"
        case .grayMiss: reason = "灰度未命中（\(e.percent)%）"
        case .remoteDisabled: reason = "远端已停用"
        case .badSignature: reason = "签名校验不通过（不执行）"
        }
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: Binding(get: { compat.isEntryEnabled(e.id) },
                                     set: { compat.setEntryEnabled($0, id: e.id) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.url.isEmpty ? (e.nameContains.isEmpty ? e.id : e.nameContains) : e.url)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(reason + " · 灰度 " + String(e.percent) + "%" + (e.isSigned ? " · 已签名" : " · 未签名"))
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .toggleStyle(.switch)
                .tint(Theme.accent)
            }
            if !e.url.isEmpty {
                Toggle("这个源整体关闭规则库", isOn: Binding(get: { compat.isSourceEnabled(e.url) },
                                                       set: { compat.setSourceEnabled($0, url: e.url) }))
                    .font(.system(size: 10))
                    .tint(Theme.accent)
            }
        }
        .padding(8)
        .background(Terminal.glass2, in: .rect(cornerRadius: 8))
    }

    private static func patchTimeText(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: d)
    }

    private var addCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("https://…/sources.json", text: $newURL, axis: .vertical)
                .font(.system(size: 13, design: .monospaced))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            HStack {
                Text("书源 JSON 直链；GitHub 用 raw.githubusercontent.com")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.sub)
                Spacer()
                Button {
                    if let err = subs.add(url: newURL) {
                        addError = err
                    } else {
                        let added = newURL
                        newURL = ""
                        // 订完立刻刷一次 ⇒ 用户马上看到「新增 N 个」而不是空订阅
                        Task {
                            let id = added.trimmingCharacters(in: .whitespacesAndNewlines)
                            let r = await subs.refresh(id, into: store)
                            Toast.show("订阅已同步：\(r)")
                        }
                    }
                } label: {
                    Text("订阅")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .frame(height: 32)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(newURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(14)
        .glassCard(cornerRadius: 16)
    }

    private func row(_ sub: SourceSubscription) -> some View {
        HStack(spacing: 11) {
            Image(systemName: "antenna.radiowaves.left.and.right")
                .font(.system(size: 17))
                .foregroundStyle(Theme.tagBlue)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(sub.displayName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Text(sub.url)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.sub.opacity(0.8))
                    .lineLimit(1)
                if let r = sub.lastResult {
                    Text(statusLine(sub, result: r))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.sub)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 6)
            if busyID == sub.id || subs.refreshing {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    busyID = sub.id
                    Task {
                        let r = await subs.refresh(sub.id, into: store)
                        busyID = nil
                        Toast.show("\(sub.displayName)：\(r)")
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .liquidGlass(cornerRadius: 999)
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 16)
        .contextMenu {
            Button(role: .destructive) {
                subs.remove(sub.id)
            } label: { Label("删除订阅", systemImage: "trash") }
        }
    }

    private func statusLine(_ sub: SourceSubscription, result: String) -> String {
        if let t = sub.lastRefreshAt {
            let f = DateFormatter()
            f.dateFormat = "MM-dd HH:mm"
            return "\(f.string(from: t)) · \(result)"
        }
        return result
    }
}