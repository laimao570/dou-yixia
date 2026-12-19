import SwiftUI

struct DYChatHeader: View {
    let row: DYConversationRow
    var maximumWidth: CGFloat = 340
    let onProfile: (() -> Void)?
    /// 群聊表头点开的是群信息不是主页，标签要说实话
    var profileActionLabel = "好友主页"

    var body: some View {
        Group {
            if let onProfile {
                Button(action: onProfile) { label }.buttonStyle(.plain)
                    .accessibilityLabel("\(row.name)，\(profileActionLabel)")
            } else {
                label.accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: maximumWidth, alignment: .leading)
        // 标题可截断，不许把右侧「更多」挤窄（原来 fixedSize 横向定宽，长群名会顶满整行）
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("douyin.messages.chat.header")
    }

    private var label: some View {
        HStack(spacing: 8) {
            CachedAsyncImage(url: row.avatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 144) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Image(systemName: "person.crop.circle.fill").resizable().scaledToFit()
            }
            .frame(width: 36, height: 36).clipShape(.circle)
            .accessibilityHidden(true)
            Text(row.name).font(.headline).lineLimit(1).truncationMode(.tail)
            if let streak = row.streak { DYStreakBadge(streak: streak) }
        }
        .padding(.leading, 2).padding(.trailing, 8).padding(.vertical, 6)
        .contentShape(.capsule)
    }
}
