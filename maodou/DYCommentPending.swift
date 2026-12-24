// 评论「先上屏」：点发送后先在列表里放一条本地评论，成功换成抖音回来的那条，失败就地显示重发。
// 参照官方抖音 41.2.0 的 fakeCommentID / isFakePost / CommentNewCellPostRetryView（仅静态符号证据）。
import Foundation

/// 发送结果确定不了（写请求可能已经到了抖音）：界面不能当失败让人直接重发，要先核对。
struct DYCommentUnconfirmed: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// 评论里 @ 的一个人：发送时要组 text_extra 实体（start/end/type:0/user_id/sec_uid），
/// 只发「@昵称」纯文本服务端不认、对方收不到提醒（官方同款四件套，缺一剥 @）。
struct DYCommentMention: Equatable {
    let name: String
    let uid: String
    let secUid: String

    /// 按最终正文里「@昵称」的实际位置（UTF-16 偏移，end 不含尾）组 text_extra JSON。
    /// 昵称已被用户删掉/改掉的跳过；uid 或 secUid 缺一个也跳过（带不全反而被剥）。
    static func textExtraJSON(text: String, mentions: [DYCommentMention]) -> String {
        guard !mentions.isEmpty else { return "[]" }
        let ns = text as NSString
        var searchFrom = 0
        var out: [[String: Any]] = []
        for m in mentions where !m.uid.isEmpty && !m.secUid.isEmpty && !m.name.isEmpty {
            let needle = "@" + m.name
            let r = ns.range(of: needle, options: [], range: NSRange(location: searchFrom, length: ns.length - searchFrom))
            guard r.location != NSNotFound else { continue }
            out.append(["start": r.location, "end": r.location + r.length, "type": 0,
                        "user_id": m.uid, "sec_uid": m.secUid])
            searchFrom = r.location + r.length
        }
        guard !out.isEmpty, let d = try? JSONSerialization.data(withJSONObject: out),
              let s = String(data: d, encoding: .utf8) else { return "[]" }
        return s
    }
}

/// 一条还没被抖音确认的本地评论
struct DYPendingSend {
    enum State: Equatable {
        case sending
        /// 明确没发出去（没就绪、被拒、图没传上），可以直接重发
        case failed(String)
        /// 结果不明，可能已经发出；重发前要先核对或二次确认
        case unknown(String)
    }
    static let prefix = "local-"
    static func isLocal(_ id: String) -> Bool { id.hasPrefix(prefix) }

    let text: String
    var imageDraft: DYCommentImageDraft?
    var uploaded: DYImageXUploadResult?
    /// 一级评论 cid（回复时）与被回复的楼中楼 cid
    let top: String?
    let replyTo: String?
    /// 「改一改」时把回复目标还给输入框
    let replyTarget: DYComment?
    let sentAt: Double
    /// 这条里 @ 的人（重发/改一改都要原样带回）
    var mentions: [DYCommentMention] = []
    var state: State = .sending
}

/// 评论草稿：按「作品 + 回复目标」存在本机，关掉评论区或 App 被杀也不丢。只存文字，3 天过期，最多 50 条。
enum DYCommentDraftStore {
    static let key = "douyin_comment_drafts_v1"
    static let maxAge: TimeInterval = 3 * 86_400
    static let capacity = 50
    struct Entry: Codable, Equatable { var text: String; var at: Date }

    static func id(_ aweme: String, top: String?, to: String?) -> String {
        [aweme, top ?? "0", to ?? "0"].joined(separator: ":")
    }

    static func load(_ id: String, now: Date = Date(), defaults: UserDefaults = .standard) -> String? {
        guard let e = read(defaults)[id], now.timeIntervalSince(e.at) <= maxAge,
              !e.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return e.text
    }

    static func save(_ id: String, text: String, now: Date = Date(), defaults: UserDefaults = .standard) {
        var all = read(defaults).filter { now.timeIntervalSince($0.value.at) <= maxAge }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { all[id] = nil }
        else { all[id] = Entry(text: text, at: now) }
        if all.count > capacity {
            for k in all.sorted(by: { $0.value.at < $1.value.at }).prefix(all.count - capacity).map(\.key) { all[k] = nil }
        }
        if let d = try? JSONEncoder().encode(all) { defaults.set(d, forKey: key) }
    }

    static func remove(_ id: String, defaults: UserDefaults = .standard) { save(id, text: "", defaults: defaults) }

    private static func read(_ defaults: UserDefaults) -> [String: Entry] {
        guard let d = defaults.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: d)) ?? [:]
    }
}
