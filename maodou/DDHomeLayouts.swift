import SwiftUI
import AVFoundation
import CoreImage

/// 直播封面口径（洋洋 2026-12-22 先拍板静态封面，后改方向
/// 「不取静态封面」）：默认 false = 真实帧优化版——官方封面仅作
/// 占位垫底，真实帧抓到即替换；只抓可见卡、并发 2、低清档、
/// 45 秒长间隔刷新、滚动/进房全停、缓存复用、失败快速让槽。
/// 改 true = 静态封面版（零抓帧，保留可切；代价是海报与正在播
/// 的内容可能对不上）。核查结论：现有官方接口只下发 room.cover
/// 静态海报，无服务端动态截图字段，真实帧只能本地抓。
enum DDLiveCoverMode {
    static let useStaticCover = false
}

/// 首页界面排列（设置 → 界面模式）：主体始终是抖音（顶栏页签 + 四项底栏），
/// 三种布局只换主页刷视频区域的排列方式。
/// 与播放页内部 chrome（DDChromeMode）解耦：点开视频后仍是原有全屏播放
/// （DYListPlayer / 沉浸页），功能不丢。
enum DDHomeLayout: String, CaseIterable, Identifiable {
    case douyin, bilibili, youtube, ins
    static let key = DDBrand.key("home_layout_v1")
    /// 第十四轮追加：设置 → 界面模式开关。打开（默认）= 允许模式切换，各界面左上角
    /// 显示模式切换按钮；关闭 = 左上角不显示，并固定抖音模式（设置里关时切回抖音，
    /// 避免停在哔哩哔哩/YouTube 又没有返回入口）。设置页本身不再能直接切换模式。
    static let switchEnabledKey = DDBrand.key("layout_switch_enabled_v1")
    /// 点直播卡跳沉浸页直播频道时发的通知（userInfo["channel"] = follow/live/recommend）
    static let channelNotification = Notification.Name("\(DDBrand.id).homeLayout.channel")
    /// 第二十一轮追加：沉浸页盖住/揭开一级主页时通知主页，静音预览随之停/恢复，
    /// 不在沉浸页底下白白解码（主页常驻底层，onAppear/onDisappear 不触发）。
    static let homeCoveredNotification = Notification.Name("\(DDBrand.id).homeLayout.covered")
    static let homeRevealedNotification = Notification.Name("\(DDBrand.id).homeLayout.revealed")
    var id: String { rawValue }
    var title: String {
        switch self {
        case .douyin: "布局一"
        case .bilibili: "布局二"
        case .youtube: "布局三"
        case .ins: "布局四"
        }
    }
    var subtitle: String {
        switch self {
        case .douyin: "每日推荐"
        case .bilibili: "双列卡片"
        case .youtube: "单列大卡片"
        case .ins: "故事大卡"
        }
    }
    var symbol: String {
        switch self {
        case .douyin: "play.rectangle"
        case .bilibili: "rectangle.grid.2x2"
        case .youtube: "play.rectangle.on.rectangle"
        case .ins: "camera.circle"
        }
    }
    var accent: Color {
        switch self {
        case .douyin: DDPalette.accent
        case .bilibili: Color(red: 0.98, green: 0.45, blue: 0.60)
        case .youtube: Color(red: 1.0, green: 0.0, blue: 0.0)
        case .ins: Color(red: 0.85, green: 0.25, blue: 0.55)
        }
    }
    /// 第十四轮追加：每次冷启动默认抖音，不记上次模式。本次运行内仍可从左上角
    /// 模式菜单（设置开关打开时）切换到哔哩哔哩或 YouTube；下次打开 App 时在根视图构建前重置回抖音。
    /// 旧版“一次性切到 YouTube”的迁移标记与待提示状态一并清掉，避免再弹旧提示。
    static func resetForLaunch(_ d: UserDefaults = .standard) {
        d.set(douyin.rawValue, forKey: key)
        d.removeObject(forKey: DDBrand.key("home_layout_youtube_applied"))
        d.removeObject(forKey: DDBrand.key("home_layout_notice"))
    }
    /// 主页点直播间时交接的整间房间（洋洋 2026-12-21 串房深查）：
    /// 主页网格与沉浸页是两个独立 DYLiveModel，只传 room id 过去，
    /// 沉浸页在自己那份第一页列表里查不到深处小房间就静默放弃，
    /// 落到直播频道默认第一间。改带整间交接，handler 直接
    /// live.open(pendingLiveRoom)，点哪个进哪个。
    @MainActor static var pendingLiveRoom: DYLiveRoom?
    /// 主页关注/朋友网格点开时交接的整条视频（洋洋 2026-12-22 串视频）：
    /// 主页 followHolder 与沉浸页 followList 是两份独立关注流，只传 id 时
    /// 沉浸页那份可能还没拉到这一条（翻页深度/刷新批次不同），
    /// 查不到就静默落到它自己的第一条。改带整条交接，handler 缺失就插到流首。
    @MainActor static var pendingFollowItem: DYAweme?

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
    /// 洋洋大改：主页左上角按钮下放到下方功能区「我的」后面，
    /// dock=true 时是底栏胶囊内一项（图标+「布局」），菜单向上弹。
    var dock = false
    @AppStorage(DDHomeLayout.key) private var raw = DDHomeLayout.douyin.rawValue
    @AppStorage(DDHomeLayout.switchEnabledKey) private var switchEnabled = true
    @State private var open = false
    /// 菜单刚被系统点外关闭的时刻：点锚点时系统先关菜单、按钮动作后到，
    /// 这一下不能又把菜单打开（再次点击不退回的根因之一）
    @State private var lastDismissedAt = Date.distantPast
    /// 观察功能区显隐：退场时布局菜单同步退场（ddOnChange 靠视图失效触发）
    @ObservedObject private var bottomBarReveal = DYBottomBarReveal.shared
    private var current: DDHomeLayout { DDHomeLayout(rawValue: raw) ?? .douyin }

    var body: some View {
        // 开关关闭：左上角不显示（此时已固定抖音，不需要返回入口）
        if switchEnabled {
            Button {
                if open { open = false }
                else if Date().timeIntervalSince(lastDismissedAt) > 0.25 { open = true }
            } label: {
                if dock {
                    VStack(spacing: 3) {
                        Image(systemName: current.symbol)
                            .font(.system(size: 20, weight: .regular))
                        Text("布局").font(.caption2)
                    }
                    .foregroundStyle(DDPalette.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                } else {
                    Image(systemName: current.symbol)
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(DDPalette.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .ddSystemGlassStatic(in: .circle)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("界面模式，当前\(current.title)")
            .accessibilityIdentifier("douyin.layoutMode")
            .popover(isPresented: $open, arrowEdge: dock ? .bottom : .top) {
                menu.ddPresentationCompactAdaptationPopover()
            }
            .ddOnChange(of: open) { _, isOpen in
                if !isOpen { lastDismissedAt = Date() }
                guard dock else { return }
                if isOpen { DYBottomBarReveal.shared.hold() } else { DYBottomBarReveal.shared.releaseHold() }
            }
            .ddOnChange(of: bottomBarReveal.shown) { _, shown in
                if dock, !shown, open { open = false } // 功能区退场，布局菜单同步退场
            }
            .onDisappear { if dock, open { DYBottomBarReveal.shared.releaseHold() } }
        }
    }

    private var menu: some View {
        // 紧凑菜单（洋洋：缩小变窄）：宽 148、行高 42，标题/图标/字号同步收小，
        // 不再占大半屏；点选/打勾/返回逻辑不变。
        VStack(alignment: .leading, spacing: 0) {
            Text("界面模式")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DDPalette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 10)
                .padding(.bottom, 2)
            ForEach(DDHomeLayout.allCases) { m in
                Button {
                    raw = m.rawValue
                    open = false
                    if dock { DYBottomBarReveal.shared.hide() } // 菜单与功能区一起退场，不留菜单悬空
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: m.symbol)
                            .font(.system(size: 16, weight: m == current ? .semibold : .regular))
                            .frame(width: 20)
                        Text(m.title).font(.subheadline.weight(m == current ? .semibold : .regular)).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Spacer()
                        if m == current {
                            Image(systemName: "checkmark")
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    .foregroundStyle(m == current ? DDPalette.textPrimary : DDPalette.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.title)
                .accessibilityAddTraits(m == current ? .isSelected : [])
            }
            if let onBack {
                Divider().padding(.horizontal, 10).padding(.vertical, 2)
                Button {
                    open = false
                    onBack()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 20)
                        Text(backTitle).font(.subheadline).lineLimit(1).fixedSize(horizontal: true, vertical: false)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 42)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(backTitle)
                .accessibilityIdentifier("douyin.layout.backHome")
            }
        }
        .padding(.bottom, 6)
        .frame(width: 148)
    }
}

/// 频道：关注 / 推荐 / 直播。第十四轮追加：顶栏除左上角界面模式按钮外全部去掉，
/// 主页默认推荐；朋友（关注）与直播由搜索扇形直达，共用同一份频道状态。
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

/// 首页统一页签（洋洋大改）：三布局同口径 推荐 / 关注 / 朋友 / 直播，
/// 左对齐，右侧搜索框。官方数据优先：推荐=官方推荐流（本地重排仅辅助，
/// 设置可关）、直播=官方直播列表原序、关注=官方关注流原序；
/// 朋友=关注流里按时间优先、密友（特别关注）>互关>粉丝加权。
private enum DDHomeSection: String, CaseIterable {
    case recommend, follow, friends, live
    var title: String {
        switch self {
        case .recommend: "推荐"
        case .follow: "关注"
        case .friends: "朋友"
        case .live: "直播"
        }
    }
    var channel: DDHomeChannel {
        switch self {
        case .recommend: .recommend
        case .friends, .follow: .follow
        case .live: .live
        }
    }
}


/// 第二十一轮追加（洋洋：视频预览是要动的，也就是视频开始播放）：
/// Netflix 缩略图点选后，下方预览静音自动播放、循环。保流畅口径：
/// 全页只播一条（选中项唯一）、优先能播的重定向低码率地址
/// （playSaver → play → playFast → playAlt；直连 CDN 现一律 403，
/// 第二十二轮洋洋实测预览静止就是先拿 playFast 直连地址起播失败），
/// 某个地址失败自动换下一个候选，前向缓冲只留 4 秒；
/// 收起/切选/切 tab/进沉浸/退后台都 stop() 释放解码与缓冲。
/// 图文/直播没有可播地址时不建播放器，预览保持静态封面。
@MainActor
final class DDNetflixPreviewPlayer: ObservableObject {
    let player = AVQueuePlayer()
    @Published private(set) var ready = false
    @Published private(set) var currentID: String?
    private var looper: AVPlayerLooper?
    /// 当前条的候选地址与已试到第几个：失败自动换下一个，不静止在封面
    private var candidates: [URL] = []
    private var isLive = false
    private var candidateIndex = 0
    private var statusObservation: NSKeyValueObservation?

    init() {
        player.isMuted = true
        player.volume = 0
        player.preventsDisplaySleepDuringVideoPlayback = false
        // 预览只要尽快动起来：不等攒够缓冲再播（静音小画面，卡一下也比静止强）
        player.automaticallyWaitsToMinimizeStalling = false
    }

    /// 候选顺序：重定向低码率 → 重定向主地址 → 直连兜底。
    /// playFast/playAlt 是直连 CDN 地址（现一律 403），只能垫底，
    /// 先拿它们起播就是洋洋实测的「预览静止画面」。
    static func urls(for item: DYAweme) -> [URL] {
        // 直播封面溯源：room.cover 是主播自设静态海报，不是直播画面，
        // 与正在播的内容天然对不上。预览改播该房间真实 HLS
        // （低清优先省流），画面与直播内容同源一致；网格与预览都
        // 不再用静态海报垫底，真实画面帧就绪才上图。
        if let live = item.live {
            // 预览卡不播直播流：真实帧已够看，静音 HLS 预览是额外
            // 一路解码抢带宽（卡顿来源之一），点卡直接进房。
            _ = live
            return []
        }
        var seen = Set<String>()
        return [item.playSaver, item.play, item.playFast, item.playAlt]
            .compactMap { $0 }
            .filter { seen.insert($0).inserted }
            .compactMap(URL.init(string:))
            .filter { $0.scheme == "http" || $0.scheme == "https" }
    }

    static func url(for item: DYAweme) -> URL? { urls(for: item).first }

    func start(_ item: DYAweme) {
        let urls = Self.urls(for: item)
        guard !urls.isEmpty else { stop(); return }
        if currentID == item.id, player.currentItem != nil {
            player.isMuted = true
            player.volume = 0
            player.play()
            return
        }
        stop()
        currentID = item.id
        isLive = item.live != nil
        candidates = urls
        candidateIndex = 0
        playCandidate()
    }

    private func playCandidate() {
        guard candidateIndex < candidates.count else { return }
        let avItem = AVPlayerItem(asset: isLive ? DYMedia.liveAsset(candidates[candidateIndex]) : DYMedia.asset(candidates[candidateIndex]))
        avItem.preferredForwardBufferDuration = 4
        avItem.preferredPeakBitRate = 1_500_000 // 海报/预览小画面不拉超需码率，起播更快
        // 候选看门狗：首选地址慢而不失败时 3 秒没 ready 就换下一个，不无限等
        let watchdogID = currentID, watchdogIndex = candidateIndex
        Task { @MainActor [weak self] in
            try? await ddSleep(seconds: 3)
            guard let self, self.currentID == watchdogID,
                  self.candidateIndex == watchdogIndex, !self.ready,
                  self.candidateIndex + 1 < self.candidates.count else { return }
            self.candidateIndex += 1
            self.looper?.disableLooping(); self.looper = nil
            self.player.removeAllItems()
            self.playCandidate()
        }
        // 地址失败（403/超时）自动换下一个候选，不停在静止封面
        statusObservation = avItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor [weak self] in self?.advanceCandidate(failed: item) }
        }
        if isLive {
            // 直播是无限流，不能套 AVPlayerLooper 循环模板，直接单条起播
            player.insert(avItem, after: nil)
        } else {
            looper = AVPlayerLooper(player: player, templateItem: avItem)
        }
        player.isMuted = true
        player.volume = 0
        player.play()
    }

    private func advanceCandidate(failed: AVPlayerItem) {
        guard currentID != nil, candidateIndex + 1 < candidates.count else { return }
        candidateIndex += 1
        ready = false
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        playCandidate()
    }

    /// 暂停但保留缓冲与当前条（海报滚出/预览卡接管时让路，回来秒续）
    func pause() { player.pause() }

    func stop() {
        player.pause()
        statusObservation = nil
        candidates = []
        candidateIndex = 0
        isLive = false
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
        ready = false
        currentID = nil
    }

    func markReady(id: String) {
        guard currentID == id else { return }
        ready = true
    }
}

/// 预览画面层：封面垫底，首帧就绪（isReadyForDisplay）才淡入，不闪黑。
private struct DDNetflixPreviewLayer: UIViewRepresentable {
    let player: AVPlayer
    var gravity: AVLayerVideoGravity = .resizeAspect
    let onReady: () -> Void

    func makeUIView(context: Context) -> DDNetflixPreviewUIView {
        let view = DDNetflixPreviewUIView()
        view.playerLayer.player = player
        // 缩略预览完整画幅等比适配，不拉伸、文字不变形。
        view.playerLayer.videoGravity = gravity
        view.onReady = onReady
        return view
    }

