import SwiftUI
import UIKit

/// Declaration order is also the system vertical tab bar's order.
enum DYMainTab: String, CaseIterable, Hashable {
    /// 当前大页的持久化键（重启恢复要和代码状态一致）
    static let storageKey = "duoduomain_tab_v1"
    case home = "首页", messages = "消息", discover = "发现", mine = "我的"
}

/// Reject Home reselection at the native tab controller, before the system
/// can scroll the feed to the top. Keep SwiftUI's delegate for other events.
/// 单击已选中的「首页」什么都不做（不让系统把推荐流拉回首条）；**双击**（0.4 秒内连点两下）= 刷新视频。
struct DYHomeReselectionGuard: UIViewControllerRepresentable {
    var onDoubleTap: () -> Void = {}
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onDoubleTap = onDoubleTap
        controller.install()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.uninstall()
    }

    final class Controller: UIViewController, UITabBarControllerDelegate {
        private weak var installedOn: UITabBarController?
        var onDoubleTap: () -> Void = {}
        private var lastReselect: CFTimeInterval = 0
        static let doubleTapWindow: CFTimeInterval = 0.4
        private nonisolated(unsafe) weak var previousDelegate: (any UITabBarControllerDelegate)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent == nil { uninstall() }
            else { install() }
        }

        func install() {
            guard let tabs = tabBarController else { return }
            if installedOn !== tabs { uninstall() }
            guard tabs.delegate !== self else { return }
            previousDelegate = tabs.delegate
            installedOn = tabs
            tabs.delegate = self
        }

        func uninstall() {
            if let installedOn, installedOn.delegate === self {
                installedOn.delegate = previousDelegate
            }
            installedOn = nil
            previousDelegate = nil
        }

        func tabBarController(_ controller: UITabBarController, shouldSelectTab tab: UITab) -> Bool {
            if tab === controller.selectedTab && tab.title == DYMainTab.home.rawValue { return rejectHomeReselection() }
            return previousDelegate?.tabBarController?(controller, shouldSelectTab: tab) ?? true
        }

        func tabBarController(_ controller: UITabBarController, shouldSelect viewController: UIViewController) -> Bool {
            if viewController === controller.selectedViewController &&
                viewController.tabBarItem.title == DYMainTab.home.rawValue { return rejectHomeReselection() }
            return previousDelegate?.tabBarController?(controller, shouldSelect: viewController) ?? true
        }

        private func rejectHomeReselection() -> Bool {
            let now = CACurrentMediaTime()
            if now - lastReselect <= Self.doubleTapWindow {
                lastReselect = 0
                DYLiveModel.log("DDDOCK Home double tap → refresh")
                onDoubleTap()
            } else {
                lastReselect = now
                DYLiveModel.log("DDDOCK ignored Home reselection")
            }
            return false
        }

        override nonisolated func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || previousDelegate?.responds(to: selector) == true
        }

        override nonisolated func forwardingTarget(for selector: Selector!) -> Any? {
            if let previousDelegate, previousDelegate.responds(to: selector) { return previousDelegate }
            return super.forwardingTarget(for: selector)
        }
    }
}

/// Let the system compress tabs before video actions when its shared vertical
/// column runs out of room. The expanded selector remains a native TabView.
struct DYSystemTabBar: ViewModifier {
    var hidden = false
    var owner: DYMainTab? = nil
    @AppStorage(DDChromeMode.key) private var mode = DDChromeMode.classic.rawValue
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 27.1, *), DDChromeMode.isClassic(mode) {
            content.toolbarVisibility(.hidden, for: .tabBar)
                .toolbarVerticalBehavior(.disabled)
                .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
                .safeAreaPadding(.bottom, hidden || owner == nil || owner == .home && DDChromeMode.isConcept(mode) ? 0 : DYClassicBottomBarHeight)
                .onChange(of: hidden, initial: true) { _, h in
                    if let owner { DYClassicBarState.shared.set(owner, hidden: h) }
                }
        } else { content }
    }
}

@MainActor @Observable
final class DYClassicBarState {
    static let shared = DYClassicBarState()
    private(set) var hidden: Set<DYMainTab> = []
    var immersive = false
    func set(_ tab: DYMainTab, hidden h: Bool) {
        if h { hidden.insert(tab) } else { hidden.remove(tab) }
    }
}

/// 第十二轮：经典底栏改悬浮功能区（胶囊 62 + 离底 22 + 间距 16），
/// 视频信息/进度条与消息/我的内容都按这个高度上移避让。
let DYClassicBottomBarHeight: CGFloat = 100

