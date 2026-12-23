import SwiftUI

/// 完整设置页：「更多 → 设置」点进来。行样式与 GuoDuo 一致：苹果设置同款分组定色图标块、绿色开关 + 标题 / 小字说明 + 右侧控件。
/// 当前视频相关的操作（转发 / 不感兴趣 / 下载 / 倍速 / 静音 / 听书 / 自动连播 / 发弹幕）都在播放页菜单，这里不重复；画面大小按统一规则自动处理，设置里不放选项。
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
    @AppStorage(DDGlassStyle.key) private var glassStyle = DDGlassStyle.frosted.rawValue
    @AppStorage(DDHomeLayout.key) private var homeLayout = DDHomeLayout.douyin.rawValue
    @AppStorage(DDHomeLayout.switchEnabledKey) private var layoutSwitchEnabled = true
    @AppStorage(DDRecommendRanker.enabledKey) private var smartRecommend = true
    @State private var showResetProfile = false
    @AppStorage("douyin_danmaku_v1") private var danmakuEnabled = true
    @State private var danmakuExpanded = false
    @State private var twoFingerExpanded = false

    private var accent: Color { theme.accent.color(for: scheme) }
    var body: some View {
        DDNavStack {
            ScrollView {
              LazyVStack(spacing: DDSettingsMetrics.sectionSpacing) {
                DDGlassSection(title: "界面") {
                    DDSettingSegmentedRow(icon: "circle.lefthalf.fill", tint: DDSettingTint.gray, title: "外观") {
                        Picker("外观", selection: $appearance) {
                            ForEach(DDAppearance.allCases) { mode in
                                Text(mode.title).tag(mode.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("settings.appearance")
                    }
                    DDSettingSegmentedRow(icon: "circle.dashed", tint: DDSettingTint.gray, title: "玻璃效果",
                                 subtitle: (DDGlassStyle(rawValue: glassStyle) ?? .frosted).subtitle,
                                 expandableSubtitle: true) {
                        Picker("玻璃效果", selection: $glassStyle) {
                            ForEach(DDGlassStyle.allCases) { style in
                                Text(style.title).tag(style.rawValue)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("settings.glassStyle")
                    }
                    // 第十四轮追加：这里不再能切换模式，改成开关——打开允许模式切换、
                    // 各界面左上角显示模式切换按钮；关闭左上角不显示并固定抖音
                    //（当前在哔哩哔哩/YouTube 时切回抖音，避免没有返回入口）。
                    DDSettingRow(icon: "rectangle.3.group.fill", tint: DDSettingTint.gray, title: "界面模式",
                                 subtitle: layoutSwitchEnabled
                                     ? "允许切换 · 底栏胶囊「布局」切换，每次打开默认布局一"
                                     : "已关闭 · 底栏不显示布局，固定布局一",
                                 expandableSubtitle: true) {
                        Toggle("界面模式", isOn: Binding(
                            get: { layoutSwitchEnabled },
                            set: { on in
                                layoutSwitchEnabled = on
                                if !on { homeLayout = DDHomeLayout.douyin.rawValue }
                            }
                        )).labelsHidden().tint(Color(uiColor: .systemGreen)).ddNormalSwitch()
                            .accessibilityIdentifier("settings.layoutSwitch")
                    }
                }

                if DYDuoMetrics.isDuoHardware {
                    DDGlassSection(title: "时间电池") {
                        DDSettingToggleRow(icon: "clock", tint: DDSettingTint.gray, title: "外屏显示时间 / 电池",
                                     subtitle: "合上用外屏播放时是否一直显示时间 / 电池",
                                     key: DYDuoStatusPrefs.outerShowKey, defaultValue: false,
                                     id: "settings.duoOuterStatus")
                    }
                }

                DDGlassSection(title: "清晰度", footerExpandable: true, footer: "自动：用这条视频最清晰的一档。选固定清晰度时，没有这一档就用比它低的最近一档。") {
                    DDSettingPickerRow(icon: "wifi", tint: DDSettingTint.blue, title: "Wi-Fi 清晰度",
                                       key: DYVideoQuality.wifiKey, defaultValue: DYVideoQuality.auto.rawValue,
                                       options: DYVideoQuality.allCases.map { ($0.rawValue, $0.title) },
                                       id: "settings.quality.wifi")
                    DDSettingPickerRow(icon: "antenna.radiowaves.left.and.right", tint: DDSettingTint.blue, title: "蜂窝数据清晰度",
                                       key: DYVideoQuality.cellularKey, defaultValue: DYVideoQuality.auto.rawValue,
                                       options: DYVideoQuality.allCases.map { ($0.rawValue, $0.title) },
                                       id: "settings.quality.cellular")
                }

                DDGlassSection(title: "播放", footerExpandable: true, footer: "倍速、静音、听书、自动连播、发弹幕在播放页菜单里。大画面自动铺满，小画面自动居中。") {
                    DDSettingToggleRow(icon: "sun.max.fill", tint: DDSettingTint.orange, title: "黑边填充",
                                 subtitle: "没铺满时用封面模糊铺底；关掉为纯黑",
                                 key: DYLetterboxFill.key, defaultValue: DYLetterboxFill.defaultOn,
                                 id: "settings.letterbox")
                    DDSettingToggleRow(icon: "leaf.fill", tint: DDSettingTint.orange, title: "省电帧率",
                                 subtitle: "划视频的收尾动画最多 60 帧，省电少发热；手指拖动时不受影响",
                                 key: DDFrameRateCap.key, defaultValue: false,
                                 id: "settings.cap60") { DDHighRefreshKeeper.shared.sync() }
                    DDSettingToggleRow(icon: "speaker.slash.fill", tint: DDSettingTint.orange, title: "打开时默认静音",
                                 subtitle: "不打断正在放的音乐",
                                 key: DYLaunchMute.key, defaultValue: false,
                                 id: "settings.launch.muted")
                    DDSettingRow(icon: "text.bubble.fill", tint: DDSettingTint.orange, title: "弹幕") {
                        HStack(spacing: 10) {
                            if danmakuEnabled {
                                DDFoldChevron(expanded: $danmakuExpanded, id: "settings.danmaku.expand")
                            }
                            Toggle("显示弹幕", isOn: $danmakuEnabled).labelsHidden().tint(Color(uiColor: .systemGreen)).ddNormalSwitch()
                                .accessibilityIdentifier("douyin.danmaku.enabled")
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if danmakuEnabled { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { danmakuExpanded.toggle() } } }
                    if danmakuEnabled, danmakuExpanded {
                        DDSettingIntPickerRow(icon: "line.3.horizontal.decrease", tint: DDSettingTint.orange, title: "弹幕密度",
                                           key: DYDanmakuPolicy.densityKey,
                                           defaultValue: DYDanmakuPolicy.Density.standard.rawValue,
                                           options: DYDanmakuPolicy.Density.allCases.map { ($0.rawValue, $0.title) },
                                           id: "douyin.danmaku.density")
                        .padding(.leading, DDSettingsMetrics.subRowIndent)
                        DDSettingSliderRow(icon: "textformat.size", tint: DDSettingTint.orange, title: "弹幕字体大小",
                                           key: DYDanmakuStyle.fontSizeKey, defaultValue: DYDanmakuStyle.defaultFontSize,
                                           range: DYDanmakuStyle.fontSizeRange, step: 1,
                                           format: { "\(Int($0.rounded())) pt" },
                                           id: "douyin.danmaku.fontSize")
                        .padding(.leading, DDSettingsMetrics.subRowIndent)
                        DDSettingSliderRow(icon: "circle.lefthalf.fill", tint: DDSettingTint.orange, title: "弹幕透明度",
                                           key: DYDanmakuStyle.opacityKey, defaultValue: DYDanmakuStyle.defaultOpacity,
                                           range: DYDanmakuStyle.opacityRange, step: 0.05,
                                           format: { "\(Int(($0 * 100).rounded()))%" },
                                           id: "douyin.danmaku.opacity")
                        .padding(.leading, DDSettingsMetrics.subRowIndent)
                    }
                    DDSettingToggleRow(icon: "pawprint.fill", tint: DDSettingTint.orange, title: "抓娃娃刷",
                                       subtitle: "下拉刷新时爪子落下夹起一条视频卡",
                                       key: DDCatPlay.clawKey, defaultValue: true,
                                       id: "settings.catplay.claw")
                    DDSettingToggleRow(icon: "pawprint", tint: DDSettingTint.orange, title: "爪爪下拉",
                                       subtitle: "下拉时猫爪从顶部伸下来扒拉",
                                       key: DDCatPlay.pawKey, defaultValue: true,
                                       id: "settings.catplay.paw")
                    DDSettingToggleRow(icon: "wind", tint: DDSettingTint.orange, title: "猫尾巴扫屏",
                                       subtitle: "切视频时猫尾巴横扫转场",
                                       key: DDCatPlay.tailKey, defaultValue: true,
                                       id: "settings.catplay.tail")
                    DDSettingToggleRow(icon: "pip.enter", tint: DDSettingTint.orange, title: "离开应用时自动画中画",
                                       key: DYAutoPiP.storageKey, defaultValue: false,
                                       id: "settings.autoPip")
                    DDSettingPickerRow(icon: "play.rectangle.on.rectangle", tint: DDSettingTint.orange, title: "兜底内核",
                                       subtitle: "自动：mpv 优先接管，起不来自动回退 VLC；选 VLC 则只用 VLC",
                                       key: DDFallbackKernel.key, defaultValue: DDFallbackKernel.auto.rawValue,
                                       options: DDFallbackKernel.allCases.map { ($0.rawValue, $0.title) },
                                       id: "settings.fallbackKernel")
                    DDSettingPickerRow(icon: "wand.and.stars", tint: DDSettingTint.orange, title: "Anime4K 超分",
                                       subtitle: "自动：mpv 播低清时自动开，高清/HDR/低电量自动关；选效率/画质：低清视频主动超分，更耗电",
                                       key: DDAnime4KMode.key, defaultValue: DDAnime4KMode.auto.rawValue,
                                       options: DDAnime4KMode.allCases.map { ($0.rawValue, $0.title) },
                                       id: "settings.anime4k")
                }

                deferredSections // 第十八轮：全部分区立即出现（LazyVStack 本就懒建），不再延迟 650ms 让人以为设置丢了
              }
              .padding(.horizontal, DDSettingsMetrics.pagePadding)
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
        }
    }

    /// 下方分区单独推导，避免 body 太长 type-check 超时
    @ViewBuilder private var deferredSections: some View {
                DDGlassSection(title: "手势", footerExpandable: true, footer: "在首页用两根手指滑动时触发。默认：上滑作者主页，下滑进出沉浸，左右滑切换分类。") {
                    DDSettingRow(icon: "hand.draw.fill", tint: DDSettingTint.orange, title: "双指手势") {
                        DDFoldChevron(expanded: $twoFingerExpanded, id: "settings.twoFinger.expand")
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { twoFingerExpanded.toggle() } }
                    if twoFingerExpanded {
                        DDSettingSubtitleText(text: "上下左右四个方向可分别设置")
                        DYTwoFingerSettingRow(dir: .up, symbol: "arrow.up", title: "双指上滑").padding(.leading, DDSettingsMetrics.subRowIndent)
                        DYTwoFingerSettingRow(dir: .down, symbol: "arrow.down", title: "双指下滑").padding(.leading, DDSettingsMetrics.subRowIndent)
                        DYTwoFingerSettingRow(dir: .left, symbol: "arrow.left", title: "双指左滑").padding(.leading, DDSettingsMetrics.subRowIndent)
                        DYTwoFingerSettingRow(dir: .right, symbol: "arrow.right", title: "双指右滑").padding(.leading, DDSettingsMetrics.subRowIndent)
                    }
                }

                DDGlassSection(title: "推荐") {
                    DDSettingsHashtagRow()
                    DDSettingToggleRow(icon: "arrow.up.left.and.arrow.down.right", tint: DDSettingTint.blue, title: "横屏时只放横屏内容",
                                       subtitle: "横着拿或展开大屏时",
                                       key: "douyin_wide_landscape_v1", defaultValue: false,
                                       id: "douyin.landscape.only")
                    DDSettingToggleRow(icon: "rectangle.portrait.fill", tint: DDSettingTint.blue, title: "竖屏时固定 70% 竖屏视频",
                                       subtitle: "关掉按抖音推荐原顺序",
                                       key: "douyin_portrait_mix_v1", defaultValue: false,
                                       id: "settings.portrait.mix")
                    DDSettingToggleRow(icon: "dot.radiowaves.left.and.right", tint: DDSettingTint.blue, title: "推荐里插入直播间",
                                       subtitle: "关：所有推荐不含直播，直播只在直播页签；开：推荐里会出现直播间",
                                       key: DYFeedExtras.liveKey, defaultValue: false,
                                       id: "settings.feed.live")
                    DDSettingToggleRow(icon: "megaphone.fill", tint: DDSettingTint.blue, title: "推荐里显示广告",
                                       key: DYFeedExtras.adKey, defaultValue: true,
                                       id: "settings.feed.ads")
                    DDSettingRow(icon: "sparkles", tint: DDSettingTint.blue, title: "智能推荐",
                                 subtitle: smartRecommend ? "抖音原生推荐流基础上，按你的完播、点赞、收藏等在本机重排" : "纯抖音原生推荐顺序",
                                 expandableSubtitle: true) {
                        Toggle("智能推荐", isOn: $smartRecommend).labelsHidden().tint(Color(uiColor: .systemGreen)).ddNormalSwitch()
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
                    DDSettingToggleRow(icon: "cart.fill", tint: DDSettingTint.blue, title: "显示视频商品",
                                       subtitle: "带货视频上的小黄车",
                                       key: DYFeedExtras.productKey, defaultValue: true,
                                       id: "settings.feed.product")
                }

                DDGlassSection(title: "私信") {
                    DDSettingToggleRow(icon: "bell.badge.fill", tint: DDSettingTint.red, title: "应用内私信通知",
                                       subtitle: "App 内收到私信时顶部弹横幅",
                                       key: DYDMNotificationSettings.notifyKey, defaultValue: true,
                                       id: "settings.dm.notify")
                    NavigationLink {
                        DDDeferredPage { DYStreakSettingsScreen() }
                    } label: {
                        DDSettingRow(icon: "flame.fill", tint: DDSettingTint.red, title: "自动续火花",
                                     subtitle: "每天检查一次，今天还没聊过的会话才发", showsChevron: true) {
                            EmptyView()
                        }
                    }
                    .accessibilityIdentifier("settings.streak")
                }

                DDGlassSection(title: "存储") {
                    NavigationLink {
                        DDDeferredPage { DYOfflineDownloadScreen(candidateSource: offlineCandidateSource, interactionBridge: offlineInteractionBridge) }
                    } label: {
                        DDSettingRow(icon: "tray.and.arrow.down.fill", tint: DDSettingTint.green, title: "离线视频", showsChevron: true) { EmptyView() }
                    }
                    .accessibilityIdentifier("settings.cache.offline")
                    DDSettingsStorageRow(onCleared: onCacheCleared)
                }

                DDGlassSection(title: "通知") {
                    DDSettingsNoticesRow(accent: accent)
                }

                DDGlassSection(title: "商城探针", footerExpandable: true, footer: "临时排查：定只读商城接口存不存在。默认关，只记域名/路径/参数名/字段名。") {
                    NavigationLink {
                        DDDeferredPage { DDMallProbeScreen() }
                    } label: {
                        DDSettingRow(icon: "magnifyingglass", tint: DDSettingTint.gray, title: "商城探针",
                                     subtitle: "默认关 · 脱敏记录 · 可导出", showsChevron: true) { EmptyView() }
                    }
                    .accessibilityIdentifier("settings.mallProbe")
                }

                DDGlassSection(title: "关于") {
                    NavigationLink { DDDeferredPage { DDAboutScreen() } } label: {
                        DDSettingRow(icon: "info.circle.fill", tint: DDSettingTint.gray, title: "关于 \(DDBrand.displayName)",
                                     subtitle: "laimao570 · GitHub", showsChevron: true) {
                            Text("v\(DDUpdateChecker.currentVersion)").font(.subheadline.monospacedDigit()).foregroundStyle(DDPalette.textSecondary)
                        }
                    }
                    .accessibilityIdentifier("douyin.about.entry")
                }
    }

}


/// 设置分组液态玻璃卡：整个分组一块液态玻璃（不是每行一块），
/// 设置页是静态页、背景是固定渐变，滚动时只采样可见的几块，不压视频不拖帧。
struct DDGlassSection<Content: View>: View {
    let title: String?
    var footer: String? = nil
    /// 分区介绍默认隐藏，点分区标题在卡片下方展开/回收（带过渡）；关于页等不开启时照旧常显
    var footerExpandable = false
    @ViewBuilder var content: () -> Content
    @State private var footerExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(title: String?, footerExpandable: Bool = false, footer: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.footerExpandable = footerExpandable
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DDSettingsMetrics.sectionTitleSpacing) {
            if let title {
                if footerExpandable, footer != nil {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)) {
                            footerExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(DDPalette.textSecondary)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
                                .rotationEffect(.degrees(footerExpanded ? 180 : 0))
                        }
                        .padding(.leading, DDSettingsMetrics.cardPaddingH)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityValue(footerExpanded ? "介绍已展开" : "介绍已隐藏")
                    .accessibilityHint("点按展开或收起介绍")
                } else {
                    Text(title).font(.footnote.weight(.semibold)).foregroundStyle(DDPalette.textSecondary)
                        .padding(.leading, DDSettingsMetrics.cardPaddingH)
                }
            }
            VStack(spacing: 0) { content() }
                .padding(.horizontal, DDSettingsMetrics.cardPaddingH)
                .padding(.vertical, DDSettingsMetrics.cardPaddingV)
                // 设置滑动卡顿修复：卡片改不透明实底+单层描边。旧半透明玻璃底衬
                // 压在彩色光晕上，滚动时大面积逐帧混合，外加每卡 3 层角渐变折射边
                // 重绘，是设置页滑动拖帧主因；实底卡滚动只挪位不重算，观感仍是分组卡。
                .background(DDPalette.card, in: RoundedRectangle(cornerRadius: DDSettingsMetrics.cardRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: DDSettingsMetrics.cardRadius, style: .continuous)
                        .stroke(DDPalette.glassStroke, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            if let footer, !footerExpandable || footerExpanded {
                Text(footer).font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, DDSettingsMetrics.cardPaddingH)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .move(edge: .top)),
                        removal: .opacity.combined(with: .move(edge: .top))))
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
            .drawingGroup() // 光晕栅格化成一张静态图，滚动时不再逐帧算三层径向渐变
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

/// 设置页统一排布度量：主页 / 关于 / 续火花共用一套，
/// 分组间距、卡片圆角内边距、行高、图标块、子行缩进全走这里，不再各写各的。
enum DDSettingsMetrics {
    static let pagePadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 18
    static let sectionTitleSpacing: CGFloat = 6
    static let cardRadius: CGFloat = 22
    static let cardPaddingH: CGFloat = 16
    static let cardPaddingV: CGFloat = 6
    static let rowMinHeight: CGFloat = 52
    static let rowIconSpacing: CGFloat = 12
    static let iconSize: CGFloat = 30
    static let iconCorner: CGFloat = 8
    static let subRowIndent: CGFloat = 16
    /// 标题列左缘（图标 + 间距），分段控件等下方内容与它对齐
    static var textLeading: CGFloat { iconSize + rowIconSpacing }
}

/// 设置行图标块：全设置页同一尺寸/圆角/字号，颜色按分组定色
struct DDSettingIcon: View {
    let icon: String
    let tint: Color
    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(DDPalette.onMedia)
            .frame(width: DDSettingsMetrics.iconSize, height: DDSettingsMetrics.iconSize)
            .background(tint,
                        in: RoundedRectangle(cornerRadius: DDSettingsMetrics.iconCorner, style: .continuous))
    }
}

/// 设置行标题 / 说明：标题一行截断不撑高，说明最多两行，行高全页一致
struct DDSettingTexts: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.body).foregroundStyle(DDPalette.textPrimary)
                .lineLimit(1).truncationMode(.tail)
            if let subtitle {
                Text(subtitle).font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// 展开后的介绍文字：与标题列左对齐，展开/回收时从标题下方滑入滑出
struct DDSettingSubtitleText: View {
    let text: String
    var body: some View {
        Text(text).font(.footnote).foregroundStyle(DDPalette.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, DDSettingsMetrics.textLeading)
            .padding(.bottom, 10)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .move(edge: .top)),
                removal: .opacity.combined(with: .move(edge: .top))))
    }
}

/// 标题旁的展开指示：收起朝下，展开转朝上；只是指示，点按区是整个标题
struct DDSettingExpandChevron: View {
    let expanded: Bool
    var body: some View {
        Image(systemName: "chevron.down")
            .font(.caption2.weight(.semibold)).foregroundStyle(.tertiary)
            .rotationEffect(.degrees(expanded ? 180 : 0))
    }
}

/// 设置行：苹果「设置」同款渐变圆角图标块（白图标）+ 标题 / 小字说明 + 右侧控件。
/// `tint` 只传 DDSettingTint 这 5 个色，同一分组用同一色。
struct DDSettingRow<Trailing: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    /// ScrollView 里 NavigationLink 没有系统箭头，设置页的跳转行手动补
    var showsChevron = false
    /// 介绍默认隐藏：上面标题 + 右侧按键不变，点标题在下方展开/回收介绍（带过渡）。
    /// 跳转行点标题是进页面，不开启，说明照旧常显。
    var expandableSubtitle = false
    @ViewBuilder var trailing: () -> Trailing
    @State private var subtitleExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canExpand: Bool { expandableSubtitle && subtitle != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DDSettingsMetrics.rowIconSpacing) {
                if canExpand {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)) {
                            subtitleExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: DDSettingsMetrics.rowIconSpacing) {
                            DDSettingIcon(icon: icon, tint: tint)
                            Text(title).font(.body).foregroundStyle(DDPalette.textPrimary)
                                .lineLimit(1).layoutPriority(1)
                            DDSettingExpandChevron(expanded: subtitleExpanded)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityValue(subtitleExpanded ? "介绍已展开" : "介绍已隐藏")
                    .accessibilityHint("点按展开或收起介绍")
                } else {
                    DDSettingIcon(icon: icon, tint: tint)
                    DDSettingTexts(title: title, subtitle: subtitle)
                }
                Spacer(minLength: 8)
                // 右侧控件优先拿足自身宽度，标题先截断，开关/菜单/滑杆右缘不再被挤裁
                trailing().layoutPriority(2)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
            .frame(minHeight: DDSettingsMetrics.rowMinHeight)
            .contentShape(Rectangle())
            if canExpand, subtitleExpanded, let subtitle {
                DDSettingSubtitleText(text: subtitle)
            }
        }
        // 不再 .clipped()：行尾裁切正是右侧开关/滑杆被遮挡的直接原因
    }
}

