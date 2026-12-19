// 通知页（第十九轮起更新内容发布在这里；第二十轮 Kai：把不属于他的删掉，只留 dou一下 更新内容）。
// 第二十轮起断开远程通知源：以前拉共享通知源、apps 为空的通知全 App 都发，
// 其他 App 的卡片（如音多 2.0）混进通知页。现在只展示内置 dou一下 版本更新，
// 不再联网拉通知，旧缓存一并清掉。新版本条目没读过亮红点，popup=false 不弹窗。
// 只在屏幕上没有别的弹窗 / 全屏页时才弹（不打断更新提示、播放），这次没弹成下次打开再弹。
import SwiftUI
import UIKit

struct ODNotice: Codable, Identifiable, Equatable {
    let id: String
    let title: String
    let body: String
    var date: String?
    /// 点按钮去哪：抖音视频 / 主页链接、网页；空 = 只看文字
    var url: String?
    /// 按钮文字，默认「去看看」
    var action: String?
    /// 打开 App 弹一次（默认是）；false 只进列表、亮红点
    var popup: Bool?
    /// 只发给哪些 App（douduo / guoduo / oneduo / yinduo）；空 = 全部
    var apps: [String]?
    /// 按 App 限版本，如 {"douduo": "<2.3.0"}；没写 = 全部版本
    var versions: [String: String]?

