import Foundation

/// 智能推荐重排层：数据源仍是抖音原生推荐流接口（那本身就是抖音算法的结果），
/// 本地只做一层 YouTube 式兴趣信号重排——按观看完成度、点赞、收藏、关注、
/// 搜索/点击、快滑跳过等信号维护轻量兴趣画像，对新到的一批候选重新排序。
/// 不声称接入抖音/YouTube 官方专有算法。设置可关，关掉即纯抖音原生顺序。
final class DDRecommendRanker: @unchecked Sendable {
    static let shared = DDRecommendRanker()
    static let enabledKey = "douyin_smart_recommend_v1"
    private static let profileKey = "douyin_interest_profile_v1"
    /// 画像权重半衰期：7 天，旧兴趣自然淡出
    private static let halfLife: TimeInterval = 7 * 86400

    private let lock = NSLock()
    private var authorWeights: [String: Double] = [:]
    private var topicWeights: [String: Double] = [:]
    private var updatedAt: TimeInterval = 0
    private let defaults: UserDefaults

    private struct Profile: Codable {
        var authors: [String: Double]
        var topics: [String: Double]
        var updatedAt: TimeInterval
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.profileKey),
           let p = try? JSONDecoder().decode(Profile.self, from: data) {
            authorWeights = p.authors
            topicWeights = p.topics
            updatedAt = p.updatedAt
        }
    }

    var enabled: Bool { defaults.object(forKey: Self.enabledKey) as? Bool ?? true }
    var hasProfile: Bool {
        lock.lock(); defer { lock.unlock() }
        return !authorWeights.isEmpty || !topicWeights.isEmpty
    }

    func resetProfile() {
        lock.lock()
        authorWeights = [:]; topicWeights = [:]; updatedAt = 0
        lock.unlock()
        defaults.removeObject(forKey: Self.profileKey)
        DYLiveModel.log("DDRANK profile reset")
    }

    /// 画像落盘合并：连滑时只在停下 3 秒后写一次，编码+写盘在后台队列，不占滑动帧。
    /// 内存里的权重即时生效（重排读内存），落盘晚几秒不影响功能；退出时系统回收进程
    /// 最多丢最近几秒的信号，可接受。
    private var saveScheduled = false
    private func scheduleSave() {
        lock.lock()
        guard !saveScheduled else { lock.unlock(); return }
        saveScheduled = true
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            self.saveScheduled = false
            let profile = Profile(authors: self.authorWeights, topics: self.topicWeights, updatedAt: self.updatedAt)
            self.lock.unlock()
            if let data = try? JSONEncoder().encode(profile) {
                self.defaults.set(data, forKey: Self.profileKey)
            }
        }
    }

    // MARK: - 信号记录

    static func authorKey(_ a: DYAweme) -> String {
        a.author.secUid ?? a.author.uid ?? a.author.name
    }

    static func topics(_ a: DYAweme) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for t in a.hashtagNames ?? [] {
            let s = t.trimmingCharacters(in: .whitespaces).lowercased()
            if !s.isEmpty, seen.insert(s).inserted { out.append(s) }
        }
        // desc 里的 #话题 兜底（接口没给 hashtagNames 时）
        for part in a.desc.split(separator: "#").dropFirst() {
            let s = part.prefix { !$0.isWhitespace }.lowercased()
            if s.count >= 2, s.count <= 20, seen.insert(s).inserted { out.append(s) }
            if out.count >= 8 { break }
        }
        return Array(out.prefix(8))
    }

    private func applyDecayLocked(now: TimeInterval) {
        // 第十九轮追加：半衰期 7 天，衰减不用每滑一次全表 mapValues（两张表各至多 300 项，
        // 每滑在主线程全量重算+排序+JSON 编码写盘，是上滑顿挫来源之一）。1 小时内只衰减一次。
        guard updatedAt > 0, now > updatedAt else { updatedAt = now; return }
        guard now - updatedAt > 3600 else { return }
        let factor = pow(0.5, (now - updatedAt) / Self.halfLife)
        if factor < 0.999 {
            authorWeights = authorWeights.mapValues { $0 * factor }
            topicWeights = topicWeights.mapValues { $0 * factor }
        }
        updatedAt = now
    }

    private func bump(author: String?, topics: [String], authorDelta: Double, topicDelta: Double) {
        guard enabled else { return }
        lock.lock()
        applyDecayLocked(now: Date().timeIntervalSince1970)
        if let author, authorDelta != 0 {
            authorWeights[author] = min(4, max(-4, (authorWeights[author] ?? 0) + authorDelta))
        }
        if topicDelta != 0 {
            for t in topics {
                topicWeights[t] = min(4, max(-4, (topicWeights[t] ?? 0) + topicDelta))
            }
        }
        // 剪枝只在超上限时做：每滑全表 filter+sorted 是纯浪费（表平时远小于上限）
        if authorWeights.count > 360 {
            authorWeights = Dictionary(uniqueKeysWithValues: authorWeights.filter { abs($0.value) >= 0.05 }
                .sorted { abs($0.value) > abs($1.value) }.prefix(300).map { ($0.key, $0.value) })
        }
        if topicWeights.count > 360 {
            topicWeights = Dictionary(uniqueKeysWithValues: topicWeights.filter { abs($0.value) >= 0.05 }
                .sorted { abs($0.value) > abs($1.value) }.prefix(300).map { ($0.key, $0.value) })
        }
        lock.unlock()
        scheduleSave()
    }

    /// 观看信号：完播强正、看过半正、快滑跳过负（YouTube 式完成度信号）
    func recordWatch(_ item: DYAweme, ratio: Double, seconds: Double) {
        guard item.live == nil, ratio.isFinite else { return }
        let topics = Self.topics(item)
        if ratio >= 0.95 {
            bump(author: Self.authorKey(item), topics: topics, authorDelta: 1.2, topicDelta: 0.8)
        } else if ratio >= 0.5 {
            bump(author: Self.authorKey(item), topics: topics, authorDelta: 0.5, topicDelta: 0.35)
        } else if ratio < 0.1, seconds < 3 {
            bump(author: Self.authorKey(item), topics: topics, authorDelta: -0.6, topicDelta: -0.4)
        }
    }

    func recordLike(_ item: DYAweme, liked: Bool) {
        let d = liked ? 1.0 : -1.0
        bump(author: Self.authorKey(item), topics: Self.topics(item), authorDelta: 2.0 * d, topicDelta: 1.2 * d)
    }

    func recordCollect(_ item: DYAweme, collected: Bool) {
        let d = collected ? 1.0 : -1.0
        bump(author: Self.authorKey(item), topics: Self.topics(item), authorDelta: 2.5 * d, topicDelta: 1.5 * d)
    }

    func recordFollow(_ item: DYAweme) {
        bump(author: Self.authorKey(item), topics: Self.topics(item), authorDelta: 3.0, topicDelta: 0.5)
    }

    /// 卡片主页点开一条：点击即兴趣（弱于完播）
    func recordClick(_ item: DYAweme) {
        bump(author: Self.authorKey(item), topics: Self.topics(item), authorDelta: 0.4, topicDelta: 0.3)
    }

    /// 搜索词当话题信号
    func recordSearch(_ keyword: String) {
        let s = keyword.trimmingCharacters(in: .whitespaces).lowercased()
        guard s.count >= 2 else { return }
        bump(author: nil, topics: [s], authorDelta: 0, topicDelta: 1.0)
    }

    // MARK: - 重排

    /// 对新到的一批候选重排。只动这一批，不碰已排进列表/正在播的，避免跳动。
    /// 冷启动（无画像）或开关关：原样返回，纯抖音原生顺序。
    func rerank(_ fresh: [DYAweme], recent: [DYAweme]) -> [DYAweme] {
        guard enabled, fresh.count > 1 else { return fresh }
        lock.lock()
        applyDecayLocked(now: Date().timeIntervalSince1970)
        let authors = authorWeights, topicsW = topicWeights
        lock.unlock()
        guard !authors.isEmpty || !topicsW.isEmpty else { return fresh }

        let now = Date().timeIntervalSince1970
        struct Scored { let item: DYAweme; let base: Double; let why: String }
        let scored: [Scored] = fresh.enumerated().map { idx, a in
            // 抖音原生顺序本身是强信号：靠前加分，本地重排只做修正不推翻
            let native = (1 - Double(idx) / Double(fresh.count)) * 1.0
            let aw = min(3, max(-3, authors[Self.authorKey(a)] ?? 0)) * 0.9
            let ts = Self.topics(a)
            let tw = ts.isEmpty ? 0 : min(3, max(-3, ts.reduce(0) { $0 + (topicsW[$1] ?? 0) } / Double(ts.count))) * 0.7
            let followed = (a.author.follow ?? 0) > 0 ? 0.8 : 0
            let heat = min(1, log10(Double(max(0, a.stats.digg)) + 1) / 6) * 0.5
            var freshBonus = 0.0
            if let p = a.publishedAt, p > 0 {
                let age = now - p
                freshBonus = age < 86400 ? 0.4 : age < 3 * 86400 ? 0.25 : age < 7 * 86400 ? 0.1 : age > 30 * 86400 ? -0.1 : 0
            }
            let seenPenalty = (a.userDigged == 1 || a.isCollect == 1) ? -0.5 : 0
            let total = native + aw + tw + followed + heat + freshBonus + seenPenalty
            let why = "native=\(String(format: "%.2f", native)) author=\(String(format: "%.2f", aw)) topic=\(String(format: "%.2f", tw)) follow=\(followed) heat=\(String(format: "%.2f", heat)) fresh=\(freshBonus)"
            return Scored(item: a, base: total, why: why)
        }

        // 多样性贪心：同作者/同话题连着出现扣分，参考最近已排的几条
        var picked: [Scored] = []
        var rest = scored
        var authorCount: [String: Int] = [:]
        var topicCount: [String: Int] = [:]
        for a in recent.suffix(10) {
            authorCount[Self.authorKey(a), default: 0] += 1
            for t in Self.topics(a) { topicCount[t, default: 0] += 1 }
        }
        while !rest.isEmpty {
            var best = 0
            var bestScore = -Double.infinity
            for (i, s) in rest.enumerated() {
                let dupA = Double(authorCount[Self.authorKey(s.item)] ?? 0) * 0.8
                let dupT = Double(Self.topics(s.item).reduce(0) { $0 + (topicCount[$1] ?? 0) }) * 0.15
                let adj = s.base - dupA - dupT
                if adj > bestScore { bestScore = adj; best = i }
            }
            let s = rest.remove(at: best)
            picked.append(s)
            authorCount[Self.authorKey(s.item), default: 0] += 1
            for t in Self.topics(s.item) { topicCount[t, default: 0] += 1 }
        }

        let moved = zip(fresh, picked).filter { $0.id != $1.item.id }.count
        let top = picked.prefix(5).map { "\($0.item.id.suffix(6)):\(String(format: "%.2f", $0.base))[\($0.why)]" }.joined(separator: " ")
        DYLiveModel.log("DDRANK batch=\(fresh.count) moved=\(moved) profileA=\(authors.count) profileT=\(topicsW.count) top=\(top)")
        return picked.map(\.item)
    }
}