/// 第十四轮追加：下方功能栏（底栏胶囊 首页/消息/发现/我的/设置）默认不展示，
/// 从屏幕下方边缘上滑出现（弹簧上浮 + 淡入，图标依次浮现）；出现后几秒无操作
/// 自动下滑隐藏，下滑手势也可隐藏；切页/点选后隐藏。搜索圆钮不参与隐藏、一直保留；
/// 聊天页原本整栏隐藏不变（边缘手势条随整栏一起不挂，不会把胶囊唤到输入框上）。
/// 卡片主页与抖音经典底栏共用同一份状态（两种排列不会同时出现）。
@MainActor @Observable
final class DYBottomBarReveal {
    static let shared = DYBottomBarReveal()
    private(set) var shown = false
    /// 出现后无操作自动隐藏的等待时长
    static let autoHideDelay: Duration = .seconds(3.5)
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    func reveal() {
        if !shown {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) { shown = true }
        }
        scheduleHide()
    }

    /// 胶囊上有操作（长按菜单等）时重置自动隐藏计时
    func poke() {
        if shown { scheduleHide() }
    }

    func hide() {
        hideTask?.cancel()
        hideTask = nil
        if shown {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { shown = false }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await Task.sleep(for: Self.autoHideDelay)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }
}

/// 胶囊本体随显隐上浮/下滑 + 淡入淡出；隐藏时不吃触摸、不进无障碍树。
/// 挂在胶囊上（搜索圆钮不挂，一直保留）。
struct DYBottomBarCapsuleReveal: ViewModifier {
    let shown: Bool
    func body(content: Content) -> some View {
        content
            .offset(y: shown ? 0 : 96)
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
            // 胶囊上向下滑 = 隐藏；只认纵向为主的拖动，不抢点按与长按菜单
            .simultaneousGesture(
                DragGesture(minimumDistance: 24)
                    .onEnded { value in
                        if value.translation.height > 30,
                           value.translation.height > abs(value.translation.width) {
                            DYBottomBarReveal.shared.hide()
                        }
                    })
    }
}

/// 胶囊内图标依次浮现：出现时按序号错峰上浮淡入，隐藏时一起退。
struct DYBottomBarItemReveal: ViewModifier {
    let index: Int
    let shown: Bool
    func body(content: Content) -> some View {
        content
            .offset(y: shown ? 0 : 14)
            .opacity(shown ? 1 : 0)
            .animation(.spring(response: 0.45, dampingFraction: 0.78)
                .delay(shown ? Double(index) * 0.05 : 0), value: shown)
    }
}

/// 屏幕下方边缘手势条：只认底部边缘起始的纵向滑动——隐藏时上滑唤出、出现时下滑隐藏。
/// 第十五轮追加修复（Kai 真机上滑不出来）：原 36pt 窄带贴着系统手势条，手指稍靠上起滑
/// 就落进列表滚动/沉浸翻页，阈值 24 又偏高、还只在松手（onEnded）判定，手势被系统或
/// 滚动接管取消就整次丢失。改：起始带放宽到 64pt、阈值降到 14pt、滑动中（onChanged）
/// 一达标立刻唤出、高优先级手势抢在内容滚动之前；另加底部小指示条提示可上滑，点它也能唤出。
/// 手势条盖在内容之上吃掉这条带内的滑动；底栏胶囊与搜索圆钮叠在它上面，
/// 落点在它们身上时仍是它们自己的手势。带外起始的上滑由根视图
/// `DYBottomRevealSwipe` 同时识别兜底（不拦截滚动/翻页）。
struct DYBottomEdgeRevealArea: View {
    let shown: Bool
    /// 起始带高度：放宽到 64，手指在底部一带起滑都算，不必贴最底边（避开系统手势条）
    static let height: CGFloat = 64
    /// 唤出/隐藏的纵向位移阈值（原 24，真机偏高）
    static let threshold: CGFloat = 14
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .contentShape(Rectangle())
                .frame(height: Self.height)
                .frame(maxWidth: .infinity)
            // 底部小指示条：隐藏时提示可上滑，点按直接唤出（兜底入口）
            if !shown {
                Button {
                    DYBottomBarReveal.shared.reveal()
                } label: {
                    Capsule()
                        .fill(Color.primary.opacity(0.35))
                        .frame(width: 44, height: 5)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.bottom, 2)
                .accessibilityLabel("显示功能栏")
                .accessibilityIdentifier("douyin.bottomBar.grabber")
            }
        }
        // 第二十轮追加（Kai：视频进度条无法拖动）：原 highPriorityGesture 盖在底部
        // 64pt 带上，横向拖进度条也被它先认领吃掉。改同时识别：纵向上滑照样唤出
        // （onChanged 只认纵向为主），横向拖动同时交给进度条，互不拦截。
        .simultaneousGesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    if shown {
                        if value.translation.height > Self.threshold { DYBottomBarReveal.shared.hide() }
                    } else if value.translation.height < -Self.threshold {
                        DYBottomBarReveal.shared.reveal()
                    }
                })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shown ? "隐藏功能栏" : "显示功能栏")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            if shown { DYBottomBarReveal.shared.hide() }
            else { DYBottomBarReveal.shared.reveal() }
        }
        .accessibilityIdentifier("douyin.bottomBar.edge")
    }
}

