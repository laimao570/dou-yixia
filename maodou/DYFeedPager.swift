import SwiftUI

struct DYFeedPager<Page: View>: View {
    let items: [DYAweme]
    @Binding var currentID: String?
    @Binding var scrollID: String?
    @Binding var userScrolling: Bool
    @Binding var scrollEndTask: Task<Void, Never>?
    var pageAxes: Axis.Set = .vertical
    /// 第二个参数 = 这一条是不是当前条，用分页器自己读到的 currentID 算。
    @ViewBuilder let page: (DYAweme, Bool) -> Page

    @State private var mounted: [String] = []
    @State private var shiftTask: Task<Void, Never>?
    // 挂载窗口平移延后：settle 后 0.3s 拆旧页+建新页正撞下一次滑动，延到 0.55s 真停稳再平移
    static var shiftDelay: TimeInterval { 0.55 }

    var body: some View {
        // ids / 当前下标每轮 body 只算一次：以前 bridge 与 onChange 各 map 一遍、
        // slots 再 firstIndex 一遍，列表越刷越长时每轮重算都跟着变贵。
        let ids = items.map(\.id)
        let currentIndex = currentID.flatMap { ids.firstIndex(of: $0) } ?? 0
        GeometryReader { geo in
            let h = max(geo.size.height, 1)
            ScrollView(.vertical) {
                ZStack(alignment: .top) {
                    Color.clear.frame(width: geo.size.width, height: h * CGFloat(max(items.count, 1)))
                    ForEach(slots(currentIndex: currentIndex), id: \.item.id) { slot in
                        Group {
                            if slot.mounted {
                                page(slot.item, slot.item.id == currentID)
                            } else {
                                DYPagerPlaceholder(item: slot.item, showsCover: abs(slot.index - currentIndex) <= 1).equatable()
                            }
                        }
                        .frame(width: geo.size.width, height: h)
                        .clipped()
                        // 可见性只看距离：原 scrollMoving/userScrolling 状态机起手/松手各触发一次整树重算，
                        // 还挂一个与 ScrollView 竞争的 DragGesture，是下滑顿挫主因之一。±2 屏外槽不参与合成。
                        .opacity(abs(slot.index - currentIndex) <= 1 ? 1 : 0)
                        .offset(y: CGFloat(slot.index) * h)
                        .id(slot.item.id)
                    }
                }
                .frame(width: geo.size.width, height: h * CGFloat(max(items.count, 1)), alignment: .top)
                .background(DYPagingSpeedBridge(ids: ids, currentID: $currentID, jumpToken: 1))
            }
            .ddScrollPagingBehavior(id: $currentID, ids: ids)
            .ddScrollIndicators(.hidden)
            .ddScrollBounceBehavior(.always)
            .ignoresSafeArea()
        }
        .background(Color.black.ignoresSafeArea())
        .ignoresSafeArea()
        .onAppear {
            scrollID = currentID
            if let id = currentID { DDAudioFloor.commit(id, via: "appear") }
            mounted = window(around: currentID)
        }
        .ddOnChange(of: currentID) { _, id in
            if let id { DDAudioFloor.commit(id, via: "current") }
            if let id, !mounted.contains(id) { mounted.append(id) }
            // 连滑时 mounted 只增不减，5 个槽会全变成真 PlayerPage 一起重算/解码。
            // 立即裁到当前 ±2 槽内（槽外本来就看不见），停滑后再由 scheduleShift 收缩到 ±1。
            if let id, let i = items.firstIndex(where: { $0.id == id }) {
                let keep = Set(items[max(0, i - 2)...min(items.count - 1, i + 2)].map(\.id))
                mounted.removeAll { !keep.contains($0) }
            }
            scheduleShift()
        }
        .ddOnChange(of: ids) { _, _ in
            if let id = currentID, !mounted.contains(id) { mounted.append(id) }
            scheduleShift()
        }
    }

    private struct Slot { let item: DYAweme; let index: Int; let mounted: Bool }

    private func slots(currentIndex: Int) -> [Slot] {
        guard let id = currentID, items.indices.contains(currentIndex), items[currentIndex].id == id else {
            return items.prefix(2).enumerated().map { Slot(item: $1, index: $0, mounted: mounted.contains($1.id)) }
        }
        let i = currentIndex
        let lo = max(0, i - 2), hi = min(items.count - 1, i + 2)
        guard lo <= hi else { return [] }
        return (lo...hi).map { k in
            let it = items[k]
            return Slot(item: it, index: k, mounted: k == i || mounted.contains(it.id))
        }
    }

    private func window(around id: String?) -> [String] {
        guard let id, let i = items.firstIndex(where: { $0.id == id }) else { return items.prefix(2).map(\.id) }
        return items[max(0, i - 1)...min(items.count - 1, i + 1)].map(\.id)
    }

    private func scheduleShift() {
        shiftTask?.cancel()
        shiftTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(Self.shiftDelay * 1_000_000_000))
            guard !Task.isCancelled else { return }
            // 正滑着就再等：挂载平移（建/拆播放器）撞上拖动是顿挫源头
            while DDScrollGate.shared.paging {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
            }
            let next = window(around: currentID)
            if next != mounted { mounted = next }
        }
    }
}
