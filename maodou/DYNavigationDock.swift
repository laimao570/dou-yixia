import SwiftUI
import UIKit

/// Declaration order is also the system vertical tab bar's order.
enum DYMainTab: String, CaseIterable, Hashable {
    /// 当前大页的持久化键（重启恢复要和代码状态一致）
    static let storageKey = "duoduomain_tab_v1"
    case home = "首页", messages = "消息", mine = "我的"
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

        // UITab / selectedTab / shouldSelectTab 是 iOS 18+ 委托；iOS 15-17 系统只会调下面旧的 shouldSelect
        @available(iOS 18.0, *)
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
    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.toolbarVisibility(.hidden, for: .tabBar)
                .toolbarVerticalBehavior(.disabled)
                .toolbarBackgroundVisibility(.hidden, for: .bottomBar)
                .safeAreaPadding(.bottom, hidden || owner == nil ? 0 : DYClassicBottomBarHeight)
                .ddOnChange(of: hidden, initial: true) { _, h in
                    if let owner { DYClassicBarState.shared.set(owner, hidden: h) }
                }
        } else { content }
    }
}

@MainActor
final class DYClassicBarState: ObservableObject {
    static let shared = DYClassicBarState()
    @Published private(set) var hidden: Set<DYMainTab> = []
    @Published var immersive = false
    func set(_ tab: DYMainTab, hidden h: Bool) {
        if h { hidden.insert(tab) } else { hidden.remove(tab) }
    }
}

/// 第十二轮：经典底栏改悬浮功能区（胶囊 62 + 离底 22 + 间距 16），
/// 视频信息/进度条与消息/我的内容都按这个高度上移避让。
let DYClassicBottomBarHeight: CGFloat = 100

/// 第十四轮追加：下方功能栏（底栏胶囊 首页/消息/我的）默认不展示，
/// 从屏幕下方边缘上滑出现（弹簧上浮 + 淡入，图标依次浮现）；出现后几秒无操作
/// 自动下滑隐藏，下滑手势也可隐藏；切页/点选后隐藏。搜索圆钮不参与隐藏、一直保留；
/// 聊天页原本整栏隐藏不变（边缘手势条随整栏一起不挂，不会把胶囊唤到输入框上）。
/// 卡片主页与抖音经典底栏共用同一份状态（两种排列不会同时出现）。
@MainActor
final class DYBottomBarReveal: ObservableObject {
    static let shared = DYBottomBarReveal()
    @Published private(set) var shown = false
    /// 跟手位移：隐藏时上滑为负（胶囊随手指探出）、出现时下滑为正（随手指退下）。
    /// 旧写法拖动中胶囊纹丝不动、过阈值整颗弹簧跳入，手指与胶囊完全脱节。
    /// 触发 reveal/hide 时在同一动画事务里清零，位移从手指当前处连续接管。
    @Published private(set) var dragOffset: CGFloat = 0

    /// 拖动中直写（关动画事务）；按显隐钳方向，另一条手势/自动隐藏后
    /// 残余事件写不进反方向位移。
    func setDrag(_ value: CGFloat) {
        let clamped = shown ? min(96, max(0, value)) : max(-96, min(0, value))
        guard clamped != dragOffset else { return }
        DYDragFollow.direct { dragOffset = clamped }
    }

    /// 没拖到触发阈值就松手：带初速度弹簧回原位。
    func springBackDrag(velocity: CGFloat) {
        guard dragOffset != 0 else { return }
        withAnimation(DYDragFollow.springBack(current: dragOffset, velocity: velocity)) {
            dragOffset = 0
        }
    }
    /// 出现后无操作自动隐藏的等待时长
    static let autoHideDelay: TimeInterval = 3.5
    private var hideTask: Task<Void, Never>?
    /// 布局菜单等浮层打开时守住胶囊：菜单没退场，功能区不许先退场
    private var holdCount = 0

    func hold() {
        holdCount += 1
        hideTask?.cancel()
        hideTask = nil
    }

    func releaseHold() {
        holdCount = max(0, holdCount - 1)
        if holdCount == 0 { poke() }
    }

    func reveal() {
        if !shown {
            // dragOffset 同事务清零：胶囊从手指探到的位置继续弹簧入场，不跳回 96 再入场
            withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) {
                shown = true
                dragOffset = 0
            }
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
            withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
                shown = false
                dragOffset = 0
            }
        }
    }

    private func scheduleHide() {
        hideTask?.cancel()
        hideTask = Task { [weak self] in
            try? await ddSleep(seconds: Self.autoHideDelay)
            guard !Task.isCancelled, let self, self.holdCount == 0 else { return }
            self.hide()
        }
    }
}