/// 根视图同时识别兜底：手指在屏幕底部 120pt 内起滑、向上滑过 20pt 就唤出功能栏。
/// 用 simultaneousGesture 与列表滚动/沉浸翻页同时识别、不拦截它们——
/// 边缘手势条没接住（起滑点偏高、被滚动接管）时这条仍能唤出；
/// 出现时在底部下滑 28pt 隐藏。聊天/清屏时 enabled=false，不唤出。
/// 每次拖动只触发一次（引用盒子记账，不写 @State 免整页重算）。
struct DYBottomRevealSwipe: ViewModifier {
    let enabled: Bool
    private final class Box { var fired = false }
    private let box = Box()
    /// 起滑区：距屏幕底 120pt 内（比边缘手势条宽得多，真机随手上滑即可）
    static let startZone: CGFloat = 120
    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                .onChanged { value in
                    guard enabled, !box.fired else { return }
                    let screenH = UIApplication.shared.connectedScenes
                        .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.height }
                        .first ?? UIScreen.main.bounds.height
                    guard value.startLocation.y > screenH - Self.startZone else { return }
                    guard abs(value.translation.height) > abs(value.translation.width) * 1.2 else { return }
                    if DYBottomBarReveal.shared.shown {
                        if value.translation.height > 28 {
                            box.fired = true
                            DYBottomBarReveal.shared.hide()
                        }
                    } else if value.translation.height < -20 {
                        box.fired = true
                        DYBottomBarReveal.shared.reveal()
                    }
                }
                .onEnded { _ in box.fired = false })
    }
}

@MainActor @Observable
final class DYPlaybackVisibility {
    static let shared = DYPlaybackVisibility()
    private(set) var paused = false
    @ObservationIgnored private var owner: UUID?
    func report(_ id: UUID, active: Bool, userPaused: Bool) {
        if active {
            owner = id
            if paused != userPaused { paused = userPaused }
        } else if owner == id {
            owner = nil
            if paused { paused = false }
        }
    }
}

@MainActor @Observable
final class DYImmersiveState {
    static let shared = DYImmersiveState()
    var on = false
}

struct DYImmersiveExitButton: View {
    let tint: Color
    /// 视频页播放时淡出；推荐流里的直播卡没有暂停态，要一直显示，否则退不出沉浸
    var hidesWhilePlaying = true
    let action: () -> Void
    @Environment(\.appTheme) private var theme
    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: theme.media.moreGlyphSize * 0.8, weight: .semibold, design: .rounded))
                .foregroundStyle(tint)
                .frame(width: DYRailCapsule.width, height: DYRailCapsule.width)
                .contentShape(Circle())
                .ddMediaGlassCircle()
                .modifier(DYHiddenWhilePlaying(enabled: hidesWhilePlaying))
                .frame(width: DYRailCapsule.columnWidth)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("退出沉浸")
        .accessibilityIdentifier("douyin.immersive.exit")
    }
}

struct DYHiddenWhilePlaying: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        let hidden = enabled && !DYPlaybackVisibility.shared.paused
        content
            .opacity(hidden ? 0 : 1)
            .animation(.easeOut(duration: 0.2), value: hidden)
            .background(Color.clear.contentShape(Rectangle()))
            .contentShape(Rectangle())
    }
}

/// 第十四轮追加：悬浮搜索圆钮拖动（第十九轮统一：轻点搜索、短按拖动移动、长按二级菜单）。
/// 按住直接拖（位移过阈值进入拖动，放大 + 震动），
/// 拖到任意位置松手停住，偏移量按位置分别持久化
/// （消息页 / 主页 / 沉浸页各一份，下次打开还在原地）。钳制在窗口内不丢出屏幕；
/// 展开方向由各页按存下的偏移量自适应（见 DouyinMessages / DouyinFeedView）。
enum DYFloatingSearch {
    static let messagesKey = "douyin_floating_search_messages_v1"
    static let homeKey = "douyin_floating_search_home_v1"
    static let immersiveKey = "douyin_floating_search_immersive_v1"
}

/// 可挂在搜索圆钮本身、也可挂在「圆钮 + 展开区」整簇上（整簇一起拖）：
/// 手势只认圆钮范围内的落点，展开区里的按钮不受影响。
/// 第十九轮统一手势（Kai）：轻点（无位移）任何界面 = 打开搜索；
/// 短按拖动 = 移动位置；长按 = 调出二级菜单（视频功能区 / 消息扇形 / 主页分类）。
/// 根因修复：第十八轮三套 SwiftUI 手势（SpatialTapGesture + 两条 DragGesture）
/// 同时识别互相抢占，真机轻点仍被吞。改 UIKit 三个识别器盖在圆钮上
/// （tap / pan / longPress 同时识别、手动分类），点按不再经过 SwiftUI 手势仲裁。
struct DYDraggableSearchButton: ViewModifier {
    enum Anchor { case center, topCenter, bottomCenter }
    let diameter: CGFloat
    var anchor: Anchor = .center
    /// 轻点：任何界面都是打开搜索
    var onTap: () -> Void
    /// 长按：调出本界面的二级菜单
    var onLongPress: () -> Void = {}
    var onDragStart: () -> Void = {}
    @AppStorage private var storedX: Double
    @AppStorage private var storedY: Double
    @State private var dragTranslation: CGSize = .zero
    @State private var dragging = false
    @State private var baseCenter: CGPoint?
    @State private var contentSize: CGSize = .zero
    @State private var windowSize: CGSize = UIScreen.main.bounds.size
    @State private var safeTop: CGFloat = 0

