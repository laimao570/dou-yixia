import CoreGraphics
import Foundation

/// 画面统一规则（洋洋定）：大画面铺满（Aspect Fill，超出部分裁掉），
/// 小画面完整居中（Aspect Fit，不拉大）。大的按大的算、小的按小的算，
/// 不再强制统一成一种：视频/直播/图文全按这一条。设置里不再放选项；
/// fillWidth 只剩内部含义：true = 按统一规则，false = 强制完整画面
/// （评论上方小窗、合屏窗格、捏合收拢、直播间还原按钮走这条）。
enum DYVideoFit {
    /// 换键重置旧的二选一存档：旧版选过「小画面」的也回到统一规则。
    static let preferenceKey = "douyin_autofit_v2"
    static let title = "大画面铺满"
    static let moreIdentifier = "douyin.quick.fit"
    /// 默认按统一规则（大铺满 / 小居中）。
    static let defaultFillWidth = true
    /// 松手后临时捏合缩放必须回到 1，模式只由 fillWidth 决定。
    static let releasedScale: CGFloat = 1
    static let pinchFitBelow: CGFloat = 0.94
    static let pinchFillAbove: CGFloat = 1.06

    enum Surface: Equatable {
        /// 默认 / 简洁 / 极简，以及从作者、搜索、消息点开的列表播放器。
        case upstreamMore
        /// 经典模式顶栏「更多」。
        case classicMore
        /// 经典模式长按打开的视频设置。
        case classicOptions
        /// 全局设置页不重复放播放页开关。
        case settings
    }

    enum Presentation: Equatable {
        case aspectFill
        case aspectFit
    }

    static func showsLabeledControl(on surface: Surface) -> Bool {
        switch surface {
        // 维护者定：默认/简洁/极简右侧按钮栏「收藏」下面已有铺满按钮，「更多」里不再重复；
        // 只有经典模式（顶栏更多 + 长按面板）放这个开关
        case .classicMore, .classicOptions: true
        case .upstreamMore, .settings: false
        }
    }

    /// 只有底部横胶囊（duoClassic）走顶栏更多（本文件单独参与脚本测试，不引用 DDChromeMode）。
    static func moreSurface(for chromeMode: String) -> Surface {
        chromeMode == "duoClassic" ? .classicMore : .upstreamMore
    }

    static func storedFillWidth(in defaults: UserDefaults) -> Bool {
        guard defaults.object(forKey: preferenceKey) != nil else { return defaultFillWidth }
        return defaults.bool(forKey: preferenceKey)
    }

    static func setFillWidth(_ fill: Bool, in defaults: UserDefaults) {
        defaults.set(fill, forKey: preferenceKey)
    }

    /// 捏合收拢提交完整画面，捏开展开回到统一规则。死区内返回 nil，不改偏好。
    static func pinchCommit(magnitude: CGFloat) -> Bool? {
        if magnitude < pinchFitBelow { return false }
        if magnitude > pinchFillAbove { return true }
        return nil
    }

    /// 只有正常结束的捏合才通知页面。取消或失败不写偏好。
    static func applyPinchEnd(magnitude: CGFloat, endedNormally: Bool, notify: ((Bool) -> Void)?) {
        guard endedNormally, let fill = pinchCommit(magnitude: magnitude) else { return }
        notify?(fill)
    }

    static func sameOrientation(videoAspect: Double, screenAspect: Double) -> Bool {
        (videoAspect < 1) == (screenAspect < 1)
    }

    /// 大/小画幅统一（洋洋截图）：大画面一律进满宽 9:16 大框、尺寸完全一致、
    /// 垂直居中、上下纯黑对齐；小画面一律进
    /// 截图同款满宽 16:9 横幅画框（同尺寸同位置、垂直居中），内容完整等比，
    /// 画框上下与框内空边一律纯黑一致，不再模糊垫底。
    /// 分界 1.35 倍：大画面裁切封顶约 26%（单边约 13%），等比裁切不拉伸、文字不变形。
    /// 横屏窗口对称：接近窗口比例的大画面铺满，其余满高居中。
    static let largeFrameMaxRatio: Double = 1.35

    static func isLargeFrame(videoAspect: Double, screenAspect: Double) -> Bool {
        guard videoAspect > 0, screenAspect > 0 else { return false }
        return max(videoAspect / screenAspect, screenAspect / videoAspect) <= largeFrameMaxRatio
    }

    /// 统一判定：大画面 Fill 铺满，小画面 Fit 完整居中；fillWidth=false 时强制完整画面。
    static func presentation(fillWidth: Bool, videoAspect: Double, screenAspect: Double) -> Presentation {
        fillWidth && isLargeFrame(videoAspect: videoAspect, screenAspect: screenAspect) ? .aspectFill : .aspectFit
    }

    /// 小画幅统一画框（洋洋截图）：恒为满宽 16:9 横幅，垂直居中，
    /// 上下纯黑一致。16:9 / 1:1 / 3:4 / 2:3 等小画幅不再各占一种高度，
    /// 内容在横幅内完整等比居中，不裁不拉伸。横屏容器高不够时按高收，
    /// 仍保持 16:9 横幅居中。
    static let smallFrameAspect: Double = 16.0 / 9
    static func smallFrameSize(container: CGSize) -> CGSize {
        let height = min(container.width / CGFloat(smallFrameAspect), container.height)
        return CGSize(width: height * CGFloat(smallFrameAspect), height: height)
    }