/// 折叠行右侧的展开箭头：收起朝右，展开朝下
struct DDFoldChevron: View {
    @Binding var expanded: Bool
    let id: String
    var body: some View {
        Button { withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) { expanded.toggle() } } label: {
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

/// 分段选择行：标题在上、分段控件整行在下（与标题列对齐），
/// 不再把控件硬塞进标题行右侧挤压标题；外观 / 玻璃效果共用。
struct DDSettingSegmentedRow<Content: View>: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    /// 介绍默认隐藏，点标题在标题与分段控件之间展开/回收；分段控件本身不变
    var expandableSubtitle = false
    @ViewBuilder var content: () -> Content
    @State private var subtitleExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var canExpand: Bool { expandableSubtitle && subtitle != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: DDSettingsMetrics.rowIconSpacing) {
                if canExpand {
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.86)) {
                            subtitleExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: DDSettingsMetrics.rowIconSpacing) {
                            DDSettingIcon(icon: icon, tint: tint)
                            Text(title).font(.body).foregroundStyle(DDPalette.textPrimary)
                                .lineLimit(1).layoutPriority(1)
                            DDSettingExpandChevron(expanded: subtitleExpanded)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title)
                    .accessibilityValue(subtitleExpanded ? "介绍已展开" : "介绍已隐藏")
                    .accessibilityHint("点按展开或收起介绍")
                } else {
                    DDSettingIcon(icon: icon, tint: tint)
                    DDSettingTexts(title: title, subtitle: subtitle)
                }
                Spacer(minLength: 0)
            }
            if canExpand, subtitleExpanded, let subtitle {
                DDSettingSubtitleText(text: subtitle)
                    .padding(.bottom, -10)
            }
            content()
                .frame(maxWidth: .infinity)
                .padding(.leading, DDSettingsMetrics.textLeading)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// 开关正常比例 51×31：只锁 frame、不 fixedSize（fixedSize 按贪婪理想宽度
