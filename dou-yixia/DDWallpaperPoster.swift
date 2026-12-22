import Foundation

/// Netflix 顶部海报壁纸（洋洋 2026-12-22）：壁纸装在旁边仓库
/// laimao570/dou-yixia-wallpapers，App 优先读其 manifest.json
/// 索引（3000 张高清美女横屏原图，16:9/16:10/21:9、至少
/// 2560×1440，质量优先）；仓库未上线/索引为空时回退 Wallhaven
/// 公开 API 同条件池（SFW 收藏榜，原图 path 优先，不用缩略图）。
/// 以本地日期为种子每日确定性抽 40 张，当天固定、跨天换新；
/// 断网用上次缓存。
struct DDWallpaper: Identifiable, Codable, Equatable {
    let id: String
    let imageURL: String
}

enum DDWallpaperPoster {
    // v3：美女池 3000 换池后换缓存键，否则当天仍读旧池当日缓存、海报看似没换
    private static let cacheKey = "douyixia_wallpaper_daily_v3"

    private struct Cache: Codable {
        let day: String
        let items: [DDWallpaper]
    }

    private struct Manifest: Decodable { let items: [DDWallpaper] }

    private struct Response: Decodable {
        struct Item: Decodable {
            struct Thumbs: Decodable { let large: String? }
            let id: String
            let thumbs: Thumbs?
            let path: String?
        }
        struct Meta: Decodable {
            let lastPage: Int
            enum CodingKeys: String, CodingKey { case lastPage = "last_page" }
        }
        let data: [Item]
        let meta: Meta?
    }

    /// SplitMix64：日期种子确定性随机，同一天每次打开同一组。
    private struct SeededRNG: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }
    }

    private static func dayKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd"
        return f.string(from: date)
    }

    private static func cached() -> Cache? {
        guard let data = UserDefaults.standard.data(forKey: cacheKey) else { return nil }
        return try? JSONDecoder().decode(Cache.self, from: data)
    }

    private static func fetchPage(_ page: Int) async -> Response? {
        var c = URLComponents(string: "https://wallhaven.cc/api/v1/search")
        c?.queryItems = [
            URLQueryItem(name: "categories", value: "001"),
            URLQueryItem(name: "q", value: "+women -schoolgirl -\"school uniform\" -lolita -bikini -swimsuit -lingerie -underwear -panties -cleavage -nude -naked -erotic -couple -couples -miniskirt -thighs -stockings -feet -cosplay -maid"),
            URLQueryItem(name: "purity", value: "100"),
            URLQueryItem(name: "ratios", value: "16x9,16x10,21x9"),
            URLQueryItem(name: "atleast", value: "2560x1440"),
            URLQueryItem(name: "sorting", value: "favorites"),
            URLQueryItem(name: "page", value: String(page)),
        ]
        guard let url = c?.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return try? JSONDecoder().decode(Response.self, from: data)
    }

    /// 当日 40 张：缓存命中直接回；否则按日期种子从全池页数里
    /// 抽 2 页（48 张）洗牌取 40。失败回上次缓存，没有就空，
    /// 海报区深色垫底，不拿别的图凑。
    static func dailyWallpapers(now: Date = Date()) async -> [DDWallpaper] {
        let day = dayKey(now)
        if let hit = cached(), hit.day == day, !hit.items.isEmpty {
            return hit.items
        }
        guard let seed = UInt64(day) else { return cached()?.items ?? [] }
        var rng = SeededRNG(state: seed)
        // 优先旁边壁纸仓库索引：全池按日期种子洗牌取 40
        if let manifestURL = URL(string: "https://raw.githubusercontent.com/laimao570/dou-yixia-wallpapers/main/manifest.json"),
           let (data, resp) = try? await URLSession.shared.data(from: manifestURL),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let manifest = try? JSONDecoder().decode(Manifest.self, from: data),
           manifest.items.count >= 40 {
            var pool = manifest.items
            pool.shuffle(using: &rng)
            let items = Array(pool.prefix(40))
            if let encoded = try? JSONEncoder().encode(Cache(day: day, items: items)) {
                UserDefaults.standard.set(encoded, forKey: cacheKey)
            }
            return items
        }
        // 先探总页数（池子大小会变，不写死 504）
        guard let first = await fetchPage(1), let lastPage = first.meta?.lastPage,
              lastPage > 1 else { return cached()?.items ?? [] }
        var pages = Set<Int>()
        while pages.count < 2 {
            pages.insert(Int(rng.next() % UInt64(lastPage)) + 1)
        }
        var pool: [DDWallpaper] = []
        var seen = Set<String>()
        await withTaskGroup(of: Response?.self) { group in
            for p in pages { group.addTask { await fetchPage(p) } }
            for await resp in group {
                for item in resp?.data ?? [] {
                    guard let url = item.path ?? item.thumbs?.large,
                          seen.insert(item.id).inserted else { continue }
                    pool.append(DDWallpaper(id: item.id, imageURL: url))
                }
            }
        }
        guard !pool.isEmpty else { return cached()?.items ?? [] }
        pool.shuffle(using: &rng)
        let items = Array(pool.prefix(40))
        if let data = try? JSONEncoder().encode(Cache(day: day, items: items)) {
            UserDefaults.standard.set(data, forKey: cacheKey)
        }
        return items
    }
}
