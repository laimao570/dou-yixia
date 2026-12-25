// App 推荐协议层（1.6.2）：借鉴 margbug01/MyDouyin「App 推荐」机制
// （其 opendy SDK，Apache-2.0，致谢见 README），Swift 原生重写，未复制其代码。
//
// 链路：匿名设备注册（log.snssdk.com/service/2/device_register/，tt 加密信封）
// → App 签名（X-Gorgon 0404 / X-Khronos / X-Ladon / X-Argus 551 + SM3 / X-SS-STUB）
// → POST api3-normal-c.amemv.com/aweme/v2/feed/（aid=1128，Protobuf 响应）
// → FeedSession（pull_type 0 冷启动 / 1 刷新 / 2 续拉，recent_gids/show_ids
//   保最近 50 条防重复，last_req_id/cursor 续拉）→ 映射 DYAweme，
//   回到 DYFeedModel 同一套 allowedRecommendations + unseen 过滤。
//
// 诚实标注（真机验证前都不算数）：
// - 登录 cookie（sessionid/sid_tt 等）会随请求带上，理论上按账号个性化，
//   但 MyDouyin 只实测过匿名会话，登录个性化未验证；
// - 抖音若对 App 源要求验证（2154/10000），这里没有验证页，只能稍后重试，
//   自动模式回落网页推荐，不刷空列表；
// - App 源清晰度档多为 H.265（含 ByteVC1），iPhone 可硬解，个别档名 _2
//   （ByteVC2）解不了，选档时已排除；直播卡拿不到 HLS/FLV 地址的直接丢弃；
// - 设备档案只存本机 UserDefaults，不上传任何第三方。
import Foundation
import CryptoKit
import CommonCrypto
#if canImport(Compression)
import Compression
#endif

// MARK: - 错误

enum DDAppFeedError: LocalizedError {
    case transport(String)
    case http(Int)
    case api(code: Int32, msg: String)
    case empty
    case malformed
    case registerFailed(String)

    var errorDescription: String? {
        switch self {
        case .transport:
            return "连不上抖音的 App 推荐，请检查网络后重试"
        case .http(let s) where s == 429:
            return "抖音暂时限制了 App 推荐，请稍后再试，或先看「推荐」"
        case .api(let code, _) where code == 2154 || code == 10000 || code == 2153:
            return "抖音暂时限制了 App 推荐，请稍后再试，或先看「推荐」"
        case .api(let code, _) where code == 2483 || code == 8 || code == 2002 || code == 2151:
            return "App 推荐需要登录状态，先用网页推荐"
        default:
            return "抖音没有给出 App 推荐，请稍后再试，或先看「推荐」"
        }
    }

    var retryable: Bool {
        switch self {
        case .transport: return true
        case .http(let s): return s == 429 || s >= 500
        default: return false
        }
    }

    /// 日志用短码（不含设备 id / cookie 等敏感值）
    var logCode: String {
        switch self {
        case .transport: return "transport"
        case .http(let s): return "http\(s)"
        case .api(let c, _): return "api\(c)"
        case .empty: return "empty"
        case .malformed: return "malformed"
        case .registerFailed: return "register"
        }
    }
}

// MARK: - 设备档案（匿名注册）

private struct DDAppDeviceProfile: Codable {
    var cdid: String
    var clientUDID: String
    var oaid: String
    var reqID: String
    var openUDID: String
    var deviceID: String = ""
    var installID: String = ""
    var deviceToken: String = ""
    var klinkEGDI: String = ""
    var ttreq: String = ""
    var storeRegion: String = ""
    var storeRegionSrc: String = ""

    var registered: Bool {
        !deviceID.isEmpty && deviceID != "0" && !installID.isEmpty && installID != "0"
    }

    static func fresh() -> DDAppDeviceProfile {
        func uuid() -> String { UUID().uuidString.lowercased() }
        var b = [UInt8](repeating: 0, count: 8)
        _ = SecRandomCopyBytes(kSecRandomDefault, b.count, &b)
        return DDAppDeviceProfile(cdid: uuid(), clientUDID: uuid(), oaid: uuid(),
                                  reqID: uuid(), openUDID: b.map { String(format: "%02x", $0) }.joined())
    }
}

/// 模拟的安卓机型与 App 版本（与借鉴实现同口径：小米 14 / Android 14 / 抖音 41.6.0）
private enum DDAppIdentity {
    static let appID = "1128"
    static let appName = "aweme"
    static let packageName = "com.ss.android.ugc.aweme"
    static let versionName = "41.6.0"
    static let versionCode = "410600"
    static let manifestVersionCode = "410601"
    static let updateVersionCode = "41060100"
    static let brand = "Xiaomi"
    static let model = "23127PN0CC"
    static let osVersion = "14"
    static let osAPI = 34
    static let build = "UKQ1.230804.001"
    static let resolution = "1200*2670"
    static let dpi = 460
    static let channel = "wandoujia_1128_64"
    static let apiOrigin = "https://api3-normal-c.amemv.com"
    static let registerOrigin = "https://log.snssdk.com"
    static let registerPath = "/service/2/device_register/"
    static let feedPath = "/aweme/v2/feed/"

    static var userAgent: String {
        "\(packageName)/\(manifestVersionCode) (Linux; U; Android \(osVersion); zh_CN; \(model); Build/\(build); Cronet/TTNetVersion:8d40f833 2026-03-03 QuicVersion:21ac1950 2025-11-18)"
    }
}

// MARK: - 客户端 + FeedSession

final class DDAppFeedClient {
    static let shared = DDAppFeedClient()

