import SwiftUI
import UIKit

/// 抖音表情包：displayName（"[微笑]"）→ UIImage。
/// 评论里出现 [微笑] 这种文本时，渲染成官方表情图，跟抖音一致。
@MainActor
final class DYEmojiStore: ObservableObject {
    static let shared = DYEmojiStore()
    @Published private(set) var images: [String: UIImage] = [:]
    /// 官方表情顺序（表情面板按这个排）
    @Published private(set) var names: [String] = []
    /// 表情图就绪代次：气泡行靠它判断要不要重画富文本（平时滚动/轮询不重画）
    @Published private(set) var generation = 0
    private var started = false
    private var richCache: [String: Text] = [:]

    func load(bridge: DouyinBridge) async {
        guard !started else { return }
        started = true
        let list = await bridge.emojiList()
        guard !list.isEmpty else { started = false; return }
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for e in list {
                guard let s = e.url, let u = URL(string: s) else { continue }
                group.addTask {
                    guard let (d, _) = try? await URLSession.shared.data(from: u),
                          let img = UIImage(data: d) else { return (e.displayName, nil) }
                    // 缩到正文行高大小（20pt）：Text 里内联图片不会自动缩放，原图直接塞会撑大整行
                    return (e.displayName, Self.scaled(img, toSide: 20))
                }
            }
            // 先收进本地表再一次发布：以前每到一张图就 @Published 一次，
            // 聊天页整列气泡跟着重画几十次，开表情面板/进聊天都卡一串
            var loaded: [String: UIImage] = [:]
            for await (name, img) in group {
                if let img { loaded[name] = img }
            }
            images = loaded
        }
        var nameSeen = Set<String>()
        names = list.map(\.displayName).filter { images[$0] != nil && nameSeen.insert($0).inserted }
        richCache.removeAll()
        generation += 1
    }

    /// 等比缩放到指定边长（pt），供 Text 内联使用
    nonisolated static func scaled(_ img: UIImage, toSide side: CGFloat) -> UIImage {
        let ratio = min(side / max(img.size.width, 1), side / max(img.size.height, 1))
        let size = CGSize(width: max(1, img.size.width * ratio), height: max(1, img.size.height * ratio))
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = UIScreen.main.scale
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            img.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// 把 "好[微笑]的" 拼成带表情图的 Text
    func rich(_ s: String) -> Text {
        // 绝大多数消息没有表情占位：直接返回，不逐字扫描拼接
        guard s.contains("[") else { return Text(s) }
        if let hit = richCache[s] { return hit }
        var out = Text("")
        var buf = ""
        var i = s.startIndex
        while i < s.endIndex {
            if s[i] == "[", let close = s[i...].firstIndex(of: "]"), s.distance(from: i, to: close) <= 14 {
                let name = String(s[i...close])
                if let img = images[name] {
                    if !buf.isEmpty { out = out + Text(buf); buf = "" }
                    out = out + Text(Image(uiImage: img)).baselineOffset(-2)
                    i = s.index(after: close)
                    continue
                }
            }
            buf.append(s[i])
            i = s.index(after: i)
        }
        if !buf.isEmpty { out = out + Text(buf) }
        // 同一条消息滚动回来反复重画：拼好的 Text 缓存复用（上限防涨）
        if richCache.count >= 300 { richCache.removeAll() }
        richCache[s] = out
        return out
    }
}
