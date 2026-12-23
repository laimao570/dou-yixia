// 页面使用自适应语义颜色；媒体画布和直接叠在视频上的文字保留独立对比色。
import SwiftUI
import UIKit

// MARK: - 流畅度隔离组件（借鉴轻哩 LiLite，liuliuya2333/LiLite，
// PolyForm Noncommercial 许可，洋洋已接受署名；致谢见 README 与设置→关于）

/// 详情延迟构建：NavigationLink 创建时就会跑 destination 闭包，列表/设置
/// 一屏链接等于预建一屏目标页。包一层后目标页只在真正推入时才构建。
struct DDDeferredPage<Content: View>: View {
    let make: () -> Content
    init(@ViewBuilder _ make: @escaping () -> Content) { self.make = make }
    var body: some View { make() }
}

/// equatable 隔离：重子视图只在 key 变化时重绘。卡片输入含闭包（永不相等），
/// 不隔离时父页每轮重算都连带重建整屏卡片；key 只放真正影响显示的 plain 值。
struct DDStableContent<Key: Equatable, Content: View>: View, Equatable {
    let key: Key
    @ViewBuilder let content: () -> Content
    nonisolated static func == (a: Self, b: Self) -> Bool { a.key == b.key }
    var body: some View { content() }
}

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
    static let textSecondary = dyn(rgb(0.240, 0.240, 0.290), rgb(0.880, 0.890, 0.940))
    static let separator = dyn(rgb(0, 0, 0, 0.12), rgb(1, 1, 1, 0.12))
    /// 强调红（全 App 唯一强调色）
    static let accent = Color(red: 1.0, green: 0.17, blue: 0.33)
    static let accentSoft = accent.opacity(0.12)
    /// 浅磨砂底衬（洋洋：纯透明压在花封面上字看不清）：只叠一层很浅的
    /// 雾面，浅色白雾、深色黑雾，玻璃仍透背景，字先看清。
    static let glassFrost = dyn(rgb(1, 1, 1, 0.34), rgb(0, 0, 0, 0.34))
    /// 静态零采样面的底衬分档（混合卡顿修复）：透明档底衬较浅保通透，
    /// 常规档雾面更实，观感对齐真 regular 但不逐帧采样背景。
    /// 透明/混合字看不清修复（洋洋：只这两档）：透明侧底衬 0.10→0.26，
    /// 仍浅于浅磨砂 0.34、远浅于常规 0.58，档位通透差保留，字先看清；
    /// 浅磨砂/常规数值一字不动。
    static let glassClearFill = dyn(rgb(1, 1, 1, 0.26), rgb(0, 0, 0, 0.26))
    /// 透明侧专属加深描边：花背景上先把钮的边界立住，图标/字不跟背景糊。
    /// 只叠在 effective == .clear（含混合悬浮钮），浅磨砂/常规不叠。
    static let glassClearStroke = dyn(rgb(0, 0, 0, 0.40), rgb(1, 1, 1, 0.68))
    static let glassRegularFill = dyn(rgb(1, 1, 1, 0.58), rgb(0.05, 0.07, 0.14, 0.58))
    /// 选中内胶囊（底栏选中块：浅灰 / 深色提亮）
    static let glassSelected = dyn(rgb(0, 0, 0, 0.08), rgb(1, 1, 1, 0.18))
    /// 玻璃细描边（截图外圈那种浅灰细边 / 深色白细边）
    static let glassStroke = dyn(rgb(0, 0, 0, 0.22), rgb(1, 1, 1, 0.50))
    /// 玻璃顶部高光
    static let glassHighlight = dyn(rgb(1, 1, 1, 0.92), rgb(1, 1, 1, 0.58))
    /// 第二十四轮折射边缘：明暗自适应。浅色靠白边+淡黑内影，深色靠更亮白边+深蓝内影；
    /// 只画在形状周界，中心不叠色，文字保持锐利。
    static let glassEdgeLight = dyn(rgb(1, 1, 1, 0.96), rgb(1, 1, 1, 0.78))
    static let glassEdgeShade = dyn(rgb(0, 0, 0, 0.20), rgb(0.008, 0.016, 0.055, 0.46))
    static let glassRefraction = dyn(rgb(1, 1, 1, 0.52), rgb(0.62, 0.76, 1, 0.42))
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
/// - 玻璃效果设置 → 界面里调换（DDGlassStyle）：透明液态/浅磨砂（默认）/
///   常规磨砂三种全局形态，另有仿 Muse 混合（悬浮钮透明、影响观感处常规）；
///   浅全浅、深全深跟随系统。
enum DDLiquidGlass {
    /// Liquid Glass（Glass / glassEffect）只有 iOS 26+ 有；
    /// iOS 15–25 走 material 磨砂兜底（见 DDLiquidGlassModifierImpl）。
    static var liquidAvailable: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }
    /// 当前是否允许真玻璃采样。读两个系统状态，纯计算无副作用。
    static var enabled: Bool {
        let thermal = ProcessInfo.processInfo.thermalState
        return thermal != .serious && thermal != .critical
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}