/// 撑开，右半截被行尾遮挡，洋洋两次截图反馈）；行也不再 clipped，右侧控件 layoutPriority 优先。
extension View {
    func ddNormalSwitch() -> some View {
        self.toggleStyle(.switch)
            .controlSize(.regular)
            // 只锁 51×31 不再 fixedSize：fixedSize 会按 Toggle 贪婪理想宽度
            // 重新撑开，超出部分被行尾遮挡（洋洋 2026-12-21 截图仍异常）
            .frame(width: 51, height: 31, alignment: .trailing)
            .layoutPriority(2)
    }
}

/// 开关行（自带存储）：开关只重绘本行，不再惊动整页重算——
/// 以前十几个 @AppStorage 全挂在设置页本体上，拨一个开关整表 body 重跑。
struct DDSettingToggleRow: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    let id: String
    var onChange: (() -> Void)? = nil
    @AppStorage private var value: Bool
    init(icon: String, tint: Color, title: String, subtitle: String? = nil,
         key: String, defaultValue: Bool, id: String, onChange: (() -> Void)? = nil) {
        self.icon = icon; self.tint = tint; self.title = title; self.subtitle = subtitle
        self.id = id; self.onChange = onChange
        _value = AppStorage(wrappedValue: defaultValue, key)
    }
    var body: some View {
        DDSettingRow(icon: icon, tint: tint, title: title) {
            Toggle(title, isOn: $value).labelsHidden().tint(Color(uiColor: .systemGreen)).ddNormalSwitch()
                .accessibilityIdentifier(id)
        }
        .ddOnChange(of: value) { _, _ in onChange?() }
    }
}

