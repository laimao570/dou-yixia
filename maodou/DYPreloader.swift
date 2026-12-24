// 猫抖双包预热池：从 DouyinFeedView.swift 拆出（借鉴 Moumusic 拆文件/状态隔离），行为不变。
import AVFoundation
import Foundation

// MARK: - 预加载（抖音同款：提前缓冲后面几条）

/// 当前条后面 N 条提前建好 AVPlayer 并缓冲开头几秒（不出声、不播放），滑到时页面直接接管 → 秒开。
/// 封面同时预取。窗口外的立即释放（硬解码会话有限，不能无限开）。
@MainActor
final class DYPreloader {
    /// 播放当前条时，后面 3 条已经建好播放器并开始取开头几秒，划过去直接起播。
    /// 上限原来 5 条：每多一个 AVPlayerItem 就多一份缓冲、一路解码会话和一路下载，
    /// 5 条同时预热会跟正在播的这条抢带宽/CPU，是滑动卡顿和发热的来源之一。
    /// 借鉴 Moumusic 的预加载克制：只备当前+相邻，3 条足够秒开（划得再快也是一条条划）。
    /// 发热按档位降（serious 2、critical 1），蜂窝按流量策略降。
    static let maxPlayers = 3
    static var ahead: Int {
        // 对照用：DOUYIXIA_PRELOAD=<条数> 临时改预热条数；没设时行为不变
        if let n = ProcessInfo.processInfo.environment["DOUYIXIA_PRELOAD"].flatMap(Int.init), n >= 0 { return min(maxPlayers, n) }
        // iOS 15 性能降级：旧系统最多预热 2 条、低内存 1 条（DDCompatPerf）
        return DDCompatPerf.preloadCap(min(maxPlayers, DYNetPolicy.current.preload))
    }
    /// 最近几条做「预解码首帧 + preroll」（更远的只备播放器）；但**数据一到就登记可播**，
    /// 这样「下一条没加载好就滑不动」不会变成每次都要滑两次
    /// 只给紧挨着的下一条预解码首帧（preroll 会把解码器跑起来）；再往后的只备好数据，划到前一条时自然轮到它。
    /// 以前 5 条都 preroll = 屏外同时开着好几个解码器（抖音做法：只解码可见页 + 下一页）
    static let prerollAhead = 1
    private var players: [String: AVPlayer] = [:]
    private var handedOut: Set<String> = []
    private var obs: [String: NSKeyValueObservation] = [:]
    /// 当前预热窗口里的条目（页面归还播放器时用来判断还要不要留着）
    private var window: [String: DYAweme] = [:]
    private var last: (items: [DYAweme], index: Int, localOnly: Bool)?
    /// 分帧预热的批次号。滑走/清理后旧批次必须作废，否则会把已经不在窗口里的条目又建回来。
    private var prepGeneration = 0
    /// 连续预热失败（双重重试都挂）时临时缩小窗口：网络已经被几条同时预热拖垮时，
    /// 再硬顶 5 条只会让正在播的这条也超时。60 秒内 2 次失败 → 2 分钟内只预热 2 条。
    private var failureTimes: [Date] = []
    /// 列表播放页关闭后永久停用：迟到的归还/预热不再把播放器塞回已清理的池子
    private var closed = false
    /// 全局只保留一个活跃预热池：主页池还占着解码会话时列表页再开一个，
    /// 反复进出历史/喜欢/收藏/作品会叠加解码器与缓冲，内存被系统杀掉卡退。
    private final class WeakBox { weak var value: DYPreloader?; init(_ v: DYPreloader) { value = v } }
    private static var registry: [ObjectIdentifier: WeakBox] = [:]
    private func becomeActivePool() {
        let me = ObjectIdentifier(self)
        for (key, box) in Self.registry where key != me {
            if let other = box.value { other.clear() } else { Self.registry[key] = nil }
        }
        Self.registry[me] = WeakBox(self)
    }
    /// 列表页销毁时调用：清理并停用，之后 update/giveBack 一律拒绝
    func close() { closed = true; clear() }
    private var penaltyUntil: Date?
    #if DEBUG
    var disabled = ProcessInfo.processInfo.environment["WUWEI_DEBUG_DOUYIN_NOPRELOAD"] == "1"
    #else
    let disabled = false
    #endif

