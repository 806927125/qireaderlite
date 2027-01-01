import SwiftUI

// =============================================================================
// ⭐⭐⭐⭐⭐ **统一骨架屏**（build 1084 · 用户 2027-01-01 点单「1.统一骨架屏」）⭐⭐⭐⭐⭐
//
//   以前只有发现子页书单有骨架卡（SkeletonCard），其它页都是转圈（ProgressView）甚至白屏：
//     · 书源页 !store.isLoaded ⇒ ProgressView
//     · 搜索页 busy && results.isEmpty ⇒ ProgressView
//     · 书架页 !library.isLoaded ⇒ ProgressView
//     · 详情页 loading ⇒ ProgressView
//     · 发现页书源列表 没有加载态
//   ⇒ 现在：统一用「骨架卡」（ShimmerBlock 扫光占位）先占好版位，数据回来原地替换：
//     · SkeletonCard（已有，书源行样式）
//     · SkeletonBookCard（书卡：封面 + 书名 + 作者 + 简介 2 行）—— 搜索 / 书架
//     · SkeletonSourceTile（发现页书源网格卡）
//     · SkeletonDetail（详情页：封面 + 标题 + 胶囊 + 简介行）
//
//   ⚠️ 全部复用 ShimmerBlock（已有扫光）与 glassCard，不引入新动画体系；
//     「减弱动态效果」由 ShimmerBlock / MotionEngine 自己处理
// =============================================================================

/// 书卡骨架：封面（60×84）+ 书名 + 作者 + 简介 2 行 + 两个胶囊 —— 搜索 / 书架
struct SkeletonBookCard: View {
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ShimmerBlock(height: 84, radius: 10)
                .frame(width: 60)
            VStack(alignment: .leading, spacing: 7) {
                ShimmerBlock(height: 15)
                    .frame(maxWidth: 180)
                ShimmerBlock(height: 11)
                    .frame(maxWidth: 90)
                ShimmerBlock(height: 10)
                    .frame(maxWidth: .infinity)
                ShimmerBlock(height: 10)
                    .frame(maxWidth: 220)
                HStack(spacing: 6) {
                    Spacer(minLength: 0).frame(width: 0)
                    ShimmerBlock(height: 16, radius: 8).frame(width: 62)
                    ShimmerBlock(height: 16, radius: 8).frame(width: 74)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .glassCard(cornerRadius: 18)
    }
}

/// 发现页书源网格卡骨架
struct SkeletonSourceTile: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                ShimmerBlock(height: 34, radius: 10)
                    .frame(width: 34)
                ShimmerBlock(height: 14)
                    .frame(maxWidth: 90)
            }
            ShimmerBlock(height: 10)
                .frame(maxWidth: .infinity)
            ShimmerBlock(height: 10)
                .frame(maxWidth: 110)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(cornerRadius: 16)
    }
}

/// 详情页骨架：封面卡 + 操作条 + 简介卡
struct SkeletonDetail: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    ShimmerBlock(height: 132, radius: 12)
                        .frame(width: 94)
                    VStack(alignment: .leading, spacing: 9) {
                        ShimmerBlock(height: 20)
                            .frame(width: 150)
                        ShimmerBlock(height: 12)
                            .frame(width: 90)
                        HStack(spacing: 6) {
                            ShimmerBlock(height: 18, radius: 9).frame(width: 62)
                            ShimmerBlock(height: 18, radius: 9).frame(width: 62)
                            ShimmerBlock(height: 18, radius: 9).frame(width: 62)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .glassCard(cornerRadius: 18)

                HStack(spacing: 10) {
                    ShimmerBlock(height: 50, radius: 25).frame(maxWidth: .infinity)
                    ShimmerBlock(height: 50, radius: 25).frame(maxWidth: .infinity)
                    ShimmerBlock(height: 50, radius: 25).frame(width: 50)
                }

                VStack(alignment: .leading, spacing: 10) {
                    ShimmerBlock(height: 16).frame(width: 60)
                    ShimmerBlock(height: 12)
                    ShimmerBlock(height: 12)
                    ShimmerBlock(height: 12)
                        .frame(maxWidth: 240)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(cornerRadius: 16)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        }
    }
}

/// 统一的「骨架行 × N」：book=false ⇒ SkeletonCard（书源行）；book=true ⇒ SkeletonBookCard（书卡）
struct SkeletonStack: View {
    var count: Int = 4
    var book: Bool = false

    var body: some View {
        VStack(spacing: 10) {
            ForEach(0..<count, id: \.self) { _ in
                if book { SkeletonBookCard() } else { SkeletonCard() }
            }
        }
        .padding(.horizontal, 14)
    }
}
