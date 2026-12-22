import SwiftUI

// iOS 15 兼容补漏：计划审计外发现的新 API 封装（dou一下双包 1.0.0）

extension View {
    /// containerRelativeFrame（iOS 17）：旧系统用 max 尺寸撑满容器近似分页页尺寸。
    @ViewBuilder
    func ddContainerRelativeFrame(_ axes: Axis.Set) -> some View {
        if #available(iOS 17.0, *) {
            containerRelativeFrame(axes)
        } else {
            frame(maxWidth: axes.contains(.horizontal) ? .infinity : nil,
                  maxHeight: axes.contains(.vertical) ? .infinity : nil)
        }
    }

    /// presentationBackground（iOS 16.4）：旧系统透传，sheet 用系统默认底。
    @ViewBuilder
    func ddPresentationBackground(_ color: Color) -> some View {
        if #available(iOS 16.4, *) {
            presentationBackground(color)
        } else {
            self
        }
    }

    /// scrollContentBackground(.hidden)（iOS 16）：旧系统透传。
    @ViewBuilder
    func ddScrollContentBackgroundHidden() -> some View {
        if #available(iOS 16.0, *) {
            scrollContentBackground(.hidden)
        } else {
            self
        }
    }

    /// presentationCompactAdaptation(.popover)（iOS 16.4）：旧系统透传，走 sheet。
    @ViewBuilder
    func ddPresentationCompactAdaptationPopover() -> some View {
        if #available(iOS 16.4, *) {
            presentationCompactAdaptation(.popover)
        } else {
            self
        }
    }

    /// safeAreaPadding（iOS 17）：旧系统用 padding 近似补位。
    @ViewBuilder
    func ddSafeAreaPadding(_ edge: Edge.Set, _ length: CGFloat) -> some View {
        if #available(iOS 17.0, *) {
            safeAreaPadding(edge, length)
        } else {
            padding(edge, length)
        }
    }

    /// onScrollPhaseChange（iOS 18）的 interacting 判定：旧系统用拖动手势近似。
    @ViewBuilder
    func ddOnScrollInteracting(_ action: @escaping () -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, phase in
                if phase == .interacting { action() }
            }
        } else {
            simultaneousGesture(
                DragGesture(minimumDistance: 4).onChanged { _ in action() }
            )
        }
    }
}

extension View {
    /// lineLimit(_:reservesSpace:)（iOS 16+）：新系统预留行高，iOS 15 退回普通
    /// lineLimit（不预留，同排等高靠封面定高兜底）。原 DDHomeLayouts 私有版
    /// 提到这里共用（搜索直播卡 / 作者作品格也要用）。
    @ViewBuilder
    func ddLineLimitReserving(_ limit: Int) -> some View {
        if #available(iOS 16.0, *) {
            lineLimit(limit, reservesSpace: true)
        } else {
            lineLimit(limit)
        }
    }

    /// onScrollPhaseChange（iOS 18+）的「正在滚动」布尔版：interacting /
    /// decelerating 时 true，停稳 false。iOS 18 以下用拖动手势近似
    /// （按下拖动 true、松手 false；惯性减速段测不到，提前恢复，属降级）。
    @ViewBuilder
    func ddOnScrollInteractingChanged(_ action: @escaping (Bool) -> Void) -> some View {
        if #available(iOS 18.0, *) {
            onScrollPhaseChange { _, phase in
                action(phase == .interacting || phase == .decelerating)
            }
        } else {
            simultaneousGesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { _ in action(true) }
                    .onEnded { _ in action(false) }
            )
        }
    }
}