    private let lock = NSLock()
    private var profile: DDAppDeviceProfile?
    // FeedSession 状态（换登录账号整组重置）
    private var loginKey: String?
    private var started = false
    private var maxCursor: Int64 = 0
    private var minCursor: Int64 = 0
    private var reqIndex = 0
    private var recentGIDs: [String] = []
    private var recentGIDsFirstTime: Int64 = 0
    private var showIDs: [String] = []
    private var lastReqID = ""
    private var seen: Set<String> = []

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 30
        return URLSession(configuration: cfg)
    }()

    private static let profileKey = "douyin_app_feed_profile_v1"
    private static let authCookieNames: Set<String> = [
        "sessionid", "sessionid_ss", "sid_tt", "sid_guard", "uid_tt", "uid_tt_ss",
        "passport_csrf_token", "passport_csrf_token_default", "odin_tt", "ttwid",
        "passport_fe_beating_status", "store-region", "store-region-src",
    ]

    /// 拉一批 App 推荐。pullDown=true 且会话已开始时走 pull_type=1 刷新，
    /// 否则冷启动 0 / 续拉 2。空批（全被会话去重）最多续拉 4 页凑批。
    func fetch(pullDown: Bool) async throws -> (items: [DYAweme], hasMore: Bool) {
        let cookies = await DYNativeCookies.load().map
        let auth = cookies.filter { Self.authCookieNames.contains($0.key) && !$0.value.isEmpty }
        let key = (cookies["sessionid"] ?? "") + "|" + (cookies["sid_tt"] ?? "")
        lock.lock()
        if loginKey != key {
            loginKey = key
            started = false; maxCursor = 0; minCursor = 0; reqIndex = 0
            recentGIDs = []; recentGIDsFirstTime = 0; showIDs = []; lastReqID = ""; seen = []
        }
        let wasStarted = started
        lock.unlock()

        var collected: [DYAweme] = []
        var hasMore = true
        var refresh = pullDown && wasStarted
        for _ in 0..<4 {
            let page = try await fetchPage(authCookies: auth, refresh: refresh)
            refresh = false
            hasMore = page.hasMore
            collected.append(contentsOf: page.items)
            if collected.count >= 6 || !hasMore { break }
        }
        DYLiveModel.log("DDAPPFEED ok items=\(collected.count) hasMore=\(hasMore) login=\(!auth.isEmpty)")
        return (collected, hasMore)
    }

    private func fetchPage(authCookies: [String: String], refresh: Bool) async throws -> (items: [DYAweme], hasMore: Bool) {
        let profile = try await ensureProfile()
        lock.lock()
        let pullType = refresh ? 1 : (started ? 2 : 0)
        if refresh { maxCursor = 0; minCursor = 0 }
        var query: [(String, String)] = [
            ("type", "0"),
            ("max_cursor", String(maxCursor)),
            ("min_cursor", String(minCursor)),
            ("count", "6"),
            ("pull_type", String(pullType)),
            ("feed_style", "0"),
            ("filter_warn", "0"),
            ("cached_item_num", "0"),
            ("address_book_access", "2"),
            ("gps_access", "2"),
            ("feed_recommend_req_index", String(reqIndex)),
        ]
        if !recentGIDs.isEmpty { query.append(("recent_gids", recentGIDs.joined(separator: ","))) }
        if recentGIDsFirstTime > 0 { query.append(("recent_gids_first_time", String(recentGIDsFirstTime))) }
        if !showIDs.isEmpty { query.append(("show_ids", showIDs.joined(separator: ","))) }
        if !lastReqID.isEmpty { query.append(("last_req_id", lastReqID)) }
        lock.unlock()

        let body = Data("{}".utf8)
        let raw = try await signedRequest(profile: profile, authCookies: authCookies,
                                          origin: DDAppIdentity.apiOrigin, path: DDAppIdentity.feedPath,
                                          extraQuery: query, contentType: "application/json; charset=utf-8",
                                          body: body)
        guard let decoded = DDAppWire.decodeFeed(raw) else { throw DDAppFeedError.malformed }
        if decoded.statusCode != 0 {
            throw DDAppFeedError.api(code: decoded.statusCode, msg: decoded.statusMsg)
        }

        lock.lock()
        started = true
        reqIndex += 1
        maxCursor = decoded.maxCursor
        minCursor = decoded.minCursor
        if !decoded.requestID.isEmpty { lastReqID = decoded.requestID }
        else if !decoded.imprID.isEmpty { lastReqID = decoded.imprID }
        if refresh { showIDs = [] }
        let nowSec = Int64(Date().timeIntervalSince1970)
        var fresh: [DDAppWire.Aweme] = []
        for item in decoded.items {
            if !item.id.isEmpty {
                if seen.contains(item.id) { continue }
                seen.insert(item.id)
                if recentGIDsFirstTime == 0 { recentGIDsFirstTime = nowSec }
                recentGIDs = Self.appendBounded(recentGIDs, item.id, limit: 50)
                showIDs = Self.appendBounded(showIDs, item.id, limit: 50)
            }
            fresh.append(item)
        }
        if seen.count > 2000 { seen = Set(recentGIDs) }
        lock.unlock()

        let items = fresh.compactMap(DDAppWire.mapAweme)
        return (items, decoded.hasMore)
    }

    private static func appendBounded(_ list: [String], _ v: String, limit: Int) -> [String] {
        var out = list + [v]
        if out.count > limit { out.removeFirst(out.count - limit) }
        return out
    }

    // MARK: 注册

    private func loadProfile() -> DDAppDeviceProfile? {
        lock.lock(); defer { lock.unlock() }
        if let profile { return profile }
        if let data = UserDefaults.standard.data(forKey: Self.profileKey),
           let p = try? JSONDecoder().decode(DDAppDeviceProfile.self, from: data) {
            profile = p
            return p
        }
        return nil
    }

    private func saveProfile(_ p: DDAppDeviceProfile) {
        lock.lock(); profile = p; lock.unlock()
        if let data = try? JSONEncoder().encode(p) {
            UserDefaults.standard.set(data, forKey: Self.profileKey)
        }
    }

    private func ensureProfile() async throws -> DDAppDeviceProfile {
        if let p = loadProfile(), p.registered { return p }
        var p = loadProfile() ?? DDAppDeviceProfile.fresh()
        saveProfile(p)
        let nowMillis = Int64(Date().timeIntervalSince1970 * 1000)
        let (rawQuery, body, headers) = try DDAppRegister.buildRequest(profile: p, nowMillis: nowMillis)
        guard let url = URL(string: DDAppIdentity.registerOrigin + DDAppIdentity.registerPath + "?" + rawQuery) else {
            throw DDAppFeedError.registerFailed("url")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        let (data, cookies) = try await performWithRetry(req)
        guard let resp = DDAppRegister.parseResponse(data) else {
            throw DDAppFeedError.registerFailed("no device id")
        }
        p.deviceID = resp.deviceID
        p.installID = resp.installID
        p.deviceToken = resp.deviceToken
        p.klinkEGDI = resp.klinkEGDI
        applyGuestCookies(&p, cookies)
        saveProfile(p)
        DYLiveModel.log("DDAPPFEED registered")
        return p
    }

    private func applyGuestCookies(_ p: inout DDAppDeviceProfile, _ cookies: [String: String]) {
        if let v = cookies["ttreq"], !v.isEmpty { p.ttreq = v }
        if let v = cookies["store-region"], !v.isEmpty { p.storeRegion = v }
        if let v = cookies["store-region-src"], !v.isEmpty { p.storeRegionSrc = v }
    }

    // MARK: 签名请求

    private func signedRequest(profile: DDAppDeviceProfile, authCookies: [String: String],
                               origin: String, path: String, extraQuery: [(String, String)],
                               contentType: String, body: Data) async throws -> Data {
        let now = Date()
        var pairs = commonQuery(profile: profile, now: now)
        pairs.append(contentsOf: extraQuery)
        let cookieHeader = buildCookieHeader(profile: profile, authCookies: authCookies)
        let signed = DDAppSign.signPOST(pairs: pairs, nowMillis: Int64(now.timeIntervalSince1970 * 1000),
                                        deviceID: profile.deviceID, installID: profile.installID,
                                        cookie: cookieHeader, body: body)
        guard let url = URL(string: origin + path + "?" + signed.query) else {
            throw DDAppFeedError.transport("url")
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        for (k, v) in signed.headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue(DDAppIdentity.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        if !cookieHeader.isEmpty { req.setValue(cookieHeader, forHTTPHeaderField: "Cookie") }
        let (data, cookies) = try await performWithRetry(req)
        if !cookies.isEmpty, var p = loadProfile() {
            let before = p.ttreq + "|" + p.storeRegion + "|" + p.storeRegionSrc
            applyGuestCookies(&p, cookies)
            if p.ttreq + "|" + p.storeRegion + "|" + p.storeRegionSrc != before { saveProfile(p) }
        }
        return data
    }

    private func commonQuery(profile p: DDAppDeviceProfile, now: Date) -> [(String, String)] {
        [
            ("aid", DDAppIdentity.appID),
            ("app_name", DDAppIdentity.appName),
            ("version_code", DDAppIdentity.versionCode),
            ("version_name", DDAppIdentity.versionName),
            ("manifest_version_code", DDAppIdentity.manifestVersionCode),
            ("update_version_code", DDAppIdentity.updateVersionCode),
            ("device_platform", "android"),
            ("os", "android"),
            ("os_api", String(DDAppIdentity.osAPI)),
            ("os_version", DDAppIdentity.osVersion),
            ("device_brand", DDAppIdentity.brand),
            ("device_type", DDAppIdentity.model),
            ("resolution", DDAppIdentity.resolution),
            ("dpi", String(DDAppIdentity.dpi)),
            ("channel", DDAppIdentity.channel),
            ("device_id", p.deviceID),
            ("iid", p.installID),
            ("cdid", p.cdid),
            ("openudid", p.openUDID),
            ("ac", "wifi"),
            ("language", "zh"),
            ("region", "CN"),
            ("app_type", "normal"),
            ("ts", String(Int64(now.timeIntervalSince1970))),
            ("_rticket", String(Int64(now.timeIntervalSince1970 * 1000))),
        ]
    }

    private func buildCookieHeader(profile p: DDAppDeviceProfile, authCookies: [String: String]) -> String {
        var merged: [String: String] = [:]
        if !p.installID.isEmpty { merged["install_id"] = p.installID }
        if !p.ttreq.isEmpty { merged["ttreq"] = p.ttreq }
        if !p.storeRegion.isEmpty { merged["store-region"] = p.storeRegion }
        if !p.storeRegionSrc.isEmpty { merged["store-region-src"] = p.storeRegionSrc }
        for (k, v) in authCookies where !k.isEmpty { merged[k] = v }
        return merged.keys.sorted().map { "\($0)=\(merged[$0]!)" }.joined(separator: "; ")
    }

    /// 一次重试（传输错误 / 429 / 5xx），与借鉴实现 RetryAttempts=2 同口径。
    private func performWithRetry(_ req: URLRequest) async throws -> (Data, [String: String]) {
        do {
            return try await perform(req)
        } catch let e as DDAppFeedError where e.retryable {
            try? await Task.sleep(nanoseconds: 250_000_000)
            return try await perform(req)
        }
    }

    private func perform(_ req: URLRequest) async throws -> (Data, [String: String]) {
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw DDAppFeedError.transport(error.localizedDescription)
        }
        guard let http = resp as? HTTPURLResponse else { throw DDAppFeedError.transport("no http") }
        guard (200..<300).contains(http.statusCode) else { throw DDAppFeedError.http(http.statusCode) }
        var body = data
        if DYGzip.isGzip(body), let inflated = DYGzip.inflate(body) { body = inflated }
        if body.isEmpty { throw DDAppFeedError.empty }
        var cookies: [String: String] = [:]
        if let url = req.url {
            var fields: [String: String] = [:]
            for (k, v) in http.allHeaderFields {
                if let ks = k as? String, let vs = v as? String { fields[ks] = vs }
            }
            for c in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
                cookies[c.name] = c.value
            }
        }
        return (body, cookies)
    }
}

