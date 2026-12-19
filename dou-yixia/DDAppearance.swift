import SwiftUI

/// One persisted preference for every layout, presentation and web view.
enum DDAppearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let key = "douyin_appearance_v1"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "亮色"
        case .dark: "暗色"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

extension DDAppearance {
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// 外观只设在窗口上：窗口下的所有界面（包括已经弹出的设置页）一起变。
    /// 以前用 SwiftUI 的 preferredColorScheme：从「暗色」改回「跟随系统」（传 nil）时，
    /// 已弹出的设置页会停在暗色，不跟系统实时变化；.unspecified 才会把外观真正交还给系统。
    @MainActor static func applyToWindows(_ raw: String) {
        let style = (DDAppearance(rawValue: raw) ?? .system).interfaceStyle
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                if window.overrideUserInterfaceStyle != style {
                    window.overrideUserInterfaceStyle = style
                }
                // 第二十轮（Kai：退出后重进短暂黑屏）：窗口底色默认黑，首帧/恢复帧
                // 内容还没画出来时露的就是黑。窗口与根控制器底色统一色板背景
                // （浅浅灰/深深蓝，跟随外观），任何一帧都不露黑。
                window.backgroundColor = DDPalette.uiBackground
                window.rootViewController?.view.backgroundColor = DDPalette.uiBackground
            }
        }
    }
}

extension Color {
    // 统一色板别名（第十七轮追加）：旧名保留，取值全部来自 DDPalette，
    // 消息/聊天/设置/主页同底同卡，不再各页一套。
    static let ddBackground = DDPalette.background
    static let ddSecondaryBackground = DDPalette.card
    static let ddMessageListBackground = DDPalette.background
    static let ddMessageChatBackground = DDPalette.background
    static let ddMessagePinnedRow = DDPalette.card
    static let ddSeparator = DDPalette.separator
    /// 信息页左右分栏（联系人 | 聊天）之间的分割线，比普通分隔线更显眼
    static let ddMessageSplitDivider = DDPalette.separator
}
