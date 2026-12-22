// dou一下双包 iOS 15 兼容改造 C 类（核心）集中封装：
// 1) 性能降级集中判断（预加载条数 / 弹幕密度）；
// 2) onGeometryChange（iOS 16+）的 iOS 15 探针兜底；
// 3) scrollTargetBehavior/scrollPosition/scrollTargetLayout（iOS 17+）的
//    iOS 15/16 UIKit 分页桥兜底；
// 4) PhotosPicker（iOS 16+）的 PHPickerViewController 桥接（iOS 14+）。
// 玻璃分流在 Theme.swift（DDLiquidGlassModifier），不在这里。
// 新系统一律走原生 API，行为不变；兜底只在旧系统生效。
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 性能降级集中判断

/// iOS 15 方案 A 的性能口径：iOS < 17 或物理内存 < 3GB 视为低端，
/// 预加载减条、弹幕限密度；新系统 + 足够内存时所有数值与改造前一致。
/// 判断集中在这里，调用点只传「标准值」进来取封顶后的值。
enum DDCompatPerf {
    /// iOS 17 以下（scrollTarget* 等原生分页 API 不存在的系统）
    static var isLegacyOS: Bool {
        if #available(iOS 17.0, *) { return false }
        return true
    }

    /// 物理内存 < 3GB（iPhone 6s/7/8/SE 一代等 2GB 机型；3GB 机型
    /// physicalMemory 实际报数也低于 3GiB，一并按低内存处理）。
    static var isLowMemory: Bool {
        ProcessInfo.processInfo.physicalMemory < 3 * 1024 * 1024 * 1024
    }

    /// 性能降级总闸：旧系统或低内存任一成立就降级。
    static var isLowEnd: Bool { isLegacyOS || isLowMemory }

    /// 预加载条数封顶：标准 3 条 → 低端 2 条，低内存再降到 1 条
    /// （只备紧挨着的下一条，保秒开、少占解码会话和带宽）。
    static func preloadCap(_ standard: Int) -> Int {
        if isLowMemory { return min(standard, 1) }
        if isLegacyOS { return min(standard, 2) }
        return standard
    }

    /// 弹幕轨道数封顶：密集档 6 轨 → 低端最多 4 轨（标准档不变）。
    static func danmakuLanes(_ standard: Int) -> Int {
        isLowEnd ? min(standard, 4) : standard
    }

    /// 弹幕每秒出场条数封顶：低端减半（稀疏 2→1 / 标准 4→2 / 密集 8→4）。
    static func danmakuMaxPerSecond(_ standard: Int) -> Int {
        isLowEnd ? max(1, standard / 2) : standard
    }

    /// 弹幕屏上图层数封顶：低端按每轨 4 条封顶（标准每轨 6 条），
    /// 且不低于 8 条，避免稀疏档被压得太空。
    static func danmakuMaxOnScreen(lanes: Int, standard: Int) -> Int {
        isLowEnd ? min(standard, max(8, lanes * 4)) : standard
    }

    /// 弹幕预画条数：标准提前画 24 条，低端只画 12 条，少占后台 CPU/内存。
    static var danmakuPrerenderCount: Int { isLowEnd ? 12 : 24 }
}

// MARK: - onGeometryChange 兜底（.ddOnGeometryChange）

/// 同一视图链上可能挂两个同类型（如两个 Bool）的几何探针，PreferenceKey
/// 按类型合并会串话：值用 [探针令牌: 值] 字典区分，每个探针只认自己的令牌。
private struct DDGeometryPreferenceKey<T: Equatable>: PreferenceKey {
    static var defaultValue: [UUID: T] { [:] }
    static func reduce(value: inout [UUID: T], nextValue: () -> [UUID: T]) {
        value.merge(nextValue()) { _, new in new }
    }
}

/// 探针状态放引用类型里：改 last 不触发视图失效，避免几何回调引起整树重算。
private final class DDGeometryProbeBox<T: Equatable> {
    let token = UUID()
    var last: T?
}