    func updateUIView(_ uiView: DDNetflixPreviewUIView, context: Context) {
        uiView.onReady = onReady
        uiView.playerLayer.videoGravity = gravity
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        // 切条复用同一层时 isReadyForDisplay 一直是 true、KVO 不再回调，
        // ready 永远等不到，画面层透明度一直 0 只剩静止封面（洋洋实测）。
        // 每次更新主动补报一次当前就绪状态。
        if uiView.playerLayer.isReadyForDisplay {
            DispatchQueue.main.async { onReady() }
        }
    }
}

private final class DDNetflixPreviewUIView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    var onReady: (() -> Void)?
    private var readyObservation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isUserInteractionEnabled = false
        readyObservation = playerLayer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async { self?.onReady?() }
        }
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// 非抖音两种排列的首页：抖音框架（顶栏页签 + 四项底栏）+ 中间卡片排列。
/// 三个频道共用同一套排列，只换数据来源：推荐=DYFeedModel，
/// 关注=DYPagedModelHolder 的关注流，直播=DYLiveModel 的直播间转卡片。
/// 点视频卡直接进抖音沉浸页本体并定位该条（与抖音布局像素级同一播放页），返回主页滚动位置保留；点直播卡进沉浸页直播频道。
/// 下拉兜底探针：滚动内容顶部在主页滚动坐标系里的 minY。
/// 猫抖用 onScrollGeometryChange（iOS 18+）；猫抖双包要兼容 iOS 15，
/// 改内容顶部探针 + 命名坐标系，阈值口径一致（拉过 72 触发、回 12 内重新武装）。
private struct DDHomePullOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