// MARK: - 匿名设备注册

private enum DDAppRegister {
    struct Response {
        var deviceID: String
        var installID: String
        var deviceToken: String
        var klinkEGDI: String
    }

    static func buildRequest(profile p: DDAppDeviceProfile, nowMillis: Int64) throws
        -> (query: String, body: Data, headers: [String: String]) {
        let millis = String(nowMillis)
        let payload: [String: Any] = [
            "magic_tag": "ss_app_log",
            "_gen_time": nowMillis,
            "header": [
                "display_name": "抖音",
                "aid": Int(DDAppIdentity.appID) ?? 1128,
                "package": DDAppIdentity.packageName,
                "channel": DDAppIdentity.channel,
                "app_version": DDAppIdentity.versionName,
                "app_version_minor": "",
                "version_code": Int(DDAppIdentity.versionCode) ?? 0,
                "manifest_version_code": Int(DDAppIdentity.manifestVersionCode) ?? 0,
                "update_version_code": Int(DDAppIdentity.updateVersionCode) ?? 0,
                "os": "Android",
                "device_platform": "android",
                "os_version": DDAppIdentity.osVersion,
                "os_api": DDAppIdentity.osAPI,
                "device_model": DDAppIdentity.model,
                "device_brand": DDAppIdentity.brand,
                "device_manufacturer": DDAppIdentity.brand,
                "cpu_abi": "arm64-v8a",
                "language": "zh",
                "region": "CN",
                "access": "wifi",
                "timezone": 8,
                "tz_name": "Asia/Shanghai",
                "tz_offset": 28800,
                "cdid": p.cdid,
                "openudid": p.openUDID,
                "clientudid": p.clientUDID,
                "req_id": p.reqID,
                "device_id": p.deviceID,
                "install_id": p.installID,
                "ipv6_list": [String](),
                "sim_serial_number": [String](),
                "oaid_may_support": true,
                "oaid": [
                    "id": p.oaid, "req_id": p.oaid, "hw_id_version_code": "",
                    "take_ms": "12", "is_track_limited": "false",
                    "query_times": "1", "time": millis,
                ],
                "guest_mode": 0,
                "is_system_app": 0,
                "sdk_flavor": "china",
            ] as [String: Any],
        ]
        let json = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let body = ttEncrypt(gzip(json))
        let query = DDAppSign.encodeQuery([
            ("aid", DDAppIdentity.appID), ("app_name", DDAppIdentity.appName),
            ("channel", DDAppIdentity.channel), ("device_platform", "android"), ("os", "android"),
            ("version_code", DDAppIdentity.versionCode), ("version_name", DDAppIdentity.versionName),
            ("manifest_version_code", DDAppIdentity.manifestVersionCode),
            ("update_version_code", DDAppIdentity.updateVersionCode),
            ("tt_data", "a"), ("_rticket", millis),
        ])
        let ts = UInt32(nowMillis / 1000)
        return (query, body, [
            "User-Agent": DDAppIdentity.userAgent,
            "Content-Type": "application/octet-stream;tt-data=a",
            "X-Khronos": String(ts),
            "X-Gorgon": DDAppSign.gorgon(query: query, body: body, cookie: "", ts: ts),
        ])
    }