/// 与原生 `onGeometryChange(for:of:action:)` 同签名：
/// iOS 18+ 直接走原生；iOS 15–17 用 background 里的 GeometryReader 探针
/// （与被测视图同尺寸、同原点）+ PreferenceKey 回报，值变了才回调。
/// 注意探针的 safeAreaInsets / 坐标系是 background 视图的，与被测视图
/// 基本一致，但极端 ignoresSafeArea 嵌套下可能差一个安全区，属已知近似。
struct DDOnGeometryChangeModifier<T: Equatable>: ViewModifier {
    let transform: (GeometryProxy) -> T
    let action: (T) -> Void
    @State private var box = DDGeometryProbeBox<T>()

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onGeometryChange(for: T.self, of: transform, action: action)
        } else {
            content
                .background(
                    GeometryReader { proxy in
                        Color.clear.preference(key: DDGeometryPreferenceKey<T>.self,
                                               value: [box.token: transform(proxy)])
                    }
                )
                .onPreferenceChange(DDGeometryPreferenceKey<T>.self) { values in
                    guard let value = values[box.token], box.last != value else { return }
                    box.last = value
                    action(value)
                }
        }
    }
}

extension View {
    /// onGeometryChange 的兼容封装，调用写法与原生完全一致，
    /// 只把方法名换成 ddOnGeometryChange。
    func ddOnGeometryChange<T: Equatable>(for type: T.Type,
                                           of transform: @escaping (GeometryProxy) -> T,
                                           action: @escaping (T) -> Void) -> some View {
        modifier(DDOnGeometryChangeModifier(transform: transform, action: action))
    }
}

// MARK: - 分页滚动兜底（scrollTargetBehavior / scrollPosition / scrollTargetLayout）

/// scrollTargetLayout 的兼容封装：iOS 17+ 原生；旧系统无此概念，
/// 分页桥按「页长 = ScrollView 尺寸」算页，不需要布局标记，直接透传。
struct DDScrollTargetLayoutModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.scrollTargetLayout()
        } else {
            content
        }
    }
}

/// 分页 + 当前页绑定的兼容封装，替代
/// `.scrollTargetBehavior(.paging).scrollPosition(id:anchor:)`：
/// iOS 17+ 走原生两件套；旧系统把底层 UIScrollView 切到 isPagingEnabled
/// 做真分页，并由 DDPagingBridge 在滚动停稳后回写当前页 id、
/// 外部改 id 时把 offset 同步过去（起播/当前页回调链不变）。
/// ids 是页面顺序表（原生靠布局认 id，UIKit 桥只能靠下标换算，必须传）。
struct DDScrollPagingModifier<ID: Hashable>: ViewModifier {
    @Binding var id: ID?
    let ids: [ID]
    var anchor: UnitPoint? = nil
    /// 外部改 id 时是否动画滚过去（热搜轮播原来靠 withAnimation 驱动
    /// scrollPosition；其余分页原来是瞬跳，默认 false 保持原样）。
    var animatedSync: Bool = false
    /// true = 只做分页行为、不绑 scrollPosition（DYFeedPager 原样：
    /// 当前条由 DYPagingSpeedBridge 在停稳时切，原生路径不加 scrollPosition
    /// 免得 SwiftUI 跟收尾动画抢位置；旧系统桥仍回写 id 作兜底）。
    var behaviorOnly: Bool = false

    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            if behaviorOnly {
                content.scrollTargetBehavior(.paging)
            } else if let anchor {
                content.scrollTargetBehavior(.paging).scrollPosition(id: $id, anchor: anchor)
            } else {
                content.scrollTargetBehavior(.paging).scrollPosition(id: $id)
            }
        } else {
            content.background(DDPagingBridge(id: $id, ids: ids, animatedSync: animatedSync))
        }
    }
}

extension View {
    func ddScrollTargetLayout() -> some View {
        modifier(DDScrollTargetLayoutModifier())
    }

