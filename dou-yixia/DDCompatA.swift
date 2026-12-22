import Foundation
import SwiftUI

// dou一下双包 iOS 15 兼容封装（A 类：机械替换类 API）。
// 原则：调用点统一改走 dd* 封装；系统版本够新时在封装内 #available 分流回原 API，
// 保留原效果；iOS 15 上用最接近的旧 API 或 no-op 降级。部署目标降到 15 后，
// 高版本类型（SensoryFeedback / PresentationDetent 等）不能出现在封装签名里，
// 所以参数用下面这组 DD* 值类型承接，调用点的 .hidden / .medium 等写法不变。

// MARK: - Task.sleep(for:) → ddSleep（iOS 16+ 的 Duration 版 sleep 替身）

/// Task.sleep(for: .seconds/.milliseconds) 是 iOS 16+ API，iOS 15 只有
/// Task.sleep(nanoseconds:)。调用点统一改走这里，取消语义与原版一致
/// （Task 取消时抛 CancellationError，try? 处照常吞掉）。
func ddSleep(seconds: Double) async throws {
    let ns = max(0, seconds) * 1_000_000_000
    try await Task.sleep(nanoseconds: UInt64(min(ns, 9.0e18)))
}

func ddSleep(milliseconds: Double) async throws {
    try await ddSleep(seconds: milliseconds / 1000)
}

// MARK: - Mutex → NSLock

/// Synchronization.Mutex 的 NSLock 替身：用法与原 Mutex 一致（withLock 闭包里 inout 改值）。
final class DDMutex<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Value

    init(_ value: Value) { self.value = value }

    func withLock<Result>(_ body: (inout Value) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&value)
    }
}

// MARK: - onChange 双参数 / initial

/// iOS 17 双参数 onChange（含 initial:）的 iOS 15 替身。
/// @State 记旧值，单参数旧 onChange 触发时把 (old, new) 一起交给 action；
/// initial 为 true 时 onAppear 补触发一次 (value, value)（与系统 initial 语义一致：
/// 首次 old == new）。视图身份不变地消失再出现不会重复补触发。
private struct DDOnChangeModifier<Value: Equatable>: ViewModifier {
    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void

    @State private var previous: Value?
    @State private var hasPrevious = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard !hasPrevious else { return }
                hasPrevious = true
                previous = value
                if initial { action(value, value) }
            }
            .onChange(of: value) { newValue in
                // 出现前就变过：没有可信旧值，按 old == new 交出去（initial 不再补发，
                // 这次变化本身已经通知过）。previous 是 Value?，Value 本身可选时
                // .some(nil) 与「没记过」靠 hasPrevious 区分，?? 不会误吞 nil 旧值。
                let oldValue = hasPrevious ? (previous ?? newValue) : newValue
                hasPrevious = true
                previous = newValue
                action(oldValue, newValue)
            }
    }
}

extension View {
    /// 替代 `.onChange(of:initial:) { old, new in ... }`（iOS 17+ 写法）。
    func ddOnChange<Value: Equatable>(of value: Value,
                                      initial: Bool = false,
                                      perform action: @escaping (Value, Value) -> Void) -> some View {
        modifier(DDOnChangeModifier(value: value, initial: initial, action: action))
    }
}

// MARK: - 参数值类型（承接高版本系统类型，调用点写法不变）

enum DDImpactWeight {
    case light, medium, heavy, rigid, soft

    @available(iOS 17.0, *)
    var system: SensoryFeedback.Weight {
        switch self {
        case .light: return .light
        case .medium: return .medium
        case .heavy: return .heavy
        // SensoryFeedback.Weight 只有 light/medium/heavy，rigid/soft 近似映射
        case .rigid: return .heavy
        case .soft: return .light
        }
    }
}

struct DDSensoryFeedback {
    enum Kind {
        case success
        case impact(weight: DDImpactWeight, intensity: Double)
    }

    let kind: Kind
    static let success = DDSensoryFeedback(kind: .success)

    static func impact(weight: DDImpactWeight = .medium, intensity: Double = 1.0) -> DDSensoryFeedback {
        DDSensoryFeedback(kind: .impact(weight: weight, intensity: intensity))
    }

