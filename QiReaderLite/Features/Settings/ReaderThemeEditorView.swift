import SwiftUI
import UIKit
import ChaiyueReader
import UniformTypeIdentifiers

// =============================================================================
// ⭐⭐⭐⭐⭐ **主题编辑器**（2026-12-05 用户：「把柴阅的主题功能挪过来」· 编辑器 + 管理都要）⭐⭐⭐⭐⭐
//
// 柴阅的 `ReaderThemeEditorScreen` 在**宿主 App** 里（它 import 的是 ReaderKit 等内部模块）
// ⇒ 轻阅这边**不能直接搬文件** ⇒ 改成走我们刚开的 public 出口 `ChaiyueThemeEditor` ⭐⭐⭐
//
// 覆盖：改名 / 原生·网页模式 / 样式表 / 脚本 / HTML 装饰层 / 素材 / 实时预览 / 校验问题 / 保存·保存并使用
// =============================================================================
struct ReaderThemeEditorView: View {
    let id: String
    @Environment(\.dismiss) private var dismiss

    private enum Tab: String, CaseIterable {
        case css = "样式表"
        case js = "脚本"
        case html = "HTML"
        case assets = "素材"
    }

    @State private var name = ""
    @State private var css = ""
    @State private var js = ""
    @State private var html = ""
    @State private var mode: ReaderThemeMode = .native
    @State private var tab: Tab = .css
    @State private var dark = false
    @State private var page = 0
    @State private var preview: UIImage?
    @State private var issues: [String] = []
    @State private var assets: [String] = []
    @State private var picking = false
    @State private var loaded = false
    @State private var message: String?

    /// 网页模式才有 HTML 页（原生模式只有样式表 / 脚本 / 素材）
    private var tabs: [Tab] { mode == .web ? Tab.allCases : [.css, .js, .assets] }

    private var renderKey: String {
        "\(css.hashValue)|\(js.hashValue)|\(html.hashValue)|\(mode.rawValue)|\(dark)|\(page)|\(loaded)"
    }