/// 菜单选择行（自带存储）：清晰度 / 弹幕密度共用，改值只重绘本行
struct DDSettingPickerRow: View {
    let icon: String
    let tint: Color
    let title: String
    var subtitle: String? = nil
    let options: [(String, String)]
    let id: String
    @AppStorage private var value: String
    init(icon: String, tint: Color, title: String, subtitle: String? = nil, key: String, defaultValue: String,
         options: [(String, String)], id: String) {
        self.icon = icon; self.tint = tint; self.title = title; self.subtitle = subtitle
        self.options = options; self.id = id
        _value = AppStorage(wrappedValue: defaultValue, key)
    }
    var body: some View {
        DDSettingRow(icon: icon, tint: tint, title: title, subtitle: subtitle, expandableSubtitle: subtitle != nil) {
            Picker(title, selection: $value) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
            .accessibilityIdentifier(id)
        }
    }
}

/// 菜单选择行（Int 存储版）：弹幕密度存的是 Int，和播放侧 @AppStorage Int 对齐，不能走 String 版
struct DDSettingIntPickerRow: View {
    let icon: String
    let tint: Color
    let title: String
    let options: [(Int, String)]
    let id: String
    @AppStorage private var value: Int
    init(icon: String, tint: Color, title: String, key: String, defaultValue: Int,
         options: [(Int, String)], id: String) {
        self.icon = icon; self.tint = tint; self.title = title
        self.options = options; self.id = id
        _value = AppStorage(wrappedValue: defaultValue, key)
    }
    var body: some View {
        DDSettingRow(icon: icon, tint: tint, title: title) {
            Picker(title, selection: $value) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
            .accessibilityIdentifier(id)
        }
    }
}

