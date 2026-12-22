// 原生开关：陌生人会话列表与新私信横幅改走原生私信接口（只读）。
import Foundation
import UIKit

@MainActor
enum DYNativeStrangers {
    /// 陌生人会话 → 列表行（失败返回 nil，由调用方退回网页面板）
    static func rows() async -> [DYConversationRow]? {
        guard let bridge = DouyinBridge.primary else { return nil }
        let list: [DYIMStranger]
        do { list = try await DYNativeIM.shared.strangerConversations().items } catch {
            DYLiveModel.log("DDSTRANGER native fail \(error) fallback=web")
            return nil
        }
        let users = await DYNativeIM.shared.users(list.map { ($0.peerUID, $0.peerSec) }, bridge: bridge)
        return list.map { s in
            let u = users[String(s.peerUID)]
            let sec = s.last.map { Double($0.createdMS) / 1000 }
            var row = DYConversationRow(
                id: "conversation:" + s.id, name: u?.name ?? "抖音用户", avatar: u?.avatar,
                preview: s.last?.preview ?? "", time: sec.map(DYNativeConversationSync.timeLabel) ?? "",
                badge: s.unread > 0 ? (s.unread > 99 ? "99+" : String(s.unread)) : "",
                index: "0", stranger: true, kind: 1, sec: s.peerSec.isEmpty ? u?.sec : s.peerSec)
            row.observedAt = Date().timeIntervalSince1970
            row.lastMessageTime = sec
            row.lastMessageID = s.last.map(\.id)
            return row
        }.sorted(by: DYConversationRow.byTimeDesc)
    }
}

/// 新私信横幅（原生）：比对两次原生会话同步之间「别人发来的最后一条」有没有变新，变了就弹横幅。
/// 只看原生列表数据，不碰网页 DOM；节奏跟着会话同步走（列表页 8 秒、后台预热约 20 秒一轮），比网页监听慢。
/// 免打扰会话不弹横幅、不进红点（同抖音官方）；非免打扰的新消息才提醒。
@MainActor
enum DYNativeDMBanner {
    private static var seen: [String: UInt64] = [:]
    private static var scope = ""

    /// senders：会话行 id → 最后一条消息的发送者 uid（自己发的不弹）
    static func observe(_ rows: [DYConversationRow], senders: [String: UInt64], account: String) {
        guard DYNativeSwitch.dmBanner.on else { seen = [:]; return }
        let latest = Dictionary(rows.compactMap { r -> (String, UInt64)? in
            guard let id = r.lastMessageID, let n = UInt64(id), n > 0 else { return nil }
            return (r.id, n)
        }, uniquingKeysWith: { a, b in max(a, b) })
        defer { seen = latest; scope = account }
        // 第一轮只记基线；换账号也重新记
        guard scope == account, !seen.isEmpty else { return }
        let me = DYNativeIM.shared.selfUID
        let fresh = rows.filter { r in
            // 本地左滑免打扰/不显示同样不弹横幅（服务端同步失败时本地口径为准）
            let pref = DYMessageCache.shared.rowPref("conv:" + r.id)
            guard let n = latest[r.id], n > (seen[r.id] ?? 0), (pref.muted ?? r.muted) != true,
                  pref.hidden != true, !r.badge.isEmpty else { return false }
            return senders[r.id] != me
        }
        guard !fresh.isEmpty else { return }
        // 多条新消息合并成一个横幅：按时间从旧到新依次喂给横幅中心，
        // 它内部会 coalesce 成「有多条新的私信活动」，标题停在最新一条的发送者；
        // 最多喂 3 条，避免一轮同步几十条时反复刷新横幅。预览正文不进横幅（现有隐私设计，不改）。
        let ordered = fresh.sorted { ($0.lastMessageTime ?? 0) < ($1.lastMessageTime ?? 0) }
        var shown = false
        for row in ordered.suffix(3) {
            shown = DYDMBannerCenter.shared.noteIncoming(generation: DYMessageCache.shared.scopeGeneration,
                epoch: DYChatWebSession.shared.navigationEpoch, aliasOnly: false,
                kind: row.kind ?? 1, name: row.name, avatar: row.avatar ?? "") || shown
        }
        DYLiveModel.log("DDDM native-banner new=\(fresh.count) shown=\(shown)")
    }
}