    var body: some View {
        ZStack {
            PageBackdrop()

            ScrollView {
                VStack(spacing: 12) {
                    previewCard

                    Picker("", selection: $tab) {
                        ForEach(tabs, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    Group {
                        switch tab {
                        case .css: codeEditor($css)
                        case .js: codeEditor($js)
                        case .html: codeEditor($html)
                        case .assets: assetsPane
                        }
                    }
                    .padding(12)
                    .glassCard(cornerRadius: 16, strong: true)

                    if !issues.isEmpty, tab != .assets { issueList }

                    if let message {
                        Text(message)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.sub)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 24)
            }
        }
        .navigationTitle(name.isEmpty ? "主题" : name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { save(apply: false) } label: { Label("保存", systemImage: "square.and.arrow.down") }
                    Button { save(apply: true) } label: { Label("保存并使用", systemImage: "checkmark.circle") }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear(perform: load)
        .task(id: renderKey) {
            // ⭐ 防抖：打字时别每一键都重渲染预览
            try? await Task.sleep(for: .milliseconds(loaded ? 350 : 0))
            guard !Task.isCancelled else { return }
            render()
        }
        .onChange(of: mode) { _, new in
            if new != .web, tab == .html { tab = .css }
            if new == .web, html.isEmpty { html = ChaiyueThemeEditor.templateHTML }
        }
        .fileImporter(isPresented: $picking,
                      allowedContentTypes: [.image, .font, .data],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addAssets(urls) }
        }
    }

    // MARK: - 预览

    private var previewCard: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if mode == .web {
                    // ⚠️ 网页模式没有「原生预览图」⇒ 给一块纸色 + 说明（真效果去阅读器里看）
                    let c = ChaiyueThemeEditor.colors(css: css, dark: dark)
                    VStack(spacing: 6) {
                        Text("网页渲染")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color(uiColor: UIColor(appHex: c.ink)))
                        Text("整页交给 WebKit\n去阅读器里看效果")
                            .font(.system(size: 10))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Color(uiColor: UIColor(appHex: c.ink)).opacity(0.7))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(uiColor: UIColor(appHex: c.paper)))
                } else if let preview {
                    Image(uiImage: preview).resizable().scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(width: 132, height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                     .stroke(Theme.line, lineWidth: 1))

            VStack(alignment: .leading, spacing: 8) {
                TextField("主题名称", text: $name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .submitLabel(.done)

                toggle(title: mode == .web ? "网页渲染" : "原生排版",
                       icon: mode == .web ? "globe" : "textformat") {
                    mode = mode == .web ? .native : .web
                }
                toggle(title: dark ? "深色" : "浅色", icon: dark ? "moon" : "sun.max") { dark.toggle() }
                toggle(title: page == 0 ? "章首页" : "正文页", icon: "doc.text") { page = page == 0 ? 1 : 0 }

                if mode == .web {
                    toggle(title: "套用网页模板", icon: "sparkles") {
                        css = ChaiyueThemeEditor.templateCSS
                        js = ChaiyueThemeEditor.templateJS
                        html = ChaiyueThemeEditor.templateHTML
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .glassCard(cornerRadius: 16, strong: true)
    }

    private func toggle(title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12))
                Text(title).font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .glassCapsule()
        }
        .buttonStyle(.plain)
    }

    private func codeEditor(_ text: Binding<String>) -> some View {
        TextEditor(text: text)
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(Theme.ink)
            .scrollContentBackground(.hidden)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .frame(minHeight: 260)
    }

    private var assetsPane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("素材（样式表里用 url(文件名) 引用）")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub)
                Spacer()
                Button { picking = true } label: {
                    Label("添加", systemImage: "plus")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
            }
            if assets.isEmpty {
                Text("还没有素材")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.sub.opacity(0.7))
                    .padding(.vertical, 12)
            } else {
                ForEach(assets, id: \.self) { file in
                    HStack(spacing: 8) {
                        Text(file)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Spacer()
                        Button { copyReference(file) } label: {
                            Image(systemName: "doc.on.doc").font(.system(size: 13))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.accent)
                        Button { removeAsset(file) } label: {
                            Image(systemName: "trash").font(.system(size: 13))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.red)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private var issueList: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("校验")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.sub)
            ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                Text(issue)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.sub)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .glassCard(cornerRadius: 16)
    }

    // MARK: - 读写

    private func load() {
        guard !loaded, let s = ChaiyueThemeEditor.snapshot(id) else { return }
        name = s.name
        css = s.css
        js = s.js
        html = s.html
        mode = s.mode
        assets = ChaiyueThemeEditor.assetNames(id)
        loaded = true
    }

    private func save(apply: Bool) {
        guard var s = ChaiyueThemeEditor.snapshot(id) else { return }
        s.name = name
        s.css = css
        s.js = js
        s.html = html
        s.mode = mode
        _ = ChaiyueThemeEditor.save(s)
        if apply {
            // ⭐ 与「阅读主题」页同一套键（柴阅的 ReaderSettings 读的就是这几个）
            UserDefaults.standard.set(id, forKey: "reader.customTheme")
            UserDefaults.standard.set(id, forKey: "reader.darkTheme")
        }
        message = apply ? "已保存并使用" : "已保存"
        if !apply { dismiss() }
    }

    private func render() {
        guard loaded else { return }
        if mode == .web {
            preview = nil
            issues = ChaiyueThemeEditor.issues(css: css, js: js)
            return
        }
        let result = ChaiyueThemeEditor.renderPreview(id: id, name: name, css: css, js: js,
                                                       dark: dark, page: page,
                                                       size: Self.screenSize, insets: Self.safeInsets)
        preview = result.image
        issues = result.issues
    }

    // MARK: - 素材

    private func addAssets(_ urls: [URL]) {
        for url in urls {
            _ = try? ChaiyueThemeEditor.addAsset(url, to: id)
        }
        assets = ChaiyueThemeEditor.assetNames(id)
    }

    private func removeAsset(_ file: String) {
        ChaiyueThemeEditor.removeAsset(file, from: id)
        assets = ChaiyueThemeEditor.assetNames(id)
    }

    private func copyReference(_ file: String) {
        let ext = (file as NSString).pathExtension.lowercased()
        let isFont = ["ttf", "otf", "woff", "woff2", "ttc"].contains(ext)
        let text = isFont
            ? "@font-face { font-family: \"\((file as NSString).deletingPathExtension)\"; src: url(\"\(file)\"); }"
            : "url(\"\(file)\")"
        UIPasteboard.general.string = text
        message = "已复制引用写法"
    }

    // MARK: - 屏幕尺寸

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
    private static var screenSize: CGSize {
        keyWindow?.bounds.size ?? CGSize(width: 402, height: 874)
    }
    private static var safeInsets: UIEdgeInsets {
        keyWindow?.safeAreaInsets ?? UIEdgeInsets(top: 59, left: 0, bottom: 34, right: 0)
    }
}