/// 滑杆行：拖动只改本行草稿，松手才写存储——以前每 tick 写 @AppStorage，
/// 整页 body 跟着重跑 + UserDefaults 落盘，拖滑杆就是卡顿源。
struct DDSettingSliderRow: View {
    let icon: String
    let tint: Color
    let title: String
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String
    let id: String
    @AppStorage private var stored: Double
    @State private var draft: Double
    init(icon: String, tint: Color, title: String, key: String, defaultValue: Double,
         range: ClosedRange<Double>, step: Double,
         format: @escaping (Double) -> String, id: String) {
        self.icon = icon; self.tint = tint; self.title = title
        self.range = range; self.step = step; self.format = format; self.id = id
        _stored = AppStorage(wrappedValue: defaultValue, key)
        _draft = State(initialValue: UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue)
    }
    var body: some View {
        DDSettingRow(icon: icon, tint: tint, title: title, subtitle: format(draft)) {
            Slider(value: $draft, in: range, step: step, onEditingChanged: { editing in
                if !editing { stored = draft }
            }) { EmptyView() }
            .frame(width: 150)
            .padding(.trailing, 4)
            .layoutPriority(2)
            .accessibilityIdentifier(id)
        }
    }
}

/// 关键词屏蔽行（自带存储）：计数只在本行算，不进整页 body
private struct DDSettingsHashtagRow: View {
    @AppStorage(DYHashtagFilter.storageKey) private var blockedHashtags = ""
    var body: some View {
        NavigationLink {
            DDDeferredPage { DYHashtagFilterScreen(currentTags: [], embedded: true) }
        } label: {
            DDSettingRow(icon: "eye.slash.fill", tint: DDSettingTint.blue, title: "按关键词屏蔽视频", showsChevron: true) {
                let n = DYHashtagFilter(rawValue: blockedHashtags).tags.count
                Text(n == 0 ? "未设置" : "已屏蔽 \(n) 个").font(.subheadline).foregroundStyle(DDPalette.textSecondary)
            }
        }
        .accessibilityIdentifier("douyin.hashtags.manage")
    }
}

