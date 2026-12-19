import SwiftUI

/// 完整设置页：「更多 → 设置」点进来。行样式与 GuoDuo 一致：苹果设置同款分组定色图标块、绿色开关 + 标题 / 小字说明 + 右侧控件。
/// 当前视频相关的操作（转发 / 不感兴趣 / 下载 / 倍速 / 静音 / 听书 / 自动连播 / 发弹幕）和铺满宽度都在播放页菜单，这里不重复。
struct DYSettingsScreen: View {
    /// 清缓存后让宿主把当前视频重新挂回播放器
    var onCacheCleared: () -> Void = {}
    var offlineCandidateSource: ((Int) async throws -> [DYAweme])?
    var offlineInteractionBridge: DouyinBridge?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @AppStorage(DDAppearance.key) private var appearance = DDAppearance.system.rawValue
    @AppStorage(DDChromeMode.key) private var chromeMode = DDChromeMode.classic.rawValue
    @AppStorage(DDHomeLayout.key) private var homeLayout = DDHomeLayout.douyin.rawValue
    @AppStorage(DDHomeLayout.switchEnabledKey) private var layoutSwitchEnabled = true
    @AppStorage(DYConceptMetrics.railGlassKey) private var conceptRailGlass = true
    @AppStorage(DYDuoStatusPrefs.outerShowKey) private var outerStatusShown = false
    @AppStorage(DDFrameRateCap.key) private var cap60 = false
    @AppStorage(DYDuoStatusPrefs.alignOuterKey) private var alignOuter = false
    @AppStorage(DYDuoStatusPrefs.alignInnerKey) private var alignInner = true
    @AppStorage(DYLetterboxFill.key) private var letterboxBlur = DYLetterboxFill.defaultOn
    @AppStorage(DYAutoPiP.storageKey) private var autoPiP = false
    @AppStorage(DYLaunchMute.key) private var launchMuted = false
    @AppStorage(DYHashtagFilter.storageKey) private var blockedHashtags = ""
    @AppStorage(DYFeedExtras.liveKey) private var feedLive = true
    @AppStorage(DYFeedExtras.adKey) private var feedAds = true
    @AppStorage(DYFeedExtras.productKey) private var feedProduct = true
    @AppStorage(DDRecommendRanker.enabledKey) private var smartRecommend = true
    @State private var showResetProfile = false
    @AppStorage("douyin_danmaku_v1") private var danmakuEnabled = true
    @State private var danmakuExpanded = false
    @State private var twoFingerExpanded = false
    @AppStorage(DYDanmakuPolicy.densityKey) private var density = DYDanmakuPolicy.Density.standard.rawValue
    @AppStorage(DYDanmakuStyle.fontSizeKey) private var danmakuFontSize = DYDanmakuStyle.defaultFontSize
    @AppStorage(DYDanmakuStyle.opacityKey) private var danmakuOpacity = DYDanmakuStyle.defaultOpacity
    @AppStorage(DYDMNotificationSettings.notifyKey) private var dmNotifications = true
    @AppStorage("douyin_wide_landscape_v1") private var landscapeOnly = false
    @AppStorage("douyin_portrait_mix_v1") private var portraitMix = false
    @AppStorage(DYVideoQuality.wifiKey) private var wifiQuality = DYVideoQuality.auto.rawValue
    @AppStorage(DYVideoQuality.cellularKey) private var cellularQuality = DYVideoQuality.auto.rawValue
    @State private var cacheBytes: Int64?
    @State private var feedback = FCFeedbackStore.shared
    @ObservedObject private var notices = ODNoticeStore.shared

