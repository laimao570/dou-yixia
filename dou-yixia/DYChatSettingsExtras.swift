import PhotosUI
import SwiftUI

/// 聊天背景（按会话保存，本机）：预设渐变/纯色或相册图片。官方三项之一，纯本地不上传。
@MainActor
final class DYChatBackgroundStore: ObservableObject {
    static let shared = DYChatBackgroundStore()
    @Published private(set) var revision = 0

    struct Preset: Identifiable {
        let id: String
        let name: String
        let colors: [Color]
    }
    static let presets: [Preset] = [
        .init(id: "mist", name: "雾蓝", colors: [Color(red: 0.85, green: 0.91, blue: 0.98), Color(red: 0.93, green: 0.89, blue: 0.98)]),
        .init(id: "peach", name: "蜜桃", colors: [Color(red: 0.99, green: 0.89, blue: 0.84), Color(red: 0.98, green: 0.85, blue: 0.90)]),
        .init(id: "mint", name: "薄荷", colors: [Color(red: 0.84, green: 0.96, blue: 0.90), Color(red: 0.88, green: 0.94, blue: 0.98)]),
        .init(id: "night", name: "深夜", colors: [Color(red: 0.10, green: 0.12, blue: 0.22), Color(red: 0.20, green: 0.14, blue: 0.30)]),
        .init(id: "paper", name: "米纸", colors: [Color(red: 0.97, green: 0.94, blue: 0.88)]),
        .init(id: "gray", name: "浅灰", colors: [Color(red: 0.93, green: 0.93, blue: 0.94)]),
    ]

    static func bareID(_ id: String) -> String {
        id.hasPrefix("conversation:") ? String(id.dropFirst("conversation:".count)) : id
    }
    private func key(_ id: String) -> String { "dy_chat_bg_v1_" + Self.bareID(id) }
    private func imageURL(_ id: String) -> URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("chat-bg", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let safe = Self.bareID(id).replacingOccurrences(of: "[^A-Za-z0-9_]", with: "_", options: .regularExpression)
        return dir.appendingPathComponent(safe + ".jpg")
    }

    func choice(_ id: String) -> String { UserDefaults.standard.string(forKey: key(id)) ?? "" }
    func preset(_ id: String) -> Preset? { Self.presets.first { $0.id == choice(id) } }
    func image(_ id: String) -> UIImage? {
        guard choice(id) == "image", let d = try? Data(contentsOf: imageURL(id)) else { return nil }
        return UIImage(data: d)
    }
    func setPreset(_ presetID: String, for id: String) {
        UserDefaults.standard.set(presetID, forKey: key(id)); revision += 1
    }
    func setImage(_ data: Data, for id: String) {
        // 落盘前压一档，避免原图几十 MB 占缓存
        let out = UIImage(data: data).flatMap { $0.jpegData(compressionQuality: 0.82) } ?? data
        try? out.write(to: imageURL(id), options: .atomic)
        UserDefaults.standard.set("image", forKey: key(id)); revision += 1
    }
    func reset(_ id: String) {
        UserDefaults.standard.removeObject(forKey: key(id))
        try? FileManager.default.removeItem(at: imageURL(id)); revision += 1
    }
}

/// 聊天页背景层：没设过就用默认聊天底色
struct DYChatBackgroundView: View {
    let conversationID: String
    @ObservedObject private var store = DYChatBackgroundStore.shared
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Group {
            if let img = store.image(conversationID) {
                Image(uiImage: img).resizable().scaledToFill()
                    .overlay(Color.black.opacity(0.04))
            } else if let p = store.preset(conversationID) {
                LinearGradient(colors: p.colors, startPoint: .top, endPoint: .bottom)
            } else {
                // 微信式默认底：浅灰 / 深灰；设过背景图或预设的会话照旧全屏铺图
                scheme == .dark ? Color(red: 0.07, green: 0.07, blue: 0.07)
                                : Color(red: 0.93, green: 0.93, blue: 0.93)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// 聊天设置里的「聊天背景」子面板
struct DYChatBackgroundPicker: View {
    let conversationID: String
    @ObservedObject private var store = DYChatBackgroundStore.shared
    @State private var picked: PhotosPickerItem?
    private let cols = [GridItem(.adaptive(minimum: 64), spacing: 10)]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(DYChatBackgroundStore.presets) { p in
                    Button { store.setPreset(p.id, for: conversationID) } label: {
                        VStack(spacing: 5) {
                            LinearGradient(colors: p.colors, startPoint: .top, endPoint: .bottom)
                                .frame(height: 52).clipShape(.rect(cornerRadius: 10))
                                .overlay {
                                    if store.choice(conversationID) == p.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DDPalette.onMedia)
                                            .shadow(radius: 3)
                                    }
                                }
                            Text(p.name).font(.caption)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("背景 \(p.name)")
                }
            }
            PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) {
                Label("从相册选择", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("douyin.messages.options.background.photo")
            Button("恢复默认背景", role: .destructive) { store.reset(conversationID) }
                .frame(maxWidth: .infinity, minHeight: 40)
            Text("只保存在本机这个会话里，不上传。").font(.footnote).foregroundStyle(DDPalette.textSecondary)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            Task {
                if let d = try? await item.loadTransferable(type: Data.self) {
                    store.setImage(d, for: conversationID)
                }
                picked = nil
            }
        }
    }
}

/// 聊天设置里的「查找聊天内容」子面板：本会话已加载消息内搜关键词，点结果定位高亮
struct DYChatSearchPanel: View {
    let messages: [DYIMMessage]
    var onLocate: (String) -> Void
    @State private var query = ""
    private var results: [DYIMMessage] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return Array(messages.filter { m in
            switch m.body {
            case .text(let t): return t.localizedCaseInsensitiveContains(q)
            case .video(_, _, let title, let author, _, _):
                return title.localizedCaseInsensitiveContains(q) || author.localizedCaseInsensitiveContains(q)
            case .system(let t): return t.localizedCaseInsensitiveContains(q)
            default: return false
            }
        }.reversed())
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(DDPalette.textSecondary)
                TextField("搜索聊天内容", text: $query)
                    .textFieldStyle(.plain).autocorrectionDisabled()
                    .accessibilityIdentifier("douyin.messages.options.search.field")
                if !query.isEmpty {
                    Button("清除", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly).foregroundStyle(DDPalette.textSecondary)
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 40)
            .background(DDPalette.card, in: .capsule)
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("在已加载的 \(messages.count) 条消息里查找，往上翻可加载更早的。")
                    .font(.footnote).foregroundStyle(DDPalette.textSecondary)
            } else if results.isEmpty {
                Text("没找到包含「\(query)」的消息").font(.footnote).foregroundStyle(DDPalette.textSecondary)
            } else {
                Text("\(results.count) 条结果").font(.footnote).foregroundStyle(DDPalette.textSecondary)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(results, id: \.rowKey) { m in
                            Button { onLocate(m.rowKey) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(m.preview).lineLimit(2).multilineTextAlignment(.leading)
                                    Text(DYNativeChatView.timeLabel(m.createdMS))
                                        .font(.caption2).foregroundStyle(DDPalette.textSecondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8).contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 260)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
    }
}
