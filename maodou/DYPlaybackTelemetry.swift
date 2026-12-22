import AVFoundation

/// 播放辅助：只保留功能需要的缓冲计算与评论计时。
/// 原正式包诊断遥测（KVO 观察、起播延迟打点、8ms 轮询画面移动）已删除，
/// 不再在每次划入视频时占用主线程。
@MainActor
final class DYPlaybackTelemetry {
    /// 非当前页建播放器/解首帧的延迟：错开滑动收尾动画那一帧
    static let setupDelay: TimeInterval = 0.35

    func begin(_ p: AVPlayer, id: String, duration: Double) {
        DYCommentTiming.videoBegan(id)
    }

    func end(reason: String = "leave") {}

    static func bufferedAhead(_ p: AVPlayer) -> Double {
        guard let it = p.currentItem else { return 0 }
        let now = p.currentTime()
        for r in it.loadedTimeRanges.map(\.timeRangeValue) where r.containsTime(now) || CMTimeCompare(r.start, now) <= 0 {
            let end = CMTimeGetSeconds(CMTimeRangeGetEnd(r))
            if end > now.seconds { return end - now.seconds }
        }
        return 0
    }
}
