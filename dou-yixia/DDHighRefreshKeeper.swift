import QuartzCore
import UIKit

/// 高刷新率保持器（借鉴 Moumusic 的 HighRefreshKeeper）：
/// 挂一个空转的 CADisplayLink，把屏幕刷新率下限抬到设备支持的最高档，
/// 避免 ProMotion 在刷视频时把刷新率降到 60 以下导致滑动发涩。
/// 与 Moumusic 的区别：不把 minimum 锁死在 120（静止画面也满帧跑会发热降频，
/// 反而更卡），下限 60、上限/期望 120；省电帧率（DDFrameRateCap）开启、
/// 低电量模式、发热 serious 以上、退后台时自动停。
@MainActor
final class DDHighRefreshKeeper {
    static let shared = DDHighRefreshKeeper()

    private var displayLink: CADisplayLink?
    private var observers: [NSObjectProtocol] = []

    private init() {}

    /// App 启动时调一次。之后靠通知自动开关，不需要别处再管。
    nonisolated func start() {
        Task { @MainActor in self.begin() }
    }

    private func begin() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIApplication.willResignActiveNotification,
            ProcessInfo.thermalStateDidChangeNotification,
            .NSProcessInfoPowerStateDidChange,
        ]
        for name in names {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.sync() }
            })
        }
        sync()
    }

    private var shouldRun: Bool {
        guard UIApplication.shared.applicationState == .active else { return false }
        guard !DDFrameRateCap.on else { return false }          // 用户开了省电帧率就尊重它
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled else { return false }
        let thermal = ProcessInfo.processInfo.thermalState
        guard thermal == .nominal || thermal == .fair else { return false }
        return UIScreen.main.maximumFramesPerSecond > 60        // 60Hz 设备没必要挂
    }

    private func sync() {
        if shouldRun {
            guard displayLink == nil else { return }
            let maximum = Float(min(120, UIScreen.main.maximumFramesPerSecond))
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: maximum, preferred: maximum)
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    @objc private func tick() {}
}
