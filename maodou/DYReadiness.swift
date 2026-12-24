import Foundation

/// 「这一条已经解码出首帧、切过去就能直接播」的登记表。
/// 没好就把页面弹回当前页（抖音原版也是等到能出画才让你翻过去）。
/// 故意做成线程安全的静态表：分页 delegate 在 UIKit 回调里同步查，不能 await。
final class DYReadiness {
    private static let lock = NSLock()
    private static var ready = Set<String>()
    private static var order: [String] = []
    private static let cap = 300

    static func mark(_ id: String) {
        lock.lock()
        if ready.insert(id).inserted {
            order.append(id)
            // 长刷只增不减会累积；只留最近 300 条（分页器只查相邻条）
            while order.count > cap { ready.remove(order.removeFirst()) }
        }
        lock.unlock()
    }

    static func clear(_ id: String) {
        lock.lock(); ready.remove(id); lock.unlock()
    }

    static func isReady(_ id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return ready.contains(id)
    }

    static func reset() {
        lock.lock(); ready.removeAll(); order.removeAll(); lock.unlock()
    }
}