/// 储存空间行：缓存统计在本行异步算、只重绘本行，
/// 不再挂在整页上（回来时整表重排、和首滑撞车）。
private struct DDSettingsStorageRow: View {
    var onCleared: () -> Void = {}
    @State private var cacheText: String?
    var body: some View {
        NavigationLink {
            DDDeferredPage { DYStorageScreen(onCleared: onCleared) }
        } label: {
            DDSettingRow(icon: "externaldrive.fill", tint: DDSettingTint.green, title: "储存空间",
                         subtitle: "视频缓存、离线视频", showsChevron: true) {
                if let cacheText {
                    Text(cacheText).font(.subheadline.monospacedDigit()).foregroundStyle(DDPalette.textSecondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .accessibilityIdentifier("settings.storage")
        .task {
            // 缓存统计晚一点：别和用户首滑撞在一起
            try? await ddSleep(milliseconds: Double(900))
            if let bytes = try? await DYStorageFiles.shared.settingsCacheBytes() {
                cacheText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            }
        }
    }
}

/// 通知行：未读数只订阅在本行，变化不再整页重绘
private struct DDSettingsNoticesRow: View {
    let accent: Color
    @ObservedObject private var notices = ODNoticeStore.shared
    var body: some View {
        NavigationLink { DDDeferredPage { ODNoticesScreen(accent: accent) } } label: {
            DDSettingRow(icon: "bell.badge.fill", tint: DDSettingTint.blue, title: "通知",
                         subtitle: notices.unread > 0 ? "有 \(notices.unread) 条新通知" : "\(DDBrand.displayName) 更新内容",
                         showsChevron: true) {
                if notices.unread > 0 {
                    Text("\(notices.unread)").font(.caption.weight(.bold).monospacedDigit()).foregroundStyle(DDPalette.onMedia)
                        .frame(minWidth: 20, minHeight: 20).background(Color.red, in: Capsule())
                }
            }
        }
        .accessibilityIdentifier("settings.notices")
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

private struct DyOpenSettingsKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var dyOpenSettings: (() -> Void)? {
        get { self[DyOpenSettingsKey.self] }
        set { self[DyOpenSettingsKey.self] = newValue }
    }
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
            .fixedSize(horizontal: true, vertical: false)
            .layoutPriority(2)
            .accessibilityIdentifier("settings.twoFinger.\(dir)")
        }
    }
}


/// 核心亮点横滑卡：图标正常比例，内容精简，一行左右滑。
private struct DDHighlightCard: View {
    let icon: String
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            DDSettingIcon(icon: icon, tint: DDSettingTint.blue)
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
          LazyVStack(spacing: DDSettingsMetrics.sectionSpacing) {
            DDGlassSection(title: nil) {
                VStack(spacing: 6) {
                    Image(systemName: "music.note")
                        .font(.system(size: 30, weight: .bold)).foregroundStyle(DDPalette.onMedia)
                        .frame(width: 72, height: 72)
                        .background(Color(red: 0.10, green: 0.43, blue: 0.88),
                                    in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    Text(DDBrand.displayName).font(.title2.weight(.bold))
                    Text("刷抖音也有很多种方式").font(.subheadline).foregroundStyle(DDPalette.textSecondary)
                    Text("版本 \(DDUpdateChecker.currentVersion)").font(.footnote.monospacedDigit()).foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            DDGlassSection(title: "核心亮点") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        DDHighlightCard(icon: "rectangle.grid.2x2.fill", title: "四种布局", subtitle: "布局一 · 布局二 · 布局三 · 布局四")
                        DDHighlightCard(icon: "circle.lefthalf.fill", title: "透明玻璃", subtitle: "通透、字清")
                        DDHighlightCard(icon: "bolt.fill", title: "流畅优先", subtitle: "高刷预加载")
                        DDHighlightCard(icon: "checkmark.seal.fill", title: "真实数据", subtitle: "官方接口")
                        DDHighlightCard(icon: "message.fill", title: "消息群聊", subtitle: "私信 · 群聊")
                        DDHighlightCard(icon: "play.rectangle.fill", title: "评论直播", subtitle: "弹幕 · 搜索")
                    }
                    .padding(.vertical, 6)
                }
                .ddScrollClipDisabled()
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
            DDGlassSection(title: "致谢", footer: "\(DDBrand.displayName)基于 DouDuo 二次开发，其余开源项目均为借鉴。") {
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "DouDuo",
                             subtitle: "基于此二次开发") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "Amor5207/douyin-tv",
                             subtitle: "借鉴") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "xianyulolo8/douyin-spark",
                             subtitle: "借鉴") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "jiajia2222/Moumusic",
                             subtitle: "借鉴") { EmptyView() }
                DDSettingRow(icon: "heart.fill", tint: DDSettingTint.gray, title: "liuliuya2333/LiLite（轻哩）",
                             subtitle: "借鉴") { EmptyView() }
            }
            DDGlassSection(title: "第三方声明", footer: "兜底内核默认自动（mpv 优先，起不来自动回退 VLC）。Anime4K 默认自动：mpv 播低清时开、高清/HDR/低电量关；手动效率/画质时低清视频主动走 mpv 超分。双内核与 Anime4K 三档借鉴轻哩，封装为自写，未复制其代码。LGPL 库的对应源码可从各上游仓库获取（见 README）。") {
                DDSettingRow(icon: "shippingbox.fill", tint: DDSettingTint.gray, title: "MPVKit / mpv / FFmpeg",
                             subtitle: "LGPL-3.0（mpvkit/MPVKit 1.1.1，LGPL 版）") { EmptyView() }
                DDSettingRow(icon: "shippingbox.fill", tint: DDSettingTint.gray, title: "VLCKit",
                             subtitle: "LGPL（MobileVLCKit 3.6.0）") { EmptyView() }
                DDSettingRow(icon: "wand.and.stars", tint: DDSettingTint.gray, title: "Anime4K",
                             subtitle: "MIT（bloc97/Anime4K v4.0.1 着色器）") { EmptyView() }
            }
            DDGlassSection(title: "GitHub", footer: "开源免费 · 非官方。") {
                DDSettingRow(icon: "play.rectangle.fill", tint: DDSettingTint.gray, title: DDBrand.repoName,
                             subtitle: "刷抖音也有很多种方式") { EmptyView() }
                Button { openURL(DDUpdateChecker.repoURL) } label: {
                    DDSettingRow(icon: "chevron.left.forwardslash.chevron.right", tint: DDSettingTint.gray,
                                 title: "GitHub 项目主页", subtitle: "github.com/\(DDBrand.repo)") {
                        Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("about.github.repo")
            }
          }
          .padding(.horizontal, DDSettingsMetrics.pagePadding)
          .padding(.top, 6)
          .padding(.bottom, 20)
        }
        .ddSettingsGlassBackdrop(scheme: scheme)
        .navigationTitle("关于 \(DDBrand.displayName)")
        .navigationBarTitleDisplayMode(.inline)
    }
}