/// 视频竖滑期间的降级闸：拖动+收尾动画期间玻璃停采样（只留雾面底衬+折射边）、
/// 弹幕暂停出新条、挂载窗口不平移。滑动时背景每帧都在动，真玻璃逐帧重采样
/// 是下滑拖帧大户；停稳 0.25s 后自动恢复采样，观感只在滑动中略实一点。
@MainActor
final class DDScrollGate: ObservableObject {
    static let shared = DDScrollGate()
    @Published private(set) var paging = false
    private var endToken = 0
    func begin() {
        endToken &+= 1
        if !paging { paging = true }
    }
    func end() {
        endToken &+= 1
        let token = endToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, token == self.endToken else { return }
            self.paging = false
        }
    }
}

/// 公开 API 近似 Liquid Glass 折射（第二十四轮追加，学 B 站折射原理后落地）：
/// 真折射是背景采样后按形状 SDF 方向在边缘位移、中心近乎不变。公开 API 不给
/// 自定义采样位移，这里分工近似：`Glass.clear` 负责真实背景采样/边缘弯折；
/// 本层只补独立的边缘光学——顶部高光环、底部内阴影、周界折射亮带。
/// 边缘层只占周界、中心零叠加，内容层零 shadow/blur，所以字不糊；
/// 不用 blur 免离屏渲染。静态玻璃（盖视频零采样）也共用本层，
/// 只有描边绘制成本，不新增背景采样，不拖滚动。
struct DDGlassRefractionEdge<S: Shape>: View {
    let shape: S
    var body: some View {
        // 第二十五轮丝滑优化：旧版 7 层描边+4 次 mask 离屏，扇形四五颗同屏
        // 展开/移动逐帧重绘卡顿。减到 3 层零 mask：周界折射带、上亮下暗
        // 渐变描边（高光+内影一层画完）、最外细边。观感口径不变、全玻璃共用。
        ZStack {
            shape.stroke(AngularGradient(colors: [DDPalette.glassRefraction,
                                                 DDPalette.glassEdgeShade,
                                                 DDPalette.glassRefraction,
                                                 DDPalette.glassEdgeShade,
                                                 DDPalette.glassRefraction],
                                         center: .center),
                         lineWidth: 5)
                .opacity(0.22)
            shape.stroke(LinearGradient(colors: [DDPalette.glassEdgeLight,
                                                DDPalette.glassEdgeShade],
                                        startPoint: .top, endPoint: .bottom),
                         lineWidth: 2.2)
                .opacity(0.55)
            shape.stroke(LinearGradient(colors: [DDPalette.glassHighlight, DDPalette.glassStroke],
                                        startPoint: .top, endPoint: .bottom),
                         lineWidth: 1.0)
        }
        .allowsHitTesting(false)
    }
}

/// 玻璃效果（设置 → 界面 → 玻璃效果，洋洋：做两版）：
/// A 版三种形态全局调换：透明液态（Glass.clear 纯透明折射）/
/// 浅磨砂（默认，clear + 一层浅雾面底衬）/ 常规磨砂（Glass.regular 最清楚）。
/// B 版仿 Muse 混合：顶部等悬浮图标钮透明液态，影响观感处
/// （时长徽标/刷新提示/面板/底部胶囊等带字面）常规磨砂。
/// 全 App 玻璃只认这一个开关，改完一起换，不用重启。
enum DDGlassStyle: String, CaseIterable, Identifiable {
    case clear, frosted, regular, muse
    static let key = "douyin_glass_style_v1"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .clear: "透明"
        case .frosted: "浅磨砂"
        case .regular: "常规"
        case .muse: "混合"
        }
    }
    var subtitle: String {
        switch self {
        case .clear: "透明液态玻璃，最通透，字与图标已加深对比"
        case .frosted: "透明玻璃加一层浅雾面，还透背景，字看得清"
        case .regular: "常规磨砂玻璃，雾面更实、最清楚"
        case .muse: "仿 Muse：悬浮钮透明液态，带字处常规磨砂"
        }
    }
}

