// 页面使用自适应语义颜色；媒体画布和直接叠在视频上的文字保留独立对比色。
import SwiftUI
import UIKit

struct DDColor {
    let light: Color
    let dark: Color
    init(_ c: Color) { light = c; dark = c }
    init(light: Color, dark: Color) { self.light = light; self.dark = dark }
    func color(for scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }
}


// MARK: - 统一色板（第十七轮追加：全 App 一套色，浅全浅、深全深，跟随系统不混搭）

/// 所有界面的颜色只从这里取：背景/卡片/浮层/主次文字/分隔/强调红/玻璃 tint，
/// 浅深两套由系统外观自动切换。视频画面本身除外，压在画面上的字走 onMedia 白字+黑幕。
enum DDPalette {
    private static func dyn(_ light: UIColor, _ dark: UIColor) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> UIColor {
        UIColor(red: r, green: g, blue: b, alpha: a)
    }
    /// 页面底：浅色浅灰 / 深色深蓝（贴 ncat 参考图）
    static let background = dyn(rgb(0.961, 0.961, 0.969), rgb(0.031, 0.051, 0.141))
    /// 卡片/行/气泡（对方）底
    static let card = dyn(rgb(1, 1, 1), rgb(0.078, 0.102, 0.212))
    /// 弹窗/菜单/浮层底
    static let elevated = dyn(rgb(1, 1, 1), rgb(0.106, 0.133, 0.278))
    /// 占位/填充块
    static let placeholder = dyn(rgb(0.894, 0.894, 0.918), rgb(0.137, 0.165, 0.302))
    static let textPrimary = dyn(rgb(0.063, 0.071, 0.086), rgb(1, 1, 1))
    static let textSecondary = dyn(rgb(0.431, 0.431, 0.471), rgb(0.655, 0.671, 0.761))
    static let separator = dyn(rgb(0, 0, 0, 0.12), rgb(1, 1, 1, 0.12))
    /// 强调红（全 App 唯一强调色）
    static let accent = Color(red: 1.0, green: 0.17, blue: 0.33)
    static let accentSoft = accent.opacity(0.12)
    /// 玻璃/胶囊 tint：跟随浅深，底栏/搜索钮/弹窗共用。
    /// 第二十一轮追加（洋洋图一口径）：清透独立玻璃——tint 大幅降不透明度，
    /// 不再糊成一团；细描边+顶部高光勾出独立胶囊/圆钮轮廓，图标文字清晰。
    static let glassTint = dyn(rgb(1, 1, 1, 0.30), rgb(0.078, 0.102, 0.212, 0.38))
    /// 玻璃细描边（图一：浅灰细边 / 深色白细边）
    static let glassStroke = dyn(rgb(0, 0, 0, 0.14), rgb(1, 1, 1, 0.28))
    /// 玻璃顶部高光
    static let glassHighlight = dyn(rgb(1, 1, 1, 0.85), rgb(1, 1, 1, 0.45))
    /// 压在视频/封面/红底上的字与图标
    static let onMedia = Color.white
    static let onAccent = Color.white
    /// 视频画面黑幕/画布
    static let mediaScrim = Color.black
    /// UIKit 侧同底色（网页/验证容器）
    static let uiBackground = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.031, green: 0.051, blue: 0.141, alpha: 1)
        : UIColor(red: 0.961, green: 0.961, blue: 0.969, alpha: 1) }
}


// MARK: - 全局液态玻璃（第二十轮追加：iOS 26 Liquid Glass，chrome 层统一口径）

/// 全 App 液态玻璃只走这里，流畅度口径（Kai 强调：不得拖慢滚动/滑动）：
/// - 只上 chrome 层：悬浮胶囊、搜索圆钮/扇形、模式按钮、顶栏圆钮、弹窗/菜单、
///   设置分组卡、聊天输入条。列表内容区（卡片/会话行/消息气泡/封面行）不玻璃化，
///   保持实色卡片底，滚动时零实时采样。
/// - 玻璃层数量受控：任一屏常驻玻璃面 ≤4（模式钮+胶囊+搜索钮+顶栏钮），
///   扇形外圈只在展开时才是真玻璃（收起切 identity 不采样，见 ddLiquidGlassFan），
///   第二十一轮追加：扇形去掉 GlassEffectContainer 融合（洋洋：糊成一团），
///   每颗独立清透玻璃+细描边高光、拉开间距；收起仍切 identity 不采样保流畅。
/// - 盖在播放中视频上的常驻控件（沉浸内圈搜索钮收起态、右侧操作列）保持静态
///   半透明材质（第五轮实测：真玻璃盖视频每帧重采样，下滑切条拖帧），展开态才转真玻璃。
/// - 发热（serious/critical）或低电量模式时自动降级静态材质（elevated 实色底），
///   下一次界面重绘即生效；不监听通知、不加常驻开销。
/// - tint 统一走 DDPalette.glassTint，浅全浅、深全深跟随系统（第十七轮口径不变）。
enum DDLiquidGlass {
    /// 当前是否允许真玻璃采样。读两个系统状态，纯计算无副作用。
    static var enabled: Bool {
        let thermal = ProcessInfo.processInfo.thermalState
        return thermal != .serious && thermal != .critical
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}

extension View {
    /// 统一液态玻璃：interactive 给可点控件（按压形变），纯容器传 false。
    /// tint 传 nil 表示不带色（跟随系统玻璃本色）；降级时静态 elevated 底兜底不透明。
    func ddLiquidGlass<S: Shape>(in shape: S, interactive: Bool = true,
                                 tint: Color? = DDPalette.glassTint) -> some View {
        let on = DDLiquidGlass.enabled
        let glass: Glass = {
            guard on else { return .identity }
            var g = Glass.regular
            if let tint { g = g.tint(tint) }
            return g.interactive(interactive)
        }()
        return self
            .background { if !on { shape.fill(DDPalette.elevated.opacity(0.94)) } }
            .glassEffect(glass, in: shape)
            .overlay {
                shape.stroke(LinearGradient(colors: [DDPalette.glassHighlight, DDPalette.glassStroke],
                                            startPoint: .top, endPoint: .bottom),
                             lineWidth: 0.7)
            }
    }

