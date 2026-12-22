import SwiftUI
import UIKit

struct DYConversationCell: View, Equatable {
    /// 行内容不变就不重绘：列表每 8 秒同步一轮，绝大多数行没变，
    /// equatable 让 SwiftUI 跳过这些行的 body（头像、文本布局都不重算），滑动和同步时更顺。
    /// theme/scheme 是环境值不参与比较，子视图各自读环境，切换深浅色仍会更新。
    static func == (lhs: DYConversationCell, rhs: DYConversationCell) -> Bool {
        lhs.row == rhs.row && lhs.compact == rhs.compact
            && lhs.relation == rhs.relation && lhs.followsMe == rhs.followsMe
    }
    let row: DYConversationRow
    /// 预览/角标文案在 init 预计算（去空白、数字缩写），body 只排版不做字符串处理，滚动不卡
    /// Telegram 三行结构：群聊预览「发送者: 内容」拆成发送者行 + 内容行；
    /// 单聊（或无冒号）只有内容一行。init 预拆，body 不做字符串处理。
    let senderLine: String?
    let contentLine: String
    let badgeText: String
    init(row: DYConversationRow, compact: Bool = false, relation: DYRelationLabel? = nil, followsMe: Bool = false) {
        self.row = row
        self.compact = compact
        self.relation = relation
        self.followsMe = followsMe
        let preview = row.preview.trimmingCharacters(in: .whitespacesAndNewlines)
        // 只拆群聊（kind==2）或类型未知但冒号前很短的预览，避免单聊内容里的冒号被误拆
        if let sep = preview.range(of: ": ") ?? preview.range(of: "："),
           row.kind == 2 || (row.kind == nil && preview.distance(from: preview.startIndex, to: sep.lowerBound) <= 16) {
            let sender = String(preview[..<sep.lowerBound]).trimmingCharacters(in: .whitespaces)
            let content = String(preview[sep.upperBound...]).trimmingCharacters(in: .whitespaces)
            self.senderLine = sender.isEmpty ? nil : sender
            self.contentLine = content.isEmpty ? preview : content
        } else {
            self.senderLine = nil
            self.contentLine = preview
        }
        self.badgeText = Self.abbreviateBadge(row.badge)
    }
    /// Telegram 式未读缩写：999 以内原样，千以上 3.3K；"99+" 等非纯数字保持原口径
    static func abbreviateBadge(_ badge: String) -> String {
        guard let n = Int(badge), n > 999 else { return badge }
        let k = Double(n) / 1000
        return k.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(k))K" : String(format: "%.1fK", k)
    }
    var compact = false
    /// 对方和我的关注关系（关注了你 / 相互关注），名字后面一枚小标签
    var relation: DYRelationLabel? = nil
    /// 对方关注了我：头像右下角一颗红底爱心
    var followsMe = false
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if compact {
                VStack(spacing: 6) {
                    avatar
                    HStack(spacing: 3) {
                        Text(row.name).font(.caption).lineLimit(1)
                        if row.isPinned == true { pinnedIcon }
                        if row.muted == true { mutedIcon }
                    }
                    if let streak = row.streak { DYStreakBadge(streak: streak) }
                }
                .frame(maxWidth: .infinity)
                .overlay(alignment: .topTrailing) { badge }
            } else {
                // 与之前/参考一致：56pt 圆头像；
                // 第一行粗体群名+免打扰图标、右侧时间；
                // 第二行发送者名（深色，群聊才有）；第三行内容灰色单行截断，
                // 未读胶囊右下与第三行同高。单聊无发送者行，共两行。
                HStack(alignment: .center, spacing: 10) {
                    avatar
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(row.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                            if row.isPinned == true { pinnedIcon }
                            if row.muted == true { mutedIcon }
                            if let relation { DYRelationTag(label: relation) }
                            if let streak = row.streak { DYStreakBadge(streak: streak) }
                            Spacer(minLength: 8)
                            Text(row.time).font(.system(size: 13)).foregroundStyle(DDPalette.textSecondary).lineLimit(1)
                        }
                        HStack(alignment: .center, spacing: 8) {
                            Text(senderLine.map { "\($0)：\(contentLine)" } ?? contentLine).font(.system(size: 14)).foregroundStyle(DDPalette.textSecondary)
                                .lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 0)
                            badge
                        }
                    }
                }
            }
        }
        .foregroundStyle(DDPalette.textPrimary)
        .padding(.horizontal, compact ? 8 : 14)
        .padding(.vertical, compact ? 12 : 10)
        .frame(maxWidth: .infinity)
        .frame(height: 76)
        .overlay(alignment: .bottom) {
            // ShapeStyle.separator 是 iOS 17+；UIColor.separator 是同一系统分隔色（跟随浅/深色），iOS 13+ 可用
            Rectangle().fill(Color(uiColor: .separator)).frame(height: 0.5)
                .padding(.leading, compact ? 8 : 80).padding(.trailing, compact ? 8 : 14)
        }
        .contentShape(Rectangle())
    }

    private var avatar: some View {
        // 头像显示 56pt（紧凑 48pt）：按 192px 下采样解码（@3x 足够清晰），
        // 不再把几百像素的原图整张解进内存，列表滑动时解码和内存都轻很多
        CachedAsyncImage(url: row.avatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 256) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Circle().fill(Color.primary.opacity(0.08))
                Image(systemName: "person.fill").font(.system(size: 24))
                    .foregroundStyle(DDPalette.textSecondary)
            }
        }
        .frame(width: compact ? 48 : 56, height: compact ? 48 : 56).clipShape(.circle)
        .overlay(alignment: .bottomTrailing) {
            if followsMe { DYFollowingHeart().offset(x: 3, y: 3) }
        }
        .accessibilityHidden(!followsMe)
    }

    /// 置顶标识：名字旁一枚蓝灰图钉（左滑置顶后一眼能看出，行同时排最前）
    private var pinnedIcon: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: 10))
            .foregroundStyle(DYWeChatSwipe.pin)
            .accessibilityLabel("已置顶")
    }

    /// 免打扰标记：名字旁一枚灰色 bell.slash，一眼能看出这个会话开了免打扰
    private var mutedIcon: some View {
        Image(systemName: "bell.slash.fill")
            .font(.system(size: 12))
            .foregroundStyle(DDPalette.textSecondary)
            .accessibilityLabel("消息免打扰")
    }

    @ContentBuilder private var badge: some View {
        if !row.badge.isEmpty {
            // 免打扰会话（含群）：未读数只用灰色角标，不用红色——开了免打扰就是不想被红点提醒，
            // 也不计入「消息」入口红点（见 unreadTotal / conversationUnread，同抖音官方）。
            // 非免打扰保持红色数字角标，有新消息一眼能看到。
            Text(badgeText).font(.system(size: 12, weight: .semibold)).monospacedDigit().foregroundStyle(DDPalette.onMedia)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(row.muted == true ? Color.secondary.opacity(0.55) : Color.red, in: .capsule)
                .accessibilityLabel(row.muted == true ? "免打扰，\(row.badge) 条未读" : "\(row.badge) 条未读")
        }
    }
}