/// 胶囊本体随显隐上浮/下滑 + 淡入淡出；隐藏时不吃触摸、不进无障碍树。
/// 挂在胶囊上（搜索圆钮不挂，一直保留）。
struct DYBottomBarCapsuleReveal: ViewModifier {
    let shown: Bool
    /// 跟手位移单一驱动：只读 DYBottomBarReveal.dragOffset（隐藏时上滑为负、
    /// 出现时下滑为正），胶囊自身下滑、边缘手势、根视图兜底三条手势都写
    /// 同一个 setDrag。原来胶囊本地 dragY 与 reveal.dragOffset 在 offset
    /// 相加，手指从胶囊下半部（落进根兜底起滑区）下滑时两条同时识别的手势
    /// 各写一份、位移叠加成约 2 倍跟手。现在同写一份且换算口径一致
    /// （effective 阈值 4），谁后写都是同一个值，恒 1:1；透明度随进度走不跳变。
    @ObservedObject private var reveal = DYBottomBarReveal.shared
    func body(content: Content) -> some View {
        content
            .offset(y: (shown ? 0 : 96) + reveal.dragOffset)
            .opacity(shown ? max(0.0, 1.0 - max(0.0, Double(reveal.dragOffset)) / 96.0)
                           : min(1.0, max(0.0, Double(-reveal.dragOffset)) / 40.0))
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
            // 胶囊上向下滑 = 隐藏；只认纵向为主的拖动，不抢点按与长按菜单
            .simultaneousGesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .global)
                    .onChanged { value in
                        guard shown,
                              value.translation.height > abs(value.translation.width) else { return }
                        if reveal.dragOffset == 0 { DYBottomBarReveal.shared.poke() } // 拖着时别被自动隐藏打断
                        DYBottomBarReveal.shared.setDrag(
                            DYDragFollow.effective(value.translation.height, threshold: 2))
                    }
                    .onEnded { value in
                        let dy = value.translation.height
                        let vertical = dy > abs(value.translation.width)
                        if shown, vertical, dy > 30 || value.predictedEndTranslation.height > 110 {
                            // hide() 同事务清零 dragOffset，offset 从跟手位置连续滑到隐藏位
                            DYBottomBarReveal.shared.hide()
                        } else {
                            // 没拖到阈值：带初速度弹簧回原位（根兜底已触发时 dragOffset 已清零，无操作）
                            DYBottomBarReveal.shared.springBackDrag(velocity: DYDragFollow.velocity(
                                translation: dy,
                                predicted: value.predictedEndTranslation.height))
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
            // 第二十三轮追加（洋洋录屏：消息页按钮群无响应）：这条透明带盖在
            // 内容层之上，contentShape 会把落进底部 64pt 的触摸全吃掉——
            // 消息页搜索圆钮拖到底边后正落在这条带下面，短拖/长按全无响应
            // （主页圆钮在底栏层内所以没事）。透明带不再吃触摸，唤出靠
            // 根视图 DYBottomRevealSwipe（底部 48pt 同时识别）+ 小指示条点按。
            Color.clear
                .frame(height: Self.height)
                .frame(maxWidth: .infinity)
                .allowsHitTesting(false)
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
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    // 上滑翻视频时手指常从底部起滑：分页拖动中不唤出，避免偶发误触功能栏
                    guard !DDScrollGate.shared.paging else { return }
                    guard abs(value.translation.height) > abs(value.translation.width) else { return }
                    // 跟手：过阈值前胶囊随手指探出/退下，过阈值 reveal/hide
                    // 同事务清零位移连续接管，不再整颗跳入跳出
                    DYBottomBarReveal.shared.setDrag(
                        DYDragFollow.effective(value.translation.height, threshold: 2))
                    if shown {
                        if value.translation.height > Self.threshold { DYBottomBarReveal.shared.hide() }
                    } else if value.translation.height < -Self.threshold {
                        DYBottomBarReveal.shared.reveal()
                    }
                }
                .onEnded { value in
                    // 没拖到阈值：带初速度弹簧回原位（已触发时 dragOffset 已清零，无操作）
                    DYBottomBarReveal.shared.springBackDrag(velocity: DYDragFollow.velocity(
                        translation: value.translation.height,
                        predicted: value.predictedEndTranslation.height))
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

/// 根视图同时识别兜底：手指在屏幕底部 48pt 内起滑、向上滑过 26pt 就唤出功能栏。
/// 起滑区曾放宽到 120pt/阈值 20pt，真机上滑翻视频手指落在下部就偶发误触唤出；
/// 收窄到贴底一带并在视频分页拖动中抑制，翻页不再带出功能栏（小指示条点按仍可唤出）。
/// 用 simultaneousGesture 与列表滚动/沉浸翻页同时识别、不拦截它们——
/// 边缘手势条没接住（起滑点偏高、被滚动接管）时这条仍能唤出；
/// 出现时在底部下滑 28pt 隐藏。聊天/清屏时 enabled=false，不唤出。
/// 每次拖动只触发一次（引用盒子记账，不写 @State 免整页重算）。
struct DYBottomRevealSwipe: ViewModifier {
    let enabled: Bool
    private final class Box { var fired = false }
    private let box = Box()
    /// 起滑区：距屏幕底 48pt 内（贴底起滑才算唤出，翻视频的下部起滑不误触）
    static let startZone: CGFloat = 48
    func body(content: Content) -> some View {
        content.simultaneousGesture(
            DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { value in
                    guard enabled, !box.fired, !DDScrollGate.shared.paging else { return }
                    let screenH = UIApplication.shared.connectedScenes
                        .compactMap { ($0 as? UIWindowScene)?.keyWindow?.bounds.height }
                        .first ?? UIScreen.main.bounds.height
                    guard value.startLocation.y > screenH - Self.startZone else { return }
                    guard abs(value.translation.height) > abs(value.translation.width) * 1.2 else { return }
                    // 跟手探出/退下（触发前）；触发时 reveal/hide 同事务清零连续接管
                    DYBottomBarReveal.shared.setDrag(
                        DYDragFollow.effective(value.translation.height, threshold: 2))
                    if DYBottomBarReveal.shared.shown {
                        if value.translation.height > 28 {
                            box.fired = true
                            DYBottomBarReveal.shared.hide()
                        }
                    } else if value.translation.height < -26 {
                        box.fired = true
                        DYBottomBarReveal.shared.reveal()
                    }
                }
                .onEnded { value in
                    if !box.fired {
                        DYBottomBarReveal.shared.springBackDrag(velocity: DYDragFollow.velocity(
                            translation: value.translation.height,
                            predicted: value.predictedEndTranslation.height))
                    }
                    box.fired = false
                })
    }
}

@MainActor
final class DYPlaybackVisibility: ObservableObject {
    static let shared = DYPlaybackVisibility()
    @Published private(set) var paused = false
    private var owner: UUID?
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

@MainActor
final class DYImmersiveState: ObservableObject {
    static let shared = DYImmersiveState()
    @Published var on = false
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
                .foregroundStyle(DDPalette.textPrimary)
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
    @ObservedObject private var playbackVisibility = DYPlaybackVisibility.shared
    func body(content: Content) -> some View {
        let hidden = enabled && !playbackVisibility.paused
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
    /// 第二十二轮追加（消息页跟手释放）：给了这组回调后，长按不再是
    /// 「展开后松手点选」，而是按住扇形跟手展开、滑到外圈项高亮、
    /// 松手释放触发（偏移为手指相对圆钮中心的位置）；滑回中心/空白松手回收。
    /// 轻点搜索、短按拖动移位口径不变（短按先动过阈值仍是移位，不进扇形）。
    /// 扇形展开态：内圈落点穿透给 SwiftUI 内圈按钮的轻点（点内圈回收），
    /// 不再经 UIKit tap——展开后点搜索收不回的根因修复（消息/视频两页）。
    var fanExpanded: Bool = false
    /// 长按进入扇形滑选的等待时长（视频菜单传更短值，减少点按迟滞感）
    var holdDuration: TimeInterval = 0.28
    /// 轻点本身就是展开扇形的界面（消息页头像内圈）：长按判定再快，
    /// 正常点按（80~300ms）也会先被判进滑选、松手又回收，看着像点不动。
    /// 打开后：滑选态在 0.35 秒内于内圈松手按轻点算，展开保持；
    /// 真长按（>0.35 秒）滑选松手回收口径不变。
    var tapThroughScrub = false
    /// 按钮底边距屏幕底的最小留白：消息页圆钮在内容层、底栏胶囊盖在
    /// 上面，拖进胶囊区会被盖住点不动，钳住不让拖进去（旧存位也钳回）
    var bottomClearance: CGFloat = 0
    var onFanScrubBegan: (() -> Void)? = nil
    var onFanScrubChanged: ((CGSize) -> Void)? = nil
    var onFanScrubEnded: ((CGSize) -> Void)? = nil
    /// 第二十五轮追加（收缩群联动）：手势被系统取消（来电/系统手势）只回收不触发
    var onFanScrubCancelled: (() -> Void)? = nil
    @AppStorage private var storedX: Double
    @AppStorage private var storedY: Double
    @State private var dragTranslation: CGSize = .zero
    @State private var dragging = false
    /// 第二十二轮追加（全界面拖动释放）：跟手滑选进行中，内圈放大+扩散环动效
    @State private var scrubbingVisual = false
    @State private var baseCenter: CGPoint?
    @State private var contentSize: CGSize = .zero
    @State private var windowSize: CGSize = UIScreen.main.bounds.size
    @State private var safeTop: CGFloat = 0

    init(storageKey: String, diameter: CGFloat, anchor: Anchor = .center,
         onTap: @escaping () -> Void, onLongPress: @escaping () -> Void = {},
         onDragStart: @escaping () -> Void = {},
         fanExpanded: Bool = false,
         holdDuration: TimeInterval = 0.28,
         tapThroughScrub: Bool = false,
         bottomClearance: CGFloat = 0,
         onFanScrubBegan: (() -> Void)? = nil,
         onFanScrubChanged: ((CGSize) -> Void)? = nil,
         onFanScrubEnded: ((CGSize) -> Void)? = nil,
         onFanScrubCancelled: (() -> Void)? = nil) {
        self.diameter = diameter
        self.anchor = anchor
        self.onTap = onTap
        self.onLongPress = onLongPress
        self.onDragStart = onDragStart
        self.fanExpanded = fanExpanded
        self.holdDuration = holdDuration
        self.tapThroughScrub = tapThroughScrub
        self.bottomClearance = bottomClearance
        self.onFanScrubBegan = onFanScrubBegan
        self.onFanScrubChanged = onFanScrubChanged
        self.onFanScrubEnded = onFanScrubEnded
        self.onFanScrubCancelled = onFanScrubCancelled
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
    /// 这是松手落点（硬钳制）；拖动中显示走 appliedOffset 的橡皮筋版。
    private var clampedOffset: CGSize {
        let raw = CGSize(width: CGFloat(storedX) + dragTranslation.width,
                         height: CGFloat(storedY) + dragTranslation.height)
        guard let baseCenter else { return raw }
        let r = diameter / 2 + 4
        // 圆钮原位在窗口外（分页器里上下相邻页的菜单）不钳制：
        // 钳制会把相邻页的头像菜单硬拉回当前屏右下，与当前页菜单叠成两套
        // （搜索结果点开视频双胶囊的根因）。原样保留偏移，它就停在自己那页上；
        // 当前页中心在屏内、相邻页差一整页高，必然整颗落在屏外。
        guard baseCenter.x >= -r, baseCenter.x <= windowSize.width + r,
              baseCenter.y >= -r, baseCenter.y <= windowSize.height + r else { return raw }
        let cx = min(max(baseCenter.x + raw.width, r), max(r, windowSize.width - r))
        let cy = min(max(baseCenter.y + raw.height, safeTop + r),
                     max(safeTop + r, windowSize.height - bottomClearance - r))
        return CGSize(width: cx - baseCenter.x, height: cy - baseCenter.y)
    }

    /// 拖动中显示偏移：界内 translation 1:1 直驱；越界部分橡皮筋衰减
    /// （原来硬钳制：手指越界后按钮钉死、往回拖要先走完越界死区才动，
    /// 像被粘住）。松手 spring 带初速度回 clampedOffset 落点。
    private var appliedOffset: CGSize {
        let raw = CGSize(width: CGFloat(storedX) + dragTranslation.width,
                         height: CGFloat(storedY) + dragTranslation.height)
        let clamped = clampedOffset
        func rubber(_ excess: CGFloat) -> CGFloat {
            let cap: CGFloat = 44
            let sign: CGFloat = excess < 0 ? -1 : 1
            return sign * cap * (1 - CGFloat(exp(-Double(abs(excess) / cap))))
        }
        return CGSize(width: clamped.width + rubber(raw.width - clamped.width),
                      height: clamped.height + rubber(raw.height - clamped.height))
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
                    onDragReset: {
                        // 未判定阶段的预跟随回收（轻点/进滑选/取消）：直写归零不动画
                        dragging = false
                        guard dragTranslation != .zero else { return }
                        var tx = Transaction(); tx.disablesAnimations = true
                        withTransaction(tx) { dragTranslation = .zero }
                    },
                    onDragChanged: { t in
                        // 跟手：每事件直写位移且关动画事务，不合并、不被弹簧
                        // 拖慢，手指到哪按钮到哪；同值不写，免整簇无谓重绘
                        guard t != dragTranslation else { return }
                        var tx = Transaction(); tx.disablesAnimations = true
                        withTransaction(tx) { dragTranslation = t }
                    },
                    onDragEnded: { velocity in
                        let target = clampedOffset
                        let displayed = appliedOffset
                        dragging = false
                        if displayed == target {
                            // 界内松手停原地：存位与拖动位移同事务互换且关动画，
                            // 不被 dragging 的 scale 弹簧顺带把 offset 动画化
                            var tx = Transaction(); tx.disablesAnimations = true
                            withTransaction(tx) {
                                storedX = Double(target.width)
                                storedY = Double(target.height)
                                dragTranslation = .zero
                            }
                        } else {
                            // 越界松手：先把显示位置原样留住，再带手指初速度
                            // spring 回钳制落点（归一化速度 = 沿回弹方向速度/距离）
                            let delta = CGSize(width: target.width - displayed.width,
                                               height: target.height - displayed.height)
                            let dist = max(hypot(delta.width, delta.height), 1)
                            let along = (velocity.width * delta.width + velocity.height * delta.height) / dist
                            let norm = min(6, max(-6, along / dist))
                            var tx = Transaction(); tx.disablesAnimations = true
                            withTransaction(tx) {
                                storedX = Double(target.width)
                                storedY = Double(target.height)
                                dragTranslation = CGSize(width: displayed.width - target.width,
                                                         height: displayed.height - target.height)
                            }
                            withAnimation(.interpolatingSpring(mass: 1, stiffness: 240, damping: 26,
                                                               initialVelocity: Double(norm))) {
                                dragTranslation = .zero
                            }
                        }
                    },
                    fanExpanded: fanExpanded, holdDuration: holdDuration, tapThroughScrub: tapThroughScrub,
                    onFanScrubBegan: onFanScrubBegan.map { began in
                        { scrubbingVisual = true; began() }
                    },
                    onFanScrubChanged: onFanScrubChanged,
                    onFanScrubEnded: onFanScrubEnded.map { ended in
                        { offset in scrubbingVisual = false; ended(offset) }
                    },
                    onFanScrubCancelled: { scrubbingVisual = false; onFanScrubCancelled?() })
            }
            // 拖动动效：滑选时内圈外扩散环（跟手高亮在外圈项上，见 DYFanItemModifier）
            .overlay {
                if scrubbingVisual {
                    Circle()
                        .stroke(DDPalette.accent.opacity(0.55), lineWidth: 2.5)
                        .frame(width: diameter, height: diameter)
                        .scaleEffect(1.45)
                        .opacity(0.35)
                        .offset(x: buttonCenter.x - contentSize.width / 2,
                                y: buttonCenter.y - contentSize.height / 2)
                        .allowsHitTesting(false)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.32, dampingFraction: 0.6), value: scrubbingVisual)
            .scaleEffect(dragging ? 1.12 : 1, anchor: UnitPoint(
                x: contentSize.width > 0 ? buttonCenter.x / contentSize.width : 0.5,
                y: contentSize.height > 0 ? buttonCenter.y / contentSize.height : 0.5))
            // 放大弹簧只挂 scale、且在 offset 之前：旧写法 .animation(value: dragging)
            // 挂在 offset 之后，dragging 翻转那一帧的位移也被弹簧拖着追，起步慢半拍
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: dragging)
            // 拖动中不挂动态阴影：压视频逐帧重算阴影是拖动卡顿来源之一，放大已足够反馈
            .offset(appliedOffset)
            .zIndex(dragging || scrubbingVisual ? 50 : 5)
            .ddOnGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                // 拖动/滑选途中不处理几何回调：原位拖前已量好，途中查窗口/写状态
                // 会逐帧失效整簇，是拖动卡顿来源之一
                guard !dragging, !scrubbingVisual else { return }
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
    var onDragReset: () -> Void = {}
    var onDragChanged: (CGSize) -> Void
    var onDragEnded: (CGSize) -> Void
    var fanExpanded: Bool = false
    var holdDuration: TimeInterval = 0.28
    var tapThroughScrub = false
    var onFanScrubBegan: (() -> Void)? = nil
    var onFanScrubChanged: ((CGSize) -> Void)? = nil
    var onFanScrubEnded: ((CGSize) -> Void)? = nil
    var onFanScrubCancelled: (() -> Void)? = nil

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
        v.onDragReset = onDragReset
        v.onDragChanged = onDragChanged
        v.onDragEnded = onDragEnded
        v.fanExpanded = fanExpanded
        v.holdDuration = holdDuration
        v.tapThroughScrub = tapThroughScrub
        v.onFanScrubBegan = onFanScrubBegan
        v.onFanScrubChanged = onFanScrubChanged
        v.onFanScrubEnded = onFanScrubEnded
        v.onFanScrubCancelled = onFanScrubCancelled
    }
}

private final class DYSearchGestureView: UIView, UIGestureRecognizerDelegate {
    var diameter: CGFloat = 62
    var anchor: DYDraggableSearchButton.Anchor = .center
    var onTap: () -> Void = {}
    var onLongPress: () -> Void = {}
    var onDragBegan: () -> Void = {}
    var onDragReset: () -> Void = {}
    var onDragChanged: (CGSize) -> Void = { _ in }
    var onDragEnded: (CGSize) -> Void = { _ in }
    var fanExpanded: Bool = false
    var holdDuration: TimeInterval = 0.28
    var tapThroughScrub = false
    var onFanScrubBegan: (() -> Void)? = nil
    var onFanScrubChanged: ((CGSize) -> Void)? = nil
    var onFanScrubEnded: ((CGSize) -> Void)? = nil
    var onFanScrubCancelled: (() -> Void)? = nil

    // 第二十三轮重写（洋洋：短按拖动无响应、长按无响应、拖到外围点击
    // 无响应、不跟手不丝滑）：旧三识别器（tap/pan/longPress）互相等失败，
    // 外层分页/长按加速又被要求等它们失败，触摸全程谁都不认领。
    // 改单个零时长长按识别器落指即认领、取消下层触摸，再按时长/位移
    // 手动分类：轻点搜索、短按拖动移位、按住 0.35 秒扇形跟手滑选。
    private enum Mode { case undecided, dragMove, scrub }
    private var mode: Mode = .undecided
    private var startPoint: CGPoint = .zero
    private var startTime = Date()
    private var scrubOffset: CGSize = .zero
    /// 拖动速度（pt/s，指数平滑）：松手越界回弹带初速度用
    private var dragVelocity: CGSize = .zero
    private var lastMovePoint: CGPoint = .zero
    private var lastMoveTime: CFTimeInterval = 0
    private var holdWork: DispatchWorkItem?
    private var generation = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0
        press.allowableMovement = .greatestFiniteMagnitude
        press.cancelsTouchesInView = true
        press.delaysTouchesBegan = false
        press.delegate = self
        addGestureRecognizer(press)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var buttonCenter: CGPoint {
        switch anchor {
        case .center: CGPoint(x: bounds.midX, y: bounds.midY)
        case .topCenter: CGPoint(x: bounds.midX, y: diameter / 2)
        case .bottomCenter: CGPoint(x: bounds.midX, y: bounds.height - diameter / 2)
        }
    }

    /// 窗口固定坐标：旧写法用 g.location(in: self) 算位移，按钮随手指移动后
    /// 自身坐标系也跟着动，量出的位移被自己的移动吃掉——按钮越跟、位移越小，
    /// 再被写回更小的值，来回抖着追不上手指（所有悬浮钮都不跟手的根因）。
    /// 起点/中心/速度一律在窗口坐标里量，按钮动不动都不影响读数。
    /// 落指时手指相对圆钮中心的偏移（自身坐标、按钮还没动时量一次），
    /// 之后滑选偏移 = 它 + 窗口坐标位移，全程不依赖按钮当前位置。
    private var scrubStartOffset: CGSize = .zero
    private func offsetFromCenter(_ g: UIGestureRecognizer) -> CGSize {
        let p = g.location(in: nil)
        return CGSize(width: scrubStartOffset.width + p.x - startPoint.x,
                      height: scrubStartOffset.height + p.y - startPoint.y)
    }

    /// 只吃圆钮范围内的触摸；展开态整簇穿透，内圈轻点回收、外圈逐项点选
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if fanExpanded { return nil }
        let c = buttonCenter
        return hypot(point.x - c.x, point.y - c.y) <= diameter / 2 + 10 ? self : nil
    }

    /// 不与外层手势同时识别；外层拖动/长按须等本层失败——本层落指即
    /// 认领，外层随即失败，视频分页/缩放/长按加速不再抢触摸。
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other.view !== self
            && (other is UIPanGestureRecognizer || other is UILongPressGestureRecognizer)
    }

    private func enterScrub() {
        guard mode == .undecided else { return }
        mode = .scrub
        onDragReset() // 回收未判定阶段的预跟随位移，扇形以原位展开
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if let onFanScrubBegan {
            onFanScrubBegan()
            onFanScrubChanged?(scrubOffset)
        } else {
            onLongPress()
        }
    }

    @objc private func handlePress(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: nil) // 窗口坐标，见 offsetFromCenter 注释
        switch g.state {
        case .began:
            mode = .undecided
            startPoint = p
            let local = g.location(in: self), c = buttonCenter
            scrubStartOffset = CGSize(width: local.x - c.x, height: local.y - c.y)
            startTime = Date()
            dragVelocity = .zero
            lastMovePoint = p
            lastMoveTime = CACurrentMediaTime()
            scrubOffset = offsetFromCenter(g)
            generation += 1
            let gen = generation
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.generation == gen else { return }
                self.enterScrub()
            }
            holdWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + holdDuration, execute: work)
        case .changed:
            scrubOffset = offsetFromCenter(g)
            let dx = p.x - startPoint.x, dy = p.y - startPoint.y
            let dist = hypot(dx, dy)
            // 速度跟踪（平滑，防单帧抖动）：松手回弹初速度
            let now = CACurrentMediaTime(), dt = now - lastMoveTime
            if dt > 0.001 {
                let vx = (p.x - lastMovePoint.x) / CGFloat(dt)
                let vy = (p.y - lastMovePoint.y) / CGFloat(dt)
                dragVelocity = CGSize(width: dragVelocity.width * 0.6 + vx * 0.4,
                                      height: dragVelocity.height * 0.6 + vy * 0.4)
                lastMovePoint = p; lastMoveTime = now
            }
            switch mode {
            case .undecided:
                // 1.5.5 手势界定（洋洋：想拖动结果呼出外圈）：先动先拖——
                // 未判定阶段移动超过 10pt 立即判拖动移位并取消长按计时，
                // 不再滑出就展开外圈；外圈只在按住不动满 holdDuration 后
                // 呼出，展开后再从内圈滑到外圈高亮、松手触发（内圈滑
                // 外圈保留）。未判定阶段零状态写入免整簇逐帧重绘，判拖动
                // 那一刻整段位移一次写回跟上手指，之后 1:1 跟手。
                guard dist > 10 else { return }
                holdWork?.cancel()
                generation += 1
                mode = .dragMove
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onDragBegan()
                onDragChanged(CGSize(width: dx, height: dy))
            case .dragMove:
                onDragChanged(CGSize(width: dx, height: dy))
            case .scrub:
                // 拖出扇形范围很远 = 想挪位置：回收扇形转移位，悬浮钮
                // 仍可拖到别处（滑选不堵死移位功能）
                if hypot(scrubOffset.width, scrubOffset.height) > 170 {
                    onFanScrubCancelled?()
                    mode = .dragMove
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onDragBegan()
                    onDragChanged(CGSize(width: dx, height: dy))
                    return
                }
                // 不节流：原来位移不足 2pt 的事件被吞，高亮切换/牵引慢半拍
                // 且步进。下游只在高亮变化时写状态，牵引 offset 直写不动画。
                onFanScrubChanged?(scrubOffset)
            }
        case .ended:
            holdWork?.cancel()
            generation += 1
            switch mode {
            case .undecided:
                onDragReset()
                if Date().timeIntervalSince(startTime) < holdDuration { onTap() }
            case .dragMove:
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                onDragEnded(dragVelocity)
            case .scrub:
                // 消息页头像内圈：0.35 秒内在内圈松手是轻点不是长按滑选，
                // 先回收滑选态再走轻点展开，展开保持不闪退；再点内圈回收。
                if tapThroughScrub,
                   Date().timeIntervalSince(startTime) < 0.35,
                   hypot(scrubOffset.width, scrubOffset.height) <= diameter / 2 + 10 {
                    onFanScrubCancelled?()
                    onTap()
                } else if onFanScrubBegan != nil { onFanScrubEnded?(scrubOffset) }
            }
            mode = .undecided
            scrubOffset = .zero
        case .cancelled, .failed:
            holdWork?.cancel()
            generation += 1
            if mode == .dragMove { onDragEnded(.zero) }
            if mode == .undecided { onDragReset() }
            // 取消只回收不触发：旧写法走释放回调，滑到外圈时被系统打断会误触发
            if mode == .scrub { onFanScrubCancelled?() }
            mode = .undecided
            scrubOffset = .zero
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
    static let expand = Animation.spring(response: 0.28, dampingFraction: 0.80)
    static let collapse = Animation.spring(response: 0.20, dampingFraction: 0.90)
}

