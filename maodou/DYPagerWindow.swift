import SwiftUI

/// 竖滑分页「提前挂载」窗口。
/// 以前分页器用 LazyVStack：下一条要等滑进屏幕才创建页面 → 建播放器、挂画面层、解第一帧都发生在滑动那一刻，
/// 期间只能先铺封面，看起来就是「每条先闪一下封面再播」，网络慢时还会卡住。
/// 现在当前条前 1 条、后 2 条始终挂着真页面（播放器暂停在第一帧、画面层已就绪），滑过去直接是真画面并立刻起播；
/// 窗口外只放轻量占位（黑底 + 近处的封面），页数再多也不建播放器。

/// 窗口外的轻量占位：不建播放器、不挂手势。
struct DYPagerPlaceholder: View, Equatable {
    let item: DYAweme
    let showsCover: Bool
    static func == (a: Self, b: Self) -> Bool { a.item.id == b.item.id && a.showsCover == b.showsCover && a.item.cover == b.item.cover && a.item.images.first == b.item.images.first }
    var body: some View {
        ZStack {
            Color.black
            if showsCover, let s = item.cover ?? item.images.first, let u = URL(string: s) {
                CachedAsyncImage(url: u, thumbnailMaxPixel: 900) { img in img.resizable().scaledToFit() } placeholder: { Color.black } // 占位封面降采样，原图懒解码在上屏时卡帧
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 竖滑分页的页面列表（三个分页器共用）：当前页立即挂载；挂载窗口的整体平移推迟到滑动收尾、起播之后
/// （新挂一页 = 建播放器 + 解首帧，卸一页 = 销毁播放器，都在主线程，和起播挤在同一帧就会「卡一下」）。
struct DYPagerStack<Page: View>: View {
    let items: [DYAweme]
    let currentID: String?
    @ViewBuilder let page: (DYAweme) -> Page
    var pageAxes: Axis.Set = [.horizontal, .vertical]
    /// 拆旧页延后到动画结束之后（扩窗是即时的）
    static var shiftDelay: TimeInterval { 0.45 }

    var body: some View {
        // 真窗口挂载：只给当前条前后各 1 条建真页面（播放器/弹幕/音频引擎），其余轻量占位。
        // 以前注释写窗口、代码却是 LazyVStack 全表建页：历史/喜欢整表每条一个 PlayerPage，
        // Lazy 回收不保证及时，返回时 onDisappear 不一定逐页触发，反复进出播放器与解码会话叠加卡退。
        let center = items.firstIndex { $0.id == currentID } ?? 0
        LazyVStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                Group {
                    if abs(index - center) <= 1 {
                        page(item)
                    } else {
                        DYPagerPlaceholder(item: item, showsCover: abs(index - center) <= 3).equatable()
                    }
                }
                .ddContainerRelativeFrame(pageAxes)
                .id(item.id)
            }
        }
    }
}