    /// 圆钮玻璃（模式按钮/搜索圆钮/顶栏返回钮）。
    func ddLiquidGlassCircle(interactive: Bool = true) -> some View {
        ddLiquidGlass(in: .circle, interactive: interactive)
    }

    /// 胶囊玻璃（悬浮胶囊/输入条/HUD）。
    func ddLiquidGlassCapsule(interactive: Bool = true) -> some View {
        ddLiquidGlass(in: .capsule, interactive: interactive)
    }

    /// 卡片/弹窗玻璃（设置分组、发现行、菜单面板）：整块一块，不逐行。
    func ddLiquidGlassCard(cornerRadius: CGFloat = 26, interactive: Bool = false) -> some View {
        ddLiquidGlass(in: .rect(cornerRadius: cornerRadius), interactive: interactive)
    }

    /// 扇形外圈/内圈专用：展开时真玻璃，收起切 identity 停止采样
    /// （外圈常驻层级只为回弹动画，收起态 opacity 0 不该还占 GPU 采样）。
    /// 收起/降级时静态半透明底托住回收动画，不闪透明。
    func ddLiquidGlassFan(expanded: Bool) -> some View {
        let on = expanded && DDLiquidGlass.enabled
        return self
            .background {
                if !on { Circle().fill(DDPalette.elevated.opacity(0.88)) }
            }
            .glassEffect(on ? .regular.tint(DDPalette.glassTint).interactive() : .identity,
                         in: .circle)
            .overlay {
                Circle().stroke(LinearGradient(colors: [DDPalette.glassHighlight, DDPalette.glassStroke],
                                               startPoint: .top, endPoint: .bottom),
                                lineWidth: 0.7)
            }
    }
}

enum DDFontSize { case caption, body, headline, title, displayLarge, splash }

struct DDTheme {
    static let sheetCornerRadius: CGFloat = 32
    static let shareSheetHeight: CGFloat = 300