/// 私信对方与我的关注关系。判定和抖音网页版关注按钮同一套（follow_status / follower_status）。
enum DYRelationLabel: Equatable {
    /// 对方关注了我，我没关注对方（网页按钮文案「回关」，官方 App 列表标签「粉丝」）
    case fan
    /// 互相关注（follow_status == 2，或我关注了对方且对方也关注了我）
    case mutual

    var text: String {
        switch self {
        case .fan: return "粉丝"  // 同官方 App 消息列表的灰色「粉丝」标签
        case .mutual: return "相互关注"
        }
    }

    /// follow：我→对方（0 未关注 / 1 已关注 / 2 互关 / 4 已请求）；follower：对方→我（>0 关注了我）
    static func from(follow: Int?, follower: Int?) -> DYRelationLabel? {
        if follow == 2 { return .mutual }
        guard let follower, follower > 0 else { return nil }
        return follow == 1 ? .mutual : .fan
    }
}

struct DYRelationTag: View {
    let label: DYRelationLabel
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let tint = label == .mutual ? theme.status.danger.color(for: scheme) : Color.secondary
        Text(label.text)
            .font(.caption2.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 5).padding(.vertical, 1.5)
            .background(RoundedRectangle(cornerRadius: 3).fill(tint.opacity(0.12)))
            .fixedSize()
            .accessibilityIdentifier("douyin.conversation.relation")
    }
}

/// 「关注了我」头像角标：红底白心 + 背景色描边
struct DYFollowingHeart: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 8, weight: .bold))
            .foregroundStyle(theme.media.onMedia.color(for: scheme))
            .frame(width: 16, height: 16)
            .background(Circle().fill(theme.status.danger.color(for: scheme)))
            .overlay(Circle().stroke(Color.ddBackground, lineWidth: 2))
            .accessibilityLabel("关注了你")
            .accessibilityIdentifier("douyin.conversation.followsMe")
    }
}
