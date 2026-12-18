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
        case .douyin: "Netflix"
        case .bilibili: "Bilibili"
        case .youtube: "YouTube"
        }
    }
    var subtitle: String {
        switch self {
        case .douyin: "每日推荐"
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
        case .douyin: DDPalette.accent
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
            .ddLiquidGlassCircle()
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
                .foregroundStyle(DDPalette.textSecondary)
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
/// （彩色图标 + 名称 + 右箭头）。「朋友」（关注）与「直播」并入这里，点行进各自原有内容，
/// 底栏点「发现」回本页。三种界面模式共用同一页。
struct DYDiscoverScreen: View {
    let onFriends: () -> Void
    let onLive: () -> Void
    var bottomInset: CGFloat = 100

    var body: some View {
        VStack(spacing: 0) {
            Text("发现")
                .font(.headline.weight(.semibold))
                .foregroundStyle(DDPalette.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.top, 14)
                .padding(.bottom, 18)
            VStack(spacing: 14) {
                row("朋友", symbol: "person.2.fill",
                    colors: [Color(red: 0.35, green: 0.65, blue: 1.0), Color(red: 0.55, green: 0.45, blue: 1.0)],
                    id: "douyin.discover.friends", action: onFriends)
                row("直播", symbol: "dot.radiowaves.left.and.right",
                    colors: [Color(red: 1.0, green: 0.35, blue: 0.45), Color(red: 1.0, green: 0.55, blue: 0.35)],
                    id: "douyin.discover.live", action: onLive)
            }
            .padding(.horizontal, 16)
            Spacer()
        }
        .padding(.bottom, bottomInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DDPalette.background.ignoresSafeArea())
        .foregroundStyle(DDPalette.textPrimary)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.discover")
    }

    private func row(_ title: String, symbol: String, colors: [Color], id: String,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(DDPalette.onMedia)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                Text(title).font(.body.weight(.medium)).foregroundStyle(DDPalette.textPrimary)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(DDPalette.textSecondary)
            }
            .padding(.horizontal, 16)
            .frame(height: 64)
            .contentShape(.rect)
            .ddLiquidGlassCard(cornerRadius: 20, interactive: true)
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
    @Environment(\.colorScheme) private var scheme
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
    /// 第十八轮修正：设置进下方悬浮胶囊（我的后面），点开原设置页
    @State private var showSettings = false
    @State private var settingsCoverID = UUID()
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
    /// 第十六轮抖音一级界面（ncat 式）：轮播页码、当前分类、分类搜索兜底缓存
    @State private var heroIndex = 0
    @State private var heroScrollID: Int? = 0
    @State private var homeAppeared = false
    @State private var selectedCategoryID: String?
    /// 第十九轮：搜索圆钮长按调出的分类菜单
    @State private var showCategoryMenu = false
    @State private var categorySearchItems: [String: [DYAweme]] = [:]
    @State private var categorySearchAttempted: Set<String> = []
    @State private var categorySearching: Set<String> = []
    /// 第十七轮：分类行/每日推荐计算缓存。以前每次 body 求值都对 11 个分类
    /// 全量过滤推荐流并逐条拼小写字符串，滚动/角标/轮播翻页都拖整页重算。
    /// 数据签名不变直接复用；签名变才重算一次，haystack 每条只拼一次。
    @State private var rowCache = DDHomeRowCache()

    /// 第十七轮追加：抖音一级主页跟随系统浅/深——深色深蓝底（贴参考图），
    /// 浅色浅灰底深字（分类红图标保留）；前景一律系统主/次色，
    /// 不再抖音模式整页白字（发现/消息/底栏被白字盖住浅底看不清的根因）
    /// 三种排列同一底色（第十七轮追加颜色统一）：浅全浅、深全深
    private var bg: Color { DDPalette.background }
    private var fg: Color { DDPalette.textPrimary }
    private var subFg: Color { DDPalette.textSecondary }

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
                    // 第十六轮：抖音一级界面大图顶到头，模式按钮浮在大图左上角
                    if !(layout == .douyin && mainTab == .home) { topBar }
                    content
                }
                .overlay(alignment: .topLeading) {
                    if layout == .douyin && mainTab == .home {
                        DDLayoutModeButton().padding(.leading, 12).padding(.top, 8)
                    }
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
                Text(t).font(.footnote.weight(.medium)).foregroundStyle(DDPalette.onMedia)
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
            // 卡片一屏多张：首批补到 18 条，别只给沉浸页的 6 条。
            // 第二十轮：抖音一级主页全局去重后每日推荐+全部+11 分类分食同一批，
            // 首批补到 36 条，行不至于被去重掏空（后台补，不挡首帧）
            let firstBatch = layout == .douyin ? 36 : 18
            if feed.items.count < firstBatch {
                await feed.loadMore(bridge, want: firstBatch - feed.items.count)
            }
            prefetchCovers()
        }
        .modifier(DYSearchPresentation(bridge: bridge, session: $searchSession, isSplit: $searchIsSplit))
        .sheet(isPresented: $showSettings) { DYSettingsScreen() }
        .onChange(of: showSettings) { _, open in
            if open { DDPlayback.shared.beginSettingsCover(settingsCoverID) }
            else { DDPlayback.shared.endSettingsCover(settingsCoverID) }
        }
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
        // 与展示同尺寸才命中同一缓存键；只预取首屏附近，不整表抢解码
        let heroURLs = layout == .douyin ? dailyPicks.compactMap { $0.coverURLs.first } : []
        let posterURLs = displayItems.prefix(24).compactMap { $0.coverURLs.first }
        Task.detached(priority: .utility) {
            for u in heroURLs { _ = await ImageCache.shared.loadThumb(u, maxPixel: 828) }
            for u in posterURLs { _ = await ImageCache.shared.loadThumb(u, maxPixel: 420) }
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
        // 分类搜索兜底来的视频不在推荐流里：插到流首，沉浸页才能定位到它
        if channel == .recommend, !feed.items.contains(where: { $0.id == item.id }) {
            feed.items.insert(item, at: 0)
        }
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

    /// 第二十轮追加（Kai：发现页点朋友/直播显示的是主页效果）：发现详情顶部标题栏，
    /// 返回发现列表 + 当前频道名（朋友/直播），不再和主页长得一模一样分不清。
    private var discoverDetailHeader: some View {
        HStack(spacing: 10) {
            Button { discoverDetail = nil } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: 38, height: 38)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .ddLiquidGlassCircle()
            .accessibilityLabel("返回发现")
            .accessibilityIdentifier("douyin.discover.detail.back")
            Text(channel == .live ? "直播" : "朋友")
                .font(.headline.weight(.semibold)).foregroundStyle(fg)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            if discoverDetail != nil { discoverDetailHeader }
            channelContent
        }
    }

    @ViewBuilder
    private var channelContent: some View {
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
                    if let id, layout != .douyin { withAnimation { proxy.scrollTo(id, anchor: .center) } }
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
        case .douyin:
            // 第二十轮追加：ncat 主页只属于推荐频道。以前朋友/直播也走 ncatHome，
            // 它只读推荐流 feed.items，点开发现的朋友/直播看到的还是主页。
            // 朋友=关注流卡片、直播=直播间卡片，走双列频道列表（displayItems 按频道取数）。
            if channel == .recommend { ncatHome } else { bilibiliGrid }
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
        .onAppear {
            // 第十六轮横向行没有逐卡 onAppear，滚到底部哨兵补下一批
            if layout == .douyin, channel == .recommend { Task { await loadMoreCurrent() } }
        }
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


    // MARK: 第十六轮追加动效（只用 transform/opacity，不触发重排，保第十五轮流畅度）

    /// 封面/分类图标按压缩放回弹
    private struct DDPressScaleButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .opacity(configuration.isPressed ? 0.88 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.62), value: configuration.isPressed)
        }
    }

    // MARK: 第十六轮抖音一级界面（ncat 式：每日推荐大图轮播 + 分类图标行 + 分类横向封面行）

    private struct DDHomeCategory: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let keywords: [String]
    }

    private static let homeCategories: [DDHomeCategory] = [
        .init(id: "all", title: "全部", symbol: "square.grid.2x2.fill", keywords: []),
        .init(id: "funny", title: "搞笑", symbol: "face.smiling.fill",
              keywords: ["搞笑", "沙雕", "段子", "笑死", "整活", "幽默", "逗"]),
        .init(id: "food", title: "美食", symbol: "fork.knife",
              keywords: ["美食", "吃播", "探店", "做饭", "菜谱", "火锅", "烧烤", "小吃", "厨师", "好吃"]),
        .init(id: "game", title: "游戏", symbol: "gamecontroller.fill",
              keywords: ["游戏", "王者", "吃鸡", "原神", "电竞", "主机", "手游", "攻略", "副本"]),
        .init(id: "music", title: "音乐", symbol: "music.note",
              keywords: ["音乐", "翻唱", "唱歌", "歌曲", "钢琴", "吉他", "演唱会", "歌手", "bgm"]),
        .init(id: "film", title: "影视", symbol: "film.fill",
              keywords: ["电影", "电视剧", "影视", "解说", "影评", "短剧", "追剧", "演员", "综艺"]),
        .init(id: "tech", title: "科技", symbol: "cpu.fill",
              keywords: ["科技", "手机", "数码", "电脑", "ai", "人工智能", "芯片", "机器人", "测评"]),
        .init(id: "sport", title: "体育", symbol: "sportscourt.fill",
              keywords: ["体育", "足球", "篮球", "健身", "跑步", "比赛", "球星", "运动", "游泳"]),
        .init(id: "life", title: "生活", symbol: "house.fill",
              keywords: ["生活", "日常", "vlog", "记录", "农村", "城市", "上班", "家庭", "手工"]),
        .init(id: "pet", title: "萌宠", symbol: "pawprint.fill",
              keywords: ["猫", "狗", "萌宠", "宠物", "柴犬", "橘猫", "鹦鹉"]),
        .init(id: "travel", title: "旅行", symbol: "airplane",
              keywords: ["旅行", "旅游", "风景", "自驾", "景点", "海边", "山水", "打卡"]),
        .init(id: "knowledge", title: "知识", symbol: "book.fill",
              keywords: ["知识", "科普", "历史", "学习", "教程", "讲解", "文化", "读书"]),
    ]

    /// 数据签名：条数 + 首尾 id + 各分类搜索结果条数。签名不变不重算分类。
    private var rowSignature: String {
        let search = Self.homeCategories.map { "\(categorySearchItems[$0.id]?.count ?? 0):\(categorySearchItems[$0.id]?.first?.id ?? "")" }.joined(separator: ",")
        return "\(feed.items.count)|\(feed.items.first?.id ?? "")|\(feed.items.last?.id ?? "")|\(search)"
    }

    private func refreshRowCacheIfNeeded() {
        let sig = rowSignature
        guard rowCache.signature != sig else { return }
        rowCache.signature = sig
        // 第二十轮（Kai：页面重复，同一视频出现在「全部」和分类行）：全局去重。
        // 根因：以前每行独立取数——「全部」=推荐流前 18、分类=关键词命中+搜索兜底、
        // 命中不足还拿推荐流轮转占位填充，同一 aweme 在每日推荐/全部/多个分类反复出现。
        // 改：一个 claimed 集合全页认领，同一 id 只进一处。认领顺序：
        // 每日推荐 →「全部」保底 6 条 → 分类轮流认领到每类 8 条（共享命中不被第一类独占）
        // →「全部」补到 12 条 → 分类补到 18 条。占位轮转填充删除，行可短、不可重；
        // 空分类行不显示（见 categorySection）。搜索补充同样走 claimed，不重复。
        var feedSeen = Set<String>()
        let uniqueFeed = feed.items.filter { feedSeen.insert($0.id).inserted }
        var claimed = Set<String>()
        func claim(_ candidates: [DYAweme], limit: Int, into: [DYAweme] = []) -> [DYAweme] {
            var out = into
            for item in candidates where out.count < limit {
                if claimed.insert(item.id).inserted { out.append(item) }
            }
            return out
        }
        // 每日推荐：按日期轮转取 5 条，先认领
        let nonLive = uniqueFeed.filter { $0.live == nil }
        let dailyCandidates: [DYAweme]
        if nonLive.isEmpty {
            dailyCandidates = uniqueFeed
        } else {
            let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
            let start = (day * 7) % nonLive.count
            dailyCandidates = (0..<nonLive.count).map { nonLive[(start + $0) % nonLive.count] }
        }
        rowCache.daily = claim(dailyCandidates, limit: 5)
        // haystack 每条只拼一次，11 个分类共用
        let hays = uniqueFeed.map {
            ($0.desc + " " + $0.music + " " + ($0.hashtagNames ?? []).joined(separator: " ")).lowercased()
        }
        var candidates: [String: [DYAweme]] = [:]
        for cat in Self.homeCategories where cat.id != "all" {
            var matched: [DYAweme] = []
            for (i, item) in uniqueFeed.enumerated()
            where cat.keywords.contains(where: { hays[i].contains($0) }) {
                matched.append(item)
            }
            var seen = Set(matched.map(\.id))
            candidates[cat.id] = matched + (categorySearchItems[cat.id] ?? []).filter { seen.insert($0.id).inserted }
        }
        var rows: [String: [DYAweme]] = [:]
        // 「全部」保底：先认领 6 条，保证首行不被分类掏空
        rows["all"] = claim(uniqueFeed, limit: 6)
        // 分类轮流认领：每轮每类一条，到每类 limit 为止
        func claimCategories(limit: Int) {
            var progressed = true
            while progressed {
                progressed = false
                for cat in Self.homeCategories where cat.id != "all" {
                    let current = rows[cat.id] ?? []
                    guard current.count < limit else { continue }
                    let next = claim(candidates[cat.id] ?? [], limit: current.count + 1, into: current)
                    if next.count > current.count { rows[cat.id] = next; progressed = true }
                }
            }
        }
        claimCategories(limit: 8)
        rows["all"] = claim(uniqueFeed, limit: 12, into: rows["all"] ?? [])
        claimCategories(limit: 18)
        rowCache.rows = rows
        rowCache.counts = rows.mapValues(\.count)
    }

    private var dailyPicks: [DYAweme] {
        refreshRowCacheIfNeeded()
        return rowCache.daily
    }

    private func rowItems(_ cat: DDHomeCategory) -> [DYAweme] {
        refreshRowCacheIfNeeded()
        return rowCache.rows[cat.id] ?? []
    }

    /// 分类命中不足时按分类名搜索兜底（每类只搜一次，顺序执行不并发打接口）
    private func fillCategoriesBySearch() async {
        // 第十七轮：等首屏滚动/轮播先稳住再顺序补搜，类间留间隔，
        // 不在主页刚出现、用户正滑动时连发 11 个搜索抢主线程与网络
        try? await Task.sleep(for: .seconds(1.5))
        for cat in Self.homeCategories where cat.id != "all" {
            if Task.isCancelled { return }
            refreshRowCacheIfNeeded()
            guard (rowCache.counts[cat.id] ?? 0) < 4, !categorySearchAttempted.contains(cat.id) else { continue }
            categorySearchAttempted.insert(cat.id)
            categorySearching.insert(cat.id)
            if let page = try? await bridge.searchGeneral(cat.title, offset: "0") {
                categorySearchItems[cat.id] = page.items
            }
            categorySearching.remove(cat.id)
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    @ViewBuilder
    private var ncatHome: some View {
        ZStack(alignment: .top) {
            if let id = selectedCategoryID,
               let cat = Self.homeCategories.first(where: { $0.id == id }) {
                categoryPage(cat)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            } else {
                LazyVStack(alignment: .leading, spacing: 20) {
                    heroCarousel
                    categoryIconRow
                    categorySection(Self.homeCategories[0])
                    ForEach(Array(Self.homeCategories.dropFirst())) { cat in
                        categorySection(cat)
                    }
                }
                .padding(.bottom, Self.floatingBarClearance)
                .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .top)))
                .task { await fillCategoriesBySearch() }
            }
            // 下拉刷新动画：顶部胶囊转圈+淡入上滑（原生 refreshable 触发）
            if refreshing {
                HStack(spacing: 8) {
                    ProgressView().tint(DDPalette.onMedia).controlSize(.small)
                    Text("刷新中").font(.footnote.weight(.semibold)).foregroundStyle(DDPalette.onMedia)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(Capsule().fill(.black.opacity(0.55)))
                .padding(.top, 54)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.86), value: selectedCategoryID)
        .animation(.easeOut(duration: 0.25), value: refreshing)
        .onAppear {
            if !homeAppeared {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) { homeAppeared = true }
            }
        }
    }

    private func selectCategory(_ id: String?) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) { selectedCategoryID = id }
    }

    private var heroCarousel: some View {
        let picks = dailyPicks
        return ZStack(alignment: .bottomLeading) {
            // 分页滑动 + 视差缩放：封面随滑动反向偏移，整页轻微缩放/淡出
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(picks.enumerated()), id: \.element.id) { index, item in
                        Button { open(item) } label: {
                            ZStack(alignment: .bottomLeading) {
                                DDLayoutCover(item: item, maxPixel: 828, aspect: 1.28)
                                    .scrollTransition(.interactive) { content, phase in
                                        content
                                            .offset(x: phase.value * -14)
                                            .scaleEffect(1.02 - abs(phase.value) * 0.02)
                                    }
                                // 标题压图白字：中段黑幕保对比，底部融进主页底色（浅/深都顺）
                                LinearGradient(stops: [.init(color: .clear, location: 0.45),
                                                       .init(color: .black.opacity(0.55), location: 0.82),
                                                       .init(color: bg, location: 1)],
                                               startPoint: .top, endPoint: .bottom)
                                VStack(alignment: .leading, spacing: 6) {
                                    Text("每日推荐")
                                        .font(.caption.weight(.bold)).foregroundStyle(DDPalette.onMedia)
                                        .padding(.horizontal, 10).padding(.vertical, 4)
                                        .background(Capsule().fill(Color.red))
                                    Text(item.cardTitle)
                                        .font(.title2.weight(.bold)).foregroundStyle(DDPalette.onMedia)
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                        .shadow(color: .black.opacity(0.5), radius: 4)
                                    Text(item.author.name)
                                        .font(.subheadline).foregroundStyle(DDPalette.onMedia.opacity(0.8)).lineLimit(1)
                                }
                                .padding(.horizontal, 16)
                                .padding(.bottom, 26)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .scrollTransition(.interactive) { content, phase in
                                    content
                                        .offset(x: phase.value * 10)
                                        .opacity(1 - abs(phase.value) * 0.45)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipped()
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .containerRelativeFrame(.horizontal)
                        .id(index)
                        .accessibilityLabel("每日推荐，\(item.cardTitle)")
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $heroScrollID)
            .frame(height: min(max(contentWidth * 0.78, 260), 420))
            .opacity(homeAppeared ? 1 : 0)
            .offset(y: homeAppeared ? 0 : 16)
            // 指示点：选中红色长条，切换弹簧伸缩（贴参考图）
            HStack(spacing: 5) {
                ForEach(picks.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == heroIndex ? Color.red : fg.opacity(0.35))
                        .frame(width: i == heroIndex ? 20 : 7, height: 7)
                        .scaleEffect(i == heroIndex ? 1 : 0.85)
                }
            }
            .padding(.leading, 16)
            .padding(.bottom, 10)
            .animation(.spring(response: 0.38, dampingFraction: 0.72), value: heroIndex)
        }
        .onChange(of: heroScrollID) { _, id in
            if let id, id != heroIndex { heroIndex = id }
        }
        .onChange(of: picks.count) { _, count in
            if heroIndex >= count { heroIndex = 0; heroScrollID = 0 }
        }
        // 自动轮播：停留 4 秒翻下一张；手动滑动会改 heroIndex 重置计时；
        // 分类页/切 tab 时不翻。只动 transform，不重拉数据。
        .task(id: "\(heroIndex)-\(mainTab)-\(selectedCategoryID ?? "")-\(picks.count)") {
            guard picks.count > 1, mainTab == .home, selectedCategoryID == nil else { return }
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.88)) {
                heroScrollID = (heroIndex + 1) % picks.count
            }
        }
        .accessibilityIdentifier("douyin.home.hero")
    }

    private var categoryIconRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                ForEach(Array(Self.homeCategories.enumerated()), id: \.element.id) { index, cat in
                    Button {
                        selectCategory(cat.id == "all" ? nil : cat.id)
                    } label: {
                        VStack(spacing: 7) {
                            Image(systemName: cat.symbol)
                                .font(.system(size: 21, weight: .semibold))
                                .foregroundStyle(DDPalette.onMedia)
                                .frame(width: 50, height: 50)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.red))
                            Text(cat.title).font(.footnote.weight(.medium)).foregroundStyle(fg)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(DDPressScaleButtonStyle())
                    .opacity(homeAppeared ? 1 : 0)
                    .offset(y: homeAppeared ? 0 : 18)
                    .animation(.spring(response: 0.5, dampingFraction: 0.82)
                        .delay(Double(min(index, 8)) * 0.045), value: homeAppeared)
                    .accessibilityLabel("分类\(cat.title)")
                    .accessibilityIdentifier("douyin.home.category.\(cat.id)")
                }
            }
            .padding(.horizontal, 16)
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
    }

    @ViewBuilder
    private func categorySection(_ cat: DDHomeCategory) -> some View {
        // 第二十轮全局去重后行可短不可重；空行整段不显示，不留空标题
        if rowItems(cat).isEmpty {
            EmptyView()
        } else {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(cat.title).font(.title3.weight(.bold)).foregroundStyle(fg)
                Spacer()
                if cat.id != "all" {
                    Button("更多") { selectCategory(cat.id) }
                        .font(.subheadline).foregroundStyle(subFg)
                        .accessibilityLabel("\(cat.title)更多")
                }
            }
            .padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(rowItems(cat)) { item in
                        posterCard(item, width: 128)
                    }
                }
                .padding(.horizontal, 16)
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
        }
        .accessibilityIdentifier("douyin.home.section.\(cat.id)")
        }
    }

    private func posterCard(_ item: DYAweme, width: CGFloat) -> some View {
        Button { open(item) } label: {
            VStack(alignment: .leading, spacing: 7) {
                DDLayoutCover(item: item, maxPixel: 420, aspect: 3 / 4)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay(alignment: .bottomTrailing) { DDDurationBadge(item: item).padding(6) }
                Text(item.cardTitle)
                    .font(.subheadline.weight(.medium)).foregroundStyle(fg)
                    .lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                Text(item.author.name)
                    .font(.caption).foregroundStyle(subFg).lineLimit(1)
                Text(item.live != nil ? "进入直播" : "播放")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(DDPalette.onMedia)
                    .frame(maxWidth: .infinity).frame(height: 34)
                    .background(Capsule().fill(Color.red))
            }
            .frame(width: width)
            .contentShape(.rect)
        }
        .buttonStyle(DDPressScaleButtonStyle())
        .accessibilityLabel(item.cardTitle)
    }

    private func categoryPage(_ cat: DDHomeCategory) -> some View {
        let items = rowItems(cat)
        let columns = contentWidth > 900 ? 5 : (contentWidth > 640 ? 4 : 3)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Button { selectCategory(nil) } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 16, weight: .semibold)).foregroundStyle(fg)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(fg.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回全部")
                Text(cat.title).font(.title3.weight(.bold)).foregroundStyle(fg)
                if categorySearching.contains(cat.id) {
                    ProgressView().tint(fg)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 56)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns),
                      alignment: .leading, spacing: 18) {
                ForEach(items) { item in
                    posterCard(item, width: (contentWidth - 32 - CGFloat(columns - 1) * 12) / CGFloat(columns))
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, Self.floatingBarClearance)
        .task { await fillCategoriesBySearch() }
        .accessibilityIdentifier("douyin.home.categoryPage.\(cat.id)")
    }

    // MARK: 底栏（Telegram 式悬浮功能区：液态玻璃胶囊五项居中 + 右侧独立圆形搜索钮）

    private var bottomBar: some View {
        // 第十四轮追加：胶囊默认隐藏（底部边缘上滑唤出），搜索圆钮一直保留。
        // 第十八轮修正（Kai：别瞎改，设置加到悬浮胶囊、放在我的后面，胶囊居中）：
        // 胶囊五项 首页/消息/发现/我的/设置，水平居中；搜索圆钮不再占胶囊一行，
        // 胶囊出现时浮到胶囊上方右侧（不压住「设置」），隐藏时回右下，短按拖动不变。
        let barShown = DYBottomBarReveal.shared.shown
        return ZStack(alignment: .bottom) {
            HStack(spacing: 0) {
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
                bottomTab("设置", symbol: "gearshape", selected: false, index: 4) {
                    DYBottomBarReveal.shared.hide(); showSettings = true
                }
                .accessibilityIdentifier("douyin.bottomBar.settings")
            }
            .padding(.horizontal, 4)
            .frame(maxWidth: 340)
            .frame(height: 62)
            .ddLiquidGlassCapsule()
            .modifier(DYBottomBarCapsuleReveal(shown: barShown))
            .frame(maxWidth: .infinity)
            // 消息页有自己的悬浮功能区搜索圆钮，这里不重复放
            if mainTab != .messages {
                // 第十四轮追加：主页搜索圆钮短按可拖动，位置记住（与经典底栏共用一份）
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(fg)
                    .frame(width: 62, height: 62)
                    .contentShape(Circle())
                    .ddLiquidGlassCircle()
                    .modifier(DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey, diameter: 62, onTap: {
                        DYBottomBarReveal.shared.hide()
                        DYSearchSession.transition { searchSession = DYSearchSession() }
                    }, onLongPress: {
                        DYBottomBarReveal.shared.hide()
                        showCategoryMenu = true
                    }))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityHint("轻点搜索，长按分类菜单，短按拖动移动")
                    .accessibilityAction {
                        DYBottomBarReveal.shared.hide()
                        DYSearchSession.transition { searchSession = DYSearchSession() }
                    }
                    .accessibilityLabel("搜索")
                    .accessibilityIdentifier("douyin.home.search")
                    .padding(.bottom, barShown ? 74 : 0)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .animation(.spring(response: 0.45, dampingFraction: 0.82), value: barShown)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.22), value: mainTab)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.bottomBar")
        // 第十九轮：搜索圆钮长按 = 分类二级菜单，点分类进该分类页
        .confirmationDialog("分类", isPresented: $showCategoryMenu, titleVisibility: .visible) {
            ForEach(Self.homeCategories) { cat in
                Button(cat.title) {
                    if mainTab != .home { selectMainTab(.home) }
                    selectCategory(cat.id == "all" ? nil : cat.id)
                }
            }
            Button("取消", role: .cancel) {}
        }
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
                                .foregroundStyle(DDPalette.onMedia)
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
}

