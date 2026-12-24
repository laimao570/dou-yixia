import SwiftUI
import CoreImage
import UIKit

/// 视频 / 直播没铺满时的黑边：默认纯黑（洋洋定：小画幅上下纯黑一致）；
/// 设置里手动打开才用封面模糊铺底。换键重置旧版默认开的存档。
/// 每条只处理一次封面小图（预热时就算好），之后一帧都不取，屏幕上是一张静止的图。
/// 跟随画面实时变色的环境光逐帧取图 + 多层合成，播放时发热、掉电快，已去掉。
enum DYLetterboxFill {
    static let key = "douyin_letterbox_blur_v2"
    static let defaultOn = false
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? defaultOn }
}

/// 封面一次性处理出来的模糊小图
final class DYCoverArt {
    let blurred: CGImage
    init(blurred: CGImage) { self.blurred = blurred }

    private static let cache: NSCache<NSURL, DYCoverArt> = { let c = NSCache<NSURL, DYCoverArt>(); c.countLimit = 60; c.totalCostLimit = 8 * 1024 * 1024; return c }()
    private static let ci = CIContext(options: [.cacheIntermediates: false])
    /// 封面模糊铺底的亮度（宁暗勿亮）
    static let blurBrightness: Double = 0.38

    static func cached(_ url: URL?) -> DYCoverArt? { url.flatMap { cache.object(forKey: $0 as NSURL) } }

    static func load(_ url: URL?) async -> DYCoverArt? {
        guard let url else { return nil }
        if let hit = cache.object(forKey: url as NSURL) { return hit }
        guard let img = await ImageCache.shared.loadThumb(url, maxPixel: 96), let cg = img.cgImage else { return nil }
        let art = await Task.detached(priority: .utility) { make(cg) }.value
        if let art { cache.setObject(art, forKey: url as NSURL) }
        return art
    }

    private static func make(_ cg: CGImage) -> DYCoverArt? {
        // 模糊：48px 宽，σ6，压暗后出一张小图，放大铺满（本来就是糊的，放大看不出颗粒）
        let src = CIImage(cgImage: cg)
        let k = 48 / max(src.extent.width, 1)
        let small = src.transformed(by: CGAffineTransform(scaleX: k, y: k))
        let ext = small.extent
        let b = blurBrightness
        let out = small.clampedToExtent().applyingGaussianBlur(sigma: 6).cropped(to: ext)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: b, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: b, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0)])
        let blurred = ci.createCGImage(out, from: ext)
        return blurred.map { DYCoverArt(blurred: $0) }
    }
}

/// 黑边静态填充：封面模糊铺底，只处理一次，之后不取帧、不换图
struct DYCoverBackdrop: View {
    let url: URL?
    var dim: Double = 0.22
    @State private var art: DYCoverArt?

    init(url: URL?, dim: Double = 0.22) {
        self.url = url
        self.dim = dim
        _art = State(initialValue: DYCoverArt.cached(url))
    }

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if let cg = art?.blurred {
                    Image(decorative: cg, scale: 1).resizable().interpolation(.medium).scaledToFill()
                        .frame(width: g.size.width, height: g.size.height).clipped()
                }
                // 上下同色（洋洋截图：上半模糊灰、下半纯黑，中间断层）：
                // 整屏均匀压暗一层，不再底部渐变到纯黑。小画面上下留边是同一张
                // 模糊图、同一压暗，颜色一致无断层；信息区可读性由播放页底部
                // 轻 scrim（视频层之上 140pt）负责，不靠这里压黑。
                Color.black.opacity(dim)
            }
        }
        .task(id: url) {
            // 已预热的同步拿到（init 里），没预热的现算；不做淡入，免得划过来还要等一下
            if let hit = DYCoverArt.cached(url) { if hit !== art { art = hit }; return }
            art = nil
            art = await DYCoverArt.load(url)
        }
    }
}