    init(storageKey: String, diameter: CGFloat, anchor: Anchor = .center,
         onTap: @escaping () -> Void, onLongPress: @escaping () -> Void = {},
         onDragStart: @escaping () -> Void = {}) {
        self.diameter = diameter
        self.anchor = anchor
        self.onTap = onTap
        self.onLongPress = onLongPress
        self.onDragStart = onDragStart
        _storedX = AppStorage(wrappedValue: 0.0, storageKey + "_x")
        _storedY = AppStorage(wrappedValue: 0.0, storageKey + "_y")
    }

    /// 圆钮中心在整簇内的位置（落点判定 / 缩放锚点用）
    private var buttonCenter: CGPoint {
        switch anchor {
        case .center: return CGPoint(x: contentSize.width / 2, y: contentSize.height / 2)
        case .topCenter: return CGPoint(x: contentSize.width / 2, y: diameter / 2)
        case .bottomCenter: return CGPoint(x: contentSize.width / 2, y: contentSize.height - diameter / 2)
        }
    }

    /// 存下偏移 + 本次拖动，再按窗口钳制（旋转/换屏后旧位置也不会丢出屏幕）。
    /// 钳的是圆钮中心：整簇的展开区靠各页自适应方向避开屏幕边缘。
    private var appliedOffset: CGSize {
        let raw = CGSize(width: CGFloat(storedX) + dragTranslation.width,
                         height: CGFloat(storedY) + dragTranslation.height)
        guard let baseCenter else { return raw }
        let r = diameter / 2 + 4
        let cx = min(max(baseCenter.x + raw.width, r), max(r, windowSize.width - r))
        let cy = min(max(baseCenter.y + raw.height, safeTop + r), max(safeTop + r, windowSize.height - r))
        return CGSize(width: cx - baseCenter.x, height: cy - baseCenter.y)
    }

    func body(content: Content) -> some View {
        content
            // 手势层盖在圆钮上（只吃圆钮范围内的触摸，展开区按钮照常点）
            .overlay {
                DYSearchGestureOverlay(
                    diameter: diameter, anchor: anchor,
                    onTap: onTap, onLongPress: onLongPress,
                    onDragBegan: {
                        dragging = true
                        onDragStart()
                    },
                    onDragChanged: { dragTranslation = $0 },
                    onDragEnded: {
                        let final = appliedOffset
                        storedX = Double(final.width)
                        storedY = Double(final.height)
                        dragTranslation = .zero
                        dragging = false
                    })
            }
            .scaleEffect(dragging ? 1.12 : 1, anchor: UnitPoint(
                x: contentSize.width > 0 ? buttonCenter.x / contentSize.width : 0.5,
                y: contentSize.height > 0 ? buttonCenter.y / contentSize.height : 0.5))
            .shadow(color: .black.opacity(dragging ? 0.25 : 0), radius: dragging ? 10 : 0, y: dragging ? 4 : 0)
            .offset(appliedOffset)
            .zIndex(dragging ? 50 : 5)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: dragging)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                if frame.size != contentSize { contentSize = frame.size }
                // frame 是布局坐标（不含 .offset 渲染位移）：圆钮布局原位 = frame 原点 + 簇内中心
                let base = CGPoint(x: frame.minX + buttonCenter.x,
                                   y: frame.minY + buttonCenter.y)
                if baseCenter == nil || abs(base.x - baseCenter!.x) > 1 || abs(base.y - baseCenter!.y) > 1 {
                    baseCenter = base
                }
                if let window = UIApplication.shared.connectedScenes
                    .compactMap({ $0 as? UIWindowScene })
                    .first(where: { $0.activationState == .foregroundActive })?.keyWindow {
                    if window.bounds.size != windowSize { windowSize = window.bounds.size }
                    if window.safeAreaInsets.top != safeTop { safeTop = window.safeAreaInsets.top }
                }
            }
    }
}

/// 搜索圆钮手势层（UIKit）：轻点 = 搜索、短按拖动 = 移动、长按 = 二级菜单。
/// 三个识别器同时识别、手动分类，互不抢占；落点不在圆钮内直接穿透给展开区按钮。
private struct DYSearchGestureOverlay: UIViewRepresentable {
    let diameter: CGFloat
    let anchor: DYDraggableSearchButton.Anchor
    var onTap: () -> Void
    var onLongPress: () -> Void
    var onDragBegan: () -> Void
    var onDragChanged: (CGSize) -> Void
    var onDragEnded: () -> Void

    func makeUIView(context: Context) -> DYSearchGestureView {
        let v = DYSearchGestureView()
        v.backgroundColor = .clear
        v.isAccessibilityElement = false
        apply(to: v)
        return v
    }

    func updateUIView(_ v: DYSearchGestureView, context: Context) { apply(to: v) }

    private func apply(to v: DYSearchGestureView) {
        v.diameter = diameter
        v.anchor = anchor
        v.onTap = onTap
        v.onLongPress = onLongPress
        v.onDragBegan = onDragBegan
        v.onDragChanged = onDragChanged
        v.onDragEnded = onDragEnded
    }
}

