import SwiftUI

/// 群信息页：群聊表头（群头像 + 群名胶囊）点进来。
/// 数据只用已有的原生 IM 接口：freshConversation 拿群名 / 群头像 / 首屏成员 /
/// 置顶 / 免打扰，成员昵称头像用 users() 批量补，并合并当前聊天已加载的
/// 发送者资料。拿不到就如实显示空态 / 说明，不编造群公告和成员总数
/// （participants 只是 first_page_participants，不保证是全量）。
struct DYGroupInfoScreen: View {
    let bridge: DouyinBridge
    let row: DYConversationRow
    @ObservedObject var nativeChat: DYNativeChatModel
    /// 成员头像点击进主页：交给父视图走现有 openProfile 守卫（sec 不合格安全无操作）
    let onProfile: (_ name: String, _ avatar: String?, _ sec: String?) -> Void
    /// 置顶 / 免打扰改成功后通知父视图刷新会话列表（同 DYChatOptionsPopover 的 onChange）
    let onOptionsChanged: () -> Void
    /// 退出群聊：父视图关掉本页后走官方网页菜单执行，结果由父视图提示
    let onQuitGroup: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private struct Member: Identifiable {
        let uid: UInt64
        let sec: String
        let name: String
        let avatar: String?
        let isSelf: Bool
        var id: String { String(uid) }
        /// 与 openProfile 同一口径：sec 去空白后 ≥20 字符才可点进主页
        var canOpenProfile: Bool {
            let clean = sec.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.count >= 20 && clean != "self"
        }
    }

    @State private var loading = true
    @State private var loadError: String?
    @State private var reloadToken = 0
    @State private var conversation: DYIMConversation?
    @State private var members: [Member] = []
    /// participants 是否拿到（拿到也只是首屏一页，不当作群成员总数）
    @State private var participantsKnown = false
    @State private var pinned: Bool
    @State private var muted: Bool
    /// 置顶 / 免打扰是否已从服务端读到真值；没读到之前开关禁用，不拿列表旧值冒充
    @State private var settingsLoaded = false
    @State private var updating: String?
    @State private var settingError: String?
    @State private var confirmQuit = false

    init(bridge: DouyinBridge, row: DYConversationRow, nativeChat: DYNativeChatModel,
         onProfile: @escaping (_ name: String, _ avatar: String?, _ sec: String?) -> Void,
         onOptionsChanged: @escaping () -> Void,
         onQuitGroup: @escaping () -> Void = {}) {
        self.bridge = bridge
        self.row = row
        _nativeChat = ObservedObject(wrappedValue: nativeChat)
        self.onProfile = onProfile
        self.onOptionsChanged = onOptionsChanged
        self.onQuitGroup = onQuitGroup
        _pinned = State(initialValue: row.isPinned ?? false)
        _muted = State(initialValue: row.muted ?? false)
    }

    /// 原生会话 id（row.id 去掉 "conversation:" 前缀）；非原生会话为 nil
    private var nativeID: String? {
        guard row.id.hasPrefix("conversation:") else { return nil }
        let id = String(row.id.dropFirst("conversation:".count))
        return id.isEmpty ? nil : id
    }

    private var groupName: String {
        if let name = conversation?.name, !name.isEmpty { return name }
        return row.name.isEmpty ? "群聊" : row.name
    }

    private var groupAvatar: String? {
        if let avatar = conversation?.avatar, !avatar.isEmpty { return avatar }
        return row.avatar
    }