    func update(_ items: [DYAweme], current index: Int, localOnly: Bool = false) {
        guard !disabled, !closed, items.indices.contains(index) else { return }
        becomeActivePool()
        // 同一条视频上的重复调用什么也不做：分页器每次重算几何都会调到，
        // 以前每帧都重建窗口数组、Set 和播放器字典。
        // 去重签名要带上预热窗口的 id：重排/过滤后当前条和总条数没变、但后面顺序变了时，
        // 只比当前条会误判没变化，仍按旧窗口预热（新下一条没备好、旧播放器占资源）
        if let last, last.index == index, last.items.count == items.count,
           last.localOnly == localOnly, last.items[index].id == items[index].id,
           last.items.dropFirst(index + 1).prefix(Self.ahead).map(\.id)
               == items.dropFirst(index + 1).prefix(Self.ahead).map(\.id) { return }
        let th = ProcessInfo.processInfo.thermalState
        var ahead = th == .critical ? 1 : (th == .serious ? min(2, Self.ahead) : Self.ahead)
        if let until = penaltyUntil, until > Date() { ahead = min(ahead, 2) }
        // 当前这条也登记进边下边播：没预热到的当前条以前直接在线播，播放器会满速把整条拉完，
        // 下载不跟播放进度走（日志里一半以上的当前条走的是 https 直连）
        let cur = items[index]
        if cur.images.isEmpty, DYVideoCache.localURL(cur.id) == nil, let u = cur.play.flatMap(URL.init(string:)), !u.isFileURL {
            DYStreamStore.shared.register(cur, remote: u)
        }
        let lo = index + 1, hi = min(items.count - 1, index + ahead)
        let window = lo <= hi ? Array(items[lo...hi]) : []
        let ids = Set(window.map(\.id))
        self.window = Dictionary(window.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        last = (items, index, localOnly)
        // 下一条/下下条标成高优先级下载：它们可以抢预热，但不能抢当前条。
        if index + 1 < items.count {
            DYStreamStore.shared.setNext(Array(items[(index + 1)...].prefix(2).map(\.id)))
        } else {
            DYStreamStore.shared.setNext([])
        }
        // 离开窗口的：释放没被领走的；已领走的只要离当前 ≥2 条就不再记账（页面已经销毁）
        // 第十九轮追加：释放（pause+replaceCurrentItem(nil) 拆解码会话）推迟到滑动落定后，
        // 不在换条那一帧和起播抢主线程；延后期间又滑回来进了窗口的就不释放。
        let leaving = players.filter { !ids.contains($0.key) }
        if !leaving.isEmpty {
            Task { @MainActor [weak self] in
                try? await ddSleep(milliseconds: Double(400))
                guard let self else { return }
                for (id, p) in leaving where self.window[id] == nil && self.players[id] === p {
                    self.release(id, p)
                }
            }
        }
        let near = Set(items[max(0, index - 1)...min(items.count - 1, index + 1)].map(\.id))
        handedOut = handedOut.filter { near.contains($0) || ids.contains($0) }
        retried = retried.filter { near.contains($0) || ids.contains($0) }   // 长刷不累积
        let pending = window.filter { players[$0.id] == nil && !handedOut.contains($0.id) }
        guard !pending.isEmpty else { return }
        prepGeneration &+= 1
        let generation = prepGeneration
        let nextID = index + 1 < items.count ? items[index + 1].id : nil
        // 紧挨着的下一条当帧建好（下一帧就可能要播）；后面几条分帧建。
        // 一次 update 里连建 5 个 AVPlayerItem 会在滑动那一帧集中做 IO 和对象初始化，
        // 分帧后每帧只干一个，滑走前的批次号作废，不会把旧窗口的条目又建回来。
        for a in pending where a.id == nextID {
            prepare(a, items: items, index: index, window: window, localOnly: localOnly)
        }
        let deferred = pending.filter { $0.id != nextID }
        guard !deferred.isEmpty else { return }
        Task { @MainActor [weak self] in
            for a in deferred {
                try? await ddSleep(milliseconds: Double(120))  // 错峰拉开：滑动动画期间不连建播放器抢帧
                // 还在滑/收尾就继续等：建 AVPlayerItem 的 IO 与解码会话初始化不撞分页帧
                while DDScrollGate.shared.paging {
                    try? await ddSleep(milliseconds: Double(150))
                    guard !Task.isCancelled else { return }
                }
                guard let self, self.prepGeneration == generation,
                      self.window[a.id] != nil, self.players[a.id] == nil,
                      !self.handedOut.contains(a.id) else { continue }
                self.prepare(a, items: items, index: index, window: window, localOnly: localOnly)
            }
        }
    }

    /// 建一个预热播放器。只由 update()（含它的分帧批次）调用。
    private func prepare(_ a: DYAweme, items: [DYAweme], index: Int,
                         window: [DYAweme], localOnly: Bool) {
        guard a.images.isEmpty, let s = a.play, let url = URL(string: s) else {
            for c in a.images.prefix(4).compactMap(URL.init(string:)) {
                Task(priority: .utility) { _ = await ImageCache.shared.loadThumb(c, maxPixel: 900) }
            }
            // 图文没有视频要解码，直接算「可播」，否则分页器会一直把它拦下（图文页根本划不过去）
            DYReadiness.mark(a.id)
            return
        }
        let local = DYVideoCache.localURL(a.id)
        if localOnly, local == nil {
            DYReadiness.mark(a.id)
            return
        }
        // 边下边播：预热的条经 ddstream 只取开头几秒（DYStreamPlan.horizon），划到才继续往后下
        let asset = local.map { AVURLAsset(url: $0) } ?? DYStream.asset(for: a, remote: url)
        let item = AVPlayerItem(asset: asset)
        // 紧挨着的下一条留 12 秒：够起播，又不会让播放器一路要到前瞻之外
        // （0 = 交给系统时，它会拼命往后要，被 ddstream 拦下就 park，划过去反而更慢）。
        // 再后面的留 8 秒，省流量（实际下多少仍由 ddstream 的允许范围决定）。
        item.preferredForwardBufferDuration = index + 1 < items.count && a.id == items[index + 1].id ? 10 : 6
        let p = AVPlayer(playerItem: item)
        p.isMuted = true
        p.automaticallyWaitsToMinimizeStalling = true
        players[a.id] = p
        DDAudioPreloadPool.shared.prewarm(id: a.id, asset: asset, item: item)
        // 数据一到位就登记「可播」——分页器据此放行（这里是预热池，跟页面挂没挂载无关，
        // 所以窗口内的条目在滑到之前就已经是 ready 了）
        let nearIndex = window.firstIndex(where: { $0.id == a.id }) ?? 0
        obs[a.id] = item.observe(\.status, options: [.new]) { [weak self, weak p] it, _ in
            if it.status == .failed {
                // 预热失败
                let e = it.error as NSError?
                let src = (it.asset as? AVURLAsset)?.url
                DYLiveModel.log("DDPRELOADFAIL \(a.id.suffix(6)) local=\(src?.isFileURL ?? false) err=\(e?.domain ?? "-")/\(e?.code ?? 0) under=\((e?.userInfo[NSUnderlyingErrorKey] as? NSError).map { "\($0.domain)/\($0.code)" } ?? "-")")
                if localOnly {
                    DYReadiness.mark(a.id)
                } else {
                    DispatchQueue.main.async { [weak self, weak p] in
                        guard let self, let p, self.players[a.id] === p else { return }
                        self.retry(a, remote: url, wasLocal: src?.isFileURL ?? false)
                    }
                }
                return
            }
            guard it.status == .readyToPlay else { return }
            DYReadiness.mark(a.id)
            // 最近的几条再补一次 preroll，把首帧解码出来，滑过去就是真画面
            if nearIndex < Self.prerollAhead {
                DispatchQueue.main.async { p?.preroll(atRate: 1) { _ in } }
            }
        }
        if let c = a.cover.flatMap(URL.init(string:)) {
            // 封面类黑边填充：预热时顺手把封面色 / 模糊图算好缓存，页面出现时同步取到
            let art = DYLetterboxFill.on
            Task(priority: .utility) { if art { _ = await DYCoverArt.load(c) } else { _ = await ImageCache.shared.loadThumb(c, maxPixel: 900) } }
        }
        // 头像预取（Moumusic 式图片预取计划）：右侧按钮列头像只有 48pt，
        // 提前按 144px 下采样备好，滑到这一页时同步命中、不现解码原图。
        if let avatar = a.author.avatar.flatMap(URL.init(string:)) {
            Task(priority: .utility) { _ = await ImageCache.shared.loadThumb(avatar, maxPixel: 144) }
        }
    }

    /// 页面起播时来领；领走后由页面负责释放
    func take(_ id: String) -> AVPlayer? {
        guard let p = players[id] else { return nil }
        // 失败的预热播放器不交给页面（交出去页面就拿着一个坏播放器等超时）
        if p.currentItem?.status == .failed { return nil }
        players.removeValue(forKey: id)
        obs.removeValue(forKey: id)?.invalidate()
        handedOut.insert(id)
        return p
    }

    /// 页面还没轮到播就被回收（惰性分页只留屏幕上那一两页）：把领走的播放器还回来，不销毁。
    /// 以前页面一回收播放器就跟着销毁，而这里还记着「已交给页面」不再重建 →
    /// 这条永远等不到「可播」，上滑被拦 3 次才放行（真机日志：刚启动时最常见）。
    /// 返回 false = 不收（已经不在预热窗口 / 播放器坏了），由页面自己销毁。
    func giveBack(_ id: String, _ p: AVPlayer) -> Bool {
        let wasOut = handedOut.remove(id) != nil
        guard !disabled, !closed, window[id] != nil, players[id] == nil,
              let item = p.currentItem, item.status != .failed,
              last?.localOnly != true || (item.asset as? AVURLAsset)?.url.isFileURL == true else {
            // 页面那份没了、这里也没有：窗口内的重新备一份
            if wasOut, window[id] != nil, players[id] == nil {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let last = self.last, self.window[id] != nil else { return }
                    self.update(last.items, current: last.index, localOnly: last.localOnly)
                }
            }
            return false
        }
        p.pause()
        p.isMuted = true
        item.preferredForwardBufferDuration = 6   // 归还池中别再按播放档往前下，抢当前条带宽
        players[id] = p
        if item.status == .readyToPlay {
            DYReadiness.mark(id)
        } else {
            obs[id] = item.observe(\.status, options: [.new]) { [weak self, weak p] it, _ in
                if it.status == .readyToPlay { DYReadiness.mark(id) }
                else if it.status == .failed {
                    DispatchQueue.main.async { [weak self, weak p] in
                        guard let self, let p, self.players[id] === p else { return }
                        self.retryReturned(id, player: p)
                    }
                }
            }
        }
        return true
    }