private final class DYSearchGestureView: UIView, UIGestureRecognizerDelegate {
    var diameter: CGFloat = 62
    var anchor: DYDraggableSearchButton.Anchor = .center
    var onTap: () -> Void = {}
    var onLongPress: () -> Void = {}
    var onDragBegan: () -> Void = {}
    var onDragChanged: (CGSize) -> Void = { _ in }
    var onDragEnded: () -> Void = {}

    private var dragging = false
    private var longPressed = false
    private var suppressTapUntil = Date.distantPast

    override init(frame: CGRect) {
        super.init(frame: frame)
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.45
        press.allowableMovement = 8
        for g in [tap, pan, press] {
            g.delegate = self
            addGestureRecognizer(g)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// 只吃圆钮范围内的触摸；展开区按钮等圆外落点穿透下去
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let c: CGPoint = switch anchor {
        case .center: CGPoint(x: bounds.midX, y: bounds.midY)
        case .topCenter: CGPoint(x: bounds.midX, y: diameter / 2)
        case .bottomCenter: CGPoint(x: bounds.midX, y: bounds.height - diameter / 2)
        }
        return hypot(point.x - c.x, point.y - c.y) <= diameter / 2 + 8 ? self : nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }

    @objc private func handleTap() {
        guard !dragging, !longPressed, Date() > suppressTapUntil else { return }
        onTap()
    }

    @objc private func handlePress(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            guard !dragging else { return }
            longPressed = true
            suppressTapUntil = Date().addingTimeInterval(10)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            onLongPress()
        case .ended, .cancelled, .failed:
            if longPressed { suppressTapUntil = Date().addingTimeInterval(0.35) }
            longPressed = false
        default:
            break
        }
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: self)
        switch g.state {
        case .changed:
            guard !longPressed else { return }
            if !dragging {
                // 位移过 8pt 才算拖动，轻点/长按不误入
                guard hypot(t.x, t.y) > 8 else { return }
                dragging = true
                suppressTapUntil = Date().addingTimeInterval(10)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                onDragBegan()
            }
            onDragChanged(CGSize(width: t.x, height: t.y))
        case .ended, .cancelled, .failed:
            guard dragging else { return }
            dragging = false
            suppressTapUntil = Date().addingTimeInterval(0.35)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onDragEnded()
        default:
            break
        }
    }
}

/// 第二十轮追加：视频页与消息页共用包围扇形动效。
/// 外圈项常驻层级，从内圈中心以低阻尼弹簧逐项弹出/回收；收起态不吃触摸。
/// 簇本身给足显式 frame（见两页），外圈按钮不再落在父容器布局边界外，
/// 这是消息页外圈按钮此前无反应的根因。
enum DYFanMotion {
    static let expand = Animation.spring(response: 0.42, dampingFraction: 0.62)
    static let collapse = Animation.spring(response: 0.34, dampingFraction: 0.78)
}

struct DYFanItemModifier: ViewModifier {
    let expanded: Bool
    let index: Int
    let angle: Double
    let radius: CGFloat
    let expandsLeft: Bool
    let expandsUp: Bool

    func body(content: Content) -> some View {
        let rad = angle * Double.pi / 180
        let target = CGSize(width: CGFloat(cos(rad) * Double(radius)) * (expandsLeft ? 1 : -1),
                            height: CGFloat(-sin(rad) * Double(radius)) * (expandsUp ? 1 : -1))
        content
            .scaleEffect(expanded ? 1 : 0.25)
            .opacity(expanded ? 1 : 0)
            .offset(expanded ? target : .zero)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
            .animation((expanded ? DYFanMotion.expand : DYFanMotion.collapse)
                .delay(Double(index) * 0.035), value: expanded)
    }
}

/// 外圈按钮按压回弹：按下缩小、松手弹簧回弹。
struct DYFanPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.86 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: configuration.isPressed)
    }
}

@available(iOS 27.1, *)
struct DYClassicBottomBar<More: View>: View {
    static var height: CGFloat { DYClassicBottomBarHeight }
    let tab: DYMainTab
    /// 当前频道（首页/朋友选中态）；消息/我的页传 nil 即可
    var channel: DYTab? = nil
    let unread: Int
    let immersive: Bool
    let onSelect: (DYMainTab) -> Void
    var onDiscover: () -> Void = {}
    var showsSearch = true
    var onSearch: () -> Void = {}
    /// 第十九轮：搜索圆钮长按调出二级菜单（频道菜单）
    var onSearchLongPress: () -> Void = {}
    /// 第十八轮修正：胶囊「设置」项（我的后面）点开原设置页
    var onSettings: () -> Void = {}
    let onImmersive: () -> Void
    @ViewBuilder let more: () -> More
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    /// 第十四轮追加：胶囊默认隐藏，底部边缘上滑唤出（搜索圆钮一直保留）
    private var barShown: Bool { DYBottomBarReveal.shared.shown }
    private var overVideo: Bool { tab == .home }
    private var discoverSelected: Bool {
        tab == .discover || (tab == .home && channel != nil && channel != .recommend)
    }
    private var ink: Color { overVideo ? .white : Color.primary }
    private var subInk: Color { ink.opacity(0.62) }