/// 第二十二轮追加（全界面拖动释放统一口径）：手指偏移 → 外圈项。
/// 离中心太近（内圈区）不高亮；否则取最近的外圈圆心，过远（空白）不高亮。
/// 视频/消息/主页/经典底栏四处扇形共用同一判定。
enum DYFanScrub {
    static func hitIndex(offset: CGSize, angles: [Double], radius: CGFloat,
                         inner: CGFloat = 72, maxDistance: CGFloat = 72) -> Int? {
        guard hypot(offset.width, offset.height) > inner else { return nil }
        var best: (index: Int, dist: CGFloat)? = nil
        for (i, angle) in angles.enumerated() {
            let rad = angle * Double.pi / 180
            let cx = CGFloat(cos(rad)) * radius
            let cy = CGFloat(-sin(rad)) * radius
            let d = hypot(offset.width - cx, offset.height - cy)
            if best == nil || d < best!.dist { best = (i, d) }
        }
        guard let best, best.dist <= maxDistance else { return nil }
        return best.index
    }
}

/// 外圈牵引隔离盒：手指逐帧偏移只写这里，只有高亮项的小读者视图跟着动。
/// 以前牵引是各页 @State，滑到外圈每移动 1pt 整页/整簇 body 重算一轮
/// （消息页整表、主页整页、视频簇四项+头像+彩虹环），是滑外圈卡顿主因。
@MainActor
final class DYFanPullBox: ObservableObject {
    @Published private(set) var pull: CGSize = .zero
    func set(_ p: CGSize) {
        // 量化到 0.5pt：牵引限幅 18pt，半点步进肉眼无感，写入次数减半
        let q = CGSize(width: (p.width * 2).rounded() / 2, height: (p.height * 2).rounded() / 2)
        guard q != pull else { return }
        var tx = Transaction(); tx.disablesAnimations = true
        withTransaction(tx) { pull = q }
    }
    func reset(animated: Bool = false) {
        guard pull != .zero else { return }
        if animated { withAnimation(DYFanMotion.collapse) { pull = .zero } }
        else { var tx = Transaction(); tx.disablesAnimations = true; withTransaction(tx) { pull = .zero } }
    }
}