    /// 群公告 / 简介：coreExt 里只有明确像公告 / 简介的键、且值是可读文本才显示；
    /// 没有就不显示这一区，绝不拿别的 ext 值凑。当前接口大概率不下发公告，
    /// 这一区通常不会出现（见汇报说明）。
    private var announcement: (title: String, text: String)? {
        guard let ext = conversation?.coreExt else { return nil }
        let keys = ext.keys.sorted()
        for key in keys {
            let lower = key.lowercased()
            let isIntro = lower.contains("intro") || lower.contains("description") || key.contains("简介")
            let isNotice = lower.contains("announcement") || lower.contains("notice")
                || lower.contains("bulletin") || key.contains("公告")
            guard isIntro || isNotice else { continue }
            // notice_count / notice_type 这类开关计数键不是公告正文
            guard !lower.contains("count"), !lower.contains("type"),
                  !lower.contains("enable"), !lower.contains("switch") else { continue }
            let value = (ext[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard value.count >= 4, !value.allSatisfy(\.isNumber),
                  !value.hasPrefix("http"), !value.hasPrefix("{"),
                  !value.hasPrefix("[") else { continue }
            return (isIntro ? "群简介" : "群公告", value)
        }
        return nil
    }

    private var settingsEditable: Bool {
        nativeID != nil && settingsLoaded && DYNativeSwitch.conversationSetting.on
    }

    private var settingsNote: String? {
        if nativeID == nil { return "这个会话不是原生会话，置顶和免打扰请从「更多」里设置。" }
        if !DYNativeSwitch.conversationSetting.on {
            return "原生置顶 / 免打扰未开启，请从「更多」里设置。"
        }
        if !settingsLoaded { return loading ? nil : "还没读到当前设置，加载成功后才能修改。" }
        return nil
    }

    var body: some View {
        DDNavStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let loadError {
                        errorBanner(loadError)
                    }
                    headerCard
                    if let announcement {
                        section(title: announcement.title) {
                            Text(announcement.text)
                                .font(.body)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        }
                    }
                    membersSection
                    settingsSection
                    quitSection
                }
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(DDPalette.background)
            .navigationTitle("群信息")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(DDPalette.textSecondary)
                    }
                    .accessibilityLabel("关闭")
                    .accessibilityIdentifier("douyin.messages.groupInfo.close")
                }
            }
            .tint(theme.accent.color(for: scheme))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("douyin.messages.groupInfo")
            .task(id: reloadToken) { await load() }
        }
    }

    // MARK: - 区块

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .foregroundStyle(DDPalette.textSecondary)
            Text(message).font(.footnote).foregroundStyle(DDPalette.textSecondary)
            Spacer(minLength: 8)
            Button("重试") { reloadToken += 1 }
                .font(.footnote.weight(.semibold))
                .accessibilityIdentifier("douyin.messages.groupInfo.retry")
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(DDPalette.card,
                    in: RoundedRectangle(cornerRadius: 12))
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            CachedAsyncImage(url: groupAvatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 144) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                ZStack {
                    Color.secondary.opacity(0.15)
                    Image(systemName: "person.2.fill")
                        .font(.title2).foregroundStyle(DDPalette.textSecondary)
                }
            }
            .frame(width: 72, height: 72)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(groupName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                Text(memberCountText)
                    .font(.subheadline).foregroundStyle(DDPalette.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .background(DDPalette.card,
                    in: RoundedRectangle(cornerRadius: 16))
    }

    private var memberCountText: String {
        if loading && members.isEmpty { return "正在加载成员…" }
        if members.isEmpty { return "群聊" }
        return "已加载 \(members.count) 位成员"
    }

    private func section<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(DDPalette.textSecondary)
                .padding(.leading, 4)
            content()
                .background(DDPalette.card,
                            in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var membersSection: some View {
        section(title: members.isEmpty ? "群成员" : "群成员（已加载 \(members.count) 位）") {
            VStack(alignment: .leading, spacing: 0) {
                if loading && members.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("正在加载成员…").font(.subheadline).foregroundStyle(DDPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                } else if members.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("暂时没拿到成员列表").font(.subheadline.weight(.medium))
                        Text("群成员资料还没同步到本机，回到聊天里多看几条消息后再打开试试。")
                            .font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)],
                              alignment: .leading, spacing: 16) {
                        ForEach(members) { member in
                            memberCell(member)
                        }
                    }
                    .padding(16)
                    if !participantsKnown {
                        Text("成员列表为已加载到的成员")
                            .font(.footnote).foregroundStyle(DDPalette.textSecondary)
                            .padding(.horizontal, 16).padding(.bottom, 14)
                    }
                }
            }
        }
    }

    private func memberCell(_ member: Member) -> some View {
        Button {
            guard member.canOpenProfile else { return }
            onProfile(member.name, member.avatar, member.sec)
        } label: {
            VStack(spacing: 6) {
                CachedAsyncImage(url: member.avatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 144) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    ZStack {
                        Color.secondary.opacity(0.15)
                        Image(systemName: "person.crop.circle.fill")
                            .font(.title).foregroundStyle(DDPalette.textSecondary)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(.circle)
                Text(member.name)
                    .font(.caption)
                    .foregroundStyle(DDPalette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!member.canOpenProfile)
        .accessibilityLabel(member.canOpenProfile ? "\(member.name)，查看主页" : member.name)
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            section(title: "聊天设置") {
                VStack(spacing: 0) {
                    settingRow(title: "消息免打扰", symbol: "bell.slash", pin: false)
                    Divider().padding(.leading, 56)
                    settingRow(title: "置顶聊天", symbol: "pin", pin: true)
                }
            }
            if let settingError {
                Text(settingError)
                    .font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    .padding(.leading, 4)
            } else if let settingsNote {
                Text(settingsNote)
                    .font(.footnote).foregroundStyle(DDPalette.textSecondary)
                    .padding(.leading, 4)
            }
        }
    }

    private func settingRow(title: String, symbol: String, pin: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(DDPalette.textSecondary)
                .frame(width: 28)
            Text(title).font(.body)
            Spacer(minLength: 12)
            if updating == (pin ? "pin" : "mute") {
                ProgressView()
            } else {
                Toggle(title, isOn: settingBinding(pin: pin))
                    .labelsHidden()
                    .tint(Color(uiColor: .systemGreen))
                    .disabled(!settingsEditable || updating != nil)
                    .accessibilityIdentifier(pin ? "douyin.messages.groupInfo.pin"
                                                 : "douyin.messages.groupInfo.mute")
            }
        }
        .frame(minHeight: 52)
        .padding(.horizontal, 16)
    }

    private var quitSection: some View {
        Button(role: .destructive) { confirmQuit = true } label: {
            Text("退出群聊")
                .font(.body.weight(.medium))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(DDPalette.card,
                            in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("douyin.messages.groupInfo.quit")
        .confirmationDialog("退出群聊？", isPresented: $confirmQuit, titleVisibility: .visible) {
            Button("退出群聊", role: .destructive) { onQuitGroup() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后将不再接收这个群的消息。")
        }
    }

    // MARK: - 数据

    @MainActor
    private func load() async {
        if conversation == nil && members.isEmpty { loading = true }
        loadError = nil
        defer { loading = false }

        var fresh: DYIMConversation?
        var freshFailed = false
        if let id = nativeID {
            do {
                fresh = try await DYNativeIM.shared.freshConversation(id)
            } catch {
                freshFailed = true
                DYLiveModel.log("DDGROUPINFO fresh fail \(error)")
            }
        }
        guard !Task.isCancelled else { return }
        if let fresh {
            conversation = fresh
            pinned = fresh.pinned
            muted = fresh.muted
            settingsLoaded = true
            participantsKnown = !fresh.participants.isEmpty
        }

        // 成员 = participants（首屏一页）+ 当前聊天已加载消息的发送者，uid 去重。
        // nativeChat 不是这个会话时绝不合并，免得把别的群的人串进来。
        var order: [UInt64] = []
        var secOf: [UInt64: String] = [:]
        func add(_ uid: UInt64, _ sec: String) {
            guard uid > 0 else { return }
            if secOf[uid] == nil {
                order.append(uid)
                secOf[uid] = sec
            } else if secOf[uid]?.isEmpty == true, !sec.isEmpty {
                secOf[uid] = sec
            }
        }
        // 重试时 fresh 失败也别把上次拿到的成员弄丢
        for participant in fresh?.participants ?? conversation?.participants ?? [] {
            add(participant.uid, participant.sec)
        }
        let chatMatches = nativeID != nil && nativeChat.conversationID == nativeID
        if chatMatches {
            for message in nativeChat.messages where !message.isSystem {
                add(message.sender, message.secSender)
            }
            for (uid, user) in nativeChat.users {
                add(UInt64(uid) ?? 0, user.sec)
            }
        }

        // 昵称头像：先用聊天里已加载的 + 本地缓存，缺的再批量补
        var profiles: [String: DYIMUser] = chatMatches ? nativeChat.users : [:]
        for uid in order where profiles[String(uid)] == nil {
            if let cached = DYNativeIM.shared.cachedUser(uid: uid) {
                profiles[String(uid)] = cached
            }
        }
        let people = order.map { (uid: $0, sec: secOf[$0] ?? "") }
        if !people.isEmpty {
            // 超大群只补前 300 位的资料，其余先用缓存 / 占位，不一次打爆接口
            let fetched = await DYNativeIM.shared.users(Array(people.prefix(300)), bridge: bridge)
            for (uid, user) in fetched { profiles[uid] = user }
        }
        guard !Task.isCancelled else { return }

        let me = DYNativeIM.shared.selfUID
        members = order.map { uid in
            let user = profiles[String(uid)]
            let candidates = [secOf[uid] ?? "", user?.sec ?? ""]
            let sec = candidates.first { $0.trimmingCharacters(in: .whitespacesAndNewlines).count >= 20 }
                ?? candidates.first { !$0.isEmpty } ?? ""
            let isSelf = me > 0 && uid == me
            let name: String
            if let userName = user?.name, !userName.isEmpty {
                name = userName
            } else {
                name = isSelf ? "我" : "群成员"
            }
            let avatar = user.flatMap { $0.avatar.isEmpty ? nil : $0.avatar }
            return Member(uid: uid, sec: sec, name: name, avatar: avatar, isSelf: isSelf)
        }
        if freshFailed {
            loadError = "群信息没加载完整，下面是已加载到的内容。"
        }
        DYLiveModel.log("DDGROUPINFO load participants=\(fresh?.participants.count ?? -1) members=\(members.count) settings=\(settingsLoaded ? 1 : 0) notice=\(announcement == nil ? 0 : 1)")
    }

    // MARK: - 置顶 / 免打扰

    private func settingBinding(pin: Bool) -> Binding<Bool> {
        Binding(
            get: { pin ? pinned : muted },
            set: { newValue in Task { await updateSetting(pin: pin, to: newValue) } }
        )
    }

    @MainActor
    private func updateSetting(pin: Bool, to newValue: Bool) async {
        guard let id = nativeID, settingsEditable, updating == nil else { return }
        let old = pin ? pinned : muted
        guard old != newValue else { return }
        updating = pin ? "pin" : "mute"
        settingError = nil
        if pin { pinned = newValue } else { muted = newValue }
        do {
            try await DYNativeIM.shared.setConversationSetting(
                id, pin: pin ? newValue : nil, mute: pin ? nil : newValue)
            onOptionsChanged()
        } catch {
            if pin { pinned = old } else { muted = old }
            settingError = "设置没保存成功，已恢复原状态，请稍后重试。"
            DYLiveModel.log("DDGROUPINFO setting fail pin=\(pin ? 1 : 0) \(error)")
        }
        updating = nil
    }
}