    var body: some View {
        Group {
            if immersive {
                // 清屏沉浸：只留退出圆钮（播放时淡出），悬浮四项收起
                Button(action: onImmersive) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 62, height: 62).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .ddLiquidGlassCircle()
                .modifier(DYHiddenWhilePlaying(enabled: true))
                .accessibilityLabel("退出沉浸")
                .accessibilityIdentifier("douyin.immersive")
                .frame(maxWidth: .infinity)
            } else {
                // 第十二轮：与卡片主页同一悬浮功能区——液态玻璃胶囊 + 右侧搜索圆钮。
                // 第十八轮修正（Kai：设置加到悬浮胶囊、放在我的后面，胶囊居中）：
                // 胶囊五项 首页/消息/发现/我的/设置 水平居中；搜索圆钮不占胶囊一行，
                // 胶囊出现时浮到胶囊上方右侧（不压住「设置」），隐藏时回右下。
                // 原经典底栏「更多」菜单改长按胶囊打开，功能不丢。
                ZStack(alignment: .bottom) {
                    HStack(spacing: 0) {
                        item("首页", symbol: tab == .home && (channel == nil || channel == .recommend) ? "house.fill" : "house",
                             selected: tab == .home && (channel == nil || channel == .recommend), index: 0) {
                            DYBottomBarReveal.shared.hide(); onSelect(.home)
                        }
                        item("消息", symbol: tab == .messages ? "message.fill" : "message",
                             selected: tab == .messages, badge: unread, index: 1) {
                            DYBottomBarReveal.shared.hide(); onSelect(.messages)
                        }
                        item("发现", symbol: discoverSelected ? "safari.fill" : "safari",
                             selected: discoverSelected, index: 2) {
                            DYBottomBarReveal.shared.hide(); onDiscover()
                        }
                        item("我的", symbol: tab == .mine ? "person.crop.circle.fill" : "person.crop.circle",
                             selected: tab == .mine, index: 3) {
                            DYBottomBarReveal.shared.hide(); onSelect(.mine)
                        }
                        item("设置", symbol: "gearshape", selected: false, index: 4) {
                            DYBottomBarReveal.shared.hide(); onSettings()
                        }
                        .accessibilityIdentifier("douyin.bottomBar.settings")
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: 340)
                    .frame(height: 62)
                    .ddLiquidGlassCapsule()
                    .modifier(DYBottomBarCapsuleReveal(shown: barShown))
                    .contextMenu { more().onAppear { DYBottomBarReveal.shared.poke() } }
                    .accessibilityIdentifier("douyin.more")
                    .frame(maxWidth: .infinity)
                    if tab != .messages, showsSearch {
                        // 第十四轮追加：主页搜索圆钮短按可拖动，位置记住（与卡片主页共用一份）
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(ink)
                            .frame(width: 62, height: 62).contentShape(Circle())
                            .ddLiquidGlassCircle()
                            .modifier(DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey,
                                                              diameter: 62, onTap: {
                                DYBottomBarReveal.shared.hide(); onSearch()
                            }, onLongPress: {
                                DYBottomBarReveal.shared.hide(); onSearchLongPress()
                            }))
                            .accessibilityAddTraits(.isButton)
                            .accessibilityHint("轻点搜索，长按菜单，短按拖动移动")
                            .accessibilityAction { DYBottomBarReveal.shared.hide(); onSearch() }
                            .accessibilityLabel("搜索")
                            .accessibilityIdentifier("douyin.home.search")
                            .padding(.bottom, barShown ? 74 : 0)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: barShown)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity)
                .animation(.easeOut(duration: 0.22), value: tab)
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 22)
        .animation(.easeOut(duration: 0.2), value: immersive)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.bottomBar")
    }

    private func item(_ title: String, symbol: String, selected: Bool, badge: Int = 0, index: Int = 0,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: selected ? .semibold : .regular))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 99 ? "99+" : "\(badge)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(DDPalette.onMedia)
                                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                .background(Capsule().fill(theme.status.danger.color(for: scheme)))
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(title).font(.caption2.weight(selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? ink : subInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if selected { Capsule().fill(ink.opacity(0.14)).padding(.horizontal, 2) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(DYBottomBarItemReveal(index: index, shown: barShown))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}

/// The current video supplies its existing controls and callbacks; moving
/// these views into the toolbar must not create another player or data model.
struct DYActiveVideoActionsKey: PreferenceKey {
    static var defaultValue: DYVideoToolbarActions? { nil }

    static func reduce(value: inout DYVideoToolbarActions?, nextValue: () -> DYVideoToolbarActions?) {
        if let next = nextValue() { value = next }
    }
}

struct DYVideoToolbarActions {
    let avatarImage: UIImage?
    let authorName: String
    let onAuthor: () -> Void
    let follow: AnyView?
    let like: AnyView
    let comments: AnyView
    let collect: AnyView
    let share: AnyView
    /// 当前视频的长按加速；图集没有播放器，为 nil。
    var boost: DYBoostControl? = nil
}

@available(iOS 27.1, *)
struct DYNativeVideoActions: View {
    @Environment(\.toolbarVerticalEdge) private var verticalEdge
    @Environment(\.dyStacksLandscapeComments) private var stacksLandscapeComments
    @Environment(\.dyHingeClosed) private var hingeClosed
    let actions: DYVideoToolbarActions?
    let isClean: Bool
    let onToggleClean: () -> Void
    var onBack: (() -> Void)? = nil
    var backIdentifier = "douyin.list.back"
    var inlineTopInset: CGFloat? = nil
    @State private var anchorFrame: CGRect = .zero
    @State private var windowHeight: CGFloat = 0

    // Start with the capsule's natural size. A Live Activity can push the
    // primary controls down far enough that the usual empty spacing no longer fits.
    private var railHeight: CGFloat { 262 }
    private var availableBelowControls: CGFloat { max(0, windowHeight - anchorFrame.maxY) }
    private var standaloneBottomClearance: CGFloat {
        guard onBack != nil, !anchorFrame.isEmpty else { return 0 }
        return min(60, max(0, availableBelowControls - railHeight - 70))
    }
    private var showsInlineCleanControl: Bool {
        onBack == nil && verticalEdge == nil
            && (!DYDuoMetrics.isDuoHardware || (stacksLandscapeComments && !hingeClosed))
    }
    private var slotHeight: CGFloat {
        let minimum = railHeight + standaloneBottomClearance
        guard !anchorFrame.isEmpty else { return minimum }
        let preferred = (availableBelowControls - 112 + standaloneBottomClearance).rounded(.down)
        let dockClearance: CGFloat = onBack == nil ? 90 : 66
        return max(minimum, min(preferred, availableBelowControls - dockClearance))
    }

    private var cleanButton: some View {
        Button(action: { if actions?.boost?.blocksTap != true { onToggleClean() } }) {
            Image(systemName: isClean ? "eye" : "eye.slash")
                .font(.title3)
                .foregroundStyle(DDPalette.onMedia)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(isClean ? "退出清屏" : "清屏")
        .accessibilityIdentifier("douyin.cleanScreen")
        .modifier(DYHoldBoostArea(control: actions?.boost))
    }

    private func backButton(_ onBack: @escaping () -> Void) -> some View {
        Button("返回", systemImage: "chevron.backward", action: { if actions?.boost?.blocksTap != true { onBack() } })
            .labelStyle(.iconOnly)
            .foregroundStyle(DDPalette.onMedia)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .accessibilityIdentifier(backIdentifier)
            .modifier(DYHoldBoostArea(control: actions?.boost))
    }

    private func standaloneControls(_ onBack: @escaping () -> Void) -> some View {
        VStack(spacing: 4) {
            backButton(onBack)
        }
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if verticalEdge == nil, let onBack {
                standaloneControls(onBack)
                    .buttonStyle(.plain)
                    .background { Capsule().fill(Color.black.opacity(0.45)); Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5) } // 实色底：玻璃下滑每帧重采样视频拖帧率
                    .padding(.leading, 8)
                    .padding(.top, 8)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Color.clear.frame(width: 0, height: 0).allowsHitTesting(false)
            }
        }
        .toolbar {
            // SDK 27 把 ToolbarContent.hidden(_:) 标成了 iOS 不可用。
            // 直接不生成这一项，而不是留一个空内容的 ToolbarItem 占槽位（后者会让右边控件整体错位）。
            if onBack != nil, verticalEdge != nil {
                ToolbarItem(placement: .primaryAction) {
                    Group {
                        if let onBack { standaloneControls(onBack) }
                        else { cleanButton }
                    }
                    .background(DYToolbarFrameReader { frame, height in
                        withTransaction(Transaction(animation: nil)) {
                            anchorFrame = frame
                            windowHeight = height
                        }
                    })
                }
                .axisBehavior(.verticalPreferred)
                .visibilityPriority(.high)
            }

            // The stable controls anchor is independent of this group's size.
            // A new item identity invalidates the native cached fitting size.
            if verticalEdge != nil, let actions, !isClean {
                ToolbarItem(id: "video-actions-\(Int(slotHeight))-\(Int(standaloneBottomClearance))", placement: .bottomBar) {
                    VStack(spacing: 4) {
                        DYAuthorAvatarControl(image: actions.avatarImage, name: actions.authorName,
                                              onAuthor: actions.onAuthor, follow: actions.follow)
                        actions.like
                        actions.comments
                        actions.collect
                        actions.share
                    }
                    .padding(.vertical, 5)
                    .background { Capsule().fill(Color.black.opacity(0.45)); Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5) } // 实色底：玻璃下滑每帧重采样视频拖帧率
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("douyin.video.actions")
                    .padding(.bottom, standaloneBottomClearance)
                    .frame(height: slotHeight, alignment: .bottom)
                    .modifier(DYHoldBoostArea(control: actions.boost))
                }
                .sharedBackgroundVisibility(.hidden)
                .axisBehavior(.verticalPreferred)
                .visibilityPriority(.high)
            }
        }
        // Retain the last measured slot across navigation and sheets.
    }
}

