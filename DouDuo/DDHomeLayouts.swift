import SwiftUI

/// 首页界面排列（设置 → 界面模式）：主体始终是抖音（顶栏页签 + 四项底栏），
/// 三种布局只换主页刷视频区域的排列方式。
/// 与播放页内部 chrome（DDChromeMode）解耦：点开视频后仍是原有全屏播放
/// （DYListPlayer / 沉浸页），功能不丢。
enum DDHomeLayout: String, CaseIterable, Identifiable {
    case douyin, bilibili, youtube
    static let key = "douduo_home_layout_v1"
    /// 第十四轮追加：设置 → 界面模式开关。打开（默认）= 允许模式切换，各界面左上角
    /// 显示模式切换按钮；关闭 = 左上角不显示，并固定抖音模式（设置里关时切回抖音，
    /// 避免停在哔哩哔哩/YouTube 又没有返回入口）。设置页本身不再能直接切换模式。
    static let switchEnabledKey = "douduo_layout_switch_enabled_v1"
    /// 点直播卡跳沉浸页直播频道时发的通知（userInfo["channel"] = follow/live/recommend）
    static let channelNotification = Notification.Name("douduo.homeLayout.channel")
    var id: String { rawValue }
    var title: String {
        switch self {
        case .douyin: "抖音"
        case .bilibili: "哔哩哔哩"
        case .youtube: "YouTube"
        }
    }
    var subtitle: String {
        switch self {
        case .douyin: "全屏沉浸"
        case .bilibili: "双列卡片"
        case .youtube: "单列大卡片"
        }
    }
    var symbol: String {
        switch self {
        case .douyin: "play.rectangle.fill"
        case .bilibili: "rectangle.grid.2x2.fill"
        case .youtube: "play.rectangle.on.rectangle.fill"
        }
    }
    var accent: Color {
        switch self {
        case .douyin: Color(red: 0.95, green: 0.18, blue: 0.35)
        case .bilibili: Color(red: 0.98, green: 0.45, blue: 0.60)
        case .youtube: Color(red: 1.0, green: 0.0, blue: 0.0)
        }
    }
    /// 第十四轮追加：每次冷启动默认抖音，不记上次模式。本次运行内仍可从左上角
    /// 模式菜单（设置开关打开时）切换到哔哩哔哩或 YouTube；下次打开 App 时在根视图构建前重置回抖音。
    /// 旧版“一次性切到 YouTube”的迁移标记与待提示状态一并清掉，避免再弹旧提示。
    static func resetForLaunch(_ d: UserDefaults = .standard) {
        d.set(douyin.rawValue, forKey: key)
        d.removeObject(forKey: "douduo_home_layout_youtube_applied")
        d.removeObject(forKey: "douduo_home_layout_notice")
    }
    static func openChannel(_ channel: String, itemID: String? = nil) {
        var info: [String: Any] = ["channel": channel]
        if let itemID { info["itemID"] = itemID }
        NotificationCenter.default.post(name: channelNotification, object: nil, userInfo: info)
    }
}


/// 第十三轮：界面模式切换入口——主界面圆形液态玻璃按钮（当前模式图标），
/// 点开大圆角玻璃下拉菜单（标题「界面模式」+ 三行图标/名称，选中打勾），
/// 点选即切换并收起。第十四轮追加：设置 → 界面模式改成开关（默认打开），
/// 关闭后本按钮在所有界面都不显示、固定抖音模式；设置页不再能直接切换。
/// 第十四轮修正：按钮统一左上角（卡片主页/沉浸页/经典/简洁极简同一位置）；从卡片主页点进沉浸页时
/// 菜单里多一项「返回」，替代沉浸页左侧独立返回圆钮，点返回退出沉浸回主页。
struct DDLayoutModeButton: View {
    /// 非 nil 时菜单底部显示「返回」行（沉浸页需要返回主页时传入）
    var onBack: (() -> Void)? = nil
    var backTitle: String = "返回"
    @AppStorage(DDHomeLayout.key) private var raw = DDHomeLayout.douyin.rawValue
    @AppStorage(DDHomeLayout.switchEnabledKey) private var switchEnabled = true
    @State private var open = false
    private var current: DDHomeLayout { DDHomeLayout(rawValue: raw) ?? .douyin }