    private func retryReturned(_ id: String, player: AVPlayer) {
        if last?.localOnly == true {
            DYReadiness.mark(id)
            return
        }
        guard let a = window[id], let s = a.play, let url = URL(string: s) else { return }
        retry(a, remote: url, wasLocal: (player.currentItem?.asset as? AVURLAsset)?.url.isFileURL ?? false)
    }

    func clear() {
        prepGeneration &+= 1   // 作废还没跑完的分帧预热
        for (id, p) in players { release(id, p) }
        DDAudioPreloadPool.shared.clear()
        handedOut.removeAll()
        retried.removeAll()
        window = [:]
        last = nil
    }

    /// 预热失败只重试一次：本地文件坏了就改用在线地址，在线失败就再建一次
    private var retried: Set<String> = []
    private func retry(_ a: DYAweme, remote: URL, wasLocal: Bool) {
        guard let old = players[a.id], !retried.contains(a.id) else { return }
        retried.insert(a.id)
        release(a.id, old)
        // 重试一律直连在线地址（ddstream 出问题时的退路）
        let item = AVPlayerItem(asset: DYMedia.asset(remote))
        item.preferredForwardBufferDuration = 15
        let p = AVPlayer(playerItem: item)
        p.isMuted = true
        p.automaticallyWaitsToMinimizeStalling = true
        players[a.id] = p
        obs[a.id] = item.observe(\.status, options: [.new]) { [weak self, weak p] it, _ in
            if it.status == .failed {
                DYLiveModel.log("DDPRELOADFAIL2 \(a.id.suffix(6)) err=\((it.error as NSError?).map { "\($0.domain)/\($0.code)" } ?? "-")")
                // 两次都不行就别拦着用户了，放行给页面自己处理
                DYReadiness.mark(a.id)
                DispatchQueue.main.async { self?.noteFailure() }
                return
            }
            guard it.status == .readyToPlay else { return }
            DYReadiness.mark(a.id)
            DispatchQueue.main.async { p?.preroll(atRate: 1) { _ in } }
        }
        DYLiveModel.log("DDPRELOADRETRY \(a.id.suffix(6)) wasLocal=\(wasLocal) → 在线")
    }

    /// 预热连续失败：把窗口缩到 2 条，避免几条一起超时把正在播的这条也拖下水。
    private func noteFailure() {
        let now = Date()
        failureTimes = failureTimes.filter { now.timeIntervalSince($0) < 60 } + [now]
        guard failureTimes.count >= 2 else { return }
        failureTimes.removeAll()
        penaltyUntil = now.addingTimeInterval(120)
        DYLiveModel.log("DDPRELOADPENALTY 2 次预热失败，120 秒内只预热 2 条")
    }

    private func release(_ id: String, _ p: AVPlayer) {
        // 播放器都被释放了，就别再说它「可播」（否则分页器会放行到一条其实没准备好的）
        if !handedOut.contains(id) { DYReadiness.clear(id) }
        obs.removeValue(forKey: id)?.invalidate()
        DDAudioPreloadPool.shared.discard(id: id)
        p.pause()
        p.replaceCurrentItem(with: nil)
        players[id] = nil
    }
}