    static func parseResponse(_ data: Data) -> Response? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        func pick(_ strKey: String, _ numKey: String) -> String {
            if let s = obj[strKey] as? String, !s.isEmpty, s != "0" { return s }
            if let n = obj[numKey] as? NSNumber, n.int64Value != 0 { return n.stringValue }
            if let s = obj[numKey] as? String, !s.isEmpty, s != "0" { return s }
            return ""
        }
        let deviceID = pick("device_id_str", "device_id")
        let installID = pick("install_id_str", "install_id")
        guard !deviceID.isEmpty, !installID.isEmpty else { return nil }
        return Response(deviceID: deviceID, installID: installID,
                        deviceToken: obj["device_token"] as? String ?? "",
                        klinkEGDI: obj["klink_egdi"] as? String ?? "")
    }

    private static let ttSalt = DDAppCrypto.unhex("4dd4c2e6b83162090e52b3c7a6733ba41cb2462b829ab58a196b39db57177524f49baf7f08e8d68d26a72e37c1a95a2f1f05a51892aef2949732b62a38aadd58")
    private static let ttPrefix = DDAppCrypto.unhex("3176c9b6d71579d7e82179c9e7cbde787b54d541bad3b15f2e8fed92293fa25a")
    private static let ttHeader = DDAppCrypto.unhex("746305100000")

    /// tt 信封：AES-128-CBC(sha512(data) || data)，密钥由明文前缀派生。
    private static func ttEncrypt(_ data: Data) -> Data {
        let seed = Data(SHA512.hash(data: ttPrefix))
        let key = Data(SHA512.hash(data: seed + ttSalt))
        var plain = Data(SHA512.hash(data: data)) + data
        plain = DDAppCrypto.pkcs7(plain)
        let cipher = DDAppCrypto.aesCBCEncrypt(plain, key: key.prefix(16), iv: key.dropFirst(16).prefix(16))
        return ttHeader + ttPrefix + cipher
    }

    private static func gzip(_ data: Data) -> Data {
        #if canImport(Compression)
        let src = [UInt8](data)
        var dst = [UInt8](repeating: 0, count: src.count + 1024)
        let n = compression_encode_buffer(&dst, dst.count, src, src.count, nil, COMPRESSION_ZLIB)
        if n > 0 {
            var out = Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3])
            out += Data(dst[0..<n])
            let crc = crc32(src)
            let size = UInt32(truncatingIfNeeded: src.count)
            for v in [crc, size] {
                out += Data([UInt8(v & 0xff), UInt8((v >> 8) & 0xff),
                             UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)])
            }
            return out
        }
        #endif
        return data
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for b in bytes {
            crc ^= UInt32(b)
            for _ in 0..<8 {
                crc = (crc >> 1) ^ (0xedb8_8320 & (0 &- (crc & 1)))
            }
        }
        return ~crc
    }
}

// MARK: - App 签名（Gorgon / Khronos / Ladon / Argus + SM3）

private enum DDAppSign {
    private static let licenseID = "1611921764"

    /// Go url.QueryEscape 同口径：空格变 +，非 [A-Za-z0-9-_.~] 百分号编码。
    static func encodeQuery(_ pairs: [(String, String)]) -> String {
        pairs.map { "\(escape($0.0))=\(escape($0.1))" }.joined(separator: "&")
    }

