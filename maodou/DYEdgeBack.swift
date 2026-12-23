import SwiftUI

/// 拖动跟手共用换算（组B）：阈值只负责分类（点按/拖动、横/纵），不许变成
/// 位移跳变或恒定滞后；松手回弹带手指初速度，不从静止起步。
enum DYDragFollow {
    /// 过阈值后的有效位移：起步连续（过阈瞬间位移≈0），滞后量随拖远指数衰减，
    /// 拖远后与手指 1:1。旧写法要么整段减阈值（恒定落后一个阈值），
    /// 要么原样传 translation（认领瞬间跳一个阈值）。
    static func effective(_ translation: CGFloat, threshold: CGFloat) -> CGFloat {
        let a = abs(translation)
        guard a > threshold else { return 0 }
        let lag = threshold * CGFloat(exp(-Double(a - threshold) / 24))
        return (translation < 0 ? -1 : 1) * (a - lag)
    }

    /// 由 predictedEndTranslation 反推松手速度（pt/s）：预测落点是减速投影，
    /// 与当前位移的差约等于速度 × 0.3s 投影时长。
    static func velocity(translation: CGFloat, predicted: CGFloat) -> CGFloat {
        (predicted - translation) / 0.3
    }

    /// 松手回弹弹簧：带初速度。current = 当前位移（目标 0），velocity = 手指
    /// 松手速度（pt/s，沿位移坐标轴）。initialVelocity 是相对总距离的归一化
    /// 速度（1 = 一秒走完全程），正值朝目标；手指还在往外甩时为负，
    /// 弹簧先顺势外冲一小段再回弹，和真手指松开的物理一致。
    static func springBack(current: CGFloat, velocity: CGFloat) -> Animation {
        let distance = max(abs(current), 24)
        let towardTarget = current > 0 ? -velocity : velocity
        let initial = min(6, max(-6, Double(towardTarget / distance)))
        return .interpolatingSpring(mass: 1, stiffness: 260, damping: 26,
                                    initialVelocity: initial)
    }

    /// 直写位移且关动画事务：祖先任何 animation 都不许把跟手位移变成追赶动画。
    @MainActor static func direct(_ body: () -> Void) {
        var tx = Transaction(); tx.disablesAnimations = true
        withTransaction(tx, body)
    }
}

/// 左缘右滑返回上一层：在最左侧放一条窄的透明感应带，只接横向右滑，不叠加到内容手势上。
/// 视频页（UIKit 手势宿主 + 分页 ScrollView）、图集、列表页都用同一套判定，
/// 不依赖系统导航栈的返回手势（本工程大量页面是 fullScreenCover / 隐藏了系统返回键）。
/// 跟手：拖动中整页随手指右移（1:1，远端橡皮筋），松手达标返回、
/// 不达标带初速度弹簧回弹——旧写法只在 onEnded 判定，拖时页面纹丝不动、
/// 松手突然返回，看着像没跟手。判定口径不变。
struct DYEdgeBackStrip: ViewModifier {
    var enabled = true
    let action: () -> Void
    @State private var dragX: CGFloat = 0

    /// 感应带宽度：和系统左缘返回相近，避开大部分内容点按区。
    static let stripWidth: CGFloat = 22
    /// 松手判定：右滑超过 70pt，或预测落点超过 140pt（快速一甩），且横向明显大于纵向。
    static func shouldGoBack(translation: CGSize, predicted: CGSize) -> Bool {
        let horizontal = abs(translation.width) > abs(translation.height) * 1.2
        return horizontal && (translation.width > 70 || predicted.width > 140)
    }

    /// 页面跟手位移：右滑 1:1，超过 240pt 后橡皮筋收紧；左滑只给一点阻力反馈。
    static func followOffset(_ translation: CGFloat) -> CGFloat {
        if translation < 0 { return translation * 0.25 }
        return translation <= 240 ? translation : 240 + (translation - 240) * 0.3
    }

    func body(content: Content) -> some View {
        content
            .offset(x: dragX)
            .overlay(alignment: .leading) {
                if enabled {
                    Color.clear
                        .frame(width: Self.stripWidth)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 8, coordinateSpace: .global)
                                .onChanged { v in
                                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                                    DYDragFollow.direct {
                                        dragX = Self.followOffset(
                                            DYDragFollow.effective(v.translation.width, threshold: 8))
                                    }
                                }
                                .onEnded { v in
                                    if Self.shouldGoBack(translation: v.translation, predicted: v.predictedEndTranslation) {
                                        // 返回动画接管整页，不先把位移清零（清零会在
                                        // 退场动画里闪回原位）；页面消失时再复位。
                                        action()
                                    } else {
                                        let velocity = DYDragFollow.velocity(
                                            translation: v.translation.width,
                                            predicted: v.predictedEndTranslation.width)
                                        withAnimation(DYDragFollow.springBack(current: dragX, velocity: velocity)) {
                                            dragX = 0
                                        }
                                    }
                                }
                        )
                        .accessibilityHidden(true)
                        .accessibilityIdentifier("douyin.edge.back")
                }
            }
            .onDisappear { dragX = 0 }
    }
}

extension View {
    /// 左缘右滑返回上一层（`enabled = false` 时不挂感应带，不占左缘）。
    func dyEdgeBack(enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        modifier(DYEdgeBackStrip(enabled: enabled, action: action))
    }
}
