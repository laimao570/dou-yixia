import SwiftUI
import UIKit

/// Declaration order is also the system vertical tab bar's order.
enum DYMainTab: String, CaseIterable, Hashable {
    /// 当前大页的持久化键（重启恢复要和代码状态一致）
    static let storageKey = "duoduomain_tab_v1"
    case mine = "我的", messages = "消息", home = "首页"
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

@available(iOS 27.1, *)
struct DYClassicBottomBar<More: View>: View {
    static var height: CGFloat { DYClassicBottomBarHeight }
    let tab: DYMainTab
    /// 当前频道（首页/朋友选中态）；消息/我的页传 nil 即可
    var channel: DYTab? = nil
    let unread: Int
    let immersive: Bool
    let onSelect: (DYMainTab) -> Void
    var onFriends: () -> Void = {}
    var onPublish: () -> Void = {}
    var onSearch: () -> Void = {}
    let onImmersive: () -> Void
    @ViewBuilder let more: () -> More
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private var overVideo: Bool { tab == .home }
    private var ink: Color { overVideo ? .white : Color.primary }
    private var subInk: Color { ink.opacity(0.62) }

    var body: some View {
        Group {
            if immersive {
                // 清屏沉浸：只留退出圆钮（播放时淡出），悬浮五项收起
                Button(action: onImmersive) {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(ink)
                        .frame(width: 62, height: 62).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .modifier(DYHiddenWhilePlaying(enabled: true))
                .accessibilityLabel("退出沉浸")
                .accessibilityIdentifier("douyin.immersive")
                .frame(maxWidth: .infinity)
            } else {
                // 第十二轮：与卡片主页图二同一悬浮功能区——液态玻璃胶囊五项 + 右侧搜索圆钮。
                // 原经典底栏「更多」菜单（静音/听书/连播/方向/设置等）改长按胶囊打开，功能不丢。
                HStack(spacing: 10) {
                    HStack(spacing: 0) {
                        item("首页", symbol: tab == .home && channel == .recommend ? "house.fill" : "house",
                             selected: tab == .home && channel == .recommend) { onSelect(.home) }
                        item("朋友", symbol: tab == .home && channel == .follow ? "person.2.fill" : "person.2",
                             selected: tab == .home && channel == .follow) { onFriends() }
                        publishButton
                        item("消息", symbol: tab == .messages ? "message.fill" : "message",
                             selected: tab == .messages, badge: unread) { onSelect(.messages) }
                        item("我的", symbol: tab == .mine ? "person.crop.circle.fill" : "person.crop.circle",
                             selected: tab == .mine) { onSelect(.mine) }
                    }
                    .padding(.horizontal, 4)
                    .frame(height: 62)
                    .glassEffect(.regular.interactive(), in: .capsule)
                    .contextMenu { more() }
                    .accessibilityIdentifier("douyin.more")
                    if tab != .messages {
                        Button(action: onSearch) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(ink)
                                .frame(width: 62, height: 62).contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .circle)
                        .accessibilityLabel("搜索")
                        .accessibilityIdentifier("douyin.home.search")
                        .transition(.scale.combined(with: .opacity))
                    }
                }
                .frame(maxWidth: 600)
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

    private func item(_ title: String, symbol: String, selected: Bool, badge: Int = 0,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: selected ? .semibold : .regular))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 99 ? "99+" : "\(badge)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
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
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 抖音式发布钮（与卡片主页同款红青错位方块），打开抖音网页版发布
    private var publishButton: some View {
        Button(action: onPublish) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(red: 0.10, green: 0.80, blue: 0.85))
                    .frame(width: 38, height: 27).offset(x: -4)
                RoundedRectangle(cornerRadius: 9)
                    .fill(Color(red: 0.95, green: 0.18, blue: 0.35))
                    .frame(width: 38, height: 27).offset(x: 4)
                RoundedRectangle(cornerRadius: 9)
                    .fill(ink).frame(width: 38, height: 27)
                Image(systemName: "plus")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(overVideo ? Color.black : Color(uiColor: .systemBackground))
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("发布")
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
                .foregroundStyle(.white)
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
            .foregroundStyle(.white)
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
                    .environment(\.colorScheme, .dark)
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
                .font(.system(size: symbolSize, weight: .heavy)).foregroundStyle(.white) }
        }
        .frame(width: diameter, height: diameter)
        .overlay(Circle().stroke(.black.opacity(0.35), lineWidth: 0.5))
        // Flatten the solid badge before the native toolbar applies its glass
        // foreground treatment. The red fill must remain opaque over video.
        .drawingGroup()
        .overlay {
            if busy { ProgressView().controlSize(.mini).tint(.white) }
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
    var onFriends: () -> Void = {}
    var onPublish: () -> Void = {}
    var onSearch: () -> Void = {}
    let onImmersive: () -> Void
    @ViewBuilder let more: () -> More
    var body: some View {
        GeometryReader { g in
            DYClassicBottomBar(tab: tab, channel: channel, unread: unread, immersive: immersive, onSelect: onSelect,
                               onFriends: onFriends, onPublish: onPublish, onSearch: onSearch,
                               onImmersive: onImmersive, more: more)
                .padding(.leading, g.safeAreaInsets.leading)
                .frame(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing)
                .offset(x: -g.safeAreaInsets.leading)
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(height: DYClassicBottomBarHeight)
        .ignoresSafeArea(.container, edges: .bottom)
    }
}