/// 玻璃面角色，只在仿 Muse 混合时分工，其余形态全局统一不看角色：
/// floating = 顶部/侧边悬浮图标钮（圆钮、扇形），readability = 带字面
/// （时长徽标、刷新提示、面板、底部胶囊、设置卡）。
enum DDGlassRole { case floating, readability }

/// 玻璃形态中央缓存：以前每颗玻璃面各挂一个 @AppStorage（全 App 150+ 处），
/// 任一 UserDefaults 写入都可能惊动全部玻璃面重算。改成单例只监听本键变化，
/// 玻璃面只读这一个可观察值，切换形态时一起换、平时零惊动。
@MainActor
final class DDGlassStyleStore: ObservableObject {
    static let shared = DDGlassStyleStore()
    @Published private(set) var style: DDGlassStyle
    private init() {
        style = DDGlassStyle(rawValue: UserDefaults.standard.string(forKey: DDGlassStyle.key) ?? "") ?? .frosted
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let next = DDGlassStyle(rawValue: UserDefaults.standard.string(forKey: DDGlassStyle.key) ?? "") ?? .frosted
            if next != self.style { self.style = next }
        }
    }
}

/// 第二十五轮追加（洋洋：玻璃效果不一致，全改成底部胶囊液态玻璃效果，统一代码）：
/// 全 App 只有这一套玻璃组件，以底部胶囊（ddLiquidGlassCapsule）为唯一标准——
/// 配方按设置里的玻璃效果（透明/浅磨砂/常规/仿 Muse 混合），边缘折射层共用。
/// 播放钮/搜索钮/扇形/面板/按钮只换形状。唯一例外是状态而非配方：
/// 扇形收起切 identity 停采样、发热/低电量降级停采样，边缘不变不闪；
/// 停采样时浅磨砂底衬保留，静态态字一样看得清。
struct DDLiquidGlassModifier<S: Shape>: ViewModifier {
    let shape: S
    var interactive: Bool = true
    /// 扇形收起传 false 停采样；其余常开
    var sampling: Bool = true
    /// 选中态功能色（点赞红/收藏黄/选项选中），只叠色不改配方
    var tintOverlay: Color? = nil
    var role: DDGlassRole = .readability
    /// 真采样预算（混合全场景卡顿修复，洋洋：不只滑动，所有情况都卡）：
    /// 混合档以前悬浮钮 clear + 带字面 regular 全是真采样，列表卡片/气泡/
    /// 面板每颗玻璃都压在播放中视频/滚动背景上逐帧重采样，静止也拖帧发热。
    /// 现在只有 hero 面（底部胶囊一颗）真采样；扇形外圈展开也静态，
    /// 其余面走静态分档底衬+折射边，观感口径不变、零逐帧采样。
    var hero: Bool = false
    /// 压媒体面（视频/消息半包围菜单）：深色底衬+白字，深浅色同观感。
    /// 普通玻璃浅色走白雾底衬、深色字；菜单压在视频/浅色列表上都要白字
    /// 可读，白雾会把深色底衬冲淡成灰、白字发糊，故媒体面按档换深色雾面：
    /// 透明最透、浅磨砂加浅雾、常规最实，混合悬浮钮走透明侧（role 决定）。
    var onMedia: Bool = false
    /// 轻量面：收起态扇形外圈（opacity 0 看不见）跳过折射边/加深描边，
    /// 三页各 4 颗常驻层级不再每颗挂 3 层描边参与合成；展开切回完整配方。
    var light: Bool = false
    // iOS 15 兼容：改 ObservableObject 后，订阅是整对象粒度。
    // 只有 hero 面经 DDHeroLiquidGlassModifier 订阅滑动闸，闸开关不惊动
    // 全 App 玻璃面整树重算；形态 store 由 Impl 订阅（切换形态时全换）。
    @ViewBuilder
    func body(content: Content) -> some View {
        if hero {
            content.modifier(DDHeroLiquidGlassModifier(base: self))
        } else {
            content.modifier(DDLiquidGlassModifierImpl(base: self, paging: false))
        }
    }
}