    private static func escape(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            switch b {
            case 0x41...0x5a, 0x61...0x7a, 0x30...0x39, 0x2d, 0x5f, 0x2e, 0x7e:
                out.append(Character(UnicodeScalar(b)))
            case 0x20:
                out.append("+")
            default:
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }

    static func signPOST(pairs: [(String, String)], nowMillis: Int64,
                         deviceID: String, installID: String, cookie: String,
                         body: Data) -> (query: String, headers: [String: String]) {
        let query = encodeQuery(pairs)
        let ts = UInt32(nowMillis / 1000)
        let stub = DDAppCrypto.md5(body)
        let headers: [String: String] = [
            "X-Khronos": String(ts),
            "X-Gorgon": gorgon(query: query, body: body, cookie: cookie, ts: ts),
            "X-Ladon": ladon(ts: ts, nonce: UInt32.random(in: 0...UInt32.max)),
            "X-SS-STUB": stub.map { String(format: "%02X", $0) }.joined(),
            "X-Argus": argus(query: query, stub: stub, ts: ts,
                             nonce: UInt32.random(in: 0...UInt32.max),
                             deviceID: deviceID, installID: installID),
        ]
        return (query, headers)
    }

    private static let gorgonKey: [UInt8] = [
        0xdf, 0x77, 0xb9, 0x40, 0xb9, 0x9b, 0x84, 0x83, 0xd1, 0xb9,
        0xcb, 0xd1, 0xf7, 0xc2, 0xb9, 0x85, 0xc3, 0xd0, 0xfb, 0xc3,
    ]

    static func gorgon(query: String, body: Data, cookie: String, ts: UInt32) -> String {
        var d = [UInt8](repeating: 0, count: 20)
        d.replaceSubrange(0..<4, with: DDAppCrypto.md5(Data(query.utf8)).prefix(4))
        if !body.isEmpty {
            d.replaceSubrange(4..<8, with: DDAppCrypto.md5(body).prefix(4))
        }
        if !cookie.isEmpty {
            d.replaceSubrange(8..<12, with: DDAppCrypto.md5(Data(cookie.utf8)).prefix(4))
        }
        d[16] = UInt8((ts >> 24) & 0xff); d[17] = UInt8((ts >> 16) & 0xff)
        d[18] = UInt8((ts >> 8) & 0xff); d[19] = UInt8(ts & 0xff)
        for i in d.indices { d[i] ^= gorgonKey[i] }
        for i in d.indices {
            let swapped = (d[i] << 4) | (d[i] >> 4)
            d[i] = reverse8(swapped ^ d[(i + 1) % d.count]) ^ 0xff
        }
        return "0404b0d30000" + d.map { String(format: "%02x", $0) }.joined()
    }

    private static func reverse8(_ x: UInt8) -> UInt8 {
        var v = x
        v = ((v & 0x55) << 1) | ((v & 0xaa) >> 1)
        v = ((v & 0x33) << 2) | ((v & 0xcc) >> 2)
        v = (v << 4) | (v >> 4)
        return v
    }

    private static func ladon(ts: UInt32, nonce: UInt32) -> String {
        var seed = Data()
        DDAppCrypto.appendLE32(&seed, nonce)
        let digest = DDAppCrypto.md5(seed + Data(DDAppIdentity.appID.utf8))
        let key = [UInt8](digest.map { String(format: "%02x", $0) }.joined().utf8)
        func word(_ i: Int) -> UInt64 { DDAppCrypto.le64(key, i * 8) }
        var round = [UInt64](repeating: 0, count: 34)
        var k = word(0)
        var pending: [UInt64] = [word(1), word(2), word(3)]
        for i in round.indices {
            round[i] = k
            let x = (DDAppCrypto.rotr64(pending[0], 8) &+ k) ^ UInt64(i)
            pending = [pending[1], pending[2], x]
            k = x ^ DDAppCrypto.rotl64(k, 3)
        }
        var data = [UInt8](DDAppCrypto.pkcs7(Data("\(ts)-\(licenseID)-\(DDAppIdentity.appID)".utf8)))
        for at in stride(from: 0, to: data.count, by: 16) {
            var a = DDAppCrypto.le64(data, at)
            var b = DDAppCrypto.le64(data, at + 8)
            for rk in round {
                b = rk ^ (a &+ DDAppCrypto.rotr64(b, 8))
                a = b ^ DDAppCrypto.rotl64(a, 3)
            }
            DDAppCrypto.putLE64(&data, at, a)
            DDAppCrypto.putLE64(&data, at + 8, b)
        }
        return (seed + Data(data)).base64EncodedString()
    }

    private static let argusSimonKey = DDAppCrypto.unhex("fc78e0a9657a0c748ce51559903ccf03510e51d3cff232d71343e88a321c5304")
    private static let argusAESKey = DDAppCrypto.unhex("d31e3718288a1027baab59f146a09a9c")
    private static let argusAESIV = DDAppCrypto.unhex("ea180a0336ed352fcd24e4d50018ae54")
    private static let argusMask = [UInt8](DDAppCrypto.unhex("f2f7fcfff2f7fcff"))
    private static let argusTail = DDAppCrypto.unhex("eafb2cfe8568519154")

    /// X-Argus 协议 551（SDK v04.04.05）：Protobuf 明文 → Simon-128/256 →
    /// 掩码异或倒序 → AES-128-CBC → base64。
    private static func argus(query: String, stub: Data, ts: UInt32, nonce: UInt32,
                              deviceID: String, installID: String) -> String {
        let signedQuery = query.isEmpty ? Data(count: 16) : Data(query.utf8)
        let bodyHash = DDAppSM3.sum([UInt8](stub))
        let queryHash = DDAppSM3.sum([UInt8](signedQuery))

        var counters = Data()
        pbVarint(&counters, 1, 1); pbVarint(&counters, 2, 1)
        pbVarint(&counters, 3, 1); pbVarint(&counters, 7, 0xc792_eccc)
        var device = Data()
        pbBytes(&device, 1, Data(DDAppIdentity.model.utf8))
        pbVarint(&device, 2, 8196)
        pbVarint(&device, 4, 0x80e0_d800)

        var m = Data()
        pbVarint(&m, 1, 1_077_940_818)
        pbVarint(&m, 2, 2)
        pbVarint(&m, 3, UInt64(nonce))
        pbBytes(&m, 4, Data(DDAppIdentity.appID.utf8))
        pbBytes(&m, 5, Data(deviceID.utf8))
        pbBytes(&m, 6, Data(licenseID.utf8))
        pbBytes(&m, 7, Data(DDAppIdentity.versionName.utf8))
        pbBytes(&m, 8, Data("v04.04.05-ov-android".utf8))
        pbVarint(&m, 9, 134_744_640)
        pbBytes(&m, 10, Data(count: 8))
        pbVarint(&m, 11, 0)
        pbVarint(&m, 12, UInt64(ts) << 1)
        pbBytes(&m, 13, Data(bodyHash.prefix(6)))
        pbBytes(&m, 14, Data(queryHash.prefix(6)))
        pbBytes(&m, 15, counters)
        pbBytes(&m, 16, Data(installID.utf8))
        pbBytes(&m, 20, Data("none".utf8))
        pbVarint(&m, 21, 738)
        pbBytes(&m, 23, device)
        pbVarint(&m, 25, 2)

        var body = [UInt8](DDAppCrypto.pkcs7(m))
        simonEncrypt(&body)
        var frame = argusMask + body + [UInt8](argusTail)
        for i in argusMask.count..<frame.count {
            frame[i] ^= argusMask[i % argusMask.count]
        }
        frame.reverse()
        let padded = DDAppCrypto.pkcs7(Data(frame) + Data("ao".utf8))
        let cipher = DDAppCrypto.aesCBCEncrypt(padded, key: argusAESKey, iv: argusAESIV)
        return (Data([0xf2, 0x81]) + cipher).base64EncodedString()
    }

    private static func simonEncrypt(_ data: inout [UInt8]) {
        let z: UInt64 = 0x3dc9_4c3a_046d_678b
        let keyBytes = [UInt8](argusSimonKey)
        var k = [UInt64](repeating: 0, count: 72)
        for i in 0..<4 { k[i] = DDAppCrypto.le64(keyBytes, i * 8) }
        for i in 4..<k.count {
            var x = DDAppCrypto.rotr64(k[i - 1], 3) ^ k[i - 3]
            x ^= DDAppCrypto.rotr64(x, 1)
            k[i] = ~k[i - 4] ^ x ^ ((z >> UInt64((i - 4) % 62)) & 1) ^ 3
        }
        for at in stride(from: 0, to: data.count, by: 16) {
            var a = DDAppCrypto.le64(data, at)
            var b = DDAppCrypto.le64(data, at + 8)
            for rk in k {
                let next = a ^ (DDAppCrypto.rotl64(b, 1) & DDAppCrypto.rotl64(b, 8))
                    ^ DDAppCrypto.rotl64(b, 2) ^ rk
                a = b
                b = next
            }
            DDAppCrypto.putLE64(&data, at, a)
            DDAppCrypto.putLE64(&data, at + 8, b)
        }
    }

    private static func pbVarint(_ m: inout Data, _ num: UInt64, _ v: UInt64) {
        appendUvarint(&m, num << 3)
        appendUvarint(&m, v)
    }

    private static func pbBytes(_ m: inout Data, _ num: UInt64, _ b: Data) {
        appendUvarint(&m, num << 3 | 2)
        appendUvarint(&m, UInt64(b.count))
        m += b
    }

    private static func appendUvarint(_ m: inout Data, _ v: UInt64) {
        var x = v
        while x >= 0x80 {
            m.append(UInt8(x & 0x7f) | 0x80)
            x >>= 7
        }
        m.append(UInt8(x))
    }
}

// MARK: - SM3（GB/T 32905-2016）

private enum DDAppSM3 {
    static func sum(_ msg: [UInt8]) -> [UInt8] {
        var h: [UInt32] = [0x7380_166f, 0x4914_b2b9, 0x1724_42d7, 0xda8a_0600,
                           0xa96f_30bc, 0x1631_38aa, 0xe38d_ee4d, 0xb0fb_0e4e]
        var buf = msg + [0x80]
        while buf.count % 64 != 56 { buf.append(0) }
        let bitLen = UInt64(msg.count) * 8
        for i in (0..<8).reversed() { buf.append(UInt8((bitLen >> UInt64(i * 8)) & 0xff)) }

        func p0(_ x: UInt32) -> UInt32 { x ^ rotl(x, 9) ^ rotl(x, 17) }
        func p1(_ x: UInt32) -> UInt32 { x ^ rotl(x, 15) ^ rotl(x, 23) }

        var offset = 0
        while offset < buf.count {
            var w = [UInt32](repeating: 0, count: 68)
            for i in 0..<16 { w[i] = be32(buf, offset + i * 4) }
            for j in 16..<68 {
                w[j] = p1(w[j - 16] ^ w[j - 9] ^ rotl(w[j - 3], 15)) ^ rotl(w[j - 13], 7) ^ w[j - 6]
            }
            var v = h
            for j in 0..<64 {
                var t: UInt32 = 0x79cc_4519
                var ff = v[0] ^ v[1] ^ v[2]
                var gg = v[4] ^ v[5] ^ v[6]
                if j >= 16 {
                    t = 0x7a87_9d8a
                    ff = (v[0] & v[1]) | (v[0] & v[2]) | (v[1] & v[2])
                    gg = (v[4] & v[5]) | (~v[4] & v[6])
                }
                let ss1 = rotl(rotl(v[0], 12) &+ v[4] &+ rotl(t, j % 32), 7)
                let ss2 = ss1 ^ rotl(v[0], 12)
                let tt1 = ff &+ v[3] &+ ss2 &+ (w[j] ^ w[j + 4])
                let tt2 = gg &+ v[7] &+ ss1 &+ w[j]
                v = [tt1, v[0], rotl(v[1], 9), v[2], p0(tt2), v[4], rotl(v[5], 19), v[6]]
            }
            for i in h.indices { h[i] ^= v[i] }
            offset += 64
        }
        var out: [UInt8] = []
        for x in h {
            out += [UInt8((x >> 24) & 0xff), UInt8((x >> 16) & 0xff),
                    UInt8((x >> 8) & 0xff), UInt8(x & 0xff)]
        }
        return out
    }

