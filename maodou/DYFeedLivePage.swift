import AVFoundation
import SwiftUI

/// 推荐流新增内容的开关（设置 → 推荐与内容）。
enum DYFeedExtras {
    /// 「推荐里插入直播间」开关（设置 → 推荐）。默认关：所有推荐内容不含直播，
    /// 直播只在直播页签；打开后推荐（沉浸流 + 三布局网格）里会出现直播间。
    static let liveKey = "douyin_feed_live_v1"
    /// 视频上的商品胶囊（小黄车）
    static let productKey = "douyin_feed_product_v1"
    /// 推荐里显示广告（默认开，和官方一样；关掉后推荐里不再出现广告）
    static let adKey = "douyin_feed_ads_v1"
    static var liveEnabled: Bool {
        UserDefaults.standard.object(forKey: liveKey) as? Bool ?? false
    }
}

extension DYAweme.FeedLive {
    var room: DYLiveRoom {
        DYLiveRoom(id: roomID, webRid: webRid, title: title, owner: owner, avatar: avatar, cover: cover,
                   viewers: viewers, hls: hls, flv: flv, portrait: portrait, def: def,
                   ownerSec: ownerSec, ownerUID: ownerUID, ownerFollow: ownerFollow, product: product)
    }
}

/// 推荐流里的直播间
/// 刷到就直接放直播画面（静音跟随全局），没出画前先铺封面；下方居中一颗「点击进入直播间」，
/// 左下角「直播中」+ 主播名 + 标题。点按钮 / 点画面进入完整直播间（弹幕、商品都在那边）。
/// 只有当前页拉流，滑走即停，不占后台带宽。
struct DYFeedLivePage: View {
    let item: DYAweme
    let live: DYAweme.FeedLive
    let isCurrent: Bool
    let insets: EdgeInsets
    let onEnter: (DYLiveRoom) -> Void
    /// 划到时主播已经下播：由列表提示「直播间已关闭」、切到下一条并删掉这张卡
    var onEnded: () -> Void = {}
    @StateObject private var holder = DYFeedLivePlayerHolder()
    private var player: VLCPlayerController { holder.player }
    @State private var playingSource: DYLiveStream?
    @State private var started = false
    @State private var suspendedForInactivity = false
    /// DDPlayback 登记 id 与所在遮罩层级（首页 0）：转发面板/沉浸退出等 cover
    /// 盖上来时由 DDPlayback 统一停声，遮罩释放再恢复，不再只靠 isCurrent 翻假
    @State private var playbackID = UUID()
    @Environment(\.ddCoverLevel) private var coverLevel
    /// 被 cover 暂停中（画面/连接保留，释放遮罩 resume 同一路，不重连）
    @State private var coverSuspended = false
    @State private var sourceIndex = 0
    @State private var failed = false
    /// 主播已经下播：不再连，交给列表删卡
    @State private var ended = false
    /// 变成当前条的时刻：记「视频划到直播 → 直播出画」等了多久（DDFEEDLIVE firstframe）
    @State private var shownAt: CFTimeInterval = 0
    /// 从预热拿来的那一路（有值时用它，不用自己的 player）
    @State private var warm: DYFeedLiveWarm.Handle?
    @AppStorage("douyin_muted_v1") private var muted = false
    /// 正在跑的「把音量拉回来」循环：撤权 / 离开时必须取消（以前划走后它还会把直播声音拉回来 = 回响）
    @State private var restoreTask: Task<Void, Never>?
    @State private var stallTask: Task<Void, Never>?
    @State private var stallRetries = 0
    /// 黑边填充跟视频共用设置
    @AppStorage(DYLetterboxFill.key) private var letterboxBlur = DYLetterboxFill.defaultOn
    @Environment(\.appTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var hSize
    @Environment(\.verticalSizeClass) private var vSize
    @AppStorage(DYVideoFit.preferenceKey) private var fillWidth = true
    @State private var liveLikes: Int?
    @State private var liveViewers: String?
    @State private var liveTotal: String?

    /// 沉浸：更多菜单里的沉浸模式（DYImmersiveState）或经典底栏的沉浸（duoCleanScreen）
    @Environment(\.duoCleanScreen) private var cleanScreen
    @ObservedObject private var immersiveState = DYImmersiveState.shared
    private var menuImmersive: Bool { immersiveState.on }
    private var immersed: Bool { menuImmersive || cleanScreen }

    private var room: DYLiveRoom { live.room }
    private var fg: Color { theme.media.onMedia.color(for: scheme) }

    var body: some View {
        ZStack {
            Color.black
            // 黑边填充：画面没铺满（横屏直播 / 竖屏直播在折叠屏外屏）时用直播封面模糊铺底，只处理一次、不截画面
            if letterboxBlur {
                DYCoverBackdrop(url: live.cover.flatMap(URL.init(string:)))
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("douyin.feed.live.letterbox.cover")
            }
            if isCurrent {
                // 预热过（上一条时已在后台连上）就用那一路，划到就有画面；否则现连
                DYFeedLiveVideo(controller: warm?.controller ?? player, warmView: warm?.view, portrait: live.portrait, fillWidth: fillWidth) {
                    stallRetries = 0
                    guard shownAt > 0 else { return }
                    DYLiveModel.log("DDFEEDLIVE firstframe room=\(live.roomID.suffix(6)) wait=\(Int((CACurrentMediaTime() - shownAt) * 1000))ms src=\(sourceIndex) warm=\(warm != nil)")
                    shownAt = 0
                }
                .id(warm?.roomID ?? "cold")
            }
            if isCurrent, room.isAudioOnly, !ended { DYLiveAudioOnlyCover(room: room) }
            // 同抖音 App：「点击进入直播间」放在下方居中、紧挨左下信息上面，不挡画面中间
            VStack(spacing: 14) {
                Spacer()
                if !ended {
                    enterButton
                        .frame(maxWidth: .infinity)
                }
                VStack(alignment: .leading, spacing: 6) {
                    if !ended {
                        Text("直播中")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(fg)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 3).fill(theme.status.danger.color(for: scheme)))
                    }
                    // 同普通视频左下角：@博主名 + 标题（两行），字号 / 颜色跟视频页一致
                    Text("@" + live.owner).font(.headline.weight(.bold)).foregroundStyle(fg).lineLimit(1)
                    Text(live.title.isEmpty ? "\(live.owner) 正在直播" : live.title)
                        .font(.subheadline).foregroundStyle(fg.opacity(0.9))
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("douyin.feed.live.title")
                }
                .themeShadow(.mediaLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                .padding(.trailing, 80)
                // 沉浸时左下信息淡出；「点击进入直播间」保留，直播没有暂停态，靠它提示可以进
                .opacity(immersed ? 0 : 1)
                .allowsHitTesting(!immersed)
                .accessibilityHidden(immersed)
            }
            .padding(.bottom, max(insets.bottom, 12) + 28)
            // 沉浸时按视频页按钮列的同一套定位放退出键，落在视频页「更多」的位置
            if menuImmersive {
                HStack(alignment: .bottom, spacing: 12) {
                    Spacer(minLength: 0)
                    immersiveColumn
                        .offset(x: DYDuoMetrics.actionRailHorizontalOffset(
                            isRegular: hSize == .regular,
                            trailingInset: max(insets.trailing, DYDuoMetrics.windowRightInset),
                            columnWidth: 54, outerPadding: 12,
                            opticalLeadingInset: theme.media.expandedRailOpticalInset))
                        .modifier(DYRailReservedNudge())
                        .offset(x: hSize == .compact ? -9 : 0)
                        .padding(.bottom, vSize == .compact ? 8 : 56)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, max(insets.bottom, 18) + 36)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
        .onTapGesture { if !ended { enter() } }
        .ignoresSafeArea()
        .onAppear { registerPlayback(); if isCurrent { start() } }
        // isCurrent 翻转时重新登记：stop/start 闭包捕获的是登记那一刻的 isCurrent，
        // 不刷新会让迟到的遮罩恢复误判「还是当前条」复活已划走的直播
        .ddOnChange(of: isCurrent) { _, cur in registerPlayback(); cur ? start() : stop() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            suspendForInactivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            suspendForInactivity()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            guard suspendedForInactivity else { return }
            suspendedForInactivity = false
            guard isCurrent, !started, !ended else { return }
            stallRetries = 0
            start()
        }
        // 离开直播的声音由分页器抬手事件驱动（DDAudioFloor），跟预热开不开无关：
        // 短视频之间抬手后旧页还响到停住（无缝衔接），直播不行——抬手要从这一间离开就立刻静音，
        // 不等约 0.22 秒后的停住 / isCurrent 变 false。只有明确的回弹 / 取消才把声音还回来。
        .onReceive(NotificationCenter.default.publisher(for: DDAudioFloor.changed)) { note in
            guard started else { return }
            let phase = note.userInfo?["phase"] as? String
            let from = note.userInfo?["from"] as? String
            let to = note.userInfo?["to"] as? String
            let isRevoke = phase == DDAudioFloor.Phase.revoke.rawValue
            if (isRevoke && (from == item.id || !DDAudioFloor.may(item.id)))
                || (!isRevoke && to != item.id && isCurrent) {
                restoreTask?.cancel(); restoreTask = nil
                let c = warm?.controller ?? player
                DYFeedLiveWarm.silenceNow(c)
                // 只静音不够：VLC 的静音是软件音量，只管还没送出去的音频；已经排进系统音频输出的
                // 几百毫秒照样响完。暂停会当场停掉音频单元并清空这段缓冲，这才是手指一抬就没声。
                c.pause()
                DYLiveModel.log("DDLIVEAUDIO lift-mute+pause room=\(live.roomID.suffix(6))")
                DDAudioFloor.noteRevoked(item.id, engine: "vlc-live")
            } else if phase == DDAudioFloor.Phase.cancel.rawValue, to == item.id, isCurrent, !muted, !coverSuspended {
                // 没翻过去（回弹 / 手势取消）：声音还回来
                DYLiveModel.log("DDLIVEAUDIO bounce-unmute room=\(live.roomID.suffix(6)) ep=\(DDAudioFloor.epoch)")
                (warm?.controller ?? player).resume()
                if DYFeedLiveWarm.plain { unmuteSoon(warm?.controller ?? player) }
                else if let t = DDAudioFloor.token(item.id) { restoreVolume(warm?.controller ?? player, token: t) }
            }
        }
        .ddOnChange(of: muted) { _, m in
            let c = warm?.controller ?? player
            if m {
                restoreTask?.cancel(); restoreTask = nil
                c.outputMuted = true; c.mediaPlayer.audio?.isMuted = true
            } else if started, isCurrent, !coverSuspended, DYFeedLiveWarm.plain {
                c.outputMuted = false
                c.mediaPlayer.audio?.isMuted = false
                c.mediaPlayer.audio?.volume = 100
            } else if started, isCurrent, !coverSuspended, let t = DDAudioFloor.token(item.id) {
                c.outputMuted = false
                restoreVolume(c, token: t)
            }
        }

        .onDisappear { DDPlayback.shared.unregister(playbackID); stop() }
        .task(id: isCurrent ? live.webRid : "") {
            guard isCurrent, !live.webRid.isEmpty else { return }
            if let c = DYLiveEnterClient.cachedStats(webRid: live.webRid) { liveLikes = c.like; liveViewers = c.viewers; liveTotal = c.total; return }
            if let c = await DYLiveEnterClient.stats(webRid: live.webRid) { liveLikes = c.like; liveViewers = c.viewers; liveTotal = c.total }
            else if isCurrent, DYLiveEnterClient.isEnded(webRid: live.webRid) { markEnded() }
        }
        .accessibilityIdentifier("douyin.feed.live")
    }

    /// 沉浸时的按钮列：照视频页按钮列的结构（同样的按钮个数和间距）占位但不显示，
    /// 下面放退出沉浸，这样它和视频页的退出键（在「更多」位）上下对齐
    private var immersiveColumn: some View {
        var slots = [
            DYRailSlot(id: "douyin.feed.live.immersive.like", icon: "heart", text: "0", tint: fg, action: {}),
            DYRailSlot(id: "douyin.feed.live.immersive.comments", icon: "ellipsis.bubble", text: "0", tint: fg, action: {}),
            DYRailSlot(id: "douyin.feed.live.immersive.collect", icon: "star", text: "0", tint: fg, action: {}),
        ]
        slots.append(DYRailSlot(id: "douyin.feed.live.immersive.search", icon: "magnifyingglass", tint: fg, action: {}))
        slots.append(DYRailSlot.fit(fill: fillWidth, tint: fg, id: "douyin.feed.live.immersive.fit") {})
        return VStack(spacing: theme.media.actionGroupSpacing) {
            DYRailCapsule(slots: slots)
                .hidden()
                .accessibilityHidden(true)
            exitImmersiveButton
        }
        .themeShadow(.mediaLabel)
    }

    private var exitImmersiveButton: some View {
        DYImmersiveExitButton(tint: fg, hidesWhilePlaying: false) {
            withAnimation(.easeOut(duration: 0.2)) { immersiveState.on = false }
        }
    }

    private var enterButton: some View {
        Button(action: enter) {
            HStack(spacing: 6) {
                Image(systemName: "chart.bar.fill")
                Text(failed ? "直播加载失败，点击进入直播间" : (live.viewers.isEmpty ? "点击进入直播间" : "点击进入直播间 · \(live.viewers)人在看"))
            }
            .font(.subheadline)
            .foregroundStyle(DDPalette.textPrimary)
            .padding(.horizontal, 16).padding(.vertical, 8)
            .ddSystemGlassStatic(in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("douyin.feed.live.enter")
    }

    private func enter() {
        handOffOrStop()
        DYLiveModel.log("DDFEEDLIVE enter room=\(live.roomID) rid=\(live.webRid)")
        onEnter(room)
    }

    private func handOffOrStop() {
        let c = warm?.controller ?? player
        guard started, let source = playingSource, c.mediaPlayer.hasVideoOut, c.videoSize.width > 0,
              let view = warm?.view ?? (c.boundSurface as? VLCPlayerUIView) else { stop(); return }
        started = false
        coverSuspended = false
        shownAt = 0
        restoreTask?.cancel(); restoreTask = nil
        c.onError = nil
        view.handedOff = true
        if warm != nil { warm = nil } else { holder.detach() }
        DYFeedLiveWarm.shared.handOff(.init(roomID: live.roomID, source: source, controller: c, view: view))
    }

    /// 主播已下播：停掉正在连的那一路，不再重连
    private func markEnded() {
        guard !ended else { return }
        ended = true
        DYLiveModel.log("DDFEEDLIVE ended room=\(live.roomID.suffix(6))")
        stop()
        holder.detach()
        if isCurrent { Task { @MainActor in onEnded() } }
    }

    /// 登记到 DDPlayback：cover 盖上停声、释放恢复。后台/失焦不走这里
    /// （pauseReason 不是 .cover 时 stop 直接放行），仍由 willResign/进后台
    /// 通知的 suspendForInactivity 处理，避免和「后台播放」开关打架。
    private func registerPlayback() {
        DDPlayback.shared.register(playbackID,
                                   stop: { suspendForCover() },
                                   start: { resumeFromCover() },
                                   coverLevel: coverLevel)
    }

    private func suspendForCover() {
        guard DDPlayback.shared.pauseReason == .cover, started, !ended else { return }
        coverSuspended = true
        restoreTask?.cancel(); restoreTask = nil
        let c = warm?.controller ?? player
        DYFeedLiveWarm.silenceNow(c)
        // 只静音不够：已排进系统音频输出的几百毫秒照样响完，暂停当场清缓冲（同抬手静音）
        c.pause()
        DYLiveModel.log("DDFEEDLIVE cover-pause room=\(live.roomID.suffix(6))")
    }

    private func resumeFromCover() {
        guard coverSuspended else { return }
        coverSuspended = false
        // 迟到恢复不复活：已划走/已下播/失焦暂停中/还有别的遮罩盖着都不起播
        guard isCurrent, !ended, !suspendedForInactivity,
              DDPlayback.shared.isUncovered(level: coverLevel) else { return }
        guard started else { start(); return }   // 起播被遮罩挡住那次，释放后补起播
        let c = warm?.controller ?? player
        c.resume()
        if DYFeedLiveWarm.plain {
            c.outputMuted = muted
            if !muted { unmuteSoon(c) }
        } else {
            let token = muted ? nil : DDAudioFloor.token(item.id)
            c.outputMuted = token == nil
            if let token { restoreVolume(c, token: token) }
        }
        DYLiveModel.log("DDFEEDLIVE cover-resume room=\(live.roomID.suffix(6))")
    }

    private func start() {
        // 被遮罩盖着不起播（转发面板下分页停稳、回前台等迟到回调）；
        // 记下欠一次起播，遮罩释放时 resumeFromCover 补上
        guard DDPlayback.shared.isUncovered(level: coverLevel) else {
            if isCurrent, !ended { coverSuspended = true }
            return
        }
        guard !suspendedForInactivity else { return }
        coverSuspended = false
        if DYLiveEnterClient.isEnded(webRid: live.webRid) {
            if let w = DYFeedLiveWarm.shared.take(live.roomID) { DYFeedLiveWarm.dispose(w) }
            ended = true
            DYLiveModel.log("DDFEEDLIVE ended room=\(live.roomID.suffix(6)) skip=1")
            // 不在视图刷新途中改列表
            Task { @MainActor in onEnded() }
            return
        }
        if warm == nil, let h = DYFeedLiveWarm.shared.take(live.roomID) {
            warm = h
            playingSource = live.room.liveStreams.first
            started = true
            failed = false
            shownAt = CACurrentMediaTime()
            // 预热时是音量 0、没静音：直接把音量拉回来，声音立刻有（不走取消静音，那会重启音频输出）
            // 只有拿到出声权（分页器已提交到这一页）才拉音量；预热可以提前，出声不行
            if DYFeedLiveWarm.plain {
                // 划动时才连的那一路：已经停在这一页了，按静音设置直接出声
                h.controller.outputMuted = muted
                h.controller.mediaPlayer.audio?.isMuted = muted
                h.controller.mediaPlayer.audio?.volume = muted ? 0 : 100
            } else {
                let token = muted ? nil : DDAudioFloor.token(item.id)
                h.controller.outputMuted = token == nil
                if token == nil { h.controller.mediaPlayer.audio?.isMuted = true }
                h.controller.mediaPlayer.audio?.volume = token == nil ? 0 : 100
                if let token { noteGranted(h.controller, token: token) }
            }
            h.controller.onError = {
                Task { @MainActor in
                    // 预热那一路断了：丢掉它，走现连
                    guard started, isCurrent, let w = warm else { return }
                    warm = nil; DYFeedLiveWarm.dispose(w); started = false; start()
                }
            }
            DYLiveModel.log("DDFEEDLIVE play room=\(live.roomID) warm=1 title=\(live.title.prefix(20))")
            Self.traceAudio(h.controller, room: live.roomID, tag: "warm")
            return
        }
        let sources = room.liveStreams
        guard !sources.isEmpty else { failed = true; return }
        if sourceIndex >= sources.count { sourceIndex = 0 }
        let s = sources[sourceIndex]
        failed = false
        started = true
        // 刚离开 0.6 秒内又划回来：取消还没执行的停播；离开时音量拉到了 0，这里拉回来
        DYFeedLiveWarm.cancelPendingStop(player)
        if DYFeedLiveWarm.plain {
            player.outputMuted = muted
            // 离开 / 退出时静音过（silenceNow 把音量拉到 0），重新开播要拉回来
            if !muted { unmuteSoon(player) }
        } else {
            let token = muted ? nil : DDAudioFloor.token(item.id)
            player.outputMuted = token == nil
            if let token { restoreVolume(player, token: token) }
        }
        player.onError = { [sourceIndex] in
            Task { @MainActor in
                // 当前线路起不来就换下一条（FLV → HLS / 换清晰度），全挂了显示「加载失败」
                guard started, isCurrent else { return }
                if sourceIndex + 1 < sources.count { self.sourceIndex = sourceIndex + 1; start() } else { failed = true }
            }
        }
        if shownAt == 0 { shownAt = CACurrentMediaTime() }
        playingSource = s
        DYLiveModel.log("DDFEEDLIVE play room=\(live.roomID) q=\(s.quality) flv=\(s.isFLV) title=\(live.title.prefix(20))")
        player.play(url: s.url, headers: DYMedia.liveHeaders, cachingMs: s.cacheMS)
        Self.traceAudio(player, room: live.roomID, tag: "cold")
        armStallWatch(player)
    }

    private func armStallWatch(_ c: VLCPlayerController) {
        stallTask?.cancel()
        stallTask = Task { @MainActor [weak c] in
            var waited = 0.0
            while waited < 5 {
                try? await ddSleep(milliseconds: Double(250))
                waited += 0.25
                guard !Task.isCancelled, let c, started, isCurrent, !coverSuspended, warm == nil, c === player,
                      c.videoSize.width <= 0 else { return }
                if waited >= 2, (c.mediaPlayer.media?.statistics.decodedAudio ?? 0) <= 0,
                   (c.mediaPlayer.media?.statistics.decodedVideo ?? 0) <= 0 { break }
            }
            guard !Task.isCancelled, let c, started, isCurrent, !coverSuspended, warm == nil, c === player,
                  c.videoSize.width <= 0, stallRetries < 2 else { return }
            if DYLiveEnterClient.isEnded(webRid: live.webRid) { markEnded(); return }
            stallRetries += 1
            DYLiveModel.log("DDFEEDLIVE stall-rebuild room=\(live.roomID.suffix(6)) state=\(c.mediaPlayer.state.rawValue) try=\(stallRetries)")
            stop()
            holder.detach()
            start()
        }
    }

    /// 划到直播后 3 秒内每 100ms 记一笔音频状态：解出几块音频、播出几块、音轨号、音量、静音。
    /// 用来看「画面有了、声音晚一会」到底卡在哪一步（没解出 / 解出没播 / 播了但音量没起来）。
    private static func traceAudio(_ c: VLCPlayerController, room: String, tag: String) {
        let t0 = CACurrentMediaTime()
        Task { @MainActor [weak c] in
            var last = ""
            var firstPlayed: Int?
            for _ in 0..<30 {
                guard let c else { return }
                let st = c.mediaPlayer.media?.statistics
                let dec = Int(st?.decodedAudio ?? -1), played = Int(st?.playedAudioBuffers ?? -1), lost = Int(st?.lostAudioBuffers ?? -1)
                let a = c.mediaPlayer.audio
                let line = "dec=\(dec) played=\(played) lost=\(lost) track=\(c.mediaPlayer.currentAudioTrackIndex) vol=\(a?.volume ?? -9) mute=\(a?.isMuted == true ? 1 : 0) state=\(c.mediaPlayer.state.rawValue)"
                let ms = Int((CACurrentMediaTime() - t0) * 1000)
                if line != last { DYLiveModel.log("DDLIVEAUDIO \(tag) room=\(room.suffix(6)) +\(ms)ms \(line)"); last = line }
                if firstPlayed == nil, played > 0 { firstPlayed = played }
                try? await ddSleep(milliseconds: Double(100))
            }
        }
    }

    private func suspendForInactivity() {
        guard !DDPlayback.bgPlay, started else { return }
        suspendedForInactivity = true
        stop(immediately: true)
        holder.detach()
        DYLiveModel.log("DDFEEDLIVE inactive-stop room=\(live.roomID.suffix(6))")
        // 当前卡才拥有声音；不可让离场中的卡关闭其他页面的音频会话。
        guard isCurrent, !DDPlayback.shared.coverHold else { return }
        DDAudioKeepAlive.release()
        DDAudioSessionGate.invalidate()
        DDAudioSessionGuard.allowDeactivate {
            do {
                try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                DYLiveModel.log("DDFEEDLIVE inactive-audio-release ok")
            } catch {
                let code = (error as NSError).code
                DYLiveModel.log("DDFEEDLIVE inactive-audio-release error=\(code)")
            }
        }
    }

    private func stop(immediately: Bool = false) {
        if shownAt > 0 { DYLiveModel.log("DDFEEDLIVE leave-before-frame room=\(live.roomID.suffix(6)) after=\(Int((CACurrentMediaTime() - shownAt) * 1000))ms"); shownAt = 0 }
        coverSuspended = false
        guard started else { return }
        let t0 = CACurrentMediaTime()
        defer { let ms = Int((CACurrentMediaTime() - t0) * 1000); if ms > 8 { DYLiveModel.log("DDFEEDLIVE stop-main=\(ms)ms") } }
        started = false
        restoreTask?.cancel(); restoreTask = nil
        stallTask?.cancel(); stallTask = nil
        if let w = warm {
            warm = nil
            if immediately {
                DYFeedLiveWarm.silenceNow(w.controller)
                DYFeedLiveWarm.dispose(w)
            } else {
                DYFeedLiveWarm.disposeLater(w)
            }
        } else {
            DYFeedLiveWarm.stopLater(player, immediately: immediately)
        }
    }

    /// 静音过的这一路重新出声：音频输出建好前设音量无效，前 3 秒盯着拉回来（离开 / 退到后台立刻停手）
    private func unmuteSoon(_ c: VLCPlayerController) {
        restoreTask?.cancel()
        c.outputMuted = false
        restoreTask = Task { @MainActor [weak c] in
            for _ in 0..<30 {
                guard !Task.isCancelled, let c, !muted, started, isCurrent, !coverSuspended, DDAudioFloor.leaving == nil,
                      UIApplication.shared.applicationState == .active,
                      c === (warm?.controller ?? player) else { return }
                if let a = c.mediaPlayer.audio {
                    if a.isMuted { a.isMuted = false }
                    if a.volume == 0 { a.volume = 100 }
                }
                try? await ddSleep(milliseconds: Double(100))
            }
        }
    }

    /// 离开时把音量拉到了 0：重新开播后音频输出建好前设音量无效，前 3 秒盯着拉回 100。
    /// 每一轮都校验：出声权令牌（本次切页编号 + 条目）还有效、控制器还是这一页正在用的那只、用户没静音、
    /// 这一页还在播。任何一条不成立立刻停手——不能只看条目 id（同一间直播划走再划回来 id 不变）。
    private func restoreVolume(_ c: VLCPlayerController, token: DDAudioFloor.Token) {
        restoreTask?.cancel()
        noteGranted(c, token: token)
        restoreTask = Task { @MainActor [weak c] in
            for _ in 0..<30 {
                guard !Task.isCancelled, let c, !muted, started, !coverSuspended, DDAudioFloor.valid(token),
                      c === (warm?.controller ?? player) else { return }
                if let a = c.mediaPlayer.audio {
                    if a.isMuted { a.isMuted = false }   // 离开时静音过（DYFeedLiveWarm.silenceNow）
                    if a.volume == 0 { a.volume = 100 }
                }
                try? await ddSleep(milliseconds: Double(100))
            }
        }
    }

    /// 获权后看「真的在往外送声音」：VLC 已播出的音频块在涨、没静音、音量不为 0（指令下了 ≠ 耳朵听见）
    private func noteGranted(_ c: VLCPlayerController, token: DDAudioFloor.Token) {
        let base = Int(c.mediaPlayer.media?.statistics.playedAudioBuffers ?? 0)
        DDAudioFloor.noteGranted(item.id, engine: "vlc-live") { [weak c] in
            guard let c, let a = c.mediaPlayer.audio, !a.isMuted, a.volume > 0 else { return false }
            return Int(c.mediaPlayer.media?.statistics.playedAudioBuffers ?? 0) > base
        }
    }
}

@MainActor
final class DYFeedLivePlayerHolder: ObservableObject {
    private var current: VLCPlayerController?
    var player: VLCPlayerController {
        if let current { return current }
        let p = VLCPlayerController()
        current = p
        return p
    }
    func detach() { current = nil }
}