    /// 替代 `.scrollTargetBehavior(.paging)` + `.scrollPosition(id:anchor:)`。
    func ddScrollPaging<ID: Hashable>(id: Binding<ID?>, ids: [ID],
                                      anchor: UnitPoint? = nil,
                                      animatedSync: Bool = false) -> some View {
        modifier(DDScrollPagingModifier(id: id, ids: ids, anchor: anchor,
                                        animatedSync: animatedSync))
    }

    /// 只替代 `.scrollTargetBehavior(.paging)`（不绑 scrollPosition 的分页器）。
    func ddScrollPagingBehavior<ID: Hashable>(id: Binding<ID?>, ids: [ID]) -> some View {
        modifier(DDScrollPagingModifier(id: id, ids: ids, behaviorOnly: true))
    }
}

/// 旧系统分页桥：挂在 ScrollView 的 background 里（与 ScrollView 同尺寸），
/// 找到同尺寸的底层 UIScrollView 后开启真分页。
/// 不抢 delegate（DYPagingSpeedBridge 的自定义收尾代理占着 delegate），
/// 当前页靠 KVO 观察 contentOffset + 停稳防抖判定：
/// 拖动中不回报，offset 停住且落在页边界上才回写 id，
/// 所以「停住才切当前条起播」的口径与原生 + 分页代理一致。
private struct DDPagingBridge<ID: Hashable>: UIViewRepresentable {
    @Binding var id: ID?
    let ids: [ID]
    var animatedSync: Bool

    func makeUIView(context: Context) -> DDPagingProbeView<ID> {
        let view = DDPagingProbeView<ID>()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        return view
    }

    func updateUIView(_ view: DDPagingProbeView<ID>, context: Context) {
        view.ids = ids
        view.currentID = id
        view.animatedSync = animatedSync
        view.onSettle = { newID in
            if id != newID { id = newID }
        }
        view.attachIfNeeded()
        view.syncToCurrent()
    }

    static func dismantleUIView(_ view: DDPagingProbeView<ID>, coordinator: ()) {
        view.teardown()
    }
}

private final class DDPagingProbeView<ID: Hashable>: UIView {
    var ids: [ID] = []
    var currentID: ID?
    var animatedSync = false
    var onSettle: ((ID) -> Void)?

