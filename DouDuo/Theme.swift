// 页面使用自适应语义颜色；媒体画布和直接叠在视频上的文字保留独立对比色。
import SwiftUI

struct DDColor {
    let light: Color
    let dark: Color
    init(_ c: Color) { light = c; dark = c }
    init(light: Color, dark: Color) { self.light = light; self.dark = dark }
    func color(for scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }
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
        let danger = DDColor(Color(red: 1.0, green: 0.17, blue: 0.33))     // 抖音红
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
    let accent = DDColor(Color(red: 1.0, green: 0.17, blue: 0.33))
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
    static var themeTextPrimary: Color { .primary }
    static var themeTextSecondary: Color { .secondary }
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
            .foregroundStyle(.primary)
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
        self.foregroundStyle(.primary)
            .background {
                Capsule().fill(Color.black.opacity(DDCapsule.fillOpacity))
                Capsule().strokeBorder(Color.white.opacity(DDCapsule.strokeOpacity), lineWidth: DDCapsule.strokeWidth)
            }
    }
}

// Scope the dark appearance to media controls, so sheets and page canvases
// continue to follow the user's global selection.
extension View {
    func ddMediaGlassCircle(_ tint: Color? = nil) -> some View {
        ddGlassCircle(tint).environment(\.colorScheme, .dark)
    }

    func ddMediaGlassCapsule() -> some View {
        ddGlassCapsule().environment(\.colorScheme, .dark)
    }
}

struct GlassBackground: View {
    var body: some View { Rectangle().fill(.regularMaterial).ignoresSafeArea() }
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
