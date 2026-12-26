// 猫抖双包：抖音第三方客户端。数据走抖音网页端接口，界面 / 播放全原生。
// - 一个看不见的 WKWebView（电脑版 UA）挂在抖音页面上，只当「签名代理」：在页面里发 XHR，
//   抖音自己的安全 SDK 自动补 a_bogus 等签名，签名算法跟着官方更新走，我们不用逆向。
// - 登录态与「网页版」共用 WKWebsiteDataStore.default()，在网页版登录后原生模式即带账号。
// - 推荐流：GET /aweme/v1/web/tab/feed/（网页首页「推荐」竖屏流，不用精选 module/feed）；
//   播放用 /aweme/v1/play/ 链接（302 到 CDN mp4，不需要 cookie，系统播放器直接播）。
// - 评论：GET /aweme/v1/web/comment/list/。
import QuartzCore
import SwiftUI
import Combine
import WebKit
import AVFoundation

// MARK: - 签名代理（隐藏网页）

@MainActor
final class DouyinBridge: NSObject, ObservableObject, WKNavigationDelegate {
    @Published private(set) var ready = false
    /// 签名完成：签名页已加载、安全 SDK 已接管 XHR+fetch、本页登录凭证已刷新（/passport/token/beat/web）。
    /// 没完成前不许发评论。
    @Published private(set) var signReady = false
    /// 这一轮签名从什么时候开始（倒计时用）
    @Published private(set) var signStartedAt = Date()
    private var signGen = 0
    private var signPreparing = false
    /// 只在 `reload` 推进。界面用它清掉上一账号的关注直播，不代表登录态本身。
    @Published private(set) var followSession = 0
    @Published private(set) var authorFollowStates: [String: Bool] = [:]

    func rememberFollow(_ author: DYAweme.Author, followed: Bool) {
        if let sec = author.secUid, !sec.isEmpty { authorFollowStates[sec] = followed }
        if let uid = author.uid, !uid.isEmpty { authorFollowStates[uid] = followed }
        DYFollowStateStore.remember(secUid: author.secUid, uid: author.uid, followed: followed)
    }
    let web: WKWebView
    private final class ReadyWait {
        let resume: () -> Void
        var done = false
        init(_ cont: CheckedContinuation<Void, Never>) { resume = { cont.resume() } }
        func finish() {
            guard !done else { return }
            done = true
            resume()
        }
    }
    private var readyWaiters: [ReadyWait] = []
    private var pageFailCount = 0

    private let startURL: URL
    private var liveContext: DouyinBridge?

    override convenience init() {
        self.init(startURL: URL(string: "https://www.douyin.com/jingxuan")!)
    }

    /// 主签名页（App 里第一个按默认地址建的桥）：转发面板的「复制短链」、收藏后的「加入收藏夹」这些没有直接拿到桥的地方用
    static weak var primary: DouyinBridge?

    init(startURL: URL) {
        self.startURL = startURL
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        // 隐藏签名页只要接口，不要视频：⚠️ 不能设 allowsInlineMediaPlayback=false——
        // 抖音页自动播放时会弹系统全屏播放器盖住整个原生界面（UI 测试实测）。改成允许内联 + 脚本禁掉所有媒体播放
        cfg.mediaTypesRequiringUserActionForPlayback = .all
        cfg.allowsInlineMediaPlayback = true
        cfg.allowsPictureInPictureMediaPlayback = false
        cfg.userContentController.addUserScript(WKUserScript(source: Self.noMediaJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        DYTrustLogin.install(in: cfg)   // 签名页上弹「是否保存登录信息？」也默认点「保存」
        DYLogoutBlock.install(in: cfg)  // 后台签名页无人操作，不许它自己调抖音登出
        DYKeyStateProbe.install(in: cfg, tag: "signer")
        DYWriteCapture.install(in: cfg)
        DYIMSendCapture.install(in: cfg)
        cfg.userContentController.addUserScript(WKUserScript(source: Self.beatWatchJS, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1200, height: 800), configuration: cfg)
        web.customUserAgent = DouyinWeb.userAgent
        super.init()
        web.navigationDelegate = self
        if Self.primary == nil, startURL.host == "www.douyin.com" { Self.primary = self }
        reload()
    }

    func reload() {
        #if DEBUG
        // Layout fixtures must not bootstrap the live website or share its request budget.
        if ProcessInfo.processInfo.environment["DOUYIXIA_HASHTAG_FIXTURE"] == "1" {
            ready = true
            // UI 测试：DOUYIXIA_SIGN_DELAY=<秒> 模拟签名还没完成，到点自动完成
            if let d = ProcessInfo.processInfo.environment["DOUYIXIA_SIGN_DELAY"].flatMap(Double.init), d > 0 {
                signReady = false
                signStartedAt = Date()
                UserDefaults.standard.set(d, forKey: Self.signSecsKey)
                Task { @MainActor in try? await ddSleep(seconds: Double(d)); self.signReady = true; DYLiveModel.log("DDSIGN ready fixture") }
            } else {
                signReady = true
            }
            return
        }
        #endif
        authorFollowStates = [:]
        // 登录态可能已换成别的账号：自己的 sec_uid 下次用到时重新读
        selfSecCache = nil
        selfProfileCache = nil
        followSessionCache.invalidate()
        followSession = followSessionCache.generation
        ready = false
        pageFailCount = 0
        markSignPending()
        web.load(URLRequest(url: startURL))
        liveContext?.reload()
    }

    /// 直播专区请求在 live.douyin.com 的网页 SDK 中发出，共享真实登录态，避免跨域签名/请求被拒。
    private func callLive(_ body: String, args: [String: Any]) async throws -> Data {
        if liveContext == nil {
            let context = DouyinBridge(startURL: URL(string: "https://live.douyin.com/")!)
            context.web.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
            web.superview?.addSubview(context.web)
            liveContext = context
        }
        guard let context = liveContext, context.web.superview != nil else { throw DYError.notReady }
        return try await context.call(body, args: args, attempts: 1)
    }

    // WebKit 在后台回收页面后可以自行载入新文档，未必经过 reload()。
    // 新文档实际提交、替换旧页面时才把就绪状态失效（取消导航不影响仍在用的页面），
    // 旧页面的延迟回调靠 signGen 代次比对忽略，不再串扰新页。
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard startURL.host == "www.douyin.com" else { return }
        ready = false
        markSignPending()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let gen = signGen
        // 安全 SDK 在 load 之后还要初始化一小会儿
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
            guard let self, self.signGen == gen else { return }
            self.ready = true
            self.pageFailCount = 0
            self.releaseReadyWaiters()
            // 签名 SDK 完全挂好（XHR + fetch 都被接管）后再把整页 DOM 清空：隐藏页面不再持续渲染
            // （真机上 WebContent 曾占约 43% 一个核，手机发烫）。
            // 以前固定 1.2 秒就清：SDK 的 fetch 挂钩还没装上就被清掉，之后评论 POST 一律 200 空回执（发不出去）。
            Task { @MainActor in
                #if DEBUG
                if ProcessInfo.processInfo.environment["DOUYIXIA_HOOKPROBE"] == "1" {
                    DYLiveModel.log("DDHOOK start \(await self.writeHookState())")
                    if self.startURL.host == "www.douyin.com", !Self.hookProbeStarted {
                        Self.hookProbeStarted = true
                        Task { @MainActor in try? await Task.sleep(nanoseconds: 3_000_000_000); _ = await self.ensureWriteReady() }
                    }
                }
                #endif
                guard gen == self.signGen else { return }
                let hooked = await self.waitWriteHooks(seconds: 10)
                guard gen == self.signGen else { return }
                let state = await self.writeHookState()
                if hooked { await self.finishSigning(gen: gen) }
                guard gen == self.signGen else { return }
                self.web.evaluateJavaScript(Self.quietPageJS) { r, _ in
                    DYLiveModel.log("DDQUIET \(r.map { String(describing: $0) } ?? "nil") hooked=\(hooked) \(state) \(self.startURL.host ?? "")")
                }
                if DDPerfExperiment.on("SIGNFREEZE") {
                    self.web.evaluateJavaScript(DYChatWebSession.freezeJS) { r, _ in
                        DYLiveModel.log("DDPERF signer freeze \(r.map { String(describing: $0) } ?? "nil")")
                    }
                }
                if DDPerfExperiment.on("SIGNTINY") {
                    self.web.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
                    DYLiveModel.log("DDPERF signer tiny")
                }
            }
        }
    }

    #if DEBUG
    private static var hookProbeStarted = false
    #endif

    /// 记下本页登录凭证刷新（/passport/token/beat/web）完成的时间。只读 Resource Timing，不碰 XHR/fetch
    /// （否则会干扰「SDK 是否接管」的判断），不记 URL 参数和内容。
    static let beatWatchJS = #"""
    (() => { try { window.__ddBeatAt = 0;
      const seen = l => { for (const e of l) if (/\/passport\/token\/beat\/web/.test(e.name) && e.responseEnd > 0) window.__ddBeatAt = Date.now(); };
      new PerformanceObserver(x => seen(x.getEntries())).observe({ type: 'resource', buffered: true }); } catch (e) {} })();
    """#

    private func markSignPending() {
        signGen += 1
        signStartedAt = Date()
        if signReady { signReady = false }
    }

    /// 实测的签名耗时（秒，平滑后），给「约 N 秒」用；没有记录时按 12 秒估
    static let signSecsKey = DDBrand.key("sign_secs_v1")
    var signEstimateSecs: Double {
        let v = UserDefaults.standard.double(forKey: Self.signSecsKey)
        return v > 0 ? v : 12
    }
    /// 还要等几秒（至少 1；超过估计时返回 nil = 马上就好）
    func signSecondsLeft(now: Date = Date()) -> Int? {
        let left = signEstimateSecs - now.timeIntervalSince(signStartedAt)
        return left > 0.5 ? Int(left.rounded(.up)) : nil
    }

    /// 签名 SDK 挂好后，再等本页登录凭证刷新完（最多 12 秒，没等到也放行并记日志）
    private func finishSigning(gen: Int) async {
        guard startURL.host == "www.douyin.com", ready, gen == signGen, !signReady else { return }
        let t0 = Date()
        var beat = false
        while Date().timeIntervalSince(t0) < 12, gen == signGen {
            let at = (try? await web.evaluateJavaScript("window.__ddBeatAt || 0")) as? Double ?? 0
            if at > 0 { beat = true; break }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        guard gen == signGen else { return }
        if beat { try? await Task.sleep(nanoseconds: 500_000_000) }  // 给 SDK 一点时间把新凭证落盘
        guard gen == signGen, !signReady else { return }
        signReady = true
        #if DEBUG
        // 干跑抓包：签名页就绪后让网页「发」一条评论，但 DRYRUN 拦住不发出去，只记录安全 SDK 加的头
        if DYWriteCapture.dryRun, let aw = ProcessInfo.processInfo.environment["DOUYIXIA_CAPTURE_PUBLISH"], !aw.isEmpty {
            Task { @MainActor in
                _ = try? await self.call(Self.capturePublishJS, args: ["id": aw, "text": "dryrun", "reply": "0", "replyTo": "0",
                                                                     "imgUri": "", "imgW": "0", "imgH": "0", "imgFmt": ""], attempts: 1)
                // 用网页那条的同一秒时间戳算原生签名，便于逐字节比对
                await DYWriteCapture.logNative(path: "/aweme/v1/web/comment/publish", web: self.web, now: DYWriteCapture.lastWebTimestamp())
                DYLiveModel.log("DDCAPTURE publish dry-run done")
            }
        }
        #endif
        // 记下这次从开页到签名完成用了多久，下次的「约 N 秒」更准（新旧各半，限 3–30 秒）
        let took = min(max(Date().timeIntervalSince(signStartedAt), 3), 30)
        let old = UserDefaults.standard.double(forKey: Self.signSecsKey)
        UserDefaults.standard.set(old > 0 ? (old + took) / 2 : took, forKey: Self.signSecsKey)
        DYLiveModel.log("DDSIGN ready took=\(Int(took))s beat=\(beat ? 1 : 0) waitMs=\(Int(Date().timeIntervalSince(t0) * 1000))")
    }

    /// 用户点发送时签名还没完成：在后台把签名页准备好（挂钩没装上就重开），完成后 signReady 变 true
    func prepareSigning() async {
        guard !signReady, !signPreparing else { return }
        #if DEBUG
        if ProcessInfo.processInfo.environment["DOUYIXIA_HASHTAG_FIXTURE"] == "1" { return }
        #endif
        signPreparing = true
        defer { signPreparing = false }
        if await ensureWriteReady() { await finishSigning(gen: signGen) }
    }

    /// 页面安全 SDK 是否已同时接管 XHR 和 fetch（写接口签名靠它）
    private static let hookStateJS = #"""
    (() => { const n = f => { try { return !/native code/.test(f().toString()) } catch (e) { return false } };
      return 'a' + (typeof window.byted_acrawler !== 'undefined' ? 1 : 0) + 'x' + (n(() => XMLHttpRequest.prototype.send) ? 1 : 0)
        + 'f' + (n(() => window.fetch) ? 1 : 0); })()
    """#

    /// a1x1f1 = SDK 对象在、XHR 与 fetch 都已被接管
    func writeHookState() async -> String {
        ((try? await web.evaluateJavaScript(Self.hookStateJS)) as? String) ?? "?"
    }

    func writeHooksReady() async -> Bool { await writeHookState() == "a1x1f1" }

    @discardableResult
    func waitWriteHooks(seconds: Double) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await writeHooksReady() { return true }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return false
    }

    /// 写操作（发评论）前确认签名页完整：抖音安全 SDK 在 WKWebView 里每次加载不一定把 fetch 挂钩装上，
    /// 没装上的那一轮发评论会被抖音 200 空回执静默丢弃（真机日志：成功的发送全是 fetchHooked=true，失败的全是 false）。
    /// 这里只在发送前检查，没装全就重开签名页再等，最多 3 轮；不会重发已经发出的请求，所以不会重复评论。
    @discardableResult
    func ensureWriteReady() async -> Bool {
        // 原生登录的会话：写接口完全由 App 自己签名，不需要等网页签名页（以前这里会白等约 30 秒）
        if await MainActor.run(body: { DYNativeTicket.hasTicket }) { return true }
        await waitReady()
        if await waitWriteHooks(seconds: 2) { return true }
        for round in 1...3 {
            DYLiveModel.log("DDSEND rearm round=\(round) state=\(await writeHookState())")
            // 只重开签名页本身：不动直播页、不清关注缓存（reload() 会让界面以为换了账号）
            ready = false
            markSignPending()
            web.load(URLRequest(url: startURL))
            await waitReady()
            if await waitWriteHooks(seconds: 8) {
                DYLiveModel.log("DDSEND rearm ok round=\(round)")
                return true
            }
        }
        DYLiveModel.log("DDSEND rearm gave-up state=\(await writeHookState())")
        return false
    }

    /// 写请求被拒（403）后重开签名页一次，等挂钩装好再放行；原生登录的会话不经过签名页，直接放行。
    func rearmWritePage() async -> Bool {
        if await MainActor.run(body: { DYNativeTicket.hasTicket }) { return true }
        ready = false
        markSignPending()
        web.load(URLRequest(url: startURL))
        await waitReady()
        let ok = await waitWriteHooks(seconds: 8)
        DYLiveModel.log("DDSEND rearm-after-403 ok=\(ok)")
        return ok
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let s = action.request.url?.scheme?.lowercased() ?? ""
        decisionHandler(["http", "https", "about", "blob", "data"].contains(s) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        notePageLoadFailed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        notePageLoadFailed(error)
    }

    /// 首屏在权限弹窗期间失败时不要把 `waitReady` 挂死。取消（自己 reload 引起的 -999）忽略。
    private func notePageLoadFailed(_ error: Error) {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        DYLiveModel.log("DDPAGE fail code=\(ns.code) host=\(startURL.host ?? "")")
        guard !ready else { return }
        pageFailCount += 1
        if pageFailCount >= 3 { releaseReadyWaiters() }
    }

    /// 签名页还没就绪就再载一次。授权回到前台后调用，避免第一次加载失败后一直等不到 ready。
    func reloadIfStalled() {
        guard !ready else { return }
        pageFailCount = 0
        ready = false
        markSignPending()
        web.load(URLRequest(url: startURL))
        DYLiveModel.log("DDPAGE reload stalled host=\(startURL.host ?? "")")
    }

    private func releaseReadyWaiters() {
        let waiting = readyWaiters
        readyWaiters.removeAll()
        waiting.forEach { $0.finish() }
    }

    private func waitReady() async {
        if ready { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let wait = ReadyWait(cont)
            readyWaiters.append(wait)
            Task { @MainActor [weak self] in
                try? await ddSleep(seconds: Double(12))
                guard let self, !wait.done else { return }
                self.readyWaiters.removeAll { $0 === wait }
                wait.finish()
                DYLiveModel.log("DDPAGE wait-timeout host=\(self.startURL.host ?? "")")
            }
        }
    }

    /// 在抖音页面里发请求（页面 SDK 自动签名），JS 端把大 JSON 裁成精简结构再回传
    func call(_ body: String, args: [String: Any], attempts: Int = 3, forcePage: Bool = false) async throws -> Data {
        #if DEBUG
        if ProcessInfo.processInfo.environment["DOUYIXIA_HASHTAG_FIXTURE"] == "1" {
            throw DYError.bad("本地标签回归已禁用网络请求")
        }
        #endif
        let isWrite = DYNativeJS.isWrite(body)
        let hasNativeTicket = DYNativeTicket.hasTicket
        // 读脚本和原生登录的写脚本优先在原生引擎里跑；原生票据写失败时绝不回落到 Safari 网页，防止双端环境混用伤登录态
        if !forcePage, DYNative.enabled, let name = DYNativeJS.name(of: body) {
            let started = Date()
            if let s = await DYNativeJS.shared.run(prelude: Self.requestJS, body: body, args: args, name: name),
               let d = s.data(using: .utf8) {
                let blocked = await MainActor.run { DYNative.lastReadCaptcha.map { $0.at >= started } ?? false }
                if !blocked || DYNative.nativeOnly || (isWrite && hasNativeTicket) { return d }
                DYLiveModel.log("DDNATIVEJS captcha-fallback name=\(name) → page")
            } else if DYNative.nativeOnly || (isWrite && hasNativeTicket) {
                throw DYError.bad("原生接口失败：\(name)")
            }
        } else if !forcePage, DYNative.nativeOnly, !DYNativeJS.isPageOnly(body), !isWrite {
            // 这段脚本依赖网页（DOM / 页面 SDK），原生跑不了：只走原生模式下照实报出来
            let tag = body.range(of: #"/(aweme|webcast|web)/v\d/[a-zA-Z0-9_/]+"#, options: .regularExpression).map { String(body[$0]) } ?? "页面脚本"
            DYLiveModel.log("DDNATIVEJS needs-page \(tag)")
            throw DYError.bad("这项还没接原生：\(tag)")
        }
        await waitReady()
        var lastErr: Error = DYError.notReady
        for attempt in 0..<attempts {
            do {
                // 大响应（如消息列表 ~150KB）冷网络下求值慢，失败时记录真实错误码便于定位
                // 统一出口：脚本无论 return 字符串/对象/undefined/BigInt/循环对象，
                // 都在 JS 侧安全 stringify 成字符串再回 Swift。以前脚本直接把
                // undefined/函数等不支持的类型 return 给 callAsyncJavaScript，
                // WebKit 抛 javaScriptResultTypeIsUnsupported，英文原错直达界面（搜索综合页实测）。
                let wrapped = Self.safeStringifyJS + "const __ddOut = await (async () => {\n" + Self.requestJS + body + "\n})();"
                    + "return typeof __ddOut === 'string' ? __ddOut : ddStringify(__ddOut ?? null);"
                let r = try await web.callAsyncJavaScript(wrapped, arguments: args, contentWorld: .page)
                guard let s = r as? String, s != "null", let d = s.data(using: .utf8) else { throw DYError.bad("数据加载失败，请稍后重试") }
                return d
            } catch {
                // JS 原始错误（unsupported type / exception）只记日志，界面给中文重试提示
                if let wk = error as? WKError,
                   wk.code == .javaScriptResultTypeIsUnsupported || wk.code == .javaScriptExceptionOccurred {
                    lastErr = DYError.bad("数据加载失败，请稍后重试")
                } else { lastErr = error }
                DYLiveModel.log("DDCALL err code=\(String(describing: (error as? WKError)?.code)) \(error.localizedDescription) attempt=\(attempt)")
                try? await Task.sleep(nanoseconds: UInt64(600_000_000 * (attempt + 1)))
            }
        }
        throw lastErr
    }

    private var refreshIndex = 1
    /// 首次安装时间要固定：以前每次请求都用「现在-15分钟」，服务端会当成刚装的新设备，推荐偏冷启动内容
    static let installTime: Int = {
        let k = "douyin_install_time_v1"
        let v = UserDefaults.standard.integer(forKey: k)
        if v > 0 { return v }
        let now = Int(Date().timeIntervalSince1970)
        UserDefaults.standard.set(now, forKey: k)
        return now
    }()

    /// 观看上报：跟网页版一样，起播时报播放(aweme/stats)、登录时写观看历史(history/write)。
    /// 不上报，账号就学不到你在 猫抖双包里看了什么，推荐会和 App 越走越远。
    func reportWatch(_ a: DYAweme, preID: String?, preSeen: Bool) async {
        let d = try? await call(Self.watchJS, args: [
            "id": a.id, "type": String(a.awemeType ?? 0), "author": a.author.uid ?? "",
            "pre": preID ?? "", "seen": preSeen ? "1" : "0"], attempts: 1)
        #if DEBUG
        DYLiveModel.log("DDWATCH \(a.id) \(d.flatMap { String(data: $0, encoding: .utf8) } ?? "fail")")
        #endif
    }
    /// 自己的 sec_uid（拉「喜欢」列表要用）
    var selfSecCache: String?
    /// 自己资料缓存：发评论前不再每次多打一次资料请求（换号时与 sec 一起清）
    var selfProfileCache: DYUser?

    /// 后台「真人方式」评论页也用同一份：只要评论区，不要视频声音和全屏
    static var composerNoMediaJS: String { noMediaJS }

    private static let noMediaJS = """
    (() => {
      const P = HTMLMediaElement.prototype;
      P.play = function () { try { this.muted = true; this.pause(); } catch (e) {} return Promise.resolve(); };
      const V = HTMLVideoElement.prototype;
      // 签名页绝不能占用原生全屏播放器；部分网站会直接请求全屏而不调用 play()。
      V.webkitEnterFullscreen = V.webkitEnterFullScreen = function () {};
      for (const key of ['requestFullscreen', 'webkitRequestFullscreen', 'webkitRequestFullScreen']) {
        Element.prototype[key] = function () { return Promise.resolve(); };
      }
      const kill = () => document.querySelectorAll('video,audio').forEach(v => { try {
        v.muted = true; v.pause(); v.removeAttribute('autoplay'); v.preload = 'none';
        v.playsInline = true; v.setAttribute('playsinline', ''); v.setAttribute('webkit-playsinline', '');
      } catch (e) {} });
      const observe = () => {
        kill();
        if (document.documentElement) new MutationObserver(kill).observe(document.documentElement, { childList: true, subtree: true });
      };
      document.addEventListener('DOMContentLoaded', observe);
      if (document.documentElement) observe();
    })();
    """

    /// pullDown = 下拉刷新首批：传 pull_type=1 并把 refresh_index 复位，
    /// 告诉官方这是刷新而不是上拉续拉。以前刷新也走 pull_type=2，
    /// 官方按续拉回同一批头部内容，排除当前列表后被排空、误报刷新失败。
    func fetchFeed(pullDown: Bool = false) async throws -> (items: [DYAweme], hasMore: Bool) {
        if pullDown { refreshIndex = 1 } else { refreshIndex += 1 }
        #if DEBUG
        // 复现「开 App 时拉推荐失败」：前 N 次直接当网络失败（DOUYIXIA_FAIL_FEED=N）
        if let n = ProcessInfo.processInfo.environment["DOUYIXIA_FAIL_FEED"].flatMap(Int.init), refreshIndex <= n + 1 {
            DYLiveModel.log("DDFEED idx=\(refreshIndex) tab s=-1 signed=false len=0 more=false msg= (DOUYIXIA_FAIL_FEED)")
            throw DYError.blocked("HTTP -1")
        }
        #endif
        let args: [String: Any] = ["refresh": String(refreshIndex), "install": String(Self.installTime),
                                   "pull": pullDown ? "1" : (refreshIndex <= 2 ? "0" : "2")]
        let p = try JSONDecoder().decode(DYFeedPage.self, from: try await call(Self.tabFeedJS, args: args, attempts: 2))
        DYLiveModel.log("DDFEED idx=\(refreshIndex) \(p.diag ?? "-") more=\(p.hasMore) msg=\(p.msg ?? "-")")
        if let mix = p.mix { DYLiveModel.log("DDFEEDMIX idx=\(refreshIndex) \(mix)") }
        guard p.status == 200 else { throw DYError.blocked("HTTP \(p.status)") }
        if p.items.isEmpty, let m = p.msg, !m.isEmpty { throw DYError.blocked(m) }
        return (p.items, p.hasMore)
    }

    /// 真点赞 / 取消喜欢（网页签名 SDK 或原生票据签名，禁止静默吞掉 200 空回执）
    func digg(_ id: String, like: Bool, itemType: Int = 0) async throws -> DYActionResult {
        let nativeWrite = DYNativeTicket.hasTicket
        if !nativeWrite {
            guard await ensureWriteReady() else {
                #if DEBUG
                ddWrite("DDACT digg abort not-ready id=\(id) like=\(like) itemType=\(itemType)")
                #endif
                return .failed("签名页未就绪，点赞未发送")
            }
        }
        let args: [String: Any] = ["id": id, "type": like ? "1" : "0", "itemType": String(itemType)]
        func requestOnce() async throws -> DYDiggOutcome {
            let d = try await call(Self.diggJS, args: args, attempts: 1)
            let r = try JSONDecoder().decode(DYActionResp.self, from: d)
            #if DEBUG
            ddWrite("DDACT digg id=\(id) like=\(like) itemType=\(itemType) status=\(r.status) code=\(r.statusCode ?? -1) hooked=\(r.hooked.map { $0 ? 1 : 0 } ?? -1) bdt=\(r.bdt ?? 0) vp=\(r.verify != nil ? 1 : 0) msg=\(r.msg ?? "-")")
            #endif
            return DYDiggEvaluator.evaluate(r)
        }

        var outcome = try await requestOnce()
        if case .needsRearm(let why) = outcome {
            guard !nativeWrite, await rearmWritePage() else { return .failed(why) }
            outcome = try await requestOnce()
        }
        if case .needsVerify(let decision) = outcome {
            DYLiveModel.log("DDACT digg verify-required id=\(id) like=\(like)")
            switch await DYPassportVerify.run(decision: decision) {
            case .passed:
                if nativeWrite { await DYCookieJar.shared.pullFromWebKit(tag: "digg") }
                outcome = try await requestOnce()
            case .cancelled:
                return .failed("已取消身份验证")
            case .failed(let why):
                return .failed("身份验证没完成（\(why)）")
            }
        }
        switch outcome {
        case .ok: return .ok
        case .notLoggedIn: return .notLoggedIn
        case .needsVerify: return .failed("验证通过了，但抖音仍要求验证，请稍后再试")
        case .needsRearm(let why), .failed(let why): return .failed(why)
        }
    }

    /// 不感兴趣：网页版同一个接口（commit/dislike/item），抖音据此减少同类推荐
    func dislike(_ id: String) async throws -> DYActionResult {
        let d = try await call(Self.dislikeJS, args: ["id": id], attempts: 2)
        let r = try JSONDecoder().decode(DYActionResp.self, from: d)
        #if DEBUG
        ddWrite("DDACT dislike id=\(id) status=\(r.status) code=\(r.statusCode ?? -1) msg=\(r.msg ?? "-")")
        #endif
        return Self.interpret(r)
    }

    /// 统一解读：status_code 8 = 用户未登录；0 = 成功
    private static func interpret(_ r: DYActionResp) -> DYActionResult {
        if r.status == 200, (r.statusCode ?? 0) == 0 { return .ok }
        if r.statusCode == 8 || (r.msg ?? "").contains("未登录") { return .notLoggedIn }
        return .failed(r.msg?.isEmpty == false ? r.msg! : "HTTP \(r.status) / code \(r.statusCode ?? -1)")
    }

    /// 真收藏 / 取消收藏
    func favorite(_ id: String, add: Bool) async throws -> DYActionResult {
        #if DEBUG
        ddWrite("DDACT fav start id=\(id) add=\(add)")
        #endif
        let d = try await call(Self.favJS, args: ["id": id, "action": add ? "1" : "0"])
        #if DEBUG
        ddWrite("DDACT fav raw \(String(data: d, encoding: .utf8)?.prefix(200) ?? "-")")
        #endif
        let r = try JSONDecoder().decode(DYActionResp.self, from: d)
        #if DEBUG
        ddWrite("DDACT fav id=\(id) add=\(add) status=\(r.status) code=\(r.statusCode ?? -1) msg=\(r.msg ?? "-")")
        #endif
        return Self.interpret(r)
    }

    #if DEBUG
    /// 模拟器扫码登录：直接走抖音 SSO 的二维码接口，二维码存 Documents/qr.png，扫完自动跳 redirect 落 cookie
    func debugQRLogin() async {
        await waitReady()
        let getJS = #"""
        const r = await fetch('https://sso.douyin.com/get_qrcode/?service=' + encodeURIComponent('https://www.douyin.com') + '&need_logo=false&need_short_url=false&aid=6383&account_sdk_source=sso&language=zh', { credentials: 'include' });
        const t = await r.text();
        return t;
        """#
        guard let raw = try? await web.callAsyncJavaScript(getJS, arguments: [:], contentWorld: .page) as? String,
              let d = raw.data(using: .utf8),
              let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let data = j["data"] as? [String: Any],
              let b64 = data["qrcode"] as? String, let token = data["token"] as? String,
              let png = Data(base64Encoded: b64) else {
            DYLiveModel.log("DDQR get 失败 \((try? await web.callAsyncJavaScript(getJS, arguments: [:], contentWorld: .page)) as? String ?? "nil")")
            return
        }
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("qr.png")
        try? png.write(to: u)
        DYLiveModel.log("DDQR 二维码已生成 token=\(token.prefix(8))")
        let checkJS = #"""
        const r = await fetch('https://sso.douyin.com/check_qrconnect/?service=' + encodeURIComponent('https://www.douyin.com') + '&token=' + token + '&need_logo=false&aid=6383&account_sdk_source=sso&language=zh', { credentials: 'include' });
        return await r.text();
        """#
        for _ in 0..<100 {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let s = try? await web.callAsyncJavaScript(checkJS, arguments: ["token": token], contentWorld: .page) as? String,
                  let cd = s.data(using: .utf8), let cj = try? JSONSerialization.jsonObject(with: cd) as? [String: Any],
                  let dd = cj["data"] as? [String: Any] else { continue }
            let st = "\(dd["status"] ?? "?")"
            DYLiveModel.log("DDQR status=\(st)")
            if let redirect = dd["redirect_url"] as? String, let ru = URL(string: redirect), !redirect.isEmpty {
                DYLiveModel.log("DDQR 已确认，跳转落 cookie")
                web.load(URLRequest(url: ru))
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                reload()
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if let me = try? await selfProfile() { DYLiveModel.log("DDQR 登录成功 \(me.name)") }
                else { DYLiveModel.log("DDQR 跳转后仍未登录") }
                return
            }
            if st == "5" || st == "4" { DYLiveModel.log("DDQR 二维码过期"); return }
        }
    }

    /// 调试：把真机登录态导出 / 导入到模拟器（只在 DEBUG，本机两台设备之间搬，不上传）
    func debugExportCookies() async {
        let store = WKWebsiteDataStore.default().httpCookieStore
        let cs = await store.allCookies().filter { $0.domain.contains("douyin") }
        let arr: [[String: Any]] = cs.map { c in
            var p: [String: Any] = ["name": c.name, "value": c.value, "domain": c.domain, "path": c.path,
                                    "secure": c.isSecure, "httpOnly": c.isHTTPOnly]
            if let e = c.expiresDate { p["expires"] = e.timeIntervalSince1970 }
            return p
        }
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("dd-cookies.json")
        if let d = try? JSONSerialization.data(withJSONObject: arr) { try? d.write(to: u) }
        DYLiveModel.log("DDCK export \(arr.count) sessionid=\(cs.contains { $0.name == "sessionid" })")
    }

    func debugImportCookies() async {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("dd-cookies.json")
        guard let d = try? Data(contentsOf: u), let arr = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else {
            DYLiveModel.log("DDCK import 没有文件"); return
        }
        let store = WKWebsiteDataStore.default().httpCookieStore
        var n = 0
        for p in arr {
            var props: [HTTPCookiePropertyKey: Any] = [.name: p["name"] ?? "", .value: p["value"] ?? "",
                                                      .domain: p["domain"] ?? "", .path: p["path"] ?? "/"]
            if (p["secure"] as? Bool) == true { props[.secure] = "TRUE" }
            if (p["httpOnly"] as? Bool) == true { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
            if let e = p["expires"] as? Double { props[.expires] = Date(timeIntervalSince1970: e) }
            if let c = HTTPCookie(properties: props) { await store.setCookie(c); n += 1 }
        }
        try? FileManager.default.removeItem(at: u)
        DYLiveModel.log("DDCK import \(n)")
        reload()
        try? await Task.sleep(nanoseconds: 8_000_000_000)
        if let me = try? await selfProfile() { DYLiveModel.log("DDCK 登录成功 \(me.name)") } else { DYLiveModel.log("DDCK 导入后仍未登录") }
    }

    /// 探针：在签名页里跑一段 JS（可用 req/base/parse/first），返回字符串
    func probe(_ body: String) async -> String {
        (try? await call(body, args: [:])).flatMap { String(data: $0, encoding: .utf8) } ?? "ERR"
    }
    #endif

    /// 是否已登录（登录后推荐流才跟着账号走）
    func isLoggedIn() async -> Bool {
        // 原生开关：直接读共享 cookie 里的登录票据，不用等网页
        if DYNativeSwitch.loginCookie.on {
            let ok = await DYNativeCookies.loggedIn()
            DYLiveModel.log("DDACT login check native -> \(ok)")
            return ok
        }
        let r = try? await web.callAsyncJavaScript(Self.loginJS, arguments: [:], contentWorld: .page)
        let s = (r as? String) ?? ""
        #if DEBUG
        ddWrite("DDACT login check -> \(s)")
        #endif
        return s.contains("sessionid") || s == "1"
    }

    /// insert：要「插到最前」的评论 cid（逗号分隔，一级评论在前、楼中楼在后）。网页从消息点评论跳视频就是这么定位的，
    /// 实测传楼中楼 cid 时会把它的一级评论顶到第一条，并把那条回复放进 reply_comment。
    func fetchComments(_ id: String, cursor: Int, insert: String? = nil) async throws -> (items: [DYComment], cursor: Int, hasMore: Bool, total: Int) {
        // 原生签名直连：不等签名页就绪；拿不到再走网页
        if DYNative.enabled, let p = await DYNative.comments(id, cursor: cursor, insert: insert) { return p }
        if DYNative.nativeOnly { throw DYError.bad("原生接口失败：评论") }
        let d = try await call(Self.commentJS, args: ["id": id, "cursor": String(cursor), "ins": insert ?? ""])
        let p = try JSONDecoder().decode(DYCommentPage.self, from: d)
        guard p.status == 200 else { throw DYError.blocked("HTTP \(p.status)") }
        let withImg = p.items.filter { !($0.images ?? []).isEmpty }.count
        let withStk = p.items.filter { $0.sticker != nil }.count
        if withImg + withStk > 0 { DYLiveModel.log("DDCOMMENTIMG aweme=\(id) n=\(p.items.count) images=\(withImg) stickers=\(withStk)") }
        return (p.items, p.cursor, p.hasMore, p.total)
    }

    private var liveMaxTime = "0"
    private var liveOffset = 0
    private var liveCursorGeneration = UUID()

    /// 关注的主播里正在直播的。列表只带展示信息；播放地址等选中单个主播再解析。
    func fetchFollowLive() async throws -> [DYLiveRoom] {
        let result = await followLiveResult()
        switch result.kind {
        case .rooms:
            return result.items
        case .nobodyLive, .filtered:
            return []
        case .notLoggedIn:
            throw DYError.blocked("HTTP 401")
        case .decodeFailed, .unexpectedShape:
            throw DYError.bad("直播数据无法解析")
        case .requestFailed:
            throw DYError.blocked(result.status == 200 ? "连接失败" : "HTTP \(result.status)")
        }
    }

    /// 同一次关注直播请求的分类结果。空列表不会一律当成没人直播。
    /// `ignoreCache` 用于手动刷新。15 秒内的缓存只有主播信息，没有播放地址。
    func followLiveResult(ignoreCache: Bool = false) async -> DYFollowLiveResult {
        let generation = followSessionCache.generation
        if !ignoreCache, let cached = followSessionCache.cachedItems(now: Date()) {
            let rooms = DYFollowLiveIdentity.unique(cached.map { DYLiveRoom($0) }, id: \.id, webRid: \.webRid)
            DYLiveModel.log("DDFOLLOWLIVE outcome=rooms source=cache n=\(rooms.count) listRequests=0 detailRequests=0")
            return DYFollowLiveResult(kind: .rooms, items: rooms, status: 200, stats: nil, fromCache: true)
        }
        let joining = followSessionCache.beginList(generation: generation)
        let epoch = followSessionCache.listEpoch
        if joining, let followLiveTask {
            let result = await followLiveTask.value
            return scopedFollowResult(result, generation: generation, epoch: epoch)
        }
        followLiveTicket += 1
        let ticket = followLiveTicket
        let task = Task { await self.performFollowLive(generation: generation, epoch: epoch) }
        followLiveTask = task
        let result = await task.value
        if followLiveTicket == ticket {
            followLiveTask = nil
            followSessionCache.finishList(generation: generation)
        }
        return scopedFollowResult(result, generation: generation, epoch: epoch)
    }

    /// 只解析当前这一间。已有可播地址时不再请求。同一个 webRid、同一代际的进行中请求会合并。
    func resolveFollowRoom(webRid: String) async -> DYFollowLiveResult {
        let generation = followSessionCache.generation
        let epoch = followSessionCache.listEpoch
        let result: DYFollowLiveResult
        if followSessionCache.beginRoom(webRid: webRid), let current = followRoomTask, current.rid == webRid {
            result = await current.task.value
        } else {
            followRoomTicket += 1
            let ticket = followRoomTicket
            let task = Task { await self.performFollowRoom(webRid) }
            followRoomTask = (webRid, ticket, task)
            result = await task.value
            if followRoomTask?.ticket == ticket {
                followRoomTask = nil
                followSessionCache.finishRoom(webRid: webRid, generation: generation)
            }
        }
        if result.kind == .notLoggedIn {
            followSessionCache.noteNotLoggedIn(generation: generation, epoch: epoch)
        }
        return scopedFollowResult(result, generation: generation, epoch: epoch)
    }

    private var followLiveTask: Task<DYFollowLiveResult, Never>?
    private var followLiveTicket = 0
    private var followSessionCache = DYFollowSessionCache(ttl: 15)
    private var followRoomTask: (rid: String, ticket: Int, task: Task<DYFollowLiveResult, Never>)?
    private var followRoomTicket = 0

    private func scopedFollowResult(_ result: DYFollowLiveResult, generation: Int, epoch: Int) -> DYFollowLiveResult {
        if result.kind == .notLoggedIn, followSessionCache.generation == generation, followSessionCache.listEpoch == epoch {
            var visible = result
            visible.items = []
            visible.stale = false
            return visible
        }
        guard followSessionCache.accepts(generation: generation, epoch: epoch) else {
            var hidden = result
            hidden.items = []
            hidden.stale = true
            return hidden
        }
        return result
    }

    private func performFollowLive(generation: Int, epoch: Int) async -> DYFollowLiveResult {
        let started = ProcessInfo.processInfo.systemUptime
        let data: Data
        do { data = try await call(DYFollowLiveScripts.list, args: [:], attempts: 2) }
        catch {
            DYLiveModel.log("DDFOLLOWLIVE outcome=request_failed listRequests=1 detailRequests=0 elapsed=\(Self.elapsed(since: started))")
            return DYFollowLiveResult(kind: .requestFailed, items: [], status: -1, stats: nil)
        }
        do {
            let page = try JSONDecoder().decode(DYFollowLivePayload.self, from: data)
            let items = DYFollowLiveIdentity.unique(page.items, id: \.id, webRid: \.webRid)
            let kind = DYFollowLiveClassify.kind(status: page.status, itemCount: items.count, stats: page.stats)
            let stats = page.stats
            if kind == .rooms, !items.isEmpty {
                followSessionCache.store(items: items.map(\.followMetadata), generation: generation, epoch: epoch, now: Date())
            } else if kind == .notLoggedIn {
                followSessionCache.noteNotLoggedIn(generation: generation, epoch: epoch)
            }
            DYLiveModel.log("DDFOLLOWLIVE outcome=\(kind.rawValue) status=\(page.status) http=\(stats?.http ?? -1) code=\(stats?.code.map(String.init) ?? "-") list=\(stats?.list ?? -1) kept=\(items.count) dropped=\(stats?.dropped ?? -1) listRequests=1 detailRequests=0 elapsed=\(Self.elapsed(since: started))")
            return DYFollowLiveResult(kind: kind, items: kind == .rooms ? items : [], status: page.status, stats: stats)
        } catch {
            DYLiveModel.log("DDFOLLOWLIVE outcome=decode_failed listRequests=1 detailRequests=0 elapsed=\(Self.elapsed(since: started))")
            return DYFollowLiveResult(kind: .decodeFailed, items: [], status: -1, stats: nil)
        }
    }

    private func performFollowRoom(_ webRid: String) async -> DYFollowLiveResult {
        let started = ProcessInfo.processInfo.systemUptime
        let data: Data
        do { data = try await call(DYFollowLiveScripts.room, args: ["rid": webRid], attempts: 1) }
        catch {
            DYLiveModel.log("DDFOLLOWROOM outcome=request_failed detailRequests=1 elapsed=\(Self.elapsed(since: started))")
            return DYFollowLiveResult(kind: .requestFailed, items: [], status: -1, stats: nil)
        }
        do {
            let page = try JSONDecoder().decode(DYFollowLivePayload.self, from: data)
            let decoded = DYFollowLiveClassify.kind(status: page.status, itemCount: page.items.count, stats: page.stats)
            let playable = page.items.filter { !$0.liveStreams.isEmpty }
            let kind: DYFollowLiveKind = decoded == .rooms && playable.isEmpty ? .filtered : decoded
            DYLiveModel.log("DDFOLLOWROOM outcome=\(kind.rawValue) status=\(page.status) detailRequests=1 elapsed=\(Self.elapsed(since: started))")
            return DYFollowLiveResult(kind: kind, items: kind == .rooms ? playable : [], status: page.status, stats: page.stats)
        } catch {
            DYLiveModel.log("DDFOLLOWROOM outcome=decode_failed detailRequests=1 elapsed=\(Self.elapsed(since: started))")
            return DYFollowLiveResult(kind: .decodeFailed, items: [], status: -1, stats: nil)
        }
    }

    private static func elapsed(since started: TimeInterval) -> String {
        String(format: "%.3f", ProcessInfo.processInfo.systemUptime - started)
    }

    func fetchLive(reset: Bool, zone: DYLiveZone? = nil) async throws -> [DYLiveRoom] {
        if reset { liveMaxTime = "0"; liveOffset = 0; liveCursorGeneration = UUID() }
        let generation = liveCursorGeneration
        if let zone {
            let d = try await callLive(Self.zoneJS, args: ["partition": zone.id, "ptype": zone.type, "offset": String(liveOffset)])
            guard liveCursorGeneration == generation else { return [] }
            let p = try JSONDecoder().decode(DYLiveResp.self, from: d)
            guard p.status == 200 else {
                throw DYError.bad("专区连接失败（HTTP \(p.status)），可打开网页版检查或返回推荐直播")
            }
            liveOffset += 15
            return p.items
        }
        let d = try await call(Self.liveJS, args: ["maxtime": liveMaxTime])
        guard liveCursorGeneration == generation else { return [] }
        let p = try JSONDecoder().decode(DYLiveResp.self, from: d)
        guard p.status == 200 else { throw DYError.blocked("HTTP \(p.status)") }
        liveMaxTime = String(Int(Date().timeIntervalSince1970))
        return p.items
    }

    // 直播专区（网页版 live.douyin.com/categorynew/4_103_1_<id> 同一接口）：一页 15 个，按 offset 翻页
    private static let zoneJS = #"""
    const P = { aid: '6383', app_name: 'douyin_web', live_id: '1', device_platform: 'web', language: 'zh-CN', enter_from: 'page_refresh',
      cookie_enabled: 'true', screen_width: '1440', screen_height: '900', browser_language: 'zh-CN', browser_platform: 'MacIntel',
      browser_name: 'Safari', browser_version: '26.0', os_name: 'Mac OS', os_version: '10.15.7',
      count: '15', offset: offset, partition: partition, partition_type: ptype, req_from: '2' };
    const r = await req('GET', 'https://live.douyin.com/webcast/web/partition/detail/room/v2/?' + new URLSearchParams(P).toString());
    const d = parse(r.t);
    const arr = d && d.data && Array.isArray(d.data.data) ? d.data.data : null;
    if (!arr) return JSON.stringify({ status: r.s === 200 ? 403 : r.s, items: [] });

    const liveProduct = (room) => { try {
      const seen = new Set(); const stack = [room && room.anchor_info, room && room.ecom_data, room && room.commerce_info, room && room.promotions, room && room.ecommerce_info, room && room.shop_info, room];
      let guard = 0;
      while (stack.length && guard++ < 4000) { const x = stack.pop(); if (!x || typeof x !== 'object' || seen.has(x)) continue; seen.add(x);
        for (const v of Object.values(x)) { if (typeof v === 'string' && v.length > 1 && (v[0] === '{' || v[0] === '[')) { try { const l = JSON.parse(v); (Array.isArray(l)?l:[l]).forEach(y=>stack.push(y)); } catch(e){} } }
        const pid = x.product_id || x.promotion_id || x.goods_id || x.item_id || x.productId;
        const title = x.title || x.elastic_title || x.name || x.product_name || x.goods_name || x.promotion_title || x.short_title;
        const schema = x.product_detail_schema || x.jump_schema || x.detail_url || x.schema || x.url || '';
        if (pid && title) {
          const img = (x.elastic_images && x.elastic_images[0] && ((x.elastic_images[0].url_list||[])[0] || x.elastic_images[0].uri)) || x.image || x.cover || x.pic || (x.img && ((x.img.url_list||[])[0])) || (x.cover_image && ((x.cover_image.url_list||[])[0])) || null;
          const sales = [x.sales, x.sales_count, x.sold_count, x.volume].find(n => typeof n === 'number');
          return { id: String(x.product_id || x.goods_id || pid), promotionId: x.promotion_id ? String(x.promotion_id) : null,
            title: String(title), image: typeof img === 'string' ? img : null,
            sales: sales != null ? sales : null,
            detailURL: /^https:\/\//.test(schema) ? schema : ('https://haohuo.jinritemai.com/views/product/detail?id=' + String(x.product_id || x.goods_id || pid)) };
        }
        Object.values(x).forEach(v => { if (v && typeof v === 'object') stack.push(v); });
      } } catch(e){} return null; };
    const items = arr.filter(it => it && it.room && it.room.stream_url).map(it => {
      const room = it.room, su = room.stream_url || {}, o = room.owner || {};
      return { id: String(room.id_str || room.id), webRid: String(it.web_rid || o.web_rid || ''), title: room.title || '',
        owner: o.nickname || '', avatar: first(o.avatar_thumb), cover: first(room.cover), ownerSec: o.sec_uid || null, ownerUID: o.id_str || (o.id ? String(o.id) : null), ownerFollow: (o.follow_info && o.follow_info.follow_status) || 0,
        viewers: (room.stats && room.stats.user_count_str) || room.user_count_str || (room.user_count ? String(room.user_count) : ''),
        hls: su.hls_pull_url_map || {}, flv: compatibleLiveFLV(su), portrait: su.stream_orientation !== 2, def: su.default_resolution || null, product: liveProduct(room) };
    }).filter(x => Object.keys(x.hls).length > 0 || Object.keys(x.flv).length > 0);
    return JSON.stringify({ status: r.s, items });
    """#

    // 直播推荐：live.douyin.com/webcast/feed/（跨子域 XHR 同样被页面 SDK 签名，实测 200 / 20 条）
    private static let liveJS = #"""
    const P = { aid: '6383', app_name: 'douyin_web', live_id: '1', device_platform: 'web', language: 'zh-CN', enter_from: 'link_share',
      cookie_enabled: 'true', screen_width: '1440', screen_height: '900', browser_language: 'zh-CN', browser_platform: 'MacIntel',
      browser_name: 'Safari', browser_version: '26.0', os_name: 'Mac OS', os_version: '10.15.7', channel: 'channel_pc_web',
      request_tag_from: 'web', need_map: '1', liveid: '1', is_draw: '1', inner_from_drawer: '0', custom_count: '20',
      action: 'load_more', action_type: 'loadmore', enter_source: 'web_homepage_hot_web_live_card',
      source_key: 'web_homepage_hot_web_live_card', is_ssr: 'true', maxtime: maxtime };
    const r = await req('GET', 'https://live.douyin.com/webcast/feed/?' + new URLSearchParams(P).toString());
    const d = parse(r.t);
    if (!d || !Array.isArray(d.data)) return JSON.stringify({ status: r.s === 200 ? 403 : r.s, items: [] });

    const liveProduct = (room) => { try {
      const seen = new Set(); const stack = [room && room.anchor_info, room && room.ecom_data, room && room.commerce_info, room && room.promotions, room && room.ecommerce_info, room && room.shop_info, room];
      let guard = 0;
      while (stack.length && guard++ < 4000) { const x = stack.pop(); if (!x || typeof x !== 'object' || seen.has(x)) continue; seen.add(x);
        for (const v of Object.values(x)) { if (typeof v === 'string' && v.length > 1 && (v[0] === '{' || v[0] === '[')) { try { const l = JSON.parse(v); (Array.isArray(l)?l:[l]).forEach(y=>stack.push(y)); } catch(e){} } }
        const pid = x.product_id || x.promotion_id || x.goods_id || x.item_id || x.productId;
        const title = x.title || x.elastic_title || x.name || x.product_name || x.goods_name || x.promotion_title || x.short_title;
        const schema = x.product_detail_schema || x.jump_schema || x.detail_url || x.schema || x.url || '';
        if (pid && title) {
          const img = (x.elastic_images && x.elastic_images[0] && ((x.elastic_images[0].url_list||[])[0] || x.elastic_images[0].uri)) || x.image || x.cover || x.pic || (x.img && ((x.img.url_list||[])[0])) || (x.cover_image && ((x.cover_image.url_list||[])[0])) || null;
          const sales = [x.sales, x.sales_count, x.sold_count, x.volume].find(n => typeof n === 'number');
          return { id: String(x.product_id || x.goods_id || pid), promotionId: x.promotion_id ? String(x.promotion_id) : null,
            title: String(title), image: typeof img === 'string' ? img : null,
            sales: sales != null ? sales : null,
            detailURL: /^https:\/\//.test(schema) ? schema : ('https://haohuo.jinritemai.com/views/product/detail?id=' + String(x.product_id || x.goods_id || pid)) };
        }
        Object.values(x).forEach(v => { if (v && typeof v === 'object') stack.push(v); });
      } } catch(e){} return null; };
    const items = d.data.filter(it => it && it.type === 1 && it.data && it.data.stream_url).map(it => {
      const room = it.data, su = room.stream_url || {}, o = room.owner || {};
      return { id: String(room.id_str || room.id), webRid: String(it.web_rid || o.web_rid || ''), title: room.title || '',
        owner: o.nickname || '', avatar: first(o.avatar_thumb), cover: first(room.cover), ownerSec: o.sec_uid || null, ownerUID: o.id_str || (o.id ? String(o.id) : null), ownerFollow: (o.follow_info && o.follow_info.follow_status) || 0,
        viewers: (room.stats && room.stats.user_count_str) || room.user_count_str || '',
        hls: su.hls_pull_url_map || {}, flv: compatibleLiveFLV(su), portrait: su.stream_orientation !== 2, def: su.default_resolution || null, product: liveProduct(room) };
    }).filter(x => Object.keys(x.hls).length > 0 || Object.keys(x.flv).length > 0);
    return JSON.stringify({ status: r.s, items });
    """#

    private static let diggJS = #"""
    const sdkOk = typeof sdkReady === 'function' ? await sdkReady(6000) : true;
    if (!sdkOk) {
      return JSON.stringify({ status: 403, statusCode: null, msg: '签名模块未就绪', hooked: false, verify: null, bdt: 0 });
    }
    const it = (typeof itemType === 'string' && itemType) ? itemType : '0';
    // 网页版同款：参数在表单里（只放 query、body 为空时会被人机验证 bdturing 拦下）
    const u = '/aweme/v1/web/commit/item/digg/?' + q({});
    const r = await req('POST', u, new URLSearchParams({ aweme_id: id, item_type: it, type: type }).toString());
    const raw = r.t || '';
    const d = parse(raw) || {};
    const statusCode = typeof d.status_code === 'number' ? d.status_code : null;
    const h = String(r.h || '');
    const vm = h.match(/\nx-tt-verify-passport-decision:\s*([^\r\n]*)/i);
    const verify = statusCode !== 0 && vm && vm[1].trim() ? vm[1].trim() : null;
    const bdt = statusCode !== 0 && /\nx-vc-bdturing-parameters:/i.test(h) ? 1 : 0;
    const empty200 = r.s === 200 && statusCode === null && !raw.trim();
    const fallback = empty200 ? '抖音返回空响应，点赞未确认生效' : (r.s === -10 ? '登录签名票据未就绪' : (r.s === 200 ? '' : raw.slice(0, 120)));
    return JSON.stringify({ status: r.s, statusCode, msg: d.status_msg || fallback, hooked: true, verify, bdt });
    """#

    private static let dislikeJS = #"""
    const r = await req('POST', '/aweme/v1/web/commit/dislike/item/?' + q({ aweme_id: id }),
      new URLSearchParams({ aweme_id: id }).toString());
    const d = parse(r.t) || {};
    return JSON.stringify({ status: r.s, statusCode: d.status_code, msg: d.status_msg || (r.s === 200 ? '' : (r.t || '').slice(0, 120)) });
    """#

    private static let favJS = #"""
    const P = Object.assign({}, base, { aweme_id: id, action: action });
    const tries = ['/aweme/v1/web/commit/item/collect/', '/aweme/v1/web/aweme/collect/'];
    let last = { status: -1 };
    for (const u of tries) {
      const r = await req('POST', u + '?' + new URLSearchParams(P).toString(), '');
      const d = parse(r.t) || {};
      if (r.s === 200 && (d.status_code === 0 || d.status_code === undefined)) return JSON.stringify({ status: 200, statusCode: 0 });
      last = { status: r.s, statusCode: d.status_code, msg: (d.status_msg || r.t.slice(0, 120)) };
    }
    return JSON.stringify(last);
    """#

    /// SDK 就绪后清空隐藏页：停媒体、清 body 与样式表，之后新增元素（脚本除外）也移除。
    /// 清空后签名请求照常（热搜、观看上报、作品列表都验证过）。
    private static let quietPageJS = #"""
    (() => { try {
      document.querySelectorAll('video,audio').forEach(v => { try { v.pause(); v.removeAttribute('src'); v.load(); } catch (e) {} });
      if (document.body) {
        document.body.replaceChildren();
        new MutationObserver(ms => ms.forEach(m => m.addedNodes.forEach(n => { if (n.nodeType === 1 && n.tagName !== 'SCRIPT' && n.tagName !== 'IFRAME') n.remove(); })))
          .observe(document.body, { childList: true });
      }
      document.querySelectorAll('style,link[rel=stylesheet]').forEach(e => e.remove());
      return 'quiet';
    } catch (e) { return 'err ' + e; } })()
    """#

    private static let loginJS = #"""
    return (document.cookie || '').includes('sessionid') ? 'sessionid' : '0';
    """#

    // 共用：在页面世界里发 XHR（被抖音 SDK hook，自动加签名）
    /// 安全 stringify：BigInt 转字符串、循环引用/函数/Symbol 丢弃，永不抛、永不返回 undefined
    static let safeStringifyJS = """
    const ddStringify = v => { const seen = new WeakSet();
      try { return JSON.stringify(v ?? null, (k, x) => typeof x === 'bigint' ? String(x)
        : (typeof x === 'function' || typeof x === 'symbol') ? undefined
        : (x && typeof x === 'object') ? (seen.has(x) ? undefined : (seen.add(x), x)) : x) ?? 'null'; }
      catch (e) { return 'null'; } };
    """
    static let requestJS = #"""
    // VLCKit 3 能播 AVC-FLV，但部分 HEVC-FLV 会一直等首帧；先读网页 SDK 明确给出的编码，不能盲试 6 秒。
    const compatibleLiveFLV = su => {
      const raw = su.live_core_sdk_data && su.live_core_sdk_data.pull_data && su.live_core_sdk_data.pull_data.stream_data;
      const sdk = typeof raw === 'string' ? parse(raw) : raw;
      const streams = [];
      for (const [name, group] of Object.entries((sdk && sdk.data) || {})) {
        if (name === 'ao') continue; // ao 是纯音频，不能拿它的 h264 标记判定同路径视频流。
        for (const stream of Object.values(group || {})) {
          if (!stream || !stream.flv || stream.enableEncryption) continue;
          const params = typeof stream.sdk_params === 'string' ? parse(stream.sdk_params) : stream.sdk_params;
          const codec = String((params && params.VCodec) || '').toLowerCase();
          if ((codec === 'h264' || codec === 'avc') && Number(params.vbitrate) > 0) streams.push(stream.flv);
        }
      }
      const urls = new Set(streams);
      const out = Object.fromEntries(Object.entries(su.flv_pull_url || {}).filter(([_, u]) => urls.has(u)));
      // 原画档只出现在 SDK 数据里（flv_pull_url 最高到蓝光）；已有可播的 H.264 FLV 时才补上，免得跳过 H.265 房间的换流
      const origin = sdk && sdk.data && sdk.data.origin && sdk.data.origin.main;
      if (origin && origin.flv && !origin.enableEncryption && Object.keys(out).length && !out.ORIGION) {
        const params = typeof origin.sdk_params === 'string' ? parse(origin.sdk_params) : origin.sdk_params;
        const codec = String((params && params.VCodec) || '').toLowerCase();
        if ((codec === 'h264' || codec === 'avc') && Number(params.vbitrate) > 0) out.ORIGION = origin.flv;
      }
      return out;
    };
    const req = (method, path, body, headers = {}) => new Promise(ok => {
      const x = new XMLHttpRequest();
      let done = false;
      const fin = r => { if (!done) { done = true; ok(r) } };
      x.timeout = 12000;
      x.ontimeout = () => fin({ s: -2, t: '' });
      // 硬超时：页面安全 SDK 会接管 XHR，部分接口它压着不放、x.timeout 也不触发 → Promise 永远挂死
      setTimeout(() => { try { x.abort() } catch (e) {} fin({ s: -3, t: '' }) }, 14000);
      x.open(method, path); x.withCredentials = true;
      const extraHeaders = Object.entries(headers || {});
      const hasHeader = name => extraHeaders.some(([key]) => key.toLowerCase() === name);
      if (!hasHeader('accept')) x.setRequestHeader('Accept', 'application/json, text/plain, */*');
      if (method === 'POST' && !hasHeader('content-type')) x.setRequestHeader('Content-Type', 'application/x-www-form-urlencoded; charset=UTF-8');
      for (const [name, value] of extraHeaders) x.setRequestHeader(name, String(value));
      x.onload = () => { let h = ''; try { h = '\n' + (x.getAllResponseHeaders() || ''); } catch (e) {} fin({ s: x.status, t: x.responseText, u: String(x.responseURL || ''), h }); }; x.onerror = () => fin({ s: -1, t: '' });
      x.send(body || null);
    });
    const base = { device_platform: 'webapp', aid: '6383', channel: 'channel_pc_web', pc_client_type: '1', pc_libra_divert: 'Mac',
      update_version_code: '170400', support_h265: '1', support_dash: '0', version_code: '170400', version_name: '17.4.0',
      cookie_enabled: 'true', screen_width: '1440', screen_height: '900', browser_language: 'zh-CN', browser_platform: 'MacIntel',
      browser_name: 'Safari', browser_version: '26.0', browser_online: 'true', engine_name: 'WebKit', engine_version: '605.1.15',
      os_name: 'Mac OS', os_version: '10.15.7', cpu_core_num: '8', device_memory: '8', platform: 'PC', downlink: '10',
      effective_type: '4g', round_trip_time: '50' };
    const parse = t => { try { return JSON.parse(t) } catch (e) { return null } };
    // 抖音安全 SDK 在 load 之后还要一会儿才接管 XHR；没接管就发写请求会不带 a_bogus 签名，
    // 服务端直接丢弃（200 空 body 或 403），而读接口不受影响。写接口一律先等它就绪。
    const sdkReady = async (ms) => {
      const t0 = Date.now();
      while (Date.now() - t0 < (ms || 6000)) {
        let hooked = false;
        try { hooked = !/native code/.test(XMLHttpRequest.prototype.send.toString()) && !/native code/.test(window.fetch.toString()) } catch (e) {}
        if (typeof window.byted_acrawler !== 'undefined' && hooked) return true;
        await new Promise(r => setTimeout(r, 150));
      }
      return false;
    };
    const first = o => (o && o.url_list && o.url_list[0]) || null;
    const q = s => new URLSearchParams(Object.assign({}, base, s)).toString();
    // 只去掉 os_name 就有作品；主页资料等接口不受影响）→ 主页作品一直「这里还没有内容」
    const qPost = s => { const o = Object.assign({}, base, s); delete o.os_name; return new URLSearchParams(o).toString(); };
    // 直连 CDN（douyinvod）优先：实测首字节 0.27–0.30s；www.douyin.com/aweme/v1/play/ 多跳一次 0.95–1.85s
    const pickPlay = l => (l || []).find(u => !u.includes('/aweme/v1/play/')) || (l && l[0]) || null;
    const pickRedirect = l => (l || []).find(u => u.includes('/aweme/v1/play/')) || null;
    // 清晰度：按「有效码率」挑最高一档（H.265 同码率约等于 H.264 的 1.4 倍），跳过弱网档
    const resOf = r => {
      const pa = r.play_addr || {}, w = pa.width || 0, h = pa.height || 0;
      if (w && h) return Math.min(w, h);
      // 档名两种：normal_540_0（分辨率在中间）/ 540_3_1、1080_1_1（分辨率在开头，多为 H.265）
      const m = /(?:^|_)(\d{3,4})_/.exec(r.gear_name || ''); return m ? +m[1] : 0;
    };
    // format=dash 的档只有画面没有声音（音轨单独给），只能用 format=mp4 的
    // 档名末位 _2 = 字节自研 ByteVC2（文件里是 bvc2），iPhone 解不了 → 有声没画面。
    // 普通视频的 H.265 档末位是 _1（hvc1，能解）。播放地址只从能解的档里挑。
    const decodable = r => !/_2$/.test(r.gear_name || '');
    const withAudio = r => (!r.format || r.format === 'mp4') && decodable(r);
    // 弱网档：档名带 adapt_lowest / lower 且不超过 1080p。
    // 2K / 4K 档也叫 adapt_lowest_1440_1、adapt_lowest_4_1、…_adapt_lower_4_1（H.265，码率不低），不能按名字一起丢掉
    const weakGear = r => /adapt_lowest|lower/i.test(r.gear_name || '') && resOf(r) <= 1080;
    const bestRate = v => {
      const rs = (v.bit_rate || []).filter(r => r && withAudio(r) && r.play_addr && r.play_addr.url_list && r.play_addr.url_list.length)
        .filter(r => !weakGear(r));
      rs.sort((a, b) => ((b.bit_rate || 0) * (b.is_h265 ? 1.4 : 1)) - ((a.bit_rate || 0) * (a.is_h265 ? 1.4 : 1)));
      return rs[0] || null;
    };
    const fastRate = v => {
      const rs = (v.bit_rate || []).filter(r => r && withAudio(r) && r.play_addr && r.play_addr.url_list && r.play_addr.url_list.length && resOf(r) >= 540);
      rs.sort((a, b) => (a.bit_rate || 0) - (b.bit_rate || 0));
      return rs[0] || null;
    };
    // 省流量档：≥540p、非弱网档里码率最低的（H.265 优先，同画质约省一半）
    const saverRate = v => {
      const rs = (v.bit_rate || []).filter(r => r && withAudio(r) && r.play_addr && r.play_addr.url_list && r.play_addr.url_list.length
        && resOf(r) >= 540 && !/adapt_lowest|lower/i.test(r.gear_name || ''));
      rs.sort((a, b) => (a.bit_rate || 0) - (b.bit_rate || 0));
      return rs[0] || null;
    };
    const gearList = v => {
      const best = {};
      for (const r of (v.bit_rate || [])) {
        if (!r || !withAudio(r) || !r.play_addr || !r.play_addr.url_list || !r.play_addr.url_list.length) continue;
        if (weakGear(r)) continue;
        const res = resOf(r);
        if (!res) continue;
        const score = (r.bit_rate || 0) * (r.is_h265 ? 1.4 : 1);
        if (!best[res] || score > best[res].score) best[res] = { score, url: pickRedirect(r.play_addr.url_list) || pickPlay(r.play_addr.url_list) };
      }
      return Object.keys(best).map(k => ({ res: +k, url: best[k].url })).filter(g => g.url).sort((x, y) => y.res - x.res);
    };
    // 抖音作品 → 精简结构（推荐 / 关注 / 搜索 / 喜欢 / 收藏 / 历史 / 作品 共用）
    // 图文的背景音乐：音乐播放地址优先；部分作品的 play_url 是空的（授权曲目常见），
    // 这时作品自带的视频地址就是一条纯音频音轨，直接拿来当背景音乐。
    const audioURL = o => {
      if (!o) return null;
      const list = Array.isArray(o.url_list) ? o.url_list : [];
      const u = list.find(x => typeof x === 'string' && /^https?:\/\//.test(x));
      if (u) return u;
      return (typeof o.uri === 'string' && /^https?:\/\//.test(o.uri)) ? o.uri : null;
    };
    const galleryMusic = a => {
      const m = audioURL(a && a.music && a.music.play_url);
      if (m) return m;
      if (!(a && a.images && a.images.length)) return null;
      return audioURL(a && a.video && a.video.play_addr);
    };
    // 实况照片：images[i].video 是那张照片配的几秒短视频。与 images 逐张对齐（没有视频的给空串），全无则返回 null
    const liveVideoList = a => {
      const out = [];
      for (const i of (a.images || [])) {
        if (!first(i)) continue;
        const pa = i.video && (i.video.play_addr || i.video.play_addr_h264);
        const l = (pa && pa.url_list) || [];
        out.push(pickRedirect(l) || pickPlay(l) || '');
      }
      return out.some(Boolean) ? out : null;
    };
    // 播放量只认官方字段 statistics.play_count（第十八轮追加，Kai：要真实数据不要造假）：
    // 抖音多数作品不公开播放量，网页接口该字段返回 0（未提供而非真 0），
    // 没有别的官方字段能拿到他人作品播放量——>0 才显示，拿不到给 null 界面隐藏，
    // 绝不估算/拿点赞冒充。自己作品等官方给真值的场景自动显示。
    const playCountOf = a => {
      const n = Number((a.statistics || {}).play_count);
      return Number.isFinite(n) && n > 0 ? Math.round(n) : null;
    };
    const mapA = a => {
      const v = a.video || {}; let urls = (v.play_addr && v.play_addr.url_list) || [];
      // 详情偶尔只给 play_addr_h264 / download_addr，或各档只有 uri 没有 url_list：逐级兜底拼官方重定向地址
      if (!urls.length) urls = (v.play_addr_h264 && v.play_addr_h264.url_list) || (v.download_addr && v.download_addr.url_list) || [];
      if (!urls.length) {
        const uri = (v.play_addr && v.play_addr.uri) || (v.play_addr_h264 && v.play_addr_h264.uri)
          || ((v.bit_rate || []).map(r => r && r.play_addr && r.play_addr.uri).find(Boolean));
        if (uri) urls = ['https://www.douyin.com/aweme/v1/play/?video_id=' + encodeURIComponent(uri) + '&ratio=720p&line=0'];
      }
      const st = a.statistics || {};
      const allURLs = [...urls, ...((v.bit_rate || []).filter(withAudio).flatMap(r => (r.play_addr && r.play_addr.url_list) || []))];
      const def = pickPlay(urls), br = bestRate(v), best = br ? pickPlay(br.play_addr.url_list) : null;
      // 最优档没有重定向地址时，退而求其次找任意一档的重定向地址（直连 CDN 现在 403，不能用来起播）
      const anyRedirect = pickRedirect(br ? br.play_addr.url_list : urls) || pickRedirect(allURLs);
      const fr = fastRate(v), fast = fr ? pickPlay(fr.play_addr.url_list) : null;
      const pd = v.play_addr || {};
      return {
        id: String(a.aweme_id), desc: a.desc || '',
        hashtagNames: [...new Set([...(a.text_extra || []).map(t => t.hashtag_name), ...(a.cha_list || []).map(t => t.cha_name)].filter(t => typeof t === 'string' && t.trim()))], width: v.width || 0, height: v.height || 0, duration: (v.duration || 0) / 1000,
        // ⚠️ 播放优先用重定向地址 /aweme/v1/play/：直连 CDN(douyinvod) 现在一律 403
        //（2026-11 实测新拉的数据也是 403），拿它起播会一直等到 AVPlayer 超时（10–30 秒黑屏）。
        // play = 重定向（能播、稳定）；playAlt = 直连 CDN（仅作兜底，下载仍优先用它快速重定向都行）
        play: anyRedirect || best || def,
        playAlt: best || def,
        playFast: fast && fast !== (best || def) ? fast : null,
        playSaver: (() => { const r = saverRate(v); return r ? (pickRedirect(r.play_addr.url_list) || pickPlay(r.play_addr.url_list)) : null; })(),
        gears: gearList(v),
        q: (br ? (br.gear_name || '?') + ' ' + resOf(br) + 'p h265=' + (br.is_h265 ? 1 : 0) + ' ' + Math.round((br.bit_rate || 0) / 1000) + 'k' : 'nolist')
          + ' | def ' + (pd.width || 0) + 'x' + (pd.height || 0) + ' | gears ' + (v.bit_rate || []).map(r => (r.gear_name || '?') + ':' + Math.round((r.bit_rate || 0) / 1000) + 'k' + (r.is_h265 ? 'h' : '')).join(','),
        // origin_cover = 原比例首帧（竖屏就是竖的）；cover 是网页推荐用的 4:3 横版裁切，会让竖屏视频先显示成横的
        cover: (a.__ddSelfList ? (first(v.cover) || first(v.origin_cover)) : (first(v.origin_cover) || first(v.cover)))
          || (a.images && a.images[0] && first(a.images[0])) || null,
        // 卡片封面备用：动态封面优先，其次横版 cover / origin_cover，取与 cover 不同的那张
        coverAlt: (() => { const main = (a.__ddSelfList ? (first(v.cover) || first(v.origin_cover)) : (first(v.origin_cover) || first(v.cover)));
          return [first(v.dynamic_cover), first(v.cover), first(v.origin_cover)].find(u => u && u !== main) || null; })(),
        images: (a.images || []).map(i => first(i)).filter(Boolean),
        liveVideos: liveVideoList(a),
        author: (() => { const au = a.author || {}, fi = au.follow_info || {};
          const num = (...xs) => { for (const x of xs) if (typeof x === 'number' && Number.isFinite(x)) return x; return 0; };
          return { name: au.nickname || '', avatar: first(au.avatar_thumb), secUid: au.sec_uid || null,
            uid: au.uid ? String(au.uid) : (au.id_str || null),
            follow: num(au.follow_status, fi.follow_status),
            follower: num(au.follower_status, fi.follower_status),
            special: num(au.special_follow_status, fi.special_follow_status, au.special_status) }; })(),
        awemeType: a.aweme_type || 0,
        publishedAt: typeof a.create_time === 'number' && Number.isFinite(a.create_time) && a.create_time > 0 ? a.create_time : null,
        publicationCityCode: typeof a.city === 'string' ? a.city : Number.isSafeInteger(a.city) ? String(a.city) : null,
        publicationCountry: a.region == null ? null : typeof a.region === 'string' ? a.region : '?',
        aiDeclaration: a.risk_infos && typeof a.risk_infos.content === 'string' && /(?:\bAI\b|人工智能)/i.test(a.risk_infos.content) ? (a.risk_infos.content.trim() || null) : null,
        stats: { digg: st.digg_count || 0, comment: st.comment_count || 0, collect: st.collect_count || 0, share: st.share_count || 0, play: playCountOf(a) },
        music: (a.music && a.music.title) || '',
        musicURL: galleryMusic(a),
        musicID: (a.music && (a.music.id_str || (a.music.id != null ? String(a.music.id) : ''))) || null,
        mixID: (a.mix_info && a.mix_info.mix_id) ? String(a.mix_info.mix_id) : null,
        mixName: (a.mix_info && a.mix_info.mix_name) || null,
        userDigged: a.user_digged ? 1 : 0,
        isCollect: (a.is_collect || a.is_collected || (a.collect_stat === 1)) ? 1 : 0,
        product: mapProduct(a)
      };
    };
    // 小黄车：anchor_info.extra 是 JSON 字符串数组，商品项带 product_id + product_detail_schema（ecom.douyin.com 详情页）。
    // anchor_info 也用于地点/游戏/小程序等挂件，只认带商品详情页的那种。
    function mapProduct(a) {
      try {
        const ai = a && a.anchor_info;
        if (!ai || typeof ai.extra !== 'string') return null;
        const list = JSON.parse(ai.extra);
        const p = (Array.isArray(list) ? list : [list]).find(x => x && x.product_id && /^https:\/\/[a-z0-9.-]*(douyin|jinritemai)\.com\//.test(x.product_detail_schema || x.jump_schema || ''));
        if (!p) return null;
        const img = p.elastic_images && p.elastic_images[0] && ((p.elastic_images[0].url_list || [])[0] || p.elastic_images[0].uri);
        return { id: String(p.product_id), promotionId: p.promotion_id ? String(p.promotion_id) : null, title: p.title || p.elastic_title || '商品',
          image: img || null, sales: typeof p.sales === 'number' ? p.sales : null,
          detailURL: p.product_detail_schema || p.jump_schema };
      } catch (e) { return null; }
    }
    """#

    /// 推荐流：网页版首页「推荐」竖屏流（tab/feed）。
    /// 不用 module/feed（module_id=3003101）：那是网页「精选」，横屏长视频多、偏大众，跟 App 推荐差很远。
    private static let tabFeedJS = #"""
    const P = Object.assign({}, base, { count: '10', refresh_index: refresh, video_type_select: '1',
      aweme_pc_rec_raw_data: JSON.stringify({ is_client: false, ff_danmaku_status: 0, danmaku_switch_status: 0 }),
      globalwid: '', pull_type: pull, min_window: '0', free_right: '0', ug_source: '', creative_id: '' });
    const r = await req('GET', '/aweme/v1/web/tab/feed/?' + new URLSearchParams(P).toString());
    const d = parse(r.t);
    if (!d) return JSON.stringify({ status: r.s, items: [], hasMore: false, msg: (r.t || '').replace(/[^\u4e00-\u9fa5A-Za-z0-9 ]/g, '').slice(-20),
      diag: 'tab s=' + r.s + ' signed=' + /a_bogus=/.test(r.u || '') + ' len=' + (r.t || '').length });
    const raw = d.aweme_list || [];
    // 推荐里的直播卡片（cell_room.rawdata 是直播间 JSON）：能拿到拉流地址的才留，按原位置插在视频之间

    const liveProduct = (room) => { try {
      const seen = new Set(); const stack = [room && room.anchor_info, room && room.ecom_data, room && room.commerce_info, room && room.promotions, room && room.ecommerce_info, room && room.shop_info, room];
      let guard = 0;
      while (stack.length && guard++ < 4000) { const x = stack.pop(); if (!x || typeof x !== 'object' || seen.has(x)) continue; seen.add(x);
        for (const v of Object.values(x)) { if (typeof v === 'string' && v.length > 1 && (v[0] === '{' || v[0] === '[')) { try { const l = JSON.parse(v); (Array.isArray(l)?l:[l]).forEach(y=>stack.push(y)); } catch(e){} } }
        const pid = x.product_id || x.promotion_id || x.goods_id || x.item_id || x.productId;
        const title = x.title || x.elastic_title || x.name || x.product_name || x.goods_name || x.promotion_title || x.short_title;
        const schema = x.product_detail_schema || x.jump_schema || x.detail_url || x.schema || x.url || '';
        if (pid && title) {
          const img = (x.elastic_images && x.elastic_images[0] && ((x.elastic_images[0].url_list||[])[0] || x.elastic_images[0].uri)) || x.image || x.cover || x.pic || (x.img && ((x.img.url_list||[])[0])) || (x.cover_image && ((x.cover_image.url_list||[])[0])) || null;
          const sales = [x.sales, x.sales_count, x.sold_count, x.volume].find(n => typeof n === 'number');
          return { id: String(x.product_id || x.goods_id || pid), promotionId: x.promotion_id ? String(x.promotion_id) : null,
            title: String(title), image: typeof img === 'string' ? img : null,
            sales: sales != null ? sales : null,
            detailURL: /^https:\/\//.test(schema) ? schema : ('https://haohuo.jinritemai.com/views/product/detail?id=' + String(x.product_id || x.goods_id || pid)) };
        }
        Object.values(x).forEach(v => { if (v && typeof v === 'object') stack.push(v); });
      } } catch(e){} return null; };
    const mapLiveCard = a => {
      const rd = a.cell_room && (typeof a.cell_room.rawdata === 'string' ? parse(a.cell_room.rawdata) : a.cell_room.rawdata);
      if (!rd || rd.status !== 2 || !rd.stream_url) return null;
      const su = rd.stream_url, o = rd.owner || {};
      const hls = Object.assign({}, su.hls_pull_url_map || {});
      if (!Object.keys(hls).length && su.hls_pull_url) hls[su.default_resolution || 'HD1'] = su.hls_pull_url;
      const flv = compatibleLiveFLV(su);
      if (!Object.keys(hls).length && !Object.keys(flv).length) return null;
      const portrait = su.stream_orientation !== 2;
      // 直播封面只认直播间封面：拿主播大头像顶替会与直播内容不匹配、还被拉成横幅；没封面给 null 走占位
      const cover = first(rd.cover) || null;
      const viewers = (rd.stats && rd.stats.user_count_str) || rd.user_count_str || (rd.user_count ? String(rd.user_count) : '');
      // 标题：直播间标题为空 / 只是「xx正在直播」时，用卡片自带的文案（a.desc），再不行用「主播名 正在直播」
      const generic = !rd.title || /正在直播$/.test(rd.title);
      const liveTitle = (generic && a.desc) ? a.desc : (rd.title || a.desc || ((o.nickname || '') + ' 正在直播'));
      return { id: 'live_' + String(rd.id_str || rd.id), desc: liveTitle, width: portrait ? 1080 : 1920, height: portrait ? 1920 : 1080, duration: 0,
        play: null, cover, images: [],
        author: { name: o.nickname || '', avatar: first(o.avatar_thumb), secUid: o.sec_uid || null, uid: o.id_str || (o.id ? String(o.id) : null), follow: (o.follow_info && o.follow_info.follow_status) || 0 },
        stats: { digg: 0, comment: 0, collect: 0, share: 0 }, music: '', userDigged: 0, isCollect: 0, awemeType: 101,
        live: { roomID: String(rd.id_str || rd.id), webRid: String(o.web_rid || rd.web_rid || (a.cell_room && a.cell_room.web_rid) || ''), title: liveTitle,
          owner: o.nickname || '', avatar: first(o.avatar_thumb), cover, viewers, hls, flv, portrait, def: su.default_resolution || null, ownerSec: o.sec_uid || null, ownerUID: o.id_str || (o.id ? String(o.id) : null), ownerFollow: (o.follow_info && o.follow_info.follow_status) || 0, product: liveProduct(rd) || liveProduct(a) } };
    };
    // 广告不再丢：带 isAd 标记交给原生侧，设置里关了「推荐里显示广告」再过滤（以前 a.is_ads / raw_ad_data 直接丢）
    const items = raw.map(a => !a ? null : (a.cell_room ? mapLiveCard(a) : (a.video ? Object.assign(mapA(a), (a.is_ads || a.raw_ad_data) ? { isAd: true } : {}) : null))).filter(Boolean);
    const tall = raw.filter(a => a && a.video && a.video.height > a.video.width * 1.05).length;
    const fol = raw.filter(a => a && a.author && a.author.follow_status).length;
    // 推荐流成分统计（只读、不改过滤）：被丢的按原因分；保留的里标出带商品 / 直播中 / 软广的。
    // 字段名以网页接口实际为准，未知字段一并按 key 名收集，便于第一次拿到真实样本。
    const mix = { ad: 0, live: 0, noVideo: 0, other: 0, shop: 0, liveAuthor: 0, softAd: 0, keys: {} };
    const hasAny = (o, ks) => ks.some(k => o && o[k] != null && o[k] !== 0 && o[k] !== '' && !(Array.isArray(o[k]) && !o[k].length));
    for (const a of raw) {
      if (!a) continue;
      const isAd = !!(a.is_ads || a.raw_ad_data || a.ad_info);
      const isLive = !!(a.cell_room || a.room_id || (a.aweme_type === 101) || a.live_reason || a.web_rawdata && /room/.test(a.web_rawdata));
      const kept = a.video && !a.is_ads && !a.raw_ad_data;   // 统计口径不变：ad= 仍是广告条数
      if (!kept) {
        if (isAd) mix.ad++; else if (isLive) mix.live++; else if (!a.video) mix.noVideo++; else mix.other++;
        if (!a.video) for (const k of Object.keys(a)) if (/room|live|ad|ecom|shop|product|cell/i.test(k)) mix.keys['drop.' + k] = 1;
        if (isLive && !mix.liveSample) mix.liveSample = JSON.stringify({ t: a.aweme_type, id: a.aweme_id, cell_room: a.cell_room, live_sort_info: a.live_sort_info }).slice(0, 4000);
        continue;
      }
      if (hasAny(a, ['anchor_info', 'product_info', 'products_info', 'commerce_info', 'shop_info', 'promotions', 'simple_promotions', 'ecom_info', 'commodity_info'])
          || (a.commerce_info && (a.commerce_info.head_image_num || a.commerce_info.ad_source || a.commerce_info.ad_auction_type))) mix.shop++;
      if (a.author && (a.author.room_id || a.author.live_status === 1 || a.author.room_data)) mix.liveAuthor++;
      if (a.anchor_info && !mapProduct(a) && (mix.anchorSamples || 0) < 2) { mix.anchorSamples = (mix.anchorSamples || 0) + 1; mix.anchorSample = (mix.anchorSample || '') + ' ## ' + JSON.stringify({ type: a.anchor_info.type, title: a.anchor_info.title, extra: String(a.anchor_info.extra || '').slice(0, 700), sp: a.simple_promotions ? String(a.simple_promotions).slice(0, 500) : null }); }
      if (a.simple_promotions && (mix.spSamples || 0) < 1) { mix.spSamples = 1; mix.anchorSample = (mix.anchorSample || '') + ' ## SP ' + String(typeof a.simple_promotions === 'string' ? a.simple_promotions : JSON.stringify(a.simple_promotions)).slice(0, 1500); }
      if (a.is_ads === false && (a.ad_aweme_source || (a.commerce_config_data && a.commerce_config_data.length))) mix.softAd++;
      for (const k of Object.keys(a)) if (/anchor|product|promotion|commerce|ecom|shop|goods|commodity|cart|room/i.test(k)) mix.keys[k] = (mix.keys[k] || 0) + 1;
    }
    const mixLine = 'ad=' + mix.ad + ' live=' + mix.live + ' noVideo=' + mix.noVideo + ' other=' + mix.other +
      ' | kept shop=' + mix.shop + ' liveAuthor=' + mix.liveAuthor + ' softAd=' + mix.softAd +
      ' | keys=' + Object.keys(mix.keys).sort().join(',') + (mix.liveSample ? ' | LIVESAMPLE ' + mix.liveSample : '') + (mix.anchorSample ? ' | ANCHOR' + mix.anchorSample : '');
    return JSON.stringify({ status: r.s, items, hasMore: !!d.has_more, msg: d.status_msg || null, mix: mixLine,
      diag: 'tab s=' + r.s + ' code=' + d.status_code + ' signed=' + /a_bogus=/.test(r.u || '') + ' raw=' + raw.length + ' kept=' + items.length + ' tall=' + tall + ' follow=' + fol });
    """#

    private static let watchJS = #"""
    const s = await req('POST', '/aweme/v2/web/aweme/stats/?' + q({}),
      new URLSearchParams({ aweme_type: type, item_id: id, source: '0', play_delta: '1' }).toString());
    const ds = parse(s.t) || {};
    let h = { s: 0 }, dh = {};
    if (author) {
      h = await req('POST', '/aweme/v1/web/history/write/?' + q({}),
        new URLSearchParams({ aweme_id: id, author_id: author, pre_item_seen: seen, pre_item_id: pre }).toString());
      dh = parse(h.t) || {};
    }
    return JSON.stringify({ stats: [s.s, ds.status_code], history: [h.s, dh.status_code] });
    """#

    private static let commentJS = #"""
    const P = Object.assign({}, base, { aweme_id: id, cursor: cursor, count: '20', item_type: '0', whale_cut_token: '', cut_version: '1', rcFT: '' });
    if (ins) P.insert_ids = ins;
    const r = await req('GET', '/aweme/v1/web/comment/list/?' + new URLSearchParams(P).toString());
    const d = parse(r.t);
    if (!d) return JSON.stringify({ status: r.s, items: [], cursor: 0, hasMore: false, total: 0, msg: 'blocked' });
    const ddImg = o => { const u = o && o.url_list && o.url_list[0]; return u ? { u, w: o.width || 0, h: o.height || 0 } : null; };
    const ddImages = c => (c.image_list || []).map(x => {
      const m = ddImg(x.medium_url) || ddImg(x.thumb_url) || ddImg(x.crop_url) || ddImg(x.origin_url);
      const o = ddImg(x.origin_url) || m;
      return m ? { thumb: m.u, full: o.u, w: o.w || m.w, h: o.h || m.h } : null;
    }).filter(Boolean);
    const ddSticker = c => {
      const s = c.sticker; if (!s) return null;
      const st = ddImg(s.static_url) || ddImg(s.animate_url); if (!st) return null;
      const an = ddImg(s.animate_url) || st;
      return { thumb: st.u, full: an.u, w: s.width || st.w, h: s.height || st.h };
    };
    const ddStableID = v => typeof v === 'string' ? (v && v !== '0' ? v : null) : Number.isSafeInteger(v) && v > 0 ? String(v) : null;
    const ddCommentID = c => [c.cid, c.user && c.user.uid, c.reply_id, c.reply_to_reply_id].some(v => typeof v === 'number' && !Number.isSafeInteger(v)) ? '' : ddStableID(c.cid) || '';
    const one = c => ({
      id: ddCommentID(c), text: c.text || '', name: (c.user && c.user.nickname) || '', sec: (c.user && c.user.sec_uid) || null, avatar: c.user && first(c.user.avatar_thumb),
      digg: c.digg_count || 0, time: c.create_time || 0, replies: c.reply_comment_total || 0, ip: c.ip_label || null, userDigged: c.user_digged ? 1 : 0,
      images: ddImages(c), sticker: ddSticker(c),
      parent: ddStableID(c.reply_id),
      uid: ddStableID(c.user && c.user.uid),
      replyTo: ddStableID(c.reply_to_reply_id),
      replyToName: c.reply_to_username || null
    });
    // insert_ids 定位楼中楼时，那条回复挂在一级评论的 reply_comment 里
    const items = (d.comments || []).map(c => Object.assign(one(c), (ins && c.reply_comment && c.reply_comment.length) ? { pinned: c.reply_comment.map(r => Object.assign(one(r), { replies: 0 })) } : {}));
    return JSON.stringify({ status: r.s, items, cursor: d.cursor || 0, hasMore: !!d.has_more, total: d.total || 0, msg: null });
    """#
}

/// 隐藏网页要挂进窗口里，JS 定时器 / 网络才不被系统节流
private struct DouyinBridgeHost: UIViewRepresentable {
    let bridge: DouyinBridge
    func makeUIView(context: Context) -> UIView {
        let v = UIView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        v.isUserInteractionEnabled = false
        v.accessibilityElementsHidden = true
        v.alpha = 0.01
        v.clipsToBounds = true
        bridge.web.frame = CGRect(x: 0, y: 0, width: 1200, height: 800)
        if !DDPerfExperiment.off("SIGNWEB") { v.addSubview(bridge.web) }
        return v
    }
    func updateUIView(_ uiView: UIView, context: Context) {}
}


// MARK: - 推荐流

/// 本地关注同步状态（App 内关注/取关立刻记下）：推荐过滤时本地状态优先于接口旧字段，
/// 刚关注的作者马上不再进推荐，刚取关的也不被接口残留 follow=1 误拦。
@MainActor
enum DYFollowStateStore {
    private(set) static var states: [String: Bool] = [:]
    static func remember(secUid: String?, uid: String?, followed: Bool) {
        if let secUid, !secUid.isEmpty { states[secUid] = followed }
        if let uid, !uid.isEmpty { states[uid] = followed }
    }
    /// 是否已关注：本地同步状态优先，其次接口真实字段（follow>0 已关注/互关，special>0 特别关注）
    static func isFollowed(_ item: DYAweme) -> Bool {
        if let sec = item.author.secUid, let v = states[sec] { return v }
        if let uid = item.author.uid, let v = states[uid] { return v }
        if (item.author.follow ?? 0) > 0 || (item.author.special ?? 0) > 0 { return true }
        if let live = item.live {
            if let sec = live.ownerSec, let v = states[sec] { return v }
            if let uid = live.ownerUID, let v = states[uid] { return v }
            if (live.ownerFollow ?? 0) > 0 { return true }
        }
        return false
    }
}

@MainActor
final class DYFeedModel: ObservableObject {
    @Published var items: [DYAweme] = []
    @Published var error: String?
    @Published var loading = false
    @Published var offlinePlayback = false
    @Published var savedOfflineIDs: [String] = []
    @Published var automaticOfflineIDs: [String] = []
    var failedRecommendationIDs: Set<String> = []
    var finishedOfflineID: String?
    var onlineContinuationID: String?
    var onlineRecoveryTask: Task<Void, Never>?
    var recoveringOnlineEpoch: Int?
    var offlineEpoch = 0
    /// 当前 loading 属于哪一代：刷新换代后旧预取仍在飞时，新一轮 loadMore 不被它堵住
    var loadingEpoch = -1
    var pathIsOffline = false
    /// 空推荐重试进行中，避免前台恢复和路径回调叠在一起再锁回离线
    var recoveringEmpty = false
    @Published var liked: Set<String> = []
    @Published var collected: Set<String> = []
    @Published var toast: String?
    /// 是否已登录抖音（登录后推荐流才按账号个性化，点赞/收藏才能进账号）
    @Published var isLoggedIn = false
    private var hasMore = true
    /// 推荐换源（1.6.0）：网页流健康度 + 本轮是否已切 App 源
    private var webHealth = DDWebFeedHealth()
    private var usingAppSource = false
    private let defaults: UserDefaults
    /// 切换界面模式（经典 ⇄ 默认/简洁/极简）会换一套根视图：当前条和各条进度记在模型上，
    /// 新根视图接着播同一条，不重新拉推荐（见 handoff()）。
    var handoffCurrentID: String?
    var handoffPositions: [String: Double] = [:]
    /// 冷启动秒开只做一次：两套根视图都会调 restoreForLaunch，第二次再播种会把旧池塞回来
    private var didRestoreForLaunch = false

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func allowedRecommendations(_ candidates: [DYAweme]) -> [DYAweme] {
        let filter = DYHashtagFilter(rawValue: defaults.string(forKey: DYHashtagFilter.storageKey) ?? "")
        // 推荐不混已关注作者（洋洋：我的关注放到关注里就行）：三布局网格/沉浸/海报共用此入口，
        // 关注页走独立列表不受影响。关注状态以接口真实字段为准，本地同步状态优先。
        return withoutDisabledLive(candidates.filter {
            !DYFollowStateStore.isFollowed($0)
                && !filter.blocks(description: $0.desc, knownNames: $0.hashtagNames ?? [])
        })
    }

    /// 本地关注状态变化后清掉已加载推荐里的已关注作者（正在播的那条保留，免得关注完画面被抽走；
    /// 下次刷新它也不会再回来）。候选池全清。
    func purgeFollowedAuthors() {
        pool = allowedRecommendations(pool)
        guard let keep = handoffCurrentID else { return }
        items = items.filter { $0.id == keep || !DYFollowStateStore.isFollowed($0) }
    }

    /// 看过的不再推荐（开关「不再推荐看过的视频」，App 启动时注入 DYSeenHistory；脚本测试里默认什么都没看过）
    nonisolated(unsafe) static var isSeen: (String) -> Bool = { _ in false }
    /// 新拉到的推荐：去掉看过的（只用于刚从接口拿回来的，不动已经排进列表 / 正在播的）
    func unseen(_ fresh: [DYAweme]) -> [DYAweme] {
        let kept = fresh.filter { !Self.isSeen($0.id) }
        if kept.count < fresh.count { DYLiveModel.log("DDSEEN skip=\(fresh.count - kept.count)/\(fresh.count)") }
        return kept
    }

    /// 「推荐里插入直播间」开关（默认关）：关时所有推荐内容不含直播，直播只在直播页签；
    /// 开时推荐里保留官方插入的直播间。广告同理按设置过滤。
    /// 与标签过滤同一入口生效，覆盖拉取、缓存、候选池与刷新；拨开关由页面 task 立即重过滤已加载列表。
    func withoutDisabledLive(_ items: [DYAweme]) -> [DYAweme] {
        // 键名写死成字面量：标签过滤脚本测试单独编译这段，拿不到 DYFeedExtras
        let live = defaults.object(forKey: "douyin_feed_live_v1") as? Bool ?? false
        let ads = defaults.object(forKey: "douyin_feed_ads_v1") as? Bool ?? true
        return items.filter { (live || $0.live == nil) && (ads || $0.isAd != true) }
    }

    /// Keep the active video when possible; otherwise prefer the next surviving recommendation.
    @discardableResult
    func applyHashtagFilter(currentID: String?) -> String? {
        let previous = items
        let index = currentID.flatMap { id in previous.firstIndex { $0.id == id } } ?? 0
        items = allowedRecommendations(items)
        pool = allowedRecommendations(pool)
        if let currentID, items.contains(where: { $0.id == currentID }) { return currentID }
        let survivingIDs = Set(items.map(\.id))
        let next = previous.dropFirst(index).first { survivingIDs.contains($0.id) }?.id
        if items.isEmpty { fill(6, relaxed: true); return items.first?.id }
        return currentID == nil ? items.first?.id : (next ?? items.last?.id)
    }

    /// 竖着看时按约 70% 竖屏均匀穿插（网页推荐接口本身竖屏只占 1～3 成，原序播放几乎全是横屏）；
    /// 「横着看 + 只放横屏内容」时只取横屏。暂时没排进去的留在候选池，保持推荐原顺序。
    @AppStorage("douyin_wide_landscape_v1") var landscapeWhenWide = false
    @AppStorage("douyin_portrait_mix_v1") var portraitMix = false
    /// 画面统一规则开关（大画面铺满/小画面居中）；设置里无选项，菜单/捏合可切完整画面
    @AppStorage(DYVideoFit.preferenceKey) var autoFit = true
    /// 当前播放区是不是横的（宽 > 高），由页面布局同步
    var screenWide = false
    /// 候选池：拉到了但横屏限定下暂时不放的（保持推荐原顺序），以及启动时本地已缓存没看过的
    var pool: [DYAweme] = []
    static let poolCap = 80

    static func isPortrait(_ a: DYAweme) -> Bool { !a.images.isEmpty || a.isTallFrame }

    /// 竖着看（或关掉横屏限定）时的竖屏目标占比。
    static let portraitTarget = 0.7
    /// 穿插额度（类似 Bresenham）：初值 1 - 目标，保证每次重排后第一条先放竖屏。
    private var mixCredit = 1 - DYFeedModel.portraitTarget

    /// 横屏限定时只要横屏。
    var landscapeOnlyActive: Bool { screenWide && landscapeWhenWide }
    /// 当前竖屏目标：横屏限定 0；开了「固定 70% 竖屏」为 0.7；关掉为 nil（按推荐原顺序）。
    var targetRatio: Double? { landscapeOnlyActive ? 0 : (portraitMix ? Self.portraitTarget : nil) }

    /// 从候选池往列表里排最多 maxN 条：竖横按目标比例均匀穿插（70% → 竖横竖竖横竖竖…），
    /// 同方向内保持推荐原顺序；横屏限定时只取横屏。
    /// relaxed = 比例凑不齐时照原顺序放（别让列表断粮）；横屏限定不放宽。
    @discardableResult
    func fill(_ maxN: Int, relaxed: Bool = false) -> Int {
        pool = allowedRecommendations(pool)
        guard let r = targetRatio else {
            // 关掉固定比例：按推荐原顺序放
            let n = min(maxN, pool.count)
            items.append(contentsOf: pool.prefix(n))
            pool.removeFirst(n)
            return n
        }
        var placed: [DYAweme] = []
        while placed.count < maxN, !pool.isEmpty {
            let idx: Int?
            if r <= 0 {
                idx = pool.firstIndex { !Self.isPortrait($0) }
            } else if relaxed {
                idx = 0
            } else {
                let wantPortrait = mixCredit + r >= 1 - 1e-9
                idx = pool.firstIndex { Self.isPortrait($0) == wantPortrait }
            }
            guard let i = idx else { break }
            let a = pool.remove(at: i)
            placed.append(a)
            if r > 0 { mixCredit = (mixCredit + r - (Self.isPortrait(a) ? 1 : 0)).clamped(-1, 1) }
        }
        // 整批一次赋值：逐条 append 会让 @Published 连发、整屏跟着重算（刷新慢的一环）
        if !placed.isEmpty { items.append(contentsOf: placed) }
        return placed.count
    }

    /// 横屏限定开关 / 方向变了：当前条之后的重新排（当前这条不动，不打断播放）
    /// keepAll = 原来排在后面的不能因为竖横比例凑不齐就被拿掉（启动时用：那几条是本地缓存好的，
    /// 推荐还没拉回来之前只有它们能播；横屏限定时仍然只留横屏）。
    func remix(after index: Int?, keepAll: Bool = false) {
        let keep = (index ?? -1) + 1
        guard keep <= items.count else { return }
        let upcoming = Array(items[keep...])
        items.removeSubrange(keep...)
        pool = upcoming + pool
        mixCredit = 1 - Self.portraitTarget
        let placed = fill(max(upcoming.count, 6))
        if keepAll, placed < upcoming.count { fill(upcoming.count - placed, relaxed: true) }
        trimPool()
    }

    /// 启动时把本地已缓存、没看过、又不在列表里的放到候选池最前（秒开）
    func seedPool(_ cached: [DYAweme]) {
        let have = Set(items.map(\.id)).union(pool.map(\.id))
        pool = unseen(allowedRecommendations(cached)).filter { !have.contains($0.id) } + pool
    }

    private func trimPool() {
        // 超上限：先丢当前用得少的那一类里最早的（横屏限定丢竖屏；竖着看丢横屏，接口横屏本来就多）
        while pool.count > Self.poolCap {
            let dropPortrait = landscapeOnlyActive
            if let i = pool.firstIndex(where: { Self.isPortrait($0) == dropPortrait }) { pool.remove(at: i) }
            else { pool.removeFirst() }
        }
    }

    /// want = 本次至少补几条进列表（沉浸页 6 条够用；卡片主页一屏多张，要更大批量）
    /// 返回实际新增条数，卡片主页据此判断是否到底/失败停自动加载。
    @discardableResult
    /// onFirstPlayable：列表从空到有第一条能播的就立刻回调（不等凑满 want 条），
    /// 首屏拿到第一条就起播，后面的批次在后台接着补。
    func loadMore(_ bridge: DouyinBridge, want: Int = 6, onFirstPlayable: (() -> Void)? = nil,
                  pullDownRefresh: Bool = false, maxPages: Int = 8) async -> Int {
        guard !offlinePlayback else { return 0 }
        #if DEBUG
        if ProcessInfo.processInfo.environment["DOUYIXIA_HASHTAG_FIXTURE"] == "1" {
            if ProcessInfo.processInfo.environment["DOUYIXIA_TEST_RECONNECT_AFTER"] != nil {
                let seen = Set(items.map(\.id))
                items += allowedRecommendations(Self.hashtagFixtures).filter { !seen.contains($0.id) }
            }
            error = items.isEmpty ? "暂时没有符合屏蔽关键词条件的推荐" : nil
            return 0
        }
        #endif
        guard !(loading && loadingEpoch == offlineEpoch), hasMore || items.isEmpty || !pool.isEmpty else { return 0 }
        let epoch = offlineEpoch
        loading = true
        loadingEpoch = epoch
        defer { if loadingEpoch == epoch { loading = false } }
        var announcedFirst = !items.isEmpty
        func announceFirstIfNeeded() {
            guard !announcedFirst, !items.isEmpty else { return }
            announcedFirst = true
            onFirstPlayable?()
        }
        var added = fill(want)
        announceFirstIfNeeded()
        // 自动模式已切 App 源就留在 App 源补（以前每轮先白打两批重复网页才切，刷新干等）
        if (DDRecommendSource.current == .app || (DDRecommendSource.current == .auto && usingAppSource)), added < want {
            usingAppSource = true
            added += await ingestAppFeed(want: want - added, pullDown: pullDownRefresh, epoch: epoch)
            announceFirstIfNeeded()
        }
        do {
            var pages = 0
            // 刷新/App 源已凑够一屏（6 条）就先上屏，剩余后台补：以前要凑满 18/36 条全新
            // 才替换画面，官方回重复时串行翻十几页，刷新转圈久等（洋洋：刷新非常慢）
            while added < want && pages < maxPages && (hasMore || items.isEmpty)
                    && !(pullDownRefresh && added >= 6)
                    && !(usingAppSource && added >= 6) {
                let r = try await bridge.fetchFeed(pullDown: pullDownRefresh && pages == 0)
                guard !Task.isCancelled, !offlinePlayback, epoch == offlineEpoch else { return added }
                pages += 1
                let seen = Set(items.map(\.id)).union(pool.map(\.id))
                var batchSeen = seen
                let fresh = unseen(allowedRecommendations(r.items)).filter { a in !a.id.isEmpty && batchSeen.insert(a.id).inserted && (a.play != nil || !a.images.isEmpty || a.live != nil) }
                // 网页流重复判定：连续两批新增占比太低，自动模式切 App 源补一批
                if DDRecommendSource.current == .auto, !usingAppSource,
                   webHealth.record(total: r.items.count, fresh: fresh.count) {
                    usingAppSource = true
                    let appAdded = await ingestAppFeed(want: want - added, epoch: epoch)
                    if appAdded > 0 { added += appAdded; announceFirstIfNeeded() }
                    if added >= 6 { break }
                }
                // 账号里已点赞/已收藏的，进页面就是选中态。
                // 批量合并后一次赋值：逐条 insert 会让 @Published 连发、整屏跟着重算十几次
                let newLiked = Set(fresh.filter { $0.userDigged == 1 }.map(\.id)).subtracting(liked)
                if !newLiked.isEmpty { liked.formUnion(newLiked) }
                let newCollected = Set(fresh.filter { $0.isCollect == 1 }.map(\.id)).subtracting(collected)
                if !newCollected.isEmpty { collected.formUnion(newCollected) }
                // 智能推荐：抖音原生批次入池前按本地兴趣画像重排（关/冷启动=原生顺序）
                DYSeenHistory.shared.markBatch(fresh.map(\.id))
                pool.append(contentsOf: DDRecommendRanker.shared.rerank(fresh, recent: Array(items.suffix(12))))
                hasMore = r.hasMore && !fresh.isEmpty
                added += fill(want - added)
                announceFirstIfNeeded()
            }
            guard epoch == offlineEpoch else { return added }
            // 竖横凑不齐（如接口连着几页没竖屏）时按原顺序补，横屏限定不放宽
            if added == 0, !landscapeOnlyActive { added += fill(want, relaxed: true); announceFirstIfNeeded() }
            trimPool()
            DYLiveModel.log("DDMIX added=\(added) pool=\(pool.count) ratio=\(targetRatio.map { String(format: "%.2f", $0) } ?? "off") landscapeOnly=\(landscapeOnlyActive) wide=\(screenWide) recent=\(items.suffix(20).filter(Self.isPortrait).count)/\(min(20, items.count))")
            error = (items.isEmpty && added == 0) ? (DYHashtagFilter(rawValue: defaults.string(forKey: DYHashtagFilter.storageKey) ?? "").tags.isEmpty
                ? "暂时没刷到推荐，登录后或稍后再试" : "暂时没有符合屏蔽关键词条件的推荐，可调整屏蔽关键词或稍后重试") : nil
        } catch {
            if !offlinePlayback, epoch == offlineEpoch, items.isEmpty { self.error = error.localizedDescription }
        }
        return added
    }

    /// App 推荐源补一批：与网页源同一套过滤（不混关注、已看去重、直播/广告开关）。
    /// App 源异常诚实回落网页，不刷空列表。
    private func ingestAppFeed(want: Int, pullDown: Bool = false, epoch: Int) async -> Int {
        guard want > 0 else { return 0 }
        do {
            let r = try await DDAppRecommendFeed.fetch(pullDown: pullDown)
            guard epoch == offlineEpoch else { return 0 }
            let seen = Set(items.map(\.id)).union(pool.map(\.id))
            var batchSeen = seen
            let fresh = unseen(allowedRecommendations(r.items)).filter { a in !a.id.isEmpty && batchSeen.insert(a.id).inserted && (a.play != nil || !a.images.isEmpty || a.live != nil) }
            guard !fresh.isEmpty else { return 0 }
            DYSeenHistory.shared.markBatch(fresh.map(\.id))
            pool.append(contentsOf: DDRecommendRanker.shared.rerank(fresh, recent: Array(items.suffix(12))))
            showToast("已换 App 推荐")
            return fill(want)
        } catch {
            guard epoch == offlineEpoch else { return 0 }
            usingAppSource = false
            webHealth.reset()
            showToast("App 推荐暂时不可用，已回网页推荐")
            return 0
        }
    }

    func reset() { items = []; hasMore = true; error = nil; pool = []; mixCredit = 1 - Self.portraitTarget; offlineEpoch += 1 }

    /// 长刷防闪退：推荐列表只增不减时，分页器 ids/body、主页网格 diff、loadMore 去重集合
    /// 全随条数线性变贵，条目与封面/播放器资源累积到系统内存上限被杀（刷着刷着闪退）。
    /// 超过上限只裁当前条很久以前的历史（保留身后 80 条可回滑），当前条与后面不动。
    func trimHistory(around currentID: String?) {
        guard items.count > 220, let currentID,
              let i = items.firstIndex(where: { $0.id == currentID }), i > 80 else { return }
        let drop = i - 80
        items.removeFirst(drop)
        let keep = Set(items.map(\.id)).union(pool.map(\.id))
        liked.formIntersection(keep)
        collected.formIntersection(keep)
        handoffPositions = handoffPositions.filter { keep.contains($0.key) }
        DYLiveModel.log("DDTRIM feed drop=\(drop) left=\(items.count)")
    }
}

private struct DyOpenCommentAuthorKey: EnvironmentKey {
    static let defaultValue: ((DYAweme.Author) -> Void)? = nil
}
private struct DuoSystemBarsKey: EnvironmentKey {
    static let defaultValue: Bool = false
}
private struct DyClassicBottomBarKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}
private struct DyOfflineVideoPlaybackKey: EnvironmentKey {
    static let defaultValue: DYOfflinePlaybackContext? = nil
}
private struct DdCoverLevelKey: EnvironmentKey {
    static let defaultValue: Int = 0
}
private struct DuoInlineVideoNavigationKey: EnvironmentKey {
    static let defaultValue: Bool = false
}
private struct DuoContentInsetsKey: EnvironmentKey {
    static let defaultValue: EdgeInsets = EdgeInsets()
}
private struct DuoVisibleVideoKey: EnvironmentKey {
    static let defaultValue: Binding<DYAweme?> = .constant(nil)
}
private struct DuoCleanScreenKey: EnvironmentKey {
    static let defaultValue: Bool = false
}
private struct DyStandaloneBackKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}
private struct DyStandaloneBackIdentifierKey: EnvironmentKey {
    static let defaultValue: String = "douyin.list.back"
}

extension EnvironmentValues {
    /// 评论区点头像/昵称：打开该用户的原生作者主页（由所在的 feed 页注入）
    var dyOpenCommentAuthor: ((DYAweme.Author) -> Void)? {
        get { self[DyOpenCommentAuthorKey.self] }
        set { self[DyOpenCommentAuthorKey.self] = newValue }
    }
    var duoSystemBars: Bool {
        get { self[DuoSystemBarsKey.self] }
        set { self[DuoSystemBarsKey.self] = newValue }
    }
    var dyClassicBottomBar: CGFloat {
        get { self[DyClassicBottomBarKey.self] }
        set { self[DyClassicBottomBarKey.self] = newValue }
    }
    var dyOfflineVideoPlayback: DYOfflinePlaybackContext? {
        get { self[DyOfflineVideoPlaybackKey.self] }
        set { self[DyOfflineVideoPlaybackKey.self] = newValue }
    }
    /// 全屏播放器打开时的遮罩层级（见 DDPlayback.coverLevels）；首页为 0
    var ddCoverLevel: Int {
        get { self[DdCoverLevelKey.self] }
        set { self[DdCoverLevelKey.self] = newValue }
    }
    var duoInlineVideoNavigation: Bool {
        get { self[DuoInlineVideoNavigationKey.self] }
        set { self[DuoInlineVideoNavigationKey.self] = newValue }
    }
    var duoContentInsets: EdgeInsets {
        get { self[DuoContentInsetsKey.self] }
        set { self[DuoContentInsetsKey.self] = newValue }
    }
    var duoVisibleVideo: Binding<DYAweme?> {
        get { self[DuoVisibleVideoKey.self] }
        set { self[DuoVisibleVideoKey.self] = newValue }
    }
    var duoCleanScreen: Bool {
        get { self[DuoCleanScreenKey.self] }
        set { self[DuoCleanScreenKey.self] = newValue }
    }
}


struct DYUpstreamFeedScreen: DYRecommendFeedHost {
    /// 从卡片主页点进沉浸页时的返回回调（并入左上角模式菜单）；抖音布局本身不需要返回，为 nil
    let onBackHome: (() -> Void)?
    /// 直播间退出专用：立即回主界面，不走滑出动画（洋洋 2026-12-22 短暂停留）
    let onExitLiveRoom: (() -> Void)?
    init(bridge: DouyinBridge, feed: DYFeedModel, onBackHome: (() -> Void)? = nil,
         onExitLiveRoom: (() -> Void)? = nil) {
        self.bridge = bridge
        self.feed = feed
        self.onBackHome = onBackHome
        self.onExitLiveRoom = onExitLiveRoom
        // 从另一套界面切过来：接着播同一条、同一进度
        // 首次布局 LazyVStack 不认 scrollPosition 初值（会停在第一条），由 DYFeedPager.onAppear 显式滚到当前条。
        let handoff = feed.handoff()
        _resumeBox = State(initialValue: DYResumeBox(handoff?.positions ?? [:]))
        _handoffID = State(initialValue: handoff?.currentID)
        _currentID = State(initialValue: handoff?.currentID)
        _scrollID = State(initialValue: handoff?.currentID)
    }
    @State private var handoffID: String?

    @State private var followCommentItem: DYAweme?
    // 评论排布与经典同一份（DYCommentStage）；系统铰链状态同一来源（DYHingeStateRoot）
    @Environment(\.dyStacksLandscapeComments) private var stacksLandscapeComments
    @Environment(\.dyDuoLandscapeWindow) private var duoLandscapeWindow
    @Environment(\.dyHingeClosed) private var hingeClosed
    @State private var residentComments = false
    @State private var bookFoldComments = false
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    /// 签名页和推荐流由 DouyinFeedScreen 持有，两套根视图共用：切换界面模式不重新连接、不换一批视频。
    @ObservedObject var bridge: DouyinBridge
    @ObservedObject var feed: DYFeedModel
    @AppStorage(DYHashtagFilter.storageKey) private var blockedHashtags = ""
    @AppStorage(DYFeedExtras.adKey) private var feedAdsOn = true
    @AppStorage(DYFeedExtras.liveKey) private var feedLiveOn = false
    @Environment(\.dyHashtagFilterPresented) private var hashtagFilterPresented
    @State private var insets = EdgeInsets()
    @State var preloader = DYPreloader()
    @State var resumeBox = DYResumeBox()
    var resume: [String: Double] {
        get { resumeBox.positions }
        nonmutating set { resumeBox.positions = newValue }
    }
    @State var currentID: String?
    @State var scrollID: String?
    @State var userScrolling = false
    @State var scrollEndTask: Task<Void, Never>?
    @State var initialized = false
    @State var refreshing = false
    @State var showComments = false
    @State private var web: DYWebTarget?
    /// App 内登录页（关注页「登录」等入口）
    @State private var showAppLogin = false
    @State private var showSettings = false
    @State private var settingsCoverID = UUID()
    @State var tab: DYTab = {
        let e = ProcessInfo.processInfo.environment
        if e["DOUYIXIA_STARTLIVE"] == "1" { return .live }
        if e["DOUYIXIA_STARTFOLLOW"] == "1" { return .follow }
        return .recommend
    }()
    @StateObject private var live = DYLiveModel()
    /// 从推荐流点进的直播间：退出直播间就回推荐原位（不留在直播频道）
    @State private var liveFromFeed = false
    @State var searchSession: DYSearchSession?
    @State private var searchIsSplit = false
    private var showSearch: Bool { searchSession != nil }
    @State var lastFeedPull = Date.distantPast
    @State private var showMine = false
    /// 信息/我的全屏页的遮罩 owner：重复 onAppear 不叠层，迟到 onDismiss 只放自己那层
    @State private var mineCoverID = UUID()
    @State private var messagesCoverID = UUID()
    /// 顶栏「我的」按钮用的账号头像
    @State private var authorTarget: DYAweme.Author?
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @State private var showMessages = false
    /// 从模块菜单「我的」打开信息页时直接停在「我的」
    @State private var messagesStartOnMine = false
    /// 信息页「已盖上」：比 showMessages 晚一点置位。
    /// 点信息时如果同一帧就把所有视频页标成 inactive，整列视频页重建 + 播放器拆停都挤在弹出前（实测 ~550ms 才开始弹）。
    /// 先弹页面、动画走完再让视频页退场；弹出时外层视频已经由 pauseAll(.cover) 暂停，不会漏声。
    @State private var messagesCovering = false
    /// 盖在视频上的页面（我的/信息/搜索/作者）打开时，所有视频和直播都停
    private var overlayOpen: Bool { hashtagFilterPresented || (showSearch && (!searchIsSplit || searchSession?.presentsVideo == true)) || showMine || messagesCovering || authorTarget != nil }
    /// 关注流列表与当前条留在屏幕上：切回关注页直接复用，不再每次重建、重新拉第一页。
    @StateObject private var followList = DYPagedModelHolder()
    @State private var followCurrentID: String?
    /// 半折叠/合屏：顶栏要整体左移躲开前摄挖孔，间距也收紧（默认模式用）
    @State private var topNudge: CGFloat = 0
    /// 默认模式顶栏的垂直位置：
    /// - Duo 内屏：0，与系统时间同一行；Duo 外屏：-80，贴物理屏顶（外屏窗口内容区比物理顶端低约 80pt）
    /// - 其他 iPhone / iPad：放到顶部安全区下沿，避开状态栏和灵动岛
    private var topBarTopPadding: CGFloat {
        if DYDuoMetrics.isDuoHardware { return hSize == .regular ? 0 : -80 }
        // 紧凑宽度下顶栏自带约 80pt 的下沉（Duo 外屏用 -80 抵消贴顶）；
        // 其他手机先抵消这 80，再让到顶部安全区下沿，避开状态栏和灵动岛。
        // 这一层忽略了顶部安全区，GeometryProxy 量到的 top 是 0，直接读窗口的安全区。
        let safeTop = DYDuoMetrics.windowSafeTop
        return hSize == .regular ? safeTop : safeTop - 80
    }
    /// 顶栏可用宽度：评论栏从右侧滑出时 = 视频区宽度，顶栏跟着视频居中、自适应收紧（默认模式用）
    @State private var topBarWidth: CGFloat?
    @State private var topChrome = CGRect.zero
    /// 播放速度（更多 → 倍速）：全局速度，长按锁定只作用于单条视频，不写这里
    @AppStorage("douyin_playback_rate_v1") private var playbackRate = 1.0
    @State var noticeUnread = 0
    @State private var wideToken = UUID()

    @AppStorage(DYDuoStatusPrefs.outerShowKey) private var outerStatusShown = false
    /// 时间 / 信号：沉浸模式藏；直板机沉浸也照常显示时间 / 电池；Duo 沉浸照旧藏
    @ObservedObject private var immersiveState = DYImmersiveState.shared
    @ObservedObject private var playbackVisibility = DYPlaybackVisibility.shared
    private var statusBarHidden: Bool {
        guard immersiveOn, DYDuoMetrics.isDuoHardware else { return false }
        // 设置「外屏显示时间 / 电池」打开时，外屏一律不藏
        if hingeClosed && outerStatusShown { return false }
        return immersiveState.on || hingeClosed
    }
    /// 沉浸只在播放时生效：暂停后顶栏 / 状态栏都回来（直播卡没有暂停态，一直沉浸）
    private var immersiveOn: Bool {
        guard tab != .live, !playbackVisibility.paused else { return false }
        return immersiveState.on
    }

    private var chrome: some View {
        ZStack(alignment: .top) {
            layoutRoot
                .ignoresSafeArea(edges: [.top, .horizontal])
            if !(tab == .live && (live.clean || live.entered)), !commentsOpen, !immersiveOn {
                VStack(spacing: 6) {
                    topBar
                }
                .padding(.top, topBarTopPadding)
                // 评论栏展开：顶栏只占视频那一块，跟着视频缩到左边。直播预览仍量这块的下沿。
                .frame(width: topBarWidth)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    GeometryReader { proxy in
                        Color.clear.preference(key: DYTopChromeFrameKey.self, value: proxy.frame(in: .named("\(DDBrand.id).feed")))
                    }
                }
            }
        }
        .onPreferenceChange(DYTopChromeFrameKey.self) { next in
            guard abs(next.maxY - topChrome.maxY) > 0.5 || abs(next.minY - topChrome.minY) > 0.5 else { return }
            topChrome = next
        }
        .modifier(DDClassicTopInset(active: true))
        .coordinateSpace(name: "\(DDBrand.id).feed")
        .environment(\.dyCommentsOpen, commentsOpen)
        // 外屏叠放评论时状态栏让位（与经典首页同口径）
        .modifier(DYCommentBarPolicy(hidesStatus: hidesCommentStatus,
                                     usesHorizontalStatus: horizontalCommentStatus))
        // 直播间返回键只保留 DYLiveRoomPage 里那一颗画面内「返回」胶囊：
        // 主视图不挂 DDNavStack / toolbar，避免 Duo 系统侧栏再渲染一个重复的返回按钮。
    }

    private var loadedFeed: some View {
        chrome.background(DouyinBridgeHost(bridge: bridge).frame(width: 1, height: 1).allowsHitTesting(false))
        .task {
            guard !initialized else { return }
            initialized = true
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_HASHTAG_FIXTURE"] == "1", !DYOfflineDownloads.shared.isOffline {
                feed.items = feed.allowedRecommendations(DYFeedModel.hashtagFixtures)
                currentID = feed.items.first?.id
                scrollID = currentID
                return
            }
            #endif
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: DYLaunchMute.sessionOptions)
            try? AVAudioSession.sharedInstance().setActive(true)
            // 真机流量回归：DOUYIXIA_AUTOSWIPE=<条数>,<每条秒数> 自动翻页，测边下边播的起播 / 卡顿 / 实际下载量
            if let spec = ProcessInfo.processInfo.environment["DOUYIXIA_AUTOSWIPE"] {
                let parts = spec.split(separator: ",").compactMap { Double($0) }
                let count = Int(parts.first ?? 20), dwell = parts.count > 1 ? parts[1] : 4
                Task { @MainActor in
                    try? await ddSleep(seconds: Double(6))
                    for n in 0..<count {
                        guard let id = currentID, let i = currentIndex, i + 1 < feed.items.count else {
                            try? await ddSleep(seconds: Double(2)); continue
                        }
                        // 交替：短停（模拟刷走）/ 长停（模拟看完一部分）
                        let wait = n % 4 == 3 ? dwell * 4 : dwell
                        try? await ddSleep(seconds: Double(wait))
                        advance(from: id, to: feed.items[i + 1].id)
                    }
                    DYLiveModel.log("DDAUTOSWIPE done n=\(count)")
                }
            }
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_SELFTEST"] == "1" { Task { await DDSelfTest.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_APITEST"] == "1" { Task { await DDApiProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_SEARCHCAT"] == "1" { Task { await DDSearchCatProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_IMREAD"] == "1" { Task { await DDIMReadProbe.run() } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_CLIENTAB"] == "1" { Task { await DDClientABProbe.run() } }
            if let t = ProcessInfo.processInfo.environment["DOUYIXIA_IMSEND"], !t.isEmpty { Task { await DDIMSendProbe.run(t) } }
            if let js = ProcessInfo.processInfo.environment["DOUYIXIA_CHATJS"], !js.isEmpty { Task { await DDChatJSProbe.run(js) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_COMMENT_STRESS"] != nil { Task { await DDCommentStress.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_LIVEPROBE"] == "1" { Task { await DDFeatureProbe.run(bridge, live: live) } }
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_APISCAN"] == "1" { Task { await DYApiScanner.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_CPROBE"] == "1" { Task { await DYCommentApiProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_WEBAPI"] == "1" { Task { await DYWebApiProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_IMGUP"] == "1" { Task { await DYWebApiProbe.uploadSmoke(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_LOGINPROBE"] == "1" { Task { await DYLoginProbe.run(bridge) } }
            #endif
            if ProcessInfo.processInfo.environment["DOUYIXIA_EXPORTTEST"] == "1" { Task { await DDFeatureProbe.exportHeadProbe(bridge) } }
            // 真机验收用：DOUYIXIA_STARTLIVE=1 + DOUYIXIA_AUTOLIVEROOM=1 直接进房，省去手点。
            if ProcessInfo.processInfo.environment["DOUYIXIA_AUTOLIVEROOM"] == "1" {
                Task { @MainActor in
                    var waited = 0
                    while live.rooms.isEmpty, waited < 24 {
                        try? await ddSleep(milliseconds: Double(500))
                        waited += 1
                    }
                    try? await ddSleep(milliseconds: Double(800))
                    if !live.entered, !live.rooms.isEmpty { live.enterRoom() }
                }
            }
            #endif
            if tab == .live { return }   // 起手就是直播页（调试）时别把推荐流的播放器都拉起来
            if DYOfflineDownloads.shared.isOffline {
                await updateOfflineFeed(true)
                if feed.offlinePlayback { return }
            }
            // 秒开：先播上次缓存好、还没看过的；连接抖音 / 拉推荐在后台接着往后补（两套界面共用 DYFeedModel.restoreForLaunch）
            let handedOff = handoffID.map { id in feed.items.contains { $0.id == id } } ?? false
            if handedOff, let id = handoffID {
                // 从另一套界面切过来（init 里已接手进度）：列表原样沿用，不重排、不重新拉推荐
                DYLiveModel.log("DDHANDOFF id=\(id.suffix(6)) at=\(String(format: "%.1f", resume[id] ?? 0)) n=\(feed.items.count)")
                currentID = id
                scrollID = id
            } else {
                if let restored = feed.restoreForLaunch() {
                    resume = restored.positions
                    currentID = restored.currentID
                    scrollID = currentID
                }
                // 恢复的会话里「当前条之后」是上次的排法：按现在的方向 / 比例重排（当前这条不动）
                if currentIndex != nil { feed.remix(after: currentIndex, keepAll: true) }
                // 冷启动先把缓存里的当前条挂上播放器，联网拉推荐放后台。
                // 原来 await loadMore 会堵住 focusCurrent：接口没回来连缓存视频都不起播。
                if currentID == nil { currentID = feed.items.first?.id }
                focusCurrent()
                Task { @MainActor in
                    // 首屏第一条能播就起播，不等凑满一批；其余在后台接着补
                    await feed.loadMore(bridge, onFirstPlayable: {
                        if currentID == nil {
                            currentID = feed.items.first?.id
                            scrollID = currentID
                            focusCurrent()
                        }
                    })
                    if currentID == nil { currentID = feed.items.first?.id }
                }
            }
            #if DEBUG
            // 用真实作品详情复验元数据显示，不造预览数据、不做账号互动。
            if !handedOff, let id = ProcessInfo.processInfo.environment["DOUYIXIA_VIDEO_ID"],
               let item = try? await bridge.awemeDetail(id) {
                // 跟推荐流一样走边下边播（不登记的话播放页退成在线直连，复现不了快进卡）
                if let u = item.play.flatMap(URL.init(string:)) { DYStreamStore.shared.register(item, remote: u) }
                feed.items = [item]; currentID = item.id; scrollID = item.id
                focusCurrent()
            }
            let env0 = ProcessInfo.processInfo.environment
            if let d = env0["DOUYIXIA_LIVEDELAY"], let sec = Double(d) {
                DispatchQueue.main.asyncAfter(deadline: .now() + sec) { tab = .live }
            }
            let env = ProcessInfo.processInfo.environment
            if let o = env["DOUYIXIA_OPEN"] {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                switch o {
                case "search": openSearch()
                case "mine": showMine = true
                case "follow": tab = .follow
                case "author": authorTarget = current?.author
                case "comments": showComments = true
                case "messages": showMessages = true
                case "login": web = DYWebTarget(url: URL(string: "https://www.douyin.com/?recommend=1")!)
                case "qr": Task { await bridge.debugQRLogin() }
                case "export": Task { await bridge.debugExportCookies() }
                case "import": Task { await bridge.debugImportCookies() }
                default: break
                }
            }
            if env["WUWEI_DEBUG_DOUYIN_ADVANCE"] == "1" {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if feed.items.count > 1 { withAnimation { currentID = feed.items[1].id } }
            }
            if env["WUWEI_DEBUG_DOUYIN_LIVE"] == "1" { tab = .live }
            if env["WUWEI_DEBUG_DOUYIN_COMMENTS"] == "1" {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                showComments = true
            }
            #endif
        }
        .task(id: currentID) {
            // 旧会话没有新增字段：只补当前作品元数据，不换播放地址、不丢进度。
            guard !feed.offlinePlayback, let id = currentID, feed.items.contains(where: { $0.id == id && $0.publishedAt == nil }) else { return }
            // 落定闸门：停稳 1 秒才补详情，快滑时不跟起播抢资源（task 随 currentID 变化自动取消）
            try? await ddSleep(seconds: Double(1))
            guard !Task.isCancelled, currentID == id,
                  let detail = try? await bridge.awemeDetail(id), !Task.isCancelled,
                  let index = feed.items.firstIndex(where: { $0.id == id }) else { return }
            var updated = feed.items[index]
            updated.publishedAt = detail.publishedAt
            updated.aiDeclaration = detail.aiDeclaration
            feed.items[index] = updated   // 一次赋值只发一次 @Published
            saveSession()
        }
        .ddOnChange(of: currentID) { old, new in
            // ⚠️ 宽屏（Duo 内屏）首次布局时 ScrollView 会把 scrollPosition 回写成 nil → 没有「当前条」→ 全部不播、上滑也不认。
            // 列表非空时把 nil 顶回上一个；刷新 / 重载会先清空列表再置 nil，不受影响。
            if new == nil, let old, feed.items.contains(where: { $0.id == old }) { currentID = old; return }
            // 2A 提前起播时收尾动画还没停：等它停了再同步滚动位置，免得和收尾动画抢位置
            let wait = DYPagingDelegate.settleEndsAt - CACurrentMediaTime()
            if wait > 0 {
                Task { @MainActor in
                    let delayNs: UInt64 = UInt64((wait + 0.02) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: delayNs)
                    if currentID == new { scrollID = new }
                }
            } else { scrollID = new }
            // 滑动起播那一帧的主线程耗时：超 16ms 就是肉眼可见的顿挫，分段记下来定位
            let t0 = CACurrentMediaTime()
            focusCurrent()
            let t1 = CACurrentMediaTime()
            // 第十一轮：存档挪到滑动动画落定后，不占上滑退出/换条那一帧（读的是最新 currentID）
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { saveSession() }
            let t2 = CACurrentMediaTime()
            reportWatch(old: old, new: new)
            let t3 = CACurrentMediaTime()
            if t3 - t0 > 0.016 {
                DYLiveModel.log("DDSWIPECOST focus=\(Int((t1-t0)*1000))ms save=\(Int((t2-t1)*1000))ms watch=\(Int((t3-t2)*1000))ms n=\(feed.items.count)")
            }
        }
        // 开 App 时推荐没拉到（签名还没好 / 网络抖一下）：签名一就绪立刻补拉，之后每 2 秒检查一次（补拉本身 3 秒节流）
        .onReceive(bridge.$signReady) { ok in if ok { refillIfStuck(reason: "sign") } }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in refillIfStuck(reason: "timer") }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveSession()
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in
            let threads = DYThreadGuard.sample()
            let vlc = VLCPlayerCensus.snapshot
            DYLiveModel.log(String(format: "DDMEM 常驻=%.0fMB 缓存条数=%d 暖机=%d 发热=%d 电量模式=%d 线程=%d vlc建=%d vlc释放中=%d", DYMemoryProbe.footprintMB, DYVideoCache.limit, DYPreloader.ahead,
                                   ProcessInfo.processInfo.thermalState.rawValue, ProcessInfo.processInfo.isLowPowerModeEnabled ? 1 : 0,
                                   threads, vlc.created, vlc.releasing))
            // 保险：线程过多时收掉预热（预热播放器 + 直播预热），只留正在看的这条，免得一路堆到卡死
            if DYThreadGuard.pressured {
                DYLiveModel.log("DDTHREADGUARD threads=\(threads) ≥ \(DYThreadGuard.limit)：收掉预热")
                preloader.clear()
                DYFeedLiveWarm.shared.release(reason: "threads")
            }
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            if DDPlayback.shared.appIsActive { saveSession() }
        }
        .ddOnChange(of: feed.items.map(\.id)) { _, _ in feedGrew() }
        .ddOnChange(of: feed.landscapeWhenWide) { _, _ in remixUpcoming() }
        .ddOnChange(of: feed.portraitMix) { _, _ in remixUpcoming() }
        .onReceive(DYOfflineDownloads.shared.$isOffline.removeDuplicates()) { offline in
            Task { await updateOfflineFeed(offline) }
        }
        .onReceive(DYOfflineDownloads.shared.$reachabilityTick) { _ in
            Task { await recoverStuckEmptyFeed() }
        }
        .onReceive(DYOfflineDownloads.shared.$storageRevision) { _ in
            Task { await refreshOfflineQueueIfNeeded() }
        }
        .modifier(DYOfflineAutomaticDownload(ready: initialized && !feed.items.isEmpty && !feed.offlinePlayback) { try await offlineCandidates($0) })
        .task(id: blockedHashtags + (feedLiveOn ? "|live" : "|nolive") + (feedAdsOn ? "|ad" : "|noad")) { await applyHashtagFilter() }
        .onDisappear {
            // 退出动画已结束才走到这；直播/预热拆解再延后一拍，不和主页首帧抢主线程
            let liveModel = live, preloaderRef = preloader
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                liveModel.stop()
                preloaderRef.clear()
            }
            DDPlayback.shared.endSettingsCover(settingsCoverID)
            // 呈现者被拆掉时 onDismiss 可能不再来：自己那两层遮罩在这里兜底放掉（幂等）
            DDPlayback.shared.endCover(messagesCoverID)
            DDPlayback.shared.endCover(mineCoverID)
        }
    }

    /// 登录页 / 网页关掉后：重开签名页重新读登录态，再刷推荐，推荐流跟着账号走
    private func reloadAfterLogin() {
        DYLikeSyncCenter.shared.reset(reason: "reloadAfterLogin")
        live.reset()
        reloadRecommendationsAfterLogin()
        if tab == .live { Task { await live.load(bridge, reset: true) } }
    }

    var body: some View {
        loadedFeed
        .dyTwoFingerSwipe(enabled: twoFingerEnabled) { handleTwoFinger($0) }
        .modifier(DYSearchPresentation(bridge: bridge, session: $searchSession, isSplit: $searchIsSplit,
                                      onOpen: { showComments = false }))
        .environment(\.dyOpenLiveRoom, { room in
            DYSearchSession.transition { searchSession = nil }
            enterFeedLive(room)
        })
        .ddOnChange(of: showComments) { _, shown in if shown { searchSession = nil } }
        // 关注页评论对象只在打开时赋值过：评论开着下滑切条时跟随当前条，别停在上一条
        .ddOnChange(of: followCurrentID) { _, id in
            guard tab == .follow, showComments, let id, followCommentItem?.id != id,
                  let item = followList.model(bridge).items.first(where: { $0.id == id }) else { return }
            followCommentItem = item
        }
        .environment(\.dyOpenCommentAuthor, { a in showComments = false; authorTarget = a })
        .environment(\.dyOpenSettings, { showSettings = true })
        // 点开设置同一帧就暂停底层视频/弹幕，别等 sheet 内容 onAppear 才停（动画期间抢 GPU/主线程）
        .ddOnChange(of: showSettings) { _, open in
            if open { DDPlayback.shared.beginSettingsCover(settingsCoverID) }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            DDPlayback.shared.endSettingsCover(settingsCoverID)
            if feed.offlinePlayback { Task { await updateOfflineFeed(true, refresh: true) } }
        }) {
            DYSettingsScreen(onCacheCleared: { focusCurrent() },
                             offlineCandidateSource: { try await offlineCandidates($0) },
                             offlineInteractionBridge: bridge)
                .onAppear { DDPlayback.shared.beginSettingsCover(settingsCoverID) }
        }
        .fullScreenCover(item: $web, onDismiss: {
            // 人还在直播间里（点礼物去官网）时只关网页：重置直播会把人甩出直播间
            if tab == .live, live.entered { return }
            // 网页里可能登录 / 过了验证：重开签名页，先重新读登录态，再刷推荐
            reloadAfterLogin()
        }) { t in
            DouyinWebScreen(start: t.url)
        }
        .sheet(isPresented: $showAppLogin, onDismiss: { reloadAfterLogin() }) { DYAppLoginScreen() }
        .fullScreenCover(isPresented: $showMessages, onDismiss: { DDPlayback.shared.endCover(messagesCoverID); messagesStartOnMine = false }) {
            // 信息 + 我的融合：点右侧栏「我的」在信息页里原地切换，返回键回到信息（不再跳到另一个全屏页）
            DYMessagesScreen(bridge: bridge, onClose: { showMessages = false },
                             mineContent: AnyView(DYMineScreen(bridge: bridge,
                                 onLogin: { reloadAfterLogin() },
                                 onAuthor: { a in showMessages = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { authorTarget = a.author } },
                                 embedded: true)),
                             startsOnMine: messagesStartOnMine,
                             onWeb: { u in
                showMessages = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { web = DYWebTarget(url: u) }
            })
            // 停声由 ddOnChange(showMessages) 一处加 cover、onDismiss 一处放：
            // 以前 onAppear 又加一次，每开一次净泄漏 +1，首页再也恢复不了
        }
        .task { await pollNoticeUnread() }
        .task {
            #if DEBUG
            // 模拟器无触摸输入：DOUYIXIA_MSGTEST=1 → 起播后自动打开消息页
            if ProcessInfo.processInfo.environment["DOUYIXIA_MSGTEST"] == "1" {
                try? await ddSleep(seconds: Double(8))
                showMessages = true
                DYLiveModel.log("DDMSGTEST auto-open messages")
            }
            #endif
        }
        .task {
            // 只预取一页直播元数据，不拉流、不进房；用户点直播时不必再从零等列表。
            guard tab != .live else { return }
            // 第十二轮：直播预取推迟到进入动画/首帧播放稳定之后，不与进入抢主线程与网络
            do { try await ddSleep(seconds: Double(5)) } catch { return }
            guard live.rooms.isEmpty, !Task.isCancelled else { return }
            await live.load(bridge, reset: true)
        }
        .ddOnChange(of: showMessages) { _, open in
            if open {
                DYMessageOpenProbe.tapped()
                DDPlayback.shared.beginCover(messagesCoverID)   // 立即停声，不等视频页退场
                Task { @MainActor in
                    try? await ddSleep(milliseconds: Double(350))   // 弹出动画走完再让视频页退场
                    if showMessages { messagesCovering = true }
                }
            } else {
                messagesCovering = false
                Task { await refreshNoticeUnread() }
            }
        }
        .modifier(DYDMBannerModifier(messagesVisible: showMessages, openMessages: { showMessages = true }))
        // 启动查新版本 / 刚升级完显示一次本次更新内容
        .modifier(DDReleaseNotesModifier())
        .onReceive(DYLikeSyncCenter.shared.$lastChange) { feed.applyExternalLikeChange($0) }
        // 首页布局（YouTube/B站）的底栏「订阅/动态/直播」等跳到沉浸页对应频道
        .onReceive(NotificationCenter.default.publisher(for: DDHomeLayout.channelNotification)) { note in
            let itemID = note.userInfo?["itemID"] as? String
            switch note.userInfo?["channel"] as? String {
            case "follow":
                selectTab(.follow)
                // 整条交接（洋洋 2026-12-22 关注串视频）：沉浸页关注流与主页
                // 是两份数据，只传 id 查不到会静默落到第一条；缺失就把点开
                // 的这一条插到流首，点哪条播哪条。
                if let pending = DDHomeLayout.pendingFollowItem, pending.id == itemID {
                    DDHomeLayout.pendingFollowItem = nil
                    let m = followList.model(bridge)
                    if !m.items.contains(where: { $0.id == pending.id }) {
                        m.items.insert(pending, at: 0)
                    }
                }
                if let itemID { followCurrentID = itemID }
            case "live":
                selectTab(.live)
                // 主页点开直播间：整间交接直接进这一间（只传 id 时沉浸页在自己那份
                // 列表里查不到深处房间，静默落到第一间，串房）。
                // 交接房间与 itemID 对不上才退回按 id 查，绝不静默进别人的间。
                if let pending = DDHomeLayout.pendingLiveRoom, pending.id == itemID {
                    DDHomeLayout.pendingLiveRoom = nil
                    live.open(pending)
                } else if let itemID, let room = live.rooms.first(where: { $0.id == itemID }) {
                    live.open(room)
                }
            default:
                selectTab(.recommend)
                if let itemID, feed.items.contains(where: { $0.id == itemID }) {
                    currentID = itemID; scrollID = itemID
                }
            }
        }
    }

    @ViewBuilder
    private var layoutRoot: some View {
        GeometryReader { geo in
            let wide = DYFeedOrientation.playAreaIsWide(geo)
            let panelW = sidePanelWidth(geo)
            // 右侧有评论栏时前摄落在评论栏上，顶栏不用再躲（默认模式的顶栏用）
            let nudge = panelW > 0 ? 0 : DYDuoMetrics.topBarLeftShift(geo)
            let barW: CGFloat? = panelW > 0 ? geo.size.width - panelW : nil
            flatArrangement(geo)
                .onAppear { topNudge = nudge; topBarWidth = barW }
                .ddOnChange(of: nudge) { _, n in topNudge = n }
                .ddOnChange(of: barW) { _, v in withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { topBarWidth = v } }
                .onAppear { feed.screenWide = wide }
                .ddOnChange(of: wide) { _, w in
                    // 转屏过程中尺寸会抖几下，稳定 0.4 秒再重排
                    let token = UUID(); wideToken = token
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        guard wideToken == token, feed.screenWide != w else { return }
                        feed.screenWide = w
                        remixUpcoming()
                    }
                }
        }
    }

    /// 一套布局通吃所有状态，且**不换容器**（换容器会重建播放器 → 黑屏 / 重播）：
    /// - 平放/外屏：视频铺满；够宽时评论从右侧滑出（视频缩窄），窄屏走底部 sheet
    /// - 半折叠：视频自动缩到一多半，另一半常驻评论（宽>高→左右分；高>宽→上下分）
    /// 右侧评论栏宽度（没有右侧栏 = 0）；布局和顶栏共用同一算法
    private var commentItem: DYAweme? { tab == .follow ? followCommentItem : (current?.live == nil ? current : nil) }

    private var horizontalCommentStatus: Bool {
        (bookFoldComments || (duoLandscapeWindow && showComments))
            && !showSearch && authorTarget == nil && tab != .live && commentItem != nil
    }
    private var hidesCommentStatus: Bool {
        (hingeClosed || stacksLandscapeComments) && showComments && !showSearch
            && authorTarget == nil && tab != .live && commentItem != nil
    }
    /// 评论打开 → 顶栏、右侧栏、模块圆钮、视频上的按钮全部收起，评论在最顶层
    /// 评论打开或半折常驻 → 菜单和视频上的按钮全部收起，评论在最顶层（与经典 hidesVideoChrome 同口径）
    private var commentsOpen: Bool {
        !showSearch && tab != .live && commentItem != nil && (showComments || residentComments)
    }

    private func sidePanelWidth(_ geo: GeometryProxy) -> CGFloat {
        let resident = DYCommentPaneMetrics(geo, isPresented: false, allowsResident: !showSearch && tab != .live)
        return resident.showsPane && resident.sideBySide ? geo.size.width - resident.videoSize.width : 0
    }

    private func flatArrangement(_ geo: GeometryProxy) -> some View {
        // 评论排布四种界面同一份：DYCommentStage（搬自经典）
        DYCommentStage(geo: geo, bridge: bridge, aweme: commentItem, showComments: $showComments,
                       showSearch: showSearch, isLive: tab == .live,
                       stacksLandscapeComments: stacksLandscapeComments,
                       hidesCommentStatus: hidesCommentStatus, horizontalCommentStatus: horizontalCommentStatus,
                       onPage: tab == .recommend ? { pageBy($0) } : nil,
                       onLiveTap: tab == .recommend ? current?.live.map { l in { enterFeedLive(l.room) } } : nil,
                       feed: { feedArea },
                       onLayout: { resident, bookFold in
                           residentComments = resident
                           bookFoldComments = bookFold
                       })
    }

    /// 点页签只切页，不再顺手刷新（点顶部会误触成「刷新视频」）。
    /// 要换一批推荐走「更多 → 刷新推荐」。
    // MARK: 双指滑动（上：作者主页；下：收起主页 / 沉浸；左右：切分类）

    /// 搜索 / 设置 / 消息 / 我的 / 登录 / 网页 / 进了直播间 盖在首页上时不接双指
    private var twoFingerEnabled: Bool {
        !showSearch && !showSettings && !showMine && !showMessages && !showAppLogin && web == nil
            && !hashtagFilterPresented && !(tab == .live && live.entered)
    }

    private func handleTwoFinger(_ dir: DYTwoFingerSwipe.Direction) {
        let act = DYTwoFingerSwipe.action(dir, authorOpen: authorTarget != nil, current: tab, order: DYTab.allCases,
                                       choice: DYTwoFingerSwipe.choice(for: dir))
        DYLiveModel.log("DDTWO dir=\(dir) tab=\(tab) act=\(act) screen=upstream")
        switch act {
        case .openAuthor:
            guard tab != .live, let a = (tab == .recommend ? current?.author : DYTwoFingerCurrentVideo.author) else { return }
            showComments = false
            authorTarget = a
        case .closeAuthor:
            authorTarget = nil
        case .toggleImmersive:
            guard tab != .live else { return }
            withAnimation(.easeOut(duration: 0.2)) { immersiveState.on.toggle() }
        case .toggleComments:
            guard tab != .live else { return }
            if !showComments, tab == .follow { followCommentItem = DYTwoFingerCurrentVideo.video }
            guard commentItem != nil else { return }
            authorTarget = nil
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showComments.toggle() }
        case .switchTab(let t):
            showComments = false
            tapChannel(t, switchTab: selectTab)
        case .none: break
        }
    }

    private func selectTab(_ target: DYTab) {
        DYLiveModel.log("DDTAB select target=\(target) from=\(tab) screen=upstream")
        guard tab != target else { return }
        tab = target
    }

    @ViewBuilder
    private var feedArea: some View {
        ZStack(alignment: .top) {
            if tab == .live {
                DYLiveFeed(bridge: bridge, model: live, onWeb: { u in web = DYWebTarget(url: u) }, active: web == nil && !overlayOpen,
                           topChrome: topChrome, screenInsets: insets,
                           // 直播分类还没进房时右滑回推荐。
                           onChannelDragEnd: { dx, _, _, _ in
                               guard !live.entered, dx > 70 else { return }
                               DYLiveModel.log("DDLIVE swipe-back dx=\(Int(dx))")
                               selectTab(.recommend)
                           },
                           onExitRoom: onExitLiveRoom ?? onBackHome)
            } else if tab == .follow {
                DYFollowFeed(bridge: bridge, insets: insets, active: tab == .follow && web == nil && !overlayOpen,
                             sharedPreloader: preloader,
                             onAuthor: { a in authorTarget = a.author },
                             onLogin: { showAppLogin = true },
                             onToast: { showToast($0) }, onComments: { item in
                                 followCommentItem = item; showComments = true
                             },
                             retainedList: followList,
                             preservedSelection: $followCurrentID)
            } else {
                recommendArea
            }
            if let t = feed.toast {
                Text(t).font(.footnote.weight(.medium)).foregroundStyle(DDPalette.textPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .ddSystemGlassStatic(in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .center)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("douyin.toast")
            }
            #if DEBUG
            // UI 测试锚点：当前视频 id / 当前锁定倍速
            Text(currentID ?? "-").font(.caption2).opacity(0.01)
                .accessibilityIdentifier("douyin.currentID")
                .allowsHitTesting(false)
            Text(String(format: "%g", playbackRate)).font(.caption2).opacity(0.01)
                .accessibilityIdentifier("douyin.rate")
                .allowsHitTesting(false)
            DYRefreshProbeAnchor()
            #endif
        }
        // 顶栏要压在系统状态栏那一行，所以整块忽略顶部安全区；
        // 外屏左右有侧边控制区，安全区会把顶栏整行往左挤，所以水平方向也忽略（视频本来就铺满）
        .ignoresSafeArea(edges: [.top, .horizontal])
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { insets = geo.safeAreaInsets
                    }
                    .ddOnChange(of: geo.safeAreaInsets) { _, v in insets = v }
            }
        }
        .ddOnChange(of: tab) { _, t in
            // 关注流复用同一个预热池，切过去不清；只有进直播才收掉短视频播放器。
            if t == .follow { immersiveState.on = false }
            if t == .recommend { focusCurrent() } else if t == .live { preloader.clear() }
            if t != .live {
                live.stop()
                // 从横屏直播间直接切走也要回竖屏，别把直播间的方向锁带到推荐页。
                if DYLiveOrientation.shared.landscape { DYLiveOrientation.shared.exit() }
            }
        }
        .ddOnChange(of: live.entered) { _, entered in
            guard !entered, liveFromFeed else { return }
            liveFromFeed = false
            DYLiveModel.log("DDFEEDLIVE back to recommend")
            if tab == .live { selectTab(.recommend) }
        }
        .ddOnChange(of: tab) { _, t in if t != .live { liveFromFeed = false } }
        // 沉浸模式同时藏时间 / 信号（根视图按 DDStatusBarPolicy 藏）
        .ddOnChange(of: statusBarHidden, initial: true) { _, on in DDStatusBarPolicy.shared.immersive = on }
        .onDisappear { DDStatusBarPolicy.shared.immersive = false }
        .fullScreenCover(isPresented: $showMine, onDismiss: { DDPlayback.shared.endCover(mineCoverID) }) {
            DYMineScreen(bridge: bridge,
                         onLogin: { reloadAfterLogin() },
                         onAuthor: { a in authorTarget = a.author })
                .onAppear { DDPlayback.shared.beginCover(mineCoverID) }
        }
        .sheet(item: $authorTarget) { a in
            DDNavStack {
                DYAuthorScreen(bridge: bridge, author: a, onWeb: { u in web = DYWebTarget(url: u) })
            }
                .ddPresentationDetents([.medium, .large])
                .ddPresentationBackground(Color.ddBackground)
        }

    }

    /// 第十四轮追加：顶栏除左上角界面模式按钮不动，其他全部去掉（推荐/直播文字去掉）；
    /// 主页默认为推荐，朋友（关注）与直播由搜索扇形直达。
    private var topBar: some View {
        // 布局按钮已下放底栏胶囊（我的后面）；左上角只留沉浸页返回
        Group {
            if let onBackHome {
                Button { onBackHome() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DDPalette.onMedia)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .ddSystemGlassStatic(in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回首页")
                .accessibilityIdentifier("douyin.layout.backHome")
            }
        }
        .padding(.leading, DDBackButtonMetrics.leading)
        .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
        .themeShadow(.mediaLabel)
        .padding(.trailing, topNudge)
        // 紧凑宽净偏移：顶栏下沉 -80 + 此处 78 + 54 行内居中 5 = 安全区 + 3（消息页基准）
        .padding(.top, hSize == .regular ? 23 : 78)
    }

    @ViewBuilder
    private var recommendArea: some View {
        ZStack(alignment: .topLeading) {
            if feed.items.isEmpty {
                VStack(spacing: WuWeiDesign.Spacing.md) {
                    if let e = feed.error {
                        Text(e).font(.footnote).multilineTextAlignment(.center)
                            .foregroundStyle(DDPalette.textSecondary)
                        HStack {
                            Button("重试") { Task { await retryEmptyRecommendations() } }
                                .ddGlassButton()
                            Button("打开网页版") { web = DYWebTarget(url: DouyinWeb.home) }
                                .ddGlassButton()
                        }
                        DYHashtagFilterButton(tags: []).ddGlassButton()
                    } else {
                        ProgressView().tint(DDPalette.textPrimary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 四种界面共用同一个分页器（含「更快」收尾），见 DYFeedPager.swift
                DYFeedPager(items: feed.items, currentID: $currentID, scrollID: $scrollID,
                            userScrolling: $userScrolling, scrollEndTask: $scrollEndTask) { item, isCurrentItem in
                    if let live = item.live {
                        DYFeedLivePage(item: item, live: live,
                                       isCurrent: isCurrentItem && web == nil && tab == .recommend && !overlayOpen && !showSettings,
                                       insets: insets, onEnter: { enterFeedLive($0) },
                                       onEnded: { dropEndedLive(item.id) })
                    } else {
                        page(for: item, isCurrentItem: isCurrentItem)
                    }
                }
            }
        }
    }

    /// 推荐里刷到的直播 → 切到「直播」频道并直接进这一间（直播间页带弹幕、商品）
    private func enterFeedLive(_ room: DYLiveRoom) {
        liveFromFeed = true
        selectTab(.live)
        live.open(room)
    }

    /// 单页构造拆成独立函数：参数太多，写在 ForEach 里会让类型检查超时。
    private func page(for item: DYAweme, isCurrentItem: Bool) -> some View {
        let extras = AnyView(moreExtrasMenu(item))
        let active = isCurrentItem && web == nil && tab == .recommend && !overlayOpen && !showSettings
        return DYVideoPage(item: item,
                           isCurrent: active,
                           insets: insets,
                           resume: resume[item.id],
                           liked: feed.liked.contains(item.id),
                           collected: feed.collected.contains(item.id),
                           onLike: { toggleLike(item.id, force: nil) },
                           onCollect: { toggleCollect(item.id) },
                           onDoubleTap: { toggleLike(item.id, force: true) },
                           onComments: { showComments.toggle() }, // 面板是 fullScreenCover 自带转场，外层再 withAnimation 会双重驱动
                           onSearch: { openSearch() },
                           onAuthor: { authorTarget = item.author },
                           onSavePosition: { resume[item.id] = $0; saveSession() },
                           preloader: preloader,
                           bridge: bridge,
                           onToast: { showToast($0) },
                           onDislike: { dislike(item.id) },
                           moreExtras: extras,
                           onEnded: { playNext(after: item.id) },
                           // 双击视频顶部 = 刷新拉新一批（走已选推荐的刷新路：正在刷新提示/失败保留当前/成功换新批）
                           onDoubleTapTop: active ? { tapChannel(.recommend, switchTab: selectTab) } : nil)
            .equatable()
            .environment(\.dyOfflineVideoPlayback, offlinePlaybackContext(for: item))
            .environment(\.dyPiPChain, DYPiPChain.Hooks(next: { await pipNext(after: $0) }, settle: { pipSettle($0, $1) }))
    }

    /// 「更多」最后一节：设置（点进完整设置页）。刷新推荐 / 弹幕 / 界面都在设置页里。
    @ViewBuilder
    private func moreExtrasMenu(_ item: DYAweme) -> some View {
        Section { DYSettingsButton() }
    }

}

struct DYWebTarget: Identifiable { let id = UUID(); let url: URL }

/// 顶栏贴物理屏最上沿：整层忽略顶部和左右安全区。
struct DDClassicTopInset: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active { content.ignoresSafeArea(edges: [.top, .horizontal]) } else { content }
    }
}

/// 播放页排版只剩 猫抖双包自己的底部横胶囊（首页/消息/我的）：
/// 旧的默认/简洁/极简/概念等界面模式已全部下线，存过的旧值启动时自动切回。
enum DDChromeMode: String, CaseIterable, Identifiable {
    case duoClassic
    static let key = "douyin_chrome_mode_v1"
    /// 新装默认就是底部横胶囊，不再被上游的「新默认」迁移切走
    ///（1.2.5 真机事故：新 bundle ID 全新容器触发强制迁移）。
    static let defaultMode: DDChromeMode = .duoClassic
    var id: String { rawValue }

    /// 存的是任何旧模式值（或无法识别的值）：启动时切回底部横胶囊，并提示一次。
    /// 没存过（新装）或已经是 duoClassic 时不动，也不提示。
    static func migrateRetiredModes(_ defaults: UserDefaults = .standard) {
        guard let stored = defaults.string(forKey: key), stored != defaultMode.rawValue else { return }
        defaults.set(defaultMode.rawValue, forKey: key)
        defaults.set(true, forKey: DDNewDefaults.noticeKey)
    }
}

/// 上游曾有一段「新默认」迁移：首次启动强制把界面切成竖胶囊 + 封面模糊黑边。
/// 猫抖双包不用那套排版，强制迁移已删；旧模式下线后，
/// DDChromeMode.migrateRetiredModes 统一把存过的旧值切回底部横胶囊并置提示标记，
/// 这里只保留一次性修复标记和首页提示。封面模糊黑边默认开（DYLetterboxFill.defaultOn），
/// 不再强制改用户设置。
enum DDNewDefaults {
    static let noticeKey = DDBrand.key("defaults_2_4_0_notice")
    static let repairKey = DDBrand.key("chrome_repair_v1_applied")
    static let notice = "已切回底部横胶囊排版"

    static func apply(_ d: UserDefaults = .standard) {
        guard !d.bool(forKey: repairKey) else { return }
        d.set(true, forKey: repairKey)
    }

    /// 首页出来后提示一次（晚一点，免得跟「已静音播放」挤在一起）
    @MainActor static func announce(_ feed: DYFeedModel) {
        let d = UserDefaults.standard
        guard d.bool(forKey: noticeKey) else { return }
        d.removeObject(forKey: noticeKey)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { feed.showToast(notice) }
    }
}

enum DYTab: CaseIterable { case follow, recommend, live
    var symbol: String {
        switch self {
        case .follow: "heart.fill"
        case .recommend: "play.rectangle"
        case .live: "dot.radiowaves.left.and.right"
        }
    }

    var title: String {
        switch self {
        case .follow: "关注"
        case .recommend: "推荐"
        case .live: "直播"
        }
    }
}

// MARK: - classic-channel-navigation

/// 关注流回来时按作品 ID 恢复，ID 不在当前列表里才落到第一条。
enum DYFollowFeedSelection {
    static func restored(preserved: String?, ids: [String]) -> String? {
        if let preserved, ids.contains(preserved) { return preserved }
        return ids.first
    }
}

/// 经典频道横向拖动。fraction 相对当前页宽度：负值是顺序中的下一频道，正值是上一频道。
struct DYClassicChannelDrag: Equatable {
    var fraction: CGFloat
    var neighbor: DYTab?
    var authorEdge: Bool

    /// 只给经典模式用。枚举本身仍是关注、推荐、直播，避免改到简洁和极简。
    static let order: [DYTab] = [.follow, .live, .recommend]

    static func update(tab: DYTab, translation: CGFloat, width: CGFloat, order: [DYTab] = DYClassicChannelDrag.order) -> DYClassicChannelDrag {
        let width = max(width, 1)
        let raw = translation / width
        let neighbor = Self.neighbor(of: tab, toward: raw, order: order)
        let authorEdge = neighbor == nil && tab == order.last && raw < 0
        let fraction = neighbor == nil ? raw * 0.2 : min(1, max(-1, raw))
        return DYClassicChannelDrag(fraction: fraction, neighbor: neighbor, authorEdge: authorEdge)
    }

    static func neighbor(of tab: DYTab, toward fraction: CGFloat, order: [DYTab] = DYClassicChannelDrag.order) -> DYTab? {
        guard let index = order.firstIndex(of: tab) else { return nil }
        if fraction < 0, index + 1 < order.count { return order[index + 1] }
        if fraction > 0, index > 0 { return order[index - 1] }
        return nil
    }

    /// 松手切页要拖动的最远距离（pt）。手指要滑多远是手的尺度，不该跟着屏幕变宽：
    /// 以前按半屏算，折叠屏外屏（约 466pt 宽）要 233pt，展开内屏（约 950pt 宽）就要 475pt，翻了一倍。
    /// 220pt ≈ 外屏 / Pro Max 竖屏的半屏，窄屏仍按半屏。
    static let maxCommitDistance: CGFloat = 220

    /// 位移或预测落点过半屏（宽屏上限 maxCommitDistance）才切页。预测落点用来接快速轻扫。
    static func commits(translation: CGFloat, predicted: CGFloat, width: CGFloat) -> Bool {
        let threshold = min(max(width, 1) * 0.5, maxCommitDistance)
        return abs(translation) >= threshold || abs(predicted) >= threshold
    }

    /// 推荐页右缘的左滑达到切页距离（同 commits）才打开作者。没达到或被取消时保持原页。
    static func opensAuthor(authorEdge: Bool, translation: CGFloat, predicted: CGFloat, width: CGFloat, cancelled: Bool) -> Bool {
        !cancelled && authorEdge && translation < 0 && commits(translation: translation, predicted: predicted, width: width)
    }
}

// MARK: - classic-channel-navigation-end

// MARK: - 单页

/// 等值隔离：分页器预挂相邻页，换条/开评论/列表追加时父级整树重算，
/// 未变的相邻页（同一条、非当前、点赞收藏没变）跳过 body——以前每滑一条
/// 3~5 个播放页全重算一轮，是上下滑顿挫与评论展开卡的共同来源。
/// 闭包与 moreExtras 不参与比较（同页回调语义不变）；环境变化仍会正常刷新。
struct DYVideoPage: View, Equatable {
    static func == (a: DYVideoPage, b: DYVideoPage) -> Bool {
        a.item == b.item && a.isCurrent == b.isCurrent && a.liked == b.liked
            && a.collected == b.collected && a.resume == b.resume && a.insets == b.insets
            && (a.bridge == nil) == (b.bridge == nil)
            && (a.onChannelDrag == nil) == (b.onChannelDrag == nil)
            && (a.onShowFollowing == nil) == (b.onShowFollowing == nil)
            && (a.onNavigateLeft == nil) == (b.onNavigateLeft == nil)
            && (a.onDislike == nil) == (b.onDislike == nil)
            && (a.onSearch == nil) == (b.onSearch == nil)
            && (a.onBack == nil) == (b.onBack == nil)
    }
    @Environment(\.dyOpenSearch) private var environmentSearch
    @Environment(\.dySearchCoversVideo) private var searchCoversVideo
    @Environment(\.dyHashtagFilterPresented) private var filterPresented
    @Environment(\.dyStandaloneBack) private var standaloneBack
    let onSearch: (() -> Void)?
    var moreExtras: AnyView
    var onBack: (() -> Void)?
    let item: DYAweme
    let isCurrent: Bool
    let insets: EdgeInsets
    let resume: Double?
    let liked: Bool
    let collected: Bool
    let onLike: () -> Void
    let onCollect: () -> Void
    let onDoubleTap: () -> Void
    /// 双击视频顶部刷新拉新一批（只有推荐流传；不传时顶部双击仍点赞）
    var onDoubleTapTop: (() -> Void)? = nil
    let onComments: () -> Void
    let onAuthor: () -> Void
    let onSavePosition: (Double) -> Void
    let preloader: DYPreloader
    let bridge: DouyinBridge?
    let onToast: ((String) -> Void)?
    /// 只有推荐流传：关注 / 搜索 / 我的 里不显示「不感兴趣」
    let onDislike: (() -> Void)?
    /// 播完切下一条（「自动连播」打开才生效）
    var onEnded: (() -> Void)? = nil
    var onShowFollowing: (() -> Void)? = nil
    var onNavigateLeft: (() -> Void)? = nil
    var onChannelDrag: ((CGFloat, CGFloat) -> Void)? = nil
    var onChannelDragEnd: ((CGFloat, CGFloat, CGFloat, Bool) -> Void)? = nil
    init(item: DYAweme, isCurrent: Bool, insets: EdgeInsets, resume: Double?, liked: Bool, collected: Bool,
         onLike: @escaping () -> Void, onCollect: @escaping () -> Void, onDoubleTap: @escaping () -> Void,
         onComments: @escaping () -> Void, onSearch: (() -> Void)? = nil, onAuthor: @escaping () -> Void, onSavePosition: @escaping (Double) -> Void,
         preloader: DYPreloader, bridge: DouyinBridge? = nil, onToast: ((String) -> Void)? = nil,
         onDislike: (() -> Void)? = nil, moreExtras: AnyView = AnyView(EmptyView()),
         onEnded: (() -> Void)? = nil, onDoubleTapTop: (() -> Void)? = nil,
         onShowFollowing: (() -> Void)? = nil, onNavigateLeft: (() -> Void)? = nil, onBack: (() -> Void)? = nil,
         onChannelDrag: ((CGFloat, CGFloat) -> Void)? = nil,
         onChannelDragEnd: ((CGFloat, CGFloat, CGFloat, Bool) -> Void)? = nil) {
        self.item = item; self.isCurrent = isCurrent; self.insets = insets; self.resume = resume
        self.liked = liked; self.collected = collected
        self.onLike = onLike; self.onCollect = onCollect; self.onDoubleTap = onDoubleTap
        self.onComments = onComments; self.onAuthor = onAuthor; self.onSavePosition = onSavePosition
        self.preloader = preloader; self.bridge = bridge; self.onToast = onToast
        self.onDislike = onDislike
        self.onEnded = onEnded
        self.onDoubleTapTop = onDoubleTapTop
        self.onShowFollowing = onShowFollowing
        self.onNavigateLeft = onNavigateLeft
        self.onSearch = onSearch; self.moreExtras = moreExtras; self.onBack = onBack
        self.onChannelDrag = onChannelDrag
        self.onChannelDragEnd = onChannelDragEnd
    }

    var body: some View {
        Group {
            if #available(iOS 27.1, *) {
                DYClassicVideoPage(item: item, isCurrent: isCurrent && !searchCoversVideo && !filterPresented, insets: insets, resume: resume,
                    liked: liked, collected: collected, onLike: onLike, onCollect: onCollect,
                    onDoubleTap: onDoubleTap, onComments: onComments, onSearch: onSearch ?? { environmentSearch?("") }, onAuthor: onAuthor,
                    onSavePosition: onSavePosition, preloader: preloader, bridge: bridge, onToast: onToast,
                    onDislike: onDislike, onEnded: onEnded, onShowFollowing: onShowFollowing, onNavigateLeft: onNavigateLeft,
                    onChannelDrag: onChannelDrag, onChannelDragEnd: onChannelDragEnd,
                    onDoubleTapTop: onDoubleTapTop)
            } else {
                DYUpstreamVideoPage(item: item, isCurrent: isCurrent && !searchCoversVideo && !filterPresented, insets: insets, resume: resume,
                    liked: liked, collected: collected, onLike: onLike, onCollect: onCollect,
                    onDoubleTap: onDoubleTap, onComments: onComments, onSearch: onSearch ?? { environmentSearch?("") }, onAuthor: onAuthor,
                    onSavePosition: onSavePosition, preloader: preloader, bridge: bridge, onToast: onToast,
                    onDislike: onDislike, moreExtras: moreExtras, onEnded: onEnded, onBack: onBack ?? standaloneBack,
                    onDoubleTapTop: onDoubleTapTop)
            }
        }
        .modifier(DYForwardFeedbackPresentation(bottomInset: insets.bottom, isCurrent: isCurrent))
        .onAppear {
            if isCurrent { DYTwoFingerCurrentVideo.author = item.author; DYTwoFingerCurrentVideo.video = item }
        }
        .ddOnChange(of: isCurrent) { _, on in
            if on { DYTwoFingerCurrentVideo.author = item.author; DYTwoFingerCurrentVideo.video = item }
            // 转发不再预加载分享网页：刷视频时不为每条作品白加载官网页，
            // 点发送时才现建网页加载当前作品（省流量/电量，也不跟起播抢资源）
        }
    }
}

/// 签名页 + 推荐流：挂在 DouyinFeedScreen 上，经典与默认/简洁/极简两套根视图共用。
/// 以前两套根视图各建一份，切换界面模式等于重新启动一次推荐流（换一批视频、进度丢失）。
/// 不带 @Published：外层不需要跟着推荐流的变化重算。
@MainActor
final class DYFeedShared: ObservableObject {
    let bridge = DouyinBridge()
    let feed = DYFeedModel()
    private var followSink: AnyCancellable?
    init() {
        // App 内关注/取关后，已加载推荐立刻清掉已关注作者，不等下次刷新
        followSink = bridge.$authorFollowStates.dropFirst().sink { [weak self] _ in
            self?.feed.purgeFollowedAuthors()
        }
    }
}

/// 主页常驻层冻结：被沉浸页盖住期间 Equatable 恒等，SwiftUI 跳过 body 重算；
/// 揭开（covered 变 false）时不等、正常重绘一次。
struct DDFrozenWhenCovered<Content: View>: View, Equatable {
    let covered: Bool
    @ViewBuilder let content: () -> Content
    static func == (a: Self, b: Self) -> Bool { a.covered && b.covered }
    var body: some View { content() }
}

/// 退出滑出：上滑方向位移 + 淡出（只动合成层，不触发布局/解码）
struct DDImmersiveExitModifier: ViewModifier {
    let exiting: Bool
    func body(content: Content) -> some View {
        content
            .offset(y: exiting ? 72 : 0)
            .opacity(exiting ? 0 : 1)
            .allowsHitTesting(!exiting)
    }
}

struct DouyinFeedScreen: View {
    @Environment(\.colorScheme) private var scheme
    /// 首页界面排列（设置 → 界面模式）：第十六轮起抖音=一级推荐主页（每日推荐+分类行），
    /// 点封面才进沉浸页；每次冷启动默认布局二融合首页
    @AppStorage(DDHomeLayout.key) private var homeLayoutRaw = DDHomeLayout.ins.rawValue
    @StateObject private var shared = DYFeedShared()
    /// 信息流首页底栏跳沉浸页（Shorts/订阅/直播…）时的临时覆盖，返回钮回信息流；
    /// 不改用户的布局设置，沉浸页与信息流共用同一份 feed/bridge，不换一批视频。
    @State private var immersiveOverride = false
    /// 第十一轮退出分段：先停解码/弹幕再滑出，避免同帧全拆+主页重绘卡顿
    @State private var immersiveExiting = false
    /// 第十二轮进出卡顿根治：沉浸页首次构建后常驻隐藏，不再每次进入重建整套
    /// TabView/分页播放器/弹幕/直播模型、退出再全拆（那是进入慢、退出卡的根源）。
    /// 隐藏期间冻结 body + cover 暂停闸门常闭；内存警告时才真正拆掉。
    @State private var immersiveMounted = false
    @State private var immersiveCoverHeld = false
    /// 沉浸隐藏期遮罩的 owner：进/出/切布局/内存拆解都只动自己这一层
    @State private var immersiveCoverID = UUID()
    @State private var immersiveEntering = false
    /// 进出代次：快速进出时迟到的延时回调（开频道/退出收尾）凭代次作废，
    /// 不把刚重新进入的沉浸页藏掉、不在退出后复活播放/误放遮罩
    @State private var immersiveTransition = 0
    private var homeLayout: DDHomeLayout { DDHomeLayout(rawValue: homeLayoutRaw) ?? .ins }
        /// 第十六轮：沉浸页只在点开封面（override）时可见，一级界面是推荐主页
    private var immersiveVisible: Bool { immersiveOverride }

    private func enterImmersive(channel: String, itemID: String?) {
        // 主页被沉浸页盖住：停掉 Netflix 下方静音预览，不在底下白解码
        NotificationCenter.default.post(name: DDHomeLayout.homeCoveredNotification, object: nil)
        if let itemID { shared.feed.handoffCurrentID = itemID }
        let firstMount = !immersiveMounted
        immersiveMounted = true
        immersiveTransition += 1
        let transition = immersiveTransition
        // 只放自己隐藏期那一层（幂等）；退出收尾若迟到，代次已变，不会再藏/误放
        DDPlayback.shared.endCover(immersiveCoverID)
        immersiveCoverHeld = false
        immersiveExiting = false
        immersiveEntering = true
        immersiveOverride = true
        DispatchQueue.main.async {
            guard transition == immersiveTransition, immersiveOverride else { return }
            withAnimation(.easeOut(duration: 0.24)) { immersiveEntering = false }
        }
        // 频道定位等进入动画走完再切，避免切频道动画与进入动画同帧叠加；
        // 这期间已退出/再次进入的，迟到回调作废，不在隐藏期切频道复活播放
        DispatchQueue.main.asyncAfter(deadline: .now() + (firstMount ? 0.35 : 0.28)) {
            guard transition == immersiveTransition, immersiveOverride, !immersiveExiting else { return }
            DDHomeLayout.openChannel(channel, itemID: itemID)
        }
    }

    /// 分段退出：①立刻停全部播放器解码/音频（弹幕随播放停）②沉浸页滑出+主页淡入
    /// ③动画结束后只隐藏常驻（不拆播放器/预热/直播），cover 闸门保持关闭防后台出声，
    /// 下次进入直接揭开，动画期间只做合成层位移/透明度。
    private func exitImmersive(immediate: Bool = false) {
        guard immersiveOverride, !immersiveExiting else { return }
        immersiveTransition += 1
        let transition = immersiveTransition
        immersiveEntering = false
        DDPlayback.shared.beginCover(immersiveCoverID)
        immersiveCoverHeld = true
        if immediate {
            // 直播退出（洋洋 2026-12-22）：同帧隐藏沉浸层直接露主界面，
            // 不走 0.22s 滑出+0.26s 延时，就是那一下短暂停留。
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { immersiveOverride = false; immersiveExiting = false }
            NotificationCenter.default.post(name: DDHomeLayout.homeRevealedNotification, object: nil)
            DDStatusBarPolicy.shared.immersive = false
            return
        }
        withAnimation(.easeIn(duration: 0.22)) { immersiveExiting = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            // 退出动画期间又重新进入：这次收尾作废，不能藏掉新进入的沉浸页、
            // 不能发 homeRevealed 复活主页预览（遮罩已由进入方释放）
            guard transition == immersiveTransition, immersiveExiting else { return }
            immersiveOverride = false
            immersiveExiting = false
            // 主页重新露出来：恢复下方静音预览（选中项还在时）
            NotificationCenter.default.post(name: DDHomeLayout.homeRevealedNotification, object: nil)
            // 常驻隐藏不会触发沉浸页 onDisappear，状态栏策略手动复位，免得主页时间/信号一直藏着
            DDStatusBarPolicy.shared.immersive = false
        }
    }

    var body: some View {
        ZStack {
            // 第十七轮追加：根底色与主页同口径跟随系统，浅色退出不闪深蓝
            (homeLayout == .douyin
                ? (DDPalette.background)
                : DDPalette.elevated)
                .ignoresSafeArea()
            // 一级主页常驻底层（抖音每日推荐/哔哩哔哩/YouTube）：进沉浸播放页再返回，滚动位置不丢
            if true {
                // 第十七轮：冻结真正生效（.equatable 以前漏加，冻结是假的）；
                // 退出动画全程保持冻结，动画结束才解冻重算一次，不和滑出抢帧；
                // 主页保持不透明常驻底层（沉浸页盖住看不见），图层不被回收，
                // 退出时直接揭开现成画面，不白屏闪、不重绘整表
                DDFrozenWhenCovered(covered: immersiveOverride) {
                    DDLayoutHomeView(bridge: shared.bridge, feed: shared.feed, layout: homeLayout) { channel, itemID in
                        enterImmersive(channel: channel, itemID: itemID)
                    }
                }
                .equatable()
                .allowsHitTesting(!immersiveOverride)
                .accessibilityHidden(immersiveOverride)
            }
            if immersiveMounted {
                // 常驻隐藏时冻结 body：feed/角标更新不触发沉浸页整树重算，主页滚动不受影响
                DDFrozenWhenCovered(covered: !immersiveVisible) {
                    Group {
                        if #available(iOS 27.1, *) {
                            DYClassicFeedScreen(bridge: shared.bridge, feed: shared.feed,
                                                onBackHome: immersiveOverride ? { exitImmersive() } : nil, onExitLiveRoom: immersiveOverride ? { exitImmersive(immediate: true) } : nil)
                        } else {
                            DYUpstreamFeedScreen(bridge: shared.bridge, feed: shared.feed,
                                                 onBackHome: immersiveOverride ? { exitImmersive() } : nil, onExitLiveRoom: immersiveOverride ? { exitImmersive(immediate: true) } : nil)
                        }
                    }
                    .modifier(DDImmersiveExitModifier(exiting: immersiveExiting || immersiveEntering))
                }
                .equatable()
                .opacity(immersiveVisible ? 1 : 0)
                .allowsHitTesting(immersiveVisible && !immersiveExiting)
                .accessibilityHidden(!immersiveVisible)
            }
        }
        // 第十四轮修正：左侧独立返回圆钮去掉，返回并入左上角界面模式菜单（onBackHome）
        .ddOnChange(of: homeLayoutRaw) { _, raw in
            // 作废进/出延时回调：切布局后迟到的开频道/退出收尾一律不执行
            immersiveTransition += 1
            immersiveOverride = false
            immersiveExiting = false
            immersiveEntering = false
            DDStatusBarPolicy.shared.immersive = false
            // 第十六轮：切回抖音落一级推荐主页，不直接进沉浸；沉浸常驻层隐藏并暂停
            if immersiveMounted {
                DDPlayback.shared.beginCover(immersiveCoverID)
                immersiveCoverHeld = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            // 内存警告先卸可再生缓存（图片/封面/音频预解码/直播暖机），当前播放不动，防被系统杀掉闪退
            ImageCache.shared.purgeMemory()
            DDAudioPreloadPool.shared.clear()
            DYFeedLiveWarm.shared.release(reason: "memory")
            DYStreamStore.shared.scheduleTrim()
            // 内存吃紧且沉浸页正隐藏：真正拆掉常驻层释放播放器，下次进入重建
            guard immersiveMounted, !immersiveVisible else { return }
            immersiveTransition += 1
            immersiveMounted = false
            immersiveExiting = false
            immersiveEntering = false
            DDPlayback.shared.endCover(immersiveCoverID)
            immersiveCoverHeld = false
        }
        .onDisappear {
            // 根视图被拆：作废延时回调并放掉自己那层遮罩，不泄漏给下一棵树
            immersiveTransition += 1
            DDPlayback.shared.endCover(immersiveCoverID)
            immersiveCoverHeld = false
        }
        .modifier(DYHashtagFilterPresentation())
        // 剪贴板里有抖音视频链接：回到 App 直接打开播放
        .modifier(DYSharedLinkOpener(bridge: shared.bridge))
        .background(alignment: .topLeading) {
            DYDMMonitorHost()
        }
        .task { DYLaunchMute.announce(shared.feed); DDNewDefaults.announce(shared.feed) }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            DYLaunchMute.announce(shared.feed)
        }
    }
}

extension DYLaunchMute {
    static let notice = "已静音播放 · 按音量键或在菜单里取消静音"
    /// 开着「默认静音」且当前确实静音时才提示（用户在菜单里取消了静音就不再提示）
    @MainActor static func announce(_ feed: DYFeedModel) {
        guard UserDefaults.standard.bool(forKey: key), UserDefaults.standard.bool(forKey: mutedKey) else { return }
        // 首屏刚出来时让开 0.6 秒，免得和启动画面挤在一起
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { feed.showToast(notice) }
    }
}

extension EnvironmentValues {
    var dyStandaloneBack: (() -> Void)? {
        get { self[DyStandaloneBackKey.self] }
        set { self[DyStandaloneBackKey.self] = newValue }
    }
    var dyStandaloneBackIdentifier: String {
        get { self[DyStandaloneBackIdentifierKey.self] }
        set { self[DyStandaloneBackIdentifierKey.self] = newValue }
    }
}

@available(iOS 27.1, *)
struct DYClassicFeedScreen: DYRecommendFeedHost {
    /// 从卡片主页点进沉浸页时的返回回调（并入左上角模式菜单）；抖音布局本身不需要返回，为 nil
    let onBackHome: (() -> Void)?
    /// 直播间退出专用：立即回主界面，不走滑出动画（洋洋 2026-12-22 短暂停留）
    let onExitLiveRoom: (() -> Void)?
    init(bridge: DouyinBridge, feed: DYFeedModel, onBackHome: (() -> Void)? = nil,
         onExitLiveRoom: (() -> Void)? = nil) {
        self.bridge = bridge
        self.feed = feed
        self.onBackHome = onBackHome
        self.onExitLiveRoom = onExitLiveRoom
        // 从另一套界面切过来：接着播同一条、同一进度
        // 首次布局 LazyVStack 不认 scrollPosition 初值（会停在第一条），由 DYFeedPager.onAppear 显式滚到当前条。
        let handoff = feed.handoff()
        _resumeBox = State(initialValue: DYResumeBox(handoff?.positions ?? [:]))
        _handoffID = State(initialValue: handoff?.currentID)
        _currentID = State(initialValue: handoff?.currentID)
        _scrollID = State(initialValue: handoff?.currentID)
    }
    @State private var handoffID: String?

    @AppStorage("douyin_muted_v1") private var muted = false
    @AppStorage("douyin_bg_play_v1") private var bgPlay = false
    @AppStorage("douyin_autoplay_v1") private var autoNext = false
    @AppStorage(DYOrientationLock.key) private var orientationLock = DYOrientationLock.auto.rawValue
    @AppStorage(DYVideoFit.preferenceKey) private var autoFit = true
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    /// 签名页和推荐流由 DouyinFeedScreen 持有，两套根视图共用：切换界面模式不重新连接、不换一批视频。
    @ObservedObject var bridge: DouyinBridge
    @ObservedObject var feed: DYFeedModel
    @AppStorage(DYHashtagFilter.storageKey) private var blockedHashtags = ""
    @AppStorage(DYFeedExtras.adKey) private var feedAdsOn = true
    @AppStorage(DYFeedExtras.liveKey) private var feedLiveOn = false
    @Environment(\.dyHashtagFilterPresented) private var hashtagFilterPresented
    @State private var insets = EdgeInsets()
    @State var preloader = DYPreloader()
    @State var resumeBox = DYResumeBox()
    var resume: [String: Double] {
        get { resumeBox.positions }
        nonmutating set { resumeBox.positions = newValue }
    }
    @State var currentID: String?
    @State var scrollID: String?
    @State var userScrolling = false
    @State var scrollEndTask: Task<Void, Never>?
    @State var initialized = false
    @State var refreshing = false
    @Environment(\.dyStacksLandscapeComments) private var stacksLandscapeComments
    @Environment(\.dyDuoLandscapeWindow) private var duoLandscapeWindow
    @Environment(\.dyHingeClosed) private var hingeClosed
    @State var showComments = false
    @State private var captionItem: DYAweme?
    @State private var web: DYWebTarget?
    /// App 内登录页（关注页「登录」等入口）
    @State private var showAppLogin = false
    @State private var showSettings = false
    /// 第十九轮：经典底栏搜索圆钮长按调出的频道菜单
    @State private var settingsCoverID = UUID()
    @State var tab: DYTab = {
        let e = ProcessInfo.processInfo.environment
        if e["DOUYIXIA_STARTLIVE"] == "1" { return .live }
        if e["DOUYIXIA_STARTFOLLOW"] == "1" { return .follow }
        return .recommend
    }()
    @StateObject private var live = DYLiveModel()
    /// 从推荐流点进的直播间：退出直播间就回推荐原位（不留在直播频道）
    @State private var liveFromFeed = false
    @State var searchSession: DYSearchSession?
    @State private var searchIsSplit = false
    private var showSearch: Bool { searchSession != nil }
    @State var lastFeedPull = Date.distantPast
    /// 当前大页（首页/消息/我的/直播）持久化：
    /// 以前是 @State + SwiftUI 的 TabView 选中态，重启后系统把界面恢复到「消息」，但代码里还是「首页」，
    /// 于是停在信息页、外面的视频却在播。现在两边共用这一个值。
    @AppStorage(DYMainTab.storageKey) private var mainTabRaw = DYMainTab.home.rawValue
    private var mainTab: DYMainTab {
        get { DYMainTab(rawValue: mainTabRaw) ?? .home }
        nonmutating set { mainTabRaw = newValue.rawValue }
    }
    @State private var forwardedChat: DYForwardReceipt?
    @State private var visibleVideo: DYAweme?
    @State private var cleanScreen = false
    @ObservedObject private var immersiveState = DYImmersiveState.shared
    @ObservedObject private var playbackVisibility = DYPlaybackVisibility.shared
    @ObservedObject private var classicBarState = DYClassicBarState.shared
    private var statusBarImmersive: Bool {
        guard mainTab == .home else { return false }
        let menuImmersive = immersiveState.on && tab != .live && !playbackVisibility.paused
        // 设置「外屏显示时间 / 电池」打开时，外屏一律不藏
        if DYDuoMetrics.isDuoHardware && hingeClosed && outerStatusShown { return false }
        // 直板机沉浸也照常显示时间 / 电池；Duo 沉浸照旧藏
        return DYDuoMetrics.isDuoHardware && (cleanScreen || menuImmersive)
    }
    @AppStorage(DYDuoStatusPrefs.outerShowKey) private var outerStatusShown = false
    private var showMine: Bool {
        get { mainTab == .mine }
        nonmutating set { mainTab = newValue ? .mine : .home }
    }
    @State private var authorTarget: DYAweme.Author?
    @State private var authorWorkOpen = false
    /// 跟手切换的进度，相对当前内容宽度。负值推向下一频道。
    @State private var channelFraction: CGFloat = 0
    @State private var channelNeighbor: DYTab?
    @State private var channelAuthorEdge = false
    @State private var channelWidth: CGFloat = 0
    @State private var channelSettling = false
    @State private var playbackSuspended = false
    /// 启动时就停在非首页：外层暂停只记一次，避免每次 scene 变化都加一层「被遮住」
    @State private var restoredTabPauseApplied = false
    /// 非首页 Tab 的遮罩 owner：消息↔我的之间切换不叠层，回首页只放自己那层
    @State private var tabCoverID = UUID()
    @StateObject private var followList = DYPagedModelHolder()
    @State private var followCurrentID: String?
    private var showMessages: Bool {
        get { mainTab == .messages }
        nonmutating set { mainTab = newValue ? .messages : .home }
    }
    /// A side-by-side author pane leaves the current video visible and playing.
    private var overlayOpen: Bool { hashtagFilterPresented || (showSearch && (!searchIsSplit || searchSession?.presentsVideo == true)) || showMine || showMessages || authorWorkOpen || (authorTarget != nil && !supportsSidePanel) }
    /// 全局播放速度；长按临时倍速不修改持久化偏好。
    @AppStorage("douyin_playback_rate_v1") private var playbackRate = 1.0
    @State var noticeUnread = 0
    @State private var wideToken = UUID()
    @State private var topChrome = CGRect.zero
    /// Duo 横置（合屏外屏或完全展开内屏；半折不算）。
    @State private var duoLandscape = false
    @State private var supportsSidePanel = false
    @State private var measuredSidePanel = false
    @State private var residentComments = false
    @State private var bookFoldComments = false
    private var liveRoomOpen: Bool { tab == .live && live.entered }
    private var sidePanelOpen: Bool {
        !showSearch && (residentComments || (supportsSidePanel && (authorTarget != nil || (showComments && !presentsLandscapeComments))))
    }
    private var hidesVideoChrome: Bool { (!showSearch && (showComments || residentComments || authorTarget != nil)) || liveRoomOpen }
    private var innerPortrait: Bool { stacksLandscapeComments && !hingeClosed }
    private var compactDuoHeader: Bool { hingeClosed || innerPortrait }
    private var anchorsHeaderToWindow: Bool { horizontalCommentStatus || compactDuoHeader }

    @State private var contentTopInset: CGFloat = 0
    @State private var compactHeaderInsets = EdgeInsets()
    private var headerTopInset: CGFloat {
        max(DYDuoMetrics.windowSafeTop, DYDuoMetrics.isDuoHardware ? 0 : contentTopInset, 8)
    }

    private var commentAweme: DYAweme? { (tab == .follow ? visibleVideo : (current?.live == nil ? current : nil)) ?? captionItem }
    private var horizontalCommentStatus: Bool {
        (bookFoldComments || (duoLandscapeWindow && showComments))
            && !showSearch && authorTarget == nil && tab != .live && commentAweme != nil
    }

    private var hidesCommentStatus: Bool {
        (hingeClosed || stacksLandscapeComments) && showComments && !showSearch
            && authorTarget == nil && tab != .live && commentAweme != nil
    }

    private var presentsLandscapeComments: Bool {
        showComments && !showSearch && authorTarget == nil && tab != .live
            && DYInlineCommentPlacement.applies(to: commentAweme, enabled: stacksLandscapeComments)
    }

    /// 登录页 / 网页关掉后：重开签名页重新读登录态，再刷推荐，推荐流跟着账号走
    private func reloadAfterLogin() {
        DYLikeSyncCenter.shared.reset(reason: "reloadAfterLogin")
        live.reset()
        followList.resetModel(); followCurrentID = nil
        reloadRecommendationsAfterLogin()
        if tab == .live { Task { await live.load(bridge, reset: true) } }
    }

    // body 修饰符链太长会让编译器 type-check 超时（运行 #10 报错），拆成三段各自推导，顺序不变
    var body: some View {
        feedPresentations(feedLifecycle(feedStartup))
    }

    private var feedStartup: some View {
        systemTabs
        .dyTwoFingerSwipe(enabled: twoFingerEnabled) { handleTwoFinger($0) }
        .modifier(DYSearchPresentation(bridge: bridge, session: $searchSession, isSplit: $searchIsSplit,
                                      onOpen: { showComments = false }))
        .environment(\.dyOpenLiveRoom, { room in
            DYSearchSession.transition { searchSession = nil }
            enterFeedLive(room)
        })
        .ddOnChange(of: showComments) { _, shown in
            if shown { searchSession = nil }
            else { captionItem = nil }
        }
        .background(DouyinBridgeHost(bridge: bridge).frame(width: 1, height: 1).allowsHitTesting(false))
        .task {
            guard !initialized else { return }
            initialized = true
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_HASHTAG_FIXTURE"] == "1", !DYOfflineDownloads.shared.isOffline {
                feed.items = feed.allowedRecommendations(DYFeedModel.hashtagFixtures)
                currentID = feed.items.first?.id
                scrollID = currentID
                return
            }
            #endif
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: DYLaunchMute.sessionOptions)
            try? AVAudioSession.sharedInstance().setActive(true)
            if let spec = ProcessInfo.processInfo.environment["DOUYIXIA_AUTOSWIPE"] {
                let parts = spec.split(separator: ",").compactMap { Double($0) }
                let count = Int(parts.first ?? 3), dwell = parts.count > 1 ? parts[1] : 3
                Task { @MainActor in
                    try? await ddSleep(seconds: Double(6))
                    for _ in 0..<count {
                        try? await ddSleep(seconds: Double(dwell))
                        guard let id = currentID, let i = feed.items.firstIndex(where: { $0.id == id }), i + 1 < feed.items.count else { continue }
                        advance(from: id, to: feed.items[i + 1].id)
                    }
                    DYLiveModel.log("DDAUTOSWIPE done n=\(count)")
                }
            }
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_SELFTEST"] == "1" { Task { await DDSelfTest.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_APITEST"] == "1" { Task { await DDApiProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_SEARCHCAT"] == "1" { Task { await DDSearchCatProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_IMREAD"] == "1" { Task { await DDIMReadProbe.run() } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_CLIENTAB"] == "1" { Task { await DDClientABProbe.run() } }
            if let t = ProcessInfo.processInfo.environment["DOUYIXIA_IMSEND"], !t.isEmpty { Task { await DDIMSendProbe.run(t) } }
            if let js = ProcessInfo.processInfo.environment["DOUYIXIA_CHATJS"], !js.isEmpty { Task { await DDChatJSProbe.run(js) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_LIVEPROBE"] == "1" { Task { await DDFeatureProbe.run(bridge, live: live) } }
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_APISCAN"] == "1" { Task { await DYApiScanner.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_CPROBE"] == "1" { Task { await DYCommentApiProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_WEBAPI"] == "1" { Task { await DYWebApiProbe.run(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_IMGUP"] == "1" { Task { await DYWebApiProbe.uploadSmoke(bridge) } }
            if ProcessInfo.processInfo.environment["DOUYIXIA_LOGINPROBE"] == "1" { Task { await DYLoginProbe.run(bridge) } }
            #endif
            if ProcessInfo.processInfo.environment["DOUYIXIA_EXPORTTEST"] == "1" { Task { await DDFeatureProbe.exportHeadProbe(bridge) } }
            // 真机验收用：DOUYIXIA_STARTLIVE=1 + DOUYIXIA_AUTOLIVEROOM=1 直接进房，省去手点。
            if ProcessInfo.processInfo.environment["DOUYIXIA_AUTOLIVEROOM"] == "1" {
                Task { @MainActor in
                    var waited = 0
                    while live.rooms.isEmpty, waited < 24 {
                        try? await ddSleep(milliseconds: Double(500))
                        waited += 1
                    }
                    try? await ddSleep(milliseconds: Double(800))
                    if !live.entered, !live.rooms.isEmpty { live.enterRoom() }
                }
            }
            #endif
            if tab == .live { return }   // 起手就是直播页（调试）时别把推荐流的播放器都拉起来
            if DYOfflineDownloads.shared.isOffline {
                await updateOfflineFeed(true)
                if feed.offlinePlayback { return }
            }
            // 秒开：先播上次缓存好、还没看过的；连接抖音 / 拉推荐在后台接着往后补（两套界面共用 DYFeedModel.restoreForLaunch）
            let handedOff = handoffID.map { id in feed.items.contains { $0.id == id } } ?? false
            if handedOff, let id = handoffID {
                // 从另一套界面切过来（init 里已接手进度）：列表原样沿用，不重排、不重新拉推荐
                DYLiveModel.log("DDHANDOFF id=\(id.suffix(6)) at=\(String(format: "%.1f", resume[id] ?? 0)) n=\(feed.items.count)")
                currentID = id
                scrollID = id
            } else {
                if let restored = feed.restoreForLaunch() {
                    resume = restored.positions
                    currentID = restored.currentID
                    scrollID = currentID
                }
                // 恢复的会话里「当前条之后」是上次的排法：按现在的方向 / 比例重排（当前这条不动）
                if currentIndex != nil { feed.remix(after: currentIndex, keepAll: true) }
                // 冷启动先把缓存里的当前条挂上播放器，联网拉推荐放后台。
                // 原来 await loadMore 会堵住 focusCurrent：接口没回来连缓存视频都不起播。
                if currentID == nil { currentID = feed.items.first?.id }
                focusCurrent()
                Task { @MainActor in
                    // 首屏第一条能播就起播，不等凑满一批；其余在后台接着补
                    await feed.loadMore(bridge, onFirstPlayable: {
                        if currentID == nil {
                            currentID = feed.items.first?.id
                            scrollID = currentID
                            focusCurrent()
                        }
                    })
                    if currentID == nil { currentID = feed.items.first?.id }
                }
            }
            #if DEBUG
            // 用真实作品详情复验元数据显示，不造预览数据、不做账号互动。
            if !handedOff, let id = ProcessInfo.processInfo.environment["DOUYIXIA_VIDEO_ID"],
               let item = try? await bridge.awemeDetail(id) {
                // 跟推荐流一样走边下边播（不登记的话播放页退成在线直连，复现不了快进卡）
                if let u = item.play.flatMap(URL.init(string:)) { DYStreamStore.shared.register(item, remote: u) }
                feed.items = [item]; currentID = item.id; scrollID = item.id
                focusCurrent()
            }
            let env0 = ProcessInfo.processInfo.environment
            if let d = env0["DOUYIXIA_LIVEDELAY"], let sec = Double(d) {
                DispatchQueue.main.asyncAfter(deadline: .now() + sec) { tab = .live }
            }
            let env = ProcessInfo.processInfo.environment
            if let o = env["DOUYIXIA_OPEN"] {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                switch o {
                case "search": openSearch()
                case "mine": showMine = true
                case "follow": tab = .follow
                case "author": authorTarget = current?.author
                case "comments": showComments = true
                case "messages": showMessages = true
                case "login": web = DYWebTarget(url: URL(string: "https://www.douyin.com/?recommend=1")!)
                case "qr": Task { await bridge.debugQRLogin() }
                case "export": Task { await bridge.debugExportCookies() }
                case "import": Task { await bridge.debugImportCookies() }
                default: break
                }
            }
            if env["WUWEI_DEBUG_DOUYIN_ADVANCE"] == "1" {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if feed.items.count > 1 { withAnimation { currentID = feed.items[1].id } }
            }
            if env["WUWEI_DEBUG_DOUYIN_LIVE"] == "1" { tab = .live }
            if env["WUWEI_DEBUG_DOUYIN_COMMENTS"] == "1" {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                showComments = true
            }
            #endif
        }
    }

    private func feedLifecycle<V: View>(_ content: V) -> some View {
        content
        .task(id: currentID) {
            // 旧会话没有新增字段：只补当前作品元数据，不换播放地址、不丢进度。
            guard !feed.offlinePlayback, let id = currentID, feed.items.contains(where: { $0.id == id && $0.publishedAt == nil }) else { return }
            // 落定闸门：停稳 1 秒才补详情，快滑时不跟起播抢资源（task 随 currentID 变化自动取消）
            try? await ddSleep(seconds: Double(1))
            guard !Task.isCancelled, currentID == id,
                  let detail = try? await bridge.awemeDetail(id), !Task.isCancelled,
                  let index = feed.items.firstIndex(where: { $0.id == id }) else { return }
            var updated = feed.items[index]
            updated.publishedAt = detail.publishedAt
            updated.aiDeclaration = detail.aiDeclaration
            feed.items[index] = updated   // 一次赋值只发一次 @Published
            saveSession()
        }
        .ddOnChange(of: currentID) { old, new in
            // ⚠️ 宽屏（Duo 内屏）首次布局时 ScrollView 会把 scrollPosition 回写成 nil → 没有「当前条」→ 全部不播、上滑也不认。
            // 列表非空时把 nil 顶回上一个；刷新 / 重载会先清空列表再置 nil，不受影响。
            if new == nil, let old, feed.items.contains(where: { $0.id == old }) { currentID = old; return }
            // 2A 提前起播时收尾动画还没停：等它停了再同步滚动位置，免得和收尾动画抢位置
            let wait = DYPagingDelegate.settleEndsAt - CACurrentMediaTime()
            if wait > 0 {
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64((wait + 0.02) * 1_000_000_000))
                    if currentID == new { scrollID = new }
                }
            } else { scrollID = new }
            // 滑动起播那一帧的主线程耗时：超 16ms 就是肉眼可见的顿挫，分段记下来定位
            let t0 = CACurrentMediaTime()
            focusCurrent()
            let t1 = CACurrentMediaTime()
            // 第十一轮：存档挪到滑动动画落定后，不占上滑退出/换条那一帧（读的是最新 currentID）
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { saveSession() }
            let t2 = CACurrentMediaTime()
            reportWatch(old: old, new: new)
            let t3 = CACurrentMediaTime()
            if t3 - t0 > 0.016 {
                DYLiveModel.log("DDSWIPECOST focus=\(Int((t1-t0)*1000))ms save=\(Int((t2-t1)*1000))ms watch=\(Int((t3-t2)*1000))ms n=\(feed.items.count)")
            }
        }
        // 侧栏作者主页与视频并排时，划到下一条视频要换成新视频作者的主页
        .ddOnChange(of: commentAweme?.id) { _, _ in followAuthorPane() }
        // 开 App 时推荐没拉到（签名还没好 / 网络抖一下）：签名一就绪立刻补拉，之后每 2 秒检查一次（补拉本身 3 秒节流）
        .onReceive(bridge.$signReady) { ok in if ok { refillIfStuck(reason: "sign") } }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in refillIfStuck(reason: "timer") }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            saveSession()
        }
        .onReceive(Timer.publish(every: 10, on: .main, in: .common).autoconnect()) { _ in
            if DDPlayback.shared.appIsActive { saveSession() }
        }
        .ddOnChange(of: feed.items.map(\.id)) { _, _ in feedGrew() }
        .ddOnChange(of: feed.landscapeWhenWide) { _, _ in remixUpcoming() }
        .ddOnChange(of: feed.portraitMix) { _, _ in remixUpcoming() }
        .onReceive(DYOfflineDownloads.shared.$isOffline.removeDuplicates()) { offline in
            Task { await updateOfflineFeed(offline) }
        }
        .onReceive(DYOfflineDownloads.shared.$reachabilityTick) { _ in
            Task { await recoverStuckEmptyFeed() }
        }
        .onReceive(DYOfflineDownloads.shared.$storageRevision) { _ in
            Task { await refreshOfflineQueueIfNeeded() }
        }
    }

    private func feedPresentations<V: View>(_ content: V) -> some View {
        content
        .modifier(DYOfflineAutomaticDownload(ready: initialized && !feed.items.isEmpty && !feed.offlinePlayback) { try await offlineCandidates($0) })
        .task(id: blockedHashtags + (feedLiveOn ? "|live" : "|nolive") + (feedAdsOn ? "|ad" : "|noad")) { await applyHashtagFilter() }
        .onDisappear {
            // 退出动画已结束才走到这；直播/预热拆解再延后一拍，不和主页首帧抢主线程
            let liveModel = live, preloaderRef = preloader
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                liveModel.stop()
                preloaderRef.clear()
            }
            DDPlayback.shared.endSettingsCover(settingsCoverID)
            // 呈现者被拆掉（切布局/内存拆常驻层）时放掉 Tab 那层；重建后恢复任务会按 mainTab 重新盖
            DDPlayback.shared.endCover(tabCoverID)
            restoredTabPauseApplied = false
        }
        .environment(\.dyOpenCommentAuthor, { a in showComments = false; authorTarget = a })
        .environment(\.dyOpenSettings, { showSettings = true })
        // 点开设置同一帧就暂停底层视频/弹幕，别等 sheet 内容 onAppear 才停（动画期间抢 GPU/主线程）
        .ddOnChange(of: showSettings) { _, open in
            if open { DDPlayback.shared.beginSettingsCover(settingsCoverID) }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            DDPlayback.shared.endSettingsCover(settingsCoverID)
            if feed.offlinePlayback { Task { await updateOfflineFeed(true, refresh: true) } }
        }) {
            DYSettingsScreen(onCacheCleared: { focusCurrent() },
                             offlineCandidateSource: { try await offlineCandidates($0) },
                             offlineInteractionBridge: bridge)
                .onAppear { DDPlayback.shared.beginSettingsCover(settingsCoverID) }
        }
        .fullScreenCover(item: $web, onDismiss: {
            // 人还在直播间里（点礼物去官网）时只关网页：重置直播会把人甩出直播间
            if tab == .live, live.entered { return }
            // 网页里可能登录 / 过了验证：重开签名页，先重新读登录态，再刷推荐
            reloadAfterLogin()
        }) { t in
            DouyinWebScreen(start: t.url)
        }
        .sheet(isPresented: $showAppLogin, onDismiss: { reloadAfterLogin() }) { DYAppLoginScreen() }
        .modifier(DYSessionLostAlert { showAppLogin = true })
        .ddOnChange(of: bridge.followSession) { _, _ in
            followList.resetModel()
            followCurrentID = nil
        }
        .task { await pollNoticeUnread() }
        .task {
            #if DEBUG
            // 模拟器无触摸输入：DOUYIXIA_MSGTEST=1 → 起播后自动打开消息页
            if ProcessInfo.processInfo.environment["DOUYIXIA_MSGTEST"] == "1" {
                try? await ddSleep(seconds: Double(8))
                showMessages = true
                DYLiveModel.log("DDMSGTEST auto-open messages")
            }
            #endif
        }
        .task {
            // 只预取一页直播元数据，不拉流、不进房；用户点直播时不必再从零等列表。
            guard tab != .live else { return }
            // 第十二轮：直播预取推迟到进入动画/首帧播放稳定之后，不与进入抢主线程与网络
            do { try await ddSleep(seconds: Double(5)) } catch { return }
            guard live.rooms.isEmpty, !Task.isCancelled else { return }
            await live.load(bridge, reset: true)
        }
        .ddOnChange(of: showMessages) { _, open in
            if open { DYMessageOpenProbe.tapped() }
            if !open { Task { await refreshNoticeUnread() } }
        }
        .modifier(DYDMBannerModifier(messagesVisible: showMessages, openMessages: { showMessages = true }))
        // 启动查新版本 / 刚升级完显示一次本次更新内容
        .modifier(DDReleaseNotesModifier())
        .onReceive(DYLikeSyncCenter.shared.$lastChange) { feed.applyExternalLikeChange($0) }
        // 首页布局（YouTube/B站）的底栏「订阅/动态/直播」等跳到沉浸页对应频道
        .onReceive(NotificationCenter.default.publisher(for: DDHomeLayout.channelNotification)) { note in
            mainTab = .home
            let itemID = note.userInfo?["itemID"] as? String
            switch note.userInfo?["channel"] as? String {
            case "follow":
                selectTab(.follow)
                // 整条交接（洋洋 2026-12-22 关注串视频）：沉浸页关注流与主页
                // 是两份数据，只传 id 查不到会静默落到第一条；缺失就把点开
                // 的这一条插到流首，点哪条播哪条。
                if let pending = DDHomeLayout.pendingFollowItem, pending.id == itemID {
                    DDHomeLayout.pendingFollowItem = nil
                    let m = followList.model(bridge)
                    if !m.items.contains(where: { $0.id == pending.id }) {
                        m.items.insert(pending, at: 0)
                    }
                }
                if let itemID { followCurrentID = itemID }
            case "live":
                selectTab(.live)
                // 主页点开直播间：整间交接直接进这一间（只传 id 时沉浸页在自己那份
                // 列表里查不到深处房间，静默落到第一间，串房）。
                // 交接房间与 itemID 对不上才退回按 id 查，绝不静默进别人的间。
                if let pending = DDHomeLayout.pendingLiveRoom, pending.id == itemID {
                    DDHomeLayout.pendingLiveRoom = nil
                    live.open(pending)
                } else if let itemID, let room = live.rooms.first(where: { $0.id == itemID }) {
                    live.open(room)
                }
            default:
                selectTab(.recommend)
                if let itemID, feed.items.contains(where: { $0.id == itemID }) {
                    currentID = itemID; scrollID = itemID
                }
            }
        }
    }

    private var systemTabs: some View {
        TabView(selection: Binding(get: { mainTab }, set: { mainTab = $0 })) {
            Tab("我的", systemImage: "person.crop.circle", value: DYMainTab.mine) {
                DYMineScreen(bridge: bridge,
                             onLogin: { reloadAfterLogin() },
                             onAuthor: { item in
                                 mainTab = .home
                                 DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { authorTarget = item.author }
                             },
                             onMessages: { mainTab = .messages })
                    .environment(\.dyMineVisible, mainTab == .mine)
                    .tint(nil)
            }
            Tab("消息", systemImage: "bubble.left.and.bubble.right", value: DYMainTab.messages) {
                DYMessagesScreen(bridge: bridge, onMine: { mainTab = .mine }, onWeb: { url in
                    mainTab = .home
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { web = DYWebTarget(url: url) }
                }, forwardedShare: forwardedChat)
                .tint(nil)
            }
            .badge(noticeUnread)
            Tab("首页", systemImage: "house", value: DYMainTab.home) {
                DDNavStack {
                    layoutRoot
                        .background { DYHomeReselectionGuard(onDoubleTap: { tapChannel(.recommend) }).allowsHitTesting(false) }
                        .ignoresSafeArea(.container, edges: presentsLandscapeComments ? [.top, .horizontal]
                                         : hidesCommentStatus ? .horizontal : [])
                        .coordinateSpace(name: "\(DDBrand.id).feed")
                        .environment(\.duoSystemBars, true)
                        .environment(\.duoInlineVideoNavigation, sidePanelOpen || hidesCommentStatus)
                        .environment(\.duoVisibleVideo, $visibleVideo)
                        .environment(\.duoCleanScreen, cleanScreen)
                        .environment(\.dyClassicBottomBar, hidesVideoChrome || cleanScreen ? 0 : DYClassicBottomBarHeight)
                        // Non-folding devices use the custom header. An empty native
                        // navigation bar would intercept its taps and cover Search.
                        .ddToolbarVisibility(liveRoomOpen || !DYDuoMetrics.isDuoHardware ? .hidden : .visible, for: .navigationBar)
                        .ddToolbarBackgroundVisibility(.hidden, for: .navigationBar, .bottomBar)
                        .ddToolbarColorScheme(.dark, for: .navigationBar, .bottomBar)
                        .ddToolbarMinimizationBehavior(.never, for: .navigationBar)
                        .ddScrollEdgeEffectHidden(true, for: .all)
                        // Hide the underlying native selector for compact
                        // sheets too, so dismissing comments does not restore
                        // a previously expanded tab picker over the video rail.
                        .modifier(DYSystemTabBar(hidden: hidesVideoChrome, owner: .home))
                        .modifier(DYCommentBarPolicy(hidesStatus: hidesCommentStatus,
                                                     usesHorizontalStatus: horizontalCommentStatus))
                }
                .tint(nil)
            }
        }
        .environment(\.dyForwardOpenChat, { receipt in
            forwardedChat = receipt
            mainTab = .messages
        })
        .overlay(alignment: .bottom) {
            if !classicBarState.hidden.contains(mainTab) {
                DYClassicBottomBarHost(tab: mainTab, channel: mainTab == .home ? tab : nil,
                                   unread: noticeUnread, immersive: cleanScreen && mainTab == .home,
                                   onSelect: { target in
                                       // 主页默认为推荐：点首页落推荐（已在推荐再点刷新，与卡片主页同口径）
                                       if target == .home {
                                           if mainTab == .home && tab == .recommend { tapChannel(.recommend) }
                                           else {
                                               mainTab = .home
                                               if tab != .recommend { tapChannel(.recommend) }
                                           }
                                       } else { mainTab = target }
                                   },
                                   // 首页视频右下互动簇中心就是搜索，底栏搜索扇形让位不重复；
                                   // 我的没有互动簇，底栏搜索保留（消息页有自己的）
                                   showsSearch: mainTab != .home,
                                   onSearch: { openSearch() },
                                   onChannelFanSelect: { index in
                                       // 第二十二轮追加：经典底栏搜索扇形（展开点选/拖动释放同路）
                                       switch index {
                                       case 0: mainTab = .home; tapChannel(.recommend)
                                       case 1: mainTab = .home; tapChannel(.follow)
                                       case 2: mainTab = .home; tapChannel(.live)
                                       default: openSearch()
                                       }
                                   },
                                   onSettings: { showSettings = true },
                                   onImmersive: {
                                       if mainTab != .home { mainTab = .home }
                                       cleanScreen.toggle()
                                   }) { moreExtrasMenu }
            }
        }
        // 第十五轮追加：底部 120pt 内上滑同时识别兜底唤出（清屏/整栏隐藏时不唤出）
        .modifier(DYBottomRevealSwipe(enabled: !(cleanScreen && mainTab == .home)
                                       && !classicBarState.hidden.contains(mainTab)))
        // Only the tab selector inherits this accent. Every tab restores the
        // existing default tint; explicitly styled buttons keep their colors.
        .tint(theme.accent.color(for: scheme))
        .ddToolbarColorScheme(mainTab == .home ? .dark : nil, for: .tabBar)
        // The tab container owns the system status bar when the toolbar axis changes.
        .dyCommentStatusVisibility(hidden: mainTab == .home && hidesCommentStatus)
        .ddOnChange(of: mainTab) { old, selected in
            DYBottomBarReveal.shared.hide()
            saveSession()
            // 只在「离开首页」时加一层覆盖、回首页释放一层：消息↔我的之间切换
            // 旧逻辑每切一次都 +1、回首页只 -1，计数泄漏后覆盖永远不清、停声/恢复全乱
            if old == .home && selected != .home { DDPlayback.shared.beginCover(tabCoverID) }
            else if old != .home && selected == .home { DDPlayback.shared.endCover(tabCoverID) }
        }
        .task {
            // 重启恢复：直接落在消息/我的/直播页时，外层视频必须保持暂停（只做一次，避免重复计数）
            if mainTab != .home, !restoredTabPauseApplied {
                restoredTabPauseApplied = true
                DDPlayback.shared.beginCover(tabCoverID)
            }
        }
    }

    @ViewBuilder
    private var layoutRoot: some View {
        GeometryReader { geo in
            let wide = DYFeedOrientation.playAreaIsWide(geo)
            flatArrangement(geo)
                .onAppear { feed.screenWide = wide }
                .ddOnChange(of: geo.safeAreaInsets, initial: true) { _, value in
                    insets = value
                    if !showComments { compactHeaderInsets = value }
                }
                .ddOnGeometryChange(for: CGFloat.self) { proxy in
                    max(proxy.frame(in: .global).minY, proxy.safeAreaInsets.top)
                } action: { contentTopInset = $0 }
                .ddOnGeometryChange(for: Bool.self) { proxy in
                    proxy.size.width >= DYDuoMetrics.legacyWideMin || (DYDuoMetrics.foldIsActive(proxy) && proxy.size.width > proxy.size.height)
                } action: { measuredSidePanel = $0 }
                // The author page owns the work's full-screen cover. Keep that
                // exact presenter mounted during a fold, then move the author
                // page only after the user dismisses the work.
                .ddOnChange(of: measuredSidePanel, initial: true) { _, measured in
                    if !authorWorkOpen { supportsSidePanel = measured }
                }
                .ddOnChange(of: authorWorkOpen) { _, open in
                    if !open { supportsSidePanel = measuredSidePanel }
                }
                .ddOnGeometryChange(for: Bool.self) { proxy in
                    DYDuoMetrics.isDuoHardware && !DYDuoMetrics.foldIsActive(proxy) && proxy.size.width > proxy.size.height
                } action: { duoLandscape = $0 }
                .ddOnChange(of: wide) { _, w in
                    // 转屏过程中尺寸会抖几下，稳定 0.4 秒再重排
                    let token = UUID(); wideToken = token
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        guard wideToken == token, feed.screenWide != w else { return }
                        feed.screenWide = w
                        remixUpcoming()
                    }
                }
        }
        .environment(\.dyExpandedCaptionID, captionItem == nil ? nil : commentAweme?.id)
        .environment(\.dyExpandVideoCaption, { item in
            authorTarget = nil
            captionItem = item
            showComments = true
        })
    }

    /// 一套布局通吃所有状态，且**不换容器**（换容器会重建播放器 → 黑屏 / 重播）：
    /// - 平放/外屏：视频铺满；够宽时评论从右侧滑出（视频缩窄），窄屏走底部 sheet
    /// - 半折叠：视频自动缩到一多半，另一半常驻评论（宽>高→左右分；高>宽→上下分）
    private func flatArrangement(_ geo: GeometryProxy) -> some View {
        // 评论排布四种界面同一份：DYCommentStage（原样搬自这里）
        DYCommentStage(geo: geo, bridge: bridge, aweme: commentAweme, showComments: $showComments,
                       showSearch: showSearch, isLive: tab == .live,
                       stacksLandscapeComments: stacksLandscapeComments,
                       hidesCommentStatus: hidesCommentStatus, horizontalCommentStatus: horizontalCommentStatus,
                       showsCaption: captionItem != nil,
                       authorPane: (id: authorTarget?.id, workOpen: authorWorkOpen, supportsSidePanel: supportsSidePanel),
                       onPage: tab == .recommend ? { pageBy($0) } : nil,
                       onLiveTap: tab == .recommend ? current?.live.map { l in { enterFeedLive(l.room) } } : nil,
                       feed: { feedArea },
                       author: {
                           if let author = authorTarget {
                               DYAuthorScreen(bridge: bridge, author: author,
                                              onWeb: { web = DYWebTarget(url: $0) },
                                              onClose: { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { authorTarget = nil } },
                                              onWorkPresentationChange: { authorWorkOpen = $0 })
                                   .id(author.id)
                           }
                       },
                       onLayout: { resident, bookFold in
                           residentComments = resident
                           bookFoldComments = bookFold
                       })
    }

    /// Only an explicit tap on the selected recommendation channel refreshes.
    /// Swipes and programmatic channel selection preserve the current video.
    private func tapChannel(_ target: DYTab) {
        guard !channelSettling else { return }
        tapChannel(target, switchTab: selectTab)
    }

    // MARK: 双指滑动（上：作者主页；下：收起主页 / 沉浸；左右：切分类，顺序同经典频道条）

    /// 只在「首页」标签；搜索 / 设置 / 消息 / 登录 / 网页 / 直播间 / 作者作品全屏 盖着时不接
    private var twoFingerEnabled: Bool {
        mainTab == .home && !showSearch && !showSettings && !showMessages && !showAppLogin && web == nil
            && !hashtagFilterPresented && !liveRoomOpen && !authorWorkOpen
    }

    private func handleTwoFinger(_ dir: DYTwoFingerSwipe.Direction) {
        let act = DYTwoFingerSwipe.action(dir, authorOpen: authorTarget != nil, current: tab, order: DYClassicChannelDrag.order,
                                       choice: DYTwoFingerSwipe.choice(for: dir))
        DYLiveModel.log("DDTWO dir=\(dir) tab=\(tab) act=\(act) screen=classic")
        switch act {
        case .openAuthor:
            guard tab != .live, let a = (tab == .recommend ? current?.author : (visibleVideo?.author ?? DYTwoFingerCurrentVideo.author)) else { return }
            showComments = false
            authorTarget = a
        case .closeAuthor:
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { authorTarget = nil }
        case .toggleImmersive:
            guard tab != .live else { return }
            withAnimation(.easeOut(duration: 0.2)) { cleanScreen.toggle() }
        case .toggleComments:
            guard tab != .live, commentAweme != nil else { return }
            authorTarget = nil
            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { showComments.toggle() }
        case .switchTab(let t):
            selectTab(t)
        case .none: break
        }
    }

    private func selectTab(_ target: DYTab) {
        DYLiveModel.log("DDTAB select target=\(target) from=\(tab) screen=classic settling=\(channelSettling) width=\(Int(channelWidth))")
        guard tab != target, !channelSettling else { return }
        showComments = false
        authorTarget = nil
        guard channelWidth > 1 else {
            tab = target
            return
        }
        channelNeighbor = target
        commitChannelDrag(to: target, duration: 0.28)
    }

    private var shownChannels: [DYTab] {
        if let channelNeighbor, channelNeighbor != tab { return [tab, channelNeighbor] }
        return [tab]
    }

    private func channelOffset(_ channel: DYTab, width: CGFloat) -> CGFloat {
        let tabs = DYClassicChannelDrag.order
        guard let settled = tabs.firstIndex(of: tab), let index = tabs.firstIndex(of: channel) else { return 0 }
        return channelFraction * width + CGFloat(index - settled) * width
    }

    private func applyChannelDrag(translation: CGFloat, width: CGFloat) {
        guard !channelSettling else { return }
        let width = width > 1 ? width : channelWidth
        guard width > 1 else { return }
        let drag = DYClassicChannelDrag.update(tab: tab, translation: translation, width: width)
        // translation 直驱 offset 且关动画事务：不被外层动画拖尾；
        // 同值不写（边缘橡皮筋区/邻页不变时逐帧写状态会整页重算打断跟手）
        var tx = Transaction(); tx.disablesAnimations = true
        withTransaction(tx) {
            if channelFraction != drag.fraction { channelFraction = drag.fraction }
            if channelNeighbor != drag.neighbor { channelNeighbor = drag.neighbor }
            if channelAuthorEdge != drag.authorEdge { channelAuthorEdge = drag.authorEdge }
        }
    }

    private func endChannelDrag(translation: CGFloat, predicted: CGFloat, width: CGFloat, cancelled: Bool) {
        guard !channelSettling else { return }
        let width = width > 1 ? width : channelWidth
        // 松手初速度：预测落点与当前位移差折算（pt/s），spring 吸附/回弹带上
        let velocity = (predicted - translation) / 0.25
        if DYClassicChannelDrag.opensAuthor(authorEdge: channelAuthorEdge, translation: translation,
                                            predicted: predicted, width: width, cancelled: cancelled) {
            cancelChannelDrag(velocity: velocity, width: width)
            openCurrentAuthor()
            return
        }
        if !cancelled, let dest = channelNeighbor, width > 1,
           DYClassicChannelDrag.commits(translation: translation, predicted: predicted, width: width) {
            commitChannelDrag(to: dest, velocity: velocity, width: width)
        } else {
            cancelChannelDrag(velocity: cancelled ? 0 : velocity, width: width)
        }
    }

    private func openCurrentAuthor() {
        guard tab == .recommend, let author = current?.author else { return }
        showComments = false
        authorTarget = author
    }

    /// 并排显示的作者主页跟随当前视频；作品全屏打开时不动，免得把作品页一起换掉
    private func followAuthorPane() {
        guard supportsSidePanel, !authorWorkOpen, let shown = authorTarget,
              let author = commentAweme?.author, author.id != shown.id else { return }
        DYLiveModel.log("DDAUTHOR pane follow from=\(shown.id.suffix(6)) to=\(author.id.suffix(6))")
        authorTarget = author
    }

    /// velocity/width 给了（拖动松手）走带初速度 spring 吸附；点按切页仍定时长 easeOut。
    /// 原来松手一律 easeOut 0.22 定时长：甩得快也慢吞吞、慢拖松手反而窜，速度断层。
    private func commitChannelDrag(to dest: DYTab, duration: TimeInterval = 0.22,
                                   velocity: CGFloat? = nil, width: CGFloat = 0) {
        guard !channelSettling, dest != tab else { cancelChannelDrag(); return }
        let tabs = DYClassicChannelDrag.order
        let forward = (tabs.firstIndex(of: dest) ?? 0) > (tabs.firstIndex(of: tab) ?? 0)
        channelSettling = true
        let target: CGFloat = forward ? -1 : 1
        var wait = UInt64(duration * 1000) + 30
        if let velocity, width > 1 {
            let dist = max(abs(target - channelFraction) * width, 1)
            let norm = min(6, max(-6, velocity * (target > channelFraction ? 1 : -1) / dist))
            withAnimation(.interpolatingSpring(mass: 1, stiffness: 300, damping: 31,
                                               initialVelocity: Double(norm))) { channelFraction = target }
            wait = 400
        } else {
            withAnimation(.easeOut(duration: duration)) { channelFraction = target }
        }
        Task { @MainActor in
            try? await ddSleep(milliseconds: Double(wait))
            finishChannel(at: dest)
        }
    }

    private func cancelChannelDrag(velocity: CGFloat = 0, width: CGFloat = 0) {
        guard channelFraction != 0 || channelNeighbor != nil else { return }
        channelSettling = true
        let dist = max(abs(channelFraction) * (width > 1 ? width : channelWidth), 1)
        let norm = min(6, max(-6, -velocity * (channelFraction > 0 ? 1 : -1) / dist))
        withAnimation(.interpolatingSpring(mass: 1, stiffness: 300, damping: 31,
                                           initialVelocity: Double(norm))) { channelFraction = 0 }
        Task { @MainActor in
            try? await ddSleep(milliseconds: Double(400))
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                channelFraction = 0
                channelNeighbor = nil
                channelAuthorEdge = false
                channelSettling = false
            }
        }
    }

    private func finishChannel(at target: DYTab) {
        playbackSuspended = true
        Task { @MainActor in
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                tab = target
                channelFraction = 0
                channelNeighbor = nil
                channelAuthorEdge = false
                channelSettling = false
            }
            playbackSuspended = false
        }
    }

    @ViewBuilder
    private var feedArea: some View {
        ZStack(alignment: .top) {
            GeometryReader { geo in
                let width = geo.size.width
                ZStack(alignment: .topLeading) {
                    ForEach(shownChannels, id: \.self) { channel in
                        channelPage(channel)
                            .frame(width: width, height: geo.size.height)
                            .offset(x: channelOffset(channel, width: width))
                            .allowsHitTesting(channel == tab && !channelSettling)
                    }
                }
                .frame(width: width, height: geo.size.height, alignment: .topLeading)
                .clipped()
            }
            .ddOnGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                if width > 1 { channelWidth = width }
            }
            if let t = feed.toast {
                Text(t).font(.footnote.weight(.medium)).foregroundStyle(DDPalette.textPrimary)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .ddSystemGlassStatic(in: .capsule)
                    .frame(maxHeight: .infinity, alignment: .center)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("douyin.toast")
            }
            #if DEBUG
            // UI 测试锚点：当前视频 id / 当前锁定倍速
            Text(currentID ?? "-").font(.caption2).opacity(0.01)
                .accessibilityIdentifier("douyin.currentID")
                .allowsHitTesting(false)
            Text(String(format: "%g", playbackRate)).font(.caption2).opacity(0.01)
                .accessibilityIdentifier("douyin.rate")
                .allowsHitTesting(false)
            DYRefreshProbeAnchor()
            #endif
        }
        .overlay(alignment: .top) {
            GeometryReader { header in
                let headerInsets = compactDuoHeader && showComments ? compactHeaderInsets : insets
                // This is a sibling of the pager, never a child of a video page.
                topBar
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity)
                .buttonStyle(.plain)
                .foregroundStyle(DDPalette.onMedia)
                .padding(.horizontal, DDBackButtonMetrics.leading + (sidePanelOpen && !compactDuoHeader ? 0 : max(headerInsets.leading, headerInsets.trailing,
                    hingeClosed && !showComments ? DYDuoMetrics.trailingOcclusionInset(header,
                        pane: CGRect(x: 0, y: 0, width: header.size.width, height: 96)) : 0)))
                // The adjacent pane owns the horizontal status bar in landscape.
                .padding(.top, anchorsHeaderToWindow ? 8 : headerTopInset + DDBackButtonMetrics.topFromSafeTop)
                .background {
                    LinearGradient(colors: [.black.opacity(0.42), .clear], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .top).allowsHitTesting(false)
                }
                .offset(y: anchorsHeaderToWindow ? -header.frame(in: .global).minY : 0)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("douyin.feed.header")
                // 概念模式顶栏同经典（关注 / 推荐 / 直播 / 搜索）
                .opacity(cleanScreen || liveRoomOpen || presentsLandscapeComments ? 0 : 1)
                .allowsHitTesting(!cleanScreen && !liveRoomOpen && !(compactDuoHeader && showComments))
                .accessibilityHidden(cleanScreen || liveRoomOpen || presentsLandscapeComments)
            }
            .ignoresSafeArea(.container, edges: anchorsHeaderToWindow ? .top : [])
        }
        // The video and bottom chrome reach the physical screen; add the actual
        // home-indicator inset once, inside each page, rather than twice.
        .ignoresSafeArea(.container)
        .ddOnChange(of: tab) { _, t in
            // 经典界面的清屏状态也跟着重置，进关注一定看得见按钮。
            if t == .follow { cleanScreen = false }
            // 关注流复用同一个预热池，切过去不清；只有进直播才收掉短视频播放器。
            if t == .follow { immersiveState.on = false }
            if t == .recommend { focusCurrent() } else if t == .live { preloader.clear() }
            if t != .live {
                live.stop()
                // 从横屏直播间直接切走也要回竖屏，别把直播间的方向锁带到推荐页。
                if DYLiveOrientation.shared.landscape { DYLiveOrientation.shared.exit() }
            }
        }
        .ddOnChange(of: live.entered) { _, entered in
            guard !entered, liveFromFeed else { return }
            liveFromFeed = false
            DYLiveModel.log("DDFEEDLIVE back to recommend")
            if tab == .live { selectTab(.recommend) }
        }
        .ddOnChange(of: tab) { _, t in if t != .live { liveFromFeed = false } }
        // 沉浸模式（底栏按钮或更多菜单）同时藏时间 / 信号（根视图按 DDStatusBarPolicy 藏）
        .ddOnChange(of: statusBarImmersive, initial: true) { _, on in DDStatusBarPolicy.shared.immersive = on }
        .onDisappear { DDStatusBarPolicy.shared.immersive = false }
        .ddNavigationDestination(item: Binding(get: { supportsSidePanel ? nil : authorTarget }, set: { if !supportsSidePanel { authorTarget = $0 } })) { a in
            DYAuthorScreen(bridge: bridge, author: a, onWeb: { u in web = DYWebTarget(url: u) },
                           onWorkPresentationChange: { authorWorkOpen = $0 })
                .navigationBarBackButtonHidden()
        }

    }

    /// 第十四轮追加：顶栏除左上角界面模式按钮不动，其他全部去掉（推荐/直播文字与右上角搜索去掉，
    /// 搜索走底栏可拖动搜索圆钮）；主页默认为推荐，朋友/直播由搜索扇形直达。
    private var topBar: some View {
        // 布局按钮已下放底栏胶囊（我的后面）；左上角只留沉浸页返回
        Group {
            if let onBackHome {
                Button { onBackHome() } label: {
                    Image(systemName: "chevron.backward")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(DDPalette.onMedia)
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                        .ddSystemGlassStatic(in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("返回首页")
                .accessibilityIdentifier("douyin.layout.backHome")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .ddOnGeometryChange(for: CGRect.self) { $0.frame(in: .named("\(DDBrand.id).feed")) } action: { topChrome = $0 }
        .themeShadow(.mediaLabel)
    }

    @ViewBuilder
    private func channelPage(_ channel: DYTab) -> some View {
        let audible = channel == tab && !playbackSuspended
        let interactive = channel == tab
        switch channel {
        case .live:
            DYLiveFeed(bridge: bridge, model: live, onWeb: { u in web = DYWebTarget(url: u) },
                       active: audible && web == nil && !overlayOpen,
                       topChrome: topChrome, screenInsets: insets,
                       onChannelDrag: interactive ? { dx, width in applyChannelDrag(translation: dx, width: width) } : nil,
                       onChannelDragEnd: interactive ? { dx, predicted, width, cancelled in
                           endChannelDrag(translation: dx, predicted: predicted, width: width, cancelled: cancelled)
                       } : nil,
                       onExitRoom: onExitLiveRoom ?? onBackHome)
        case .follow:
            DYFollowFeed(bridge: bridge, insets: insets, active: audible && web == nil && !overlayOpen,
                         sharedPreloader: preloader,
                         onAuthor: { a in authorTarget = a.author },
                         onLogin: { showAppLogin = true },
                         onToast: { showToast($0) },
                         onComments: { item in
                             visibleVideo = item
                             authorTarget = nil
                             showComments = true
                         },
                         onShowRecommendations: { selectTab(.recommend) },
                         retainedList: followList,
                         preservedSelection: $followCurrentID,
                         onChannelDrag: interactive ? { dx, width in applyChannelDrag(translation: dx, width: width) } : nil,
                         onChannelDragEnd: interactive ? { dx, predicted, width, cancelled in
                             endChannelDrag(translation: dx, predicted: predicted, width: width, cancelled: cancelled)
                         } : nil)
        case .recommend:
            recommendArea(audible: audible, interactive: interactive)
        }
    }

    @ViewBuilder
    private func recommendArea(audible: Bool, interactive: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if feed.items.isEmpty {
                VStack(spacing: WuWeiDesign.Spacing.md) {
                    if let e = feed.error {
                        Text(e).font(.footnote).multilineTextAlignment(.center)
                            .foregroundStyle(DDPalette.textSecondary)
                        HStack {
                            Button("重试") { Task { await retryEmptyRecommendations() } }
                                .ddGlassButton()
                            Button("打开网页版") { web = DYWebTarget(url: DouyinWeb.home) }
                                .ddGlassButton()
                        }
                        DYHashtagFilterButton(tags: []).ddGlassButton()
                    } else {
                        ProgressView().tint(DDPalette.textPrimary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                // 四种界面共用同一个分页器（含「更快」收尾），见 DYFeedPager.swift
                DYFeedPager(items: feed.items, currentID: $currentID, scrollID: $scrollID,
                            userScrolling: $userScrolling, scrollEndTask: $scrollEndTask,
                            pageAxes: [.horizontal, .vertical]) { item, isCurrentItem in
                    if let live = item.live {
                        DYFeedLivePage(item: item, live: live,
                                       isCurrent: audible && isCurrentItem && web == nil && !overlayOpen && !showSettings,
                                       insets: insets, onEnter: { enterFeedLive($0) },
                                       onEnded: { dropEndedLive(item.id) })
                    } else {
                        page(for: item, isCurrentItem: isCurrentItem, audible: audible, interactive: interactive)
                    }
                }
            }
        }
    }

    /// 推荐里刷到的直播 → 切到「直播」频道并直接进这一间（直播间页带弹幕、商品）
    private func enterFeedLive(_ room: DYLiveRoom) {
        liveFromFeed = true
        selectTab(.live)
        live.open(room)
    }

    /// 单页构造拆成独立函数：参数太多，写在 ForEach 里会让类型检查超时。
    private func page(for item: DYAweme, isCurrentItem: Bool, audible: Bool, interactive: Bool) -> some View {
        let active = audible && isCurrentItem && web == nil && !overlayOpen && !showSettings
        return DYVideoPage(item: item,
                           isCurrent: active,
                           insets: insets,
                           resume: resume[item.id],
                           liked: feed.liked.contains(item.id),
                           collected: feed.collected.contains(item.id),
                           onLike: { toggleLike(item.id, force: nil) },
                           onCollect: { toggleCollect(item.id) },
                           onDoubleTap: { toggleLike(item.id, force: true) },
                           onComments: { authorTarget = nil; showComments.toggle() },
                           onAuthor: { showComments = false; authorTarget = item.author },
                           onSavePosition: { resume[item.id] = $0; saveSession() },
                           preloader: preloader,
                           bridge: bridge,
                           onToast: { showToast($0) },
                           onDislike: { dislike(item.id) },
                           onEnded: { playNext(after: item.id) },
                           // 双击视频顶部 = 刷新拉新一批（同再点已选推荐：提示/失败保留/成功换新批）
                           onDoubleTapTop: active ? { tapChannel(.recommend) } : nil,
                           onShowFollowing: interactive ? nil : { selectTab(.follow) },
                           onChannelDrag: interactive ? { dx, width in applyChannelDrag(translation: dx, width: width) } : nil,
                           onChannelDragEnd: interactive ? { dx, predicted, width, cancelled in
                               endChannelDrag(translation: dx, predicted: predicted, width: width, cancelled: cancelled)
                           } : nil)
            .equatable()
            .environment(\.dyOfflineVideoPlayback, offlinePlaybackContext(for: item))
            .environment(\.dyPiPChain, DYPiPChain.Hooks(next: { await pipNext(after: $0) }, settle: { pipSettle($0, $1) }))
    }

    /// 经典顶栏「更多」：大画面铺满 / 静音 / 听书 / 自动连播在表层，其余全在设置页（刷新推荐 / 弹幕 / 界面不在这里重复）。
    @ViewBuilder
    private var moreExtrasMenu: some View {
        Section {
            if DYVideoFit.showsLabeledControl(on: .classicMore) {
                Toggle(isOn: DYActionHUD.announcing($autoFit, DYVideoFit.title)) {
                    Label(DYVideoFit.title, systemImage: "arrow.up.left.and.arrow.down.right")
                }
                .accessibilityIdentifier(DYVideoFit.moreIdentifier)
            }
            Toggle(isOn: DYActionHUD.announcing($muted, "静音")) { Label("静音", systemImage: "speaker.slash") }
                .accessibilityIdentifier("douyin.quick.muted")
            Toggle(isOn: DYActionHUD.announcing($bgPlay, "听书")) { Label("听书模式（后台播放）", systemImage: "headphones") }
                .accessibilityIdentifier("douyin.quick.bgplay")
            Toggle(isOn: DYActionHUD.announcing($autoNext, "连播")) { Label("自动连播", systemImage: "play.square.stack") }
                .accessibilityIdentifier("douyin.quick.autonext")
            DYOrientationLockMenu()
        }
        Section { DYSettingsButton() }
    }

}

private extension Double {
    func clamped(_ lo: Double, _ hi: Double) -> Double { Swift.min(Swift.max(self, lo), hi) }
}

/// 本地缓存源解析盒子（引用类型）：body 每轮重算不再同步查盘。
/// 以前两套视频页 body 里直接 DYVideoCache.localURL / offlinePlayback.localURL()，
/// 每次重算（换条、点赞、弹幕到货、进度相关状态变化……）都对挂载的几页各做一次
/// FileManager.fileExists 主线程同步 stat。源地址本来就该在页面生命周期内固定，
/// 按条 id 只解析一次，换条才重查；下载中途完成不中途换源（下次挂载自然走本地）。
final class DYLocalSourceBox {
    private var cachedID: String?
    private var cachedOffline = false
    private var cachedURL: URL?
    private var resolved = false
    func url(for id: String, offline: Bool) -> URL? {
        if resolved, cachedID == id, cachedOffline == offline { return cachedURL }
        cachedID = id
        cachedOffline = offline
        cachedURL = offline ? DYOfflineVideoStore.localURL(id) : DYVideoCache.localURL(id)
        resolved = true
        return cachedURL
    }
}

struct DYUpstreamVideoPage: View {
    @Environment(\.dyStandaloneBackIdentifier) private var backIdentifier
    @Environment(\.dyOfflineVideoPlayback) private var offlinePlayback
    private var usesOfflineFile: Bool { offlinePlayback?.inLibrary == true }
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    private var railWidth: CGFloat { hSize == .compact ? 50 : 54 }
    private var actionColumnWidth: CGFloat { 54 }
    /// 右侧按钮列离底部的额外抬高：横屏矮屏只留一点，否则整列顶出屏幕上沿
    private var actionsLift: CGFloat {
        guard item.images.isEmpty else { return 0 }
        return vSize == .compact ? 8 : 56
    }
    private var chromeSidePadding: CGFloat { 12 }
    // Full-bleed ancestors may report zero safe-area insets. Read the app's
    // foreground key window as a fallback, never a guessed device/rail width.
    private var systemColumnInset: CGFloat {
        let windowInset = DYDuoMetrics.windowRightInset   // 缓存值，body 里别同步问窗口（AttributeGraph 环）
        return max(insets.trailing, windowInset)
    }
    @Environment(\.dyCommentsOpen) private var commentsOpen
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    let item: DYAweme
    let isCurrent: Bool
    let insets: EdgeInsets
    let resume: Double?
    let liked: Bool
    let collected: Bool
    let onLike: () -> Void
    let onCollect: () -> Void
    let onDoubleTap: () -> Void
    /// 双击视频顶部刷新拉新一批（只有推荐流传；不传时顶部双击仍点赞）
    var onDoubleTapTop: (() -> Void)? = nil
    let onComments: () -> Void
    let onSearch: () -> Void
    let onAuthor: () -> Void
    let onSavePosition: (Double) -> Void
    let preloader: DYPreloader
    let bridge: DouyinBridge?
    let onToast: ((String) -> Void)?
    /// 只有推荐流传：关注 / 搜索 / 我的 里不显示「不感兴趣」
    let onDislike: (() -> Void)?
    /// 「更多」菜单末尾追加的条目（消息 / 我的 / 设置），由推荐流注入
    var moreExtras: AnyView = AnyView(EmptyView())
    /// 播完切下一条（「自动连播」打开才生效）
    var onEnded: (() -> Void)? = nil
    var onBack: (() -> Void)? = nil
    @AppStorage("douyin_autoplay_v1") private var autoNext = false
    @AppStorage("douyin_muted_v1") private var muted = false
    @AppStorage("douyin_bg_play_v1") private var bgPlay = false
    @State private var heart = false
    @State private var starBurst = false
    /// 点赞/收藏落点锚：引用盒存全局位置，拖动悬浮菜单不触发整页重绘
    @State private var clusterAnchorBox = DYAnchorBox()
    @State private var pageAnchorBox = DYAnchorBox()
    private func likeCollectTarget(star: Bool) -> CGPoint? {
        DYLikeCollectBurst.target(cluster: clusterAnchorBox.rect, page: pageAnchorBox.rect, star: star)
    }
    @State private var shareCoversOfflineVideo = false
    /// 转发对话框开着没有、分享键在屏幕上的位置（对话框的尖角指着它）
    @State private var showForwardBubble = false
    @State private var shareAnchor: CGRect = .zero
    @State private var saving = false
    @FocusState private var danmakuFocused: Bool
    @StateObject private var dm = DYDanmakuModel()
    @State private var localSource = DYLocalSourceBox()
    @AppStorage(DYVideoFit.preferenceKey) private var autoFit = true
    @AppStorage("douyin_danmaku_v1") private var danmakuOn = true
    @AppStorage("douyin_playback_rate_v1") private var playbackRate = 1.0
    /// 长按加速时右侧按钮/作者区淡出；这些控件按住也能触发加速（见 DYHoldBoost）。
    @StateObject private var boost = DYBoostControl()
    @ObservedObject private var immersive = DYImmersiveState.shared
    @ObservedObject private var playbackVisibility = DYPlaybackVisibility.shared
    private var immersed: Bool { immersive.on && onBack == nil }
    /// 沉浸只在播放时藏界面：暂停后侧栏 / 信息都回来，「更多」位仍是退出沉浸。
    /// 播放器自身的干净画面（duoCleanScreen）仍按 immersed，切暂停不重绑画中画音频。
    private var chromeHidden: Bool { immersed && !playbackVisibility.paused }

    init(item: DYAweme, isCurrent: Bool, insets: EdgeInsets, resume: Double?, liked: Bool, collected: Bool,
         onLike: @escaping () -> Void, onCollect: @escaping () -> Void, onDoubleTap: @escaping () -> Void,
         onComments: @escaping () -> Void, onSearch: @escaping () -> Void, onAuthor: @escaping () -> Void, onSavePosition: @escaping (Double) -> Void,
         preloader: DYPreloader, bridge: DouyinBridge? = nil, onToast: ((String) -> Void)? = nil,
         onDislike: (() -> Void)? = nil, moreExtras: AnyView = AnyView(EmptyView()),
         onEnded: (() -> Void)? = nil, onBack: (() -> Void)? = nil,
         onDoubleTapTop: (() -> Void)? = nil) {
        self.item = item; self.isCurrent = isCurrent; self.insets = insets; self.resume = resume
        self.liked = liked; self.collected = collected
        self.onLike = onLike; self.onCollect = onCollect; self.onDoubleTap = onDoubleTap
        self.onComments = onComments; self.onSearch = onSearch; self.onAuthor = onAuthor; self.onSavePosition = onSavePosition
        self.preloader = preloader; self.bridge = bridge; self.onToast = onToast
        self.onDislike = onDislike
        self.moreExtras = moreExtras
        self.onEnded = onEnded
        self.onBack = onBack
        self.onDoubleTapTop = onDoubleTapTop
    }

    var body: some View {
        let fg = theme.media.onMedia.color(for: scheme)
        ZStack(alignment: .bottomLeading) {
            if item.images.isEmpty,
               let source = usesOfflineFile ? localSource.url(for: item.id, offline: true) : item.play.flatMap(URL.init(string:)) {
                // 只用「整条缓存」或「在线流」：不再走头部缓存 + 接续（那一下切换必然闪/卡）
                // 注意：不要拿「预存的第一段」起播——半截 MP4 的样本表指向文件尾，
                // AVFoundation 会直接报 -11828（实测长横屏视频因此黑屏 14–28 秒）。
                // 长视频：整条缓存好了本地播，没缓存好就走重定向地址流播（1–2 秒起播）。
                let url = usesOfflineFile ? source : (localSource.url(for: item.id, offline: false) ?? source)
                // 复用影库播放器：横滑快进（带预览缩略图）、双击、长按 2 倍速、竖滑切视频、底部可拖进度条、VLC 兜底
                DYDanmakuFed(feed: dm.feed, enabled: danmakuOn) { danmaku in
                    PlayerPage.external(id: item.id, title: item.desc, url: url, durationSec: item.duration,
                                        isActive: isCurrent && !shareCoversOfflineVideo, topInset: insets.top, bottomInset: insets.bottom,
                                        resumePosition: resume, compactChrome: true,
                                        preparedPlayer: usesOfflineFile ? nil : { preloader.take(item.id) },
                                        returnPlayer: usesOfflineFile ? nil : { preloader.giveBack(item.id, $0) },
                                        onEnded: autoNext ? onEnded : nil,
                                        onDoubleTap: {
                                            onDoubleTap()
                                            heart = true
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { heart = false }
                                        },
                                        onDoubleTapTop: onDoubleTapTop,
                                        onSavePosition: onSavePosition, onClose: {}, fillWidth: autoFit,
                                        onFillWidthChange: { autoFit = $0 },
                                        danmaku: danmaku,
                                        altURL: usesOfflineFile ? nil : source,
                                        quality: item.q,
                                        fastURL: usesOfflineFile ? nil : item.playFast.flatMap(URL.init(string:)),
                                        posterURL: usesOfflineFile ? nil : item.cover.flatMap(URL.init(string:)),
                                        videoAspect: item.height > 0 ? item.width / item.height : 0,
                                        headEndSeconds: nil,
                                        continuationURL: nil,
                                        boost: boost)
                        .environment(\.duoCleanScreen, immersed)
                }
            } else if usesOfflineFile {
                DDContentUnavailableView("这个离线视频已移除", systemImage: "airplane")
            } else {
                // 图集也要有背景音乐（原来只翻图、没声音）
                DYImageGallery(images: item.images,
                               mediaAspect: item.videoAspect,
                               liveVideos: item.liveVideos ?? [],
                               musicURL: item.musicURL.flatMap(URL.init(string:)),
                               isActive: isCurrent,
                               muted: muted,
                               topReserve: DYVideoFit.mediaTopReserve(safeTop: insets.top),
                               bottomReserve: DYVideoFit.mediaBottomReserve(safeBottom: insets.bottom),
                               onDoubleTap: {
                                   onDoubleTap()
                                   heart = true
                                   DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { heart = false }
                               },
                               onDoubleTapTop: onDoubleTapTop)
            }

            if heart {
                DYLikeCollectBurst(star: false, target: likeCollectTarget(star: false))
            }
            if starBurst {
                DYLikeCollectBurst(star: true, target: likeCollectTarget(star: true))
            }

            if commentsOpen {
                // 评论打开：视频上的按钮 / 信息全部收起，评论在最顶层
            } else {
                HStack(alignment: .bottom, spacing: 12) {
                    info(fg).opacity(chromeHidden ? 0 : 1).allowsHitTesting(!chromeHidden)
                    Spacer(minLength: 0)
                    actions(fg)
                        .offset(x: DYDuoMetrics.actionRailHorizontalOffset(
                            isRegular: hSize == .regular, trailingInset: systemColumnInset,
                            columnWidth: actionColumnWidth, outerPadding: chromeSidePadding,
                            opticalLeadingInset: theme.media.expandedRailOpticalInset))
                        .modifier(DYRailReservedNudge())
                        // 直板机右侧列贴近屏幕边缘；Duo 外屏保持原来的 -9 内收
                        .offset(x: hSize == .compact && DYDuoMetrics.isDuoHardware ? -9 : 0)
                        .padding(.bottom, actionsLift)
                }
                .padding(.horizontal, chromeSidePadding)
                .padding(.bottom, DYVideoFit.infoBottomPadding(safeBottom: insets.bottom, bottomBar: 0))
                .opacity(boost.boosting ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: boost.boosting)
            }
        }
        .ddOnGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pageAnchorBox.rect = $0 }
        .overlay(alignment: .bottom) {
            if dm.showInput {
                DYDanmakuBar(model: dm, focused: $danmakuFocused, onSend: sendDanmaku).padding(.bottom, max(insets.bottom, 12) + 6)
            }
        }
        .ddSensoryFeedback(.impact(weight: .light), trigger: liked) { old, new in !old && new }
        .ddOnChange(of: liked) { old, new in
            if !old && new && isCurrent && !heart {
                heart = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { heart = false }
            }
        }
        .ddOnChange(of: collected) { old, new in
            if !old && new && isCurrent {
                starBurst = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { starBurst = false }
            }
        }
        .modifier(DYForwardBubblePresentation(item: item, isPresented: $showForwardBubble, anchor: shareAnchor,
                                              fromOfflineLibrary: usesOfflineFile,
                                              onlineActionsAllowed: offlinePlayback?.onlineActionsAllowed != false))
        // 触控板操作栏只有 Duo 半折叠用得上：普通机型不构造这份 AnyView 副本，
        // 以前当前页每轮 body 都把整列按钮再建一遍喂给没人读的 preference
        .preference(key: DYTouchpadActionsKey.self, value: DYDuoMetrics.isDuoHardware && isCurrent && onBack == nil ? DYTouchpadActions(id: item.id, view: AnyView(actions(fg))) : nil)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: heart)
        .ddOnChange(of: isCurrent) { _, c in
            if !c { dm.showInput = false; showForwardBubble = false }
            if c, onBack == nil { DYBoostRouter.shared.adopt(boost) }
        }
        .onAppear { if isCurrent, onBack == nil { DYBoostRouter.shared.adopt(boost) } }
        // 弹幕：轮到这条时才拉（一次拉整条视频的）——共用 DYDanmakuModel
        .task(id: isCurrent) { await dm.load(item, isCurrent: isCurrent, bridge: bridge) }
    }

    private func sendDanmaku() {
        Task { if await dm.send(item, bridge: bridge, onToast: onToast) { danmakuFocused = false } }
    }

    /// 加入稍后再看。抖音确认了才提示成功。
    private func addWatchLater() {
        guard let bridge else { return }
        Task {
            do {
                switch try await bridge.addWatchLater(item.id) {
                case .ok: onToast?("已加入稍后再看")
                case .notLoggedIn: onToast?("抖音未登录")
                case .failed(let why): onToast?("没加进去：" + why)
                }
            } catch { onToast?("没加进去：" + error.localizedDescription) }
        }
    }

    private func save() {
        guard !saving else { return }
        saving = true
        onToast?("正在保存…")
        Task {
            do {
                try await DYSaver.save(item, fromOfflineLibrary: usesOfflineFile)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onToast?(item.images.isEmpty ? "视频已保存到相册" : "图集已保存到相册")
            } catch {
                onToast?("保存失败：\(error.localizedDescription)")
            }
            saving = false
        }
    }

    /// 小红书式左下信息区：头像 + 昵称 + 红色「关注」胶囊，下面文案 / 音乐
    private func info(_ fg: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            // 博主名上面一排：小黄车
            if let product = item.product {
                HStack(spacing: 8) {
                    DYProductPill(product: product, foreground: fg)
                }
                // 直板机横屏时这一行贴左缘，正好压在灵动岛上：相交就整行往屏内让开
                .modifier(DYIslandSideAvoid())
            }
            HStack(spacing: 8) {
                Button(action: { if !boost.blocksTap { onAuthor() } }) {
                    HStack(spacing: 8) {
                        CachedAsyncImage(url: item.author.avatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 144) { img in
                            img.resizable().scaledToFill()
                        } placeholder: { theme.media.chromeFill.color(for: scheme) }
                        .frame(width: 34, height: 34)
                        .clipShape(Circle())
                        .overlay(Circle().stroke(fg.opacity(0.9), lineWidth: 1))
                        .overlay(alignment: .bottomTrailing) {
                            // 已关注：绿色对勾；未关注：红色加号。follow_status > 0 即已关注（互关为 2）。
                            let followed = (item.author.follow ?? 0) > 0
                            DYAuthorFollowMark(followed: followed)
                                .offset(x: 3, y: 3)
                                .accessibilityIdentifier(followed ? "douyin.author.followed" : "douyin.author.notfollowed")
                        }
                        Text(item.author.name).font(.subheadline.weight(.semibold)).foregroundStyle(fg).lineLimit(1)
                    }
                }
                .buttonStyle(.plain)
                .modifier(DYHoldBoost(control: boost))
                .accessibilityIdentifier("douyin.author")
            }
            DYWorkMetadataText(item: item, active: isCurrent)
                .font(.subheadline)
                .foregroundStyle(fg.opacity(0.78))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if !item.desc.isEmpty {
                DYExpandableTitle(text: item.desc, foreground: fg,
                                  secondary: theme.media.onMediaSecondary.color(for: scheme),
                                  hashtagNames: item.hashtagNames ?? [], active: isCurrent)
            }
            if !item.music.isEmpty {
                Label(item.music, systemImage: "music.note")
                    .font(.caption).lineLimit(1)
                    .foregroundStyle(DDPalette.textSecondary)
            }
        }
        .themeShadow(.mediaLabel)
    }

    /// 点开的视频（搜索、博主主页、我的、消息）的返回键：清透白玻璃圆钮
    private func backButton(_ fg: Color, _ onBack: @escaping () -> Void) -> some View {
        Button(action: onBack) {
            Image(systemName: "chevron.backward")
                .font(.title2.weight(.medium))
                .foregroundStyle(DDPalette.textPrimary)
                .frame(width: DYRailCapsule.width, height: DYRailCapsule.width)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .ddMediaGlassCircle()   // 清透白玻璃，与扇形外圈同口径
        .frame(width: DYRailCapsule.width, height: DYRailCapsule.width)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("返回上一层")
        .accessibilityIdentifier(backIdentifier)
    }

    private func actions(_ fg: Color) -> some View {
        VStack(spacing: theme.media.actionGroupSpacing) {
            if let onBack { backButton(fg, onBack) }
            if immersed {
                DYImmersiveExitButton(tint: fg) { withAnimation(.easeOut(duration: 0.2)) { immersive.on = false } }
            } else {
                // 视频悬浮菜单（与经典页共用）：中心作者头像，半包围自上而下
                // 点赞/评论/收藏/转发；菜单状态在组件内，点按滑动不重算整页。
                DYVideoInteractionCluster(
                    authorName: item.author.name,
                    avatarURL: item.author.avatar.flatMap(URL.init(string:)),
                    liked: liked, collected: collected,
                    diggCount: item.stats.digg + (liked ? 1 : 0),
                    commentCount: item.stats.comment,
                    collectCount: item.stats.collect + (collected ? 1 : 0),
                    shareCount: item.stats.share,
                    isActive: isCurrent && !commentsOpen,
                    blocksTap: { boost.blocksTap },
                    onAuthor: { if !boost.blocksTap { onAuthor() } },
                    onLike: onLike, onComments: onComments, onCollect: onCollect,
                    onShare: { DYForwardBubblePresentation.set($showForwardBubble, true) },
                    onScrubBegan: { boost.end() },
                    onPrefetchComments: { if let bridge { DYCommentMemory.shared.prefetch(item.id, bridge: bridge) } },
                    landingIndex: heart ? 0 : (starBurst ? 2 : nil),
                    onAnchorChange: { shareAnchor = $0; clusterAnchorBox.rect = $0 })
                    .opacity(chromeHidden ? 0 : 1)
                    .allowsHitTesting(!chromeHidden)
                    .accessibilityHidden(chromeHidden)
            }
        }
    }

}

@available(iOS 27.1, *)
@available(iOS 27.1, *)
struct DYClassicVideoPage: View {
    @Environment(\.dyOpenSearch) private var environmentSearch
    @Environment(\.dyOfflineVideoPlayback) private var offlinePlayback
    @Environment(\.dyOpenSettings) private var openSettings
    private var usesOfflineFile: Bool { offlinePlayback?.inLibrary == true }
    @Environment(\.duoCleanScreen) private var cleanScreen
    @Environment(\.duoSystemBars) private var systemBars
    @Environment(\.toolbarVerticalEdge) private var verticalBarEdge
    @Environment(\.dyClassicBottomBar) private var bottomBar
    @Environment(\.duoInlineVideoNavigation) private var inlineNavigation
    @Environment(\.dyStacksLandscapeComments) private var stacksLandscapeComments
    @Environment(\.dyHingeClosed) private var hingeClosed
    @Environment(\.displayScale) private var displayScale
    @Environment(\.duoVisibleVideo) private var visibleVideo
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    private var railWidth: CGFloat { hSize == .compact ? 50 : 54 }
    private var chromeSidePadding: CGFloat { 12 }
    // Full-bleed ancestors can report zero insets; use the containing window as a fallback.
    // 读缓存值（同默认界面）：以前 body 每轮同步扫 connectedScenes/windows 找 keyWindow，
    // 既贵又有 AttributeGraph 环的风险（见 DYDuoMetrics.windowSafeTop 的注释）。
    private var systemColumnInset: CGFloat {
        max(insets.trailing, DYDuoMetrics.windowRightInset)
    }
    private var mediaBottomInset: CGFloat {
        // A vertical system toolbar already occupies the side column. After
        // rotation DDNavStack can retain its previous bottom-bar inset;
        // only the physical home-indicator inset belongs below this video.
        bottomBar > 0 ? bottomBar + 4
            : systemBars && verticalBarEdge != nil ? DYDuoMetrics.windowBottomInset : insets.bottom
    }
    private var contentInsets: EdgeInsets {
        guard systemBars else { return EdgeInsets() }
        let left = DYDuoMetrics.windowLeftInset   // 缓存值，body 里别同步问窗口（AttributeGraph 环）
        // The 24 pt edge tuck is for the trailing Duo column. Restore the
        // complete system bottom inset when tabs become horizontal in portrait.
        let bottom = bottomBar > 0 ? 0 : verticalBarEdge == nil && !inlineNavigation ? min(insets.bottom, 24) : 0
        if bottomBar > 0 { return EdgeInsets(top: 0, leading: max(insets.leading, left), bottom: 0, trailing: 0) }
        return EdgeInsets(top: 0, leading: max(insets.leading, left),
                          bottom: bottom, trailing: inlineNavigation ? 0 : max(systemColumnInset, railWidth + chromeSidePadding))
    }
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dyExpandVideoCaption) private var expandVideoCaption
    @Environment(\.dyInlineCommentVisible) private var inlineCommentVisible
    let item: DYAweme
    let isCurrent: Bool
    let insets: EdgeInsets
    let resume: Double?
    let liked: Bool
    let collected: Bool
    let onLike: () -> Void
    let onCollect: () -> Void
    let onDoubleTap: () -> Void
    /// 双击视频顶部刷新拉新一批（只有推荐流传；不传时顶部双击仍点赞）
    var onDoubleTapTop: (() -> Void)? = nil
    let onComments: () -> Void
    var onSearch: (() -> Void)? = nil
    let onAuthor: () -> Void
    let onSavePosition: (Double) -> Void
    let preloader: DYPreloader
    let bridge: DouyinBridge?
    let onToast: ((String) -> Void)?
    /// 只有推荐流传：关注 / 搜索 / 我的 里不显示「不感兴趣」
    let onDislike: (() -> Void)?
    /// 播完切下一条（「自动连播」打开才生效）
    var onEnded: (() -> Void)? = nil
    var onShowFollowing: (() -> Void)? = nil
    var onNavigateLeft: (() -> Void)? = nil
    var onChannelDrag: ((CGFloat, CGFloat) -> Void)? = nil
    var onChannelDragEnd: ((CGFloat, CGFloat, CGFloat, Bool) -> Void)? = nil
    /// 已裁成圆形的头像（只在头像加载完时画一次；以前每次 body 重算都重画两遍，滑动时主线程掉帧）
    @State private var authorImage: UIImage?
    @State private var followedOverride: Bool?
    @State private var followBusy = false
    private var authorFollowed: Bool { followedOverride ?? ((item.author.follow ?? 0) > 0) }
    private var followStates: AnyPublisher<[String: Bool], Never> {
        bridge?.$authorFollowStates.eraseToAnyPublisher() ?? Just([:]).eraseToAnyPublisher()
    }
    @Environment(\.ddScale) private var ui
    @AppStorage("douyin_autoplay_v1") private var autoNext = false
    @State private var heart = false
    @State private var starBurst = false
    /// 点赞/收藏落点锚：引用盒存全局位置，拖动悬浮菜单不触发整页重绘
    @State private var clusterAnchorBox = DYAnchorBox()
    @State private var pageAnchorBox = DYAnchorBox()
    private func likeCollectTarget(star: Bool) -> CGPoint? {
        DYLikeCollectBurst.target(cluster: clusterAnchorBox.rect, page: pageAnchorBox.rect, star: star)
    }
    @State private var showShare = false
    @State private var showOptions = false
    @FocusState private var danmakuFocused: Bool
    @StateObject private var dm = DYDanmakuModel()
    @State private var localSource = DYLocalSourceBox()
    @AppStorage(DYVideoFit.preferenceKey) private var autoFit = true
    @AppStorage("douyin_danmaku_v1") private var danmakuOn = true
    /// 右侧控制区按住任何位置都加速（对齐抖音）：它们盖在手势层之上或在系统栏里，由这个对象转给播放器。
    @StateObject private var boost = DYBoostControl()

    init(item: DYAweme, isCurrent: Bool, insets: EdgeInsets, resume: Double?, liked: Bool, collected: Bool,
         onLike: @escaping () -> Void, onCollect: @escaping () -> Void, onDoubleTap: @escaping () -> Void,
         onComments: @escaping () -> Void, onSearch: (() -> Void)? = nil, onAuthor: @escaping () -> Void, onSavePosition: @escaping (Double) -> Void,
         preloader: DYPreloader, bridge: DouyinBridge? = nil, onToast: ((String) -> Void)? = nil,
         onDislike: (() -> Void)? = nil,
         onEnded: (() -> Void)? = nil,
         onShowFollowing: (() -> Void)? = nil, onNavigateLeft: (() -> Void)? = nil,
         onChannelDrag: ((CGFloat, CGFloat) -> Void)? = nil,
         onChannelDragEnd: ((CGFloat, CGFloat, CGFloat, Bool) -> Void)? = nil,
         onDoubleTapTop: (() -> Void)? = nil) {
        self.item = item; self.isCurrent = isCurrent; self.insets = insets; self.resume = resume
        self.liked = liked; self.collected = collected
        self.onLike = onLike; self.onCollect = onCollect; self.onDoubleTap = onDoubleTap
        self.onDoubleTapTop = onDoubleTapTop
        self.onComments = onComments; self.onSearch = onSearch; self.onAuthor = onAuthor; self.onSavePosition = onSavePosition
        self.preloader = preloader; self.bridge = bridge; self.onToast = onToast
        self.onDislike = onDislike
        self.onEnded = onEnded
        self.onShowFollowing = onShowFollowing
        self.onNavigateLeft = onNavigateLeft
        self.onChannelDrag = onChannelDrag
        self.onChannelDragEnd = onChannelDragEnd
    }

    var body: some View {
        let fg = theme.media.onMedia.color(for: scheme)
        ZStack(alignment: .bottomLeading) {
            if item.images.isEmpty,
               let source = usesOfflineFile ? localSource.url(for: item.id, offline: true) : item.play.flatMap(URL.init(string:)) {
                // 只用「整条缓存」或「在线流」：不再走头部缓存 + 接续（那一下切换必然闪/卡）
                // 注意：不要拿「预存的第一段」起播——半截 MP4 的样本表指向文件尾，
                // AVFoundation 会直接报 -11828（实测长横屏视频因此黑屏 14–28 秒）。
                // 长视频：整条缓存好了本地播，没缓存好就走重定向地址流播（1–2 秒起播）。
                let url = usesOfflineFile ? source : (localSource.url(for: item.id, offline: false) ?? source)
                // 复用播放器：左右切换作者/关注、双击点赞、分区长按、竖滑切视频、底部拖动进度及 VLC 兜底
                DYDanmakuFed(feed: dm.feed, enabled: danmakuOn) { danmaku in
                    PlayerPage.external(id: item.id, title: item.desc, url: url, durationSec: item.duration,
                                        isActive: isCurrent, topInset: insets.top, bottomInset: mediaBottomInset + (bottomBar > 0 ? 14 : 0),
                                        resumePosition: resume, compactChrome: true,
                                        preparedPlayer: usesOfflineFile ? nil : { preloader.take(item.id) },
                                        returnPlayer: usesOfflineFile ? nil : { preloader.giveBack(item.id, $0) },
                                        onEnded: autoNext ? onEnded : nil,
                                        onDoubleTap: {
                                            onDoubleTap()
                                            heart = true
                                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { heart = false }
                                        },
                                        onDoubleTapTop: onDoubleTapTop,
                                        onSavePosition: onSavePosition, onClose: {}, fillWidth: autoFit,
                                        onFillWidthChange: { autoFit = $0 },
                                        danmaku: danmaku,
                                        altURL: usesOfflineFile ? nil : source,
                                        quality: item.q,
                                        fastURL: usesOfflineFile ? nil : item.playFast.flatMap(URL.init(string:)),
                                        posterURL: usesOfflineFile ? nil : item.cover.flatMap(URL.init(string:)),
                                        videoAspect: item.videoAspect,
                                        headEndSeconds: nil,
                                        continuationURL: nil,
                                        // 原版分工（docs/ui-modes.md）：经典模式横滑切频道，默认/简洁/极简横滑快进快退，
                                        // 靠调用方传不传 onChannelDrag/onSwipe 决定，手势层不做边缘仲裁。
                                        // 旧模式下线后只剩经典页，滑动快进被带没了；现在推荐流恢复原版快进：
                                        // 不传频道拖动和左右滑导航，整屏横滑走 onSeek（同原版 DYUpstreamVideoPage）。
                                        // 频道切换点顶部标签（tapChannel）不变。独立播放页（搜索/作者/我的，
                                        // onChannelDrag 为 nil）保持原经典行为：左滑进作者、右滑看关注。
                                        onSwipeLeft: onChannelDrag == nil && !cleanScreen ? { (onNavigateLeft ?? onAuthor)() } : nil,
                                        onSwipeRight: onChannelDrag == nil && !cleanScreen ? { onShowFollowing?() } : nil,
                                        onContextMenu: { if !cleanScreen { showOptions = true } },
                                        boost: boost)
                        .environment(\.duoContentInsets, contentInsets)
                        .environment(\.dyUsesClassicVideoLayout, true)
                }
            } else if usesOfflineFile {
                DDContentUnavailableView("这个离线视频已移除", systemImage: "airplane")
            } else {
                // 图集也要有背景音乐（原来只翻图、没声音）
                DYImageGallery(images: item.images,
                               mediaAspect: item.videoAspect,
                               liveVideos: item.liveVideos ?? [],
                               musicURL: item.musicURL.flatMap(URL.init(string:)),
                               isActive: isCurrent,
                               muted: DYGalleryAudio.globalMuted,
                               hidesIndex: cleanScreen,
                               topReserve: cleanScreen ? 0 : DYVideoFit.mediaTopReserve(safeTop: insets.top),
                               bottomReserve: cleanScreen ? 0 : DYDuoMetrics.mediaBottomPadding(mediaBottomInset) + 190,
                               onDoubleTap: {
                                   onDoubleTap()
                                   heart = true
                                   DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { heart = false }
                               },
                               onDoubleTapTop: onDoubleTapTop)
            }

            if heart {
                DYLikeCollectBurst(star: false, target: likeCollectTarget(star: false))
            }
            if starBurst {
                DYLikeCollectBurst(star: true, target: likeCollectTarget(star: true))
            }

            if !cleanScreen && !inlineCommentVisible {
                info(fg)
                    .frame(maxWidth: bottomBar > 0 ? 560 : .infinity, alignment: .leading)
                    .padding(.trailing, bottomBar > 0 ? railWidth + chromeSidePadding * 2 : 0)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, chromeSidePadding)
                    .padding(.leading, contentInsets.leading)
                    .padding(.trailing, contentInsets.trailing)
                    .padding(.bottom, DYVideoFit.infoBottomPadding(safeBottom: insets.bottom, bottomBar: bottomBar))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // 右下角视频悬浮菜单：中心作者头像，半包围点赞/评论/收藏/转发；
            // 不再有右侧竖排功能区，系统竖栏也不再重复挂互动项。
            if !cleanScreen && !inlineCommentVisible && !inlineNavigation {
                DYVideoInteractionCluster(
                    authorName: item.author.name,
                    avatarURL: item.author.avatar.flatMap(URL.init(string:)),
                    liked: liked, collected: collected,
                    diggCount: item.stats.digg + (liked ? 1 : 0),
                    commentCount: item.stats.comment,
                    collectCount: item.stats.collect + (collected ? 1 : 0),
                    shareCount: item.stats.share,
                    isActive: isCurrent,
                    blocksTap: { boost.blocksTap },
                    onAuthor: guardedAuthor,
                    onLike: onLike, onComments: onComments, onCollect: onCollect,
                    onShare: { showShare = true },
                    onScrubBegan: { boost.end() },
                    onPrefetchComments: { if let bridge { DYCommentMemory.shared.prefetch(item.id, bridge: bridge) } },
                    landingIndex: heart ? 0 : (starBurst ? 2 : nil),
                    onAnchorChange: { clusterAnchorBox.rect = $0 })
                    .padding(.trailing, 72)
                    .padding(.bottom, bottomBar > 0 ? bottomBar + 32 : max(insets.bottom, 24) + 48)
            }
        }
        .preference(key: DYTouchpadActionsKey.self,
                    value: DYDuoMetrics.isDuoHardware && isCurrent && !inlineNavigation ? DYTouchpadActions(id: item.id, view: AnyView(actions(DDPalette.textPrimary).padding(.vertical, 8).ddMediaGlassCapsule())) : nil)
        .ddOnGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { pageAnchorBox.rect = $0 }
        .overlay(alignment: .bottom) {
            if dm.showInput { DYDanmakuBar(model: dm, focused: $danmakuFocused, onSend: sendDanmaku).padding(.bottom, max(insets.bottom, 0) + 4) }
        }
        .ddSensoryFeedback(.impact(weight: .light), trigger: liked) { old, new in !old && new }
        .ddOnChange(of: liked) { old, new in
            if !old && new && isCurrent && !heart {
                heart = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { heart = false }
            }
        }
        .ddOnChange(of: collected) { old, new in
            if !old && new && isCurrent {
                starBurst = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { starBurst = false }
            }
        }
        .dyBottomSheet(isPresented: $showShare, kind: .share) {
            DYForwardScreen(item: item, fromOfflineLibrary: usesOfflineFile,
                            onlineActionsAllowed: offlinePlayback?.onlineActionsAllowed != false)
        }
        .dyBottomSheet(isPresented: $showOptions, kind: .options) {
            DYVideoOptionsPanel(onDislike: onDislike, onSendDanmaku: bridge == nil ? nil : {
                dm.showInput = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { danmakuFocused = true }
            }, onWatchLater: bridge == nil ? nil : { addWatchLater() },
            onSettings: usesOfflineFile || openSettings == nil ? nil : {
                // 先让视频设置面板收起，再打开设置页（与发弹幕同样错开时机）
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { openSettings?() }
            })
        }
        .onAppear { if isCurrent { publishVisible() } }
        .ddOnChange(of: isCurrent) { _, active in if active { publishVisible() } }
        // 关注状态只惊动当前页：邻页不跟着每次发布重算，滑成当前页时读最新值补上
        .onReceive(followStates) { states in
            guard isCurrent else { return }
            followedOverride = states[item.author.secUid ?? ""] ?? states[item.author.uid ?? ""]
        }
        .ddOnChange(of: isCurrent) { _, active in
            guard active, let states = bridge?.authorFollowStates else { return }
            followedOverride = states[item.author.secUid ?? ""] ?? states[item.author.uid ?? ""]
        }
        .task(id: item.author.avatar) {
            guard let url = item.author.avatar.flatMap(URL.init(string:)) else { authorImage = nil; return }
            // 预热已按 144px 备好时同步命中，不再走一遍异步加载+状态回写
            if let hit = ImageCache.shared.memoryThumb(url, maxPixel: 144) {
                authorImage = circularAvatar(hit); return
            }
            // 头像只显示 48pt：按 144px 下采样解码，别把原图整张解进内存（预热时已按同尺寸预取）
            let image = await ImageCache.shared.loadThumb(url, maxPixel: 144)
            guard !Task.isCancelled else { return }
            authorImage = image.map(circularAvatar)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: heart)
        .ddOnChange(of: isCurrent) { _, c in if !c { dm.showInput = false } }
        // 弹幕：轮到这条时才拉（一次拉整条视频的）——共用 DYDanmakuModel
        .task(id: isCurrent) { await dm.load(item, isCurrent: isCurrent, bridge: bridge) }
    }

    private func sendDanmaku() {
        Task { if await dm.send(item, bridge: bridge, onToast: onToast) { danmakuFocused = false } }
    }

    /// 只有关注流需要把「当前可见视频」报给根视图（评论/标签用）；推荐流根视图自己有 currentID。
    /// 同一条不重复写，避免翻页时根视图多重算一轮。
    /// 加入稍后再看。抖音确认了才提示成功。
    private func addWatchLater() {
        guard let bridge else { return }
        Task {
            do {
                switch try await bridge.addWatchLater(item.id) {
                case .ok: onToast?("已加入稍后再看")
                case .notLoggedIn: onToast?("抖音未登录")
                case .failed(let why): onToast?("没加进去：" + why)
                }
            } catch { onToast?("没加进去：" + error.localizedDescription) }
        }
    }

    private func publishVisible() {
        guard visibleVideo.wrappedValue?.id != item.id else { return }
        visibleVideo.wrappedValue = item
    }

    /// 作者、文案、元数据、音乐；音乐贴近进度条，作者头像归入互动栏。
    private func info(_ fg: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let product = item.product { DYProductPill(product: product, foreground: fg) }
            Button(action: onAuthor) {
                Text("@" + item.author.name).font(.headline.weight(.bold))
                    .foregroundStyle(fg).lineLimit(1)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("douyin.author")
            if !item.desc.isEmpty {
                DYClassicExpandableTitle(text: item.desc, foreground: fg.opacity(0.9),
                                  secondary: fg.opacity(0.7), hashtagNames: item.hashtagNames ?? [],
                                  active: isCurrent,
                                  onExpand: expandVideoCaption.map { open in { open(item) } })
            }
            DYWorkMetadataText(item: item, active: isCurrent)
                .font(.caption2.weight(.regular))
                .foregroundStyle(fg.opacity(0.62))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if !item.music.isEmpty {
                Label(item.music, systemImage: "music.note")
                    .font(.caption2).lineLimit(1)
                    .foregroundStyle(fg.opacity(0.54))
                    .accessibilityIdentifier("douyin.video.music")
            }
        }
        .themeShadow(.mediaLabel)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.video.info")
    }

    private var authorButton: some View {
        DYAuthorAvatarControl(image: authorImage, name: item.author.name,
                              onAuthor: guardedAuthor, follow: followBadge)
            .frame(width: DYRailCapsule.width)
    }

    private var followBadge: AnyView? {
        guard bridge != nil, !authorFollowed,
              item.author.uid?.isEmpty == false || item.author.secUid?.isEmpty == false else { return nil }
        return AnyView(Button {
            guard !boost.blocksTap else { return }
            Task { await followAuthor() }
        } label: {
            DYAuthorFollowMark(followed: false, busy: followBusy)
            .frame(width: 28, height: 28).contentShape(Circle())
        }
        .buttonStyle(.plain).disabled(followBusy)
        .accessibilityLabel("关注 " + item.author.name)
        .accessibilityIdentifier("douyin.author.followBadge"))
    }

    private func followAuthor() async {
        guard let bridge, !followBusy, !authorFollowed else { return }
        followBusy = true
        defer { followBusy = false }
        do {
            if let failure = try await bridge.followVideoAuthor(item.author) { onToast?(failure) } else { DDRecommendRanker.shared.recordFollow(item) }
        } catch { onToast?("关注失败：" + error.localizedDescription) }
    }

    private func circularAvatar(_ image: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = displayScale
        return UIGraphicsImageRenderer(size: CGSize(width: 36, height: 36), format: format).image { _ in
            let rect = CGRect(x: 1, y: 1, width: 34, height: 34)
            UIBezierPath(ovalIn: rect).addClip()
            let ratio = max(rect.width / max(image.size.width, 1), rect.height / max(image.size.height, 1))
            let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
            image.draw(in: CGRect(x: 18 - size.width / 2, y: 18 - size.height / 2, width: size.width, height: size.height))
            UIColor.white.setStroke()
            UIBezierPath(ovalIn: rect).stroke()
        }.withRenderingMode(.alwaysOriginal)
    }

    /// One set of actions for the current work. Home hosts it above the native
    /// tab selector; standalone work players retain their per-page controls.
    private func actions(_ fg: Color) -> some View {
        VStack(spacing: theme.media.actionItemSpacing) {
            authorButton
            railItem(liked ? "heart.fill" : "heart", DYFormat.count(item.stats.digg + (liked ? 1 : 0)),
                     tint: liked ? theme.status.danger.color(for: scheme) : fg, "douyin.like", onLike)
            railItem("ellipsis.bubble", DYFormat.count(item.stats.comment), tint: fg, "douyin.comments", onComments)
            railItem(collected ? "star.fill" : "star", DYFormat.count(item.stats.collect + (collected ? 1 : 0)),
                     tint: collected ? theme.status.warning.color(for: scheme) : fg, "douyin.collect", onCollect)
            railItem("arrowshape.turn.up.right", DYFormat.count(item.stats.share), tint: fg, "douyin.share") { showShare = true }
        }
        .foregroundStyle(fg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.video.actions")
    }

    /// 长按加速后松手不进作者页。
    private func guardedAuthor() { if !boost.blocksTap { onAuthor() } }

    private func railItem(_ icon: String, _ text: String, tint: Color, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: { if !boost.blocksTap { act() } }) {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.system(size: theme.media.actionGlyphSize, weight: .regular, design: .rounded))
                    .foregroundStyle(tint)
                    .frame(width: 34, height: 34)
                if !text.isEmpty {
                    Text(text).font(.caption2.weight(.medium)).monospacedDigit()
                        .foregroundStyle(DDPalette.textSecondary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(width: DYRailCapsule.width, height: text.isEmpty ? 36 : 50, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel((id == "douyin.like" ? "点赞" : id == "douyin.comments" ? "评论" : id == "douyin.collect" ? "收藏" : "分享") + "，" + text)
        .accessibilityIdentifier(id)
    }

}

/// 视频悬浮菜单：中心只显示作者头像（无加号，轻点进作者主页），
/// 长按半包围展开，自上而下点赞 / 评论 / 收藏 / 转发，滑到松手触发，
/// 展开后也可直接点选；短按拖动移动位置。
/// 流畅度：展开/高亮状态收在组件内，点按滑动只重绘这一簇，
/// 不再惊动整个视频页（播放器/信息/弹幕）整树重算；
/// 外圈用静态玻璃（零逐帧采样）+ 深色底衬，不挂图标/文字阴影；
/// 松手立即触发，不再等释放特效播完。

/// 落点锚引用盒：存全局位置不触发视图失效，拖动悬浮菜单不重绘整页。
final class DYAnchorBox { var rect: CGRect = .zero }

/// 点赞红心 / 收藏黄星特效（洋洋定）：只在「加上」时播，取消不播；
/// 屏幕中央弹出爆开粒子，随后弧线飞入右侧点赞/收藏按钮落点
/// （半包围菜单展开位，落入时该按钮单独弹出露计数并弹跳，见
/// DYVideoInteractionCluster.landingIndex），约 0.9 秒自毁，不卡顿。
struct DYLikeCollectBurst: View {
    let star: Bool
    /// 落点（页面坐标）；量不到锚时为 nil，走右下兜底位
    var target: CGPoint? = nil
    @State private var pop = false
    @State private var fly = false
    @State private var arc = false
    @State private var landed = false

    /// 半包围菜单展开位相对中心头像的偏移（angles 90°/210°、radius 74，
    /// 与 DYFanItemModifier 同公式）：点赞正上方，收藏左下方。
    static func fanOffset(star: Bool) -> CGSize {
        star ? CGSize(width: -64, height: 37) : CGSize(width: 0, height: -74)
    }

    /// 由整簇布局位置 + 页面位置算落点。几何 frame 不含拖动 .offset
    /// 渲染位移，须叠加悬浮菜单存下的拖动位移才是按钮真实位置。
    static func target(cluster: CGRect, page: CGRect, star: Bool) -> CGPoint? {
        guard cluster != .zero, page != .zero else { return nil }
        let drag = CGSize(
            width: UserDefaults.standard.double(forKey: DYFloatingSearch.immersiveKey + "_x"),
            height: UserDefaults.standard.double(forKey: DYFloatingSearch.immersiveKey + "_y"))
        let fan = fanOffset(star: star)
        return CGPoint(x: cluster.midX + drag.width + fan.width - page.minX,
                       y: cluster.midY + drag.height + fan.height - page.minY)
    }

    private var tint: Color { star ? .yellow : .red }
    private var icon: String { star ? "star.fill" : "heart.fill" }

    var body: some View {
        GeometryReader { geo in
            let start = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let end = target ?? CGPoint(x: geo.size.width - 86,
                                        y: geo.size.height - (star ? 150 : 224))
            ZStack {
                // 弹出粒子：中央爆开后淡出
                ForEach(0..<10, id: \.self) { i in
                    Image(systemName: icon)
                        .font(.system(size: i % 3 == 0 ? 22 : 15))
                        .foregroundStyle(tint)
                        .position(start)
                        .offset(x: pop ? cos(Double(i) * .pi / 5) * 92 : 0,
                                y: pop ? sin(Double(i) * .pi / 5) * 92 - 24 : 0)
                        .opacity(pop ? 0 : 1)
                        .rotationEffect(.degrees(pop && star ? 160 : 0))
                        .animation(.easeOut(duration: 0.55), value: pop)
                }
                // 拖尾小图标：同弧线延迟跟飞
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: icon)
                        .font(.system(size: 20 - CGFloat(i) * 4))
                        .foregroundStyle(tint)
                        .position(fly ? end : start)
                        .offset(y: arc ? -72 : 0)
                        .opacity(fly && !landed ? 0.7 - Double(i) * 0.18 : 0)
                        .animation(.easeInOut(duration: 0.45).delay(0.07 * Double(i + 1)), value: fly)
                        .animation(.easeInOut(duration: 0.22).delay(0.07 * Double(i + 1)), value: arc)
                        .animation(.easeOut(duration: 0.15), value: landed)
                }
                // 落入扩散环
                if landed {
                    DYLandingRing(tint: tint).position(end)
                }
                // 主图标：中央弹出 → 弧线飞入按钮 → 缩到按钮图标大小淡出
                Image(systemName: icon)
                    .font(.system(size: 96))
                    .foregroundStyle(tint)
                    .shadow(color: tint.opacity(0.45), radius: 18)
                    .scaleEffect(fly ? 0.22 : (pop ? 1.15 : 0.3))
                    .rotationEffect(.degrees(fly ? (star ? 320 : -12) : (pop ? -8 : 8)))
                    .position(fly ? end : start)
                    .offset(y: arc ? -72 : 0)
                    .opacity(landed ? 0 : 1)
                    .animation(.spring(response: 0.28, dampingFraction: 0.55), value: pop)
                    .animation(.easeInOut(duration: 0.45), value: fly)
                    .animation(.easeInOut(duration: 0.22), value: arc)
                    .animation(.easeOut(duration: 0.15), value: landed)
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            pop = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                fly = true
                arc = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { arc = false }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { landed = true }
            }
        }
    }
}

/// 落入按钮那一刻的扩散环：出现即扩散淡出。
private struct DYLandingRing: View {
    let tint: Color
    @State private var go = false
    var body: some View {
        Circle()
            .stroke(tint, lineWidth: 3)
            .frame(width: 52, height: 52)
            .scaleEffect(go ? 1.7 : 0.5)
            .opacity(go ? 0 : 0.85)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.32)) { go = true } }
    }
}

/// 悬浮菜单外圈彩虹进度环：单独订阅 DDMenuProgress，进度变化只重画这一圈。
private struct DYMenuRainbowRingReader: View {
    @ObservedObject private var progress = DDMenuProgress.shared
    var body: some View {
        DYMenuRainbowRing(fraction: max(progress.fraction, 0.004), seeking: progress.seeking)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("视频进度")
            .accessibilityValue("\(Int(progress.fraction * 100))%")
            .accessibilityIdentifier("douyin.menu.progress")
    }
}

/// 交给 Core Animation 画：每 0.25s 只改一次 strokeEnd 并补间，
/// 彩虹流转在渲染服务里跑，不占主线程、不抢滑动帧。
private struct DYMenuRainbowRing: UIViewRepresentable {
    let fraction: Double
    let seeking: Bool
    func makeUIView(context: Context) -> DYMenuRainbowRingView { DYMenuRainbowRingView() }
    func updateUIView(_ v: DYMenuRainbowRingView, context: Context) {
        v.setSeeking(seeking)
        v.set(fraction)
    }
}

/// 玻璃边彩虹反光进度：角向彩虹（低饱和、缓慢流转）+ 极淡柔光，
/// 底下一圈几乎看不见的白色描边当轨道；快进拖动时变粗变亮。
final class DYMenuRainbowRingView: UIView {
    private let track = CAShapeLayer()
    private let lineBox = CALayer(), lineGradient = CAGradientLayer(), lineMask = CAShapeLayer()
    private let glowBox = CALayer(), glowGradient = CAGradientLayer(), glowMask = CAShapeLayer()
    private var last: Double = -1
    private var seeking = false
    private var lineWidth: CGFloat { seeking ? 4.5 : 3 }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        backgroundColor = .clear
        track.fillColor = UIColor.clear.cgColor
        track.strokeColor = UIColor.white.withAlphaComponent(0.14).cgColor
        layer.addSublayer(track)
        // 彩虹首尾同色，角向渐变接缝看不出来
        let hues: [CGFloat] = [0.0, 0.08, 0.15, 0.33, 0.5, 0.6, 0.75, 0.88, 1.0]
        let colors = hues.map {
            UIColor(hue: $0.truncatingRemainder(dividingBy: 1),
                    saturation: 0.5, brightness: 1, alpha: 1).cgColor
        }
        for (box, gradient, mask) in [(glowBox, glowGradient, glowMask),
                                      (lineBox, lineGradient, lineMask)] {
            gradient.type = .conic
            gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
            gradient.endPoint = CGPoint(x: 0.5, y: 0)
            gradient.colors = colors
            box.addSublayer(gradient)
            mask.fillColor = UIColor.clear.cgColor
            mask.strokeColor = UIColor.black.cgColor
            mask.lineCap = .round
            mask.strokeStart = 0
            mask.strokeEnd = 0
            box.mask = mask
            layer.addSublayer(box)
        }
        applyOpacity()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func applyOpacity() {
        lineBox.opacity = seeking ? 0.95 : 0.8
        glowBox.opacity = seeking ? 0.3 : 0.16
    }

    func setSeeking(_ value: Bool) {
        guard value != seeking else { return }
        seeking = value
        applyOpacity()
        setNeedsLayout()
    }

    func set(_ fraction: Double) {
        let target = max(0, min(1, fraction))
        guard abs(target - last) > 0.0005 else { return }
        // 拖动中不补间：手指到哪环到哪，补间会让环慢半拍跟不上预览时间
        let animate = !seeking && last >= 0 && abs(target - last) < 0.2
        last = target
        for mask in [lineMask, glowMask] {
            if animate {
                let a = CABasicAnimation(keyPath: "strokeEnd")
                a.fromValue = mask.presentation()?.strokeEnd ?? mask.strokeEnd
                a.toValue = target
                a.duration = 0.25
                a.timingFunction = CAMediaTimingFunction(name: .linear)
                mask.add(a, forKey: "strokeEnd")
            }
            mask.strokeEnd = target
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            // 离屏/被回收就停转：旋转动画留在渲染服务里也会一直合成大渐变面
            lineGradient.removeAnimation(forKey: "spin")
            glowGradient.removeAnimation(forKey: "spin")
        } else {
            spin()
        }
    }

    /// 彩虹缓慢转圈，进度头的颜色一直在变；减弱动态效果时不转
    private func spin() {
        guard window != nil, !UIAccessibility.isReduceMotionEnabled else { return }
        for g in [lineGradient, glowGradient] where g.animation(forKey: "spin") == nil {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = 0
            a.toValue = 2 * Double.pi
            a.duration = 8
            a.repeatCount = .infinity
            a.isRemovedOnCompletion = false
            g.add(a, forKey: "spin")
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let inset = lineWidth / 2 + 0.5
        let r = bounds.insetBy(dx: inset, dy: inset)
        // 顶端正中出发，顺时针一圈
        let path = UIBezierPath(arcCenter: CGPoint(x: r.midX, y: r.midY),
                                radius: min(r.width, r.height) / 2,
                                startAngle: -.pi / 2, endAngle: 3 * .pi / 2,
                                clockwise: true).cgPath
        let side = hypot(bounds.width, bounds.height) + 24
        let square = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2,
                            width: side, height: side)
        track.frame = bounds; track.path = path; track.lineWidth = lineWidth
        for (box, gradient, mask, width) in [(lineBox, lineGradient, lineMask, lineWidth),
                                            (glowBox, glowGradient, glowMask, lineWidth * 3.5)] {
            box.frame = bounds
            gradient.frame = square
            mask.frame = bounds
            mask.path = path
            mask.lineWidth = width
        }
        CATransaction.commit()
        spin()
    }
}

private struct DYVideoInteractionCluster: View {
    let authorName: String
    let avatarURL: URL?
    let liked: Bool
    let collected: Bool
    let diggCount: Int
    let commentCount: Int
    let collectCount: Int
    let shareCount: Int
    let isActive: Bool
    let blocksTap: () -> Bool
    let onAuthor: () -> Void
    let onLike: () -> Void
    let onComments: () -> Void
    let onCollect: () -> Void
    let onShare: () -> Void
    let onScrubBegan: () -> Void
    /// 展开/高亮评论时预取评论首屏，松手打开即有内容（治打开延迟）
    var onPrefetchComments: () -> Void = {}
    /// 红心/黄星落入的项（0 点赞 / 2 收藏）：落入期间该项单独弹出露计数、落地弹跳
    var landingIndex: Int? = nil
    /// 整簇布局位置（全局坐标，不含拖动 offset）回报给页面算落点
    var onAnchorChange: (CGRect) -> Void = { _ in }

    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @State private var expanded = false
    @State private var highlightIndex: Int? = nil
    @State private var burstIndex: Int? = nil
    @State private var burstToken = 0
    @StateObject private var fanPullBox = DYFanPullBox()
    @State private var landingBounce = false
    @State private var avatarImage: UIImage?
    private static let selection = UISelectionFeedbackGenerator()

    /// 半包围：左半圆自上而下（点赞 90° → 转发 270°），不往屏幕外展开。
    private static let angles: [Double] = [90, 150, 210, 270]
    private static let radius: CGFloat = 74
    private static let expandMotion = Animation.spring(response: 0.24, dampingFraction: 0.86)
    private static let collapseMotion = Animation.spring(response: 0.18, dampingFraction: 0.92)

    init(authorName: String, avatarURL: URL?, liked: Bool, collected: Bool,
         diggCount: Int, commentCount: Int, collectCount: Int, shareCount: Int,
         isActive: Bool, blocksTap: @escaping () -> Bool,
         onAuthor: @escaping () -> Void, onLike: @escaping () -> Void,
         onComments: @escaping () -> Void, onCollect: @escaping () -> Void,
         onShare: @escaping () -> Void, onScrubBegan: @escaping () -> Void,
         onPrefetchComments: @escaping () -> Void = {},
         landingIndex: Int? = nil,
         onAnchorChange: @escaping (CGRect) -> Void = { _ in }) {
        self.authorName = authorName; self.avatarURL = avatarURL
        self.liked = liked; self.collected = collected
        self.diggCount = diggCount; self.commentCount = commentCount
        self.collectCount = collectCount; self.shareCount = shareCount
        self.isActive = isActive; self.blocksTap = blocksTap
        self.onAuthor = onAuthor; self.onLike = onLike; self.onComments = onComments
        self.onCollect = onCollect; self.onShare = onShare; self.onScrubBegan = onScrubBegan; self.onPrefetchComments = onPrefetchComments
        self.landingIndex = landingIndex; self.onAnchorChange = onAnchorChange
        _avatarImage = State(initialValue: avatarURL.flatMap {
            ImageCache.shared.memoryThumb($0, maxPixel: 144)
        })
    }

    var body: some View {
        // 只挂当前页一套菜单：分页器会预挂上下相邻页，相邻页也挂菜单的话，
        // 它的头像圆钮会叠到当前屏右下（搜索点开视频双胶囊）。
        // 非当前页只留同尺寸占位，不挂手势层、不加载头像；
        // 滑成当前页（收尾定格）后菜单才出现，位置仍是存下的拖动位置。
        if isActive {
            clusterBody
        } else {
            Color.clear.frame(width: 58, height: 58)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var clusterBody: some View {
        ZStack {
            item(index: 0, name: "点赞", id: "douyin.like",
                 icon: liked ? "heart.fill" : "heart",
                 tint: liked ? theme.status.danger.color(for: scheme) : .white,
                 count: diggCount)
            item(index: 1, name: "评论", id: "douyin.comments",
                 icon: "ellipsis.bubble", tint: .white, count: commentCount)
            item(index: 2, name: "收藏", id: "douyin.collect",
                 icon: collected ? "star.fill" : "star",
                 tint: collected ? theme.status.warning.color(for: scheme) : .white,
                 count: collectCount)
            item(index: 3, name: "转发", id: "douyin.share",
                 icon: "arrowshape.turn.up.right.fill", tint: .white, count: shareCount)
            centerAvatar
        }
        .frame(width: 280, height: 280)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.video.interactionCluster")
        .modifier(DYDraggableSearchButton(
            storageKey: DYFloatingSearch.immersiveKey, diameter: 58,
            onTap: centerTap,
            onDragStart: { collapse() },
            fanExpanded: expanded,
            holdDuration: 0.28,
            onFanScrubBegan: scrubBegan,
            onFanScrubChanged: scrubChanged,
            onFanScrubEnded: scrubEnded,
            onFanScrubCancelled: { collapse() }))
        .frame(width: 58, height: 58)
        .ddOnGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { onAnchorChange($0) }
        .ddOnChange(of: landingIndex) { _, landing in
            landingBounce = false
            guard landing != nil else { return }
            // 红心/黄星约 0.73 秒落入：按钮在那一刻弹跳，计数随按钮一起露出来
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.72) {
                withAnimation(.spring(response: 0.22, dampingFraction: 0.45)) { landingBounce = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { landingBounce = false }
                }
            }
        }
        .ddOnChange(of: isActive) { _, active in if !active { collapse() } }
        .task(id: avatarURL) {
            guard let avatarURL else { avatarImage = nil; return }
            if let hit = ImageCache.shared.memoryThumb(avatarURL, maxPixel: 144) {
                avatarImage = hit; return
            }
            let image = await ImageCache.shared.loadThumb(avatarURL, maxPixel: 144)
            guard !Task.isCancelled else { return }
            avatarImage = image
        }
    }

    /// 中间只显示作者头像：无加号、无关注角标，轻点进作者主页。
    private var centerAvatar: some View {
        Group {
            if let avatarImage {
                Image(uiImage: avatarImage).resizable().scaledToFill()
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.black.opacity(0.42))
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(Circle())
        .overlay { Circle().stroke(.white.opacity(0.92), lineWidth: 1.5) }
        // 菜单外加一圈彩虹进度（像 DouDuo 胶囊外圈）：顶端出发顺时针，
        // 底部进度条已删，播放/快进进度只看这一圈；不挡手势
        // 彩虹环只挂当前页：邻页也订阅进度+角向渐变旋转 = 三圈同时转抢合成，
        // 邻页只留静态轨道圈，滑成当前页再挂真环（进度由播放器持续发布，不丢）
        .overlay {
            if isActive {
                DYMenuRainbowRingReader().frame(width: 67, height: 67)
            } else {
                Circle().stroke(.white.opacity(0.14), lineWidth: 3)
                    .frame(width: 64, height: 64)
                    .allowsHitTesting(false)
            }
        }
        .shadow(color: .black.opacity(0.28), radius: 6, y: 2)
        .contentShape(Circle())
        .onTapGesture { centerTap() }
        .scaleEffect(expanded ? 1.04 : 1)
        .animation(expanded ? Self.expandMotion : Self.collapseMotion, value: expanded)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("轻点进作者主页，长按展开拖到功能松手打开，松手自动收回")
        .accessibilityAction { centerTap() }
        .accessibilityLabel("作者，" + authorName)
        .accessibilityIdentifier("douyin.author.avatar")
    }

    private func item(index: Int, name: String, id: String, icon: String,
                      tint: Color, count: Int) -> some View {
        let landing = landingIndex == index
        let shown = expanded || landing
        return Button { select(index, burst: false) } label: {
            VStack(spacing: 0) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold, design: .rounded))
                    .foregroundStyle(tint)
                Text(DYFormat.count(count))
                    .font(.system(size: 9, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 46, height: 46)
            .contentShape(Circle())
            // 菜单玻璃标准配方（四档适配，消息页共用），静态零采样
            .ddMenuGlassCircle(light: !shown)
            .overlay {
                if highlightIndex == index || landing {
                    Circle().stroke(landing ? (index == 0 ? Color.red : Color.yellow) : DDPalette.accent, lineWidth: 3)
                }
            }
            .scaleEffect(landing && landingBounce ? 1.32 : 1)
        }
        .buttonStyle(DYFanPressStyle())
        .modifier(DYFanItemModifier(expanded: shown, index: index, angle: Self.angles[index],
                                    radius: Self.radius, expandsLeft: true, expandsUp: true,
                                    total: 4, highlighted: highlightIndex == index || landing,
                                    burstToken: burstIndex == index ? burstToken : 0,
                                    stagger: 0.012, highlightScale: 1.12,
                                    expandAnimation: Self.expandMotion,
                                    collapseAnimation: Self.collapseMotion))
        .modifier(DYFanPullReader(box: fanPullBox, active: highlightIndex == index))
        // 落入弹出只露脸不吃点按，免得特效期间误触把点赞/收藏取消掉
        .allowsHitTesting(expanded)
        .accessibilityLabel("\(name)，\(DYFormat.count(count))")
        .accessibilityIdentifier(id)
    }

    /// 高亮项朝手指牵引的位移（手指位置减该项圆心，限幅防飞出）
    private func pullTowardFinger(_ index: Int, offset: CGSize) -> CGSize {
        let rad = Self.angles[index] * Double.pi / 180
        let dx = offset.width - CGFloat(cos(rad)) * Self.radius
        let dy = offset.height - CGFloat(-sin(rad)) * Self.radius
        // 磁吸牵引 0.55 系数限幅 18：1:1 全量拖着外圈跑会抖、像卡住
        return CGSize(width: min(18, max(-18, dx * 0.55)), height: min(18, max(-18, dy * 0.55)))
    }

    private func collapse(animated: Bool = true) {
        highlightIndex = nil
        fanPullBox.reset(animated: animated)
        guard expanded else { return }
        if animated {
            withAnimation(Self.collapseMotion) { expanded = false }
        } else {
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { expanded = false }
        }
    }

    private func centerTap() {
        onAuthor()
        collapse(animated: false)
    }

    private func select(_ index: Int, burst: Bool) {
        if burst {
            burstIndex = index
            burstToken += 1
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        // 松手/点按先触发动作再回收：回收动画与面板呈现同一事务会互相
        // 抢帧，评论/转发打开明显慢半拍；开面板的回收直接无动画（面板盖住）
        switch index {
        case 0:
            if !blocksTap() { onLike() }
            collapse()
        case 1:
            onComments()
            collapse(animated: false)
        case 2:
            if !blocksTap() { onCollect() }
            collapse()
        default:
            onShare()
            collapse(animated: false)
        }
    }

    private func scrubBegan() {
        onScrubBegan()
        highlightIndex = nil
        fanPullBox.reset()
        Self.selection.prepare()
        onPrefetchComments()
        withAnimation(Self.expandMotion) { expanded = true }
    }

    private func scrubChanged(_ offset: CGSize) {
        // 高亮项牵引 offset 由手指直驱：原来每事件套 spring(response:0.12)，
        // 牵引永远慢手指一截、停手还滑一段。关动画直写，松手回收走 collapse 弹簧。
        let hit = DYFanScrub.hitIndex(offset: offset, angles: Self.angles,
                                      radius: Self.radius, inner: 42, maxDistance: 42)
        // 牵引只写隔离盒：整簇不再逐帧重算，只有高亮项小读者跟手
        if let hit { fanPullBox.set(pullTowardFinger(hit, offset: offset)) }
        guard hit != highlightIndex else { return }
        highlightIndex = hit
        if hit != nil { Self.selection.selectionChanged() }
        if hit == 1 { onPrefetchComments() }
    }

    private func scrubEnded(_ offset: CGSize) {
        let hit = DYFanScrub.hitIndex(offset: offset, angles: Self.angles,
                                      radius: Self.radius, inner: 42, maxDistance: 42)
        highlightIndex = nil
        // 长按松手一律自动收回：拖到功能打开，没拖到只收回不触发
        if let hit {
            select(hit, burst: true)
        } else {
            collapse()
        }
    }
}

enum DYFormat {
    private static let dateTimeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        return formatter
    }()

    static func dateTime(_ date: Date) -> String {
        dateTimeFormatter.string(from: date)
    }

    static func clock(_ t: Double) -> String {
        guard t.isFinite, t >= 0 else { return "0:00" }
        let i = Int(min(t, 86400 * 7).rounded(.down))
        return i >= 3600 ? String(format: "%d:%02d:%02d", i / 3600, i % 3600 / 60, i % 60) : String(format: "%d:%02d", i / 60, i % 60)
    }
    static func count(_ n: Int) -> String {
        if n >= 100_000_000 { return String(format: "%.1f亿", Double(n) / 1e8) }
        if n >= 10_000 { return String(format: "%.1fw", Double(n) / 1e4) }
        return "\(n)"
    }
    static func time(_ ts: Double) -> String {
        let d = Date().timeIntervalSince1970 - ts
        if d < 3600 { return "\(max(1, Int(d / 60)))分钟前" }
        if d < 86400 { return "\(Int(d / 3600))小时前" }
        if d < 86400 * 30 { return "\(Int(d / 86400))天前" }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }
}

// MARK: - 评论

private struct DYHorizontalCommentCloseButton: UIViewRepresentable {
    let tint: UIColor
    let onClose: () -> Void

    final class Anchor: UIView {
        let button = UIButton(type: .system)
        var onClose: (() -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            button.setImage(UIImage(systemName: "xmark",
                                    withConfiguration: UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium)),
                            for: .normal)
            button.accessibilityLabel = "关闭评论"
            button.accessibilityIdentifier = "douyin.comments.close"
            button.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside)
        }

        required init?(coder: NSCoder) { nil }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            positionButton()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            positionButton()
        }

        func positionButton() {
            guard let window else {
                button.removeFromSuperview()
                return
            }
            // The split panel can draw above its host's tappable bounds.
            // Keep the visual anchor in the header and receive touches at window level.
            if button.superview !== window { window.addSubview(button) }
            button.frame = convert(bounds, to: window)
        }
    }

    func makeUIView(context: Context) -> Anchor {
        Anchor(frame: .zero)
    }

    func updateUIView(_ anchor: Anchor, context: Context) {
        anchor.onClose = onClose
        anchor.button.tintColor = tint
        anchor.positionButton()
    }

    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) {
        anchor.button.removeFromSuperview()
    }
}

struct DYCommentPanel: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.dyCommentTrailingCleared) private var trailingCleared
    /// 评论面板四种界面统一用经典样式。
    private var usesClassicComments: Bool {
        if #available(iOS 27.1, *) { return true }
        return false
    }
    let bridge: DouyinBridge
    let aweme: DYAweme
    let onClose: (() -> Void)?
    /// 从消息点评论进来：首屏用 insert_ids 把这条评论顶到第一条并高亮
    let focus: DYCommentFocus?
    let fillsPane: Bool
    let trailingInset: CGFloat
    let horizontalStatus: Bool
    /// 面板当前绑定的视频 id：切条时先按旧 id 存记忆再整表重置，评论绝不串到下一条
    @State private var boundAwemeID: String
    @State private var loadGeneration = 0
    @State private var items: [DYComment] = []
    @State private var cursor = 0
    @State private var hasMore = true
    @State private var total = 0
    @State private var loading = false
    @State private var error: String?
    @State private var replies: [String: [DYComment]] = [:]
    @State private var replyCursor: [String: Int] = [:]
    @State private var replyMore: [String: Bool] = [:]
    @State private var replyLoading: Set<String> = []
    @State private var replyErr: [String: String] = [:]
    @State private var draft = ""
    @State private var replyTo: DYComment?
    /// replyTo 是楼中楼时它所在的一级评论 cid（发送走 reply_id=一级、reply_to_reply_id=这条）
    @State private var replyParent: String?
    @State private var highlight: String?
    @State private var focusMiss = false
    @State private var showEmoji = false
    @State private var showAt = false
    @State private var emojis: [DYEmoji] = []
    @State private var friends: [DYFriend] = []
    /// 草稿里已选的 @ 人（uid/secUid 在这，发送组 text_extra 用；只拼昵称对方收不到）
    @State private var draftMentions: [DYCommentMention] = []
    @State private var atLoading = false
    @State private var atError: String?
    @State private var sending = false
    /// 先上屏的本地评论（id 以 local- 开头）：发送中 / 失败可重发 / 结果不明
    @State private var pending: [String: DYPendingSend] = [:]
    /// 结果不明的那条要重发：先二次确认，免得发两条
    @State private var confirmResend: String?
    /// 草稿当前对应的「作品+回复目标」；切换目标时先把旧草稿存好再换
    @State private var draftKey: String?
    @State private var draftSaveTask: Task<Void, Never>?
    @State private var sendErr: String?
    @State private var showRelogin = false
    /// 我自己的 sec_uid，用来认出哪些评论能删
    @State private var mySec: String?
    @State private var myName: String?
    @State private var myAvatar: String?
    @State private var deletingComment: DYComment?
    @State private var deletingParent: String?
    @State private var deleteBusy = false
    /// 评论翻译结果（cid → 译文）
    @State private var translated: [String: String] = [:]
    /// 评论配图：相册里选中的那一项 → 处理好等着发的图 → 已经传上去的结果（发评论失败再点发送时不重传）
    /// 选图处理令牌：处理期间又换了一张或点了移除时，旧结果作废
    @State private var imagePickToken = UUID()
    @State private var imageDraft: DYCommentImageDraft?
    @State private var imageUploaded: DYImageXUploadResult?
    @State private var imageLoading = false
    @State private var digged: Set<String> = []
    @State private var diggShown: [String: Int] = [:]
    @Environment(\.dyOpenSearch) private var openSearch
    @Environment(\.dyOpenCommentAuthor) private var openCommentAuthor
    @State private var listAtTop = true
    @State private var bottomSafeArea = DYDuoMetrics.windowBottomInset
    /// 评论区位置记忆：当前屏幕最上面那条一级评论（关掉再开时滚回这里）
    /// 只在关闭保存/恢复时读，不进 @State：滚动回调写它会让整个评论面板 body 重算
    private final class TopBox { var id: String? }
    @State private var topBox = TopBox()
    private var topVisibleID: String? { topBox.id }
    @State private var restoredFromMemory = false
    /// 恢复完数据后要滚到的那条：数据是在列表出现之后才填进来的，
    /// 所以不能在列表 onAppear 里滚（那时还是空的），要等数据到了再滚
    @State private var pendingRestoreID: String?
    /// 滚回去之前别让可见性回调把「最上面那条」改成第一条
    @State private var restoringScroll = false
    @FocusState private var inputFocused: Bool
    /// 点评论 / 名字回复时自动弹出键盘
    private let replyAutoKeyboard = true

    init(bridge: DouyinBridge, aweme: DYAweme, onClose: (() -> Void)?, focus: DYCommentFocus? = nil,
         fillsPane: Bool = false, trailingInset: CGFloat = 0, horizontalStatus: Bool = false) {
        self.bridge = bridge; self.aweme = aweme; self.onClose = onClose
        self.fillsPane = fillsPane
        self.trailingInset = trailingInset
        self.horizontalStatus = horizontalStatus
        self.focus = focus?.awemeID == aweme.id ? focus : nil
        _boundAwemeID = State(initialValue: aweme.id)
    }

    @Environment(\.dyExpandedCaptionID) private var expandedCaptionID
    private var showsCaption: Bool { usesClassicComments && expandedCaptionID == aweme.id }

    private var headerTrailingInset: CGFloat {
        horizontalStatus ? max(trailingInset, 184) : trailingInset
    }

    private var captionHeader: some View {
        VStack(spacing: 0) {
            DYVideoCaptionHeader(bridge: bridge, aweme: aweme, onClose: onClose,
                                 authorTrailingInset: max(0, headerTrailingInset - trailingInset),
                                 closeAtLeading: horizontalStatus,
                                 stacksAuthorInfo: horizontalStatus)
                .padding(.trailing, trailingInset)
            Divider()
        }
    }

    private var commentTitle: some View {
        Text(total > 0 ? "\(DYFormat.count(total)) 条评论" : "评论")
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("douyin.comments.title")
    }

    @ViewBuilder
    private var closeButton: some View {
        if !showsCaption, let onClose {
            Button(action: onClose) {
                Image(systemName: "xmark").font(.subheadline.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭评论")
            .accessibilityIdentifier("douyin.comments.close")
        }
    }

    private var commentHeading: some View {
        VStack(spacing: 0) {
            Group {
                if horizontalStatus && !showsCaption {
                    HStack(spacing: 4) {
                        if let onClose {
                            DYHorizontalCommentCloseButton(tint: UIColor(Color.themeTextPrimary), onClose: onClose)
                                .frame(width: 44, height: 44)
                        }
                        HStack(spacing: 0) {
                            commentTitle
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        .modifier(DYPanelDismissGesture(allowsSwipeRight: true, onClose: onClose))
                    }
                    .frame(minHeight: max(44, DYDuoMetrics.windowSafeTop))
                } else {
                    ZStack(alignment: .trailing) {
                        commentTitle.frame(maxWidth: .infinity)
                        closeButton
                    }
                    .frame(minHeight: showsCaption ? 30 : 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.trailing, showsCaption ? trailingInset : headerTrailingInset)
            if !showsCaption { Divider() }
        }
        .foregroundStyle(.themeTextPrimary)
        .contentShape(Rectangle())
        .modifier(DYPanelDismissGesture(allowsSwipeRight: true,
                                        onClose: horizontalStatus && !showsCaption ? nil : onClose))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.comments.header")
    }

    var body: some View {
        Group {
            if usesClassicComments { classicBody } else { upstreamBody }
        }
        .accessibilityValue(usesClassicComments ? "经典评论" : "上游评论")
        .ddOnChange(of: aweme.id) { old, _ in resetForNewAweme(oldID: old) }
        .dyReloginSheet(isPresented: $showRelogin, bridge: bridge) { ok in
            sendErr = ok ? "已核验账号资料；评论权限未确认，草稿已保留，请勿连续重发" : "未完成账号核验；原登录和草稿未自动清理"
        }
    }

    private var upstreamBody: some View {
        VStack(spacing: 0) {
            HStack {
                Text(total > 0 ? "\(DYFormat.count(total)) 条评论" : "评论").font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("douyin.comments.title")
                Spacer()
                if let onClose {
                    Button(action: onClose) { Image(systemName: "xmark").font(.subheadline.weight(.semibold)) }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("douyin.comments.close")
                }
            }
            .foregroundStyle(.themeTextPrimary)
            .padding(.horizontal, 16).padding(.vertical, 12)
            // 横屏（侧栏）时关闭键离右缘太近，会和视频时间显示挤在一起，整体左移让位；
            // 外层已按系统竖栏缩窄过面板时不再重复让位
            .padding(.trailing, hSize == .regular && !trailingCleared ? 88 : 0)
            Divider()
            ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if focusMiss {
                        Text("这条评论已删除或暂不可见").font(.caption).foregroundStyle(.themeTextSecondary)
                            .frame(maxWidth: .infinity)
                    }
                    ForEach(items) { c in
                        VStack(alignment: .leading, spacing: 10) {
                            row(c, parent: nil)
                            if c.replies > 0 || !(replies[c.id] ?? []).isEmpty { replyBlock(c) }
                        }
                        .id(c.id)
                    }
                    if let error {
                        Text(error).font(.caption).foregroundStyle(theme.status.danger.color(for: scheme))
                    }
                    if hasMore {
                        ProgressView().frame(maxWidth: .infinity)
                            .onAppear { Task { await load() } }
                    } else if items.isEmpty {
                        Text("还没有评论").font(.footnote).foregroundStyle(.themeTextSecondary).frame(maxWidth: .infinity)
                    }
                }
                .ddScrollTargetLayout()   // 评论位置记忆要知道哪条在屏幕最上面
                .padding(16)
            }
            .accessibilityIdentifier("douyin.comments.list")
            .modifier(DYCommentTopTracker(ids: items.map(\.id), top: Binding(get: { topBox.id }, set: { topBox.id = $0 }), paused: restoringScroll))
            .ddOnChange(of: pendingRestoreID) { _, id in restoreUpstreamCommentPosition(proxy, to: id) }
            .ddScrollDismissesKeyboard(.interactively)
            .simultaneousGesture(TapGesture().onEnded { if inputFocused, !replyAutoKeyboard { inputFocused = false } })
            .ddOnChange(of: highlight) { _, h in
                guard let h else { return }
                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { proxy.scrollTo(h, anchor: .center) }
            }
            }
            Divider()
            inputBar
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.comments.panel")
        .padding(.trailing, fillsPane ? trailingInset : 0)
        .background {
            if fillsPane { Color.ddBackground } else { DDPalette.card } // 原 GlassBackground 与外壳 dyPanelGlass 双层模糊压在播放中的视频上，打开/滚动每帧重算
        }
        .modifier(DYRailReservedNudge(disabled: fillsPane))
        .onDisappear { saveCommentPosition() }
        .onReceive(bridge.$signReady) { ok in signDone(ok) }
    }

    private var classicBody: some View {
        panelContent
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(fillsPane ? DDPalette.card : .clear)
            .clipped()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("douyin.comments.panel")
            .ddOnGeometryChange(for: CGFloat.self) { geo in
                DYDuoMetrics.bottomSafeAreaOverlap(in: geo)
            } action: { bottomSafeArea = $0 }
            .onDisappear { saveCommentPosition() }
            .onReceive(bridge.$signReady) { ok in signDone(ok) }
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            if !showsCaption { commentHeading }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if showsCaption {
                            VStack(spacing: 0) {
                                captionHeader
                                commentHeading
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.bottom, 8)
                        }
                        Group {
                            if focusMiss {
                                Text("这条评论已删除或暂不可见").font(.footnote).foregroundStyle(.themeTextSecondary)
                                    .frame(maxWidth: .infinity)
                            }
                            ForEach(items) { c in
                                VStack(alignment: .leading, spacing: 10) {
                                    row(c, parent: nil)
                                    if c.replies > 0 || !(replies[c.id] ?? []).isEmpty { replyBlock(c) }
                                }
                                .id(c.id)
                            }
                            if let error {
                                Text(error).font(.caption).foregroundStyle(.themeTextSecondary)
                                    .frame(maxWidth: .infinity)
                            }
                            if hasMore {
                                ProgressView().frame(maxWidth: .infinity)
                                    .onAppear { Task { await load() } }
                            } else if items.isEmpty {
                                Text("还没有评论").font(.footnote).foregroundStyle(.themeTextSecondary)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.trailing, trailingInset)
                        .padding(.bottom, 16)
                    }
                    .ddScrollTargetLayout()
                    .padding(.top, showsCaption ? 0 : 16)
                }
                .clipped()
                .modifier(DYScrollTopObserver(atTop: $listAtTop))
                .modifier(DYPanelDismissGesture(isAtTop: listAtTop, allowsSwipeRight: true, onClose: onClose))
                .accessibilityIdentifier("douyin.comments.list")
                .modifier(DYCommentTopTracker(ids: items.map(\.id), top: Binding(get: { topBox.id }, set: { topBox.id = $0 }), paused: restoringScroll))
                .task(id: pendingRestoreID) {
                    guard !showsCaption, let id = pendingRestoreID else { return }
                    await restoreCommentPosition(proxy, to: id)
                }
                .ddScrollDismissesKeyboard(.interactively)
                .simultaneousGesture(TapGesture().onEnded { if inputFocused, !replyAutoKeyboard { inputFocused = false } })
                .ddOnChange(of: highlight) { _, h in
                    guard !showsCaption, let h else { return }
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { proxy.scrollTo(h, anchor: .center) }
                }
            }
            .id(showsCaption)
            .transition(.identity)
            .ddOnChange(of: showsCaption) { _, expanded in
                guard expanded else { return }
                restoringScroll = false
                pendingRestoreID = nil
                listAtTop = true
            }
            VStack(spacing: 0) {
                Divider()
                inputBar
            }
            .fixedSize(horizontal: false, vertical: true)
            .background(fillsPane ? Color.ddBackground : .clear)
        }
    }

    /// 视频下滑切条而评论面板没被重建时（底部面板/关注页等身份不变的入口）：
    /// 旧评论整表清掉、按新视频重新拉，回复目标/草稿/楼中楼一并换绑。
    private func resetForNewAweme(oldID: String) {
        guard boundAwemeID != aweme.id else { return }
        saveCommentPosition(for: oldID)
        boundAwemeID = aweme.id
        loadGeneration += 1
        items = []; cursor = 0; hasMore = true; total = aweme.stats.comment
        loading = false; error = nil
        replies = [:]; replyCursor = [:]; replyMore = [:]; replyLoading = []; replyErr = [:]
        replyTo = nil; replyParent = nil; highlight = nil; focusMiss = false
        pending = [:]; confirmResend = nil; sendErr = nil
        digged = []; diggShown = [:]; translated = [:]
        restoredFromMemory = false; pendingRestoreID = nil; restoringScroll = false
        topBox.id = nil; listAtTop = true
        draft = ""; draftKey = nil; restoreDraft()
        DYLiveModel.log("DDCOMMENT rebind \(oldID.suffix(6)) -> \(aweme.id.suffix(6))")
        Task { await load() }
    }

    /// 关掉评论区：把已加载的评论、楼中楼和当前位置存下，同一条视频再打开时原样恢复
    private func saveCommentPosition(for id: String? = nil) {
        guard focus == nil, !items.isEmpty else { return }
        let saveID = id ?? boundAwemeID
        // 没确认的本地评论不进记忆：重开评论区时它会变成一条看起来已发出的普通评论
        let keep = { (c: DYComment) in !DYPendingSend.isLocal(c.id) }
        // 记忆只留前 60 条 + 对应楼中楼：刷深后原样恢复几百条会让重开时一次性构建卡住
        let keptItems = Array(items.filter(keep).prefix(60))
        let keptIDs = Set(keptItems.map(\.id))
        DYCommentMemory.shared.put(saveID, .init(
            items: keptItems, cursor: cursor, hasMore: hasMore, total: total,
            replies: replies.filter { keptIDs.contains($0.key) }.mapValues { $0.filter(keep) }, replyCursor: replyCursor, replyMore: replyMore,
            digged: digged, diggShown: diggShown, topID: topVisibleID))
        DYLiveModel.log("DDCOMMENTMEM save aweme=\(saveID.suffix(6)) n=\(items.count) top=\(topVisibleID?.suffix(6) ?? "-")")
    }

    /// 打开评论区：数据恢复后滚回上次看到的那条（不带动画）。
    /// LazyVStack 第一次布局还没量出远处行的高度，单次 scrollTo 可能停在半路，
    /// 所以下一帧和稍后各补一次，最后再放开「最上面那条」的跟踪。
    private func restoreCommentPosition(_ proxy: ScrollViewProxy, to id: String) async {
        defer {
            if !Task.isCancelled {
                restoringScroll = false
                pendingRestoreID = nil
            }
        }
        guard items.contains(where: { $0.id == id }) else { return }
        var tx = Transaction()
        tx.disablesAnimations = true
        await Task.yield()
        for interval in [80, 120, 0] {
            guard !Task.isCancelled else { return }
            withTransaction(tx) { proxy.scrollTo(id, anchor: .top) }
            if interval > 0 { try? await ddSleep(milliseconds: Double(interval)) }
        }
        DYLiveModel.log("DDCOMMENTMEM scrolled aweme=\(aweme.id.suffix(6)) to=\(id.suffix(6)) top_now=\(topVisibleID?.suffix(6) ?? "-")")
    }

    private func restoreUpstreamCommentPosition(_ proxy: ScrollViewProxy, to id: String?) {
        guard let id, items.contains(where: { $0.id == id }) else { restoringScroll = false; return }
        var tx = Transaction(); tx.disablesAnimations = true
        DispatchQueue.main.async {
            withTransaction(tx) { proxy.scrollTo(id, anchor: .top) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                withTransaction(tx) { proxy.scrollTo(id, anchor: .top) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withTransaction(tx) { proxy.scrollTo(id, anchor: .top) }
                    restoringScroll = false
                    pendingRestoreID = nil
                    DYLiveModel.log("DDCOMMENTMEM scrolled aweme=\(aweme.id.suffix(6)) to=\(id.suffix(6)) top_now=\(topVisibleID?.suffix(6) ?? "-")")
                }
            }
        }
    }

    private var inputBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            if showAt { atPanel }
            if let r = replyTo {
                HStack {
                    Text("回复 @\(r.name)").font(.caption).foregroundStyle(.themeTextSecondary).lineLimit(1)
                    Spacer()
                    Button { replyTo = nil; replyParent = nil; inputFocused = false } label: { Image(systemName: "xmark.circle.fill").font(.caption) }
                        .buttonStyle(.plain).foregroundStyle(.themeTextSecondary)
                }
            }
            if sendErr == Self.waitSignText {
                DYSignWaitHint(bridge: bridge, color: theme.status.danger.color(for: scheme))
                    .accessibilityIdentifier("douyin.comment.sendErr")
            } else if let e = sendErr {
                Text(e).font(.caption2)
                    .foregroundStyle(e == Self.signDoneText ? theme.status.success.color(for: scheme) : theme.status.danger.color(for: scheme))
                    .accessibilityIdentifier("douyin.comment.sendErr")
            }
            if imageLoading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text("处理图片…").font(.caption2).foregroundStyle(.themeTextSecondary)
                }
            } else if let img = imageDraft {
                ZStack(alignment: .topTrailing) {
                    Image(uiImage: img.preview).resizable().scaledToFill()
                        .frame(width: 64, height: 64)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    Button { clearCommentImage() } label: {
                        Image(systemName: "xmark.circle.fill").font(.body)
                            .symbolRenderingMode(.palette).foregroundStyle(DDPalette.onMedia, .black.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                    .offset(x: 6, y: -6)
                    .disabled(sending)
                    .accessibilityLabel("移除图片")
                    .accessibilityIdentifier("douyin.comment.image.remove")
                }
                .padding(.top, 6)
                .accessibilityIdentifier("douyin.comment.image.preview")
            }
            HStack(spacing: 8) {
                Button {
                    showEmoji.toggle()
                    showAt = false
                    if showEmoji, emojis.isEmpty { Task { emojis = await bridge.emojiList() } }
                } label: {
                    Image(systemName: showEmoji ? "keyboard" : "face.smiling")
                        .font(.body).foregroundStyle(showEmoji ? theme.accent.color(for: scheme) : .themeTextSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douyin.comment.emoji")
                Button {
                    showAt.toggle()
                    showEmoji = false
                    if showAt { Task { await loadFriends() } }
                } label: {
                    Image(systemName: "at").font(.body.weight(.medium))
                        .foregroundStyle(showAt ? theme.accent.color(for: scheme) : .themeTextSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("douyin.comment.at")
                DDPhotoPicker(onPick: { raw in Task { await loadCommentImage(raw) } }) {
                    Image(systemName: "photo").font(.body)
                        .foregroundStyle(imageDraft != nil ? theme.accent.color(for: scheme) : .themeTextSecondary)
                }
                .buttonStyle(.plain)
                .disabled(sending)
                .accessibilityLabel("添加图片")
                .accessibilityIdentifier("douyin.comment.image")
                TextField(replyTo == nil ? "说点什么…" : "回复 \(replyTo!.name)", text: $draft)
                    .lineLimit(4)
                    .focused($inputFocused)
                    .ddOnChange(of: inputFocused) { _, on in if on { DYCommentTiming.composeBegan() } }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .frame(minHeight: usesClassicComments ? 44 : nil)
                    .foregroundStyle(DDPalette.textPrimary)
                    .ddLiquidGlassCapsule(interactive: false)
                    .accessibilityIdentifier("douyin.comment.input")
                if inputFocused {
                    Button { inputFocused = false } label: {
                        Image(systemName: "keyboard.chevron.compact.down").font(.body)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.themeTextSecondary)
                    .accessibilityLabel("收起键盘")
                    .accessibilityIdentifier("douyin.comment.dismissKeyboard")
                }
                Button { Task { await send() } } label: {
                    if sending { ProgressView().controlSize(.small) }
                    else { Image(systemName: "paperplane.fill").font(.body.weight(.semibold)) }
                }
                .buttonStyle(.plain)
                .foregroundStyle(hasCommentContent ? theme.accent.color(for: scheme) : Color.secondary)
                .disabled(!hasCommentContent || sending || imageLoading)
                .accessibilityIdentifier("douyin.comment.send")
            }
            if showEmoji {
                if emojis.isEmpty {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini)
                        Text("加载表情…").font(.caption2).foregroundStyle(.themeTextSecondary)
                    }
                    .frame(height: 60)
                } else {
                    ScrollView {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 8), spacing: 8) {
                            ForEach(emojis) { e in
                                Button { draft += e.displayName } label: {
                                    CachedAsyncImage(url: e.url.flatMap(URL.init(string:)), thumbnailMaxPixel: 90) { img in
                                        img.resizable().scaledToFit()
                                    } placeholder: { Color.clear }
                                    .frame(width: 30, height: 30)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(height: 150)
                    .accessibilityIdentifier("douyin.comment.emojis")
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, usesClassicComments ? 6 : 8)
        .padding(.bottom, usesClassicComments ? max(18, bottomSafeArea + 4) : 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.comments.composer")
        .task { try? await ddSleep(milliseconds: Double(1200)); await DYEmojiStore.shared.load(bridge: bridge) } // 214 个表情并发下载别压在打开动画上
        .task {
            try? await ddSleep(milliseconds: Double(600))
            guard mySec == nil, let me = try? await bridge.selfProfile() else { return }
            mySec = me.secUid; myName = me.name; myAvatar = me.avatar
        }
        .task { restoreDraft() }
        .ddOnChange(of: draft) { _, text in
            // 草稿落盘防抖：以前每敲一字整表 JSON 写 UserDefaults，输入发涩
            draftSaveTask?.cancel()
            let key = currentDraftKey
            draftSaveTask = Task { @MainActor in
                try? await ddSleep(milliseconds: 400)
                guard !Task.isCancelled else { return }
                DYCommentDraftStore.save(key, text: text)
            }
            // @ 的昵称被删掉就把实体一并撤掉，免得手打同名又误带旧 uid
            if !draftMentions.isEmpty {
                draftMentions.removeAll { !text.contains("@\($0.name)") }
            }
            if text.hasSuffix("@") { showAt = true; Task { await loadFriends() } }
        }
        .ddOnChange(of: replyTo?.id) { _, _ in switchDraftTarget() }
        // 选着要回复的人 / 输入框里有字：半折叠下半屏不切成触控板（DYTouchpad）
        .ddOnChange(of: replyTo != nil, initial: true) { _, busy in DYTouchpadHold.shared.composing = busy }
        .onDisappear { DYTouchpadHold.shared.composing = false }
        .alert("这条可能已经发出去了", isPresented: Binding(get: { confirmResend != nil }, set: { if !$0 { confirmResend = nil } })) {
            Button("仍要重发") { if let id = confirmResend { Task { await deliver(id) } }; confirmResend = nil }
            Button("先不发", role: .cancel) { confirmResend = nil }
        } message: { Text("抖音没给明确结果。重发前建议先下拉刷新看看评论区有没有这条，否则可能发两条。") }
        .alert("删除这条评论？", isPresented: Binding(get: { deletingComment != nil }, set: { if !$0 { deletingComment = nil } })) {
            Button("删除", role: .destructive) {
                if let c = deletingComment { Task { await deleteComment(c, parent: deletingParent) } }
                deletingComment = nil
            }
            Button("取消", role: .cancel) { deletingComment = nil }
        } message: { Text("删除后找不回来。") }
    }

    /// 拉「我关注的人」给 @ 面板用
    /// @ 顺序以官方 familiar/atlist 返回为准（互关/最近互动在前），本地不重排；
    /// 每次打开都刷新（旧列表先顶着显示），分页拉全保序去重，以前只拉第一页 20 个且永不刷新
    private func loadFriends() async {
        guard !atLoading else { return }
        atLoading = true
        defer { atLoading = false }
        do {
            var all: [DYFriend] = []
            var seen = Set<String>()
            var cursor = "0"
            for _ in 0..<4 {
                let r = try await bridge.followingUsers(cursor: cursor)
                for u in r.items where seen.insert(u.id).inserted { all.append(u) }
                if !r.hasMore || r.cursor == cursor { break }
                cursor = r.cursor
            }
            if !all.isEmpty { friends = all }
            atError = all.isEmpty ? "没拿到朋友列表（可能未登录）" : nil
        } catch {
            if friends.isEmpty { atError = "朋友列表加载失败：\(error.localizedDescription)" }
        }
    }

    /// @ 面板：官方朋友列表原序，不拿评论区的人凑数（顺序与官方对不上）
    @ViewBuilder
    private var atPanel: some View {
        let people: [DYFriend] = friends
        // 跟抖音一致：输入框上方一排头像 + 昵称，横滑
        VStack(alignment: .leading, spacing: 4) {
            if atLoading {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("加载朋友…").font(.caption2).foregroundStyle(.themeTextSecondary)
                }
                .padding(.vertical, 8)
            } else if people.isEmpty {
                Text(atError ?? "没有可 @ 的人").font(.caption2).foregroundStyle(.themeTextSecondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 18) {
                        ForEach(people, id: \.id) { u in
                            Button {
                                // 打 @ 呼出的面板：把末尾那个 @ 换掉，别拼成 @@昵称
                                if draft.hasSuffix("@") { draft = String(draft.dropLast()) }
                                draft += "@\(u.name) "
                                draftMentions.append(DYCommentMention(name: u.name, uid: u.uid, secUid: u.secUid))
                                showAt = false
                                inputFocused = true
                            } label: {
                                VStack(spacing: 5) {
                                    CachedAsyncImage(url: u.avatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 96) { img in
                                        img.resizable().scaledToFill()
                                    } placeholder: { Color.primary.opacity(0.08) }
                                    .frame(width: 50, height: 50).clipShape(Circle())
                                    Text(u.name)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.themeTextPrimary)
                                        .lineLimit(1)
                                        .frame(width: 56)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 2)
                    .padding(.vertical, 6)
                }
                .frame(height: 92)
            }
        }
        .padding(.top, 2)
    }

    /// 有字或有图就能发（网页同款：带图时正文可以为空）
    private var currentDraftKey: String {
        DYCommentDraftStore.id(aweme.id, top: replyParent ?? replyTo?.id, to: replyParent == nil ? nil : replyTo?.id)
    }

    /// 打开评论区：把这条作品上次没发的草稿放回来
    private func restoreDraft() {
        draftKey = currentDraftKey
        if draft.isEmpty, let saved = DYCommentDraftStore.load(currentDraftKey) { draft = saved }
    }

    /// 换了回复对象：旧目标的草稿已随打字存好；新目标有草稿就换上，没有就保留当前输入
    private func switchDraftTarget() {
        let key = currentDraftKey
        guard key != draftKey else { return }
        if let old = draftKey { DYCommentDraftStore.save(old, text: draft) }
        draftKey = key
        if let saved = DYCommentDraftStore.load(key) { draft = saved }
    }

    private var hasCommentContent: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || imageDraft != nil
    }

    private func clearCommentImage() {
        imagePickToken = UUID(); imageDraft = nil; imageUploaded = nil
    }

    /// raw 是 DDPhotoPicker（PHPicker 桥接）回调的原始图片数据，
    /// nil = 读取失败；用户取消选图不会走到这里。
    private func loadCommentImage(_ raw: Data?) async {
        let token = UUID()
        imagePickToken = token
        imageLoading = true
        defer { imageLoading = false }
        imageUploaded = nil
        guard let raw else {
            imageDraft = nil
            sendErr = "没能读取这张图片"
            return
        }
        let prepared = await Task.detached(priority: .userInitiated) { DYCommentImagePrep.prepare(raw) }.value
        guard imagePickToken == token else { return }   // 处理期间又换了一张或点了移除
        if let prepared {
            imageDraft = prepared; sendErr = nil
        } else {
            imageDraft = nil
            sendErr = "这张图片用不了（格式不支持或太大）"
        }
    }

    /// 点发送：先把评论放进列表（发送中），输入框立刻清空可继续操作；结果回来再更新那一行。
    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard hasCommentContent, !sending, !imageLoading else { return }
        // 原生直发纯文字评论不靠签名页；带图仍要等签名页
        guard bridge.signReady || (DYNative.enabled && DYNative.writeEnabled && imageDraft == nil) else { waitForSigning(); return }
        // 回楼中楼：reply_id 必须是一级评论，被回的那条放 reply_to_reply_id（网页同款）
        let top = replyParent ?? replyTo?.id
        let to = replyParent == nil ? nil : replyTo?.id
        let localID = DYPendingSend.prefix + UUID().uuidString
        pending[localID] = DYPendingSend(text: text, imageDraft: imageDraft, uploaded: imageUploaded, top: top, replyTo: to,
                                         replyTarget: replyTo, sentAt: Date().timeIntervalSince1970,
                                         mentions: draftMentions)
        let local = DYComment(id: localID, text: text, name: myName ?? "我", avatar: myAvatar, digg: 0,
                              time: Date().timeIntervalSince1970, replies: 0, ip: nil, sec: mySec,
                              parent: top, replyTo: to)
        var tx = Transaction(); tx.disablesAnimations = true
        withTransaction(tx) {
            if let top { replies[top, default: []].insert(local, at: 0) } else { items.insert(local, at: 0) }
            draft = ""; replyTo = nil; replyParent = nil; sendErr = nil; draftMentions = []
        }
        draftSaveTask?.cancel()
        DYCommentDraftStore.remove(currentDraftKey)
        clearCommentImage()
        inputFocused = false
        await deliver(localID)
    }

    static let waitSignText = "等待签名完成才可以发送评论"
    static let signDoneText = "签名完成，现在可以发送了"

    /// 签名完成：等待提示换成「现在可以发送了」，3 秒后自己消失
    private func signDone(_ ok: Bool) {
        guard ok, sendErr == Self.waitSignText else { return }
        sendErr = Self.signDoneText
        Task { @MainActor in
            try? await ddSleep(seconds: Double(3))
            if sendErr == Self.signDoneText { sendErr = nil }
        }
    }

    /// 签名没完成：什么都不发、草稿原样留着，提示一句并在后台把签名准备好；完成后提示自动消失
    private func waitForSigning() {
        sendErr = Self.waitSignText
        DYLiveModel.log("DDSIGN send-blocked waiting")
        Task { await bridge.prepareSigning() }
    }

    /// 真正发出去。只对这一条本地评论负责：成功换成服务器那条，失败/不明就地标在那一行上。
    private func deliver(_ localID: String) async {
        guard var job = pending[localID] else { return }
        guard bridge.signReady || (DYNative.enabled && DYNative.writeEnabled && job.imageDraft == nil) else { waitForSigning(); return }
        job.state = .sending; pending[localID] = job
        sending = true
        defer { sending = false }
        do {
            // 先传图再发评论；图传上去了但评论没发成时留着结果，重发不重传
            var image: DYImageXUploadResult?
            if let img = job.imageDraft {
                if job.uploaded == nil {
                    do { job.uploaded = try await bridge.uploadCommentImage(img.data, fileName: img.fileName, measured: img.measured) }
                    catch { throw DYError.bad("图片没传上去：\(error.localizedDescription)") }
                    pending[localID]?.uploaded = job.uploaded
                }
                image = job.uploaded
            }
            let c = try await bridge.publishComment(aweme.id, text: job.text, replyID: job.top,
                                                    replyToReplyID: job.replyTo, image: image,
                                                    mentions: job.mentions)
            replaceLocal(localID, with: c, top: job.top)
            pending[localID] = nil
            if job.top == nil { total += 1 }
        } catch is DYLoginExpired {
            pending[localID]?.state = .failed("抖音拦下了这条（需要验证或暂时受限）")
            sendErr = "抖音拦下了这次评论（需要验证或暂时受限）；评论留在列表里，处理后可点重发"
            DYRelogin.start { showRelogin = true }
        } catch let e as DYCommentUnconfirmed {
            pending[localID]?.state = .unknown(e.message)
        } catch {
            pending[localID]?.state = .failed(error.localizedDescription)
        }
    }

    private func replaceLocal(_ localID: String, with c: DYComment, top: String?) {
        if let top, let i = replies[top]?.firstIndex(where: { $0.id == localID }) { replies[top]?[i] = c }
        else if let i = items.firstIndex(where: { $0.id == localID }) { items[i] = c }
    }

    private func removeLocal(_ localID: String) {
        guard let job = pending.removeValue(forKey: localID) else { return }
        if let top = job.top { replies[top]?.removeAll { $0.id == localID } } else { items.removeAll { $0.id == localID } }
    }

    /// 失败那条「改一改」：拿回输入框（文字、图片、回复目标都还原），列表里那条撤掉
    private func editLocal(_ localID: String) {
        guard let job = pending[localID] else { return }
        removeLocal(localID)
        replyTo = job.replyTarget; replyParent = job.replyTarget == nil ? nil : (job.top == job.replyTarget?.id ? nil : job.top)
        draft = job.text; imageDraft = job.imageDraft; imageUploaded = job.uploaded
        draftMentions = job.mentions
        inputFocused = true
    }

    @ViewBuilder
    private func row(_ c: DYComment, parent: String?) -> some View {
        if let job = pending[c.id] {
            VStack(alignment: .leading, spacing: 6) {
                rowBody(c).opacity(job.state == .sending ? 0.6 : 1)
                pendingStatus(c.id, job)
            }
            .accessibilityIdentifier("douyin.comment.pending")
        } else {
            sentRow(c, parent: parent)
        }
    }

    @ViewBuilder
    private func pendingStatus(_ id: String, _ job: DYPendingSend) -> some View {
        let danger = theme.status.danger.color(for: scheme)
        HStack(spacing: 12) {
            switch job.state {
            case .sending:
                ProgressView().controlSize(.mini)
                Text("发送中…").foregroundStyle(.themeTextSecondary)
            case .failed(let why):
                Label("没发出去：\(why)", systemImage: "exclamationmark.circle.fill").foregroundStyle(danger).lineLimit(2)
                Spacer(minLength: 4)
                Button("重发") { Task { await deliver(id) } }.disabled(sending).accessibilityIdentifier("douyin.comment.retry")
                Button("改一改") { editLocal(id) }
                Button("删除", role: .destructive) { removeLocal(id) }
            case .unknown(let why):
                Label(why, systemImage: "questionmark.circle.fill").foregroundStyle(.themeTextSecondary).lineLimit(2)
                Spacer(minLength: 4)
                Button("仍要重发") { confirmResend = id }.disabled(sending).accessibilityIdentifier("douyin.comment.retry")
                Button("删除", role: .destructive) { removeLocal(id) }
            }
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .padding(.leading, 42)
    }

    private func sentRow(_ c: DYComment, parent: String?) -> some View {
        rowBody(c)
            .contentShape(Rectangle())
            .onTapGesture {
                if inputFocused, replyTo?.id == c.id { inputFocused = false; return }   // 再点同一条 = 收键盘
                replyTo = c; replyParent = parent ?? c.parent
                if replyAutoKeyboard { inputFocused = true }
            }
            .padding(highlight == c.id ? 6 : 0)
            .background {
                if highlight == c.id {
                    RoundedRectangle(cornerRadius: 10).fill(theme.accent.color(for: scheme).opacity(0.16))
                }
            }
            .accessibilityIdentifier(highlight == c.id ? "douyin.comment.focused" : "douyin.comment.row")
            .contextMenu {
                Button(translated[c.id] == nil ? "翻译" : "查看原文", systemImage: "character.bubble") {
                    if translated[c.id] != nil { translated[c.id] = nil } else { Task { await translate(c) } }
                }
                .accessibilityIdentifier("douyin.comment.translate")
                Button("复制", systemImage: "doc.on.doc") { UIPasteboard.general.string = c.text }
                if canDelete(c) {
                    Button("删除", systemImage: "trash", role: .destructive) {
                        deletingParent = parent ?? c.parent
                        deletingComment = c
                    }
                    .accessibilityIdentifier("douyin.comment.delete")
                }
            }
    }

    /// 评论翻译（comment/translate）：结果只放在内存里，关掉评论区就没了
    private func translate(_ c: DYComment) async {
        do {
            let t = try await bridge.translateComment(c)
            translated[c.id] = t
        } catch { DYLiveModel.log("DDCOMMENT translate err \(error.localizedDescription)") }
    }

    /// 能删的评论：我自己发的，或者这条作品是我的（作者能删自己作品下的评论）。认不出我是谁时不给删。
    private func canDelete(_ c: DYComment) -> Bool {
        guard !DYPendingSend.isLocal(c.id), let me = mySec, !me.isEmpty else { return false }
        return c.sec == me || aweme.author.secUid == me
    }

    /// 删除评论。抖音确认了才从列表里拿掉；失败时原样留着并说明原因。
    private func deleteComment(_ c: DYComment, parent: String?) async {
        guard !deleteBusy else { return }
        deleteBusy = true
        defer { deleteBusy = false }
        do {
            switch try await bridge.deleteComment(c.id) {
            case .ok:
                if let parent, replies[parent]?.contains(where: { $0.id == c.id }) == true {
                    replies[parent]?.removeAll { $0.id == c.id }
                } else {
                    items.removeAll { $0.id == c.id }
                    replies[c.id] = nil
                }
                if replyTo?.id == c.id { replyTo = nil; replyParent = nil }
                if total > 0 { total -= 1 }
                sendErr = nil
            case .notLoggedIn:
                sendErr = "抖音未登录"
            case .failed(let why):
                sendErr = "没删掉：" + why
            }
        } catch {
            sendErr = "没删掉：" + error.localizedDescription
        }
    }

    /// 楼中楼回复的是哪位：先在已加载的回复里按被回复评论的 cid 找，找不到再用接口给的昵称。
    /// 直接回一级评论（没有 reply_to_reply_id）不标，上下文本来就是那条一级评论。
    private func replyTargetName(_ c: DYComment) -> String? {
        if c.replyTo != nil, let t = pending[c.id]?.replyTarget, !t.name.isEmpty { return t.name }
        guard let to = c.replyTo, !to.isEmpty, to != c.parent else { return nil }
        var pool = c.parent.flatMap { replies[$0] } ?? []
        if pool.isEmpty { pool = replies.values.flatMap { $0 } }
        if let hit = pool.first(where: { $0.id == to }), !hit.name.isEmpty { return hit.name }
        if let n = c.replyToName, !n.isEmpty { return n }
        return nil
    }

    /// 头像 / 昵称可点进作者主页。没有 sec_uid（匿名、已注销）或是本地待发送的评论时原样显示，点击仍落到整行的回复。
    @ViewBuilder
    private func authorLink<Label: View>(_ c: DYComment, @ViewBuilder label: () -> Label) -> some View {
        if let open = openCommentAuthor, let sec = c.sec, !sec.isEmpty, !DYPendingSend.isLocal(c.id) {
            Button {
                open(DYAweme.Author(name: c.name, avatar: c.avatar, secUid: sec, uid: c.uid))
            } label: { label() }
            .buttonStyle(.plain)
            .accessibilityIdentifier("douyin.comment.author")
        } else {
            label()
        }
    }

    /// 这条评论是视频作者本人发的（一级评论和楼中楼都用同一判断）。
    private func isVideoAuthor(_ c: DYComment) -> Bool {
        guard !DYPendingSend.isLocal(c.id) else { return false }
        if let s = c.sec, !s.isEmpty, let a = aweme.author.secUid, !a.isEmpty { return s == a }
        if let u = c.uid, !u.isEmpty, let a = aweme.author.uid, !a.isEmpty { return u == a }
        return false
    }

    private func rowBody(_ c: DYComment) -> some View {
        HStack(alignment: .top, spacing: 10) {
            authorLink(c) {
                CachedAsyncImage(url: c.avatar.flatMap(URL.init(string:)), thumbnailMaxPixel: 96) { img in img.resizable().scaledToFill() }
                    placeholder: { Color.primary.opacity(0.08) }
                    .frame(width: 32, height: 32).clipShape(Circle())
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    authorLink(c) { Text(c.name).font(.caption.weight(.semibold)).lineLimit(1) }
                    if isVideoAuthor(c) {
                        Text("作者").font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(DDPalette.onMedia)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(theme.status.danger.color(for: scheme)))
                            .accessibilityIdentifier("douyin.comment.authorBadge")
                    }
                    if let to = replyTargetName(c) {
                        Image(systemName: "arrowtriangle.right.fill").font(.system(size: 7))
                        Text(to).font(.caption.weight(.semibold)).lineLimit(1)
                            .accessibilityIdentifier("douyin.comment.replyto")
                    }
                }
                .foregroundStyle(.themeTextSecondary)
                if !c.text.isEmpty {
                    DYEmojiStore.shared.rich(translated[c.id] ?? c.text).font(.subheadline).foregroundStyle(.themeTextPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if translated[c.id] != nil {
                        Text("已翻译 · 长按查看原文").font(.caption2).foregroundStyle(.themeTextSecondary)
                            .accessibilityIdentifier("douyin.comment.translated")
                    }
                }
                DYCommentMedia(comment: c)
                HStack(spacing: 8) {
                    Text(DYFormat.time(c.time))
                    if let ip = c.ip, !ip.isEmpty { Text(ip) }
                }
                .font(.caption2).foregroundStyle(.themeTextSecondary)
            }
            Spacer(minLength: 4)
            if !DYPendingSend.isLocal(c.id) { commentDigg(c) }
        }
    }

    private func commentDigg(_ c: DYComment) -> some View {
        let on = digged.contains(c.id)
        let n = diggShown[c.id] ?? c.digg
        return Button { Task { await toggleDigg(c) } } label: {
            VStack(spacing: 2) {
                Image(systemName: on ? "heart.fill" : "heart").font(.caption)
                Text(DYFormat.count(max(0, n))).font(.caption2)
            }
            .foregroundStyle(on ? theme.status.danger.color(for: scheme) : Color.themeTextSecondary)
            .frame(minWidth: 32, minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("douyin.comment.digg")
    }

    private func toggleDigg(_ c: DYComment) async {
        let want = !digged.contains(c.id)
        let before = diggShown[c.id] ?? c.digg
        if want { digged.insert(c.id) } else { digged.remove(c.id) }
        diggShown[c.id] = max(0, before + (want ? 1 : -1))
        do {
            switch try await bridge.diggComment(c.id, awemeID: aweme.id, like: want) {
            case .ok:
                break
            case .notLoggedIn:
                revertDigg(c, want: want, before: before)
                sendErr = "抖音未登录"
            case .failed(let why):
                revertDigg(c, want: want, before: before)
                sendErr = why
            }
        } catch {
            revertDigg(c, want: want, before: before)
            sendErr = error.localizedDescription
        }
    }

    private func revertDigg(_ c: DYComment, want: Bool, before: Int) {
        if want { digged.remove(c.id) } else { digged.insert(c.id) }
        diggShown[c.id] = before
    }

    @ViewBuilder
    private func replyBlock(_ c: DYComment) -> some View {
        let got = replies[c.id] ?? []
        VStack(alignment: .leading, spacing: 10) {
            ForEach(got) { r in row(r, parent: c.id).id(r.id) }
            if replyErr[c.id] != nil {
                Button { replyErr[c.id] = nil; Task { await loadReplies(c) } } label: {
                    Text("回复加载失败，点此重试").font(.caption).foregroundStyle(.themeTextSecondary)
                }
                .buttonStyle(.plain)
                .padding(.top, 12)
            } else if replies[c.id] == nil || (replyMore[c.id] ?? false) {
                Button { Task { await loadReplies(c) } } label: {
                    HStack(spacing: 6) {
                        Rectangle().fill(Color.secondary.opacity(0.5)).frame(width: 18, height: 1)
                        Text(replies[c.id] == nil ? "展开 \(c.replies) 条回复" : "展开更多回复")
                        if replyLoading.contains(c.id) { ProgressView().controlSize(.mini) }
                    }
                    .font(.caption.weight(.medium)).foregroundStyle(.themeTextSecondary)
                }
                .buttonStyle(.plain)
                // 和上方回复拉开距离，避免误点到回复评论
                .padding(.top, 12)
                .accessibilityIdentifier("douyin.replies")
            }
        }
        .padding(.leading, 42)
    }

    /// insert_ids 回来后：一级评论已在第一条；楼中楼挂在它的 pinned 里，先塞进回复区再高亮
    private func applyFocus(_ f: DYCommentFocus, page: [DYComment]) {
        // 接口两种形态（2026-11 实测）：
        // A. 一级评论排第一，楼中楼挂在它的 reply_comment 里；
        // B. 一级评论没回来时，楼中楼本身直接排在一级列表第一条（reply_id = 一级评论）。
        let top = f.parentCid ?? f.cid
        var target: String?
        if let head = page.first(where: { $0.id == top }) {
            if f.parentCid != nil, let pinned = head.pinned, !pinned.isEmpty {
                replies[top] = pinned
                replyMore[top] = head.replies > pinned.count
            }
            target = (replies[top] ?? []).contains { $0.id == f.cid } ? f.cid : top
        }
        if target == nil || target == top, page.contains(where: { $0.id == f.cid }) { target = f.cid }
        // 「@我的」通知只带被 @ 那条的 cid，不知道它是不是楼中楼（parentCid 为空）。
        // 接口把它挂在某条一级评论的 reply_comment 里回来时，上面两步都找不到 → 误报「已删除」。
        // 兜底：在本页所有一级评论的 pinned 里找它，找到就按楼中楼展开并定位。
        if target == nil, let owner = page.first(where: { ($0.pinned ?? []).contains { $0.id == f.cid } }), let pinned = owner.pinned {
            replies[owner.id] = pinned
            replyMore[owner.id] = owner.replies > pinned.count
            target = f.cid
        }
        guard let target else {
            focusMiss = true
            DYLiveModel.log("DDFOCUS miss aweme=\(f.awemeID) cid=\(f.cid) parent=\(f.parentCid ?? "-")")
            return
        }
        let head = page.first(where: { $0.id == top })
        DYLiveModel.log("DDFOCUS hit aweme=\(f.awemeID) cid=\(f.cid) parent=\(f.parentCid ?? "-") target=\(target) pinned=\(head?.pinned?.count ?? 0) reply=\(f.startReply ? 1 : 0)")
        if f.startReply, let c = page.first(where: { $0.id == target }) ?? replies[top]?.first(where: { $0.id == target }) {
            replyTo = c
            replyParent = target == top ? nil : top
            inputFocused = true
        }
        Task { @MainActor in
            try? await ddSleep(milliseconds: Double(250))
            highlight = target
            try? await ddSleep(seconds: Double(6))
            withAnimation(.easeOut(duration: 0.8)) { if highlight == target { highlight = nil } }
        }
    }

    private func loadReplies(_ c: DYComment) async {
        guard !replyLoading.contains(c.id) else { return }
        replyLoading.insert(c.id)
        defer { replyLoading.remove(c.id) }
        let targetID = aweme.id
        do {
            let r = try await bridge.fetchReplies(targetID, commentID: c.id, cursor: replyCursor[c.id] ?? 0)
            guard aweme.id == targetID else { return }
            DYLiveModel.log("DDREPLY cid=\(c.id) n=\(r.items.count) first=\(r.items.first?.text ?? "-")")
            var seen = Set((replies[c.id] ?? []).map(\.id))
            let oldCursor = replyCursor[c.id] ?? 0
            let freshReplies = r.items.filter { seen.insert($0.id).inserted }
            replies[c.id, default: []].append(contentsOf: freshReplies)
            replyCursor[c.id] = r.cursor
            replyMore[c.id] = r.hasMore && r.cursor != oldCursor && !freshReplies.isEmpty
            replyErr[c.id] = nil
        } catch {
            DYLiveModel.log("DDREPLY cid=\(c.id) error=\(error)")
            replyErr[c.id] = "回复加载失败：\(error.localizedDescription)"
        }
    }

    private func load() async {
        if items.isEmpty, focus == nil, !restoredFromMemory, let m = DYCommentMemory.shared.take(aweme.id) {
            // 关掉再开：直接用上次加载好的评论和楼中楼，不重新拉
            restoredFromMemory = true
            items = m.items; cursor = m.cursor; hasMore = m.hasMore; total = m.total
            replies = m.replies; replyCursor = m.replyCursor; replyMore = m.replyMore
            digged = m.digged; diggShown = m.diggShown
            topBox.id = m.topID
            if !showsCaption, let t = m.topID, t != m.items.first?.id {
                restoringScroll = true
                pendingRestoreID = t
            }
            DYLiveModel.log("DDCOMMENTMEM restore aweme=\(aweme.id.suffix(6)) n=\(m.items.count) top=\(m.topID?.suffix(6) ?? "-")")
            return
        }
        guard !loading, hasMore else { return }
        let targetID = aweme.id
        let generation = loadGeneration
        loading = true
        defer { if generation == loadGeneration { loading = false } }
        do {
            let first = cursor == 0 && items.isEmpty
            let ins = first ? focus.map { f in [f.parentCid, f.cid].compactMap { $0 }.joined(separator: ",") } : nil
            let r = try await bridge.fetchComments(targetID, cursor: cursor, insert: ins)
            // 上一条视频的请求迟到回来：整批丢弃，绝不 append 进当前视频的评论区
            guard aweme.id == targetID, generation == loadGeneration else { return }
            var seen = Set(items.map(\.id))
            let oldCursor = cursor
            let freshComments = r.items.filter { seen.insert($0.id).inserted }
            // 展开动画期间整批一次赋值：以前逐条 insert digged + 多次写状态，
            // 面板 body 在呈现动画里反复重算，展开明显顿一下
            var nextDigged = digged
            for c in r.items where c.userDigged == 1 { nextDigged.insert(c.id) }
            var tx = Transaction(); tx.disablesAnimations = true
            withTransaction(tx) {
                items.append(contentsOf: freshComments)
                digged = nextDigged
                cursor = r.cursor
                hasMore = r.hasMore && r.cursor != oldCursor && !freshComments.isEmpty
                total = max(total, r.total, aweme.stats.comment)
                error = nil
            }
            if let f = focus, first { applyFocus(f, page: r.items) }
            #if DEBUG
            if ProcessInfo.processInfo.environment["DOUYIXIA_AUTOREPLY"] == "1", let c = items.first(where: { $0.replies > 0 }), replies[c.id] == nil {
                Task { await loadReplies(c) }
            }
            #endif
        } catch {
            guard aweme.id == targetID, generation == loadGeneration else { return }
            self.error = error.localizedDescription
            hasMore = false
        }
    }
}

// MARK: - 评论配图 / 表情包贴纸

/// 评论里的图片与贴纸：缩略图按原比例限高显示，点开全屏横滑看原图（同图集用 TabView 分页）
struct DYCommentMedia: View {
    let comment: DYComment
    @State private var viewer: DYCommentViewerTarget?

    private var pics: [DYCommentImage] { comment.images ?? [] }

    var body: some View {
        // 评论图片也走原生看大图（照片 App 同款：缩放 / 双击 / 下滑关闭）
        content.dyPhotoViewer(Binding(
            get: { viewer.map { t in DYPhotoViewerTarget(urls: t.images.compactMap { URL(string: $0.full) }, start: t.start, tapToClose: true) } },
            set: { if $0 == nil { viewer = nil } }))
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) { media }
    }

    @ViewBuilder
    private var media: some View {
        if let s = comment.sticker {
            // 贴纸：表情包尺寸，不放大
            thumb(s, maxSide: 96)
                .onTapGesture { viewer = DYCommentViewerTarget(images: [s], start: 0) }
                .accessibilityIdentifier("douyin.comment.sticker")
        }
        if !pics.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(pics.prefix(3).enumerated()), id: \.offset) { i, img in
                    thumb(img, maxSide: pics.count == 1 ? 160 : 96)
                        .overlay(alignment: .bottomTrailing) {
                            if i == 2, pics.count > 3 {
                                Text("+\(pics.count - 3)").font(.caption.weight(.bold)).foregroundStyle(DDPalette.textPrimary)
                                    .padding(.horizontal, 7).padding(.vertical, 4).ddSystemGlassStatic(in: .capsule)
                                    .padding(4)
                            }
                        }
                        .onTapGesture { viewer = DYCommentViewerTarget(images: pics, start: i) }
                }
            }
            .accessibilityIdentifier("douyin.comment.images")
        }
    }

    private func thumb(_ img: DYCommentImage, maxSide: CGFloat) -> some View {
        let ratio = (img.w > 0 && img.h > 0) ? img.w / img.h : 1
        let w = ratio >= 1 ? maxSide : maxSide * ratio
        let h = ratio >= 1 ? maxSide / ratio : maxSide
        return CachedAsyncImage(url: URL(string: img.thumb), thumbnailMaxPixel: maxSide > 120 ? 480 : 288) { i in i.resizable().scaledToFill() }
            placeholder: { Color.primary.opacity(0.08) }
            .frame(width: max(w, 44), height: max(h, 44))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
    }
}

struct DYCommentViewerTarget: Identifiable {
    let id = UUID()
    let images: [DYCommentImage]
    let start: Int
}

private struct DYTopChromeFrameKey: PreferenceKey {
    static var defaultValue: CGRect { .zero }
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let next = nextValue()
        if next.maxY > value.maxY { value = next }
    }
}

#if DEBUG
extension DYFeedModel {
    static var hashtagFixtures: [DYAweme] {
        if let stream = ProcessInfo.processInfo.environment["DOUYIXIA_STREAM_FIXTURE_URL"] {
            let duration = ProcessInfo.processInfo.environment["DOUYIXIA_STREAM_FIXTURE_DURATION"].flatMap(Double.init) ?? 600
            var item = DYAweme(id: "7000000000000000001", desc: "边下边播测试", width: 540, height: 960, duration: duration,
                               play: stream, cover: nil, images: [], author: .init(name: "本地测试", avatar: nil, secUid: nil),
                               stats: .init(digg: 0, comment: 0, collect: 0, share: 0), music: "", userDigged: nil, isCollect: nil)
            item.gears = [.init(res: 1080, url: stream), .init(res: 720, url: stream + "?g=720"), .init(res: 540, url: stream + "?g=540")]
            if let u = URL(string: stream) { DYStreamStore.shared.register(item, remote: u) }
            return [item]
        }
        return hashtagFixtureItems
    }
    private static var hashtagFixtureItems: [DYAweme] {
        let grid = ProcessInfo.processInfo.environment["DOUYIXIA_GRID_FIXTURE"] == "1"
        let offlineFixture = ProcessInfo.processInfo.environment["DOUYIXIA_OFFLINE_FIXTURE_URL"]
        let playable = ProcessInfo.processInfo.environment["DOUYIXIA_PLAYBACK_FIXTURE"] == "1" || offlineFixture != nil
        let regionFixture = ProcessInfo.processInfo.environment["DOUYIXIA_REGION_FIXTURE"] == "1"
        let video = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("search-playback-fixture.mp4")
        return [("hashtag-cat", "日常 #猫咪 #旅行\n" + String(repeating: "这段简介用于检查展开后的标签点击与换行。", count: 8) + " #摄影"),
         ("hashtag-travel", "周末记录 #旅行"),
         ("hashtag-plain", "这是一段没有标签的普通简介，提到猫咪也不会被屏蔽。")].map { id, text in
            let portrait = offlineFixture != nil && id == "hashtag-travel"
            var item = DYAweme(id: regionFixture && id == "hashtag-travel" ? "7707976793810111778" : id,
                    desc: text, width: playable ? (portrait ? 360 : 640) : 1080,
                    height: playable ? (portrait ? 640 : 360) : 1920, duration: playable ? 60 : 0,
                    play: offlineFixture ?? (playable ? video.absoluteString : nil),
                    cover: nil, images: grid ? ["data:image/svg+xml,%3Csvg xmlns=%27http://www.w3.org/2000/svg%27 width=%271%27 height=%271%27/%3E"] : [], author: .init(name: "标签功能测试", avatar: nil, secUid: nil),
                    stats: .init(digg: 0, comment: 0, collect: 0, share: 0), music: "",
                    userDigged: nil, isCollect: nil, publishedAt: 1,
                    hashtagNames: id == "hashtag-cat" ? ["猫咪", "旅行", "摄影", "美食", "科技", "自然", "城市漫步", "运动"] : nil)
            if regionFixture {
                item.publicationCityCode = id == "hashtag-cat" ? "440300" : id == "hashtag-plain" ? "2197820" : nil
                item.publicationCountry = id == "hashtag-cat" ? "CN" : id == "hashtag-plain" ? "FJ" : nil
                item.aiDeclaration = "作者声明：内容由 AI 生成"
            }
            return item
        }
    }
}
#endif

// MARK: - 推荐流共用操作（默认/简洁/极简 与 经典 两套根视图共用，别再各写一份）

@MainActor
extension DYFeedModel {
    /// Prepare separately so an empty, failed or cancelled request cannot erase playback.
    /// Callers hold their refresh guard while waiting for existing prefetch work.
    /// want = 刷新后想要的条数。首批走下拉刷新语义（pull_type=1）真拉官方新一批；
    /// 新条优先，不够再续拉补齐（总页数封顶，不连打几十次接口触发限流）。
    /// 官方算法若仍回当前头部同一批，不再把它们全排除后误报「刷新失败」：
    /// 用官方这批替换（顺序以官方为准），只有接口真失败/真空才算失败。
    func prepareRefresh(_ bridge: DouyinBridge, excludingCurrentItems: Bool = true, want: Int = 6) async throws -> DYFeedModel {
        // 以前等预取最长 5 秒才开始刷新，点刷新先干等。最多等 0.8 秒；
        // 旧预取回来时 replaceRecommendations 已 reset 换代次，旧结果会被丢弃不覆盖新批。
        var waited = 0
        while excludingCurrentItems, loading, waited < 8 {
            try await ddSleep(milliseconds: Double(100))
            waited += 1
        }
        let refreshT0 = Date()
        try Task.checkCancellation()
        let previous = Set(items.map(\.id)).union(pool.map(\.id))
        DYSeenHistory.shared.markBatch(Array(previous))
        let replacement = DYFeedModel(defaults: defaults)
        replacement.screenWide = screenWide
        replacement.usingAppSource = usingAppSource
        // 首批只要一屏多一点就上屏（主页 want=18 时先拿 8），剩余替换后后台补到 36
        await replacement.loadMore(bridge, want: min(want, 8), pullDownRefresh: true, maxPages: 3)
        try Task.checkCancellation()
        if excludingCurrentItems {
            // 至少凑够一屏新条就够换，剩余由调用方替换后 loadMore 补齐
            let freshTarget = min(want, 6)
            var rounds = 0
            while replacement.items.filter({ !previous.contains($0.id) }).count
                    + replacement.pool.filter({ !previous.contains($0.id) }).count < freshTarget,
                  rounds < 2 {
                rounds += 1
                let before = replacement.items.count + replacement.pool.count
                await replacement.loadMore(bridge, want: min(want, 8), maxPages: 2)
                try Task.checkCancellation()
                // 官方不再给新条（零增长）就停，不无限打接口
                if replacement.items.count + replacement.pool.count <= before { break }
            }
            // 只留新条：官方回的全是看过的就如实为空，调用方保留当前画面提示，
            // 绝不把同一批放回来装刷新成功（洋洋：推荐每次都是重复的）
            replacement.items.removeAll { previous.contains($0.id) }
            replacement.pool.removeAll { previous.contains($0.id) }
            if replacement.items.count < want {
                replacement.fill(want - replacement.items.count, relaxed: true)
            }
        }
        usingAppSource = replacement.usingAppSource
        DYLiveModel.log("DDREFRESH prepare ms=\(Int(Date().timeIntervalSince(refreshT0) * 1000)) items=\(replacement.items.count) pool=\(replacement.pool.count) app=\(usingAppSource ? 1 : 0)")
        return replacement
    }

    func replaceRecommendations(with replacement: DYFeedModel) {
        guard !replacement.items.isEmpty else { return }
        reset()
        var seenIDs = Set<String>()
        items = allowedRecommendations(replacement.items).filter { seenIDs.insert($0.id).inserted }
        pool = allowedRecommendations(replacement.pool).filter { seenIDs.insert($0.id).inserted }
        liked.formUnion(replacement.liked)
        collected.formUnion(replacement.collected)
    }

    func recoverOnline(with replacement: DYFeedModel, keeping local: DYAweme?, excluding consumed: Set<String>) -> DYAweme? {
        var seen = consumed
        let fresh = allowedRecommendations(replacement.items).filter { !failedRecommendationIDs.contains($0.id) && seen.insert($0.id).inserted }
        guard let first = local ?? fresh.first, !fresh.isEmpty else { return nil }
        // Keep the mounted page and its AVPlayer when the current offline video is still playing.
        items = (local.map { [$0] } ?? []) + fresh
        pool = allowedRecommendations(replacement.pool).filter { !failedRecommendationIDs.contains($0.id) && seen.insert($0.id).inserted }
        liked.formUnion(replacement.liked)
        collected.formUnion(replacement.collected)
        hasMore = replacement.hasMore
        error = nil
        offlinePlayback = false
        return first
    }

    func toggleLike(_ id: String, force: Bool?, bridge: DouyinBridge) {
        let has = self.liked.contains(id)
        let want = force ?? !has
        guard want != has else { return }
        let item = self.items.first(where: { $0.id == id })
        let previousDigged = item?.userDigged
        if want { self.liked.insert(id) } else { self.liked.remove(id) }
        if let item { DDRecommendRanker.shared.recordLike(item, liked: want) }
        if let index = self.items.firstIndex(where: { $0.id == id }) {
            self.items[index].userDigged = want ? 1 : 0
        }
        let itemType = item?.diggItemType ?? 0
        func rollback(_ message: String) {
            if want { self.liked.remove(id) } else { self.liked.insert(id) }
            if let index = self.items.firstIndex(where: { $0.id == id }) {
                self.items[index].userDigged = previousDigged
            }
            self.showToast(message)
        }
        Task {
            do {
                switch try await bridge.digg(id, like: want, itemType: itemType) {
                case .ok:
                    let latest = self.items.first(where: { $0.id == id }) ?? item
                    DYLikeSyncCenter.shared.record(id: id, item: latest, liked: want)
                case .notLoggedIn:
                    rollback("抖音未登录：菜单 → 网页版 / 登录")
                case .failed(let why):
                    rollback("点赞失败：\(why)")
                }
            } catch {
                #if DEBUG
                ddWrite("DDACT digg ERROR \(error)")
                #endif
                rollback("点赞失败：\(error.localizedDescription)")
            }
        }
    }

    func applyExternalLikeChange(_ change: DYLikeChange?) {
        guard let change else { return }
        if change.liked { liked.insert(change.id) } else { liked.remove(change.id) }
        if let index = items.firstIndex(where: { $0.id == change.id }) {
            items[index].userDigged = change.liked ? 1 : 0
        }
    }

    func syncLikedOverrides() {
        let overrides = DYLikeSyncCenter.shared.overrides
        guard !overrides.isEmpty else { return }
        for (id, want) in overrides {
            if want { liked.insert(id) } else { liked.remove(id) }
        }
        for index in items.indices {
            if let want = overrides[items[index].id] {
                items[index].userDigged = want ? 1 : 0
            }
        }
    }
    func toggleCollect(_ id: String, bridge: DouyinBridge) {
        let has = self.collected.contains(id)
        let want = !has
        if want { self.collected.insert(id) } else { self.collected.remove(id) }
        if let item = self.items.first(where: { $0.id == id }) { DDRecommendRanker.shared.recordCollect(item, collected: want) }
        Task {
            do {
                switch try await bridge.favorite(id, add: want) {
                case .ok:
                    await MainActor.run {
                        if want { DYCollectPrompt.shared.show(id, owner: .feed) } else { self.showToast("已取消收藏") }
                    }
                case .notLoggedIn:
                    await MainActor.run {
                        if want { self.collected.remove(id) } else { self.collected.insert(id) }
                        self.showToast("抖音未登录：菜单 → 网页版 / 登录")
                    }
                case .failed(let why):
                    await MainActor.run {
                        if want { self.collected.remove(id) } else { self.collected.insert(id) }
                        self.showToast("收藏失败：\(why)")
                    }
                }
            } catch {
                #if DEBUG
                ddWrite("DDACT fav ERROR \(error)")
                #endif
                await MainActor.run {
                    if want { self.collected.remove(id) } else { self.collected.insert(id) }
                    self.showToast("收藏失败：\(error.localizedDescription)")
                }
            }
        }
    }
    /// 两套根视图的 saveSession 都会调：记下当前条与各条进度，供切换界面模式后的另一套根视图接手。
    func noteCurrent(_ id: String, positions: [String: Double]) {
        handoffCurrentID = id
        handoffPositions = positions
    }

    /// 新根视图初始化时取：当前条还在列表里才算数；正在播的那条用播放器的实时进度（比 5 秒一次的存档新）。
    func handoff() -> (currentID: String, positions: [String: Double])? {
        guard let id = handoffCurrentID, items.contains(where: { $0.id == id }) else { return nil }
        var positions = handoffPositions
        if DDNowPlaying.id == id, DDNowPlaying.time.isFinite { positions[id] = max(0, DDNowPlaying.time) }
        return (id, positions)
    }

    /// 启动秒开：先恢复上次会话；没有会话就从本地已缓存未看的视频按竖横比例挑 6 条。
    /// 返回要定位的当前条和各条进度；都没有返回 nil。
    func restoreForLaunch() -> (currentID: String?, positions: [String: Double])? {
        guard !didRestoreForLaunch else { return nil }
        didRestoreForLaunch = true
        // 启动先清掉上次看过的缓存，避免重启后又被当成「待看」塞回推荐里
        Task { await DYVideoCache.shared.purgeWatched() }
        DispatchQueue.global(qos: .utility).async { DYStreamStore.shared.trim() }
        var result: (currentID: String?, positions: [String: Double])?
        // 启动不再恢复上次会话的条目：抖音播放地址带签名，过一段时间就 403，
        // 拿旧条目起播会一直等到超时（实测有条等了 56.93 秒）。
        // 启动先用「已缓存、还没看过」的本地视频秒开，随后由 loadMore 拉新推荐。
        // 冷启动只读一次缓存目录：原来下面又读一遍，启动主线程上白做一次文件扫描。
        var cached = DYVideoCache.pendingSnapshot()
        // 重进不自动播之前的视频（洋洋 2026-12-24 提出、2026-12-26 复发）：
        // 1.5.5 只排除上次会话「当前条」一条不够——秒开池里其余条目是上次会话
        // 排队预下载的下一批（saveSession 窗口当前条前后各 20 条），缓存索引里
        // 仍是「没看过」；已看名单又是 2 秒合并写盘、按账号分文件，卡退/被杀/
        // 掉登录切到 guest 名单时都可能查不到，seedPool 的 unseen 过滤就漏过去，
        // 首屏把上次队列的第一条自己播起来。冷启动把整个上次会话窗口排除出
        // 秒开池并整批记已看/已看缓存；池里只剩真正没排进过上次会话的新缓存，
        // 没有就等 loadMore 新拉推荐首条上屏，不拿旧条目凑秒开。
        if let session = DYFeedSession.load() {
            let previousIDs = Set(session.items.map(\.id)).union([session.currentID])
            let before = cached.count
            cached.removeAll { previousIDs.contains($0.id) }
            DYSeenHistory.shared.markBatch(Array(previousIDs))
            Task { await DYVideoCache.shared.markListWatched(Array(previousIDs)) }
            DYLiveModel.log("DDREENTER cold excludePrev=\(before - cached.count)/\(before) window=\(previousIDs.count) poolLeft=\(cached.count)")
        }
        // 双保险：已看名单里有的也不进秒开池（不只靠 seedPool 的注入过滤）
        cached.removeAll { DYSeenHistory.shared.contains($0.id) }
        if items.isEmpty, !cached.isEmpty {
            seedPool(cached)
            // 先按竖横比例排；比例凑不齐也照原顺序补满——推荐还没拉回来之前，只有这些本地缓存的能播。
            // 以前凑不齐就停（真机日志：本地有 4 条却只排进 1 条），上滑没有下一条可去，像卡住。
            let strict = fill(6)
            if strict < 6 { fill(6 - strict, relaxed: true) }
            markAccountState(cached)
            result = (items.first?.id, [:])
            DYLiveModel.log("DDCACHE 启动从缓存起播 n=\(items.count)/\(cached.count)")
        }
        seedPool(cached)
        return result
    }

    private func markAccountState(_ list: [DYAweme]) {
        let newLiked = Set(list.filter { $0.userDigged == 1 }.map(\.id)).subtracting(liked)
        if !newLiked.isEmpty { liked.formUnion(newLiked) }
        let newCollected = Set(list.filter { $0.isCollect == 1 }.map(\.id)).subtracting(collected)
        if !newCollected.isEmpty { collected.formUnion(newCollected) }
    }

    func showToast(_ s: String) {
        self.toast = s
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            guard let self else { return }
            if self.toast == s { self.toast = nil }
        }
    }

    static let refreshingToast = "正在刷新视频…"
    /// 刷新推荐期间常亮的提示：不自动消失，由刷新结果（已刷新 / 没有新推荐 / 失败）替换，或刷新结束时收起。
    func showRefreshingToast() {
        if toast != Self.refreshingToast { toast = Self.refreshingToast }
    }
    /// 刷新结束还停在「正在刷新」（被取消、请求出错）时收起；已换成结果提示的不动。
    func endRefreshingToast() {
        if toast == Self.refreshingToast { toast = nil }
    }
}

/// 铺满/还原：两枚对角框，统一圆头笔画，不使用粗箭头。
struct DYFitCornerGlyph: Shape {
    var inward: Bool
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let a = rect.width * 0.17, b = rect.width * 0.83
        let leg = rect.width * 0.29
        if inward {
            p.move(to: CGPoint(x: a, y: a + leg)); p.addLine(to: CGPoint(x: a + leg, y: a + leg)); p.addLine(to: CGPoint(x: a + leg, y: a))
            p.move(to: CGPoint(x: b, y: b - leg)); p.addLine(to: CGPoint(x: b - leg, y: b - leg)); p.addLine(to: CGPoint(x: b - leg, y: b))
        } else {
            p.move(to: CGPoint(x: a, y: a + leg)); p.addLine(to: CGPoint(x: a, y: a)); p.addLine(to: CGPoint(x: a + leg, y: a))
            p.move(to: CGPoint(x: b - leg, y: b)); p.addLine(to: CGPoint(x: b, y: b)); p.addLine(to: CGPoint(x: b, y: b - leg))
        }
        return p
    }
}

/// 评论区位置记忆（内存里，按视频 id，最多记 20 条视频）。
/// 关掉评论区再打开：不重新加载，评论、展开的楼中楼、点赞状态原样恢复，并滚回上次看到的那条。
@MainActor
final class DYCommentMemory {
    static let shared = DYCommentMemory()
    struct Entry {
        var items: [DYComment]; var cursor: Int; var hasMore: Bool; var total: Int
        var replies: [String: [DYComment]]; var replyCursor: [String: Int]; var replyMore: [String: Bool]
        var digged: Set<String>; var diggShown: [String: Int]
        var topID: String?
    }
    private var store: [String: Entry] = [:]
    private var order: [String] = []
    private let limit = 20

    func put(_ id: String, _ e: Entry) {
        store[id] = e
        order.removeAll { $0 == id }; order.append(id)
        while order.count > limit { store[order.removeFirst()] = nil }
    }
    /// 取出不删：同一条视频反复开关都能恢复
    func take(_ id: String) -> Entry? { store[id] }
    private var prefetching: Set<String> = []
    /// 悬浮菜单展开/拖到评论时预取首屏：松手打开面板直接命中内存，
    /// 不等网络。已有缓存或正在预取不重复拉；失败静默（打开时正常拉）。
    func prefetch(_ id: String, bridge: DouyinBridge) {
        guard store[id] == nil, !prefetching.contains(id) else { return }
        prefetching.insert(id)
        Task { @MainActor in
            defer { prefetching.remove(id) }
            guard store[id] == nil,
                  let r = try? await bridge.fetchComments(id, cursor: 0) else { return }
            var digged: Set<String> = []
            for c in r.items where c.userDigged == 1 { digged.insert(c.id) }
            // 首屏头像提前下采样备好：展开动画里不再现下载/解码一排头像
            for c in r.items.prefix(8) {
                if let u = c.avatar.flatMap(URL.init(string:)) {
                    Task(priority: .utility) { _ = await ImageCache.shared.loadThumb(u, maxPixel: 96) }
                }
            }
            put(id, Entry(items: r.items, cursor: r.cursor,
                          hasMore: r.hasMore && !r.items.isEmpty, total: r.total,
                          replies: [:], replyCursor: [:], replyMore: [:],
                          digged: digged, diggShown: [:], topID: nil))
        }
    }
}

/// 跟踪评论列表里「当前最上面那条」一级评论
struct DYCommentTopTracker: ViewModifier {
    let ids: [String]
    @Binding var top: String?
    /// 正在滚回记忆位置时暂停记录（否则刚打开那一帧会把「第一条」写进去，覆盖掉记忆）
    var paused = false
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { visible in
                guard !paused else { return }
                // 可见集合按列表顺序取第一个，就是屏幕最上面那条
                let set = Set(visible)
                if let first = ids.first(where: { set.contains($0) }) { top = first }
            }
        } else {
            content
        }
    }
}

/// 签名未完成时的提示：带倒计时，让用户知道大概还要等几秒
struct DYSignWaitHint: View {
    @ObservedObject var bridge: DouyinBridge
    let color: Color
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 5) {
                ProgressView().controlSize(.mini)
                Text(Self.text(left: bridge.signSecondsLeft(now: ctx.date)))
                    .font(.caption2).foregroundStyle(color)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .combine)
    }

    static func text(left: Int?) -> String {
        if let left { return "等待签名完成才可以发送评论，约 \(left) 秒后再点发送" }
        return "等待签名完成才可以发送评论，马上就好"
    }
}