    var body: some View {
        // 开关关闭：左上角不显示（此时已固定抖音，不需要返回入口）
        if switchEnabled {
            Button { open = true } label: {
                Image(systemName: current.symbol)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(current.accent)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel("界面模式，当前\(current.title)")
            .accessibilityIdentifier("douyin.layoutMode")
            .popover(isPresented: $open, arrowEdge: .top) {
                menu.presentationCompactAdaptation(.popover)
            }
        }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("界面模式")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 6)
            ForEach(DDHomeLayout.allCases) { m in
                Button {
                    raw = m.rawValue
                    open = false
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: m.symbol)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(m.accent)
                            .frame(width: 28)
                        Text(m.title).font(.title3)
                        Spacer()
                        if m == current {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 54)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.title)
                .accessibilityAddTraits(m == current ? .isSelected : [])
            }
            if let onBack {
                Divider().padding(.horizontal, 18).padding(.vertical, 4)
                Button {
                    open = false
                    onBack()
                } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 20, weight: .semibold))
                            .frame(width: 28)
                        Text(backTitle).font(.title3)
                        Spacer()
                    }
                    .padding(.horizontal, 18)
                    .frame(height: 54)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(backTitle)
                .accessibilityIdentifier("douyin.layout.backHome")
            }
        }
        .padding(.bottom, 10)
        .frame(width: 300)
    }
}

/// 第十四轮追加：「发现」板块（微信发现页排列）：浅灰底、标题居中、白底圆角行
/// （彩色图标 + 名称 + 右箭头）。「朋友流」（关注流）与「直播流」并入这里，点行进各自原有内容，
/// 底栏点「发现」回本页。三种界面模式共用同一页。
struct DYDiscoverScreen: View {
    let onFriends: () -> Void
    let onLive: () -> Void
    var bottomInset: CGFloat = 100

