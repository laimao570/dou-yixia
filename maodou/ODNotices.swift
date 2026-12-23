// 通知页（第十九轮起更新内容发布在这里；第二十轮 Kai：把不属于他的删掉，只留 猫抖双包 更新内容）。
// 第二十轮起断开远程通知源：以前拉共享通知源、apps 为空的通知全 App 都发，
// 其他 App 的卡片（如音多 2.0）混进通知页。现在只展示内置 猫抖双包 版本更新，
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
    /// 只发给哪些 App（maodouios15 / guoduo / oneduo / yinduo）；空 = 全部
    var apps: [String]?
    /// 按 App 限版本，如 {"maodou": "<2.3.0"}；没写 = 全部版本
    var versions: [String: String]?

    var link: URL? { url.flatMap { URL(string: $0.trimmingCharacters(in: .whitespaces)) } }
    var bodyText: AttributedString {
        (try? AttributedString(markdown: body, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(body)
    }
}

/// 更新内容发布在通知页：只保留最新版本条目，卡片式标题 + 日期 + 更新条目。
/// 后续每发一版，在这里最前面加一条（与 docs/releases/v<版本>.md 同步），
/// 新条目 id 没读过 → 通知入口亮红点；popup=false 不弹窗打扰。
enum DDUpdateNotices {
    static let all: [ODNotice] = [
        ODNotice(id: "update-1.4.8", title: "\(DDBrand.displayName) 1.4.8 更新",
                 body: """
本次更新：
【修复】
· 悬浮按钮跟手修复：视频/消息/主页悬浮钮落指即 1:1 跟随，不再慢半拍、抖着追；扇形滑选高亮项全量牵引跟手
· 按钮重影修复：全 App 按钮/胶囊/输入框改单层清晰轮廓，聊天返回钮、语音/表情/+ 钮等不再双重描边重影
· 返回键高度统一：以消息页为准，互动视频打开页、作者主页、搜索、聊天等左上返回圆钮全部同一高度，不再一高一低
· 直播修复：上下滑换台不再滑了不换内容；横屏切回竖屏不再异常卡顿；退出直播间声音立即停，不再跟回主页
· 直播设置菜单不再卡：点开「…」面板流畅跟手；带货直播间小黄车补齐显示，点按跳官方商品页；直播间右方横屏按钮去掉（设置菜单里「横屏观看」保留）
【优化】
· 底部胶囊拖动更跟手；删掉首次手势说明弹窗，不再打扰（双指手势功能保留，设置里照常可调）
· 内核与超分优化：兜底内核默认自动（mpv 优先、起不来回退 VLC）；Anime4K 默认自动，低清自动超分、高清/HDR/低电量自动关，手动选效率/画质时低清视频主动超分
""", date: "2026-12-23", popup: false)
    ]
}

@MainActor
final class ODNoticeStore: ObservableObject {
    static let shared = ODNoticeStore()
    /// App 自己能打开的链接（抖音视频 / 主页在本 App 里开），返回 false 再交给系统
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

    /// 只留 猫抖双包 内置版本更新，按日期新到旧。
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
                try? await ddSleep(seconds: Double(6))
                ready = true
                await check(force: true)
            }
            .ddOnChange(of: phase) { _, p in
                if ready, p == .active { Task { await check(force: false) } }
            }
            .sheet(item: $store.popup) { n in
                ODNoticePopup(notice: n, accent: accent)
                    .ddPresentationDetents([.medium, .large])
                    .ddPresentationDragIndicator(.visible)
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
                        Text("\(DDBrand.displayName)的更新内容会在这里发").font(.footnote).foregroundStyle(subtitleColor.opacity(0.8))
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
