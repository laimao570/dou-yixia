import SwiftUI
import WebKit

/// Reads the currently available official controls rather than inventing a menu.
struct DYChatOptionsPopover: View {
    let web: WKWebView
    let conversationID: String
    var nativeChat: DYNativeChatModel? = nil
    var onLocate: ((String) -> Void)? = nil
    let onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var options: [DYChatOption] = []
    @State private var loading = true
    @State private var working: String?
    @State private var error: String?
    @State private var panel: Panel = .main
    @State private var confirmClear = false
    @State private var clearedNote = false
    private enum Panel { case main, search, background }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if panel != .main {
                    Button("返回", systemImage: "chevron.backward") { panel = .main }
                        .labelStyle(.iconOnly).frame(width: 36, height: 44)
                }
                Text(panel == .search ? "查找聊天内容" : panel == .background ? "聊天背景" : "聊天设置")
                    .font(.headline)
                Spacer()
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    .accessibilityIdentifier("douyin.messages.options.close")
            }
            .padding(.leading, 18).padding(.trailing, 8).padding(.top, 8)
            Divider().padding(.horizontal, 18).padding(.bottom, 6)
            if panel == .search {
                DYChatSearchPanel(messages: searchMessages) { key in
                    onLocate?(key); dismiss()
                }
            } else if panel == .background {
                DYChatBackgroundPicker(conversationID: conversationID)
            } else if loading {
                ProgressView().frame(maxWidth: .infinity).padding(24)
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(options) { option in
                            Button { Task { await perform(option) } } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: symbol(for: option.title))
                                        .font(.body).foregroundStyle(DDPalette.textSecondary).frame(width: 22)
                                    Text(option.title).multilineTextAlignment(.leading)
                                    Spacer(minLength: 16)
                                    if working == option.id {
                                        ProgressView()
                                    } else if let checked = option.checked {
                                        Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(checked ? theme.accent.color(for: scheme) : .secondary)
                                    } else {
                                        Image(systemName: "chevron.forward").font(.caption).foregroundStyle(DDPalette.textSecondary)
                                    }
                                }
                                .frame(minHeight: 48)
                                .padding(.horizontal, 18).padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(working != nil || option.disabled)
                            .accessibilityValue(option.checked.map { $0 ? "已开启" : "已关闭" } ?? "")
                        }
                        Divider().padding(.horizontal, 18).padding(.vertical, 4)
                        extraRow("查找聊天内容", "magnifyingglass", id: "douyin.messages.options.search") { panel = .search }
                        extraRow("聊天背景", "photo.on.rectangle.angled", id: "douyin.messages.options.background") { panel = .background }
                        extraRow("清空聊天记录", "trash", id: "douyin.messages.options.clear", destructive: true) { confirmClear = true }
                        if clearedNote {
                            Text("已清空本机聊天记录。服务端和对方的记录不受影响，新消息会正常显示。")
                                .font(.footnote).foregroundStyle(DDPalette.textSecondary).padding(.horizontal, 18).padding(.vertical, 6)
                        }
                        if let error {
                            Text(error).font(.footnote).foregroundStyle(DDPalette.textSecondary).padding(16)
                            Button("重试") { Task { await reload() } }.padding(.bottom, 16)
                        }
                    }
                }
                .frame(maxHeight: 400)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(idealWidth: 300, maxWidth: 320)
        .padding(.bottom, 8)
        .tint(theme.accent.color(for: scheme))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.messages.options")
        .task { await reload() }
        .confirmationDialog("清空聊天记录？", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("清空本机记录", role: .destructive) {
                if let nativeChat, nativeChat.conversationID == DYChatBackgroundStore.bareID(conversationID) {
                    nativeChat.clearLocalHistory()
                } else {
                    // 没打开原生聊天模型时也清本地缓存并记水位
                    let id = DYChatBackgroundStore.bareID(conversationID)
                    UserDefaults.standard.set(Int(Date().timeIntervalSince1970 * 1000),
                                              forKey: "dy_chat_cleared_v1_" + id)
                    DYNativeChatStore.save(id, [])
                }
                clearedNote = true
                onChange()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只清空这台设备上这个会话的记录，不可恢复。服务端没有提供清空接口，抖音官方和对方的记录不受影响；之后的新消息会正常显示。")
        }
    }

    private var searchMessages: [DYIMMessage] {
        if let nativeChat, nativeChat.conversationID == DYChatBackgroundStore.bareID(conversationID) {
            return nativeChat.messages
        }
        return DYNativeChatStore.load(DYChatBackgroundStore.bareID(conversationID))
    }

    private func extraRow(_ title: String, _ symbol: String, id: String,
                          destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.body)
                    .foregroundStyle(destructive ? Color.red : Color.secondary).frame(width: 22)
                Text(title).foregroundStyle(destructive ? Color.red : Color.primary)
                Spacer(minLength: 16)
                Image(systemName: "chevron.forward").font(.caption).foregroundStyle(DDPalette.textSecondary)
            }
            .frame(minHeight: 48)
            .padding(.horizontal, 18).padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func symbol(for title: String) -> String {
        if title.contains("免打扰") { return "bell.slash" }
        if title.contains("置顶") { return "pin" }
        if title.contains("举报") { return "flag" }
        if title.contains("退出") { return "rectangle.portrait.and.arrow.right" }
        return "ellipsis.circle"
    }

    private var nativeID: String? {
        guard DYNativeSwitch.conversationSetting.on, conversationID.hasPrefix("conversation:") else { return nil }
        return String(conversationID.dropFirst("conversation:".count))
    }

    private func reload() async {
        loading = true
        error = nil
        defer { loading = false }
        // 原生：置顶 / 免打扰直接读会话设置（不到 1 秒）；网页里其余选项随后补上
        if let id = nativeID {
            do {
                let c = try await DYNativeIM.shared.freshConversation(id)
                let native = [DYChatOption(id: "native:pin", title: "置顶聊天", checked: c.pinned, disabled: false),
                              DYChatOption(id: "native:mute", title: "消息免打扰", checked: c.muted, disabled: false)]
                options = native
                loading = false
                DYLiveModel.log("DDCHATOPT native pin=\(c.pinned) mute=\(c.muted)")
                if let rest = try? await DYChatWebBridge.options(web, id: conversationID) {
                    let skip = ["置顶", "免打扰"]
                    options = native + rest.filter { o in !skip.contains { o.title.contains($0) } }
                }
                return
            } catch {
                DYLiveModel.log("DDCHATOPT native fail \(error) fallback=web")
            }
        }
        do {
            options = try await DYChatWebBridge.options(web, id: conversationID)
            if options.isEmpty { error = "暂时无法读取聊天设置，请重试。" }
        } catch {
            self.error = "暂时无法读取聊天设置，请重试。"
        }
    }

    private func perform(_ option: DYChatOption) async {
        guard working == nil else { return }
        working = option.id
        defer { working = nil }
        do {
            if option.id.hasPrefix("native:"), let id = nativeID {
                let next = !(option.checked ?? false)
                try await DYNativeIM.shared.setConversationSetting(id, pin: option.id == "native:pin" ? next : nil,
                                                                   mute: option.id == "native:mute" ? next : nil)
                if let i = options.firstIndex(where: { $0.id == option.id }) {
                    options[i] = DYChatOption(id: option.id, title: option.title, checked: next, disabled: false)
                }
                onChange()
                return
            }
            try await DYChatWebBridge.performOption(option, web: web, id: conversationID)
            onChange()
            if option.checked == nil { dismiss() } else { await reload() }
        } catch {
            self.error = "操作未完成，请稍后重试。"
        }
    }
}