/// hero 面（底部胶囊）单独订阅滑动闸，滑动时停真采样。
private struct DDHeroLiquidGlassModifier<S: Shape>: ViewModifier {
    let base: DDLiquidGlassModifier<S>
    @ObservedObject private var scrollGate = DDScrollGate.shared
    func body(content: Content) -> some View {
        content.modifier(DDLiquidGlassModifierImpl(base: base, paging: scrollGate.paging))
    }
}

private struct DDLiquidGlassModifierImpl<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let sampling: Bool
    let tintOverlay: Color?
    let role: DDGlassRole
    let hero: Bool
    let onMedia: Bool
    let light: Bool
    let paging: Bool
    @ObservedObject private var glassStyleStore = DDGlassStyleStore.shared

    init(base: DDLiquidGlassModifier<S>, paging: Bool) {
        shape = base.shape
        interactive = base.interactive
        sampling = base.sampling
        tintOverlay = base.tintOverlay
        role = base.role
        hero = base.hero
        onMedia = base.onMedia
        light = base.light
        self.paging = paging
    }

    func body(content: Content) -> some View {
        let style = glassStyleStore.style
        // 仿 Muse 混合：悬浮钮走透明液态，带字面走常规磨砂
        let effective: DDGlassStyle = style == .muse
            ? (role == .floating ? .clear : .regular) : style
        // 真液态玻璃只在 iOS 26+ 且 hero 面采样；iOS 15–25 永远走
        // 下面的 material 磨砂兜底，底衬分档与折射边与新系统共用。
        let on = hero && sampling && DDLiquidGlass.enabled && !paging
            && DDLiquidGlass.liquidAvailable
        // iOS 15 磨砂浓度映射（四档）：透明 = ultraThin 最透，
        // 浅磨砂 = thin，常规 = thin + 更实的常规底衬，混合已由
        // effective 分成透明侧/常规侧。低内存机型除 hero 外不叠
        // material（背景模糊逐面采样贵），只留底衬 + 折射边 + 描边。
        let legacyMaterial: Material? = {
            guard !DDLiquidGlass.liquidAvailable, !light else { return nil }
            if DDCompatPerf.isLowMemory, !hero { return nil }
            switch effective {
            case .clear: return .ultraThin
            case .frosted, .regular: return .thin
            case .muse: return .thin // effective 已拆分，理论不到这里
            }
        }()
        let base = content
            .environment(\.dyOnSystemGlass, true)
            .foregroundStyle(onMedia ? Color.white : DDPalette.textPrimary)
            .background {
                // 静态面按形态分档底衬：透明较浅保通透、浅磨砂浅雾、
                // 常规雾面更实；hero 真采样时浅磨砂/透明仍补底衬保可读性。
                if onMedia {
                    // 菜单标准底衬（视频页）：四档深浅只差雾面实度，
                    // 深浅色同配方，中心/外圈/两页完全一致
                    switch effective {
                    case .regular:
                        shape.fill(Color.black.opacity(0.72))
                        shape.fill(Color.white.opacity(0.08))
                    case .frosted:
                        shape.fill(Color.black.opacity(0.62))
                        shape.fill(Color.white.opacity(0.05))
                    default: // 透明 + 混合悬浮钮
                        shape.fill(Color.black.opacity(0.55))
                    }
                } else if !on {
                    switch effective {
                    case .clear: shape.fill(DDPalette.glassClearFill)
                    case .regular: shape.fill(DDPalette.glassRegularFill)
                    default: shape.fill(DDPalette.glassFrost)
                    }
                } else if effective == .frosted {
                    shape.fill(DDPalette.glassFrost)
                } else if effective == .clear {
                    // hero 真采样透明侧以前零底衬（底胶囊/展开扇形字直接压
                    // 花画面，最看不清），补同一层透明底衬；常规 hero 靠
                    // Glass.regular 自带雾面，不补、不动。
                    shape.fill(DDPalette.glassClearFill)
                }
                if let tintOverlay { shape.fill(tintOverlay.opacity(0.22)) }
            }
        // 玻璃本体分流：iOS 26+ 保留 Liquid Glass（.glassEffect 只
        // 出现在这里且被 #available 包裹）；iOS 15–25 用 material
        // 磨砂垫在底衬之后（后加的 background 在更底层）+ 一圈描边。
        return Group {
            if #available(iOS 26.0, *) {
                if on {
                    base.glassEffect(effective == .regular
                                         ? Glass.regular.interactive(interactive)
                                         : Glass.clear.interactive(interactive),
                                     in: shape)
                } else {
                    base.glassEffect(.identity, in: shape)
                }
            } else if let legacyMaterial {
                base
                    .background(legacyMaterial, in: shape)
                    .overlay {
                        if !light {
                            shape.stroke(DDPalette.glassStroke.opacity(0.6), lineWidth: 0.5)
                                .allowsHitTesting(false)
                        }
                    }
            } else {
                base
            }
        }
            // 悬浮阴影只投边缘描边且只给 hero 面：阴影是离屏渲染，
            // 一屏几十颗静态面各投一份是常驻拖帧源，静态面靠折射边立体感足够。
            .overlay {
                if !light {
                    // 滑动中 hero 停采样也停阴影：阴影离屏合成压在移动画面上是拖帧源
                    // 阴影恒定不随滑动闸开关：半径/透明度来回切会让离屏阴影
                    // 反复重建，胶囊偶现一帧卡顿；恒定阴影可被系统缓存复用。
                    DDGlassRefractionEdge(shape: shape)
                        .shadow(color: .black.opacity(hero ? 0.14 : 0),
                                radius: hero ? 8 : 0, y: hero ? 3 : 0)
                }
            }
            // 透明侧（含混合悬浮钮）专属加深一圈描边，单层 stroke 零采样；
            // 浅磨砂/常规不进此分支，观感像素不变。
            .overlay {
                if effective == .clear, !light {
                    shape.stroke(onMedia ? Color.white.opacity(0.68) : DDPalette.glassClearStroke, lineWidth: 1)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// 统一液态玻璃入口：形状不同、配方唯一（底部胶囊同款）。
    func ddLiquidGlass<S: Shape>(in shape: S, interactive: Bool = true) -> some View {
        modifier(DDLiquidGlassModifier(shape: shape, interactive: interactive))
    }
    /// 悬浮图标圆钮：混合形态下透明液态（仿 Muse 顶部钮）。
    func ddLiquidGlassCircle(interactive: Bool = true) -> some View {
        modifier(DDLiquidGlassModifier(shape: Circle(), interactive: interactive, role: .floating))
    }
    /// 半包围菜单圆钮（视频页为标准，消息页共用同一入口）：
    /// 透明/浅磨砂/常规/混合四档都走媒体深色底衬+白图标白字，
    /// 描边/折射边/高亮与视频页同配方，深浅色可读；静态零采样。
    func ddMenuGlassCircle(light: Bool = false) -> some View {
        modifier(DDLiquidGlassModifier(shape: Circle(), interactive: true, role: .floating, onMedia: true, light: light))
    }
    /// 底部胶囊本体（配方标准出处），其余入口与它同组件同参数。
    func ddLiquidGlassCapsule(interactive: Bool = true) -> some View {
        // 底部胶囊是配方标准兼 hero 面：真采样保留液态折射
        modifier(DDLiquidGlassModifier(shape: Capsule(), interactive: interactive, hero: true))
    }
    func ddLiquidGlassCard(cornerRadius: CGFloat = 26, interactive: Bool = false) -> some View {
        ddLiquidGlass(in: RoundedRectangle(cornerRadius: cornerRadius), interactive: interactive)
    }
    /// 扇形外圈：同配方静态底衬，展开也不真采样（轻哩口径：玻璃只留
    /// 控件层且数量受控）。真采样全 App 只剩底部胶囊一颗，展开扇形
    /// 4-5 颗外圈压在视频/滚动背景上逐帧采样是展开瞬间掉帧源。
    func ddLiquidGlassFan(expanded: Bool) -> some View {
        modifier(DDLiquidGlassModifier(shape: Circle(), sampling: false, role: .floating, hero: false, light: !expanded))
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
        // 右侧栏统一线框图标。
        let actionGlyphStroke: CGFloat = 1.8
        let actionGlyphSize: CGFloat = 27
        let moreGlyphSize: CGFloat = 23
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

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: DDTheme = DDTheme()
}
private struct DdScaleKey: EnvironmentKey {
    static let defaultValue: CGFloat = 1
}
private struct DyOnSystemGlassKey: EnvironmentKey {
    static let defaultValue: Bool = false
}
private struct DyCommentTrailingClearedKey: EnvironmentKey {
    static let defaultValue: Bool = false
}
private struct DyHingeClosedKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

extension EnvironmentValues {
    var appTheme: DDTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
    /// 界面放大系数：目前固定 1（不做全局缩放）；PR 里播放器部分用到，先给个默认值
    var ddScale: CGFloat {
        get { self[DdScaleKey.self] }
        set { self[DdScaleKey.self] = newValue }
    }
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
/// 与扇形外圈同一套清透白玻璃观感（静态底衬+细描边+高光，零采样防卡顿）、
/// 小巧尺寸、点击区不小于 44pt、图标居中对齐、阴影描边全 App 一致。
enum DDCapsule {
    static let fillOpacity: Double = 0.80
    static let strokeOpacity: Double = 0.14
    static let strokeWidth: CGFloat = 1.0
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
/// 左上返回圆钮统一基准（以消息页「全部互动」为准，2026-12-23 洋洋定）：
/// 44pt 圆钮、左缘 12、顶 = 窗口安全区顶 + 3（中心 = 安全区顶 + 25）。
/// 凡自绘左上返回圆钮都按此落位；父级已含导航栏高度时用 offset 抵消多出的部分，
/// 不许再各写各的 padding。系统导航栏返回（设置子页等）由系统定高，不在此列。
enum DDBackButtonMetrics {
    static let size: CGFloat = 44
    static let leading: CGFloat = 12
    static let topFromSafeTop: CGFloat = 3
    static func top(safeTop: CGFloat) -> CGFloat { safeTop + topFromSafeTop }
}

enum DDPlayerChrome {
    static let bottomDockHeight: CGFloat = 50
    static let topBarHeight: CGFloat = 44
}

// MARK: - 媒体圆按钮/胶囊底（与扇形外圈同款清透白玻璃，静态零采样）

extension EnvironmentValues {
    /// 内容正坐在清透白玻璃上：图标/数字改走 textPrimary/textSecondary 高对比，
    /// 不再用压视频的白字（白字压白玻璃看不清，洋洋强调不许影响看字）。
    var dyOnSystemGlass: Bool {
        get { self[DyOnSystemGlassKey.self] }
        set { self[DyOnSystemGlassKey.self] = newValue }
    }
}

extension View {
    /// 静态玻璃入口：同配方、同折射边，但零背景采样。列表徽标、角落钮、
    /// 面板小钮一屏几十颗，真采样会在滚动/视频上逐帧重算；雾面+折射边
    /// 观感不变。底部胶囊/搜索扇形展开仍走真玻璃。
    func ddSystemGlassStatic<S: Shape>(in shape: S, tintOverlay: Color? = nil) -> some View {
        modifier(DDLiquidGlassModifier(shape: shape, interactive: false, sampling: false, tintOverlay: tintOverlay))
    }
    func ddGlassCircle(_ tint: Color? = nil) -> some View {
        modifier(DDLiquidGlassModifier(shape: Circle(), interactive: false, sampling: false, tintOverlay: tint, role: .floating))
    }
    func ddGlassCapsule() -> some View {
        ddSystemGlassStatic(in: .capsule)
    }
}

/// 全局按钮功能区同款玻璃（第二十二轮追加：所有按钮同步外圈效果）：
/// 文字按钮统一清透玻璃胶囊+高对比字，禁用态自动变淡。
struct DDGlassButtonModifier: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    func body(content: Content) -> some View {
        content
            .buttonStyle(.plain)
            .foregroundStyle(DDPalette.textPrimary)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .ddSystemGlassStatic(in: .capsule)
            .opacity(isEnabled ? 1 : 0.45)
    }
}
extension View {
    func ddGlassButton() -> some View { modifier(DDGlassButtonModifier()) }
}

/// 系统玻璃 prominent 按钮样式分流：iOS 26+ 用 .glassProminent，
/// 旧系统退回 .borderedProminent（tint/形状等外层修饰照常生效）。
struct DDGlassProminentButtonModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent)
        }
    }
}
extension View {
    func ddGlassProminentButtonStyle() -> some View {
        modifier(DDGlassProminentButtonModifier())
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

extension EnvironmentValues {
    /// 评论面板右侧已经让开系统竖栏（外层按遮挡区缩窄了宽度），面板内不必再给关闭键额外留 88pt。
    var dyCommentTrailingCleared: Bool {
        get { self[DyCommentTrailingClearedKey.self] }
        set { self[DyCommentTrailingClearedKey.self] = newValue }
    }
    /// 系统铰链为 closed（合屏）。由根视图 DYHingeStateRoot 统一下发。
    var dyHingeClosed: Bool {
        get { self[DyHingeClosedKey.self] }
        set { self[DyHingeClosedKey.self] = newValue }
    }
}
