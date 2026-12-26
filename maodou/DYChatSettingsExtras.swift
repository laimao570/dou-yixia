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

    /// 背景图内存缓存（count+cost 双上限）：body 只读这里，不再每次重绘同步读盘+解码
    private let imageCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 4
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()
    private func cacheCost(_ img: UIImage) -> Int {
        Int(img.size.width * img.size.height * img.scale * img.scale * 4)
    }

    func choice(_ id: String) -> String { UserDefaults.standard.string(forKey: key(id)) ?? "" }
    func preset(_ id: String) -> Preset? { Self.presets.first { $0.id == choice(id) } }
    /// 只查内存（body 安全，零 IO）
    func cachedImage(_ id: String) -> UIImage? {
        guard choice(id) == "image" else { return nil }
        return imageCache.object(forKey: Self.bareID(id) as NSString)
    }
    /// 异步读盘+后台预解码，结果进缓存；body 里用 .task 调这个，不要同步读
    func loadImage(_ id: String) async -> UIImage? {
        if let hit = cachedImage(id) { return hit }
        guard choice(id) == "image" else { return nil }
        let url = imageURL(id)
        let img = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let d = try? Data(contentsOf: url) else { return nil }
            return UIImage(data: d)?.preparingForDisplay()
        }.value
        // 读盘期间用户可能已换/删背景：回来再核对一次，别把旧图塞回缓存
        if let img, choice(id) == "image" {
            imageCache.setObject(img, forKey: Self.bareID(id) as NSString, cost: cacheCost(img))
        }
        return img
    }
    func setPreset(_ presetID: String, for id: String) {
        imageCache.removeObject(forKey: Self.bareID(id) as NSString)
        UserDefaults.standard.set(presetID, forKey: key(id)); revision += 1
    }
    func setImage(_ data: Data, for id: String) {
        // 落盘前压一档，避免原图几十 MB 占缓存
        let decoded = UIImage(data: data)
        let out = decoded.flatMap { $0.jpegData(compressionQuality: 0.82) } ?? data
        try? out.write(to: imageURL(id), options: .atomic)
        if let decoded {
            imageCache.setObject(decoded, forKey: Self.bareID(id) as NSString, cost: cacheCost(decoded))
        } else {
            imageCache.removeObject(forKey: Self.bareID(id) as NSString)
        }
        UserDefaults.standard.set("image", forKey: key(id)); revision += 1
    }
    func reset(_ id: String) {
        imageCache.removeObject(forKey: Self.bareID(id) as NSString)
        UserDefaults.standard.removeObject(forKey: key(id))
        try? FileManager.default.removeItem(at: imageURL(id)); revision += 1
    }
}

/// 聊天页背景层：没设过就用默认聊天底色
struct DYChatBackgroundView: View {
    let conversationID: String
    @ObservedObject private var store = DYChatBackgroundStore.shared
    @Environment(\.colorScheme) private var scheme
    /// 异步加载好的背景图 + 它属于哪个会话/版本（切会话时旧图不闪现）
    @State private var loaded: UIImage?
    @State private var loadedKey = ""
    private var loadKey: String { "\(conversationID)|\(store.revision)" }
    var body: some View {
        Group {
            if let img = loadedKey == loadKey ? loaded : store.cachedImage(conversationID) {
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
        .task(id: loadKey) {
            let key = loadKey
            let img = await store.loadImage(conversationID)
            guard !Task.isCancelled else { return }
            loaded = img; loadedKey = key
        }
    }
}

/// 聊天设置里的「聊天背景」子面板
struct DYChatBackgroundPicker: View {
    let conversationID: String
    @ObservedObject private var store = DYChatBackgroundStore.shared
    private let cols = [GridItem(.adaptive(minimum: 64), spacing: 10)]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(DYChatBackgroundStore.presets) { p in
                    Button { store.setPreset(p.id, for: conversationID) } label: {
                        VStack(spacing: 5) {
                            LinearGradient(colors: p.colors, startPoint: .top, endPoint: .bottom)
                                .frame(height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay {
                                    if store.choice(conversationID) == p.id {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(DDPalette.onMedia)
                                            .shadow(radius: 3)
                                    }
                                }
                            Text(p.name).font(.caption).lineLimit(1).truncationMode(.tail)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("背景 \(p.name)")
                }
            }
            DDPhotoPicker(onPick: { raw in
                if let raw { store.setImage(raw, for: conversationID) }
            }) {
                Label("从相册选择", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .accessibilityIdentifier("douyin.messages.options.background.photo")
            Button("恢复默认背景", role: .destructive) { store.reset(conversationID) }
                .frame(maxWidth: .infinity, minHeight: 40)
            Text("只保存在本机这个会话里，不上传。").font(.footnote).foregroundStyle(DDPalette.textSecondary)
        }
        .padding(.horizontal, 18).padding(.vertical, 10)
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
            case .card(let title, let subtitle, _, _):
                return title.localizedCaseInsensitiveContains(q) || subtitle.localizedCaseInsensitiveContains(q)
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
                                .padding(.vertical, 8).contentShape(Rectangle())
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
