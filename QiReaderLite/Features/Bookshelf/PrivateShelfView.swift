import SwiftUI

// ⭐⭐⭐⭐⭐ **私密书架**（2026-12-16 用户拍板：「私密书架」）⭐⭐⭐⭐⭐
//
// 规则：
//   ① 移进来的书在普通书架/驾驶舱/最近阅读/搜索里**都不露脸**（deriveShelf 先剔掉）⭐⭐⭐
//   ② 进这页必须过 **Face ID / Touch ID / 锁屏密码**（AppLockController.authenticate，
//      与 App 锁同一条系统降级链；**App 锁没开也能用**——验证是独立的）⭐⭐⭐
//   ③ 离开这页（返回/pop）⇒ 重新上锁；下次进来重新验证 ⭐⭐⭐
//   ④ 点书同样**原地开阅读器**（不经过详情页，与书架同一套 ShelfReaderLauncher）⭐⭐⭐
//   ⑤ 追更通知跳过私密书（ShelfUpdateCenter）——书名不许出现在通知里 ⭐⭐⭐
struct PrivateShelfView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var sources: SourceStore
    @StateObject private var launcher = ShelfReaderLauncher()

    @State private var unlocked = false
    @State private var verifying = false
    @State private var failed = false

    private var items: [LibraryItem] {
        library.items
            .filter { $0.inPrivateShelf }
            .sorted { ($0.lastReadAt ?? $0.addedAt) > ($1.lastReadAt ?? $1.addedAt) }
    }

    var body: some View {
        ZStack {
            PageBackdrop()
            if unlocked {
                list
            } else {
                lockPanel
            }
        }
        .navigationTitle("私密书架")
        .navigationBarTitleDisplayMode(.inline)
        .task { await verify() }
        // ⭐⭐⭐ 离开这页就重新上锁（回来要重新验证；阅读器盖上来不算离开）⭐⭐⭐
        .onDisappear { unlocked = false }
        .shelfDirectReader(launcher)
    }

    // MARK: - 验证门

    private var lockPanel: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 40))
                .foregroundStyle(Terminal.cyan)
            Text("私密书架已上锁")
                .font(.system(size: 18, weight: .bold, design: .serif))
                .foregroundStyle(Terminal.ink)
            Text(failed
                 ? "验证没过（设备没设锁屏密码的话，先去系统设置设一个）"
                 : "验证 \(AppLockController.shared.biometryName) 后查看")
                .font(.system(size: 13))
                .foregroundStyle(Terminal.dim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            if verifying {
                ProgressView()
            } else {
                Button {
                    Task { await verify() }
                } label: {
                    Label(failed ? "重试验证" : "立即验证", systemImage: "faceid")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Terminal.bg)
                        .padding(.horizontal, 26)
                        .padding(.vertical, 11)
                        .terminalGradientButton()
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func verify() async {
        guard !unlocked, !verifying else { return }
        verifying = true
        defer { verifying = false }
        let ok = await AppLockController.shared.authenticate(reason: "解锁私密书架")
        unlocked = ok
        failed = !ok
    }

    // MARK: - 书单（验证过了才渲染）

    private var list: some View {
        ScrollView {
            if items.isEmpty {
                EmptyHint(icon: "lock.open",
                          title: "私密书架还是空的",
                          subtitle: "在书架长按一本书 →「移入私密书架」")
                    .padding(.top, 40)
            } else {
                LazyVStack(spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        Button {
                            launcher.open(item.book, key: "priv-" + item.id,
                                          sources: sources, library: library)
                        } label: {
                            ShelfCard(item: item, coverBox: launcher.frameBox(for: "priv-" + item.id))
                        }
                        .buttonStyle(.plain)
                        .cardAppear(i)
                        .contextMenu {
                            Button {
                                library.update(item.book.id) { $0.isPrivate = false }
                                Toast.show("已移回普通书架")
                            } label: { Label("移出私密书架", systemImage: "lock.open") }
                            Button(role: .destructive) {
                                library.remove(item.book.id)
                            } label: { Label("移出书库", systemImage: "trash") }
                        }
                    }
                }
                .padding(14)
            }
        }
        .motionScrollGate()
    }
}