struct DDLayoutHomeView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var scenePhase
    let bridge: DouyinBridge
    @ObservedObject var feed: DYFeedModel
    let layout: DDHomeLayout
    /// 跳沉浸页（抖音式全屏播放），参数是频道：recommend / follow / live
    let onImmersive: (String, String?) -> Void

    @State private var channel: DDHomeChannel = .recommend
    /// Netflix 海报下当前页签，默认全部（与原「全部推荐」落点一致）
    @State private var homeSection: DDHomeSection = .recommend
    /// Netflix 大海报随机视频（洋洋 2026-12-22）：全池随机抽一条
    /// 小画幅横屏真实视频动态播放，点一下换一个；壁纸海报已移除。
    @StateObject private var heroPlayer = DDNetflixPreviewPlayer()
    @State private var heroVideoItem: DYAweme?
    @State private var heroVisible = true
    @State private var heroDrawing = false
    @State private var heroLastDraw = Date.distantPast
    /// 最近抽过的 id（上限 40）：不连抽同一条
    @State private var heroPlayedIDs: Set<String> = []
    @State private var channelsPrefetched = false
    @AppStorage(DDHomeLayout.switchEnabledKey) private var layoutSwitchEnabled = true
    /// 「推荐里插入直播间」开关（默认关）：关时推荐网格不含直播，拨动立即重算
    @AppStorage(DYFeedExtras.liveKey) private var feedLiveOn = false
    /// 关注流 / 直播列表留在视图上：切频道不丢已加载数据，切回来不重拉第一页
    @StateObject private var followHolder = DYPagedModelHolder()
    @StateObject private var liveModel = DYLiveModel()
    @State private var lastPlayedID: String?
    @State private var searchSession: DYSearchSession?
    @State private var searchIsSplit = false
    /// 底栏主 tab：消息 / 我的直接在主框架内切换（像抖音 tab），不弹 sheet 跳转；
    /// 第一次切过去后常驻隐藏，状态保留，切回来不重建。
    @State private var mainTab: DYMainTab = .home
    /// 第十三轮追加：消息页聊天打开时隐藏下方悬浮功能区，回复输入框不被挡
    @State private var messagesChatOpen = false
    private var hidesBottomBar: Bool { mainTab == .messages && messagesChatOpen }
    @State private var visitedTabs: Set<DYMainTab> = [.home]
    @State private var authorTarget: DYAweme.Author?
    @ObservedObject private var messageCache = DYMessageCache.shared
    @ObservedObject private var bottomBarReveal = DYBottomBarReveal.shared
    @State private var web: DYWebTarget?
    @State private var refreshing = false
    /// 爪爪下拉/抓娃娃刷趣味层（洋洋 1.5.3）：偏移隔离盒只重画爪子层
    @StateObject private var pullPlayBox = DDPullOffsetBox()
    /// 下拉兜底触发锁：一次下拉只触发一次，回顶后重新武装（洋洋 2026-12-21 下拉无反应）
    @State private var pullArmed = true
    /// 朋友页连续翻关注流找关系作品时保持加载态，不先闪「没有新作品」
    @State private var friendsPriming = false
    /// 自动加载更多节流：上次尝试时间 + 已停自动加载的频道（零增长/失败后停，手动重试恢复）
    @State private var lastLoadMoreAt = Date.distantPast
    @State private var stalledChannels: Set<DDHomeChannel> = []
    @State private var contentWidth: CGFloat = 390
    /// 第十六轮抖音一级界面（ncat 式）：轮播页码、当前分类、分类搜索兜底缓存
    @State private var homeAppeared = false
    /// 第二十一轮追加：缩略图点选后在该行下方生成的预览（nil=未选）
    @State private var selectedPreviewID: String?
    /// Bilibili/YouTube 预览卡（洋洋 2026-12-20）：点视频下方标题才开始
    /// 静音预览+标题滚动；点封面直接打开，不再点视频触发标题滚动。
    @State private var selectedCardID: String?
    /// 下方预览静音自动播放（只播选中这一条）；沉浸页盖住主页时停，揭开恢复
    @StateObject private var previewPlayer = DDNetflixPreviewPlayer()
    @State private var homeCovered = false
    /// 第二十二轮追加（全界面拖动释放）：主页搜索扇形展开/高亮/释放特效
    @State private var homeFanExpanded = false
    @State private var homeFanHighlight: Int? = nil
    @State private var homeFanBurstIndex: Int? = nil
    @State private var homeFanBurstToken = 0
    @State private var homeFanMovedOut = false
    @State private var homeFanScrubOffset: CGSize = .zero
    @State private var homeFanGeneration = 0
    /// 每日推荐/全部计算缓存：数据签名不变直接复用，签名变才重算一次。
    @State private var rowCache = DDHomeRowCache()

    /// 第十七轮追加：抖音一级主页跟随系统浅/深——深色深蓝底（贴参考图），
    /// 浅色浅灰底深字（分类红图标保留）；前景一律系统主/次色，
    /// 不再抖音模式整页白字（发现/消息/底栏被白字盖住浅底看不清的根因）
    /// 三种排列同一底色（第十七轮追加颜色统一）：浅全浅、深全深
    private var bg: Color { DDPalette.background }
    private var fg: Color { DDPalette.textPrimary }
    private var subFg: Color { DDPalette.textSecondary }

    /// 当前页签要展示的卡片。官方优先：推荐/关注/直播保持官方返回顺序
    /// （推荐的本地兴趣重排在 feed 层、设置可关，只作辅助）；
    /// 朋友在官方关注流基础上本地按时间优先+关系加权。
    private var displayItems: [DYAweme] { sectionItems }

    /// 朋友排序：发布时间为主，关系只作等效时间加成
    /// （密友/特别关注 +12h > 互关 +6h > 粉丝 +3h），
    /// 新作品不会被旧的关系作品长期压住；无发布时间的保持官方顺序垫后。
    static func friendSorted(_ items: [DYAweme]) -> [DYAweme] {
        func relationBoost(_ a: DYAweme) -> Double {
            if (a.author.special ?? 0) > 0 { return 12 * 3600 }
            if a.author.follow == 2 || ((a.author.follow ?? 0) > 0 && (a.author.follower ?? 0) > 0) { return 6 * 3600 }
            if (a.author.follower ?? 0) > 0 { return 3 * 3600 }
            return 0
        }
        // 朋友只放密友（特别关注）/互关/粉丝；接口没回关系字段就不编造，
        // 宁可为空也不把普通关注塞进朋友（洋洋确认口径）。
        let pool = items.filter { relationBoost($0) > 0 }
        return pool.enumerated().sorted { x, y in
            let tx = (x.element.publishedAt ?? 0) + relationBoost(x.element)
            let ty = (y.element.publishedAt ?? 0) + relationBoost(y.element)
            if tx != ty { return tx > ty }
            return x.offset < y.offset
        }.map(\.element)
    }

    /// 互相关注判定（关注页签剔除、朋友页签保留）
    static func isMutual(_ a: DYAweme) -> Bool {
        a.author.follow == 2 || ((a.author.follow ?? 0) > 0 && (a.author.follower ?? 0) > 0)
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
                    // 洋洋大改：布局按钮下放底栏；Bilibili/YouTube 顶部
                    // 与 Netflix 海报下同口径页签行，Netflix 大海报顶到头
                    if layout != .douyin && mainTab == .home { topBar }
                    content
                }
                .opacity(mainTab == .home ? 1 : 0)
                .allowsHitTesting(mainTab == .home)
                .accessibilityHidden(!(mainTab == .home))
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
                DYBottomEdgeRevealArea(shown: bottomBarReveal.shown)
                bottomBar
                    .padding(.horizontal, 14)
                    .padding(.bottom, 22)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.22), value: hidesBottomBar)
        .ddOnChange(of: hidesBottomBar) { _, hidden in
            if hidden { DYBottomBarReveal.shared.hide() }
        }
        // 内容铺到屏幕底边，悬浮玻璃栏盖在内容上（Telegram 同款）；顶部安全区不动
        .ignoresSafeArea(.container, edges: .bottom)
        // 第十五轮追加：底部 48pt 内上滑同时识别兜底唤出（翻视频不误触）（聊天打开时不唤出）
        .modifier(DYBottomRevealSwipe(enabled: !hidesBottomBar))
        .ddOnChange(of: mainTab) { old, selected in
            // 消息/我的盖住时暂停。
            // 只在覆盖状态翻转时加/放一层：非视频页之间切换不再重复 +1（计数泄漏根因）
            let wasCovered = old == .messages || old == .mine
            let isCovered = selected == .messages || selected == .mine
            if isCovered && !wasCovered {
                DDPlayback.shared.pauseAll(reason: .cover)
                previewPlayer.stop()   // Netflix 预览一并停播释放
                heroPlayer.stop()
            } else if wasCovered && !isCovered { DDPlayback.shared.releaseCover() }
        }
        .ddOnChange(of: selectedPreviewID) { _, _ in syncPreviewPlayback() }
        .ddOnChange(of: selectedCardID) { _, _ in syncPreviewPlayback() }
        .ddOnChange(of: previewActive) { _, _ in syncPreviewPlayback() }
        .ddOnChange(of: feedLiveOn) { _, on in
            // 刚打开时已加载列表里没有直播卡（拉取时被过滤），补拉一批让它立即生效；
            // 关闭时 sectionItems 与沉浸流 task 会立即把直播卡拿掉，不用补拉。
            if on { Task { await feed.loadMore(bridge) } }
        }
        .onReceive(NotificationCenter.default.publisher(for: DDHomeLayout.homeCoveredNotification)) { _ in
            homeCovered = true
            previewPlayer.stop()
            heroPlayer.pause()
            // 进房后主页卡片 task 不取消，抓帧循环会继续抢带宽解码：全局暂停
            DDLiveFrameCover.shared.setPaused(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: DDHomeLayout.homeRevealedNotification)) { _ in
            homeCovered = false
            DDLiveFrameCover.shared.setPaused(false)
            syncPreviewPlayback()
        }
        .background(bg.ignoresSafeArea())
        .foregroundStyle(fg)
        .overlay {
            if let t = feed.toast {
                Text(t).font(.footnote.weight(.medium)).foregroundStyle(DDPalette.textPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .ddSystemGlassStatic(in: .capsule)
                    .allowsHitTesting(false)
            }
        }
        .overlay(alignment: .top) {
            // Bilibili/YouTube 刷新指示（Netflix 在海报区已有同款胶囊）
            if refreshing, layout != .douyin {
                HStack(spacing: 8) {
                    ProgressView().tint(DDPalette.textPrimary).controlSize(.small)
                    Text("刷新中").font(.footnote.weight(.semibold)).foregroundStyle(DDPalette.textPrimary)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .ddSystemGlassStatic(in: .capsule)
                .padding(.top, 54)
                .allowsHitTesting(false)
            }
        }
        .ddOnGeometryChange(for: CGFloat.self) { $0.size.width } action: { contentWidth = $0 }
        .task {
            if feed.items.isEmpty {
                _ = feed.restoreForLaunch()
            }
            // 进入软件画面加载优化（洋洋 2026-12-20）：恢复的条目先并行预取封面；
            // 首批只补一屏（18 条）就预取上图，剩余补到 36 放后台，
            // 不再等凑满 36 条、逐张串行下封面才出画面。
            prefetchCovers()
            if feed.items.count < 18 {
                await feed.loadMore(bridge, want: 18 - feed.items.count)
                prefetchCovers()
            }
            if layout == .douyin, feed.items.count < 36 {
                Task {
                    await feed.loadMore(bridge, want: 36 - feed.items.count)
                    prefetchCovers()
                }
            }
            prefetchChannelsIdle()
        }
        .modifier(DYSearchPresentation(bridge: bridge, session: $searchSession, isSplit: $searchIsSplit))
        .sheet(item: $authorTarget) { author in
            DDNavStack { DYAuthorScreen(bridge: bridge, author: author, onWeb: { u in web = DYWebTarget(url: u) }) }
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
        // 搜索扇形/底栏直达频道时，Netflix 页签同步选中同一频道，
        // 不出现页签停在全部、网格却是朋友的错位。
        homeSection = switch c {
        case .recommend: .recommend
        case .follow: .follow
        case .live: .live
        }
        selectedPreviewID = nil
        selectedCardID = nil
        previewPlayer.stop()
        ensureLoaded(c)
    }

    /// Netflix 海报下页签切换：只换网格数据，布局/海报/滚动位置都不动；
    /// 再点当前页签 = 刷新该页签（与频道再点刷新同口径）。
    private func selectHomeSection(_ section: DDHomeSection) {
        if section == homeSection {
            Task { await refresh() }
            return
        }
        previewPlayer.stop()
        // 频道切换瞬时完成（洋洋真机反馈顶部重影）：选中字号/字重/下划线
        // 不做弹簧交叉动画，否则新旧字形与搜索胶囊位移叠帧成双影。
        var tx = Transaction(); tx.disablesAnimations = true
        withTransaction(tx) {
            homeSection = section
            selectedPreviewID = nil
            selectedCardID = nil
        }
        channel = section.channel
        ensureLoaded(channel)
    }

    /// 空闲预取关注/直播第一页（洋洋 2026-12-22 加载提速，直播重点）：
    /// 推荐首屏出来后延迟、两路并行后台拉（只拉空的，不抢首屏），
    /// 切过去直接有数据；直播再预抓前几间真实帧。低内存档延迟
    /// 拉长、预抓减量，防老机型抢带宽/发热（降级不砍功能）。
    private func prefetchChannelsIdle() {
        guard !channelsPrefetched else { return }
        channelsPrefetched = true
        Task { @MainActor in
            try? await ddSleep(seconds: DDCompatPerf.isLowMemory ? 2.5 : 1.2)
            // 两路并行，但模型都是 @MainActor：async let 闭包非隔离，
            // 直接碰 items/loading 会报 actor 隔离错误（run #57）。
            // 用 withTaskGroup + addTask { @MainActor }，并行口径不变。
            let holder = followHolder
            let live = liveModel
            let b = bridge
            await withTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor in
                    let m = holder.model(b)
                    if m.items.isEmpty, !m.loading { await m.refresh() }
                }
                group.addTask { @MainActor in
                    if live.rooms.isEmpty, !live.loading {
                        await live.load(b)
                    }
                }
            }
            prefetchLiveFrames()
        }
    }

    /// 预抓直播前几间真实帧进缓存（只抓大概率可见的；并发上限在
    /// DDLiveFrameCover 内，与列表同缓存），切到直播/滚到时直接上图。
    /// 低内存档只抓 3 间，标准档 4 间。
    private func prefetchLiveFrames() {
        // 静态封面模式列表不抓帧：预抓整体停用（回退改开关即恢复）
        guard !DDLiveCoverMode.useStaticCover else { return }
        let count = DDCompatPerf.isLowMemory ? 3 : 4
        let lives = liveModel.rooms.prefix(count).map { room in
            DYAweme.FeedLive(roomID: room.id, webRid: room.webRid, title: room.title,
                             owner: room.owner, avatar: room.avatar, cover: nil,
                             viewers: room.viewers, hls: room.hls, flv: room.flv ?? [:],
                             portrait: room.portrait, def: room.def,
                             ownerSec: room.ownerSec, ownerUID: room.ownerUID,
                             ownerFollow: room.ownerFollow)
        }
        guard !lives.isEmpty else { return }
        Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                for live in lives {
                    group.addTask { @MainActor in
                        _ = await DDLiveFrameCover.shared.frame(for: live)
                    }
                }
            }
        }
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
            // refresh 而非 loadMore：失败后 hasMore 已关，loadMore 不会再拉。
            // 朋友页不能只看关注流第一页：第一页全是普通关注时继续翻，
            // 直到刷出关系作品、官方到底，或本轮页数上限。正在加载也排队等，
            // 不因切页签时机错过补拉。
            Task {
                while m.loading { try? await ddSleep(milliseconds: Double(100)) }
                if m.items.isEmpty { await m.refresh() }
                if homeSection == .friends { await primeFriends() }
            }
        case .live:
            if liveModel.rooms.isEmpty, !liveModel.loading {
                Task { await liveModel.load(bridge); prefetchLiveFrames() }
            } else {
                prefetchLiveFrames()
            }
        }
    }

    private func refresh() async {
        // 全频道共用 refreshing 闸门+指示：以前只有推荐有，关注/直播下拉
        // 无转圈无提示，数据没变时看起来就是「无反应」（洋洋 2026-12-21）。
        guard !refreshing else { return }
        if channel == .recommend, feed.offlinePlayback {
            feed.showToast("离线播放中，联网后可刷新")
            return
        }
        refreshing = true
        defer { refreshing = false }
        stalledChannels.remove(channel)
        switch channel {
        case .recommend:
            // 真拉官方新一批（先要 18 条换掉首屏，替换后再补到 36）；
            // 以前一口气要 36 条全新，官方回同批就被排除排空、误报刷新失败。
            guard let replacement = try? await feed.prepareRefresh(bridge, want: 18),
                  !replacement.items.isEmpty else {
                feed.showToast("刷新失败，已保留当前内容")
                return
            }
            previewPlayer.stop()
            selectedPreviewID = nil
            selectedCardID = nil
            feed.replaceRecommendations(with: replacement)
            if feed.items.count < 36 {
                await feed.loadMore(bridge, want: 36 - feed.items.count)
            }
            prefetchCovers()
            feed.showToast("已刷新")
            if layout == .douyin { pickHeroVideo(force: true) }
        case .follow:
            let m = followHolder.model(bridge)
            let before = m.items.first?.id
            await m.refresh()
            // 朋友补拉放后台：第一页回来就结束刷新指示，不等串行翻满
            // 一屏才报「已刷新」（洋洋 2026-12-22 刷新慢）；补拉中
            // friendsPriming 仍让空状态显示加载中，不误报真没有。
            if homeSection == .friends { Task { await primeFriends() } }
            if m.error != nil, m.items.first?.id == before {
                feed.showToast("刷新失败，已保留当前内容")
            } else {
                feed.showToast("已刷新")
            }
        case .live:
            let before = liveModel.rooms.first?.id
            await liveModel.load(bridge, reset: true)
            if liveModel.error != nil, liveModel.rooms.first?.id == before {
                feed.showToast("刷新失败，已保留当前内容")
            } else {
                feed.showToast("已刷新")
            }
        }
    }

    /// 朋友页补拉：关注流第一页可能全是普通关注，关系作品在后面几页。
    /// 连续翻到 6 条朋友作品（时间线一屏约 2 条，够 3 屏）/ 官方到底 /
    /// 本轮 8 页上限；真没有才显示空状态。以前翻满 12 条才停，刷新久等。
    private func primeFriends() async {
        guard homeSection == .friends, !friendsPriming else { return }
        let m = followHolder.model(bridge)
        guard Self.friendSorted(m.items).count < 6, m.hasMore, m.error == nil else { return }
        friendsPriming = true
        defer { friendsPriming = false }
        var pages = 0
        while homeSection == .friends,
              Self.friendSorted(m.items).count < 6,
              m.hasMore, m.error == nil, pages < 8 {
            let before = m.items.count
            _ = await m.loadMore()
            pages += 1
            if m.items.count <= before { break }
        }
        if !sectionItems.isEmpty { prefetchCovers() }
    }

    /// 滚到接近底部时触发（卡片 onAppear 调用）：节流 1.5 秒、加载中不重入、
    /// 本次零增长（到底/全重复/失败）就停自动加载，底部出现重试按钮，不无限打接口。
    private func loadMoreCurrent(force: Bool = false) async {
        let c = channel
        guard !channelLoading else { return }
        if !force {
            guard !stalledChannels.contains(c),
                  Date().timeIntervalSince(lastLoadMoreAt) > (c == .follow ? 0.4 : 1.5) else { return }
        }
        lastLoadMoreAt = Date()
        let before = displayItems.count
        let followBefore = followHolder.model(bridge).items.count
        switch c {
        case .recommend:
            await feed.loadMore(bridge, want: 18)
        case .follow:
            let m = followHolder.model(bridge)
            if force, !m.hasMore, m.error != nil { m.hasMore = true }
            _ = await m.loadMore()
            // 朋友页：这一页没刷出关系作品不等于没有，继续翻几页找；
            // 关注页同理避免一页全互关时误判到底。
            var extraPages = 0
            while displayItems.count <= before, m.hasMore, m.error == nil, extraPages < 6 {
                let pageBefore = m.items.count
                _ = await m.loadMore()
                extraPages += 1
                if m.items.count <= pageBefore { break }
            }
        case .live:
            await liveModel.load(bridge)
        }
        if displayItems.count > before {
            stalledChannels.remove(c)
            prefetchCovers()
        } else if c == .follow, followHolder.model(bridge).hasMore,
                  followHolder.model(bridge).items.count > followBefore {
            // 关注流还在增长、只是本轮没刷出当前页签作品：不判停，
            // 下拉/滚到底还能继续翻，不把「还没刷到」当「真没有」。
            stalledChannels.remove(c)
        } else if !channelLoading {
            stalledChannels.insert(c)
        }
    }

    /// 卡片滑到倒数第 4 张就提前拉下一批，滚到底时已经备好；
    /// 朋友/直播时间线行高（一屏约 2 条），提前到倒数第 8 条触发，
    /// 不等滚到底才开始串行翻页、底部「加载中」久等（洋洋 2026-12-22）。
    private func cardAppeared(index: Int) {
        let lookahead = (homeSection == .friends || homeSection == .live) ? 8 : 4
        guard index >= displayItems.count - lookahead else { return }
        Task { await loadMoreCurrent() }
    }

    /// 预取首屏封面（降采样管线），滚到时直接上图不黑块等待。
    /// 并行预取（解码并发上限在 ImageCache 内）：以前逐张串行 await，
    /// 首屏几十张封面一张接一张下，画面逐个冒出来。
    /// 时间线大图展示/预取同像素：标准 900，低内存 720。
    private var timelinePixel: Int { DDCompatPerf.isLowMemory ? 720 : 900 }

    private func prefetchCovers() {
        // 与展示同尺寸才命中同一缓存键；只预取首屏附近，不整表抢解码。
        // 大海报是随机视频，只预取当前条封面垫底，不抢解码
        let heroURLs = heroVideoItem?.coverURLs.first.map { [$0] } ?? []
        // 时间线大图按展示像素预取（与 DDTimelineRow 同缓存键），以前只预取
        // 420 缩略图，滚到时还要重下大图；头像 144 一并预取。
        // 低内存首批只备 6 条（标准 8 条）。
        let timeline = homeSection == .friends || homeSection == .live
        let timelineCount = DDCompatPerf.isLowMemory ? 6 : 8
        let posterURLs = displayItems.prefix(timeline ? timelineCount : 18).compactMap { $0.coverURLs.first }
        let avatarURLs = timeline ? displayItems.prefix(timelineCount).compactMap { $0.author.avatar.flatMap(URL.init(string:)) } : []
        let posterPixel = timeline ? timelinePixel : 420
        let heroPixel = 1080
        Task.detached(priority: .userInitiated) {
            await withTaskGroup(of: Void.self) { group in
                for u in heroURLs {
                    group.addTask { _ = await ImageCache.shared.loadThumb(u, maxPixel: heroPixel) }
                }
                for u in posterURLs {
                    group.addTask { _ = await ImageCache.shared.loadThumb(u, maxPixel: posterPixel) }
                }
                for u in avatarURLs {
                    group.addTask { _ = await ImageCache.shared.loadThumb(u, maxPixel: 144) }
                }
            }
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
        previewPlayer.stop()
        DDRecommendRanker.shared.recordClick(item)
        if let live = item.live {
            DDHomeLayout.pendingLiveRoom = live.room
            onImmersive("live", live.roomID)
            return
        }
        // 第十轮：不再走单独的列表播放器（第九轮外层叠 chrome 看不出统一），
        // 直接进抖音沉浸页本体并定位到这条，返回时主页常驻底层、滚动位置不丢。
        // 分类搜索兜底来的视频不在推荐流里：插到流首，沉浸页才能定位到它
        if channel == .recommend, !feed.items.contains(where: { $0.id == item.id }) {
            feed.items.insert(item, at: 0)
        }
        if channel == .follow { DDHomeLayout.pendingFollowItem = item }
        lastPlayedID = item.id
        onImmersive(channel.rawValue, item.id)
    }

    /// 点标题切换预览：选中即封面原地静音播放+标题滚动，再点同一标题收起停播。
    private func toggleCardPreview(_ item: DYAweme) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            selectedCardID = selectedCardID == item.id ? nil : item.id
        }
    }

    // MARK: 顶栏（第十四轮追加：除左上角界面模式按钮不动，其他全部去掉；
    // 主页默认为推荐，朋友/直播由搜索扇形直达）

    /// Bilibili/YouTube 顶部：与 Netflix 海报下同一行
    /// （推荐/关注/朋友/直播左对齐 + 右侧搜索框）。
    private var topBar: some View {
        homeSectionTabs
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background(bg)
    }

    @ViewBuilder
    private var content: some View {
        channelContent
            .overlay(alignment: .top) {
                DDPullPlayOverlay(box: pullPlayBox, refreshing: refreshing)
            }
    }

    @ViewBuilder
    private var channelContent: some View {
        // Netflix：海报+四页签常驻，某页签空/加载中只在页签下方提示，
        // 整页不被空状态替换（否则朋友为空时连切回全部的页签都没了）。
        if layout == .douyin {
            homeScroll
        } else if displayItems.isEmpty {
            // 空状态也要能下拉刷新（朋友页不放重试按钮，下拉就是重试）
            ScrollView {
                VStack(spacing: 12) {
                    if sectionLoading {
                        ProgressView().tint(fg)
                        Text(loadingText).font(.footnote).foregroundStyle(subFg)
                    } else {
                        Text(sectionError ?? emptyText).font(.footnote).foregroundStyle(subFg)
                            .multilineTextAlignment(.center).padding(.horizontal, 32)
                        if homeSection != .friends {
                            Button("重试") { retry() }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(layout.accent)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 180)
            }
            .ddScrollBounceBehavior(.always, axes: .vertical)
            .refreshable { await Task { await refresh() }.value }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            homeScroll
        }
    }

    private var homeScroll: some View {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        // 下拉兜底探针（高 0.5 不占版式）：报内容顶部偏移
                        Color.clear.frame(height: 0.5)
                            .background {
                                GeometryReader { geo in
                                    Color.clear.preference(
                                        key: DDHomePullOffsetKey.self,
                                        value: geo.frame(in: .named("\(DDBrand.id).homeScroll")).minY)
                                }
                            }
                        layoutContent
                        loadMoreSentinel
                    }
                }
                .coordinateSpace(name: "\(DDBrand.id).homeScroll")
                // 非 Netflix 每频道一份滚动位置；Netflix 切页签只换网格，
                // 海报与滚动位置保持不动（统一布局）
                .id(layout == .douyin ? "netflix" : channel.rawValue)
                // 内容不满一屏（直播/朋友条数少）也要能下拉回弹触发刷新
                .ddScrollBounceBehavior(.always, axes: .vertical)
                // 非结构化 Task：refreshable 任务被翻页/重建取消时不连带掐掉
                // 正在拉的官方请求（以前取消即静默失败、无任何反应）
                .refreshable { await Task { await refresh() }.value }
                // 下拉兜底：海报横滑层/嵌套滚动吞掉 refreshable 时，
                // 外层偏移量拉过阈值直接触发同一次 refresh()，锁防重复。
                .onPreferenceChange(DDHomePullOffsetKey.self) { offset in
                    pullPlayBox.set(offset)
                    if offset < 12 { pullArmed = true }
                    if offset > 72, pullArmed, !refreshing {
                        pullArmed = false
                        Task { await refresh() }
                    }
                }
                // 滚动中暂停新抓帧，停稳再抓可见卡，滚动不被拖卡
                // （iOS 18+ 走 onScrollPhaseChange，旧系统拖动手势近似，见 DDCompatD）
                .ddOnScrollInteractingChanged { scrolling in
                    DDLiveFrameCover.shared.setScrollPaused(scrolling)
                }
                .ddOnChange(of: lastPlayedID) { _, id in
                    if let id, layout != .douyin { withAnimation { proxy.scrollTo(id, anchor: .center) } }
                }
                // 点选/预览不自动滚动整页：上方每日推荐封面保持不动，
                // 预览卡就在选中行下方原地生成（洋洋追加）
            }
    }

    private var loadingText: String {
        switch homeSection {
        case .recommend: "正在刷推荐…"
        case .friends: "加载朋友…"
        case .follow: "加载关注…"
        case .live: "加载直播…"
        }
    }

    private var emptyText: String {
        switch homeSection {
        case .recommend: "暂时没有推荐"
        case .friends: "朋友还没有新作品"
        case .follow: "关注的人还没有新作品"
        case .live: "暂时没有直播"
        }
    }

    @ViewBuilder
    private var layoutContent: some View {
        // 洋洋 2026-12-21：朋友/直播三布局统一改朋友圈时间线排版
        // （头像左+名字、文案、媒体大图、来源/时间、分隔线）；
        // 推荐/关注排版不变。Netflix 仍保留海报+页签，只换页签下方列表。
        if layout == .ins {
            insList
        } else if homeSection == .friends || homeSection == .live {
            if layout == .douyin { ncatHome } else { timelineList }
        } else {
            switch layout {
            case .youtube: youtubeList
            case .bilibili: bilibiliGrid
            case .ins: insList
            case .douyin:
                // Netflix 统一布局：推荐/关注都在大海报下同一网格，
                // 数据按页签取（sectionItems）。
                ncatHome
            }
        }
    }

    /// 朋友/直播时间线（三布局共用）：单列逐条，点按走原 open()——
    /// 朋友点视频进全屏沉浸定位该条，直播整间交接进本间不串房。
    private var timelineList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(sectionItems.enumerated()), id: \.element.id) { index, item in
                DDStableContent(key: [item.id, item.cover ?? "", item.desc,
                                      item.author.name, item.liveViewersText ?? "",
                                      String(Int(item.publishedAt ?? 0)), item.live?.roomID ?? "",
                                      item.live?.def ?? ""]) {
                    DDTimelineRow(item: item, fg: fg, subFg: subFg,
                                  mediaPixel: timelinePixel,
                                  action: { open(item) })
                }
                .equatable()
                .id(item.id)
                .onAppear { cardAppeared(index: index) }
            }
        }
        .padding(.top, 4)
        // Netflix 海报页外层已留底栏净空；Bilibili/YouTube 自己留
        .padding(.bottom, layout == .douyin ? 0 : Self.floatingBarClearance)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("douyin.home.timeline.\(homeSection.rawValue)")
    }

    private var loadMoreSentinel: some View {
        VStack(spacing: 8) {
            if channelLoading {
                ProgressView().tint(subFg)
                Text("加载中…").font(.footnote).foregroundStyle(subFg)
            } else if stalledChannels.contains(channel), homeSection != .friends {
                Text(channel == .recommend ? "暂时没刷到更多" : "没有更多了")
                    .font(.footnote).foregroundStyle(subFg)
                Button("再试一次") { Task { await loadMoreCurrent(force: true) } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(layout.accent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .onAppear {
            // 第十六轮横向行没有逐卡 onAppear，滚到底部哨兵补下一批；
            // 朋友/直播时间线三布局都走哨兵兜底，不漏触发。
            if layout == .douyin || homeSection == .friends || homeSection == .live {
                Task { await loadMoreCurrent() }
            }
        }
    }


    // MARK: 布局四 Ins 故事大卡（洋洋 2026-12-23）
    /// 顶部故事圈：关注/朋友真实头像（关注流作者去重），点开该作者最新作品精确交接；
    /// 下方大卡片一条条刷，点封面全屏、点文案静音预览。四页签同口径，数据走 sectionItems。
    private var storyItems: [DYAweme] {
        var seen = Set<String>()
        return followHolder.model(bridge).items.filter { item in
            let key = item.author.secUid ?? item.author.uid ?? item.author.name
            return !key.isEmpty && seen.insert(key).inserted
        }.prefix(30).map { $0 }
    }

    private var insList: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if !storyItems.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(storyItems) { item in
                            Button { open(item) } label: {
                                VStack(spacing: 5) {
                                    DDLayoutAvatar(url: item.author.avatar, size: 58)
                                        .padding(3)
                                        .overlay {
                                            Circle().stroke(
                                                LinearGradient(colors: [.orange, .pink, .purple],
                                                               startPoint: .bottomLeading, endPoint: .topTrailing),
                                                lineWidth: 2.5)
                                        }
                                    Text(item.author.name)
                                        .font(.caption2).foregroundStyle(fg)
                                        .lineLimit(1).frame(width: 64)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.author.name)
                            .accessibilityHint("点开最新作品")
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                }
                Rectangle().fill(DDPalette.separator).frame(height: 0.5)
            }
            ForEach(Array(displayItems.enumerated()), id: \.element.id) { index, item in
                DDStableContent(key: [item.id, String(selectedCardID == item.id),
                                      String(previewPlayer.ready && previewPlayer.currentID == item.id),
                                      String(item.stats.digg), String(item.stats.comment),
                                      String(item.stats.collect), String(item.stats.share),
                                      item.cover ?? "", item.author.name]) {
                    DDInsCard(item: item, fg: fg, subFg: subFg,
                              titleActive: selectedCardID == item.id,
                              previewPlayer: previewPlayer,
                              action: { open(item) },
                              authorAction: { authorTarget = item.author },
                              titleAction: { toggleCardPreview(item) })
                }
                .equatable()
                .id(item.id)
                .onAppear { cardAppeared(index: index) }
                .onDisappear { if selectedCardID == item.id { selectedCardID = nil } }
            }
        }
        .padding(.top, 2)
        .padding(.bottom, Self.floatingBarClearance)
        .frame(maxWidth: 760)
        .frame(maxWidth: .infinity)
        .onAppear { ensureLoaded(.follow) }
        .accessibilityIdentifier("douyin.home.ins")
    }

    // MARK: YouTube 单列大卡

    private var youtubeList: some View {
        LazyVStack(spacing: 22) {
            ForEach(Array(displayItems.enumerated()), id: \.element.id) { index, item in
                // equatable 隔离（轻哩 StableContent 思路）：key 不变不重建整卡，
                // 父页滚动/选中态变化不再惊动整屏卡片；选中态进 key 保闭包新鲜
                DDStableContent(key: [item.id, String(selectedCardID == item.id),
                                      String(previewPlayer.ready && previewPlayer.currentID == item.id),
                                      String(item.stats.digg), String(item.stats.collect),
                                      String(item.stats.share), item.cover ?? ""]) {
                    DDYouTubeCard(item: item, fg: fg, subFg: subFg,
                                  titleActive: selectedCardID == item.id,
                                  previewPlayer: previewPlayer,
                                  action: { open(item) },
                                  titleAction: { toggleCardPreview(item) })
                }
                .equatable()
                    .id(item.id)
                    .onAppear { cardAppeared(index: index) }
                    .onDisappear { if selectedCardID == item.id { selectedCardID = nil } }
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
                DDStableContent(key: [item.id, String(selectedCardID == item.id),
                                      String(previewPlayer.ready && previewPlayer.currentID == item.id),
                                      String(item.stats.digg), String(item.stats.collect),
                                      String(item.stats.share), item.cover ?? ""]) {
                    DDBilibiliCard(item: item, fg: fg, subFg: subFg, accent: layout.accent,
                                   titleActive: selectedCardID == item.id,
                                   previewPlayer: previewPlayer,
                                   action: { open(item) },
                                   titleAction: { toggleCardPreview(item) })
                }
                .equatable()
                    .id(item.id)
                    .onAppear { cardAppeared(index: index) }
                    .onDisappear { if selectedCardID == item.id { selectedCardID = nil } }
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 4)
        .padding(.bottom, Self.floatingBarClearance)
    }


    // MARK: 第十六轮追加动效（只用 transform/opacity，不触发重排，保第十五轮流畅度）

    /// 封面/缩略图按压缩放回弹
    private struct DDPressScaleButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .scaleEffect(configuration.isPressed ? 0.95 : 1)
                .opacity(configuration.isPressed ? 0.88 : 1)
                .animation(.spring(response: 0.14, dampingFraction: 0.85), value: configuration.isPressed) // 按压即时反馈
        }
    }

    // MARK: Netflix 一级界面（第二十一轮追加重排）

    /// 每日推荐轮播（大海报）+ 海报下全部/推荐/朋友/直播四页签，
    /// 四页签统一同一缩略图网格布局（洋洋追加）。
    /// 点缩略图封面在该行下方生成对应视频预览（封面/标题/作者/数据），
    /// 下方预览静音自动播放循环，点下方预览进入全屏沉浸；再点同一缩略图收起并停播。
    /// 预览只在 Netflix 主页露在最上面时播：切 tab/频道/布局、搜索/作者/网页
    /// 盖住、沉浸页盖住、退后台，任一发生都停并释放，不后台白解码。
    private var previewActive: Bool {
        // Netflix 下方预览卡 / Bilibili·YouTube 点标题原地预览，共用同一播放器只播一条
        mainTab == .home
            && !homeCovered && scenePhase == .active
            && searchSession == nil && authorTarget == nil && web == nil
    }

    private func syncPreviewPlayback() {
        let id = layout == .douyin ? selectedPreviewID : selectedCardID
        guard previewActive, let id,
              let item = sectionItems.first(where: { $0.id == id }) else {
            previewPlayer.stop()
            syncHeroPlayback()
            return
        }
        heroPlayer.pause() // 预览卡接管唯一一路解码，海报让路
        previewPlayer.start(item)
    }

    // MARK: Netflix 大海报随机视频（洋洋 2026-12-22）

    /// 只选小画幅横屏（洋洋原话：找小画幅视频放上面，大画幅
    /// 竖屏不要裁剪硬塞）：宽高比 1.25~2.4（约 5:4~21:9，
    /// 含 4:3/16:9），竖屏/方屏/超宽一律不抽，画面完整显示。
    static func isHeroLandscape(_ item: DYAweme) -> Bool {
        item.live == nil && item.images.isEmpty
            && item.videoAspect >= 1.25 && item.videoAspect <= 2.4
            && DDNetflixPreviewPlayer.url(for: item) != nil
    }

    /// 全池随机抽一条（学 guo一下「随机一部」）：每次现拉一批
    /// 全新推荐再随机选，不只从首页已加载几排抽。横屏在推荐流
    /// 里占比低，最多深拉 4 批；仍没抽到只回退已加载里的横屏，
    /// 绝不拿竖屏裁剪凑数。当前条播到新条到货才切换，不闪空。
    private func pickHeroVideo(force: Bool = false) {
        guard !heroDrawing else { return }
        guard force || Date().timeIntervalSince(heroLastDraw) > 0.8 else { return }
        heroLastDraw = Date()
        heroDrawing = true
        Task { @MainActor in
            defer { heroDrawing = false }
            for _ in 0..<4 {
                guard let page = try? await bridge.fetchFeed() else { break }
                let usable = feed.allowedRecommendations(page.items).filter(Self.isHeroLandscape)
                let fresh = usable.filter { $0.id != heroVideoItem?.id && !heroPlayedIDs.contains($0.id) }
                if let pick = (fresh.isEmpty ? usable.filter { $0.id != heroVideoItem?.id } : fresh).randomElement() {
                    commitHero(pick)
                    return
                }
            }
            let loaded = feed.items.filter(Self.isHeroLandscape)
            let fresh = loaded.filter { $0.id != heroVideoItem?.id && !heroPlayedIDs.contains($0.id) }
            if let pick = (fresh.isEmpty ? loaded.filter { $0.id != heroVideoItem?.id } : fresh).randomElement() {
                commitHero(pick)
                feed.showToast("网络没抽到，先从首页抽了一条横屏")
            } else if heroVideoItem == nil {
                feed.showToast("没抽到横屏视频，点一下再试")
            }
        }
    }

    private func commitHero(_ pick: DYAweme) {
        heroVideoItem = pick
        heroPlayedIDs.insert(pick.id)
        if heroPlayedIDs.count > 40 { heroPlayedIDs = [pick.id] }
        syncHeroPlayback()
    }

    /// 海报只在 Netflix 主页露面、无预览卡接管、无覆盖层时播；
    /// 滚出/切 tab/进沉浸/退后台暂停保留缓冲。播放器本身无声，
    /// 界面不出现任何相关字样（洋洋要求）。
    private func syncHeroPlayback() {
        guard layout == .douyin, previewActive, heroVisible,
              selectedPreviewID == nil, let item = heroVideoItem else {
            heroPlayer.pause()
            return
        }
        heroPlayer.start(item)
    }

    private var rowSignature: String {
        "\(feed.items.count)|\(feed.items.prefix(12).map(\.id).joined(separator: ","))|\(feed.items.last?.id ?? "")"
    }

    /// 当前页签数据（三布局共用）：官方顺序优先，本地只做朋友排序。
    private var sectionItems: [DYAweme] {
        let follow = followHolder.model(bridge).items
        let live = liveModel.rooms
        let followSig = follow.prefix(24).map { "\($0.id):\($0.author.follow ?? -1)/\($0.author.follower ?? -1)/\($0.author.special ?? -1):\(Int($0.publishedAt ?? 0))" }.joined(separator: ",")
        let sig = "\(homeSection.rawValue)|\(feedLiveOn)|\(rowSignature)|\(follow.count)|\(followSig)|\(follow.last?.id ?? "")|\(live.count)|\(live.first?.id ?? "")|\(live.last?.id ?? "")"
        if rowCache.sectionSignature == sig { return rowCache.sectionItems }
        var seen = Set<String>()
        let items: [DYAweme]
        switch homeSection {
        case .recommend:
            // 推荐网格跟随「推荐里插入直播间」开关：关（默认）不含直播，
            // 旧缓存残留的直播卡也在这里挡住；开才显示官方插入的直播间
            items = feed.items.filter { (feedLiveOn || $0.live == nil) && seen.insert($0.id).inserted }
        case .friends:
            items = Self.friendSorted(follow.filter { seen.insert($0.id).inserted })
        case .follow:
            // 关注 = 全部关注剔除互相关注（互关归朋友页签）
            items = follow.filter { !Self.isMutual($0) && seen.insert($0.id).inserted }
        case .live:
            items = live.map(\.asCardAweme)
        }
        rowCache.sectionSignature = sig
        rowCache.sectionItems = items
        return items
    }

    private var sectionLoading: Bool {
        switch homeSection {
        case .recommend: feed.loading
        case .friends: followHolder.model(bridge).loading || friendsPriming
        case .follow: followHolder.model(bridge).loading
        case .live: liveModel.loading
        }
    }

    private var sectionError: String? {
        switch homeSection {
        case .recommend: feed.error
        case .friends, .follow: followHolder.model(bridge).error
        case .live: liveModel.error
        }
    }

    /// 统一页签行：推荐 / 关注 / 朋友 / 直播左对齐 + 右侧搜索框。
    /// 选中大字加粗 + 红色下划条（贴原「全部」选中观感），未选中灰字。
    private var homeSectionTabs: some View {
        HStack(alignment: .center, spacing: 20) {
            ForEach(DDHomeSection.allCases, id: \.rawValue) { section in
                let selected = section == homeSection
                Button { selectHomeSection(section) } label: {
                    VStack(spacing: 5) {
                        Text(section.title)
                            .font(selected ? .title3.weight(.bold) : .subheadline.weight(.medium))
                            .foregroundStyle(selected ? fg : subFg)
                        Capsule()
                            .fill(selected ? Color.red : Color.clear)
                            .frame(width: 22, height: 3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(section.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("douyin.home.section.\(section.rawValue)")
            }
            Spacer(minLength: 8)
            // 右侧搜索框：点击跳搜索页
            Button {
                DYBottomBarReveal.shared.hide()
                DYSearchSession.transition { searchSession = DYSearchSession() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass").font(.footnote.weight(.semibold))
                    Text("搜索").font(.subheadline)
                }
                .foregroundStyle(subFg)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            // 搜索胶囊去重影（与消息页搜索同口径）：不用 hero 真采样玻璃
            // （glassEffect + 三层折射描边 + 阴影叠层，静止也有双层描边感），
            // 改不透明实色 + 单层 1pt 描边，深浅色跟随系统。
            .background(Capsule().fill(DDPalette.card))
            .overlay { Capsule().stroke(DDPalette.glassStroke, lineWidth: 1).allowsHitTesting(false) }
            .accessibilityLabel("搜索")
            .accessibilityIdentifier("douyin.home.searchBox")
        }
        .padding(.horizontal, 16)
        // 三布局页签行同高：Bilibili/YouTube 顶部与 Netflix 海报下完全一致
        .frame(height: 44)
        // 页签行对频道切换零动画：选中态一帧到位，不留祖先动画叠帧。
        .animation(nil, value: homeSection)
        .accessibilityIdentifier("douyin.home.sections")
    }

    @ViewBuilder
    private var ncatHome: some View {
        ZStack(alignment: .top) {
            LazyVStack(alignment: .leading, spacing: 16) {
                heroCarousel
                    .animation(nil, value: selectedPreviewID)
                homeSectionTabs
                if sectionItems.isEmpty {
                    VStack(spacing: 12) {
                        if sectionLoading {
                            ProgressView().tint(fg)
                            Text(loadingText).font(.footnote).foregroundStyle(subFg)
                        } else {
                            Text(sectionError ?? emptyText)
                                .font(.footnote).foregroundStyle(subFg)
                                .multilineTextAlignment(.center).padding(.horizontal, 32)
                            // 朋友页真没有就只显示「朋友还没有新作品」，
                            // 不放重试按钮；要重试下拉刷新即可。
                            if homeSection != .friends {
                                Button("重试") { retry() }
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(layout.accent)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else if homeSection == .friends || homeSection == .live {
                    timelineList
                } else {
                    thumbRows
                }
            }
            .padding(.bottom, Self.floatingBarClearance)
            if refreshing {
                HStack(spacing: 8) {
                    ProgressView().tint(DDPalette.textPrimary).controlSize(.small)
                    Text("刷新中").font(.footnote.weight(.semibold)).foregroundStyle(DDPalette.textPrimary)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .ddSystemGlassStatic(in: .capsule)
                .padding(.top, 54)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.25), value: refreshing)
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: selectedPreviewID)
        .onAppear {
            if !homeAppeared {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.85)) { homeAppeared = true }
            }
            if heroVideoItem == nil { pickHeroVideo(force: true) } else { syncHeroPlayback() }
        }
    }

    /// 缩略图按行排（手机 3 列）：选中项所在行下方插入预览卡。
    private var thumbRows: some View {
        let columns = contentWidth > 900 ? 6 : (contentWidth > 640 ? 5 : 3)
        let items = sectionItems
        // 分行结果缓存：主页 body 每轮重算（选中/刷新/预览就绪）以前都把整表
        // 重新切行复制一遍，条数越刷越多越贵；数据签名+列数没变就复用。
        let rowsSig = "\(homeSection.rawValue)|\(rowSignature)|\(columns)|\(items.count)|\(items.first?.id ?? "")|\(items.last?.id ?? "")"
        if rowCache.rowsSignature != rowsSig {
            rowCache.rowsSignature = rowsSig
            rowCache.rows = stride(from: 0, to: items.count, by: columns).map {
                Array(items[$0..<min($0 + columns, items.count)])
            }
        }
        let rows = rowCache.rows
        return LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                HStack(alignment: .top, spacing: 10) {
                    // 按条给身份：数据换位/切选时封面状态不串到下一条（封面未跟上）
                    ForEach(row) { item in thumbCell(item).id(item.id) }
                    if row.count < columns {
                        ForEach(0..<(columns - row.count), id: \.self) { _ in
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .onAppear {
                    if rowIndex >= rows.count - 2 { Task { await loadMoreCurrent() } }
                }
                if let selected = row.first(where: { $0.id == selectedPreviewID }) {
                    previewCard(selected)
                        .padding(.horizontal, 16)
                        // 联动：按条给身份，切选时旧卡收、新卡从选中行下方
                        // 缩放展开（锚点在顶边，贴着选中行长出来），不硬切
                        .id("netflix.preview.\(selected.id)")
                        .transition(.scale(scale: 0.96, anchor: .top)
                            .combined(with: .opacity))
                }
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.86), value: selectedPreviewID)
        .accessibilityIdentifier("douyin.home.thumbs")
    }

    private func thumbCell(_ item: DYAweme) -> some View {
        let selected = item.id == selectedPreviewID
        return Button {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.86)) {
                selectedPreviewID = selected ? nil : item.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                DDLayoutCover(item: item, maxPixel: 420, aspect: 3 / 4, completeFrame: true)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(selected ? Color.red : .clear, lineWidth: 2.5)
                    }
                    // 第二十三轮（洋洋）：封面不放点赞量，只留右下时长
                    .overlay(alignment: .bottomTrailing) {
                        DDDurationBadge(item: item).fixedSize().padding(5)
                    }
                // 洋洋 2026-12-20：标题不要滚动，也不要一行截成「黑龙江…」；
                // 固定两行完整换行显示（超长才尾部省略），同排等高对齐。
                Text(item.cardTitle)
                    .font(.caption.weight(.medium)).foregroundStyle(fg)
                    .multilineTextAlignment(.leading)
                    .ddLineLimitReserving(2)
                    .truncationMode(.tail)
                    // 洋洋 2026-12-20 深查：标题左右各留 2pt 字面安全边，
                    // 《等首字字形不再贴边；强制按列宽换行，不横向溢出。
                    .padding(.horizontal, 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 不再整格 clipped：选中放大 1.04 后会被 Button 框裁掉标题首尾字
            // （截图里选中项标题左缘被切的根源）；封面自身已有 clipShape。
            .contentShape(Rectangle())
            // 联动：选中项抬起放大、其余略压暗，焦点与下方预览卡连成一体；
            // 只动 scale/opacity 合成层，不触发网格重排
            .scaleEffect(selected ? 1.04 : 1)
            .opacity(selectedPreviewID == nil || selected ? 1 : 0.72)
            .zIndex(selected ? 1 : 0)
            .animation(.spring(response: 0.38, dampingFraction: 0.82), value: selectedPreviewID)
        }
        .buttonStyle(DDPressScaleButtonStyle())
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(item.cardTitle)
        .accessibilityHint(selected ? "已选中，下方预览点开全屏" : "点选在下方生成预览")
        .accessibilityIdentifier("douyin.home.thumb.\(item.id)")
    }

    /// 下方预览：视频静音自动播放（循环）+ 标题/作者/官方数据，
    /// 整卡点开进全屏沉浸（带声音，按原静音设置），点开前先停预览释放解码。
    private func previewCard(_ item: DYAweme) -> some View {
        let playable = DDNetflixPreviewPlayer.url(for: item) != nil
        return Button {
            previewPlayer.stop()
            open(item)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    // 与缩略图同尺寸命中同一缓存，点选当帧就是这条的封面；
                    // 整块按条给身份，切选不复用上一条的封面/画面层状态
                    DDLayoutCover(item: item, maxPixel: 420, aspect: 3 / 4, completeFrame: true)
                    if playable {
                        DDNetflixPreviewLayer(player: previewPlayer.player) {
                            previewPlayer.markReady(id: item.id)
                        }
                        .opacity(previewPlayer.ready && previewPlayer.currentID == item.id ? 1 : 0)
                        .animation(.easeIn(duration: 0.2), value: previewPlayer.ready)
                    }
                }
                .frame(width: 128, height: 171)
                .id(item.id)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                // 洋洋 2026-12-20：预览照常静音播放，左上角不放「静音预览」徽标。
                .overlay(alignment: .center) {
                    if !playable {
                        Image(systemName: "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(DDPalette.textPrimary)
                            .offset(x: 2)
                            .frame(width: 44, height: 44)
                            .ddSystemGlassStatic(in: .circle)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    DDDurationBadge(item: item).fixedSize().padding(5)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text(item.cardTitle)
                        .font(.headline).foregroundStyle(fg)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                        .truncationMode(.tail)
                        // 首字安全边 + 强制按右栏宽度换行：长标题不再横向
                        // 溢出被卡片裁掉首尾字（洋洋 2026-12-20 深查）。
                        .padding(.horizontal, 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 6) {
                        DDLayoutAvatar(url: item.author.avatar, size: 22)
                        // 洋洋 2026-12-20：发布时间挪到右栏右下角，作者行只剩
                        // 头像+作者名，整行宽度都给名字，完整显示不被日期挤截。
                        DDStaticAuthorName(text: item.author.name, font: .subheadline, color: subFg)
                    }
                    Text(item.live != nil ? "点开直播间" : "点开全屏播放")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(DDPalette.onMedia)
                        .padding(.horizontal, 16).frame(height: 34)
                        .background(Capsule().fill(Color.red))
                    // 洋洋 2026-12-20：按钮下方该视频点赞/评论/收藏/转发量。
                    // 右栏只有约 226pt，四项挤一行会被截断看不见；
                    // 改两列两行等宽排布，每项独占约 109pt，图标+完整数字
                    // 静态显示不滚动、不截断（大数字再等比缩小兜底）。
                    if item.live != nil {
                        // 直播没有点赞/评论/收藏/转发四项真数据（全是套壳 0，虚假）：
                        // 只显示官方在线人数，没拉到就明说，不编数。
                        HStack(spacing: 5) {
                            Image(systemName: "eye.fill").font(.caption.weight(.semibold))
                            Text(item.liveViewersText.map { "\($0) 人在看" } ?? "在线人数暂时没拉到")
                                .font(.subheadline.weight(.medium)).lineLimit(1)
                        }
                        .foregroundStyle(subFg)
                        .accessibilityLabel(item.liveViewersText.map { "在线人数 \($0)" } ?? "在线人数暂时没拉到")
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8, alignment: .leading),
                                            GridItem(.flexible(), spacing: 8, alignment: .leading)],
                                  alignment: .leading, spacing: 6) {
                            previewStat("heart.fill", item.stats.digg)
                            previewStat("ellipsis.bubble", item.stats.comment)
                            previewStat("star.fill", item.stats.collect)
                            previewStat("arrowshape.turn.up.right.fill", item.stats.share)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("点赞量 \(item.stats.digg)，评论量 \(item.stats.comment)，收藏量 \(item.stats.collect)，转发量 \(item.stats.share)")
                    }
                    // 发布时间放右栏右下角（洋洋 2026-12-20）：Spacer 把它
                    // 顶到右栏底部（右栏至少与左侧封面同高 171，日期与封面
                    // 底边对齐），右对齐贴卡片右下；标题长、右栏更高时
                    // 日期顺延到数据下方，不与转发量重叠。其他元素不动。
                    if let t = item.publicationText() {
                        Spacer(minLength: 6)
                        Text(t).font(.footnote).foregroundStyle(subFg)
                            .lineLimit(1).fixedSize()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 171, alignment: .topLeading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(DDPressScaleButtonStyle())
        .ddLiquidGlassCard(cornerRadius: 20, interactive: true)
        .accessibilityLabel("预览静音播放中，\(item.cardTitle)，点开全屏")
        .accessibilityIdentifier("douyin.home.preview")
        .onAppear { syncPreviewPlayback() }
        .onDisappear {
            // 收起/切选/刷新换掉这条时释放；切选后新条已起播则不误停新条
            if previewPlayer.currentID == item.id { previewPlayer.stop() }
        }
    }

    /// 预览卡单项数据：图标紧贴完整数字，整项不截断。
    private func previewStat(_ icon: String, _ value: Int) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
            Text(DYFormat.count(value))
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .allowsTightening(true)
                .fixedSize(horizontal: true, vertical: false)
        }
        .foregroundStyle(subFg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var heroCarousel: some View {
        // 大海报随机视频（洋洋 2026-12-22）：只放小画幅横屏视频，
        // 海报框按 16:9 横屏定高；画面完整等比显示（resizeAspect，
        // 不裁剪、不拉伸），4:3 等比例的空边由同图模糊垫底。
        // 点标题进详情、点其他区域全池随机换一个；与页面上下滑不冲突（拖动不触发 tap）。
        let heroH = min(max(contentWidth * 9 / 16, 200), 420)
        return ZStack(alignment: .bottomLeading) {
            if let item = heroVideoItem {
                DDLayoutCover(item: item, maxPixel: 1080, aspect: 16 / 9, completeFrame: true)
                    .frame(width: contentWidth, height: heroH)
                    .clipped()
                DDNetflixPreviewLayer(player: heroPlayer.player, gravity: .resizeAspect) {
                    heroPlayer.markReady(id: item.id)
                }
                .frame(width: contentWidth, height: heroH)
                .clipped()
                .opacity(heroPlayer.ready && heroPlayer.currentID == item.id ? 1 : 0)
                .animation(.easeIn(duration: 0.25), value: heroPlayer.ready)
                VStack(alignment: .leading, spacing: 0) {
                    // 海报分区点击（洋洋下一轮）：点标题进这条视频详情，
                    // 海报其他区域点按换一条。标题命中区上下扩开好点，
                    // 作者行不拦截、点它仍算其他区域换视频。
                    Button {
                        heroPlayer.pause()
                        if !feed.items.contains(where: { $0.id == item.id }) {
                            feed.items.insert(item, at: 0)
                        }
                        DDRecommendRanker.shared.recordClick(item)
                        lastPlayedID = item.id
                        onImmersive("recommend", item.id)
                    } label: {
                        Text(item.cardTitle)
                            .font(.headline).foregroundStyle(.white)
                            .lineLimit(2).truncationMode(.tail)
                            .multilineTextAlignment(.leading)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("打开视频，\(item.cardTitle)")
                    .accessibilityIdentifier("douyin.home.hero.title")
                    Text("@\(item.author.name)")
                        .font(.footnote).foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.55), radius: 6, y: 1)
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
                .frame(maxWidth: contentWidth * 0.86, alignment: .leading)
            } else {
                LinearGradient(colors: [Color.black.opacity(0.85), Color.black.opacity(0.55)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .frame(width: contentWidth, height: heroH)
                    .clipped()
            }
        }
        .frame(width: contentWidth, height: heroH)
        .clipped()
        .contentShape(Rectangle())
        .overlay(alignment: .topTrailing) {
            if heroDrawing {
                ProgressView().tint(.white)
                    .padding(8)
                    .background(Circle().fill(Color.black.opacity(0.35)))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
        .onTapGesture { pickHeroVideo() }
        .onAppear {
            heroVisible = true
            if heroVideoItem == nil { pickHeroVideo(force: true) } else { syncHeroPlayback() }
        }
        .onDisappear {
            heroVisible = false
            heroPlayer.pause()
        }
        .ddOnChange(of: scenePhase) { _, _ in syncHeroPlayback() }
        .accessibilityLabel(heroVideoItem.map { "随机视频，\($0.cardTitle)" } ?? "随机视频加载中")
        .accessibilityIdentifier("douyin.home.hero")
    }

    // MARK: 底栏（Telegram 式悬浮功能区：液态玻璃胶囊三项居中 + 右侧独立圆形搜索钮）

    private var bottomBar: some View {
        // 第十四轮追加：胶囊默认隐藏（底部边缘上滑唤出），搜索圆钮一直保留。
        // 第二十一轮追加（洋洋：去掉胶囊设置按钮）：胶囊三项 首页/消息/我的
        // 水平居中；设置走「我的」页右上齿轮。搜索圆钮不占胶囊一行，
        // 胶囊出现时浮到胶囊上方右侧，隐藏时回右下，短按拖动不变。
        let barShown = bottomBarReveal.shown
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
                bottomTab("我的", symbol: mainTab == .mine ? "person.crop.circle.fill" : "person.crop.circle",
                          selected: mainTab == .mine, index: 2) {
                    DYBottomBarReveal.shared.hide(); selectMainTab(.mine)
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
            .frame(maxWidth: .infinity)
            // 我的页右下搜索按钮已删（洋洋 2026-12-20）
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.22), value: mainTab)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.bottomBar")
    }

    // MARK: 主页搜索扇形（第二十二轮追加：展开点选 + 拖动释放统一口径）

    private static let homeFanAngles: [Double] = [180, 150, 120, 90]
    private static let homeFanRadius: CGFloat = 104

    private func homeFanMainTap() {
        if homeFanExpanded {
            collapseHomeFan()
        } else {
            DYBottomBarReveal.shared.hide()
            DYSearchSession.transition { searchSession = DYSearchSession() }
        }
    }

    private func collapseHomeFan() {
        homeFanGeneration += 1
        homeFanHighlight = nil
        withAnimation(DYFanMotion.collapse) { homeFanExpanded = false; homeFanScrubOffset = .zero }
    }

    private func homeFanSelect(_ index: Int, burst: Bool) {
        DYBottomBarReveal.shared.hide()
        let act = {
            switch index {
            case 0:
                mainTab = .home
                if channel != .recommend { selectChannel(.recommend) }
            case 1:
                mainTab = .home
                selectChannel(.follow)
            case 2:
                mainTab = .home
                selectChannel(.live)
            default:
                DYSearchSession.transition { searchSession = DYSearchSession() }
            }
        }
        if burst {
            homeFanBurstIndex = index
            homeFanBurstToken += 1
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let generation = homeFanGeneration
            Task { @MainActor in
                try? await ddSleep(milliseconds: Double(300))
                guard generation == homeFanGeneration, homeFanExpanded else { return }
                collapseHomeFan()
                act()
            }
        } else {
            collapseHomeFan()
            act()
        }
    }

    private func homeFanScrubBegan() {
        homeFanMovedOut = false
        homeFanHighlight = nil
        homeFanScrubOffset = .zero
        withAnimation(DYFanMotion.expand) { homeFanExpanded = true }
    }

    private func homeFanScrubChanged(_ offset: CGSize) {
        // 高亮项牵引直写跟手（旧写法主页扇形根本没传牵引，滑选时外圈纹丝不动）
        if hypot(offset.width, offset.height) > 56 && !homeFanMovedOut { homeFanMovedOut = true }
        let hit = DYFanScrub.hitIndex(offset: offset, angles: Self.homeFanAngles,
                                      radius: Self.homeFanRadius, inner: 56, maxDistance: 56)
        if hit != nil {
            let q = CGSize(width: offset.width.rounded(), height: offset.height.rounded())
            if homeFanScrubOffset != q { DYDragFollow.direct { homeFanScrubOffset = q } }
        }
        guard hit != homeFanHighlight else { return }
        if homeFanHighlight != hit { homeFanHighlight = hit } // 同值不写状态，滑选逐帧不整簇重绘
        if hit != nil { UISelectionFeedbackGenerator().selectionChanged() }
    }

    private func homeFanPull(_ index: Int) -> CGSize {
        let rad = Self.homeFanAngles[index] * Double.pi / 180
        let dx = homeFanScrubOffset.width - CGFloat(cos(rad)) * Self.homeFanRadius
        let dy = homeFanScrubOffset.height - CGFloat(-sin(rad)) * Self.homeFanRadius
        // 磁吸牵引 0.55 系数限幅 18：1:1 全量拖着外圈跑会抖、像卡住
        return CGSize(width: min(18, max(-18, dx * 0.55)), height: min(18, max(-18, dy * 0.55)))
    }

    private func homeFanScrubEnded(_ offset: CGSize) {
        let hit = DYFanScrub.hitIndex(offset: offset, angles: Self.homeFanAngles,
                                      radius: Self.homeFanRadius, inner: 56, maxDistance: 56)
        homeFanHighlight = nil
        if let hit {
            homeFanSelect(hit, burst: true)
        } else if homeFanMovedOut {
            collapseHomeFan()
        }
        // 没滑出内圈就松手：保持展开，继续原展开点击点选
    }

    private var homeFanCluster: some View {
        ZStack {
            homeFanItem(title: "推荐", icon: "house.fill", index: 0)
            homeFanItem(title: "朋友", icon: "person.2.fill", index: 1)
            homeFanItem(title: "直播", icon: "dot.radiowaves.left.and.right", index: 2)
            homeFanItem(title: "搜索", icon: "magnifyingglass", index: 3)
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(fg)
                .frame(width: 62, height: 62)
                .contentShape(Circle())
                .ddLiquidGlassCircle()
                .onTapGesture { homeFanMainTap() }
                .scaleEffect(homeFanExpanded ? 1.06 : 1)
                .animation(homeFanExpanded ? DYFanMotion.expand : DYFanMotion.collapse, value: homeFanExpanded)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(homeFanExpanded ? "轻点回收频道菜单" : "轻点搜索，按住拖到外围松开选频道，短按拖动移动")
                .accessibilityAction { homeFanMainTap() }
                .accessibilityLabel(homeFanExpanded ? "收起频道菜单" : "搜索")
                .accessibilityIdentifier("douyin.home.search")
        }
        .frame(width: 340, height: 340)
        .modifier(DYDraggableSearchButton(storageKey: DYFloatingSearch.homeKey, diameter: 62,
                                          onTap: homeFanMainTap,
                                          onDragStart: { collapseHomeFan() },
                                          fanExpanded: homeFanExpanded,
                                          onFanScrubBegan: homeFanScrubBegan,
                                          onFanScrubChanged: homeFanScrubChanged,
                                          onFanScrubEnded: homeFanScrubEnded,
                                          onFanScrubCancelled: { collapseHomeFan() }))
        // 第二十三轮：不用负 padding（外圈落父级布局边界外点不动），
        // 布局只占内圈，340 簇居中溢出绘制/命中
        .frame(width: 62, height: 62)
    }

    private func homeFanItem(title: String, icon: String, index: Int) -> some View {
        Button { homeFanSelect(index, burst: false) } label: {
            VStack(spacing: 1) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(fg)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(DDPalette.textPrimary)
            }
            .frame(width: 50, height: 50)
            .contentShape(Circle())
            .ddLiquidGlassFan(expanded: homeFanExpanded)
            .overlay {
                if homeFanHighlight == index {
                    Circle().stroke(DDPalette.accent, lineWidth: 3)
                }
            }
        }
        .buttonStyle(DYFanPressStyle())
        .modifier(DYFanItemModifier(expanded: homeFanExpanded, index: index,
                                    angle: Self.homeFanAngles[index],
                                    radius: Self.homeFanRadius, expandsLeft: true, expandsUp: true,
                                    total: 4, highlighted: homeFanHighlight == index,
                                    burstToken: homeFanBurstIndex == index ? homeFanBurstToken : 0,
                                    pullOffset: homeFanHighlight == index ? homeFanPull(index) : .zero))
        .accessibilityLabel(title)
        .accessibilityIdentifier("douyin.homeFan.\(index)")
    }

    /// 消息红点与沉浸页同口径：互动通知未读 + 私信会话未读（免打扰不进）
    private var messageBadge: Int {
        (messageCache.lastNoticeBadge ?? 0) + messageCache.conversationUnread
    }

    private func selectMainTab(_ tab: DYMainTab) {
        DYBottomBarReveal.shared.hide()
        visitedTabs.insert(tab)
        if tab == .home {
            // 主页默认落「推荐」：从消息/我的回来页签与频道一起复位
            if channel != .recommend || homeSection != .recommend {
                channel = .recommend
                homeSection = .recommend
                selectedPreviewID = nil
                ensureLoaded(.recommend)
            }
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
            // 点按区撑满胶囊全高（原只有中间约 42pt，点胶囊上下沿无反应）；
            // 选中内胶囊仍上下内缩，观感不变
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if selected {
                    Capsule().fill(DDPalette.glassSelected)
                        .padding(.horizontal, 2).padding(.vertical, 7)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .modifier(DYBottomBarItemReveal(index: index, shown: bottomBarReveal.shown))
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

}

// MARK: - 直播间转卡片

private extension DYLiveRoom {
    /// 直播间套上 DYAweme 外壳，复用同一套卡片排列；点开走 onImmersive("live", item.live?.roomID)，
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
                        ownerSec: ownerSec, ownerUID: ownerUID, ownerFollow: ownerFollow,
                        product: product),
            product: product
        )
    }
}

// MARK: - 卡片（封面/头像全部走降采样缓存管线，不原图全尺寸解码）

private extension DYAweme {
    /// 卡片封面候选（按优先序）：原比例封面 → 动态/横版备用封面 → 图文首图 → 作者头像。
    /// 直播卡绝不用 room.cover：那是主播自设静态海报（写真/商品图），
    /// 不是直播画面，网格里顶着直播标题就是洋洋说的封面不匹配。
    /// 直播缩略图改抓该房间真实直播流画面帧（DDLiveFrameCover），
    /// 抓到前只显示中性占位，海报一帧都不上屏。
    /// origin_cover 是首帧，有些视频首帧纯黑，只用它就会黑块；多级回退 + 黑图检测见 DDLayoutCover。
    var coverURLs: [URL] {
        var seen = Set<String>()
        let candidates: [String?] = live != nil
            ? [live?.cover, author.avatar] // 官方封面仅占位垫底，真实帧抓到即替换（静态模式则直接用它）
            : [cover, coverAlt, images.first, author.avatar]
        return candidates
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

/// 每日推荐/全部计算缓存盒（引用类型，写入不触发 SwiftUI 更新）
private final class DDHomeRowCache {
    var signature = ""
    var daily: [DYAweme] = []
    var all: [DYAweme] = []
    var rowsSignature = ""
    var rows: [[DYAweme]] = []
    var sectionSignature = ""
    var sectionItems: [DYAweme] = []
}

/// 卡片标题统一口径（第二十二轮追加，洋洋：要两行就都两行、左对齐）：
/// 固定预留两行高度，短标题留白对齐、长标题两行尾部省略，
/// 同排卡片下方作者/数据行起始位置一致，不再一高一低。
private struct DDCardTitleTwoLines: ViewModifier {
    func body(content: Content) -> some View {
        content
            .multilineTextAlignment(.leading)
            .ddLineLimitReserving(2)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private extension View {
    func ddCardTitleTwoLines() -> some View { modifier(DDCardTitleTwoLines()) }
}

/// 第二十三轮追加（洋洋）：所有视频下方只有标题可以滚动，作者名不可以滚动。
/// 作者名静止一行：放得下正常显示，放不下先缩小（0.8）再尾部截断，绝不 marquee。
private struct DDStaticAuthorName: View {
    let text: String
    let font: Font
    let color: Color
    /// 第二十三轮追加（显示不完全）：元数据行里保底最小宽，作者名不被数据挤没
    var minWidth: CGFloat = 0
    var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .lineLimit(1)
            .truncationMode(.tail)
            .minimumScaleFactor(0.8)
            .frame(minWidth: minWidth, alignment: .leading)
            .layoutPriority(-1)
    }
}

/// 标题一行显示（第二十二轮追加，洋洋：视频下方内容改一行无遮挡，
/// 作者名放得下正常静止显示，放不下才滚动）：
/// 放得下静止左对齐；放不下才 marquee 横向滚动（两份拼接无缝循环）。
/// 保流畅：只有溢出的长名才启动动画，离屏/切后台/减动效即停并复位，
/// 动画只动 offset 不触发整卡重绘。
private struct DDMarqueeText: View {
    let text: String
    let font: Font
    let color: Color
    /// 标题模式（洋洋追加）：从第一个字开始滚，滚完回退到开头再循环；放得下静止
    var rewind: Bool = false
    /// 标题平时静止不动；只有点选/点开的那条 active=true 才滚动
    var active: Bool = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var containerWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0
    @State private var offset: CGFloat = 0
    @State private var visible = false

    private let gap: CGFloat = 28
    private var overflow: Bool { textWidth > containerWidth + 1 && containerWidth > 0 }
    private var shouldScroll: Bool { active && overflow && visible && scenePhase == .active && !reduceMotion }

    @State private var lineHeight: CGFloat = 22
    var body: some View {
        // 未点选的标题本来就静止：直接一行裁剪文本，不挂 GeometryReader +
        // 隐藏测宽文本。列表一屏几十张卡，每张都量宽/量高是滚动布局大户；
        // 点选 active 后才换上下面整套滚动机器（观感口径不变）。
        if !active {
            Text(text).font(font).foregroundStyle(color).lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
                .accessibilityLabel(text)
        } else {
            marqueeBody
        }
    }

    private var marqueeBody: some View {
        // 第二十三轮追加（显示不完全）：GeometryReader 只拿父级给的宽度
        // （YouTube 标题列=头像右侧剩余宽），滚动文字严格裁剪在容器内，
        // 不压头像、不溢出屏幕右缘。旧 overlay+fixedSize 会把整行撑宽。
        GeometryReader { geo in
            HStack(spacing: gap) {
                label
                if overflow && !rewind { label }
            }
            .offset(x: offset)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
            .clipped()
            .onAppear { if abs(containerWidth - geo.size.width) > 0.5 { containerWidth = geo.size.width } }
            .ddOnChange(of: geo.size.width) { _, w in if abs(containerWidth - w) > 0.5 { containerWidth = w } }
        }
        .frame(height: lineHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .background(alignment: .leading) {
            // 隐藏测宽测高：不参与布局，只报真实文本尺寸
            label.hidden().fixedSize()
                .ddOnGeometryChange(for: CGSize.self) { $0.size } action: {
                    // 同值不写状态：列表滚动时每张卡反复量宽写状态会整行重绘
                    if abs(textWidth - $0.width) > 0.5 { textWidth = $0.width }
                    if $0.height > 0, abs(lineHeight - $0.height) > 0.5 { lineHeight = $0.height }
                }
        }
            .onAppear { visible = true; restart() }
            .onDisappear { visible = false; stop() }
            .ddOnChange(of: shouldScroll) { _, _ in restart() }
            .ddOnChange(of: text) { _, _ in stop(); restart() }
            .task(id: "\(rewind)-\(shouldScroll)-\(text)-\(Int(textWidth))x\(Int(containerWidth))") {
                if rewind { await runRewind() }
            }
            .accessibilityLabel(text)
    }

    private var label: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1).fixedSize()
    }

    private func stop() {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { offset = 0 }
    }

    /// 标题滚动：开头停顿→滚到末尾字露全→停顿→回退到开头，循环
    private func runRewind() async {
        stop()
        guard shouldScroll else { return }
        let distance = textWidth - containerWidth
        guard distance > 0 else { return }
        try? await ddSleep(seconds: Double(0.9))
        while !Task.isCancelled && shouldScroll {
            let secs = Double(distance) / 30
            withAnimation(.linear(duration: secs)) { offset = -distance }
            try? await ddSleep(seconds: Double(secs + 0.9))
            if Task.isCancelled || !shouldScroll { break }
            withAnimation(.easeInOut(duration: 0.6)) { offset = 0 }
            try? await ddSleep(seconds: Double(1.5))
        }
        stop()
    }

    private func restart() {
        stop()
        guard shouldScroll, !rewind else { return }
        let distance = textWidth + gap
        // 停顿一小会儿再滚，速度恒定约 30pt/s，长名不飞快
        withAnimation(.linear(duration: Double(distance) / 30).delay(0.9).repeatForever(autoreverses: false)) {
            offset = -distance
        }
    }
}

/// 直播网格缩略图：抓该房间真实直播流的一帧画面作封面。
/// 深查结论（洋洋 2026-12-20「依旧没改」）：只把点选后的下方预览
/// 改成播真实 HLS 不够，网格缩略图仍加载 room.cover 静态海报，
/// 列表里看着还是不匹配。网格本身改抓真实帧：
/// 低清 HLS 静音起播→AVPlayerItemVideoOutput 取首个像素帧→立即停播释放，
/// 结果按房间缓存：45 秒保鲜、180 秒过期，可见期每保鲜间隔重抓，
/// 旧帧先留着不闪占位；官方封面仅占位垫底，真实帧抓到即替换。
/// 全局并发上限、同一房间去重，滚动/进房暂停新抓帧；抓帧失败
/// 快速让槽、30 秒冷却后再试。
/// iOS 15/低内存降级（DDCompatPerf 口径）：并发标准 2 路、旧系统
/// 2 路、低内存 1 路，重抓与失败重试间隔再拉长，少占解码与带宽。
@MainActor
final class DDLiveFrameCover {
    static let shared = DDLiveFrameCover()
    private var cache: [String: (image: UIImage, at: Date)] = [:]
    private var failedAt: [String: Date] = [:]
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    private var running = 0
    /// 主页被沉浸页盖住（进房）时暂停抓帧，把带宽解码全让给直播间
    private(set) var paused = false
    func setPaused(_ v: Bool) {
        paused = v
        if v { for t in inFlight.values { t.cancel() } }
    }
    /// 列表滚动中暂停新抓帧（在飞的抓完进缓存），停稳再抓可见卡，
    /// 滚动不被解码/带宽拖卡。
    private(set) var scrollPaused = false
    func setScrollPaused(_ v: Bool) { scrollPaused = v }
    private var waiters: [(id: UUID, cont: CheckedContinuation<Bool, Never>)] = []
    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    /// 保鲜口径（1.4.3 限流版）：45 秒内算新帧不再抓；45~180 秒旧帧
    /// 先垫着显示、后台重抓，超过 180 秒绝不上屏。低端机再拉长。
    static var freshSeconds: TimeInterval { DDCompatPerf.isLowEnd ? 60 : 45 }
    static let showSeconds: TimeInterval = 180
    /// 抓帧失败冷却：快速让槽给别的可见卡，30 秒后再试（低端机 45 秒）
    static var retrySeconds: TimeInterval { DDCompatPerf.isLowEnd ? 45 : 30 }
    /// 抓帧并发上限：标准/旧系统 2 路，低内存 1 路
    private static var maxConcurrent: Int {
        if DDCompatPerf.isLowMemory { return 1 }
        return 2
    }

    func cached(roomID: String) -> UIImage? {
        guard let hit = cache[roomID], Date().timeIntervalSince(hit.at) < Self.showSeconds else { return nil }
        return hit.image
    }

    private func isFresh(roomID: String) -> Bool {
        guard let hit = cache[roomID] else { return false }
        return Date().timeIntervalSince(hit.at) < Self.freshSeconds
    }

    func frame(for live: DYAweme.FeedLive) async -> UIImage? {
        if paused || scrollPaused { return cached(roomID: live.roomID) }
        if isFresh(roomID: live.roomID), let hit = cached(roomID: live.roomID) { return hit }
        if let task = inFlight[live.roomID] { return await task.value }
        if let failed = failedAt[live.roomID], Date().timeIntervalSince(failed) < Self.retrySeconds { return nil }
        let task = Task<UIImage?, Never> { [weak self] in
            guard let self else { return nil }
            guard await self.acquire() else { self.inFlight[live.roomID] = nil; return nil }
            let image = await self.capture(live)
            self.release()
            if let image {
                self.cache[live.roomID] = (image, Date())
                self.failedAt[live.roomID] = nil
                if self.cache.count > 120 { self.cache.removeAll() }
            } else if !Task.isCancelled {
                self.failedAt[live.roomID] = Date()
            }
            self.inFlight[live.roomID] = nil
            return image
        }
        inFlight[live.roomID] = task
        // 卡片离屏（.task 取消）要真取消抓帧：内层 Task 不受外层取消
        // 影响的话，离屏卡片排满 FIFO 队列，可见卡片等几十秒只有占位/旧帧。
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// 返回 false = 排队期间被取消（卡片已离屏），不占名额直接收工，
    /// 名额留给还在屏上的卡片。
    private func acquire() async -> Bool {
        if Task.isCancelled { return false }
        if running < Self.maxConcurrent { running += 1; return true }
        let id = UUID()
        let granted = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                waiters.append((id, cont))
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.cancelWaiter(id) }
        }
        if granted { running += 1 }
        if granted, Task.isCancelled { release(); return false }
        return granted
    }

    private func cancelWaiter(_ id: UUID) {
        guard let i = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: i).cont.resume(returning: false)
    }

    private func release() {
        running = max(0, running - 1)
        if !waiters.isEmpty { waiters.removeFirst().cont.resume(returning: true) }
    }

    private static func isNearBlack(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage else { return false }
        var px: [UInt8] = [0, 0, 0, 0]
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8,
                                  bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Int(px[0]) + Int(px[1]) + Int(px[2])) < 36
    }

    /// 抓帧路线对齐进房能播的那条（洋洋 2026-12-21 全军覆没深查）：
    /// 列表下发的 HLS 几乎都是 H.265，起播要 4~7 秒（FollowLiveLogic 注释），
    /// 旧版 AVPlayer 每路只等 5 秒就换下一路重连，四路全在出画前被掐掉，
    /// 所以一张真实帧都抓不到。进房靠的是 VLC + H.264 FLV（compatibleLiveFLV
    /// 只留 H.264），DouDuo 预览截帧也是 VLC snapshot。改同路：
    /// 先用卡片自带 FLV 低清档 VLC 截帧；没有 FLV 就用进房接口
    /// （webcast/room/web/enter，与进房换 H.264 同一接口）补 FLV 再截；
    /// 都没有才 AVPlayer HLS 兜底，且单路等满 12 秒不中途换路重连。
    private var resolvedFLV: [String: [String: String]] = [:]

    private func capture(_ live: DYAweme.FeedLive) async -> UIImage? {
        var flv = live.flv
        if flv.isEmpty, let cached = resolvedFLV[live.roomID] { flv = cached }
        if flv.isEmpty, !live.webRid.isEmpty,
           let streams = await DYLiveEnterClient.streams(webRid: live.webRid),
           streams.id == live.roomID, !streams.flv.isEmpty {
            flv = streams.flv
            resolvedFLV[live.roomID] = flv
            if resolvedFLV.count > 120 { resolvedFLV.removeAll() }
        }
        var seen = Set<String>()
        let flvURLs = ["SD2", "SD1", "HD1"] // 只抓低清档，省带宽解码
            .compactMap { flv[$0] }
            .filter { seen.insert($0).inserted }
            .compactMap(URL.init(string:))
            .filter { $0.scheme == "http" || $0.scheme == "https" }
        for url in flvURLs.prefix(1) { // 只试一路，失败快速让槽
            if Task.isCancelled { return nil }
            if let image = await captureVLC(url) { return image }
        }
        // HLS 兜底：只试一路低清档，等太久占槽，6 秒没帧就让槽
        let hls = ["SD2", "SD1", "HD1"].compactMap { live.hls[$0] }
            .compactMap(URL.init(string:))
            .first { $0.scheme == "http" || $0.scheme == "https" }
        if let hls, !Task.isCancelled {
            return await capture(hls, timeoutSeconds: 6) // 等太久占槽，6 秒没帧就让槽
        }
        return nil
    }

    /// VLC 静音连 FLV 截一帧（与 DouDuo capturePreview / 进房预加载同法）：
    /// 视图挂窗口最底层被界面盖住，解码照常出画；截到即停，dispose 留 10 秒回收。
    private func captureVLC(_ url: URL) async -> UIImage? {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first?.keyWindow else { return nil }
        let c = VLCPlayerController()
        c.outputMuted = false
        let v = VLCPlayerUIView(frame: window.bounds)
        v.controller = c
        v.fillWidth = true
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.insertSubview(v, at: 0)
        c.boundSurface = v
        c.mediaPlayer.drawable = v
        c.play(url: url, headers: DYMedia.liveHeaders, cachingMs: 1000)
        c.mediaPlayer.audio?.volume = 0
        defer { DYFeedLiveWarm.dispose(DYFeedLiveWarm.Handle(roomID: "", controller: c, view: v)) }
        // H.264 FLV 起播约 0.5 秒；最多等 3.5 秒出画，失败快速让槽，期间保持音量 0 不漏声
        for _ in 0..<70 {
            if Task.isCancelled { return nil }
            if c.mediaPlayer.audio?.volume != 0 { c.mediaPlayer.audio?.volume = 0 }
            if c.mediaPlayer.audio?.isMuted == true { c.mediaPlayer.audio?.isMuted = false }
            if c.mediaPlayer.hasVideoOut, c.videoSize.width > 0, c.current > 0 {
                if let image = await Self.snapshot(c), !Self.isNearBlack(image) { return image }
            }
            if c.mediaPlayer.state == .error || c.mediaPlayer.state == .ended { return nil }
            try? await ddSleep(milliseconds: 50)
        }
        return nil
    }

    private static let snapshotQueue = DispatchQueue(label: "\(DDBrand.id).live.cover", qos: .userInitiated)

    private static func snapshot(_ c: VLCPlayerController) async -> UIImage? {
        guard let mp = c.mediaPlayer else { return nil }
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent("dd-live-cover-\(UUID().uuidString).png").path
        return await withCheckedContinuation { (cont: CheckedContinuation<UIImage?, Never>) in
            snapshotQueue.async {
                var reason: NSString?
                let ok = DDTryObjC({ mp.saveVideoSnapshot(at: path, withWidth: 480, andHeight: 0) }, &reason)
                let image = ok ? (try? Data(contentsOf: URL(fileURLWithPath: path)))
                    .flatMap(UIImage.init(data:)).map { $0.preparingForDisplay() ?? $0 } : nil
                try? FileManager.default.removeItem(atPath: path)
                cont.resume(returning: image)
            }
        }
    }

    private func capture(_ url: URL, timeoutSeconds: Int = 5) async -> UIImage? {
        let item = AVPlayerItem(asset: DYMedia.liveAsset(url))
        item.preferredForwardBufferDuration = 2
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        item.add(output)
        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        player.volume = 0
        player.automaticallyWaitsToMinimizeStalling = false
        player.play()
        defer {
            player.pause()
            player.replaceCurrentItem(with: nil)
            item.remove(output)
        }
        for _ in 0..<(timeoutSeconds * 10) {
            if Task.isCancelled { return nil }
            if item.status == .failed { return nil }
            let time = item.currentTime()
            if output.hasNewPixelBuffer(forItemTime: time),
               let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
                let ci = CIImage(cvPixelBuffer: buffer)
                let scale = min(1, 480 / max(ci.extent.width, ci.extent.height))
                let scaled = scale < 1 ? ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : ci
                if let cg = ciContext.createCGImage(scaled, from: scaled.extent) {
                    let image = UIImage(cgImage: cg)
                    if Self.isNearBlack(image) { try? await ddSleep(milliseconds: 100); continue }
                    return image
                }
                return nil
            }
            try? await ddSleep(milliseconds: 100)
        }
        return nil
    }
}

private struct DDLayoutCover: View {
    let item: DYAweme
    let maxPixel: Int
    let aspect: CGFloat
    /// 完整画幅：原图等比适配全露，空边用同图模糊垫底，不裁掉画面文字
    var completeFrame: Bool = false
    @State private var uiImage: UIImage?
    @State private var shownID: String?
    @State private var failedAll = false
    /// 真实帧是否已上屏（false 时屏上是官方封面占位垫底）
    @State private var liveFrameReady = false

    init(item: DYAweme, maxPixel: Int, aspect: CGFloat, completeFrame: Bool = false) {
        self.item = item
        self.maxPixel = maxPixel
        self.aspect = aspect
        self.completeFrame = completeFrame
        // 构建时同步命中一次，body 不再每帧扫候选 URL + 近黑判定。
        // 直播先命中真实画面帧缓存，没有再拿官方封面内存图占位垫底。
        let frameHit = DDLiveCoverMode.useStaticCover ? nil
            : item.live.flatMap { DDLiveFrameCover.shared.cached(roomID: $0.roomID) }
        let hit = frameHit
            ?? item.coverURLs.lazy
                .compactMap { ImageCache.shared.memoryThumb($0, maxPixel: maxPixel) }
                .first { !Self.isNearBlack($0) }
        _uiImage = State(initialValue: hit)
        _shownID = State(initialValue: hit == nil ? nil : item.id)
        _liveFrameReady = State(initialValue: frameHit != nil)
    }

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
                    if let shown = uiImage, shownID == item.id {
                        // 按容器实际尺寸等比填充裁切，不拉伸变形（直播方图进横卡也不歪）
                        GeometryReader { geo in
                            if completeFrame {
                                ZStack {
                                    Image(uiImage: shown).resizable().scaledToFill()
                                        .frame(width: geo.size.width, height: geo.size.height)
                                        .blur(radius: 18)
                                        .overlay(Color.black.opacity(0.18))
                                    Image(uiImage: shown).resizable().scaledToFit()
                                        .frame(width: geo.size.width, height: geo.size.height)
                                }
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                            } else {
                                Image(uiImage: shown).resizable().scaledToFill()
                                    .frame(width: geo.size.width, height: geo.size.height)
                                    .clipped()
                            }
                        }
                    } else if item.live != nil, !DDLiveCoverMode.useStaticCover {
                        // 连官方封面占位都没有时：中性占位（头像只表身份）。
                        VStack(spacing: 6) {
                            DDLayoutAvatar(url: item.author.avatar, size: 40)
                            Text(failedAll ? "直播画面暂时没拉到" : "直播画面加载中")
                                .font(.caption2).foregroundStyle(DDPalette.textSecondary)
                                .lineLimit(1).padding(.horizontal, 6)
                        }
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
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
            .clipped()
            .overlay(alignment: .topLeading) {
                if item.live != nil {
                    // LIVE 徽标 + 官方在线数（没拉到在线数只显示 LIVE，不编数）
                    HStack(spacing: 4) {
                        Text("LIVE").font(.caption2.weight(.heavy))
                        if let v = item.liveViewersText {
                            Text(v).font(.caption2.weight(.semibold))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 4).fill(Color.red))
                    .padding(6)
                    .accessibilityLabel(item.liveViewersText.map { "直播中，\($0) 人在看" } ?? "直播中")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if item.live != nil, !DDLiveCoverMode.useStaticCover, !liveFrameReady, uiImage != nil {
                    Text(failedAll ? "真实画面重试中" : "真实画面加载中")
                        .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(6)
                }
            }
            .task(id: item.id + "|" + (item.live?.roomID ?? item.coverURLs.first?.absoluteString ?? "")) { await load() }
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
        if let live = item.live, !DDLiveCoverMode.useStaticCover {
            await loadLiveFrame(live)
            return
        }
        // 静态模式直播卡走下面普通封面管线（官方 cover → 头像回退）
        // 切条时先清掉上一条的图（只留本条内存命中），不然旧封面顶着新标题（封面未跟上）
        // shownID 绑定条目：异步回来时条目已换，旧图绝不上屏（封面与内容不匹配）
        let id = item.id
        uiImage = memoryHit
        shownID = uiImage == nil ? nil : id
        failedAll = false
        let urls = item.coverURLs
        guard !urls.isEmpty else { failedAll = true; return }
        if let hit = urls.lazy.compactMap({ ImageCache.shared.memoryThumb($0, maxPixel: maxPixel) }).first,
           !Self.isNearBlack(hit) {
            uiImage = hit
            shownID = id
            return
        }
        for (i, url) in urls.enumerated() {
            if Task.isCancelled { return }
            guard let img = await ImageCache.shared.loadThumb(url, maxPixel: maxPixel) else { continue }
            if Task.isCancelled { return }
            if i < urls.count - 1, Self.isNearBlack(img) { continue }
            uiImage = img
            shownID = id
            return
        }
        failedAll = true
    }

    /// 直播缩略图抓真实帧；卡片可见期间每保鲜间隔重抓保持与正在播的
    /// 内容一致，失败隔重试间隔再试。离屏后 .task 取消即停，
    /// 已在抓的那一帧随取消收工，不占队列。
    private func loadLiveFrame(_ live: DYAweme.FeedLive) async {
        let id = item.id
        if let hit = DDLiveFrameCover.shared.cached(roomID: live.roomID) {
            uiImage = hit; shownID = id; failedAll = false; liveFrameReady = true
        } else {
            // 官方封面仅占位垫底（内存命中先上，异步补），真实帧抓到即替换
            liveFrameReady = false
            uiImage = memoryHit; shownID = uiImage == nil ? nil : id; failedAll = false
            if uiImage == nil, let url = item.coverURLs.first,
               let img = await ImageCache.shared.loadThumb(url, maxPixel: maxPixel),
               !Task.isCancelled, shownID == nil {
                uiImage = img; shownID = id
            }
        }
        while !Task.isCancelled {
            if let image = await DDLiveFrameCover.shared.frame(for: live) {
                if Task.isCancelled { return }
                uiImage = image; shownID = id; failedAll = false; liveFrameReady = true
                try? await ddSleep(seconds: DDLiveFrameCover.freshSeconds)
            } else {
                if Task.isCancelled { return }
                // 滚动/进房暂停不是失败：短等恢复，不标失败、不进冷却
                if DDLiveFrameCover.shared.paused || DDLiveFrameCover.shared.scrollPaused {
                    try? await ddSleep(seconds: 1); continue
                }
                if !liveFrameReady { failedAll = true }
                try? await ddSleep(seconds: DDLiveFrameCover.retrySeconds)
            }
        }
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
    /// 时间线用朋友圈式圆角方头像；其余位置保持圆形不变
    var rounded: Bool = false
    var body: some View {
        // AnyShape 是 iOS 16+，分支 clipShape 保 iOS 15 可编译
        if rounded {
            avatar.clipShape(RoundedRectangle(cornerRadius: size * 0.16))
        } else {
            avatar.clipShape(Circle())
        }
    }
    private var avatar: some View {
        CachedAsyncImage(url: url.flatMap(URL.init(string:)), thumbnailMaxPixel: 144) { img in
            img.resizable().scaledToFill()
        } placeholder: {
            Image(systemName: "person.crop.circle.fill").resizable().scaledToFit().foregroundStyle(DDPalette.textSecondary)
        }
        .frame(width: size, height: size)
    }
}

private struct DDDurationBadge: View {
    let item: DYAweme
    var body: some View {
        if item.live != nil {
            Text("直播中").font(.caption2.weight(.bold)).foregroundStyle(Color.red)
                .padding(.horizontal, 7).padding(.vertical, 3)
                .ddSystemGlassStatic(in: .capsule)
        } else if item.duration > 0 {
            Text(DYFormat.clock(item.duration)).font(.caption2.weight(.semibold))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 7).padding(.vertical, 3)
                .ddSystemGlassStatic(in: .capsule)
        }
    }
}

/// YouTube：16:9 大封面 + 头像/标题/频道·播放量·时间
private struct DDYouTubeCard: View {
    let item: DYAweme
    let fg: Color
    let subFg: Color
    var titleActive: Bool = false
    @ObservedObject var previewPlayer: DDNetflixPreviewPlayer
    /// 点封面直接打开；点下方标题切换静音预览+标题滚动（洋洋 2026-12-20）
    let action: () -> Void
    let titleAction: () -> Void
    var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                Button(action: action) {
                DDLayoutCover(item: item, maxPixel: 1080, aspect: 16 / 9, completeFrame: true)
                    .overlay {
                        if titleActive, DDNetflixPreviewPlayer.url(for: item) != nil {
                            DDNetflixPreviewLayer(player: previewPlayer.player) {
                                previewPlayer.markReady(id: item.id)
                            }
                            .opacity(previewPlayer.ready && previewPlayer.currentID == item.id ? 1 : 0)
                            .animation(.easeIn(duration: 0.2), value: previewPlayer.ready)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(alignment: .bottomTrailing) { DDDurationBadge(item: item).padding(8) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.cardTitle)
                .accessibilityHint("点开全屏播放")
                // 第二十二轮追加（洋洋）：标题下方作者名等往前进到作者头像
                // 下方——元数据行脱离标题列、左对齐到头像下方起排并占满
                // 整宽，后面点赞/收藏/转发/日期有整行宽度、显示完全。
                VStack(alignment: .leading, spacing: 3) {
                    Button(action: titleAction) {
                    HStack(alignment: .center, spacing: 10) {
                        DDLayoutAvatar(url: item.author.avatar).fixedSize()
                        DDMarqueeText(text: item.cardTitle, font: .body.weight(.semibold), color: fg, rewind: true, active: titleActive)
                            // 只占头像右侧剩余宽度并裁剪：滚动不压头像、不出屏
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .clipped()
                            .layoutPriority(1)
                    }
                    .clipped()
                    .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(item.cardTitle)
                    .accessibilityHint(titleActive ? "预览播放中，再点标题停止" : "点标题开始预览")
                    metaLine
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
    /// 第十八轮小修（Kai：转改成符号，不要用文字）：收藏星标 + 转发箭头符号，
    /// 与哔哩哔哩卡片/作品格同口径；直播保留「N人在看」。
    private var metaLine: some View {
        // 第二十二轮追加（洋洋：下方内容改一行无遮挡，作者名静止不滚动）：
        // 作者/收藏/转发/日期一行排布，数据与日期整段固定不截断，
        // 作者名占剩余宽度静止显示，放不下缩小/截断不滚动。
        HStack(spacing: 4) {
            DDStaticAuthorName(text: item.author.name, font: .footnote, color: subFg, minWidth: 44)
            if let viewers = item.liveViewersText {
                Text("· \(viewers)人在看").lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1)
            } else {
                // 重新统一（洋洋）：YouTube 数据在封面下方，点赞/收藏/转发都显示
                if item.stats.digg > 0 {
                    HStack(spacing: 4) {
                        Text("·")
                        Label(DYFormat.count(item.stats.digg), systemImage: "heart.fill")
                    }
                    .lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1)
                }
                if item.stats.collect > 0 {
                    HStack(spacing: 4) {
                        Text("·")
                        Label(DYFormat.count(item.stats.collect), systemImage: "star.fill")
                    }
                    .lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1)
                }
                if item.stats.share > 0 {
                    HStack(spacing: 4) {
                        Text("·")
                        Label(DYFormat.count(item.stats.share), systemImage: "arrowshape.turn.up.right.fill")
                    }
                    .lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1).layoutPriority(1)
                }
            }
            if let t = item.publicationText() {
                Text("· \(t)").lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1).layoutPriority(1)
            }
        }
        .font(.footnote).foregroundStyle(subFg)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .allowsTightening(true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .accessibilityLabel("作者 \(item.author.name)，点赞量 \(item.stats.digg)，收藏量 \(item.stats.collect)，转发量 \(item.stats.share)")
    }
}

/// 哔哩哔哩：双列 16:9 封面 + 标题统一两行左对齐 + 头像昵称/收藏转发量
private struct DDBilibiliCard: View {
    let item: DYAweme
    let fg: Color
    let subFg: Color
    let accent: Color
    var titleActive: Bool = false
    @ObservedObject var previewPlayer: DDNetflixPreviewPlayer
    /// 点封面直接打开；点下方标题切换静音预览+标题滚动（洋洋 2026-12-20）
    let action: () -> Void
    let titleAction: () -> Void
    var body: some View {
            VStack(alignment: .leading, spacing: 7) {
                Button(action: action) {
                DDLayoutCover(item: item, maxPixel: 600, aspect: 16 / 9, completeFrame: true)
                    .overlay {
                        if titleActive, DDNetflixPreviewPlayer.url(for: item) != nil {
                            DDNetflixPreviewLayer(player: previewPlayer.player) {
                                previewPlayer.markReady(id: item.id)
                            }
                            .opacity(previewPlayer.ready && previewPlayer.currentID == item.id ? 1 : 0)
                            .animation(.easeIn(duration: 0.2), value: previewPlayer.ready)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(alignment: .topLeading) {
                        if let viewers = item.liveViewersText {
                            HStack(spacing: 3) {
                                Image(systemName: "person.2.fill").font(.caption2)
                                Text(viewers).font(.caption2.weight(.semibold))
                            }
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .ddSystemGlassStatic(in: .capsule)
                            .padding(6)
                        }
                    }
                    // Bilibili 布局不变：官方收藏/转发仍在封面内左下，时长右下。
                    // 两者放同一底行并以 Spacer 分隔，数字区可等比缩小，
                    // 时长徽标不压住收藏/转发数字。
                    .overlay(alignment: .bottom) {
                        HStack(alignment: .bottom, spacing: 4) {
                            if item.liveViewersText == nil,
                               item.stats.collect > 0 || item.stats.share > 0 {
                                // 紧凑图标+数字（不用 Label 的大间距）：熊出没
                                // ★43.5w ↗342.8w 这类大数字也完整排得下，
                                // 不被右下时长徽标压住/截断
                                HStack(spacing: 7) {
                                    if item.stats.collect > 0 {
                                        HStack(spacing: 2) {
                                            Image(systemName: "star.fill")
                                            Text(DYFormat.count(item.stats.collect))
                                        }
                                    }
                                    if item.stats.share > 0 {
                                        HStack(spacing: 2) {
                                            Image(systemName: "arrowshape.turn.up.right.fill")
                                            Text(DYFormat.count(item.stats.share))
                                        }
                                    }
                                }
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                                .allowsTightening(true)
                                .padding(.horizontal, 7).padding(.vertical, 3)
                                .ddSystemGlassStatic(in: .capsule)
                                .layoutPriority(1)
                            }
                            Spacer(minLength: 4)
                            DDDurationBadge(item: item)
                                .fixedSize()
                                .layoutPriority(2)
                        }
                        .padding(6)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.cardTitle)
                .accessibilityHint("点开全屏播放")
                Button(action: titleAction) {
                    DDMarqueeText(text: item.cardTitle, font: .subheadline, color: fg, rewind: true, active: titleActive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.cardTitle)
                .accessibilityHint(titleActive ? "预览播放中，再点标题停止" : "点标题开始预览")
                // 一行无遮挡：头像+作者名（静止不滚动）+点赞+日期；
                // 收藏/转发按原布局留在封面内左下，不变。
                HStack(spacing: 5) {
                    DDLayoutAvatar(url: item.author.avatar, size: 18)
                    DDStaticAuthorName(text: item.author.name, font: .caption, color: subFg)
                    HStack(spacing: 3) {
                        Image(systemName: "heart").foregroundStyle(accent)
                        Text(DYFormat.count(item.stats.digg))
                    }
                    .lineLimit(1).fixedSize().layoutPriority(1)
                    if let t = item.publicationText() {
                        Text(t).lineLimit(1).fixedSize().layoutPriority(1)
                    }
                }
                .font(.caption).foregroundStyle(subFg)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .clipped()
                .accessibilityLabel("作者 \(item.author.name)，点赞量 \(item.stats.digg)，收藏量 \(item.stats.collect)，转发量 \(item.stats.share)")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
    }
}

/// 朋友/直播时间线单条（洋洋 2026-12-21 按朋友圈截图）：
/// 头像在左（40 圆角方）+ 名字（17 蓝灰）/ 文案（17，最多四行）/
/// 媒体大图（竖版 240 宽 3:4、横版满列 16:9，圆角 6，完整画幅不拉伸）/
/// 来源（15 蓝灰）/ 时间（14 灰）/ 分隔线。颜色随系统浅深统一切换。
/// 数据全走官方真值：朋友来源只写接口回的关系（特别关注/互相关注/粉丝），
/// 时间只写真实发布时间（无则不写）；直播来源写官方在看人数（无则只写「直播」），
/// 媒体走 DDLayoutCover 的真实直播帧抓取，无帧诚实占位、不回退静态海报。
private struct DDTimelineRow: View {
    let item: DYAweme
    let fg: Color
    let subFg: Color
    /// 媒体大图降采样像素：标准 900，低内存 720（与预取同缓存键）
    var mediaPixel: Int = 900
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var isLive: Bool { item.live != nil }
    /// 朋友圈名字/来源的蓝灰，浅深两套随系统
    private var nameColor: Color {
        scheme == .dark
            ? Color(red: 0.62, green: 0.71, blue: 0.88)
            : Color(red: 0.34, green: 0.42, blue: 0.58)
    }
    private var caption: String {
        let d = item.desc.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty { return d }
        return item.live?.title ?? ""
    }
    private var mediaAspect: CGFloat {
        guard item.width > 0, item.height > 0 else {
            return item.live?.portrait == false ? 16 / 9 : 3 / 4
        }
        // 竖版收进 3:4 大图框、横版收到 16:9，框内完整画幅等比不裁字不拉伸
        return min(max(CGFloat(item.width / item.height), 3 / 4), 16 / 9)
    }
    private var sourceText: String? {
        if isLive {
            if let v = item.liveViewersText { return "直播 · \(v) 人在看" }
            return "直播"
        }
        if (item.author.special ?? 0) > 0 { return "特别关注" }
        if DDLayoutHomeView.isMutual(item) { return "互相关注" }
        if (item.author.follower ?? 0) > 0 { return "粉丝" }
        return nil
    }
    private var timeText: String? {
        // 真实发布时间，朋友圈口径去掉「发布」二字（2分钟前 / 昨天式日期原样）
        guard let t = item.publicationText() else { return isLive ? "正在直播" : nil }
        return t.replacingOccurrences(of: "发布", with: "")
            .trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 10) {
                    DDLayoutAvatar(url: item.author.avatar, size: 40, rounded: true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(item.author.name.isEmpty ? "直播间" : item.author.name)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(nameColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if !caption.isEmpty {
                            Text(caption)
                                .font(.system(size: 17))
                                .foregroundStyle(fg)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                                .truncationMode(.tail)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ZStack {
                            DDLayoutCover(item: item, maxPixel: mediaPixel,
                                          aspect: mediaAspect, completeFrame: true)
                            // 截图同款居中播放圈；只作点按提示，不新增按钮
                            Image(systemName: "play.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(.white)
                                .offset(x: 2)
                                .frame(width: 44, height: 44)
                                .overlay(Circle().stroke(.white.opacity(0.9), lineWidth: 1.5))
                                .shadow(color: .black.opacity(0.25), radius: 4)
                        }
                        .frame(maxWidth: mediaAspect >= 1 ? .infinity : 240,
                               alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(alignment: .bottomTrailing) {
                            DDDurationBadge(item: item).fixedSize().padding(6)
                        }
                        .padding(.top, 2)
                        if let sourceText {
                            Text(sourceText)
                                .font(.system(size: 15))
                                .foregroundStyle(nameColor)
                                .lineLimit(1)
                                .padding(.top, 4)
                        }
                        if let timeText {
                            Text(timeText)
                                .font(.system(size: 14))
                                .foregroundStyle(subFg.opacity(0.75))
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                Rectangle()
                    .fill(DDPalette.separator)
                    .frame(height: 0.5)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.author.name)，\(caption)")
        .accessibilityHint(isLive ? "点开直播间" : "点开全屏播放")
        .accessibilityIdentifier("douyin.home.timeline.row.\(item.id)")
    }
}

/// 布局四 Ins 大卡：作者行（点头像/名字进作者页）+ 大媒体（点开全屏，
/// 点文案静音预览）+ 点赞/评论/收藏/分享真实计数 + 文案。颜色随系统，
/// 分隔线单线，无额外描边重影。
private struct DDInsCard: View {
    let item: DYAweme
    let fg: Color
    let subFg: Color
    var titleActive: Bool = false
    @ObservedObject var previewPlayer: DDNetflixPreviewPlayer
    let action: () -> Void
    let authorAction: () -> Void
    let titleAction: () -> Void

    private var mediaAspect: CGFloat {
        guard item.width > 0, item.height > 0 else { return 4 / 5 }
        return min(max(CGFloat(item.width / item.height), 4 / 5), 16 / 9)
    }
    private var caption: String {
        let d = item.desc.trimmingCharacters(in: .whitespacesAndNewlines)
        return d.isEmpty ? (item.live?.title ?? "") : d
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: authorAction) {
                HStack(spacing: 10) {
                    DDLayoutAvatar(url: item.author.avatar, size: 36)
                        .padding(2)
                        .overlay {
                            Circle().stroke(
                                LinearGradient(colors: [.orange, .pink, .purple],
                                               startPoint: .bottomLeading, endPoint: .topTrailing),
                                lineWidth: 2)
                        }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.author.name.isEmpty ? "直播间" : item.author.name)
                            .font(.subheadline.weight(.semibold)).foregroundStyle(fg).lineLimit(1)
                        if let t = item.publicationText() {
                            Text(t).font(.caption2).foregroundStyle(subFg).lineLimit(1)
                        } else if item.live != nil {
                            Text("正在直播").font(.caption2).foregroundStyle(subFg).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.author.name)
            .accessibilityHint("点开作者主页")

            Button(action: action) {
                DDLayoutCover(item: item, maxPixel: 1080, aspect: mediaAspect, completeFrame: true)
                    .overlay {
                        if titleActive, DDNetflixPreviewPlayer.url(for: item) != nil {
                            DDNetflixPreviewLayer(player: previewPlayer.player) {
                                previewPlayer.markReady(id: item.id)
                            }
                            .opacity(previewPlayer.ready && previewPlayer.currentID == item.id ? 1 : 0)
                            .animation(.easeIn(duration: 0.2), value: previewPlayer.ready)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) { DDDurationBadge(item: item).padding(8) }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(caption.isEmpty ? item.author.name : caption)
            .accessibilityHint(item.live != nil ? "点开直播间" : "点开全屏播放")

            HStack(spacing: 18) {
                stat("heart", item.stats.digg)
                stat("bubble.right", item.stats.comment)
                stat("star", item.stats.collect)
                stat("arrowshape.turn.up.right", item.stats.share)
                Spacer(minLength: 8)
                if let viewers = item.liveViewersText {
                    Text("\(viewers) 人在看").font(.footnote).foregroundStyle(subFg).lineLimit(1)
                }
            }
            .padding(.horizontal, 14).padding(.top, 10)

            if !caption.isEmpty {
                Button(action: titleAction) {
                    Text(caption)
                        .font(.subheadline).foregroundStyle(fg)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3).truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.top, 6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(titleActive ? "预览播放中，再点文案停止" : "点文案开始静音预览")
            }
            Rectangle().fill(DDPalette.separator).frame(height: 0.5)
                .padding(.top, 14)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stat(_ symbol: String, _ value: Int) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 20, weight: .regular))
            if value > 0 { Text(DYFormat.count(value)).font(.footnote.weight(.medium)) }
        }
        .foregroundStyle(fg)
        .lineLimit(1).fixedSize()
    }
}