    var body: some View {
        VStack(spacing: 0) {
            Text("发现")
                .font(.headline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
                .padding(.bottom, 18)
            VStack(spacing: 14) {
                row("朋友流", symbol: "person.2.fill",
                    colors: [Color(red: 0.35, green: 0.65, blue: 1.0), Color(red: 0.55, green: 0.45, blue: 1.0)],
                    id: "douyin.discover.friends", action: onFriends)
                row("直播流", symbol: "dot.radiowaves.left.and.right",
                    colors: [Color(red: 1.0, green: 0.35, blue: 0.45), Color(red: 1.0, green: 0.55, blue: 0.35)],
                    id: "douyin.discover.live", action: onLive)
            }
            .padding(.horizontal, 16)
            Spacer()
        }
        .padding(.bottom, bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .foregroundStyle(.primary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.discover")
    }

    private func row(_ title: String, symbol: String, colors: [Color], id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                Text(title).font(.body.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(height: 64)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(uiColor: .secondarySystemGroupedBackground)))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// 频道：关注 / 推荐 / 直播。第十四轮追加：顶栏除左上角界面模式按钮外全部去掉，
/// 主页默认推荐；朋友（关注）与直播并入底栏「发现」板块，共用同一份频道状态。
private enum DDHomeChannel: String, CaseIterable {
    case follow, recommend, live
    var title: String {
        switch self {
        case .follow: "关注"
        case .recommend: "推荐"
        case .live: "直播"
        }
    }
}

/// 非抖音两种排列的首页：抖音框架（顶栏页签 + 四项底栏）+ 中间卡片排列。
/// 三个频道共用同一套排列，只换数据来源：推荐=DYFeedModel，
/// 关注=DYPagedModelHolder 的关注流，直播=DYLiveModel 的直播间转卡片。
/// 点视频卡直接进抖音沉浸页本体并定位该条（与抖音布局像素级同一播放页），返回主页滚动位置保留；点直播卡进沉浸页直播频道。
struct DDLayoutHomeView: View {
    let bridge: DouyinBridge
    @ObservedObject var feed: DYFeedModel
    let layout: DDHomeLayout
    /// 跳沉浸页（抖音式全屏播放），参数是频道：recommend / follow / live
    let onImmersive: (String, String?) -> Void

    @State private var channel: DDHomeChannel = .recommend
    /// 关注流 / 直播列表留在视图上：切频道不丢已加载数据，切回来不重拉第一页
    @StateObject private var followHolder = DYPagedModelHolder()
    @StateObject private var liveModel = DYLiveModel()
    @State private var lastPlayedID: String?
    @State private var searchSession: DYSearchSession?
    @State private var searchIsSplit = false
    /// 底栏主 tab：消息 / 我的直接在主框架内切换（像抖音 tab），不弹 sheet 跳转；
    /// 第一次切过去后常驻隐藏，状态保留，切回来不重建。
    @State private var mainTab: DYMainTab = .home
    /// 发现板块内当前打开的内容（朋友=关注 / 直播）；nil = 发现页列表。底栏点「发现」回列表
    @State private var discoverDetail: DDHomeChannel?
    /// 第十三轮追加：消息页聊天打开时隐藏下方悬浮功能区，回复输入框不被挡
    @State private var messagesChatOpen = false
    private var hidesBottomBar: Bool { mainTab == .messages && messagesChatOpen }
    @State private var visitedTabs: Set<DYMainTab> = [.home]
    @State private var authorTarget: DYAweme.Author?
    @ObservedObject private var messageCache = DYMessageCache.shared
    @State private var web: DYWebTarget?
    @State private var refreshing = false
    /// 自动加载更多节流：上次尝试时间 + 已停自动加载的频道（零增长/失败后停，手动重试恢复）
    @State private var lastLoadMoreAt = Date.distantPast
    @State private var stalledChannels: Set<DDHomeChannel> = []
    @State private var contentWidth: CGFloat = 390

    private var bg: Color { Color(uiColor: .systemBackground) }
    private var fg: Color { .primary }
    private var subFg: Color { .secondary }

    /// 当前频道要展示的卡片（直播间已转成带 live 的 DYAweme）
    private var displayItems: [DYAweme] {
        switch channel {
        case .recommend: feed.items
        case .follow: followHolder.model(bridge).items
        case .live: liveModel.rooms.map(\.asCardAweme)
        }
    }

    private var channelLoading: Bool {
        switch channel {
        case .recommend: feed.loading
        case .follow: followHolder.model(bridge).loading
        case .live: liveModel.loading
        }
    }

    private var channelError: String? {
        switch channel {
        case .recommend: feed.error
        case .follow: followHolder.model(bridge).error
        case .live: liveModel.error
        }
    }

    /// Telegram 式悬浮底栏占高：胶囊 62 + 离底 22，内容底部留白按这个算
    static let floatingBarClearance: CGFloat = 100

    var body: some View {
        ZStack(alignment: .bottom) {
            ZStack {
                VStack(spacing: 0) {
                    topBar
                    content
                }
                .opacity(mainTab == .home || (mainTab == .discover && discoverDetail != nil) ? 1 : 0)
                .allowsHitTesting(mainTab == .home || (mainTab == .discover && discoverDetail != nil))
                .accessibilityHidden(!(mainTab == .home || (mainTab == .discover && discoverDetail != nil)))
                if mainTab == .discover && discoverDetail == nil {
                    DYDiscoverScreen(onFriends: { openDiscover(.follow) },
                                     onLive: { openDiscover(.live) },
                                     bottomInset: Self.floatingBarClearance)
                }
                if visitedTabs.contains(.messages) {
                    DYMessagesScreen(bridge: bridge,
                                     onMine: { selectMainTab(.mine) },
                                     onWeb: { u in web = DYWebTarget(url: u) },
                                     bottomContentInset: Self.floatingBarClearance,
                                     onChatOpenChange: { messagesChatOpen = $0 })
                        .opacity(mainTab == .messages ? 1 : 0)
                        .allowsHitTesting(mainTab == .messages)
                        .accessibilityHidden(mainTab != .messages)
                }
                if visitedTabs.contains(.mine) {
                    DYMineScreen(bridge: bridge,
                                 onLogin: { Task { await feed.loadMore(bridge) } },
                                 onAuthor: { authorTarget = $0.author },
                                 onMessages: { selectMainTab(.messages) })
                        .padding(.bottom, Self.floatingBarClearance - 22)
                        .environment(\.dyMineVisible, mainTab == .mine)
                        .opacity(mainTab == .mine ? 1 : 0)
                        .allowsHitTesting(mainTab == .mine)
                        .accessibilityHidden(mainTab != .mine)
                }
            }
            // 第十四轮追加：功能栏默认隐藏，底部边缘上滑唤出；聊天打开时整栏（含手势条）不挂
            if !hidesBottomBar {
                DYBottomEdgeRevealArea(shown: DYBottomBarReveal.shared.shown)
                bottomBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.22), value: hidesBottomBar)
        .onChange(of: hidesBottomBar) { _, hidden in
            if hidden { DYBottomBarReveal.shared.hide() }
        }
        // 内容铺到屏幕底边，悬浮玻璃栏盖在内容上（Telegram 同款）；顶部安全区不动
        .ignoresSafeArea(.container, edges: .bottom)
        // 第十五轮追加：底部 120pt 内上滑同时识别兜底唤出（聊天打开时不唤出）
        .modifier(DYBottomRevealSwipe(enabled: !hidesBottomBar))
        .onChange(of: mainTab) { old, selected in
            // 发现页列表/消息/我的盖住时暂停；发现里的朋友/直播是卡片内容本身，不额外暂停
            if selected == .messages || selected == .mine || (selected == .discover && discoverDetail == nil) {
                DDPlayback.shared.pauseAll(reason: .cover)
            } else if old != .home { DDPlayback.shared.releaseCover() }
        }
        .background(bg.ignoresSafeArea())
        .foregroundStyle(fg)
        .overlay {
            if let t = feed.toast {
                Text(t).font(.footnote.weight(.medium)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(.black.opacity(0.62)))
                    .allowsHitTesting(false)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
        .task {
            if feed.items.isEmpty {
                _ = feed.restoreForLaunch()
            }
            // 卡片一屏多张：首批补到 18 条，别只给沉浸页的 6 条
            if feed.items.count < 18 {
                await feed.loadMore(bridge, want: 18 - feed.items.count)
            }
            prefetchCovers()
        }
        .modifier(DYSearchPresentation(bridge: bridge, session: $searchSession, isSplit: $searchIsSplit))
        .sheet(item: $authorTarget) { author in
            NavigationStack { DYAuthorScreen(bridge: bridge, author: author, onWeb: { u in web = DYWebTarget(url: u) }) }
        }
        .fullScreenCover(item: $web) { target in DouyinWebScreen(start: target.url) }
    }

    // MARK: 频道切换 / 数据

    private func selectChannel(_ c: DDHomeChannel) {
        if c == channel {
            // 再点当前频道 = 刷新（抖音同款手势）
            Task { await refresh() }
            return
        }
        channel = c
        ensureLoaded(c)
    }

    /// 切到某频道时若还没数据就拉第一页；已有数据直接展示，不重拉。
    /// 之前失败过（error 在、列表空）也重试：登录后切回来能自己恢复。
    private func ensureLoaded(_ c: DDHomeChannel) {
        switch c {
        case .recommend:
            if feed.items.count < 18, !feed.loading {
                Task { await feed.loadMore(bridge, want: 18 - feed.items.count); prefetchCovers() }
            }
        case .follow:
            let m = followHolder.model(bridge)
            if m.items.isEmpty, !m.loading {
                // refresh 而非 loadMore：失败后 hasMore 已关，loadMore 不会再拉
                Task { await m.refresh() }
            }
        case .live:
            if liveModel.rooms.isEmpty, !liveModel.loading {
                Task { await liveModel.load(bridge) }
            }
        }
    }

    private func refresh() async {
        stalledChannels.remove(channel)
        switch channel {
        case .recommend:
            guard !refreshing, !feed.offlinePlayback else { return }
            refreshing = true
            defer { refreshing = false }
            guard let replacement = try? await feed.prepareRefresh(bridge),
                  !replacement.items.isEmpty else { return }
            feed.replaceRecommendations(with: replacement)
            await feed.loadMore(bridge, want: 12)
            prefetchCovers()
        case .follow:
            await followHolder.model(bridge).refresh()
        case .live:
            await liveModel.load(bridge, reset: true)
        }
    }

    /// 滚到接近底部时触发（卡片 onAppear 调用）：节流 1.5 秒、加载中不重入、
    /// 本次零增长（到底/全重复/失败）就停自动加载，底部出现重试按钮，不无限打接口。
    private func loadMoreCurrent(force: Bool = false) async {
        let c = channel
        guard !channelLoading else { return }
        if !force {
            guard !stalledChannels.contains(c),
                  Date().timeIntervalSince(lastLoadMoreAt) > 1.5 else { return }
        }
        lastLoadMoreAt = Date()
        let before = displayItems.count
        switch c {
        case .recommend:
            await feed.loadMore(bridge, want: 18)
        case .follow:
            let m = followHolder.model(bridge)
            if force, !m.hasMore, m.error != nil { m.hasMore = true }
            _ = await m.loadMore()
        case .live:
            await liveModel.load(bridge)
        }
        if displayItems.count > before {
            stalledChannels.remove(c)
            prefetchCovers()
        } else if !channelLoading {
            stalledChannels.insert(c)
        }
    }

    /// 卡片滑到倒数第 4 张就提前拉下一批，滚到底时已经备好
    private func cardAppeared(index: Int) {
        guard index >= displayItems.count - 4 else { return }
        Task { await loadMoreCurrent() }
    }

    /// 预取当前频道尾部卡片封面（降采样管线），滚到时直接上图不黑块等待
    private func prefetchCovers() {
        let urls = displayItems.suffix(18).compactMap { $0.coverURLs.first }
        Task.detached(priority: .utility) {
            for u in urls { _ = await ImageCache.shared.loadThumb(u, maxPixel: 720) }
        }
    }

    private func retry() {
        Task {
            switch channel {
            case .recommend: await feed.loadMore(bridge)
            case .follow: await followHolder.model(bridge).refresh()
            case .live: await liveModel.load(bridge, reset: true)
            }
        }
    }

    private func open(_ item: DYAweme) {
        DDRecommendRanker.shared.recordClick(item)
        if item.live != nil {
            onImmersive("live", nil)
            return
        }
        // 第十轮：不再走单独的列表播放器（第九轮外层叠 chrome 看不出统一），
        // 直接进抖音沉浸页本体并定位到这条，返回时主页常驻底层、滚动位置不丢。
        lastPlayedID = item.id
        onImmersive(channel.rawValue, item.id)
    }

    // MARK: 顶栏（第十四轮追加：除左上角界面模式按钮不动，其他全部去掉；
    // 主页默认为推荐，朋友/直播在底栏「发现」板块内）

    private var topBar: some View {
        DDLayoutModeButton()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background(bg)
    }

    /// 发现页点行：进朋友（关注）/ 直播原有内容，底栏「发现」保持高亮、点它回发现页
    private func openDiscover(_ c: DDHomeChannel) {
        DYBottomBarReveal.shared.hide()
        discoverDetail = c
        if channel != c { channel = c }
        ensureLoaded(c)
    }

    // MARK: 内容

    @ViewBuilder
    private var content: some View {
        if displayItems.isEmpty {
            VStack(spacing: 12) {
                if channelLoading {
                    ProgressView().tint(fg)
                    Text(loadingText).font(.footnote).foregroundStyle(subFg)
                } else {
                    Text(channelError ?? emptyText).font(.footnote).foregroundStyle(subFg)
                        .multilineTextAlignment(.center).padding(.horizontal, 32)
                    Button("重试") { retry() }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(layout.accent)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    layoutContent
                    loadMoreSentinel
                }
                // 每频道一份滚动位置：切频道从头看，切回来数据还在
                .id(channel)
                .refreshable { await refresh() }
                .onChange(of: lastPlayedID) { _, id in
                    if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
            }
        }
    }

    private var loadingText: String {
        switch channel {
        case .recommend: "正在刷推荐…"
        case .follow: "加载关注…"
        case .live: "加载直播…"
        }
    }

    private var emptyText: String {
        switch channel {
        case .recommend: "暂时没有推荐"
        case .follow: "关注的人还没有新作品"
        case .live: "暂时没有直播"
        }
    }

    @ViewBuilder
    private var layoutContent: some View {
        switch layout {
        case .youtube: youtubeList
        case .bilibili: bilibiliGrid
        case .douyin: youtubeList // 不会走到：抖音布局走沉浸页
        }
    }

    private var loadMoreSentinel: some View {
        VStack(spacing: 8) {
            if channelLoading {
                ProgressView().tint(subFg)
                Text("加载中…").font(.footnote).foregroundStyle(subFg)
            } else if stalledChannels.contains(channel) {
                Text(channel == .recommend ? "暂时没刷到更多" : "没有更多了")
                    .font(.footnote).foregroundStyle(subFg)
                Button("再试一次") { Task { await loadMoreCurrent(force: true) } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(layout.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    // MARK: YouTube 单列大卡

    private var youtubeList: some View {
        LazyVStack(spacing: 22) {
            ForEach(Array(displayItems.enumerated()), id: \.element.id) { index, item in
                DDYouTubeCard(item: item, fg: fg, subFg: subFg) { open(item) }
                    .id(item.id)
                    .onAppear { cardAppeared(index: index) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, Self.floatingBarClearance)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
    }

    // MARK: 哔哩哔哩双列

    private var bilibiliGrid: some View {
        let columns = contentWidth > 900 ? 4 : (contentWidth > 640 ? 3 : 2)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 18) {
            ForEach(Array(displayItems.enumerated()), id: \.element.id) { index, item in
                DDBilibiliCard(item: item, fg: fg, subFg: subFg, accent: layout.accent) { open(item) }
                    .id(item.id)
                    .onAppear { cardAppeared(index: index) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, Self.floatingBarClearance)
    }

    // MARK: 底栏（Telegram 式悬浮功能区：液态玻璃胶囊四项 + 右侧独立圆形搜索钮）

    private var bottomBar: some View {
        // 第十四轮追加：胶囊默认隐藏（底部边缘上滑唤出），搜索圆钮一直保留
        let barShown = DYBottomBarReveal.shared.shown
        return HStack(spacing: 10) {
            HStack(spacing: 0) {
                // 第十四轮追加：底栏统一 首页/消息/发现/我的；点选后胶囊自动隐藏
                bottomTab("首页", symbol: mainTab == .home ? "house.fill" : "house",
                          selected: mainTab == .home, index: 0) {
                    DYBottomBarReveal.shared.hide()
                    if mainTab == .home { selectChannel(.recommend) } else { selectMainTab(.home) }
                }
                bottomTab("消息", symbol: mainTab == .messages ? "message.fill" : "message",
                          selected: mainTab == .messages, badge: messageBadge, index: 1) {
                    DYBottomBarReveal.shared.hide(); selectMainTab(.messages)
                }
                bottomTab("发现", symbol: mainTab == .discover ? "safari.fill" : "safari",
                          selected: mainTab == .discover, index: 2) {
                    DYBottomBarReveal.shared.hide()
                    // 在朋友/直播内容里点发现 = 回发现页列表
                    if mainTab == .discover { discoverDetail = nil } else { selectMainTab(.discover) }
                }
                bottomTab("我的", symbol: mainTab == .mine ? "person.crop.circle.fill" : "person.crop.circle",
                          selected: mainTab == .mine, index: 3) {
                    DYBottomBarReveal.shared.hide(); selectMainTab(.mine)
                }
            }
            .padding(.horizontal, 4)
            .frame(height: 62)
            .glassEffect(.regular.interactive(), in: .capsule)
            .modifier(DYBottomBarCapsuleReveal(shown: barShown))
            // 消息页有自己的悬浮功能区搜索圆钮，这里不重复放
            if mainTab != .messages {
                // 第十四轮追加：主页搜索圆钮长按可拖动，位置记住（与经典底栏共用一份）
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: 62, height: 62)
                    .contentShape(Circle())
                    .glassEffect(.regular.interactive(), in: .circle)
                    .modifier(DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey, diameter: 62) {
                        DYBottomBarReveal.shared.hide()
                        DYSearchSession.transition { searchSession = DYSearchSession() }
                    })
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("长按可拖动到任意位置")
                    .accessibilityAction {
                        DYBottomBarReveal.shared.hide()
                        DYSearchSession.transition { searchSession = DYSearchSession() }
                    }
                    .accessibilityLabel("搜索")
                    .accessibilityIdentifier("douyin.home.search")
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: 600)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.22), value: mainTab)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.bottomBar")
    }

    /// 消息红点与沉浸页同口径：互动通知未读 + 私信会话未读（免打扰不进）
    private var messageBadge: Int {
        (messageCache.lastNoticeBadge ?? 0) + messageCache.conversationUnread
    }

    private func selectMainTab(_ tab: DYMainTab) {
        DYBottomBarReveal.shared.hide()
        visitedTabs.insert(tab)
        if tab == .home {
            // 主页默认为推荐：从发现的朋友/直播或消息/我的回来都落推荐
            discoverDetail = nil
            if channel != .recommend { channel = .recommend; ensureLoaded(.recommend) }
        }
        mainTab = tab
    }

    private func bottomTab(_ title: String, symbol: String, selected: Bool, badge: Int = 0, index: Int = 0,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 20, weight: selected ? .semibold : .regular))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text(badge > 99 ? "99+" : "\(badge)")
                                .font(.system(size: 10, weight: .bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4).frame(minWidth: 16, minHeight: 16)
                                .background(Capsule().fill(.red))
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(title).font(.caption2.weight(selected ? .semibold : .regular))
            }
            .foregroundStyle(selected ? fg : subFg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background {
                if selected {
                    Capsule().fill(fg.opacity(0.12))
                        .padding(.horizontal, 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(DYBottomBarItemReveal(index: index, shown: DYBottomBarReveal.shared.shown))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}

// MARK: - 直播间转卡片

private extension DYLiveRoom {
    /// 直播间套上 DYAweme 外壳，复用同一套卡片排列；点开走 onImmersive("live", nil)，
    /// 不进列表播放器，所以 play 为 nil、统计全 0（在看人数走 live.viewers）。
    var asCardAweme: DYAweme {
        DYAweme(
            id: "live:" + id,
            desc: title,
            width: portrait ? 720 : 1280,
            height: portrait ? 1280 : 720,
            duration: 0,
            play: nil,
            cover: cover,
            images: [],
            author: .init(name: owner, avatar: avatar, secUid: ownerSec),
            stats: .init(digg: 0, comment: 0, collect: 0, share: 0),
            music: "",
            userDigged: nil,
            isCollect: nil,
            live: .init(roomID: id, webRid: webRid, title: title, owner: owner,
                        avatar: avatar, cover: cover, viewers: viewers,
                        hls: hls, flv: flv ?? [:], portrait: portrait, def: def,
                        ownerSec: ownerSec, ownerUID: ownerUID, ownerFollow: ownerFollow)
        )
    }
}

// MARK: - 卡片（封面/头像全部走降采样缓存管线，不原图全尺寸解码）

private extension DYAweme {
    /// 卡片封面候选（按优先序）：动态/横版备用封面 → 原比例封面 → 图文首图 → 直播封面 → 作者头像。
    /// origin_cover 是首帧，有些视频首帧纯黑，只用它就会黑块；多级回退 + 黑图检测见 DDLayoutCover。
    var coverURLs: [URL] {
        var seen = Set<String>()
        return [coverAlt, cover, images.first, live?.cover, author.avatar]
            .compactMap { $0 }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .compactMap(URL.init(string:))
    }
    var cardTitle: String {
        let t = desc.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        if let live { return live.title }
        return "无标题"
    }
    var liveViewersText: String? {
        guard let v = live?.viewers, !v.isEmpty else { return nil }
        return v
    }
    var playCountText: String {
        if let v = liveViewersText { return "\(v)人在看" }
        if let play = stats.play, play > 0 { return "\(DYFormat.count(play))次观看" }
        return "\(DYFormat.count(stats.digg))赞"
    }
}

private struct DDLayoutCover: View {
    let item: DYAweme
    let maxPixel: Int
    let aspect: CGFloat
    @State private var uiImage: UIImage?
    @State private var failedAll = false

    var body: some View {
        // 定高底板：宽高比由 Color.clear 决定，封面只做 overlay 裁切填充。
        // 视频封面与图文首图原始比例不同，若让图片参与定高，同列卡片会一高一低。
        Color.clear
            .frame(maxWidth: .infinity)
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                ZStack {
                    // 占位不用近黑灰：渐变底 + 播放图标，加载中/失败都不出现纯黑块
                    LinearGradient(colors: [Color(red: 0.16, green: 0.18, blue: 0.26),
                                            Color(red: 0.30, green: 0.20, blue: 0.34)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let uiImage {
                        Image(uiImage: uiImage).resizable().scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 34)).foregroundStyle(.white.opacity(0.85))
                            if failedAll {
                                Text(item.author.name).font(.caption).foregroundStyle(.white.opacity(0.75))
                                    .lineLimit(1).padding(.horizontal, 10)
                            }
                        }
                    }
                }
            }
            .clipped()
            .task(id: item.id) { await load() }
    }

    /// 依次试候选封面：加载失败或整图近黑（首帧黑图）就换下一张；
    /// 最后一张（多为作者头像）即使偏暗也用，不再回退到纯黑占位。
    private func load() async {
        let urls = item.coverURLs
        guard !urls.isEmpty else { failedAll = true; return }
        if let hit = urls.lazy.compactMap({ ImageCache.shared.memoryThumb($0, maxPixel: maxPixel) }).first,
           !Self.isNearBlack(hit) {
            uiImage = hit
            return
        }
        for (i, url) in urls.enumerated() {
            if Task.isCancelled { return }
            guard let img = await ImageCache.shared.loadThumb(url, maxPixel: maxPixel) else { continue }
            if i < urls.count - 1, Self.isNearBlack(img) { continue }
            uiImage = img
            return
        }
        failedAll = true
    }

    /// 近黑判定结果按图缓存：卡片滚动回收重建时不再每行重画 1×1 取亮度
    @MainActor private static var nearBlackCache: [ObjectIdentifier: Bool] = [:]

    /// 1×1 缩放取平均亮度：近黑判定（黑首帧封面）
    @MainActor private static func isNearBlack(_ img: UIImage) -> Bool {
        let key = ObjectIdentifier(img)
        if let hit = nearBlackCache[key] { return hit }
        let result = computeNearBlack(img)
        if nearBlackCache.count > 512 { nearBlackCache.removeAll() }
        nearBlackCache[key] = result
        return result
    }

    private static func computeNearBlack(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage else { return false }
        var px: [UInt8] = [0, 0, 0, 0]
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Int(px[0]) + Int(px[1]) + Int(px[2])) < 36
    }
}

private struct DDLayoutAvatar: View {
    let url: String?
    var size: CGFloat = 36
    var body: some View {
        CachedAsyncImage(url: url.flatMap(URL.init(string:)), thumbnailMaxPixel: 144) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(.secondary)
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

private struct DDDurationBadge: View {
    let item: DYAweme
    var body: some View {
        if item.live != nil {
            Text("直播中").font(.caption2.weight(.bold)).foregroundStyle(.white)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.red))
        } else if item.duration > 0 {
            Text(DYFormat.clock(item.duration)).font(.caption2.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 5).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(.black.opacity(0.75)))
        }
    }
}

/// YouTube：16:9 大封面 + 头像/标题/频道·播放量·时间
private struct DDYouTubeCard: View {
    let item: DYAweme
    let fg: Color
    let subFg: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                DDLayoutCover(item: item, maxPixel: 1080, aspect: 16 / 9)
                    .clipShape(.rect(cornerRadius: 12))
                    .overlay(alignment: .bottomTrailing) { DDDurationBadge(item: item).padding(8) }
                HStack(alignment: .top, spacing: 10) {
                    DDLayoutAvatar(url: item.author.avatar)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.cardTitle).font(.body.weight(.semibold)).foregroundStyle(fg)
                            .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                        Text(metaText).font(.footnote).foregroundStyle(subFg).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
    private var metaText: String {
        var parts = [item.author.name, item.playCountText]
        if let t = item.publicationText() { parts.append(t) }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// 哔哩哔哩：双列 16:9 封面 + 标题两行 + 头像昵称/播放量
private struct DDBilibiliCard: View {
    let item: DYAweme
    let fg: Color
    let subFg: Color
    let accent: Color
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                DDLayoutCover(item: item, maxPixel: 600, aspect: 16 / 9)
                    .clipShape(.rect(cornerRadius: 8))
                    .overlay(alignment: .bottomLeading) {
                        HStack(spacing: 3) {
                            Image(systemName: item.live != nil ? "person.2.fill" : "play.fill").font(.caption2)
                            Text(item.liveViewersText ?? DYFormat.count(item.stats.play ?? item.stats.digg))
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white).padding(6)
                        .shadow(color: .black.opacity(0.6), radius: 3)
                    }
                    .overlay(alignment: .bottomTrailing) { DDDurationBadge(item: item).padding(6) }
                Text(item.cardTitle).font(.subheadline).foregroundStyle(fg)
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 5) {
                    DDLayoutAvatar(url: item.author.avatar, size: 18)
                    Text(item.author.name).font(.caption).foregroundStyle(subFg).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "heart").font(.caption2).foregroundStyle(accent)
                    Text(DYFormat.count(item.stats.digg)).font(.caption).foregroundStyle(subFg)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

