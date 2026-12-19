import CoreGraphics
import Foundation

/// 画面样式二选一（洋洋定）：小画面居中（完整画面 Aspect Fit，大画面强制缩小到小画幅）
/// 或全屏大画面（Aspect Fill 铺满，小画面强制拉大到全屏，超出部分裁掉）。
/// 不再按横竖方向混排：选哪种，所有视频/直播/图文就统一哪种。设置页可切换，
/// 播放页捏合/更多菜单开关与它共用同一偏好键，改一处处处生效。
enum DYVideoFit {
    static let preferenceKey = "douyin_autofit_v1"
    static let title = "全屏大画面"
    static let moreIdentifier = "douyin.quick.fit"
    /// 默认全屏大画面（与原 @AppStorage 默认值一致）；设置里可改小画面。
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

    /// 设置页「画面样式」两档，与 fillWidth 偏好一一对应（同一存储键，不另存一份）。
    enum FrameStyle: String, CaseIterable, Identifiable {
        case small
        case fullscreen
        var id: String { rawValue }
        var title: String { self == .small ? "小画面" : "全屏" }
        var subtitle: String {
            self == .small ? "完整画面居中显示，大画面也缩小到小画幅"
                           : "铺满整个屏幕，小画面也拉大到全屏"
        }
        var fillWidth: Bool { self == .fullscreen }
        init(fillWidth: Bool) { self = fillWidth ? .fullscreen : .small }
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

    /// 捏合收拢提交完整画面，捏开展开提交铺满。死区内返回 nil，不改偏好。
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

    /// 统一判定，不看横竖方向：全屏档一律 Fill（小画面强制拉大），小画面档一律 Fit（大画面强制缩小）。
    static func presentation(fillWidth: Bool, videoAspect: Double, screenAspect: Double) -> Presentation {
        fillWidth ? .aspectFill : .aspectFit
    }

    /// 全屏容器不变。Fit 时返回居中内容尺寸，短边留给环境光。
    static func contentSize(container: CGSize, videoAspect: Double, fillWidth: Bool) -> CGSize {
        guard container.width > 1, container.height > 1 else { return container }
        let screenAspect = container.width / container.height
        let aspect = videoAspect > 0 ? videoAspect : screenAspect
        guard presentation(fillWidth: fillWidth, videoAspect: aspect, screenAspect: screenAspect) == .aspectFit else {
            return container
        }
        if aspect > screenAspect {
            return CGSize(width: container.width, height: container.width / aspect)
        }
        return CGSize(width: container.height * aspect, height: container.height)
    }

    /// 所有沉浸内容（视频/图文/直播）统一垂直居中的上下预留：
    /// 顶部模式按钮行、底部作者信息+进度点/底栏。画面中心落在预留之间的可用区正中。
    static func mediaTopReserve(safeTop: CGFloat) -> CGFloat { safeTop + 56 }
    static func mediaBottomReserve(safeBottom: CGFloat) -> CGFloat { max(safeBottom, 18) + 196 }

    /// 画面从屏幕正中移到可用区正中需要的 y 偏移（向上为负）。
    /// 铺满（无留边）、横屏窗口、Duo 合屏/半折窗格不偏移；偏移钳制在留边内，画面不被推出屏幕。
    static func mediaCenterOffset(viewport: CGSize, fitted: CGSize,
                                  topReserve: CGFloat, bottomReserve: CGFloat, isDuo: Bool) -> CGFloat {
        guard !isDuo, viewport.height > viewport.width, fitted.width > 0, fitted.height > 0 else { return 0 }
        let slack = viewport.height - fitted.height
        guard slack > 2 else { return 0 }
        return min(max((topReserve - bottomReserve) / 2, -slack / 2), slack / 2)
    }

    /// 画幅下端在容器里的 y（画面居中 + 可用区偏移，与 DYClosedPortraitAlignment 同口径）。
    /// 进度条贴这条线下方，不再固定贴屏幕底。
    static func frameBottomY(container: CGSize, videoAspect: Double, fillWidth: Bool,
                             topReserve: CGFloat, bottomReserve: CGFloat, isDuo: Bool) -> CGFloat {
        let fitted = contentSize(container: container, videoAspect: videoAspect, fillWidth: fillWidth)
        let offset = mediaCenterOffset(viewport: container, fitted: fitted,
                                       topReserve: topReserve, bottomReserve: bottomReserve, isDuo: isDuo)
        return container.height / 2 + offset + fitted.height / 2
    }

    /// 进度条轨道中心 y：紧贴画幅下端下方 gap 处；全屏档画幅下端就是屏底，
    /// 钳到 maxTrackY（底栏/安全区之上）贴底显示，不探出屏幕。
    static func progressTrackY(container: CGSize, videoAspect: Double, fillWidth: Bool,
                               topReserve: CGFloat, bottomReserve: CGFloat, isDuo: Bool,
                               gap: CGFloat, maxTrackY: CGFloat) -> CGFloat {
        let bottom = frameBottomY(container: container, videoAspect: videoAspect, fillWidth: fillWidth,
                                  topReserve: topReserve, bottomReserve: bottomReserve, isDuo: isDuo)
        return min(bottom + gap, maxTrackY)
    }

    /// Keep the pager and player at their original size while moving the rendered image.
    static func commentPlacement(viewport: CGRect, fitted: CGSize, target: CGRect?) -> (scale: CGFloat, offset: CGSize) {
        guard let target, fitted.width > 0, fitted.height > 0 else { return (1, .zero) }
        let scale = min(1, target.width / fitted.width, target.height / fitted.height)
        let centerY = target.minY + fitted.height * scale / 2
        return (scale, CGSize(width: target.midX - viewport.midX, height: centerY - viewport.midY))
    }

    /// VLC 先按等比 fit 画，再只在需要铺满时放大。Fit 的倍数是 1。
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
