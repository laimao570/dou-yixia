import Foundation

/// 推荐数据源（1.6.0，借鉴 MyDouyin v0.4.12「App 推荐」机制，未复制其代码）：
/// MyDouyin 的 App 推荐走抖音 App 端（aid=1128）推荐流，与网页推荐分开，
/// 网页版总是重复时换着刷。猫抖不新增板块，仍在「推荐」里换源：
/// 自动（默认）= 网页流重复/异常时切 App 源，App 源异常回网页；
/// 也可在设置手动选网页 / App。
/// 注意：App 源协议层（设备注册 + App 签名 + Protobuf 解码，MyDouyin 里是
/// opendy SDK 约 2400 行 Go）尚未移植验证，fetchAppFeed 目前诚实报错，
/// 自动模式下会回落网页流，不会把推荐刷空。协议层单独一轮移植+真机验证后再启用。
enum DDRecommendSource: String, CaseIterable, Identifiable {
    case auto, web, app
    var id: String { rawValue }
    static let key = "douyin_recommend_source_v1"
    var title: String {
        switch self {
        case .auto: return "自动"
        case .web: return "网页"
        case .app: return "App"
        }
    }
    var subtitle: String {
        switch self {
        case .auto: return "网页推荐重复或异常时自动换 App 推荐，App 异常回网页"
        case .web: return "只用网页版推荐流"
        case .app: return "优先 App 推荐流，异常回网页"
        }
    }
    static var current: DDRecommendSource {
        DDRecommendSource(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto
    }
}

enum DDRecommendSourceError: LocalizedError {
    case appFeedNotReady
    var errorDescription: String? { "App 推荐源协议层待接入，先用网页推荐" }
}

/// App 推荐源入口：协议层移植完成后在这里接真实请求
/// （POST /aweme/v2/feed/，pull_type 0 冷启动 / 1 刷新 / 2 续拉，
/// recent_gids/show_ids 保最近 50 条防重复，与 MyDouyin FeedSession 同口径）。
/// 返回条目仍走 DYFeedModel.allowedRecommendations + unseen，
/// 保证推荐不混关注、已看去重与网页源一致。
enum DDAppRecommendFeed {
    static func fetch(pullDown: Bool) async throws -> (items: [DYAweme], hasMore: Bool) {
        throw DDRecommendSourceError.appFeedNotReady
    }
}

/// 网页流健康度：一批回来大多是已看/已在列表的重复，或连续空批/报错，
/// 就判定网页流在重复，自动模式切 App 源。
struct DDWebFeedHealth {
    private(set) var badStreak = 0
    /// freshRatio = 本批真正新增 / 本批总数；total 为 0 记一次坏批
    mutating func record(total: Int, fresh: Int) -> Bool {
        if total == 0 || Double(fresh) / Double(max(total, 1)) < 0.25 {
            badStreak += 1
        } else {
            badStreak = 0
        }
        return badStreak >= 2
    }
    mutating func recordError() -> Bool {
        badStreak += 1
        return badStreak >= 2
    }
    mutating func reset() { badStreak = 0 }
}