/// 只订阅牵引盒的小读者：套在外圈项外面叠加牵引位移，父页不参与逐帧重算。
struct DYFanPullReader: ViewModifier {
    @ObservedObject var box: DYFanPullBox
    let active: Bool
    func body(content: Content) -> some View { content.offset(active ? box.pull : .zero) }
}

struct DYFanItemModifier: ViewModifier {
    let expanded: Bool
    let index: Int
    let angle: Double
    let radius: CGFloat
    let expandsLeft: Bool
    let expandsUp: Bool
    /// 拖动动效：手指滑到本项时高亮放大回弹（描边由各页在标签内画）
    var total: Int = 4
    var highlighted: Bool = false
    /// 释放特效：松手触发本项时 burstToken 变化，扩散环炸开再回收
    var burstToken: Int = 0
    /// 拖动牵引：高亮项朝手指方向轻移，营造跟手磁吸感
    var pullOffset: CGSize = .zero
    var burstColor: Color = DDPalette.accent
    /// 逐项弹出间隔 / 高亮放大 / 展开回收动画（视频菜单传更快一组，点按不拖沓）
    var stagger: Double = 0.025
    var highlightScale: CGFloat = 1.18
    var expandAnimation: Animation = DYFanMotion.expand
    var collapseAnimation: Animation = DYFanMotion.collapse
    @State private var burstScale: CGFloat = 1
    @State private var burstOpacity: Double = 0