    struct Media {
        let scrim = DDColor(.black.opacity(0.35))
        let strongScrim = DDColor(.ddBackground)
        let onMedia = DDColor(.white)
        let onMediaSecondary = DDColor(.white.opacity(0.72))
        let chromeFill = DDColor(.black.opacity(0.35))
        // Optical calibration from the owner's build84 screenshot: signal x=1215,
        // rail x=1223, 54pt capsule spans 73px. 8 * 54 / 73 ≈ 6pt leading.
        // This is not the system column width; runtime geometry still determines that.
        let expandedRailOpticalInset: CGFloat = 6
        // 右侧栏统一线框图标；进度环参照系统电量环的实白圆头线条。
        let actionGlyphStroke: CGFloat = 1.8
        let actionGlyphSize: CGFloat = 27
        let moduleGlyphSize: CGFloat = 20
        let moreGlyphSize: CGFloat = 23
        let inputInactiveRailOpacity: Double = 0.25
        let progressRingWidth: CGFloat = 3.2
        let progressRingTrackOpacity: Double = 0.22
        let actionItemSpacing: CGFloat = 9     // 原 12，整体缩 1/4
        let actionGroupSpacing: CGFloat = 12   // 原 16，整体缩 1/4
    }
    struct Status {
        let danger = DDColor(DDPalette.accent)
        let warning = DDColor(.orange)
        let success = DDColor(.green)
    }
    struct Typography {
        func pointSize(_ s: DDFontSize) -> CGFloat {
            switch s {
            case .caption: 12
            case .body: 15
            case .headline: 17
            case .title: 22
            case .displayLarge: 29
            case .splash: 52
            }
        }
    }
    let media = Media()
    let status = Status()
    let typography = Typography()
    /// Shared native/web IM canvas; CSS values stay in the theme, not business scripts.
    struct Messages {
        let sidebarTint = Color.ddMessageListBackground
        let pinnedRow = Color.ddMessagePinnedRow
        let selectedRow = Color.ddMessagePinnedRow
        let splitDivider = Color.ddMessageSplitDivider
        let splitDividerWidth: CGFloat = 1
        let headerHeight: CGFloat = 60
    }
    let messages = Messages()
    let accent = DDColor(DDPalette.accent)
}

extension EnvironmentValues {
    @Entry var appTheme = DDTheme()
    /// 界面放大系数：目前固定 1（不做全局缩放）；PR 里播放器部分用到，先给个默认值
    @Entry var ddScale: CGFloat = 1
}

enum DDElevation { case mediaLabel, floatingPanel }

extension View {
    func themeShadow(_ e: DDElevation) -> some View {
        switch e {
        case .mediaLabel: shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        case .floatingPanel: shadow(color: .black.opacity(0.3), radius: 10, y: 4)
        }
    }
}

extension ShapeStyle where Self == Color {
    static var themeTextPrimary: Color { DDPalette.textPrimary }
    static var themeTextSecondary: Color { DDPalette.textSecondary }
}

// MARK: - 小胶囊统一规格（第九轮：三布局播放页共用，重点保留优化）

/// 播放页小胶囊（右侧操作列 / 返回圆钮 / 顶部与底部信息胶囊）统一常量：
/// 实色半透明底 + 发丝描边（第五轮去液态玻璃防卡顿，不退回）、小巧尺寸、
/// 点击区不小于 44pt、图标居中对齐、阴影描边全 App 一致。
enum DDCapsule {
    static let fillOpacity: Double = 0.38
    static let strokeOpacity: Double = 0.18
    static let strokeWidth: CGFloat = 0.5
    /// 胶囊本体宽（右侧操作列）；列宽含两侧留白，图标中线对齐
    static let width: CGFloat = 44
    static let columnWidth: CGFloat = 54
    /// 单个按钮点击区（带数字行更高，见 DYRailCapsule）
    static let hitSize: CGFloat = 44
    static let iconFrame: CGFloat = 34
    static let verticalPadding: CGFloat = 8
    static let sidePadding: CGFloat = 12
}

/// 三种主页排列点进视频后的播放页统一 chrome（抖音沉浸式）：
/// 顶部关注/推荐/直播 + 返回小胶囊、底部五项 dock，信息/进度/操作列
/// 的底部留白与沉浸页一致，不因布局不同而漂移。
enum DDPlayerChrome {
    static let bottomDockHeight: CGFloat = 50
    static let topBarHeight: CGFloat = 44
}

// MARK: - 媒体圆按钮/胶囊底（实色半透明，见 ddGlassCircle 说明）

extension View {
    /// 圆底：实色半透明黑 + 发丝描边；传入 tint 表示选中态（点赞红 / 收藏黄），叠一层 22% 的 tint。
    // 实测液态玻璃盖在播放中视频上每帧重采样：下滑切视频、点三点开菜单都异常卡顿
    // （截图里菜单整块大模糊）。改实色半透明底 + 发丝描边，观感接近，GPU 零采样。
    func ddGlassCircle(_ tint: Color? = nil) -> some View {
        self
            .foregroundStyle(DDPalette.onMedia)
            .background {
                Circle().fill(Color.black.opacity(DDCapsule.fillOpacity))
                if let tint { Circle().fill(tint.opacity(0.22)) }
                Circle().strokeBorder(Color.white.opacity(DDCapsule.strokeOpacity), lineWidth: DDCapsule.strokeWidth)
            }
    }
}

extension View {
    /// 竖向胶囊底板（小红书式右侧栏，实色半透明）
    func ddGlassCapsule() -> some View {
        self.foregroundStyle(DDPalette.onMedia)
            .background {
                Capsule().fill(Color.black.opacity(DDCapsule.fillOpacity))
                Capsule().strokeBorder(Color.white.opacity(DDCapsule.strokeOpacity), lineWidth: DDCapsule.strokeWidth)
            }
    }
}

// 媒体控件不再强制深色：全 App 跟随系统，浅全浅、深全深（第十七轮追加）。
extension View {
    func ddMediaGlassCircle(_ tint: Color? = nil) -> some View {
        ddGlassCircle(tint)
    }

    func ddMediaGlassCapsule() -> some View {
        ddGlassCapsule()
    }
}

struct GlassBackground: View {
    var body: some View { Rectangle().fill(DDPalette.background).ignoresSafeArea() }
}

enum WuWeiDesign {
    enum Spacing {
        static let xs: CGFloat = 6
        static let sm: CGFloat = 8
        static let md: CGFloat = 12
        static let lg: CGFloat = 16
    }
}

// Only feed pages publish actions to the shared safe-area rail.
extension EnvironmentValues {
    @Entry var dyRootRailTab: DYTab? = nil
    /// 评论面板右侧已经让开系统竖栏（外层按遮挡区缩窄了宽度），面板内不必再给关闭键额外留 88pt。
    @Entry var dyCommentTrailingCleared: Bool = false
    /// 系统铰链为 closed（合屏）。由根视图 DYHingeStateRoot 统一下发。
    @Entry var dyHingeClosed: Bool = false
}