    @available(iOS 17.0, *)
    var system: SensoryFeedback {
        switch kind {
        case .success:
            return .success
        case let .impact(weight, intensity):
            return .impact(weight: weight.system, intensity: intensity)
        }
    }
}

struct DDContentTransition {
    enum Kind { case identity, numericText }

    let kind: Kind
    static let identity = DDContentTransition(kind: .identity)
    static func numericText() -> DDContentTransition { DDContentTransition(kind: .numericText) }

    @available(iOS 16.0, *)
    var system: ContentTransition {
        switch kind {
        case .identity: return .identity
        case .numericText: return .numericText()
        }
    }
}

enum DDScrollDismissesKeyboardMode {
    case automatic, interactively, immediately, never

    @available(iOS 16.0, *)
    var system: ScrollDismissesKeyboardMode {
        switch self {
        case .automatic: return .automatic
        case .interactively: return .interactively
        case .immediately: return .immediately
        case .never: return .never
        }
    }
}

enum DDScrollBounceBehavior {
    case automatic, always, basedOnSize

    @available(iOS 16.4, *)
    var system: ScrollBounceBehavior {
        switch self {
        case .automatic: return .automatic
        case .always: return .always
        case .basedOnSize: return .basedOnSize
        }
    }
}

enum DDScrollAnchorRole {
    case initialOffset, sizeChanges, alignment

    @available(iOS 18.0, *)
    var system: ScrollAnchorRole {
        switch self {
        case .initialOffset: return .initialOffset
        case .sizeChanges: return .sizeChanges
        case .alignment: return .alignment
        }
    }
}

enum DDContentMarginPlacement {
    case automatic, scrollContent, scrollIndicators

    @available(iOS 17.0, *)
    var system: ContentMarginPlacement {
        switch self {
        case .automatic: return .automatic
        case .scrollContent: return .scrollContent
        case .scrollIndicators: return .scrollIndicators
        }
    }
}

enum DDScrollIndicatorVisibility {
    case automatic, visible, hidden, never

    @available(iOS 16.0, *)
    var system: ScrollIndicatorVisibility {
        switch self {
        case .automatic: return .automatic
        case .visible: return .visible
        case .hidden: return .hidden
        case .never: return .never
        }
    }
}

/// ToolbarPlacement 的替身：可变参数没法原样转发给系统 API，
/// 且 iOS 15 降级要判断是不是 navigationBar，用自有枚举最稳。
enum DDToolbarPlacement {
    case automatic, navigationBar, tabBar, bottomBar, statusBar

    // ToolbarPlacement（toolbar 可见性那套）是 iOS 16+ 类型；调用点都在 #available(iOS 16+) 分支内
    @available(iOS 16.0, *)
    var system: ToolbarPlacement {
        switch self {
        case .automatic: return .automatic
        case .navigationBar: return .navigationBar
        case .tabBar: return .tabBar
        case .bottomBar: return .bottomBar
        case .statusBar:
            // .statusBar placement 是 iOS 27 才有的；低版本退回 automatic（不生效）。
            if #available(iOS 27.0, *) { return .statusBar }
            return .automatic
        }
    }
}

enum DDToolbarMinimizationBehavior {
    case automatic, never, onScrollDown, onScrollUp

    @available(iOS 27.0, *)
    var system: ToolbarMinimizationBehavior {
        switch self {
        case .automatic: return .automatic
        case .never: return .never
        case .onScrollDown: return .onScrollDown
        case .onScrollUp: return .onScrollUp
        }
    }
}

struct DDPresentationDetent: Hashable {
    enum Kind: Hashable {
        case medium, large
        case height(CGFloat)
        case fraction(CGFloat)
    }

    let kind: Kind
    static let medium = DDPresentationDetent(kind: .medium)
    static let large = DDPresentationDetent(kind: .large)
    static func height(_ height: CGFloat) -> DDPresentationDetent { DDPresentationDetent(kind: .height(height)) }
    static func fraction(_ fraction: CGFloat) -> DDPresentationDetent { DDPresentationDetent(kind: .fraction(fraction)) }

    @available(iOS 16.0, *)
    var system: PresentationDetent {
        switch kind {
        case .medium: return .medium
        case .large: return .large
        case let .height(height): return .height(height)
        case let .fraction(fraction): return .fraction(fraction)
        }
    }
}