    private static func rotl(_ x: UInt32, _ n: Int) -> UInt32 {
        n == 0 ? x : (x << UInt32(n)) | (x >> UInt32(32 - n))
    }

    private static func be32(_ b: [UInt8], _ at: Int) -> UInt32 {
        (UInt32(b[at]) << 24) | (UInt32(b[at + 1]) << 16) | (UInt32(b[at + 2]) << 8) | UInt32(b[at + 3])
    }
}

// MARK: - 基础密码学小件

private enum DDAppCrypto {
    static func md5(_ data: Data) -> Data { Data(Insecure.MD5.hash(data: data)) }

    static func unhex(_ s: String) -> Data {
        var out = Data()
        var chars = Array(s)
        while chars.count >= 2 {
            let pair = String(chars[0..<2])
            chars.removeFirst(2)
            out.append(UInt8(pair, radix: 16) ?? 0)
        }
        return out
    }

    static func pkcs7(_ data: Data) -> Data {
        let pad = 16 - data.count % 16
        return data + Data(repeating: UInt8(pad), count: pad)
    }

    /// AES-128-CBC 加密，输入须已 PKCS7 填充到 16 的倍数（不另加填充）。
    static func aesCBCEncrypt(_ data: Data, key: Data, iv: Data) -> Data {
        let keyBytes = [UInt8](key.prefix(16))
        let ivBytes = [UInt8](iv.prefix(16))
        let plain = [UInt8](data)
        var out = [UInt8](repeating: 0, count: plain.count + kCCBlockSizeAES128)
        var moved = 0
        let st = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(0),
                         keyBytes, keyBytes.count, ivBytes,
                         plain, plain.count, &out, out.count, &moved)
        guard st == kCCSuccess else { return Data() }
        return Data(out.prefix(moved))
    }

    static func rotl64(_ x: UInt64, _ n: Int) -> UInt64 {
        (x << UInt64(n)) | (x >> UInt64(64 - n))
    }

    static func rotr64(_ x: UInt64, _ n: Int) -> UInt64 {
        (x >> UInt64(n)) | (x << UInt64(64 - n))
    }

    static func le64(_ b: [UInt8], _ at: Int) -> UInt64 {
        var v: UInt64 = 0
        for i in 0..<8 { v |= UInt64(b[at + i]) << UInt64(i * 8) }
        return v
    }

    static func putLE64(_ b: inout [UInt8], _ at: Int, _ v: UInt64) {
        for i in 0..<8 { b[at + i] = UInt8((v >> UInt64(i * 8)) & 0xff) }
    }

    static func appendLE32(_ d: inout Data, _ v: UInt32) {
        d += Data([UInt8(v & 0xff), UInt8((v >> 8) & 0xff),
                   UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)])
    }
}

// MARK: - Protobuf 解码 + DYAweme 映射
// 字段号来自抖音 41.6.1 的 Wire ProtoAdapter（FeedItemList / Aweme），
// 与借鉴实现同表；未知字段跳过。复用 DYLivePB 的无 schema 读取器。

private enum DDAppWire {
    struct Feed {
        var statusCode: Int32 = 0
        var statusMsg = ""
        var minCursor: Int64 = 0
        var maxCursor: Int64 = 0
        var hasMore = false
        var requestID = ""
        var imprID = ""
        var items: [Aweme] = []
    }

    struct URLAddr {
        var uri = ""
        var urls: [String] = []
        var width: Int32 = 0
        var height: Int32 = 0
        var dataSize: Int64 = 0
    }

    struct BitRate {
        var gearName = ""
        var quality: Int32 = 0
        var bitRate: Int32 = 0
        var isH265: Int32 = 0
        var format = ""
        var playAddr = URLAddr()
    }

    struct Video {
        var duration: Int32 = 0
        var width: Int32 = 0
        var height: Int32 = 0
        var playAddr = URLAddr()
        var cover = URLAddr()
        var originCover = URLAddr()
        var dynamicCover = URLAddr()
        var bitRates: [BitRate] = []
    }

    struct Photo {
        var urls: [String] = []
        var downloadURLs: [String] = []
        var width: Int32 = 0
        var height: Int32 = 0
        var liveVideo: Video?
    }

    struct Aweme {
        var id = ""
        var desc = ""
        var createTime: Int64 = 0
        var awemeType: Int32 = 0
        var duration: Int32 = 0
        var isAd = false
        var collectStatus: Int32 = 0
        var userDigged: Int32 = 0
        var authorUID = ""
        var authorSecUID = ""
        var authorNickname = ""
        var authorAvatarURLs: [String] = []
        var authorFollowStatus: Int32 = 0
        var video: Video?
        var musicID: Int64 = 0
        var musicTitle = ""
        var musicPlayURLs: [String] = []
        var images: [Photo] = []
        var liveRawData: String?
        var diggCount: Int64 = 0
        var commentCount: Int64 = 0
        var collectCount: Int64 = 0
        var shareCount: Int64 = 0
        var playCount: Int64 = 0
        var mixID = ""
        var mixName = ""
        var hashtags: [String] = []
    }

    private typealias Fields = DYLivePB.Fields

    private static func i32(_ f: Fields, _ n: Int) -> Int32 {
        Int32(truncatingIfNeeded: f.int(n))
    }

    private static func i64(_ f: Fields, _ n: Int) -> Int64 {
        Int64(bitPattern: f.int(n))
    }

    private static func strings(_ f: Fields, _ n: Int) -> [String] {
        (f[n] ?? []).compactMap { $0.data.flatMap { String(data: $0, encoding: .utf8) } }
    }

    static func decodeFeed(_ data: Data) -> Feed? {
        guard let f = DYLivePB.decode(data) else { return nil }
        var out = Feed()
        out.statusCode = i32(f, 1)
        out.minCursor = i64(f, 2)
        out.maxCursor = i64(f, 3)
        out.hasMore = f.int(4) != 0
        out.items = f.subs(5).map(decodeAweme)
        out.requestID = f.string(6)
        if let log = f.sub(10) { out.imprID = log.string(2) }
        out.statusMsg = f.string(14)
        return out
    }

    private static func decodeAweme(_ f: Fields) -> Aweme {
        var a = Aweme()
        a.id = f.string(1)
        a.desc = f.string(2)
        a.createTime = i64(f, 3)
        if let u = f.sub(4) {
            a.authorUID = u.string(1)
            a.authorNickname = u.string(3)
            if let avatar = u.sub(7) { a.authorAvatarURLs = strings(avatar, 2) }
            a.authorFollowStatus = i32(u, 12)
            a.authorSecUID = u.string(191)
        }
        if let m = f.sub(5) {
            a.musicID = i64(m, 1)
            a.musicTitle = m.string(3)
            if let play = m.sub(10) { a.musicPlayURLs = strings(play, 2) }
        }
        if let v = f.sub(7) { a.video = decodeVideo(v) }
        a.userDigged = i32(f, 9)
        if let s = f.sub(10) {
            a.commentCount = i64(s, 2)
            a.diggCount = i64(s, 3)
            a.playCount = i64(s, 5)
            a.shareCount = i64(s, 6)
            a.collectCount = i64(s, 11)
        }
        for t in f.subs(14) {
            let tag = t.string(5)
            if !tag.isEmpty, !a.hashtags.contains(tag) { a.hashtags.append(tag) }
        }
        a.isAd = f.int(27) != 0
        a.duration = i32(f, 29)
        a.awemeType = i32(f, 30)
        a.collectStatus = i32(f, 54)
        if let mix = f.sub(113) {
            a.mixID = mix.string(1)
            a.mixName = mix.string(2)
        }
        if let room = f.sub(126) {
            let raw = room.string(8)
            if !raw.isEmpty { a.liveRawData = raw }
        }
        a.images = f.subs(180).map(decodePhoto)
        return a
    }