    func body(content: Content) -> some View {
        let rad = angle * Double.pi / 180
        let target = CGSize(width: CGFloat(cos(rad) * Double(radius)) * (expandsLeft ? 1 : -1),
                            height: CGFloat(-sin(rad) * Double(radius)) * (expandsUp ? 1 : -1))
        content
            .overlay {
                // 释放交互特效：触发项扩散环（只在炸开时挂层，平时零重绘）
                if burstOpacity > 0 {
                Circle()
                    .stroke(burstColor, lineWidth: 3)
                    .scaleEffect(burstScale)
                    .opacity(burstOpacity)
                    .allowsHitTesting(false)
                }
            }
            .scaleEffect(expanded ? (highlighted ? highlightScale : 1) : 0.25)
            // 高亮弹簧只管放大：挂在 offset 之前，不许把牵引位移也动画化——
            // 旧写法高亮翻转时 pullOffset 从 0 跳到手指处被 0.18 弹簧拖着追，
            // 磁吸慢半拍；现在牵引 offset 在动画之后，translation 直驱即时跟随。
            .animation(.spring(response: 0.18, dampingFraction: 0.78), value: highlighted)
            // 高亮不挂动态阴影（逐项离屏是扇形卡顿来源），放大+描边已足够
            .opacity(expanded ? 1 : 0)
            .offset(expanded ? CGSize(width: target.width + pullOffset.width,
                                      height: target.height + pullOffset.height) : .zero)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
            // 展开顺次弹出、收缩逆序回收，整群联动不打架
            .animation((expanded ? expandAnimation : collapseAnimation)
                .delay(Double(expanded ? index : max(0, total - 1 - index)) * stagger), value: expanded)
            .ddOnChange(of: burstToken) { _, _ in
                burstScale = 1
                burstOpacity = 0.9
                withAnimation(.easeOut(duration: 0.30)) {
                    burstScale = 2.1
                    burstOpacity = 0
                }
            }
    }
}

