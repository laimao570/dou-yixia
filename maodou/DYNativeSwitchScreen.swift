// 原生接口开关：设置页不再露出开关页，全部按验证结论固定（见 on）。
import SwiftUI

enum DYNativeSwitch: String {
    case chatUI, forward
    case imText, conversationSetting, markRead, deleteMessage, stranger, dmBanner
    case liveRoomID, loginCookie, postRead

    /// 读、置顶、已读、删消息一律按开处理（旧版本在开关页手动关过的也不再生效，存值留着不读）。
    /// 发文字例外，固定走网页聊天输入框：原生发送（imapi message/send，即便经网页 SDK 签名）
    /// 会被风控随机回 {"decision":"KICK"}，随后整份登录作废（私信、我的页一起掉），之前成功多次也不代表安全。
    /// 转发保持原生好友列表，但真正发送交给后台网页分享框（见 DYForwardWebModel.send）。
    var on: Bool {
        switch self {
        case .imText: false
        default: true
        }
    }
}