    private static func decodeURLAddr(_ f: Fields) -> URLAddr {
        URLAddr(uri: f.string(1), urls: strings(f, 2),
                width: i32(f, 3), height: i32(f, 4), dataSize: i64(f, 6))
    }

    private static func decodeVideo(_ f: Fields) -> Video {
        var v = Video()
        if let p = f.sub(1) { v.playAddr = decodeURLAddr(p) }
        if let c = f.sub(2) { v.cover = decodeURLAddr(c) }
        v.height = i32(f, 3)
        v.width = i32(f, 4)
        if let d = f.sub(5) { v.dynamicCover = decodeURLAddr(d) }
        if let o = f.sub(6) { v.originCover = decodeURLAddr(o) }
        v.bitRates = f.subs(11).map { r in
            var br = BitRate()
            br.gearName = r.string(1)
            br.quality = i32(r, 2)
            br.bitRate = i32(r, 3)
            if let p = r.sub(4) { br.playAddr = decodeURLAddr(p) }
            br.isH265 = i32(r, 5) | i32(r, 7) // is_h265 / is_bytevc1 都是 HEVC
            br.format = r.string(13)
            return br
        }
        v.duration = i32(f, 13)
        return v
    }

    private static func decodePhoto(_ f: Fields) -> Photo {
        var p = Photo()
        p.urls = strings(f, 2)
        p.downloadURLs = strings(f, 3)
        p.height = i32(f, 5)
        p.width = i32(f, 6)
        if let lv = f.sub(8) { p.liveVideo = decodeVideo(lv) }
        let clean = strings(f, 23) // watermark_free_download_url_list
        if !clean.isEmpty { p.downloadURLs = clean }
        return p
    }

    // MARK: 映射 DYAweme（选档口径与网页源 mapA 一致）

    static func mapAweme(_ a: Aweme) -> DYAweme? {
        if let raw = a.liveRawData, let live = mapLiveCard(a, rawData: raw) {
            return live
        }
        if a.liveRawData != nil, a.video == nil, a.images.isEmpty {
            return nil // 直播卡拿不到拉流地址：丢弃，不编造
        }
        let v = a.video ?? Video()
        var urls = v.playAddr.urls
        if urls.isEmpty {
            let uri = !v.playAddr.uri.isEmpty ? v.playAddr.uri
                : (v.bitRates.first { !$0.playAddr.uri.isEmpty }?.playAddr.uri ?? "")
            if !uri.isEmpty {
                let enc = uri.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? uri
                urls = ["https://www.douyin.com/aweme/v1/play/?video_id=\(enc)&ratio=720p&line=0"]
            }
        }
        let def = pickPlay(urls)
        let br = bestRate(v)
        let best = br.flatMap { pickPlay($0.playAddr.urls) }
        let allURLs = urls + v.bitRates.filter(withAudio).flatMap { $0.playAddr.urls }
        let anyRedirect = pickRedirect(br?.playAddr.urls ?? urls) ?? pickRedirect(allURLs)
        let fr = fastRate(v)
        let fast = fr.flatMap { pickPlay($0.playAddr.urls) }
        let sr = saverRate(v)
        let saver = sr.flatMap { pickRedirect($0.playAddr.urls) ?? pickPlay($0.playAddr.urls) }

        let imageURLs = a.images.compactMap { $0.urls.first ?? $0.downloadURLs.first }
        let liveVideos: [String]? = {
            let list = a.images.map { p -> String in
                guard p.urls.first != nil || p.downloadURLs.first != nil,
                      let lv = p.liveVideo else { return "" }
                return pickRedirect(lv.playAddr.urls) ?? pickPlay(lv.playAddr.urls) ?? ""
            }
            return list.contains { !$0.isEmpty } ? list : nil
        }()

        let width = v.width != 0 ? v.width : (v.playAddr.width != 0 ? v.playAddr.width : (a.images.first?.width ?? 0))
        let height = v.height != 0 ? v.height : (v.playAddr.height != 0 ? v.playAddr.height : (a.images.first?.height ?? 0))
        let durationMs = v.duration != 0 ? v.duration : a.duration
        let cover = v.originCover.urls.first ?? v.cover.urls.first ?? imageURLs.first
        let coverAlt = [v.dynamicCover.urls.first, v.cover.urls.first, v.originCover.urls.first]
            .compactMap { $0 }.first { $0 != cover }
        let musicURL: String? = {
            if let u = a.musicPlayURLs.first(where: { $0.hasPrefix("http") }) { return u }
            if !a.images.isEmpty, let u = v.playAddr.urls.first(where: { $0.hasPrefix("http") }) { return u }
            return nil
        }()

        let item = DYAweme(
            id: a.id,
            desc: a.desc,
            width: Double(width),
            height: Double(height),
            duration: Double(durationMs) / 1000,
            play: anyRedirect ?? best ?? def,
            playAlt: best ?? def,
            playFast: (fast != nil && fast != (best ?? def)) ? fast : nil,
            playSaver: saver,
            gears: gearList(v),
            q: br.map { "\($0.gearName) \(resOf($0))p h265=\($0.isH265 != 0 ? 1 : 0) \($0.bitRate / 1000)k app" } ?? "nolist app",
            cover: cover,
            coverAlt: coverAlt,
            images: imageURLs,
            liveVideos: liveVideos,
            author: DYAweme.Author(
                name: a.authorNickname,
                avatar: a.authorAvatarURLs.first,
                secUid: a.authorSecUID.isEmpty ? nil : a.authorSecUID,
                uid: a.authorUID.isEmpty ? nil : a.authorUID,
                follow: Int(a.authorFollowStatus)),
            stats: DYAweme.Stats(
                digg: Int(clamping: a.diggCount),
                comment: Int(clamping: a.commentCount),
                collect: Int(clamping: a.collectCount),
                share: Int(clamping: a.shareCount),
                play: a.playCount > 0 ? Int(clamping: a.playCount) : nil),
            music: a.musicTitle,
            musicURL: musicURL,
            musicID: a.musicID != 0 ? String(a.musicID) : nil,
            mixID: a.mixID.isEmpty ? nil : a.mixID,
            mixName: a.mixName.isEmpty ? nil : a.mixName,
            userDigged: a.userDigged != 0 ? 1 : 0,
            isCollect: a.collectStatus != 0 ? 1 : 0,
            awemeType: Int(a.awemeType),
            publishedAt: a.createTime > 0 ? TimeInterval(a.createTime) : nil,
            hashtagNames: a.hashtags.isEmpty ? nil : a.hashtags,
            isAd: a.isAd ? true : nil)
        if item.play == nil, item.images.isEmpty { return nil }
        return item
    }

