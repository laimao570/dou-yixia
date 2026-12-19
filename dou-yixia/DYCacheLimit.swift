import Foundation
import Synchronization
import WebKit

/// 缓存上限：视频缓存 + 图片 / 消息预览 + 网页数据（即「清理缓存」会清掉的那部分）合计不超过设定值。
/// 不含离线视频（用户主动保存的）和诊断日志。超出时依次回收：看过 / 最早的视频缓存 → 其余可再生的图片和网页缓存。
enum DYCacheLimit {
    static let key = "douyixia_cache_limit_mb_v1"
    /// 单位 MB，0 = 不限制。512 MB 档给空间紧的手机：超大的长视频边下边播会被提前回收，重看时要重下
    static let options = [512, 1024, 2048, 5120, 10240, 0]
    static let defaultMB = 1024
    /// 定期检查间隔（秒）
    static let interval = 300

    static var storedMB: Int {
        UserDefaults.standard.object(forKey: key) as? Int ?? defaultMB
    }

    static var limitBytes: Int64? {
        let mb = storedMB
        return mb > 0 ? Int64(mb) << 20 : nil
    }

    /// 视频缓存自身的字节上限：与总上限相同，不限制时只受条数和单条大小约束
    static var videoBytes: Int {
        limitBytes.map { Int($0) } ?? Int.max
    }

    static func title(_ mb: Int) -> String {
        switch mb {
        case 0: "不限制"
        case let m where m % 1024 == 0: "\(m / 1024) GB"
        default: "\(mb) MB"
        }
    }

    /// 超出上限的字节数；不限制或没超返回 0
    nonisolated static func excess(used: Int64, limit: Int64?) -> Int64 {
        guard let limit else { return 0 }
        return max(0, used - limit)
    }

    private static let running = Mutex(false)

    /// 超限就回收到上限以内。重复调用安全：同一时间只跑一个。
    @MainActor
    static func enforce() async {
        guard let limit = limitBytes else { return }
        guard running.withLock({ busy in
            if busy { return false }
            busy = true
            return true
        }) else { return }
        defer { running.withLock { $0 = false } }

        func over() async -> Int64 {
            excess(used: (try? await DYStorageFiles.shared.cacheBytes()) ?? 0, limit: limit)
        }
        var need = await over()
        guard need > 0 else { return }
        let start = need

        await Task.detached(priority: .utility) { DYStreamStore.shared.trim(keepBytes: 0) }.value
        need = await over()
        if need > 0 {
            // 网页的磁盘缓存可再生（不含登录 cookie），先于已下好的视频清
            await clearWebCaches()
            need = await over()
        }
        if need > 0 {
            _ = await DYVideoCache.shared.shrink(freeing: need)
            need = await over()
        }
        if need > 0 {
            _ = await ImageCache.shared.clear()
            _ = await DYChatImageCache.shared.clear()
            _ = await DYChatSnapshotCache.shared.clear()
            URLCache.shared.removeAllCachedResponses()
            await WKWebsiteDataStore.default().removeData(
                ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache],
                modifiedSince: .distantPast
            )
            need = await over()
        }
        DYLiveModel.log("DDCACHE limit=\(limit >> 20)MB over=\(start >> 20)MB left=\(need >> 20)MB")
    }

    /// 隐藏签名页 / 消息页的网页缓存：只清磁盘缓存和网页自己缓的视频，不动 cookie 和本地存储（登录态在那）
    @MainActor
    static func clearWebCaches() async {
        await WKWebsiteDataStore.default().removeData(
            ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeFetchCache],
            modifiedSince: .distantPast
        )
        await Task.detached(priority: .utility) {
            let media = FileManager.default.temporaryDirectory.appendingPathComponent("WebKit/MediaCache", isDirectory: true)
            _ = DYStorageFiles.removeIfPresent(media)
        }.value
    }

    /// 进后台时顺手收一次。第十九轮追加：退出动画期间不做清理（WK 缓存清理要走
    /// WebKit 进程 IPC、enforce 要遍历缓存目录，和退出动画抢 CPU/IO 是退出卡顿来源之一）——
    /// 先等退出动画落定再收；网页缓存每小时最多清一次，不必每次退出都清。
    @MainActor
    static func trimOnBackground() async {
        try? await Task.sleep(for: .seconds(1.2))
        guard !Task.isCancelled else { return }
        let lastKey = "douyixia_webcache_trim_at_v1"
        let last = UserDefaults.standard.double(forKey: lastKey)
        if Date().timeIntervalSince1970 - last > 3600 {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastKey)
            await clearWebCaches()
        }
        await Task.detached(priority: .utility) { DYStreamStore.shared.trim() }.value
        await enforce()
    }

    /// 启动后和之后每隔一段时间检查一次
    @MainActor
    static func startMonitoring() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(60))
            while !Task.isCancelled {
                await enforce()
                try? await Task.sleep(for: .seconds(interval))
            }
        }
    }
}