/// Keep the same avatar footprint before and after following, so changing
/// relationship state cannot resize the native toolbar or its collapsed tabs.
struct DYAuthorAvatarControl: View {
    let image: UIImage?
    let name: String
    let onAuthor: () -> Void
    let follow: AnyView?

    var body: some View {
        ZStack(alignment: .top) {
            Button(action: onAuthor) {
                Group {
                    if let image { Image(uiImage: image).renderingMode(.original) }
                    else { Image(systemName: "person.crop.circle").font(.title) }
                }
                .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("作者，" + name)
            .accessibilityIdentifier("douyin.author.avatar")
            if let follow {
                follow.frame(maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(width: 44, height: 52)
    }
}

/// Measure our own toolbar host in window coordinates. SwiftUI's `.global`
/// space inside a toolbar is local to its separate hosting view.
private struct DYToolbarFrameReader: UIViewRepresentable {
    let onChange: (CGRect, CGFloat) -> Void
    func makeUIView(context: Context) -> FrameView {
        let view = FrameView()
        view.isUserInteractionEnabled = false
        view.onChange = onChange
        return view
    }
    func updateUIView(_ view: FrameView, context: Context) {
        view.onChange = onChange
    }

    final class FrameView: UIView {
        var onChange: ((CGRect, CGFloat) -> Void)?
        private var lastFrame: CGRect = .zero
        private var lastHeight: CGFloat = 0
        private var candidateFrame: CGRect = .zero
        private var displayLink: CADisplayLink?
        private lazy var observer = FrameObserver(view: self)

        override func didMoveToWindow() {
            super.didMoveToWindow()
            displayLink?.invalidate()
            displayLink = nil
            guard window != nil else { return }
            let link = CADisplayLink(target: observer, selector: #selector(FrameObserver.sample))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 5, maximum: 10, preferred: 5)
            link.add(to: .main, forMode: .common)
            displayLink = link
        }
        deinit { displayLink?.invalidate() }

        // A native toolbar can move its host without laying out our child.
        // Sample only this view's public window rectangle and publish changes
        // after it settles, not the intermediate frames of navigation animation.
        fileprivate func reportFrame() {
            guard let window else { return }
            let frame = convert(bounds, to: window)
            guard !frame.isEmpty, frame.minY >= 0, frame.maxY < window.bounds.height else { return }
            guard frame == candidateFrame else { candidateFrame = frame; return }
            let height = window.bounds.height
            guard frame != lastFrame || height != lastHeight else { return }
            lastFrame = frame
            lastHeight = height
            DispatchQueue.main.async { [weak self] in self?.onChange?(frame, height) }
        }
    }

    private final class FrameObserver {
        weak var view: FrameView?
        init(view: FrameView) { self.view = view }
        @objc func sample() { view?.reportFrame() }
    }
}

/// Shared author status mark. Classic hides followed badges at its call site.
struct DYAuthorFollowMark: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    let followed: Bool
    var busy = false
    var diameter: CGFloat = 14
    var symbolSize: CGFloat = 8
    var body: some View {
        ZStack {
            Circle().fill(followed ? theme.status.success.color(for: scheme) : theme.status.danger.color(for: scheme))
            if !busy { Image(systemName: followed ? "checkmark" : "plus")
                .font(.system(size: symbolSize, weight: .heavy)).foregroundStyle(DDPalette.onMedia) }
        }
        .frame(width: diameter, height: diameter)
        .overlay(Circle().stroke(.black.opacity(0.35), lineWidth: 0.5))
        // Flatten the solid badge before the native toolbar applies its glass
        // foreground treatment. The red fill must remain opaque over video.
        .drawingGroup()
        .overlay {
            if busy { ProgressView().controlSize(.mini).tint(DDPalette.onMedia) }
        }
    }
}

@available(iOS 27.1, *)
struct DYClassicBottomBarHost<More: View>: View {
    let tab: DYMainTab
    var channel: DYTab? = nil
    let unread: Int
    let immersive: Bool
    let onSelect: (DYMainTab) -> Void
    var onDiscover: () -> Void = {}
    var showsSearch = true
    var onSearch: () -> Void = {}
    var onSearchLongPress: () -> Void = {}
    var onSettings: () -> Void = {}
    let onImmersive: () -> Void
    @ViewBuilder let more: () -> More
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                // 第十四轮追加：底部边缘上滑唤出功能栏（清屏沉浸只有退出钮，不挂手势条）
                if !immersive {
                    DYBottomEdgeRevealArea(shown: DYBottomBarReveal.shared.shown)
                }
                DYClassicBottomBar(tab: tab, channel: channel, unread: unread, immersive: immersive, onSelect: onSelect,
                                   onDiscover: onDiscover, showsSearch: showsSearch, onSearch: onSearch, onSearchLongPress: onSearchLongPress, onSettings: onSettings,
                                   onImmersive: onImmersive, more: more)
                    .padding(.leading, g.safeAreaInsets.leading)
                    .frame(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing)
                    .offset(x: -g.safeAreaInsets.leading)
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: DYClassicBottomBarHeight)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}