// MARK: - 修饰符封装（新系统走原 API，iOS 15 降级）

extension View {
    /// sensoryFeedback（iOS 17+）；低版本无触感反馈，直接透传。
    @ViewBuilder
    func ddSensoryFeedback<Trigger: Equatable>(_ feedback: DDSensoryFeedback,
                                               trigger: Trigger,
                                               condition: @escaping (Trigger, Trigger) -> Bool = { _, _ in true }) -> some View {
        if #available(iOS 17.0, *) {
            sensoryFeedback(feedback.system, trigger: trigger, condition: condition)
        } else {
            self
        }
    }

    /// contentTransition（iOS 16+）；低版本数字直接跳变。
    @ViewBuilder
    func ddContentTransition(_ transition: DDContentTransition) -> some View {
        if #available(iOS 16.0, *) {
            contentTransition(transition.system)
        } else {
            self
        }
    }

    /// scrollEdgeEffectHidden（iOS 26+）；低版本没有边缘效应可隐藏。
    @ViewBuilder
    func ddScrollEdgeEffectHidden(_ hidden: Bool = true, for edges: Edge.Set = .all) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(hidden, for: edges)
        } else {
            self
        }
    }

    /// scrollDismissesKeyboard（iOS 16+）；低版本键盘只能靠点按/发送收起。
    @ViewBuilder
    func ddScrollDismissesKeyboard(_ mode: DDScrollDismissesKeyboardMode) -> some View {
        if #available(iOS 16.0, *) {
            scrollDismissesKeyboard(mode.system)
        } else {
            self
        }
    }

    /// scrollClipDisabled（iOS 17+）；低版本滚动内容仍被边界裁剪。
    @ViewBuilder
    func ddScrollClipDisabled(_ disabled: Bool = true) -> some View {
        if #available(iOS 17.0, *) {
            scrollClipDisabled(disabled)
        } else {
            self
        }
    }

    /// scrollBounceBehavior（iOS 16.4+）；低版本保持系统默认回弹。
    @ViewBuilder
    func ddScrollBounceBehavior(_ behavior: DDScrollBounceBehavior, axes: Axis.Set = .vertical) -> some View {
        if #available(iOS 16.4, *) {
            scrollBounceBehavior(behavior.system, axes: axes)
        } else {
            self
        }
    }

    /// defaultScrollAnchor（iOS 17+）；低版本靠调用方已有的 scrollTo 兜底贴底。
    @ViewBuilder
    func ddDefaultScrollAnchor(_ anchor: UnitPoint?) -> some View {
        if #available(iOS 17.0, *) {
            defaultScrollAnchor(anchor)
        } else {
            self
        }
    }

    /// defaultScrollAnchor(_:for:)（iOS 18+）；iOS 17 退回无 role 版（只认锚点），再低透传。
    @ViewBuilder
    func ddDefaultScrollAnchor(_ anchor: UnitPoint?, for role: DDScrollAnchorRole) -> some View {
        if #available(iOS 18.0, *) {
            defaultScrollAnchor(anchor, for: role.system)
        } else if #available(iOS 17.0, *) {
            defaultScrollAnchor(anchor)
        } else {
            self
        }
    }

    /// contentMargins（iOS 17+）；低版本不设滚动内边距（用 padding 顶替会缩可视区，宁可透传）。
    @ViewBuilder
    func ddContentMargins(_ edges: Edge.Set = .all,
                          _ length: CGFloat?,
                          for placement: DDContentMarginPlacement = .automatic) -> some View {
        if #available(iOS 17.0, *) {
            contentMargins(edges, length, for: placement.system)
        } else {
            self
        }
    }

    /// scrollIndicators（iOS 16+）；低版本滚动条照常显示。
    @ViewBuilder
    func ddScrollIndicators(_ visibility: DDScrollIndicatorVisibility,
                            axes: Axis.Set = [.vertical, .horizontal]) -> some View {
        if #available(iOS 16.0, *) {
            scrollIndicators(visibility.system, axes: axes)
        } else {
            self
        }
    }

    /// toolbarVisibility（iOS 18+ 改名，旧名 toolbar(_:for:) iOS 16+）；
    /// iOS 15 只有 navigationBar 能用 navigationBarHidden 顶替，tabBar/bottomBar 透传。
    /// bars 可变参数没法转发，按调用点实际数量（最多 2 根）展开。
    @ViewBuilder
    func ddToolbarVisibility(_ visibility: Visibility, for bars: DDToolbarPlacement...) -> some View {
        if #available(iOS 18.0, *) {
            switch bars.count {
            case 0:
                toolbarVisibility(visibility, for: .automatic)
            case 1:
                toolbarVisibility(visibility, for: bars[0].system)
            default:
                toolbarVisibility(visibility, for: bars[0].system, bars[1].system)
            }
        } else if #available(iOS 16.0, *) {
            switch bars.count {
            case 0:
                toolbar(visibility, for: .automatic)
            case 1:
                toolbar(visibility, for: bars[0].system)
            default:
                toolbar(visibility, for: bars[0].system, bars[1].system)
            }
        } else if bars.contains(.navigationBar) {
            navigationBarHidden(visibility == .hidden)
        } else {
            self
        }
    }

    /// toolbarBackgroundVisibility（iOS 18+ 改名，旧名 toolbarBackground(_:for:) 的
    /// Visibility 重载 iOS 16+）；iOS 15 透传（栏背景走系统默认）。
    @ViewBuilder
    func ddToolbarBackgroundVisibility(_ visibility: Visibility, for bars: DDToolbarPlacement...) -> some View {
        if #available(iOS 18.0, *) {
            switch bars.count {
            case 0:
                toolbarBackgroundVisibility(visibility, for: .automatic)
            case 1:
                toolbarBackgroundVisibility(visibility, for: bars[0].system)
            default:
                toolbarBackgroundVisibility(visibility, for: bars[0].system, bars[1].system)
            }
        } else if #available(iOS 16.0, *) {
            switch bars.count {
            case 0:
                toolbarBackground(visibility, for: .automatic)
            case 1:
                toolbarBackground(visibility, for: bars[0].system)
            default:
                toolbarBackground(visibility, for: bars[0].system, bars[1].system)
            }
        } else {
            self
        }
    }

    /// toolbarColorScheme（iOS 16+）；iOS 15 透传。
    @ViewBuilder
    func ddToolbarColorScheme(_ colorScheme: ColorScheme?, for bars: DDToolbarPlacement...) -> some View {
        if #available(iOS 16.0, *) {
            switch bars.count {
            case 0:
                toolbarColorScheme(colorScheme, for: .automatic)
            case 1:
                toolbarColorScheme(colorScheme, for: bars[0].system)
            default:
                toolbarColorScheme(colorScheme, for: bars[0].system, bars[1].system)
            }
        } else {
            self
        }
    }

    /// toolbarMinimizationBehavior（iOS 27+）；低版本栏不随滚动最小化，本来就没有此行为。
    @ViewBuilder
    func ddToolbarMinimizationBehavior(_ behavior: DDToolbarMinimizationBehavior,
                                       for bars: DDToolbarPlacement...) -> some View {
        if #available(iOS 27.0, *) {
            switch bars.count {
            case 0:
                toolbarMinimizationBehavior(behavior.system, for: .automatic)
            case 1:
                toolbarMinimizationBehavior(behavior.system, for: bars[0].system)
            default:
                toolbarMinimizationBehavior(behavior.system, for: bars[0].system, bars[1].system)
            }
        } else {
            self
        }
    }

    /// toolbarTitleMenu（iOS 16+）；iOS 15 标题不可点，透传。
    @ViewBuilder
    func ddToolbarTitleMenu<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if #available(iOS 16.0, *) {
            toolbarTitleMenu(content: content)
        } else {
            self
        }
    }

    /// presentationDetents（iOS 16+）；iOS 15 不设档位，sheet 走系统默认（近全屏）。
    @ViewBuilder
    func ddPresentationDetents(_ detents: Set<DDPresentationDetent>) -> some View {
        if #available(iOS 16.0, *) {
            presentationDetents(Set(detents.map(\.system)))
        } else {
            self
        }
    }

    /// presentationDragIndicator（iOS 16+）；iOS 15 透传。
    @ViewBuilder
    func ddPresentationDragIndicator(_ visibility: Visibility) -> some View {
        if #available(iOS 16.0, *) {
            presentationDragIndicator(visibility)
        } else {
            self
        }
    }
}