    var link: URL? { url.flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) } }
    var bodyText: AttributedString {
        (try? AttributedString(markdown: body, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(body)
    }
}

/// 第十九轮（Kai：以后更新内容都发布在通知页）：历次版本更新内置进通知页，
/// 卡片式标题 + 日期 + 更新条目，通知页只展示这些。
/// 后续每发一版，在这里最前面加一条（与 docs/releases/v<版本>.md 同步），
/// 新条目 id 没读过 → 通知入口亮红点；popup=false 不弹窗打扰。
enum DDUpdateNotices {
    static let all: [ODNotice] = [
        ODNotice(id: "update-1.2.4", title: "dou一下 1.2.4 更新",
                 body: """
本次更新：
【优化】
· bundle ID 改为 com.douyixia.app，后续版本都用这个
· 新身份安装，与旧版并存，需重新签名并重新登录
· 含 1.2.3 全部更新：透明玻璃去白罩、去特别关注、消息缩小、扇形联动、退出视频停声
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.2.3", title: "dou一下 1.2.3 更新",
                 body: """
本次更新：
【优化】
· 透明玻璃去掉白色外罩，背景透得见
· 去掉「设为特别关注」菜单项
· 含 1.2.2 全部更新：消息缩小、扇形联动丝滑、退出视频停声
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.2.2", title: "dou一下 1.2.2 更新",
                 body: """
本次更新：
【修复】
· 扇形展开回收联动修复
· 退出视频立刻停声，其他页面无声音
【优化】
· 消息界面整体缩小，布局不变
· 扇形展开更收、动画丝滑
· 玻璃全统一底部胶囊效果，再浅一点；Netflix 选中联动
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.2.1", title: "dou一下 1.2.1 更新",
                 body: """
本次更新：
【修复】
· 搜索连接失败修复，综合/视频/用户都出结果
【优化】
· 字体去糊，字边缘锐利看得清
· 液态玻璃折射优化，边缘有厚度感，中心清晰
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.2.0", title: "dou一下 1.2.0 更新",
                 body: """
本次更新：
【修复】
· 搜索按钮群修复：短拖、长按、拖到外围都响应，跟手丝滑
· 只有标题滚动，作者名不滚动，显示不完全修复
【优化】
· 全局玻璃改通透透明，背景透得见，字看得清
· Netflix 封面去掉点赞数，选中标题才滚动
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.1.9", title: "dou一下 1.1.9 更新",
                 body: """
本次更新：
【修复】
· 外围五项修好
【优化】
· 全局玻璃改外圈同款清透，字看得清，数据徽标也玻璃
· 三布局数据统一，标题放不下滚动回退
· Netflix 预览真播放，消息搜索框上移
【新增】
· 右下按钮拖动释放带特效，点搜索可收回
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.1.8", title: "dou一下 1.1.8 更新",
                 body: """
本次更新：
【优化】
· 流畅优化：首条就起播、转发不预加载、黑边模糊填充
· 液态玻璃改清透独立，不再糊成一团
· 下方胶囊去掉设置，四项居中，设置走右上齿轮
【新增】
· Netflix 缩略图排列，点封面下方静音预览播放，点预览全屏
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.1.7", title: "dou一下 1.1.7 更新",
                 body: """
本次更新：
【修复】
· 主页视频去重，退出重进不黑屏
【优化】
· 通知页只留 dou一下 更新
· 发现改朋友/直播，点开是真界面
· 全局液态玻璃，流畅优先
· 布局改名 Netflix / Bilibili / YouTube
【新增】
· 悬浮按钮包围扇形，带回弹动效
· 进度条可拖动，预览跟随手指
""", date: "2026-12-19", popup: false),
        ODNotice(id: "update-1.1.6", title: "dou一下 1.1.6 更新",
                 body: """
本次更新：
【优化】
· 搜索圆钮统一：轻点搜索、短按拖动、长按二级菜单
· 上滑切视频与退出应用流畅度优化
【新增】
· 更新内容以后发布在通知页
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.1.5", title: "dou一下 1.1.5 更新",
                 body: """
本次更新：
【修复】
· 搜索圆钮点按修复
【优化】
· 设置入口进下方悬浮胶囊，胶囊居中
· 自己主页顶栏清理
【新增】
· 搜索圆钮短按拖动
· 卡片官方收藏量/转发量
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.1.4", title: "dou一下 1.1.4 更新",
                 body: """
本次更新：
【修复】
· 进度条拖动与搜索圆钮拖动修复
【优化】
· 主页/沉浸卡顿优化
· 全界面颜色统一跟随系统
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.1.3", title: "dou一下 1.1.3 更新",
                 body: """
本次更新：
【优化】
· 滑动动效补齐
【新增】
· 抖音一级界面改每日推荐轮播 + 分类行 + 全部/分类封面行
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.1.2", title: "dou一下 1.1.2 更新",
                 body: """
本次更新：
【修复】
· 弹幕密集卡顿修复
· 下方功能区上滑唤出修复
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.1.1", title: "dou一下 1.1.1 更新",
                 body: """
本次更新：
【修复】
· 互动封面修复
· 聊天乱码修复
【优化】
· 右侧功能区并入搜索圆钮，点击向上展开；搜索圆钮长按可拖动，扇形展开不遮挡
· 返回并入左上角模式菜单；打开默认抖音；设置里界面模式改开关
· 底栏改首页/消息/发现/我的，默认隐藏、底部上滑唤出；顶栏只留模式按钮；朋友/直播并入发现
· 气泡收窄
· 所有沉浸画面垂直居中；全局流畅度优化
【新增】
· 聊天设置加查找/背景/清空
· 对方主页加收藏三按钮，右上角特别关注/拉黑
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.1.0", title: "dou一下 1.1.0 更新",
                 body: """
本次更新：
【修复】
· 资料加载失败不再显示原始错误
【优化】
· 界面模式切换改左上角按钮 + 玻璃下拉菜单（抖音 / 哔哩哔哩 / YouTube），三种模式上下功能区统一
· 顶栏只留推荐 / 直播，关注走底栏朋友、消息走底栏消息
· 删底栏中间加号，胶囊变四项 + 搜索圆钮
· 打开聊天自动隐藏下方功能区，输入框不被挡
· 对方主页改新样式
· 消息分类（互动 / 粉丝 / 系统 / 陌生人）合并进右下搜索圆钮，点击包围展开
· 搜索页返回移到左上与搜索框平齐；视频卡与图文卡等高对齐
【新增】
· 消息行微信式左滑：置顶 / 免打扰 / 不显示 / 删除
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.9", title: "dou一下 1.0.9 更新",
                 body: """
本次更新：
【修复】
· 修复抖音模式进入/退出与点击设置的卡顿：沉浸页常驻隐藏、设置背景改渐变
【优化】
· 界面模式改名：抖音 / 哔哩哔哩 / YouTube
· 主页去掉右下小胶囊和右上角头像，设置入口移到我的页
· 粉丝/系统/互动子页返回统一左上角
· 抖音模式底栏统一悬浮功能区（胶囊五项 + 搜索圆钮），更多菜单改长按胶囊
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.8", title: "dou一下 1.0.8 更新",
                 body: """
本次更新：
【优化】
· 哔哩哔哩式/YouTube式主页顶栏统一抖音式：关注/推荐/直播/消息 + 右上角个人主页头像，右下小胶囊功能区
· 消息页 Telegram 三行排列，互动/粉丝/系统/陌生人下移为底部悬浮功能区，功能不变
· 底部五项改悬浮液态玻璃胶囊 + 独立搜索圆钮，设置页栏改液态玻璃
· 上滑退出分段优化，减少卡顿
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.7", title: "dou一下 1.0.7 更新",
                 body: """
本次更新：
【优化】
· 哔哩哔哩式/YouTube式点卡直接进抖音沉浸页本体：右上角个人主页、右侧小胶囊功能区与抖音布局一致
· 关于页维护者改 laimao570
【新增】
· 退出群聊 App 内自动完成，不再跳转官方网页
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.6", title: "dou一下 1.0.6 更新",
                 body: """
本次更新：
【优化】
· 三种排列的视频页统一成抖音沉浸样式：顶栏页签、底部五项、信息/进度条/操作列同位
· 小胶囊统一规格优化：实底半透明、尺寸描边点击区一致
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.5", title: "dou一下 1.0.5 更新",
                 body: """
本次更新：
【修复】
· 退出群聊换三级路径：会话内群设置面板退出行、列表菜单、官方页面手动兜底，保证能退成
【优化】
· 消息界面改官方原样：去掉右侧竖排胶囊栏，消息列表横排入口，聊天页标准顶栏
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.4", title: "dou一下 1.0.4 更新",
                 body: """
本次更新：
【修复】
· 退出群聊修复：确认弹窗与菜单触发改进，失败提示具体原因
【优化】
· 删除腾讯视频式布局，剩抖音 / 哔哩哔哩式 / YouTube 式三种
· 仓库换上三种布局真机图
【新增】
· 关于页恢复：维护者简介与 GitHub 简介，可点击跳转
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.3", title: "dou一下 1.0.3 更新",
                 body: """
本次更新：
【优化】
· 删灵动岛进度圈、删 Netflix 式布局（剩抖音 / 哔哩哔哩式 / YouTube 式 / 腾讯视频式四种）
· 消息 / 我的改底栏直接切页，不再弹出
· 卡片主页去掉 6 条限制，一直往下滑加载；黑封面自动换图
【新增】
· 设置「关于」直跳 GitHub 项目主页
· 群信息页加退出群聊
· 智能推荐：抖音原生推荐流 + 本地兴趣重排（设置可关、可重置画像）
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.2", title: "dou一下 1.0.2 更新",
                 body: """
本次更新：
【优化】
· 五种排列融入抖音框架：主体还是抖音，只换主页刷视频区域（抖音沉浸 / 哔哩哔哩式双列 / YouTube 式单列大卡默认 / 腾讯视频式大 Banner+三列 / Netflix 式海报横排），设置 → 界面模式随意切换
· 点三点更多进设置卡顿优化、抖音布局下滑视频流畅优化
· App 更名 dou一下（桌面名、关于页、软件源同步）
【新增】
· 群聊点头像进入群信息页：群成员、消息免打扰、置顶聊天
· 新图标
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.1", title: "dou一下 1.0.1 更新",
                 body: """
本次更新：
【修复】
· 修复画面底部色带：压黑做到封面模糊填充层，底部纯黑不再有灰条分界
· 修复点击群聊头像闪退：群里点成员头像进该成员主页，表头打开群信息
【新增】
· 新增五种首页界面布局（设置 → 界面模式）：抖音全屏沉浸 / 哔哩哔哩双列信息流 / YouTube 推荐信息流（默认）/ 腾讯视频剧场+信息流 / Netflix 海报横排，点卡片进全屏播放
""", date: "2026-12-18", popup: false),
        ODNotice(id: "update-1.0.0", title: "dou一下 1.0.0 更新",
                 body: """
本次更新：
【优化】
· 流畅度优化：高刷保持、状态隔离、播放器池与预加载收紧、负担优化
· 消息：免打扰会话不进红点（灰色角标）、私信数字与互动消息入口对齐
· 画面底部黑渐变，进度条贴底
· 设置与评论区打开卡顿优化
【新增】
· 新图标
""", date: "2026-12-18", popup: false),
    ]
}

@MainActor
final class ODNoticeStore: ObservableObject {
    static let shared = ODNoticeStore()
    /// App 自己能打开的链接（dou一下：抖音视频 / 主页在dou一下里开），返回 false 再交给系统
    static var openInApp: ((URL) -> Bool)?

    @Published private(set) var items: [ODNotice] = []
    @Published var popup: ODNotice?
    @Published private var readIDs: [String]

    private static let readKey = "od_notice_read_v1"
    private static let shownKey = "od_notice_shown_v1"
    private static let cacheKey = "od_notice_cache_v1"
    private static let fetchedKey = "od_notice_fetched_at"
    private var loading = false

    var unread: Int { items.filter { !readIDs.contains($0.id) }.count }
    func isRead(_ n: ODNotice) -> Bool { readIDs.contains(n.id) }

    private init() {
        readIDs = UserDefaults.standard.stringArray(forKey: Self.readKey) ?? []
        // 第二十轮：清掉旧远程通知缓存（里面混着其他 App 的卡片），只留内置更新
        UserDefaults.standard.removeObject(forKey: Self.cacheKey)
        UserDefaults.standard.removeObject(forKey: Self.fetchedKey)
        items = Self.merged(remote: [])
        // 第十九轮：内置更新条目首次出现时先标已读，免得一次亮十几个红点；
        // 之后新版本加的条目没读过，照常亮红点提醒
        let seedKey = "od_update_notices_seeded_v1"
        if !UserDefaults.standard.bool(forKey: seedKey) {
            UserDefaults.standard.set(true, forKey: seedKey)
            markRead(DDUpdateNotices.all.map(\.id))
        }
    }

    /// 只留 dou一下 内置版本更新，按日期新到旧。
    /// remote 参数保留兼容旧调用，但一律忽略（第二十轮断开远程通知源）。
    static func merged(remote: [ODNotice]) -> [ODNotice] {
        _ = remote
        return DDUpdateNotices.all.sorted { ($0.date ?? "") > ($1.date ?? "") }
    }

    func markRead(_ n: ODNotice) { markRead([n.id]) }
    func markAllRead() { markRead(items.map(\.id)) }
    private func markRead(_ ids: [String]) {
        let add = ids.filter { !readIDs.contains($0) }
        guard !add.isEmpty else { return }
        readIDs = Array((readIDs + add).suffix(300))
        UserDefaults.standard.set(readIDs, forKey: Self.readKey)
    }

    /// 第二十轮：远程通知源已断开，不再联网拉通知；保留空实现兼容旧调用
    /// （通知页下拉刷新/回前台检查调用它，什么都不做，列表恒为内置更新）。
    func refresh(force: Bool = false) async {
        _ = force
        let mine = Self.merged(remote: [])
        if mine != items { items = mine }
    }

    /// 该弹的下一条（没弹过、没读过、popup 不为 false）
    var pending: ODNotice? {
        let shown = UserDefaults.standard.stringArray(forKey: Self.shownKey) ?? []
        return items.first { $0.popup != false && !shown.contains($0.id) && !readIDs.contains($0.id) }
    }

    func present(_ n: ODNotice) {
        var shown = UserDefaults.standard.stringArray(forKey: Self.shownKey) ?? []
        shown = Array((shown + [n.id]).suffix(300))
        UserDefaults.standard.set(shown, forKey: Self.shownKey)
        popup = n
    }

    func open(_ n: ODNotice) {
        markRead(n)
        guard let u = n.link else { return }
        if Self.openInApp?(u) == true { return }
        UIApplication.shared.open(u)
    }

    static var version: String { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0" }

    nonisolated static func parse(_ data: Data) -> [ODNotice] {
        struct Box: Decodable { let notices: [ODNotice] }
        return (try? JSONDecoder().decode(Box.self, from: data))?.notices ?? []
    }

    nonisolated static func applies(_ n: ODNotice, app: String, version: String) -> Bool {
        if let apps = n.apps, !apps.isEmpty, !apps.contains(app) { return false }
        return matches(n.versions?[app], version)
    }

    /// 版本条件："<2.3.0" / "<=…" / ">=…" / ">…" / "=…"，多个用空格隔开（同时满足）
    nonisolated static func matches(_ rule: String?, _ version: String) -> Bool {
        guard let rule, !rule.trimmingCharacters(in: .whitespaces).isEmpty else { return true }
        for part in rule.split(separator: " ") {
            let s = String(part)
            guard let op = ["<=", ">=", "<", ">", "="].first(where: { s.hasPrefix($0) }) else { continue }
            let c = compare(version, String(s.dropFirst(op.count)))
            let ok: Bool = switch op {
            case "<=": c <= 0
            case ">=": c >= 0
            case "<": c < 0
            case ">": c > 0
            default: c == 0
            }
            if !ok { return false }
        }
        return true
    }

    nonisolated static func compare(_ a: String, _ b: String) -> Int {
        func parts(_ s: String) -> [Int] { s.trimmingCharacters(in: CharacterSet(charactersIn: "vV")).split(separator: ".").map { Int($0) ?? 0 } }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? -1 : 1 }
        }
        return 0
    }
}