    private weak var scroll: UIScrollView?
    private var offsetObservation: NSKeyValueObservation?
    private var settleWork: DispatchWorkItem?
    /// 上一次已经对齐/回报过的 id：外部改 id 才同步 offset，
    /// 滑动收尾动画期间的例行 update 不把列表拽回旧页。
    private var lastSyncedID: ID?
    private var didInitialSync = false
    private var lastBoundsSize: CGSize = .zero

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            attachIfNeeded()
            syncToCurrent()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        attachIfNeeded()
        // 转屏/分屏改了页长：停稳状态下把 offset 重新对齐当前页
        if bounds.size != lastBoundsSize {
            let first = lastBoundsSize == .zero
            lastBoundsSize = bounds.size
            if !first { realignAfterResize() }
        }
    }

    func teardown() {
        settleWork?.cancel()
        offsetObservation?.invalidate()
        offsetObservation = nil
    }

    // MARK: 找底层 UIScrollView 并开启分页

    func attachIfNeeded() {
        if scroll == nil { scroll = findScrollView() }
        guard let scroll else { return }
        // 真分页的开关：DYPagingSpeedBridge 也靠 isPagingEnabled 判断
        // 要不要接管收尾动画，这里必须先打开它才挂得上。
        if !scroll.isPagingEnabled { scroll.isPagingEnabled = true }
        // 原生 .paging 的减速手感接近 .fast；有分页代理时它自己接管收尾，
        // 减速速率不参与，改这里不影响它的落点计算。
        if scroll.decelerationRate != .fast { scroll.decelerationRate = .fast }
        if offsetObservation == nil {
            offsetObservation = scroll.observe(\.contentOffset, options: [.new]) { [weak self] _, _ in
                self?.offsetChanged()
            }
        }
    }

    /// 探针在 ScrollView 的 background 里：两者同尺寸、是兄弟子树。
    /// 从父视图往上找几层，广度优先搜 UIScrollView，只认尺寸与探针
    /// 基本一致的那个（嵌套的评论/图片滚动区尺寸不同，不会误认），
    /// 且不钻进已找到的 ScrollView 内部找它的子滚动区。
    private func findScrollView() -> UIScrollView? {
        var ancestor = superview
        for _ in 0..<4 {
            guard let root = ancestor else { break }
            if let found = searchScrollView(in: root) { return found }
            ancestor = root.superview
        }
        return nil
    }

    private func searchScrollView(in root: UIView) -> UIScrollView? {
        var queue: [UIView] = [root]
        var fallback: UIScrollView?
        while !queue.isEmpty {
            let view = queue.removeFirst()
            if let candidate = view as? UIScrollView, view !== self {
                if abs(candidate.bounds.width - bounds.width) <= 2,
                   abs(candidate.bounds.height - bounds.height) <= 2 {
                    return candidate
                }
                if fallback == nil { fallback = candidate }
                continue // 不钻进别的滚动区内部
            }
            queue.append(contentsOf: view.subviews)
        }
        return fallback
    }

    // MARK: 页几何

    private var isHorizontal: Bool {
        guard let scroll else { return false }
        let wide = scroll.contentSize.width > scroll.bounds.width + 1
        let tall = scroll.contentSize.height > scroll.bounds.height + 1
        if wide && !tall { return true }
        if tall && !wide { return false }
        // 内容还没撑开（单页/刚挂载）：按内容长宽比猜，猜错也只是单页
        return scroll.contentSize.width > scroll.contentSize.height
    }

    private var pageLength: CGFloat {
        guard let scroll else { return 0 }
        return isHorizontal ? scroll.bounds.width : scroll.bounds.height
    }

    private func targetOffset(forIndex index: Int) -> CGPoint? {
        guard let scroll, pageLength > 0 else { return nil }
        if isHorizontal {
            return CGPoint(x: CGFloat(index) * pageLength - scroll.adjustedContentInset.left,
                           y: scroll.contentOffset.y)
        }
        return CGPoint(x: scroll.contentOffset.x,
                       y: CGFloat(index) * pageLength - scroll.adjustedContentInset.top)
    }

    private func currentPageIndex() -> Int? {
        guard let scroll, pageLength > 0, !ids.isEmpty else { return nil }
        let raw = isHorizontal
            ? (scroll.contentOffset.x + scroll.adjustedContentInset.left) / pageLength
            : (scroll.contentOffset.y + scroll.adjustedContentInset.top) / pageLength
        return min(max(Int(raw.rounded()), 0), ids.count - 1)
    }

    // MARK: 外部改 id → 同步 offset

    func syncToCurrent() {
        attachIfNeeded()
        guard let scroll, let currentID, currentID != lastSyncedID,
              let index = ids.firstIndex(of: currentID),
              let target = targetOffset(forIndex: index) else { return }
        // 用户正拖着/系统正减速落页时不抢位置：落稳后 settle 回报会
        // 把 id 改成落点页；这里若硬拽会和手势/收尾动画打架。
        guard !scroll.isDragging, !scroll.isTracking, !scroll.isDecelerating else { return }
        lastSyncedID = currentID
        let distance = isHorizontal ? abs(scroll.contentOffset.x - target.x)
                                    : abs(scroll.contentOffset.y - target.y)
        guard distance > 1 else { didInitialSync = true; return }
        if !didInitialSync {
            // 首次定位（onAppear 把 id 设成当前条）直接跳，不从第一页滑过去
            didInitialSync = true
            scroll.setContentOffset(target, animated: false)
        } else {
            scroll.setContentOffset(target, animated: animatedSync)
        }
    }

    private func realignAfterResize() {
        guard let scroll, !scroll.isDragging, !scroll.isTracking, !scroll.isDecelerating,
              let id = lastSyncedID ?? currentID,
              let index = ids.firstIndex(of: id),
              let target = targetOffset(forIndex: index) else { return }
        scroll.setContentOffset(target, animated: false)
    }

    // MARK: 滚动停稳 → 回报当前页

    private func offsetChanged() {
        guard let scroll else { return }
        settleWork?.cancel()
        // 拖动中不回报：当前条只在停住后切（与分页代理 didSettle 同口径）
        guard !scroll.isDragging, !scroll.isTracking else { return }
        let work = DispatchWorkItem { [weak self] in self?.reportSettledPage() }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09, execute: work)
    }

    private func reportSettledPage() {
        guard let scroll, !scroll.isDragging, !scroll.isTracking,
              let index = currentPageIndex(),
              let target = targetOffset(forIndex: index) else { return }
        // 只认落在页边界上的停稳（收尾动画/系统分页的落点）；
        // 键盘顶偏等半路位置不回报，免得和调用方的钉回逻辑打架。
        let distance = isHorizontal ? abs(scroll.contentOffset.x - target.x)
                                    : abs(scroll.contentOffset.y - target.y)
        guard distance <= max(2, pageLength * 0.02) else { return }
        let settled = ids[index]
        guard settled != currentID else { lastSyncedID = settled; return }
        lastSyncedID = settled
        onSettle?(settled)
    }
}