    private static func mapLiveCard(_ a: Aweme, rawData: String) -> DYAweme? {
        guard let obj = (try? JSONSerialization.jsonObject(with: Data(rawData.utf8))) as? [String: Any],
              (obj["status"] as? NSNumber)?.intValue == 2,
              let su = obj["stream_url"] as? [String: Any] else { return nil }
        var hls: [String: String] = [:]
        if let map = su["hls_pull_url_map"] as? [String: Any] {
            for (k, v) in map { if let s = v as? String, !s.isEmpty { hls[k] = s } }
        }
        if hls.isEmpty, let u = su["hls_pull_url"] as? String, !u.isEmpty {
            hls[(su["default_resolution"] as? String) ?? "HD1"] = u
        }
        var flv: [String: String] = [:]
        if let map = su["flv_pull_url"] as? [String: Any] {
            for (k, v) in map {
                // 只留明确 H.264 的 FLV（与网页源 compatibleLiveFLV 同口径的保守版）
                if let s = v as? String, !s.isEmpty, !s.lowercased().contains("h265"),
                   !s.lowercased().contains("bytevc") {
                    flv[k] = s
                }
            }
        }
        guard !hls.isEmpty || !flv.isEmpty else { return nil }
        let owner = obj["owner"] as? [String: Any] ?? [:]
        func str(_ d: [String: Any], _ k: String) -> String {
            if let s = d[k] as? String { return s }
            if let n = d[k] as? NSNumber { return n.stringValue }
            return ""
        }
        func firstURL(_ d: [String: Any], _ k: String) -> String? {
            ((d[k] as? [String: Any])?["url_list"] as? [Any])?.first as? String
        }
        let roomID = str(obj, "id_str").isEmpty ? str(obj, "id") : str(obj, "id_str")
        guard !roomID.isEmpty else { return nil }
        let ownerName = str(owner, "nickname")
        let rdTitle = str(obj, "title")
        let generic = rdTitle.isEmpty || rdTitle.hasSuffix("正在直播")
        let title = (generic && !a.desc.isEmpty) ? a.desc
            : (!rdTitle.isEmpty ? rdTitle : (!a.desc.isEmpty ? a.desc : ownerName + " 正在直播"))
        let portrait = (su["stream_orientation"] as? NSNumber)?.intValue != 2
        let cover = firstURL(obj, "cover")
        let stats = obj["stats"] as? [String: Any] ?? [:]
        let viewers = str(stats, "user_count_str").isEmpty
            ? (str(obj, "user_count_str").isEmpty ? str(obj, "user_count") : str(obj, "user_count_str"))
            : str(stats, "user_count_str")
        let followInfo = owner["follow_info"] as? [String: Any] ?? [:]
        let ownerFollow = (followInfo["follow_status"] as? NSNumber)?.intValue ?? 0
        let ownerUID = str(owner, "id_str").isEmpty ? str(owner, "id") : str(owner, "id_str")
        let live = DYAweme.FeedLive(
            roomID: roomID,
            webRid: str(owner, "web_rid").isEmpty ? str(obj, "web_rid") : str(owner, "web_rid"),
            title: title,
            owner: ownerName,
            avatar: firstURL(owner, "avatar_thumb"),
            cover: cover,
            viewers: viewers,
            hls: hls,
            flv: flv,
            portrait: portrait,
            def: su["default_resolution"] as? String,
            ownerSec: str(owner, "sec_uid").isEmpty ? nil : str(owner, "sec_uid"),
            ownerUID: ownerUID.isEmpty ? nil : ownerUID,
            ownerFollow: ownerFollow)
        return DYAweme(
            id: "live_" + roomID,
            desc: title,
            width: portrait ? 1080 : 1920,
            height: portrait ? 1920 : 1080,
            duration: 0,
            play: nil,
            cover: cover,
            images: [],
            author: DYAweme.Author(name: ownerName, avatar: live.avatar,
                                   secUid: live.ownerSec, uid: live.ownerUID, follow: ownerFollow),
            stats: DYAweme.Stats(digg: 0, comment: 0, collect: 0, share: 0),
            music: "",
            userDigged: 0,
            isCollect: 0,
            awemeType: 101,
            live: live)
    }

    // MARK: 选档（与网页源 JS 同口径）

    private static func pickPlay(_ urls: [String]) -> String? {
        urls.first { !$0.contains("/aweme/v1/play/") } ?? urls.first
    }

    private static func pickRedirect(_ urls: [String]) -> String? {
        urls.first { $0.contains("/aweme/v1/play/") }
    }

    private static func resOf(_ r: BitRate) -> Int {
        let w = r.playAddr.width, h = r.playAddr.height
        if w != 0, h != 0 { return Int(min(w, h)) }
        // 档名两种：normal_540_0 / 540_3_1、1080_1_1
        for part in r.gearName.split(separator: "_") {
            if part.count >= 3, part.count <= 4, let n = Int(part) { return n }
        }
        return 0
    }

    /// dash 档只有画面没声音；档名末位 _2 是 ByteVC2，iPhone 解不了。
    private static func withAudio(_ r: BitRate) -> Bool {
        (r.format.isEmpty || r.format == "mp4") && !r.gearName.hasSuffix("_2")
    }

    private static func weakGear(_ r: BitRate) -> Bool {
        let name = r.gearName.lowercased()
        return (name.contains("adapt_lowest") || name.contains("lower")) && resOf(r) <= 1080
    }

    private static func usableRates(_ v: Video) -> [BitRate] {
        v.bitRates.filter { withAudio($0) && !$0.playAddr.urls.isEmpty }
    }

    private static func bestRate(_ v: Video) -> BitRate? {
        usableRates(v).filter { !weakGear($0) }.max {
            Double($0.bitRate) * ($0.isH265 != 0 ? 1.4 : 1)
                < Double($1.bitRate) * ($1.isH265 != 0 ? 1.4 : 1)
        }
    }

    private static func fastRate(_ v: Video) -> BitRate? {
        usableRates(v).filter { resOf($0) >= 540 }.min { $0.bitRate < $1.bitRate }
    }

    private static func saverRate(_ v: Video) -> BitRate? {
        usableRates(v).filter {
            resOf($0) >= 540 && !$0.gearName.lowercased().contains("adapt_lowest")
                && !$0.gearName.lowercased().contains("lower")
        }.min { $0.bitRate < $1.bitRate }
    }

    private static func gearList(_ v: Video) -> [DYAweme.Gear]? {
        var best: [Int: (score: Double, url: String)] = [:]
        for r in usableRates(v) where !weakGear(r) {
            let res = resOf(r)
            guard res != 0,
                  let url = pickRedirect(r.playAddr.urls) ?? pickPlay(r.playAddr.urls) else { continue }
            let score = Double(r.bitRate) * (r.isH265 != 0 ? 1.4 : 1)
            if best[res] == nil || score > best[res]!.score {
                best[res] = (score, url)
            }
        }
        let gears = best.map { DYAweme.Gear(res: $0.key, url: $0.value.url) }
            .sorted { $0.res > $1.res }
        return gears.isEmpty ? nil : gears
    }
}