/// 第十七轮分类行计算缓存盒（引用类型，写入不触发 SwiftUI 更新）
private final class DDHomeRowCache {
    var signature = ""
    var daily: [DYAweme] = []
    var rows: [String: [DYAweme]] = [:]
    var counts: [String: Int] = [:]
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
                    LinearGradient(colors: [DDPalette.placeholder, DDPalette.elevated],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let shown = uiImage ?? memoryHit {
                        Image(uiImage: shown).resizable().scaledToFill()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 34)).foregroundStyle(DDPalette.textSecondary)
                            if failedAll {
                                Text(item.author.name).font(.caption).foregroundStyle(DDPalette.textSecondary)
                                    .lineLimit(1).padding(.horizontal, 10)
                            }
                        }
                    }
                }
            }
            .clipped()
            .task(id: item.id) { await load() }
    }

    /// 同步内存命中（重建/退出主页那帧直接上图，不先闪渐变占位再异步复原）
    @MainActor private var memoryHit: UIImage? {
        item.coverURLs.lazy
            .compactMap { ImageCache.shared.memoryThumb($0, maxPixel: maxPixel) }
            .first { !Self.isNearBlack($0) }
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
            Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(DDPalette.textSecondary)
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
    }
}

private struct DDDurationBadge: View {
    let item: DYAweme
    var body: some View {
        if item.live != nil {
            Text("直播中").font(.caption2.weight(.bold)).foregroundStyle(DDPalette.onMedia)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(Color.red))
        } else if item.duration > 0 {
            Text(DYFormat.clock(item.duration)).font(.caption2.weight(.semibold)).foregroundStyle(DDPalette.onMedia)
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
                        metaLine
                    }
                    Spacer(minLength: 0)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
    /// 第十八轮小修（Kai：转改成符号，不要用文字）：收藏星标 + 转发箭头符号，
    /// 与哔哩哔哩卡片/作品格同口径；直播保留「N人在看」。
    private var metaLine: some View {
        HStack(spacing: 4) {
            Text(item.author.name)
            if let viewers = item.liveViewersText {
                Text("· \(viewers)人在看")
            } else {
                if item.stats.collect > 0 {
                    Text("·")
                    Label(DYFormat.count(item.stats.collect), systemImage: "star.fill")
                }
                if item.stats.share > 0 {
                    Text("·")
                    Label(DYFormat.count(item.stats.share), systemImage: "arrowshape.turn.up.right.fill")
                }
            }
            if let t = item.publicationText() {
                Text("· \(t)")
            }
        }
        .font(.footnote).foregroundStyle(subFg).lineLimit(1)
        .accessibilityLabel("收藏量 \(item.stats.collect)，转发量 \(item.stats.share)")
    }
}

/// 哔哩哔哩：双列 16:9 封面 + 标题两行 + 头像昵称/收藏转发量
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
                        // 第十八轮追加：原播放量位置改官方收藏量/转发量
                        // （statistics.collect_count/share_count），拿不到隐藏不显示 0
                        if let viewers = item.liveViewersText {
                            HStack(spacing: 3) {
                                Image(systemName: "person.2.fill").font(.caption2)
                                Text(viewers).font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(DDPalette.onMedia).padding(6)
                            .shadow(color: .black.opacity(0.6), radius: 3)
                        } else if item.stats.collect > 0 || item.stats.share > 0 {
                            HStack(spacing: 8) {
                                if item.stats.collect > 0 {
                                    Label(DYFormat.count(item.stats.collect), systemImage: "star.fill")
                                }
                                if item.stats.share > 0 {
                                    Label(DYFormat.count(item.stats.share), systemImage: "arrowshape.turn.up.right.fill")
                                }
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(DDPalette.onMedia).padding(6)
                            .shadow(color: .black.opacity(0.6), radius: 3)
                            .accessibilityLabel("收藏量 \(item.stats.collect)，转发量 \(item.stats.share)")
                        }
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