// MARK: - 相册选图桥接（PhotosPicker → PHPickerViewController）

/// PhotosPicker 的兼容替代：按钮外观由调用方 label 决定，点按弹出
/// PHPickerViewController（iOS 14+，只选图片、单选，与原来
/// PhotosPicker(selection:matching:.images) 一致）。
/// 选中后回调原始 Data（等价 loadTransferable(type: Data.self)）；
/// 读取失败回调 nil；用户取消不回调 onPick（走 onCancel，默认空）。
/// 用 UIKit 直接 present 而不是 SwiftUI sheet：聊天加号面板点选后
/// 会立刻收起、按钮视图随之销毁，sheet 绑在按钮上会被一起带走。
struct DDPhotoPicker<Label: View>: View {
    var onPick: (Data?) -> Void
    var onCancel: () -> Void = {}
    @ViewBuilder var label: () -> Label

    var body: some View {
        Button {
            DDPhotoPickerPresenter.present(onPick: onPick, onCancel: onCancel)
        } label: {
            label()
        }
    }
}

/// PHPicker 的呈现与回调持有者：单例保活到选完/取消为止。
private final class DDPhotoPickerPresenter: NSObject, PHPickerViewControllerDelegate {
    private static var active: DDPhotoPickerPresenter?
    private var onPick: ((Data?) -> Void)?
    private var onCancel: (() -> Void)?

    static func present(onPick: @escaping (Data?) -> Void, onCancel: @escaping () -> Void) {
        guard active == nil, let host = topViewController() else { return }
        let presenter = DDPhotoPickerPresenter()
        presenter.onPick = onPick
        presenter.onCancel = onCancel
        active = presenter
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = presenter
        host.present(picker, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first(where: { $0.keyWindow != nil })?.keyWindow
            ?? scenes.first?.windows.first(where: { $0.isKeyWindow })
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        let pick = onPick
        let cancel = onCancel
        onPick = nil
        onCancel = nil
        guard let provider = results.first?.itemProvider else {
            // 取消：先关选图器，再回调，免得和后续弹窗抢呈现
            picker.dismiss(animated: true) {
                Self.active = nil
                cancel?()
            }
            return
        }
        // 先把数据读出来再关：loadDataRepresentation 是异步的，
        // 关掉选图器后 itemProvider 仍可用，但顺序上先读更稳。
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                DispatchQueue.main.async {
                    picker.dismiss(animated: true) {
                        Self.active = nil
                        pick?(data)
                    }
                }
            }
        } else if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                let data = (object as? UIImage)?.jpegData(compressionQuality: 0.92)
                DispatchQueue.main.async {
                    picker.dismiss(animated: true) {
                        Self.active = nil
                        pick?(data)
                    }
                }
            }
        } else {
            picker.dismiss(animated: true) {
                Self.active = nil
                pick?(nil)
            }
        }
    }
}