    /// 大画幅统一画框（洋洋截图）：恒为满宽 9:16 大框，垂直居中，
    /// 上下纯黑对齐一致。9:19.5 / 9:16 / 3:5 等大画幅同尺寸同位置，
    /// 内容等比填满画框（Fill 裁切封顶，不拉伸）。横屏容器对称满高 16:9。
    static let largeFrameAspect: Double = 9.0 / 16
    static func largeFrameSize(container: CGSize) -> CGSize {
        if container.width <= container.height {
            let height = min(container.width / CGFloat(largeFrameAspect), container.height)
            return CGSize(width: height * CGFloat(largeFrameAspect), height: height)
        }
        let width = min(container.height / CGFloat(largeFrameAspect), container.width)
        return CGSize(width: width, height: width * CGFloat(largeFrameAspect))
    }

    /// 统一画框尺寸：大画幅恒为满宽 9:16 大框，小画幅恒为满宽 16:9 横幅，
    /// 均垂直居中、上下纯黑对齐。fillWidth=false（评论小窗/捏合收拢/合屏）
    /// 是强制完整画面，仍按真实比例尺寸。
    static func contentSize(container: CGSize, videoAspect: Double, fillWidth: Bool) -> CGSize {
        guard container.width > 1, container.height > 1 else { return container }
        let screenAspect = container.width / container.height
        let aspect = videoAspect > 0 ? videoAspect : screenAspect
        if fillWidth {
            return isLargeFrame(videoAspect: aspect, screenAspect: screenAspect)
                ? largeFrameSize(container: container)
                : smallFrameSize(container: container)
        }
        if aspect > screenAspect {
            return CGSize(width: container.width, height: container.width / aspect)
        }
        return CGSize(width: container.height * aspect, height: container.height)
    }

    /// 上下预留只剩给画幅下端等旧口径计算保留，不再用来挪画面。
    static func mediaTopReserve(safeTop: CGFloat) -> CGFloat { safeTop + 56 }
    static func mediaBottomReserve(safeBottom: CGFloat) -> CGFloat { max(safeBottom, 18) + 196 }

    /// 小画面真正垂直居中（洋洋截图：小画幅偏上、未居中）：
    /// 不再按顶部按钮/底部介绍的预留把画面中心挪到可用区正中，偏移恒为 0，
    /// 画面中心就是屏幕正中。签名保留，各调用方不用改。
    static func mediaCenterOffset(viewport: CGSize, fitted: CGSize,
                                  topReserve: CGFloat, bottomReserve: CGFloat, isDuo: Bool) -> CGFloat {
        0
    }

    /// 左下角介绍贴到底部（洋洋截图：介绍悬在半空、底部大片空）：
    /// 有底栏时贴在底栏正上方 8pt；没底栏时贴安全区上方 4pt，不再叠加旧的进度条预留。
    static func infoBottomPadding(safeBottom: CGFloat, bottomBar: CGFloat) -> CGFloat {
        bottomBar > 0 ? bottomBar + 8 : max(safeBottom, 12) + 4
    }

    /// 画幅下端在容器里的 y（画面真居中，与 DYClosedPortraitAlignment 同口径）。
    /// 进度条贴这条线下方，不再固定贴屏幕底。
    static func frameBottomY(container: CGSize, videoAspect: Double, fillWidth: Bool,
                             topReserve: CGFloat, bottomReserve: CGFloat, isDuo: Bool) -> CGFloat {
        let fitted = contentSize(container: container, videoAspect: videoAspect, fillWidth: fillWidth)
        let offset = mediaCenterOffset(viewport: container, fitted: fitted,
                                       topReserve: topReserve, bottomReserve: bottomReserve, isDuo: isDuo)
        return container.height / 2 + offset + fitted.height / 2
    }

    /// Keep the pager and player at their original size while moving the rendered image.
    static func commentPlacement(viewport: CGRect, fitted: CGSize, target: CGRect?) -> (scale: CGFloat, offset: CGSize) {
        guard let target, fitted.width > 0, fitted.height > 0 else { return (1, .zero) }
        let scale = min(1, target.width / fitted.width, target.height / fitted.height)
        let centerY = target.minY + fitted.height * scale / 2
        return (scale, CGSize(width: target.midX - viewport.midX, height: centerY - viewport.midY))
    }

    /// VLC 先按等比 fit 画，再只在大画面需要铺满时放大；小画面倍数 1，完整居中。
    static func vlcScale(fillWidth: Bool, videoAspect: Double, screenAspect: Double) -> CGFloat {
        guard videoAspect > 0, screenAspect > 0 else { return 1 }
        guard presentation(fillWidth: fillWidth, videoAspect: videoAspect, screenAspect: screenAspect) == .aspectFill else { return 1 }
        return CGFloat(max(screenAspect / videoAspect, videoAspect / screenAspect))
    }

    /// 推荐流按横屏还是竖屏选片：半折叠时横竖反过来。
    /// 竖拿半折（视频在上半块，是横的）→ 横屏；横拿半折（视频在左半块，是竖的）→ 竖屏；没半折看窗口宽高。
    static func feedPlaysLandscape(window: CGSize, halfFolded: Bool) -> Bool {
        let landscapeWindow = window.width > window.height
        return halfFolded ? !landscapeWindow : landscapeWindow
    }
}