    private var accent: Color { theme.accent.color(for: scheme) }
    var body: some View {
        NavigationStack {
            ScrollView {
              LazyVStack(spacing: 14) {
                DDGlassSection(title: "界面") {
                    DDSettingRow(icon: "circle.lefthalf.filled", tint: DDSettingTint.gray, title: "外观") {
                        Picker("外观", selection: $appearance) {
                            ForEach(DDAppearance.allCases) { mode in
                                Text(mode.title).tag(mode.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 192)
                        .accessibilityIdentifier("settings.appearance")
                    }
                    // 第十四轮追加：这里不再能切换模式，改成开关——打开允许模式切换、
                    // 各界面左上角显示模式切换按钮；关闭左上角不显示并固定抖音
                    //（当前在哔哩哔哩/YouTube 时切回抖音，避免没有返回入口）。
                    DDSettingRow(icon: "rectangle.3.group.fill", tint: DDSettingTint.gray, title: "界面模式",
                                 subtitle: layoutSwitchEnabled
                                     ? "允许切换 · 左上角显示模式按钮，每次打开默认 Netflix"
                                     : "已关闭 · 左上角不显示，固定 Netflix 模式") {
                        Toggle("界面模式", isOn: Binding(
                            get: { layoutSwitchEnabled },
                            set: { on in
                                layoutSwitchEnabled = on
                                if !on { homeLayout = DDHomeLayout.douyin.rawValue }
                            }
                        )).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.layoutSwitch")
                    }
                    if chromeMode == DDChromeMode.conceptRail.rawValue {
                        DDSettingRow(icon: "capsule.portrait", tint: DDSettingTint.gray, title: "按钮胶囊",
                                     subtitle: conceptRailGlass ? "右侧按钮列带玻璃胶囊底" : "右侧按钮只显示图标") {
                            Toggle("按钮胶囊", isOn: $conceptRailGlass).labelsHidden().tint(Color(uiColor: .systemGreen))
                                .accessibilityIdentifier("settings.conceptRailGlass")
                        }
                        NavigationLink {
                            DYConceptNavSlotsScreen()
                        } label: {
                            DDSettingRow(icon: "square.grid.3x1.below.line.grid.1x2", tint: DDSettingTint.gray, title: "导航胶囊图标",
                                         subtitle: "换掉推荐以外的三个图标", showsChevron: true) { EmptyView() }
                        }
                        .accessibilityIdentifier("settings.navSlots")
                    }
                }

                if DYDuoMetrics.isDuoHardware {
                    DDGlassSection(title: "时间电池") {
                        DDSettingRow(icon: "clock", tint: DDSettingTint.gray, title: "外屏显示时间 / 电池",
                                     subtitle: outerStatusShown ? "合上用外屏时，播放中也一直显示" : "合上用外屏播放时藏起来，画面更干净") {
                            Toggle("外屏显示时间 / 电池", isOn: $outerStatusShown).labelsHidden().tint(Color(uiColor: .systemGreen))
                                .accessibilityIdentifier("settings.duoOuterStatus")
                        }
                        DDSettingRow(icon: "iphone.gen3", tint: DDSettingTint.gray, title: "外屏菜单对齐时间 / 电池",
                                     subtitle: "概念模式：外屏横放时，右侧两根胶囊和系统时间 / 电池那一列对齐") {
                            Toggle("外屏菜单对齐时间 / 电池", isOn: $alignOuter).labelsHidden().tint(Color(uiColor: .systemGreen))
                                .accessibilityIdentifier("settings.duoAlignOuter")
                        }
                        DDSettingRow(icon: "ipad.landscape", tint: DDSettingTint.gray, title: "内屏菜单对齐时间 / 电池",
                                     subtitle: "概念模式：展开横放时，右侧两根胶囊和系统时间 / 电池那一列对齐") {
                            Toggle("内屏菜单对齐时间 / 电池", isOn: $alignInner).labelsHidden().tint(Color(uiColor: .systemGreen))
                                .accessibilityIdentifier("settings.duoAlignInner")
                        }
                    }
                }

                DDGlassSection(title: "清晰度", footer: "自动：用这条视频最清晰的一档。选固定清晰度时，没有这一档就用比它低的最近一档。") {
                    DDSettingRow(icon: "wifi", tint: DDSettingTint.blue, title: "Wi-Fi 清晰度") {
                        Picker("Wi-Fi 清晰度", selection: $wifiQuality) {
                            ForEach(DYVideoQuality.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .labelsHidden()
                        .accessibilityIdentifier("settings.quality.wifi")
                    }
                    DDSettingRow(icon: "antenna.radiowaves.left.and.right", tint: DDSettingTint.blue, title: "蜂窝数据清晰度") {
                        Picker("蜂窝数据清晰度", selection: $cellularQuality) {
                            ForEach(DYVideoQuality.allCases) { Text($0.title).tag($0.rawValue) }
                        }
                        .labelsHidden()
                        .accessibilityIdentifier("settings.quality.cellular")
                    }
                }

                DDGlassSection(title: "播放", footer: "倍速、静音、听书、自动连播、铺满宽度、发弹幕在播放页菜单里。") {
                    DDSettingRow(icon: "sun.max.fill", tint: DDSettingTint.orange, title: "黑边填充",
                                 subtitle: "没铺满时用封面模糊铺底；关掉为纯黑") {
                        Toggle("黑边填充", isOn: $letterboxBlur).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.letterbox")
                    }
                    DDSettingRow(icon: "leaf.fill", tint: DDSettingTint.orange, title: "省电帧率",
                                 subtitle: "划视频的收尾动画最多 60 帧，省电少发热；手指拖动时不受影响") {
                        Toggle("省电帧率", isOn: $cap60).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.cap60")
                    }
                    DDSettingRow(icon: "speaker.slash.fill", tint: DDSettingTint.orange, title: "打开时默认静音", subtitle: "不打断正在放的音乐") {
                        Toggle("打开时默认静音", isOn: $launchMuted).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.launch.muted")
                    }
                    DDSettingRow(icon: "text.bubble.fill", tint: DDSettingTint.orange, title: "弹幕") {
                        HStack(spacing: 10) {
                            if danmakuEnabled {
                                DDFoldChevron(expanded: $danmakuExpanded, id: "settings.danmaku.expand")
                            }
                            Toggle("显示弹幕", isOn: $danmakuEnabled).labelsHidden().tint(Color(uiColor: .systemGreen))
                                .accessibilityIdentifier("douyin.danmaku.enabled")
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if danmakuEnabled { withAnimation(.snappy(duration: 0.2)) { danmakuExpanded.toggle() } } }
                    if danmakuEnabled, danmakuExpanded {
                        DDSettingRow(icon: "line.3.horizontal.decrease", tint: DDSettingTint.orange, title: "弹幕密度") {
                            Picker("弹幕密度", selection: $density) {
                                ForEach(DYDanmakuPolicy.Density.allCases) { Text($0.title).tag($0.rawValue) }
                            }
                            .labelsHidden()
                            .accessibilityIdentifier("douyin.danmaku.density")
                        }
                        .padding(.leading, 16)
                        DDSettingRow(icon: "textformat.size", tint: DDSettingTint.orange, title: "弹幕字体大小", subtitle: "\(Int(danmakuFontSize.rounded())) pt") {
                            Slider(value: $danmakuFontSize, in: DYDanmakuStyle.fontSizeRange, step: 1)
                                .frame(width: 150)
                                .accessibilityIdentifier("douyin.danmaku.fontSize")
                        }
                        .padding(.leading, 16)
                        DDSettingRow(icon: "circle.lefthalf.filled", tint: DDSettingTint.orange, title: "弹幕透明度", subtitle: "\(Int((danmakuOpacity * 100).rounded()))%") {
                            Slider(value: $danmakuOpacity, in: DYDanmakuStyle.opacityRange, step: 0.05)
                                .frame(width: 150)
                                .accessibilityIdentifier("douyin.danmaku.opacity")
                        }
                        .padding(.leading, 16)
                    }
                    DDSettingRow(icon: "pip.enter", tint: DDSettingTint.orange, title: "离开应用时自动画中画") {
                        Toggle("离开应用时自动画中画", isOn: $autoPiP).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.autoPip")
                    }
                }

                deferredSections // 第十八轮：全部分区立即出现（LazyVStack 本就懒建），不再延迟 650ms 让人以为设置丢了
              }
              .padding(.horizontal, 12)
              .padding(.top, 6)
              .padding(.bottom, 20)
            }
            .ddSettingsGlassBackdrop(scheme: scheme)
            // 苹果设置同款：菜单当前值灰色，开关绿色
            .tint(.secondary)
            .confirmationDialog("重置兴趣画像？", isPresented: $showResetProfile, titleVisibility: .visible) {
                Button("重置", role: .destructive) { DDRecommendRanker.shared.resetProfile() }
                Button("取消", role: .cancel) {}
            } message: { Text("本机记录的作者/话题偏好会被清掉，推荐回到抖音原生顺序后重新学习。") }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }.accessibilityIdentifier("settings.done")
                }
            }
            .task {
                // 缓存统计晚一点：它回来会触发整表重排，别和用户首滑撞在一起
                try? await Task.sleep(for: .milliseconds(900))
                await loadCacheSize()
            }
        }
    }

    /// 下方分区单独推导，避免 body 太长 type-check 超时
    @ViewBuilder private var deferredSections: some View {
                DDGlassSection(title: "手势", footer: "在首页用两根手指滑动时触发。默认：上滑作者主页，下滑进出沉浸，左右滑切换分类。") {
                    DDSettingRow(icon: "hand.draw.fill", tint: DDSettingTint.orange, title: "双指手势",
                                 subtitle: twoFingerExpanded ? nil : "上下左右四个方向可分别设置") {
                        DDFoldChevron(expanded: $twoFingerExpanded, id: "settings.twoFinger.expand")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.snappy(duration: 0.2)) { twoFingerExpanded.toggle() } }
                    if twoFingerExpanded {
                        DYTwoFingerSettingRow(dir: .up, symbol: "arrow.up", title: "双指上滑").padding(.leading, 16)
                        DYTwoFingerSettingRow(dir: .down, symbol: "arrow.down", title: "双指下滑").padding(.leading, 16)
                        DYTwoFingerSettingRow(dir: .left, symbol: "arrow.left", title: "双指左滑").padding(.leading, 16)
                        DYTwoFingerSettingRow(dir: .right, symbol: "arrow.right", title: "双指右滑").padding(.leading, 16)
                    }
                }

                DDGlassSection(title: "推荐") {
                    NavigationLink {
                        DYHashtagFilterScreen(currentTags: [], embedded: true)
                    } label: {
                        DDSettingRow(icon: "eye.slash.fill", tint: DDSettingTint.blue, title: "按关键词屏蔽视频", showsChevron: true) {
                            let n = DYHashtagFilter(rawValue: blockedHashtags).tags.count
                            Text(n == 0 ? "未设置" : "已屏蔽 \(n) 个").font(.subheadline).foregroundStyle(DDPalette.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("douyin.hashtags.manage")
                    DDSettingRow(icon: "rectangle.landscape.rotate", tint: DDSettingTint.blue, title: "横屏时只放横屏内容", subtitle: "横着拿或展开大屏时") {
                        Toggle("横屏时只放横屏内容", isOn: $landscapeOnly).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("douyin.landscape.only")
                    }
                    DDSettingRow(icon: "rectangle.portrait.fill", tint: DDSettingTint.blue, title: "竖屏时固定 70% 竖屏视频", subtitle: "关掉按抖音推荐原顺序") {
                        Toggle("竖屏时固定 70% 竖屏视频", isOn: $portraitMix).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.portrait.mix")
                    }
                    DDSettingRow(icon: "dot.radiowaves.left.and.right", tint: DDSettingTint.blue, title: "推荐里插入直播间") {
                        Toggle("推荐里插入直播间", isOn: $feedLive).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.feed.live")
                    }
                    DDSettingRow(icon: "megaphone.fill", tint: DDSettingTint.blue, title: "推荐里显示广告") {
                        Toggle("推荐里显示广告", isOn: $feedAds).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.feed.ads")
                    }
                    DDSettingRow(icon: "sparkles", tint: DDSettingTint.blue, title: "智能推荐（抖音原生+兴趣重排）",
                                 subtitle: smartRecommend ? "抖音原生推荐流基础上，按你的完播、点赞、收藏等在本机重排" : "纯抖音原生推荐顺序") {
                        Toggle("智能推荐（抖音原生+兴趣重排）", isOn: $smartRecommend).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.smartRecommend")
                    }
                    if smartRecommend {
                        Button { showResetProfile = true } label: {
                            DDSettingRow(icon: "arrow.counterclockwise", tint: DDSettingTint.blue, title: "重置兴趣画像",
                                         subtitle: "清掉本机记录的作者/话题偏好，重新学习") { EmptyView() }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("settings.resetProfile")
                    }
                    DDSettingRow(icon: "cart.fill", tint: DDSettingTint.blue, title: "显示视频商品", subtitle: "带货视频上的小黄车") {
                        Toggle("显示视频商品（小黄车）", isOn: $feedProduct).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.feed.product")
                    }
                }

                DDGlassSection(title: "私信") {
                    DDSettingRow(icon: "bell.badge.fill", tint: DDSettingTint.red, title: "应用内私信通知", subtitle: "App 内收到私信时顶部弹横幅") {
                        Toggle("应用内私信通知", isOn: $dmNotifications).labelsHidden().tint(Color(uiColor: .systemGreen))
                            .accessibilityIdentifier("settings.dm.notify")
                    }
                    NavigationLink {
                        DYStreakSettingsScreen()
                    } label: {
                        DDSettingRow(icon: "flame.fill", tint: DDSettingTint.orange, title: "自动续火花",
                                     subtitle: "每天检查一次，今天还没聊过的会话才发", showsChevron: true) {
                            EmptyView()
                        }
                    }
                    .accessibilityIdentifier("settings.streak")
                }

                DDGlassSection(title: "存储") {
                    NavigationLink {
                        DYOfflineDownloadScreen(candidateSource: offlineCandidateSource, interactionBridge: offlineInteractionBridge)
                    } label: {
                        DDSettingRow(icon: "tray.and.arrow.down.fill", tint: DDSettingTint.green, title: "离线视频", showsChevron: true) { EmptyView() }
                    }
                    .accessibilityIdentifier("settings.cache.offline")
                    NavigationLink {
                        DYStorageScreen(onCleared: onCacheCleared)
                    } label: {
                        DDSettingRow(icon: "externaldrive.fill", tint: DDSettingTint.green, title: "储存空间", subtitle: "视频缓存、离线视频", showsChevron: true) {
                            if let cacheBytes {
                                Text(ByteCountFormatter.string(fromByteCount: cacheBytes, countStyle: .file))
                                    .font(.subheadline.monospacedDigit()).foregroundStyle(DDPalette.textSecondary)
                            } else {
                                ProgressView().controlSize(.small)
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.storage")
                }

                DDGlassSection(title: "反馈与通知") {
                    NavigationLink { FCFeedbackScreen() } label: {
                        DDSettingRow(icon: "exclamationmark.bubble.fill", tint: DDSettingTint.blue, title: "问题反馈", subtitle: "遇到 Bug 或有建议，告诉开发者", showsChevron: true) { EmptyView() }
                    }
                    .accessibilityIdentifier("settings.feedback")
                    NavigationLink { FCMyFeedbackScreen() } label: {
                        DDSettingRow(icon: "tray.full.fill", tint: DDSettingTint.blue, title: "我的反馈",
                                     subtitle: feedback.unreadCount > 0 ? "有 \(feedback.unreadCount) 条新进度" : nil, showsChevron: true) {
                            if feedback.unreadCount > 0 {
                                Text("\(feedback.unreadCount)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(DDPalette.onMedia)
                                    .frame(minWidth: 20, minHeight: 20).background(accent, in: Capsule())
                            } else if feedback.records.count > 0 {
                                Text("\(feedback.records.count)").font(.subheadline.monospacedDigit()).foregroundStyle(DDPalette.textSecondary)
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.myFeedback")
                    NavigationLink { ODNoticesScreen(accent: accent) } label: {
                        DDSettingRow(icon: "bell.badge.fill", tint: DDSettingTint.blue, title: "通知",
                                     subtitle: notices.unread > 0 ? "有 \(notices.unread) 条新通知" : "dou一下 更新内容", showsChevron: true) {
                            if notices.unread > 0 {
                                Text("\(notices.unread)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(DDPalette.onMedia)
                                    .frame(minWidth: 20, minHeight: 20).background(Color.red, in: Capsule())
                            }
                        }
                    }
                    .accessibilityIdentifier("settings.notices")
                }

                DDGlassSection(title: "关于") {
                    NavigationLink { DDAboutScreen() } label: {
                        DDSettingRow(icon: "info.circle.fill", tint: DDSettingTint.gray, title: "关于 dou一下",
                                     subtitle: "laimao570 · GitHub", showsChevron: true) {
                            Text("v\(DDUpdateChecker.currentVersion)").font(.subheadline.monospacedDigit()).foregroundStyle(DDPalette.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("douyin.about.entry")
                }
    }

    /// 只算缓存（视频 + 离线 + 图片 + 网页数据），不含 App 本体
    private func loadCacheSize() async {
        // 轻量统计：只扫缓存类目，不全盘枚举 App 本体和 Documents
        cacheBytes = try? await DYStorageFiles.shared.settingsCacheBytes()
    }
}


/// 设置分组液态玻璃卡：整个分组一块液态玻璃（不是每行一块），
/// 设置页是静态页、背景是固定渐变，滚动时只采样可见的几块，不压视频不拖帧。
struct DDGlassSection<Content: View>: View {
    let title: String?
    var footer: String? = nil
    @ViewBuilder var content: () -> Content

    init(title: String?, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    .padding(.leading, 16)
            }
            VStack(spacing: 0) { content() }
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .ddLiquidGlassCard(cornerRadius: 26)
                // 第十二轮：不再叠 shadow——玻璃卡本身已有边缘高光，阴影在弹出/滚动时逐帧离屏合成
            if let footer {
                Text(footer).font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    .padding(.horizontal, 16)
            }
        }
    }
}

extension View {
    /// 设置页玻璃底衬：固定柔和彩色光晕（不随滚动动），玻璃卡滑过时有折射感。
    /// 第十二轮：光晕用径向渐变直接画，不再 Circle+blur(90~100)——大半径模糊在 sheet
    /// 弹出动画期间每帧离屏重算，是点设置卡顿的主因；渐变是纯合成层，动画只挪位置。
    func ddSettingsGlassBackdrop(scheme: ColorScheme) -> some View {
        background {
            ZStack {
                DDPalette.background
                RadialGradient(colors: [Color.blue.opacity(scheme == .dark ? 0.38 : 0.30), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 420)
                RadialGradient(colors: [Color.purple.opacity(scheme == .dark ? 0.32 : 0.24), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 380)
                RadialGradient(colors: [Color.pink.opacity(scheme == .dark ? 0.26 : 0.20), .clear],
                               center: .bottomLeading, startRadius: 0, endRadius: 400)
            }
            .ignoresSafeArea()
        }
    }
}

/// 设置图标块只用这 5 个系统色（苹果设置同款），按分组定色，不一行一个色
enum DDSettingTint {
    static let gray = Color(uiColor: .systemGray)
    static let blue = Color(uiColor: .systemBlue)
    static let orange = Color(uiColor: .systemOrange)
    static let green = Color(uiColor: .systemGreen)
    static let red = Color(uiColor: .systemRed)
}

/// 设置行：苹果「设置」同款 29pt 渐变圆角图标块（白图标）+ 标题 / 小字说明 + 右侧控件（与 GuoDuo 同款）。
/// `tint` 只传 DDSettingTint 这 5 个色，同一分组用同一色。
struct DDSettingRow<Trailing: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    /// ScrollView 里 NavigationLink 没有系统箭头，设置页的跳转行手动补
    var showsChevron = false
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(DDPalette.onMedia)
                .frame(width: 34, height: 22)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body).foregroundStyle(DDPalette.textPrimary).layoutPriority(1)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(DDPalette.textSecondary) }
            }
            Spacer(minLength: 8)
            trailing()
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}

/// 折叠行右侧的展开箭头：收起朝右，展开朝下
struct DDFoldChevron: View {
    @Binding var expanded: Bool
    let id: String
    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { expanded.toggle() } } label: {
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .rotationEffect(.degrees(expanded ? 90 : 0))
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "收起" : "展开")
        .accessibilityIdentifier(id)
    }
}

/// 「更多」菜单里的设置入口：点一下打开完整设置页（不再是层层子菜单）。
struct DYSettingsButton: View {
    @Environment(\.dyOpenSettings) private var open
    var body: some View {
        if let open {
            Button("设置", systemImage: "gearshape") { open() }
                .accessibilityIdentifier("douyin.settings")
        }
    }
}

extension EnvironmentValues {
    @Entry var dyOpenSettings: (() -> Void)? = nil
}


/// 双指手势设置行：一个方向一行，选这个方向触发的动作（存 UserDefaults，首页下次手势起生效）。
private struct DYTwoFingerSettingRow: View {
    let dir: DYTwoFingerSwipe.Direction
    let symbol: String
    let title: String
    @AppStorage private var choice: String

    init(dir: DYTwoFingerSwipe.Direction, symbol: String, title: String) {
        self.dir = dir
        self.symbol = symbol
        self.title = title
        _choice = AppStorage(wrappedValue: DYTwoFingerSwipe.Choice.standard.rawValue, DYTwoFingerSwipe.storageKey(dir))
    }

    var body: some View {
        DDSettingRow(icon: symbol, tint: DDSettingTint.orange, title: title) {
            Picker(title, selection: $choice) {
                ForEach(DYTwoFingerSwipe.Choice.allCases) { c in
                    Text(c.title).tag(c.rawValue)
                }
            }
            .labelsHidden()
            .accessibilityIdentifier("settings.twoFinger.\(dir)")
        }
    }
}


/// 核心亮点横滑卡：图标压扁成宽胶囊，内容精简，一行左右滑。
private struct DDHighlightCard: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(DDPalette.onMedia)
                .frame(width: 36, height: 22)
                .background(DDSettingTint.blue.gradient, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(DDPalette.textPrimary).lineLimit(1)
            Text(subtitle).font(.caption2).foregroundStyle(DDPalette.textSecondary).lineLimit(1)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(width: 132, alignment: .leading)
        .background(DDPalette.textSecondary.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// 关于页（原版样式）：App 与维护者简介，条目点开跳 GitHub。
struct DDAboutScreen: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        ScrollView {
          LazyVStack(spacing: 14) {
            DDGlassSection(title: nil) {
                VStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.system(size: 30, weight: .bold)).foregroundStyle(DDPalette.onMedia)
                        .frame(width: 96, height: 52)
                        .background(Color(red: 0.10, green: 0.43, blue: 0.88),
                                    in: .rect(cornerRadius: 16, style: .continuous))
                    Text("dou一下").font(.title2.weight(.bold))
                    Text("刷抖音也有很多种方式").font(.subheadline).foregroundStyle(DDPalette.textSecondary)
                    Text("版本 \(DDUpdateChecker.currentVersion)").font(.footnote.monospacedDigit()).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            DDGlassSection(title: "核心亮点") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        DDHighlightCard(icon: "rectangle.grid.2x2.fill", title: "三种布局", subtitle: "Netflix · Bilibili · YouTube")
                        DDHighlightCard(icon: "circle.lefthalf.filled", title: "透明玻璃", subtitle: "通透、字清")
                        DDHighlightCard(icon: "bolt.fill", title: "流畅优先", subtitle: "高刷预加载")
                        DDHighlightCard(icon: "checkmark.seal.fill", title: "真实数据", subtitle: "官方接口")
                        DDHighlightCard(icon: "message.fill", title: "消息群聊", subtitle: "私信 · 群聊")
                        DDHighlightCard(icon: "play.rectangle.fill", title: "评论直播", subtitle: "弹幕 · 搜索")
                    }
                    .padding(.vertical, 6)
                }
                .scrollClipDisabled()
            }
            DDGlassSection(title: "维护者") {
                DDSettingRow(icon: "person.crop.circle.fill", tint: DDSettingTint.blue, title: "laimao570",
                             subtitle: "维护者") { EmptyView() }
                Button { openURL(URL(string: "https://github.com/laimao570")!) } label: {
                    DDSettingRow(icon: "link.circle.fill", tint: DDSettingTint.blue, title: "GitHub 主页",
                                 subtitle: "github.com/laimao570") {
                        Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("about.github.profile")
            }
            DDGlassSection(title: "致谢", footer: "名单内全部为参考。") {
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "DouDuo",
                             subtitle: "参考") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "Amor5207/douyin-tv",
                             subtitle: "参考") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "xianyulolo8/douyin-spark",
                             subtitle: "参考") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "jiajia2222/Moumusic",
                             subtitle: "参考") { EmptyView() }
            }
            DDGlassSection(title: "GitHub", footer: "开源免费 · 非官方。问题与建议可在设置 → 问题反馈里告诉开发者。") {
                DDSettingRow(icon: "play.rectangle.fill", tint: DDSettingTint.gray, title: "dou-yixia",
                             subtitle: "刷抖音也有很多种方式") { EmptyView() }
                Button { openURL(DDUpdateChecker.repoURL) } label: {
                    DDSettingRow(icon: "chevron.left.forwardslash.chevron.right", tint: DDSettingTint.gray,
                                 title: "GitHub 项目主页", subtitle: "github.com/laimao570/dou-yixia") {
                        Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("about.github.repo")
            }
          }
          .padding(.horizontal, 12)
          .padding(.top, 6)
          .padding(.bottom, 20)
        }
        .ddSettingsGlassBackdrop(scheme: scheme)
        .navigationTitle("关于 dou一下")
        .navigationBarTitleDisplayMode(.inline)
    }
}