/// 挂在根视图上：启动 / 回前台拉通知，有新通知且屏幕上没别的弹窗就弹一张卡片。
struct ODNoticeHost: ViewModifier {
    var accent: Color = .accentColor
    @ObservedObject private var store = ODNoticeStore.shared
    @Environment(\.scenePhase) private var phase
    @State private var ready = false

    func body(content: Content) -> some View {
        content
            .task {
                // 等首屏和更新提示先走，免得两个弹窗抢
                try? await Task.sleep(for: .seconds(6))
                ready = true
                await check(force: true)
            }
            .onChange(of: phase) { _, p in
                if ready, p == .active { Task { await check(force: false) } }
            }
            .sheet(item: $store.popup) { n in
                ODNoticePopup(notice: n, accent: accent)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
    }

    private func check(force: Bool) async {
        if ProcessInfo.processInfo.environment["OD_NOTICE_OFF"] == "1" { return }
        await store.refresh(force: force)
        guard store.popup == nil, let n = store.pending, !Self.busy() else { return }
        store.present(n)
    }

    /// 屏幕上已有弹窗 / 全屏页（更新提示、播放器……）就先不弹
    private static func busy() -> Bool {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let root = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController else { return true }
        return root.presentedViewController != nil
    }
}

/// 新通知弹窗
struct ODNoticePopup: View {
    let notice: ODNotice
    var accent: Color = .accentColor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "bell.badge.fill").foregroundStyle(.orange)
                Text("通知").font(.subheadline.weight(.semibold)).foregroundStyle(DDPalette.textSecondary)
                Spacer()
                if let d = notice.date { Text(d).font(.footnote).foregroundStyle(.tertiary) }
            }
            Text(notice.title).font(.title2.bold())
            ScrollView {
                Text(notice.bodyText).font(.body).foregroundStyle(DDPalette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 12) {
                Button { ODNoticeStore.shared.markRead(notice); dismiss() } label: {
                    Text("知道了").font(.body.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 46)
                        .background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("notice.ok")
                if notice.link != nil {
                    Button { dismiss(); ODNoticeStore.shared.open(notice) } label: {
                        Text(notice.action ?? "去看看").font(.body.weight(.bold)).foregroundStyle(DDPalette.onMedia)
                            .frame(maxWidth: .infinity).frame(height: 46)
                            .background(accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("notice.action")
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
        .frame(maxWidth: .infinity)
        // 划掉也算看过
        .onDisappear { ODNoticeStore.shared.markRead(notice) }
    }
}

/// 设置 →「通知」：历史通知，未读红点，点开即已读
struct ODNoticesScreen: View {
    var accent: Color = .accentColor
    var rowBackground: Color? = nil
    var titleColor: Color = .primary
    var subtitleColor: Color = .secondary
    @ObservedObject private var store = ODNoticeStore.shared
    @State private var loading = false

    var body: some View {
        List {
            if store.items.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "bell.slash").font(.system(size: 30)).foregroundStyle(subtitleColor)
                        Text(loading ? "正在获取…" : "暂时没有通知").foregroundStyle(subtitleColor)
                        Text("dou一下 的更新内容会在这里发").font(.footnote).foregroundStyle(subtitleColor.opacity(0.8))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 36)
                }
                .listRowBackground(rowBackground)
            } else {
                ForEach(store.items) { n in
                    Section { card(n) }.listRowBackground(rowBackground)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("通知")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.unread > 0 {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("全部已读") { store.markAllRead() }.tint(accent)
                }
            }
        }
        .refreshable { await store.refresh(force: true) }
        .task { loading = true; await store.refresh(force: true); loading = false }
    }

    private func card(_ n: ODNotice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if !store.isRead(n) { Circle().fill(Color.red).frame(width: 8, height: 8) }
                Text(n.title).font(.headline).foregroundStyle(titleColor)
                Spacer()
                if let d = n.date { Text(d).font(.caption).foregroundStyle(subtitleColor) }
            }
            Text(n.bodyText).font(.subheadline).foregroundStyle(subtitleColor).fixedSize(horizontal: false, vertical: true)
            if n.link != nil {
                Button { store.open(n) } label: {
                    HStack(spacing: 4) {
                        Text(n.action ?? "去看看").font(.subheadline.weight(.semibold))
                        Image(systemName: "arrow.up.right").font(.caption.weight(.bold))
                    }
                    .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { store.markRead(n) }
        .accessibilityIdentifier("notice.item.\(n.id)")
    }
}