/// 外圈按钮按压回弹：按下缩小、松手弹簧回弹。
struct DYFanPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.90 : 1)
            .animation(.spring(response: 0.12, dampingFraction: 0.85), value: configuration.isPressed) // 按压反馈即时，不等弹簧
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
    var showsSearch = true
    var onSearch: () -> Void = {}
    /// 第二十二轮追加：搜索圆钮扇形外圈选择（0推荐 1朋友 2直播 3搜索），
    /// 原展开点击（长按展开后点选）+拖动到外围松开释放，两条路都走这里
    var onChannelFanSelect: (Int) -> Void = { _ in }
    /// 第十八轮修正：胶囊「设置」项（我的后面）点开原设置页
    var onSettings: () -> Void = {}
    let onImmersive: () -> Void
    @ViewBuilder let more: () -> More
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @ObservedObject private var bottomBarReveal = DYBottomBarReveal.shared
    @ObservedObject private var glassStyleStore = DDGlassStyleStore.shared
    /// 第十四轮追加：胶囊默认隐藏，底部边缘上滑唤出（搜索圆钮一直保留）
    private var barShown: Bool { bottomBarReveal.shown }
    // 第二十二轮：胶囊清透底衬跟随系统（浅近白/深深蓝），字图标同跟系统高对比，
    // 不再压视频就白字（浅色玻璃上白字看不清）
    private var ink: Color { DDPalette.textPrimary }
    /// 未选中标签：透明档次级色压花画面看不清，升主色（选中态仍靠
    /// glassSelected 内胶囊区分）；浅磨砂/常规/混合（胶囊走常规侧）不动。
    private var subInk: Color {
        glassStyleStore.style == .clear ? DDPalette.textPrimary : DDPalette.textSecondary
    }
    /// 第二十二轮追加：经典底栏搜索扇形（推荐/朋友/直播/搜索）展开/高亮/释放特效
    @State private var channelFanExpanded = false
    @State private var channelFanHighlight: Int? = nil
    @State private var channelFanBurstIndex: Int? = nil
    @State private var channelFanBurstToken = 0
    @State private var channelFanMovedOut = false
    @StateObject private var channelFanPullBox = DYFanPullBox()
    @State private var channelFanGeneration = 0
    private static var channelFanAngles: [Double] { [180, 150, 120, 90] }
    private static var channelFanRadius: CGFloat { 104 }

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
                // 第二十一轮追加（洋洋：去掉胶囊设置按钮）：胶囊三项
                // 首页/消息/我的 水平居中；设置走「我的」页右上齿轮。
                // 搜索圆钮不占胶囊一行，胶囊出现时浮到上方右侧，隐藏时回右下。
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
                        item("我的", symbol: tab == .mine ? "person.crop.circle.fill" : "person.crop.circle",
                             selected: tab == .mine, index: 2) {
                            DYBottomBarReveal.shared.hide(); onSelect(.mine)
                        }
                        // 布局按钮进胶囊、我的后面（四项，不单独放）
                        DDLayoutModeButton(dock: true)
                            .modifier(DYBottomBarItemReveal(index: 3, shown: barShown))
                    }
                    .padding(.horizontal, 4)
                    .frame(maxWidth: 288)
                    .frame(height: 62)
                    .ddLiquidGlassCapsule()
                    .modifier(DYBottomBarCapsuleReveal(shown: barShown))
                    .contextMenu { more().onAppear { DYBottomBarReveal.shared.poke() } }
                    .accessibilityIdentifier("douyin.more")
                    .frame(maxWidth: .infinity)
                    if tab == .home, showsSearch { // 我的/消息页不出现右下悬浮搜索钮
                        // 第二十二轮追加：经典底栏右下搜索钮统一扇形交互——
                        // 长按展开后点选（原展开点击）或按住拖到外围松开释放，
                        // 外圈推荐/朋友/直播/搜索；轻点搜索、短按拖动移位不变。
                        channelFanCluster
                            .padding(.bottom, barShown ? 74 : 0)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                            // 位移动画跟随显隐同一事务（reveal/hide 的 withAnimation），
                            // 不再叠第二条弹簧抢帧，胶囊与搜索钮同步不抖。
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(maxWidth: .infinity)
                // 不挂整树 tab 动画：切页时它会把胶囊玻璃/扇形所有布局变化
                // 一起动画化，偶现掉帧；选中态切换本就即时更跟手。
            }
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 22)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.bottomBar")
    }

    private func channelFanMainTap() {
        if channelFanExpanded {
            collapseChannelFan()
        } else {
            DYBottomBarReveal.shared.hide(); onSearch()
        }
    }

    private func collapseChannelFan() {
        channelFanGeneration += 1
        channelFanHighlight = nil
        withAnimation(DYFanMotion.collapse) { channelFanExpanded = false }; channelFanPullBox.reset(animated: true)
    }

    private func channelFanSelect(_ index: Int, burst: Bool) {
        DYBottomBarReveal.shared.hide()
        if burst {
            channelFanBurstIndex = index
            channelFanBurstToken += 1
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let generation = channelFanGeneration
            Task { @MainActor in
                try? await ddSleep(milliseconds: Double(300))
                guard generation == channelFanGeneration, channelFanExpanded else { return }
                collapseChannelFan()
                onChannelFanSelect(index)
            }
        } else {
            collapseChannelFan()
            onChannelFanSelect(index)
        }
    }

    private func channelFanScrubBegan() {
        channelFanMovedOut = false
        channelFanHighlight = nil
        channelFanPullBox.reset()
        withAnimation(DYFanMotion.expand) { channelFanExpanded = true }
    }

    private func channelFanScrubChanged(_ offset: CGSize) {
        // 高亮项牵引直写跟手（旧写法主页/经典扇形根本没传牵引，滑选时外圈纹丝不动）
        if !channelFanMovedOut, hypot(offset.width, offset.height) > 56 { channelFanMovedOut = true }
        let hit = DYFanScrub.hitIndex(offset: offset, angles: Self.channelFanAngles,
                                      radius: Self.channelFanRadius, inner: 56, maxDistance: 56)
        if let hit { channelFanPullBox.set(channelFanPull(hit, offset: offset)) }
        guard hit != channelFanHighlight else { return }
        if channelFanHighlight != hit { channelFanHighlight = hit } // 同值不写状态，滑选逐帧不整簇重绘
        if hit != nil { UISelectionFeedbackGenerator().selectionChanged() }
    }

    private func channelFanPull(_ index: Int, offset: CGSize) -> CGSize {
        let rad = Self.channelFanAngles[index] * Double.pi / 180
        let dx = offset.width - CGFloat(cos(rad)) * Self.channelFanRadius
        let dy = offset.height - CGFloat(-sin(rad)) * Self.channelFanRadius
        // 磁吸牵引 0.55 系数限幅 18：1:1 全量拖着外圈跑会抖、像卡住
        return CGSize(width: min(18, max(-18, dx * 0.55)), height: min(18, max(-18, dy * 0.55)))
    }

    private func channelFanScrubEnded(_ offset: CGSize) {
        let hit = DYFanScrub.hitIndex(offset: offset, angles: Self.channelFanAngles,
                                      radius: Self.channelFanRadius, inner: 56, maxDistance: 56)
        channelFanHighlight = nil
        if let hit {
            channelFanSelect(hit, burst: true) // 拖到外围松开释放触发
        } else if channelFanMovedOut {
            collapseChannelFan() // 滑出又滑回中心/空白松手：只回收
        }
        // 没滑出内圈就松手：保持展开，继续原展开点击点选
    }

    private var channelFanCluster: some View {
        ZStack {
            channelFanItem(title: "推荐", icon: "house.fill", index: 0)
            channelFanItem(title: "朋友", icon: "person.2.fill", index: 1)
            channelFanItem(title: "直播", icon: "dot.radiowaves.left.and.right", index: 2)
            channelFanItem(title: "搜索", icon: "magnifyingglass", index: 3)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ink)
                .frame(width: 62, height: 62).contentShape(Circle())
                .ddLiquidGlassCircle()
                .onTapGesture { channelFanMainTap() }
                .scaleEffect(channelFanExpanded ? 1.06 : 1)
                .animation(channelFanExpanded ? DYFanMotion.expand : DYFanMotion.collapse, value: channelFanExpanded)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(channelFanExpanded ? "轻点回收频道菜单" : "轻点搜索，按住不动展开再滑到外围松开选频道，直接拖动移动")
                .accessibilityAction { channelFanMainTap() }
                .accessibilityLabel(channelFanExpanded ? "收起频道菜单" : "搜索")
                .accessibilityIdentifier("douyin.home.search")
        }
        .frame(width: 340, height: 340)
        .modifier(DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey, diameter: 62,
                                          onTap: channelFanMainTap,
                                          onDragStart: { collapseChannelFan() },
                                          fanExpanded: channelFanExpanded,
                                          onFanScrubBegan: channelFanScrubBegan,
                                          onFanScrubChanged: channelFanScrubChanged,
                                          onFanScrubEnded: channelFanScrubEnded,
                                          onFanScrubCancelled: { collapseChannelFan() }))
        .frame(width: 62, height: 62)
    }

    private func channelFanItem(title: String, icon: String, index: Int) -> some View {
        Button { channelFanSelect(index, burst: false) } label: {
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(ink)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DDPalette.textPrimary)
            }
            .frame(width: 50, height: 50)
            .contentShape(Circle())
            .ddLiquidGlassFan(expanded: channelFanExpanded)
            .overlay {
                if channelFanHighlight == index {
                    Circle().stroke(DDPalette.accent, lineWidth: 3)
                }
            }
        }
        .buttonStyle(DYFanPressStyle())
        .modifier(DYFanItemModifier(expanded: channelFanExpanded, index: index,
                                    angle: Self.channelFanAngles[index],
                                    radius: Self.channelFanRadius, expandsLeft: true, expandsUp: true,
                                    total: 4, highlighted: channelFanHighlight == index,
                                    burstToken: channelFanBurstIndex == index ? channelFanBurstToken : 0))
        .modifier(DYFanPullReader(box: channelFanPullBox, active: channelFanHighlight == index))
        .accessibilityLabel(title)
        .accessibilityIdentifier("douyin.channelFan.\(index)")
    }

    private func item(_ title: String, symbol: String, selected: Bool, badge: Int = 0, index: Int = 0,
                      action: @escaping () -> Void) -> some View {
        // Equatable 隔离：未读数/频道等父级状态变化时，未变的项不重绘，
        // 胶囊不再整排图标文字跟着重算（偶现卡顿来源之一）。
        DYBottomBarItem(title: title, symbol: symbol, selected: selected, badge: badge,
                        index: index, shown: barShown, ink: ink, subInk: subInk,
                        danger: theme.status.danger.color(for: scheme), action: action)
            .equatable()
    }

}


