import SwiftUI
import UIKit

/// Duo 专属的状态栏（时间 / 电池）设置
enum DYDuoStatusPrefs {
    /// 外屏播放时也显示时间 / 电池（关 = 沉浸播放时照旧藏起来）
    static let outerShowKey = "douyin_duo_outer_status_v1"
    static var outerShow: Bool { UserDefaults.standard.object(forKey: outerShowKey) as? Bool ?? false }
}

enum DYCameraCutout {
    /// 灵动岛在窗口里的位置。系统公开接口在直板机上只报整条状态栏，
    /// 这里读屏幕描述里的排除区（竖屏坐标，读不到就不画），再转到当前界面方向。
    /// 刘海屏的排除区贴着屏幕顶边，不是浮着的药丸，不算。
    @MainActor static func islandInWindow() -> CGRect? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.keyWindow != nil }),
              let window = scene.keyWindow else { return nil }
        let screen = scene.screen
        guard screen.responds(to: NSSelectorFromString("_exclusionArea")),
              let shape = screen.value(forKey: "_exclusionArea") as AnyObject?,
              shape.responds(to: NSSelectorFromString("rect")),
              let rect = (shape.value(forKey: "rect") as? NSValue)?.cgRectValue else { return nil }
        guard rect.minY > 4, rect.width > rect.height * 2, rect.height > 20, rect.height < 50 else { return nil }
        return window.convert(rect, from: screen.fixedCoordinateSpace)
    }
}
