import SwiftUI

/// 消息行本地偏好（第十三轮追加，微信式左滑）：置顶 / 免打扰 / 不显示。
/// 按账号存在 DYMessageCache 快照里（key 带前缀区分通知行与会话行：
/// "notice:<id>" / "conv:<id>"）。pinned / muted 用可选值区分「没设过」
/// （跟服务端走）与「本地明确开关」（覆盖服务端显示值）。
struct DYRowPref: Codable, Equatable {
    var pinned: Bool?
    var muted: Bool?
    var hidden: Bool?
    var isEmpty: Bool { pinned == nil && muted == nil && hidden == nil }
}

/// 微信式左滑操作块配色（截图 47087886）：整高彩色块、白字、无图标。
/// 顺序左→右：置顶（蓝灰）/ 免打扰（橙）/ 不显示（灰橙）/ 删除（红）。
/// SwiftUI trailing swipeActions 先声明的在最右侧，声明时按 删除→不显示→免打扰→置顶 写。
enum DYWeChatSwipe {
    static let pin = Color(red: 0.36, green: 0.46, blue: 0.58)
    static let mute = Color(red: 0.98, green: 0.58, blue: 0.12)
    static let hide = Color(red: 0.62, green: 0.53, blue: 0.44)
    static let delete = Color(red: 0.95, green: 0.26, blue: 0.24)
}