/// 胶囊单项（Equatable）：字段不变不重绘，action 闭包不参与比较。
struct DYBottomBarItem: View, Equatable {
    let title: String
    let symbol: String
    let selected: Bool
    let badge: Int
    let index: Int
    let shown: Bool
    let ink: Color
    let subInk: Color
    let danger: Color
    let action: () -> Void
    static func == (a: Self, b: Self) -> Bool {
        a.title == b.title && a.symbol == b.symbol && a.selected == b.selected
            && a.badge == b.badge && a.index == b.index && a.shown == b.shown
            && a.ink == b.ink && a.subInk == b.subInk && a.danger == b.danger
    }
    var body: some View {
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
                                .background(Capsule().fill(danger))
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(title).font(.caption2.weight(selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? ink : subInk)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if selected { Capsule().fill(DDPalette.glassSelected).padding(.horizontal, 2) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(DYBottomBarItemReveal(index: index, shown: shown))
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
    /// 挂载容器的顶部安全区（含系统导航栏高度）：返回钮要抵消导航栏多出的那段，
    /// 落回消息页基准（安全区 + 3），否则互动视频打开页的返回钮比消息页低一截。
    var containerSafeTop: CGFloat = 0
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
                .foregroundStyle(DDPalette.textPrimary)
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
            .foregroundStyle(DDPalette.textPrimary)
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
                    .ddSystemGlassStatic(in: .capsule) // 清透白玻璃静态版：同扇形外圈配方，零采样不拖帧
                    .padding(.leading, DDBackButtonMetrics.leading)
                    // 容器原点在导航栏之下：offset 抵消 (容器安全区 - 窗口安全区)，
                    // 顶落到窗口安全区 + 3，与消息页返回钮同一高度
                    .offset(y: DDBackButtonMetrics.top(safeTop: DYDuoMetrics.windowSafeTop) - containerSafeTop)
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
                    .ddSystemGlassStatic(in: .capsule) // 清透白玻璃静态版：同扇形外圈配方，零采样不拖帧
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
    var showsSearch = true
    var onSearch: () -> Void = {}
    var onChannelFanSelect: (Int) -> Void = { _ in }
    var onSettings: () -> Void = {}
    let onImmersive: () -> Void
    @ViewBuilder let more: () -> More
    @ObservedObject private var bottomBarReveal = DYBottomBarReveal.shared
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .bottom) {
                // 第十四轮追加：底部边缘上滑唤出功能栏（清屏沉浸只有退出钮，不挂手势条）
                if !immersive {
                    DYBottomEdgeRevealArea(shown: bottomBarReveal.shown)
                }
                DYClassicBottomBar(tab: tab, channel: channel, unread: unread, immersive: immersive, onSelect: onSelect,
                                   showsSearch: showsSearch, onSearch: onSearch, onChannelFanSelect: onChannelFanSelect, onSettings: onSettings,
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
