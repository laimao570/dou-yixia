import SwiftUI
import UIKit
// mpv 兜底内核（试点）：MPVKit LGPL 版（mpvkit/MPVKit 1.1.1，mpv 0.42 / FFmpeg n9.1）。
// 只接 ShortVideoPlayer 的 startVLC 兜底位；信息流 AVPlayer 主力与直播间 VLC 都不动。
// 猫抖双包 iOS 15 兼容：MPVKit Package 声明 iOS 15+，本文件只用 iOS 15 可用 API
//（CAMetalLayer / UIViewRepresentable / Task），不引入新系统专属符号；
// 切片实际 MinimumOS 仍待编译后核对（见 1.0.2 汇报未确认项）。
// 封装为自写（双内核 + Anime4K 三档借鉴轻哩，未复制其代码）。
import Libmpv

// MARK: - 设置：兜底内核 / Anime4K 三档

/// AVPlayer 起播失败时接管的兜底内核。默认「自动」：mpv 优先接管，
/// 6 秒起不来自动回退 VLC（看门狗保留）；手动选 VLC/mpv 则按选择走。
enum DDFallbackKernel: String, CaseIterable {
    case auto, vlc, mpv
    static let key = "douyin_fallback_kernel_v1"
    var title: String { switch self { case .auto: return "自动"; case .vlc: return "VLC"; case .mpv: return "mpv" } }
    /// 自动与 mpv 都先走 mpv（自动带回退看门狗）；只有手动 VLC 才直走 VLC。
    var usesMPVFirst: Bool { self != .vlc }
    static var current: DDFallbackKernel {
        DDFallbackKernel(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto
    }
}

/// Anime4K 超分（默认「自动」）。自动：mpv 播放时短边 ≤720p 自动效率档，
/// 高清/HDR/低电量/过热自动关，不白耗电。手动效率/画质：低清（≤720p）视频
/// 主动走 mpv 超分（可感知，起播略慢更耗电），高清仍走 AVPlayer 主力。
/// 着色器来自 bloc97/Anime4K v4.0.1（MIT），构建时由 scripts/fetch-anime4k.sh 下载进包。
/// 两条链都是官方 Mode A 结构（Clamp → Restore → Upscale x2 → AutoDownscalePre → Upscale x2），
/// 效率档用 M/S 小网络，画质档用官方 VL/M 网络；同一文件在一条链里只出现一次（上游要求）。
enum DDAnime4KMode: String, CaseIterable {
    case auto, off, efficient, quality
    static let key = "douyin_anime4k_mode_v1"
    var title: String {
        switch self { case .auto: return "自动"; case .off: return "关闭"; case .efficient: return "效率"; case .quality: return "画质" }
    }
    static var current: DDAnime4KMode {
        DDAnime4KMode(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .auto
    }
    /// 实际生效档：低内存机型（DDCompatPerf.isLowMemory，物理内存 <3GB）画质档
    /// 自动降为效率档，避免 VL 大网络把老机型拖卡/发热；设置里选的值不变，
    /// 设置页 Anime4K 行与关于页第三方声明均有注明。效率/关闭档不降。
    var effective: DDAnime4KMode {
        switch self {
        case .auto: return .efficient   // 先挂效率链，尺寸已知后高清再摘（见控制器）
        case .quality: return DDCompatPerf.isLowMemory ? .efficient : .quality
        case .off, .efficient: return self
        }
    }
    /// 手动效率/画质才主动把低清视频切到 mpv；自动档不改主力管线，只在 mpv 时跟随。
    var routesLowResToMPV: Bool { self == .efficient || self == .quality }
    var shaderFiles: [String] {
        switch self {
        case .off: return []
        case .auto, .efficient:
            return ["Anime4K_Clamp_Highlights", "Anime4K_Restore_CNN_M", "Anime4K_Upscale_CNN_x2_M",
                    "Anime4K_AutoDownscalePre_x2", "Anime4K_AutoDownscalePre_x4", "Anime4K_Upscale_CNN_x2_S"]
        case .quality:
            return ["Anime4K_Clamp_Highlights", "Anime4K_Restore_CNN_VL", "Anime4K_Upscale_CNN_x2_VL",
                    "Anime4K_AutoDownscalePre_x2", "Anime4K_AutoDownscalePre_x4", "Anime4K_Upscale_CNN_x2_M"]
        }
    }
    /// 包内着色器绝对路径（冒号分隔，mpv glsl-shaders 格式）；文件缺失（本地未 fetch）返回 nil，播放侧跳过不崩。
    var glslShadersOption: String? {
        let files = shaderFiles
        guard !files.isEmpty else { return nil }
        var paths: [String] = []
        for name in files {
            let url = Bundle.main.url(forResource: name, withExtension: "glsl")
                ?? Bundle.main.url(forResource: name, withExtension: "glsl", subdirectory: "Anime4K")
            guard let url else { return nil }
            paths.append(url.path)
        }
        return paths.joined(separator: ":")
    }
}

// MARK: - mpv 渲染层

/// MoltenVK 会把 drawableSize 设成 1x1 强行完成呈现（mpv 上游已知问题），
/// 忽略过小尺寸避免闪烁/卡在 1x1；EDR 开关只能在主线程改。
final class DDMPVMetalLayer: CAMetalLayer {
    override var drawableSize: CGSize {
        get { super.drawableSize }
        set { if newValue.width > 1, newValue.height > 1 { super.drawableSize = newValue } }
    }
    @available(iOS 16.0, *)
    override var wantsExtendedDynamicRangeContent: Bool {
        get { super.wantsExtendedDynamicRangeContent }
        set {
            if Thread.isMainThread { super.wantsExtendedDynamicRangeContent = newValue }
            else { DispatchQueue.main.sync { super.wantsExtendedDynamicRangeContent = newValue } }
        }
    }
}

struct MPVPlayerSurface: UIViewRepresentable {
    let controller: MPVPlayerController
    var presentation: DYVideoFit.Presentation? = nil
    var letterbox: UIColor? = nil
    func makeUIView(context: Context) -> MPVPlayerUIView {
        let v = MPVPlayerUIView()
        v.controller = controller
        v.backgroundColor = letterbox ?? .black
        controller.attachSurface(v)
        controller.applyPresentation(presentation)
        return v
    }
    func updateUIView(_ uiView: MPVPlayerUIView, context: Context) {
        uiView.controller = controller
        uiView.backgroundColor = letterbox ?? .black
        controller.attachSurface(uiView)
        controller.applyPresentation(presentation)
    }
    static func dismantleUIView(_ uiView: MPVPlayerUIView, coordinator: ()) {
        uiView.controller?.detachSurface(uiView)
    }
}

final class MPVPlayerUIView: UIView {
    weak var controller: MPVPlayerController?
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews()
        controller?.layoutMetalLayer(in: bounds)
    }
}

// MARK: - mpv 播放控制器（接口对齐 VLCPlayerController，方便兜底位互换）

@MainActor
final class MPVPlayerController: ObservableObject {
    @Published var current: Double = 0
    @Published var duration: Double = 0
    @Published var isPlaying = false
    @Published var videoSize: CGSize = .zero

    var onProgress: ((Double) -> Void)?
    var onEnd: (() -> Void)?
    var onError: (() -> Void)?
    /// 前台静音偏好（与 VLC 同义：true = 不出声）。
    var outputMuted = false { didSet { applyMute() } }

    let metalLayer = DDMPVMetalLayer()
    private var handle: OpaquePointer?
    private let eventQueue = DispatchQueue(label: "\(DDBrand.id).mpv.events", qos: .userInitiated)
    private var pendingURL: URL?
    private var pendingAutoplay = false
    private var pendingHeaders: [String: String] = [:]
    private var pendingSeek: Double?
    private var desiredRate: Float = 1
    private var surfaceAttached = false
    private var knownDuration: Double = 0
    private var endFired = false
    private var hdrShaderCleared = false
    private var autoShaderCleared = false
    private var videoWidth: Int64 = 0
    private var videoHeight: Int64 = 0

    init() {
        metalLayer.contentsScale = UIScreen.main.nativeScale
        metalLayer.framebufferOnly = true
        metalLayer.backgroundColor = UIColor.black.cgColor
    }

    deinit {
        // 正常路径走 stop()；这里只兜底，避免 libmpv 句柄泄漏。
        if let handle {
            mpv_set_wakeup_callback(handle, nil, nil)
            DispatchQueue.global(qos: .utility).async { mpv_terminate_destroy(handle) }
        }
    }

    // MARK: 表面

    func attachSurface(_ view: MPVPlayerUIView) {
        if metalLayer.superlayer !== view.layer {
            metalLayer.removeFromSuperlayer()
            view.layer.addSublayer(metalLayer)
        }
        layoutMetalLayer(in: view.bounds)
        if !surfaceAttached {
            surfaceAttached = true
            if let url = pendingURL {
                pendingURL = nil
                start(url: url, autoplay: pendingAutoplay, headers: pendingHeaders)
            }
        }
    }

    func detachSurface(_ view: MPVPlayerUIView) {
        // 不立刻摘 layer：mpv 可能还在往它呈现；控制器 stop/释放时自然回收。
        if metalLayer.superlayer === view.layer { surfaceAttached = false }
    }

    func layoutMetalLayer(in bounds: CGRect) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        metalLayer.frame = bounds
        let scale = metalLayer.contentsScale
        metalLayer.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    /// 统一画框：铺满走 mpv panscan 裁切，完整画面 panscan=0 等比居中（黑边由底色承担）。
    func applyPresentation(_ presentation: DYVideoFit.Presentation?) {
        guard let handle else { return }
        var panscan = presentation == .aspectFill ? 1.0 : 0.0
        mpv_set_property(handle, "panscan", MPV_FORMAT_DOUBLE, &panscan)
    }

    // MARK: 播放控制（对齐 VLCPlayerController）

    func play(url: URL, autoplay: Bool = true, headers: [String: String] = [:]) {
        guard surfaceAttached else {
            // wid 必须在 mpv_initialize 前指向已挂载的 Metal layer，等表面就绪再起。
            pendingURL = url; pendingAutoplay = autoplay; pendingHeaders = headers
            return
        }
        start(url: url, autoplay: autoplay, headers: headers)
    }

    private func start(url: URL, autoplay: Bool, headers: [String: String]) {
        stopHandleOnly()
        endFired = false
        hdrShaderCleared = false
        autoShaderCleared = false
        guard let mpv = mpv_create() else { onError?(); return }
        handle = mpv
        #if DEBUG
        mpv_request_log_messages(mpv, "warn")
        #else
        mpv_request_log_messages(mpv, "no")
        #endif
        var layerPointer = Int64(bitPattern: UInt64(UInt(bitPattern: Unmanaged.passUnretained(metalLayer).toOpaque())))
        mpv_set_option(mpv, "wid", MPV_FORMAT_INT64, &layerPointer)
        mpv_set_option_string(mpv, "vo", "gpu-next")
        mpv_set_option_string(mpv, "gpu-api", "vulkan")
        mpv_set_option_string(mpv, "gpu-context", "moltenvk")
        mpv_set_option_string(mpv, "hwdec", "videotoolbox")
        mpv_set_option_string(mpv, "keep-open", "yes")       // 播完停在尾帧，循环靠 seek 回 0（与 VLC 行为对齐）
        mpv_set_option_string(mpv, "osc", "no")
        mpv_set_option_string(mpv, "input-default-bindings", "no")
        mpv_set_option_string(mpv, "terminal", "no")
        mpv_set_option_string(mpv, "sub-auto", "no")
        mpv_set_option_string(mpv, "audio-display", "no")
        mpv_set_option_string(mpv, "cache", "yes")
        mpv_set_option_string(mpv, "cache-secs", "10")
        if let ua = headers["User-Agent"] { mpv_set_option_string(mpv, "user-agent", ua) }
        if let referer = headers["Referer"] { mpv_set_option_string(mpv, "referrer", referer) }
        // Anime4K：仅 mpv 兜底时挂链；文件没 fetch 到就跳过（不影响播放）。
        var anime4k = DDAnime4KMode.current.effective
        if DDAnime4KMode.current == .auto,
           ProcessInfo.processInfo.isLowPowerModeEnabled
            || ProcessInfo.processInfo.thermalState == .serious
            || ProcessInfo.processInfo.thermalState == .critical {
            anime4k = .off   // 自动档省电优先：低电量/过热不挂超分
            DYLiveModel.log("DDMPV anime4k auto off lowpower/thermal")
        }
        if anime4k != .off {
            if let shaders = anime4k.glslShadersOption {
                mpv_set_option_string(mpv, "glsl-shaders", shaders)
            } else {
                DYLiveModel.log("DDMPV anime4k=\(anime4k.rawValue) shaders-missing skip")
            }
        }
        guard mpv_initialize(mpv) >= 0 else { onError?(); stopHandleOnly(); return }
        mpv_observe_property(mpv, 1, "time-pos", MPV_FORMAT_DOUBLE)
        mpv_observe_property(mpv, 2, "duration", MPV_FORMAT_DOUBLE)
        mpv_observe_property(mpv, 3, "pause", MPV_FORMAT_FLAG)
        mpv_observe_property(mpv, 4, "width", MPV_FORMAT_INT64)
        mpv_observe_property(mpv, 5, "height", MPV_FORMAT_INT64)
        mpv_observe_property(mpv, 6, "eof-reached", MPV_FORMAT_FLAG)
        mpv_observe_property(mpv, 7, "video-params/sig-peak", MPV_FORMAT_DOUBLE)
        mpv_set_wakeup_callback(mpv, { ctx in
            guard let ctx else { return }
            Unmanaged<MPVPlayerController>.fromOpaque(ctx).takeUnretainedValue().drainEvents()
        }, Unmanaged.passUnretained(self).toOpaque())
        applyMute()
        setRate(desiredRate)
        setPaused(!autoplay)
        isPlaying = autoplay
        command(["loadfile", url.absoluteString, "replace"])
        DYLiveModel.log("DDMPV start autoplay=\(autoplay) anime4k=\(anime4k.rawValue) selected=\(DDAnime4KMode.current.rawValue)")
    }

    func pause() { setPaused(true) }
    func resume() { setPaused(false) }

    private func setPaused(_ paused: Bool) {
        guard let handle else { return }
        var flag: Int64 = paused ? 1 : 0
        mpv_set_property(handle, "pause", MPV_FORMAT_FLAG, &flag)
    }

    func seekTo(_ pos: Double) {
        guard handle != nil else { pendingSeek = pos; return }
        endFired = false
        command(["seek", String(format: "%.3f", max(0, pos)), "absolute"])
    }

    func setRate(_ rate: Float) {
        desiredRate = rate
        guard let handle else { return }
        var speed = Double(rate)
        mpv_set_property(handle, "speed", MPV_FORMAT_DOUBLE, &speed)
    }

    func setKnownDuration(_ d: Double) {
        knownDuration = d
        if duration <= 0, d > 0 { duration = d }
    }

    func stop() {
        pendingURL = nil
        onProgress = nil; onEnd = nil; onError = nil
        stopHandleOnly()
        isPlaying = false
    }

    private func stopHandleOnly() {
        guard let handle else { return }
        self.handle = nil
        mpv_set_wakeup_callback(handle, nil, nil)
        // terminate 会等 mpv 线程收尾，放后台别卡主线程（与 VLC 释放同理）。
        eventQueue.async { mpv_terminate_destroy(handle) }
    }

    private func applyMute() {
        guard let handle else { return }
        var flag: Int64 = outputMuted ? 1 : 0
        mpv_set_property(handle, "mute", MPV_FORMAT_FLAG, &flag)
    }

    private func command(_ args: [String]) {
        guard let handle else { return }
        var cargs: [UnsafePointer<CChar>?] = args.map { UnsafePointer(strdup($0)) }
        cargs.append(nil)
        defer { for ptr in cargs where ptr != nil { free(UnsafeMutablePointer(mutating: ptr!)) } }
        let status = mpv_command(handle, &cargs)
        if status < 0 {
            DYLiveModel.log("DDMPV command \(args.first ?? "") failed=\(status)")
        }
    }

    // MARK: 事件

    private nonisolated func drainEvents() {
        eventQueue.async { [weak self] in
            guard let self else { return }
            Task { @MainActor in self.readEvents() }
        }
    }

    private func readEvents() {
        guard let handle else { return }
        while let event = mpv_wait_event(handle, 0) {
            let id = event.pointee.event_id
            if id == MPV_EVENT_NONE { break }
            switch id {
            case MPV_EVENT_PROPERTY_CHANGE:
                guard let data = event.pointee.data else { continue }
                let property = UnsafePointer<mpv_event_property>(OpaquePointer(data)).pointee
                handleProperty(name: String(cString: property.name), format: property.format, data: property.data)
            case MPV_EVENT_FILE_LOADED:
                if let seek = pendingSeek { pendingSeek = nil; seekTo(seek) }
            case MPV_EVENT_END_FILE:
                guard let data = event.pointee.data else { continue }
                let end = UnsafePointer<mpv_event_end_file>(OpaquePointer(data)).pointee
                if end.reason == MPV_END_FILE_REASON_ERROR {
                    DYLiveModel.log("DDMPV end-file error=\(end.error)")
                    onError?()
                }
            case MPV_EVENT_LOG_MESSAGE:
                #if DEBUG
                if let data = event.pointee.data {
                    let msg = UnsafePointer<mpv_event_log_message>(OpaquePointer(data)).pointee
                    if let prefix = msg.prefix, let text = msg.text {
                        print("[mpv \(String(cString: prefix))] \(String(cString: text))", terminator: "")
                    }
                }
                #endif
            default:
                break
            }
        }
    }

    private func handleProperty(name: String, format: mpv_format, data: UnsafeMutableRawPointer?) {
        guard let data else { return }
        switch name {
        case "time-pos":
            let pos = UnsafePointer<Double>(OpaquePointer(data)).pointee
            if pos.isFinite, pos >= 0 {
                if abs(current - pos) > 0.01 { current = pos }
                onProgress?(pos)
            }
        case "duration":
            let d = UnsafePointer<Double>(OpaquePointer(data)).pointee
            if d.isFinite, d > 0 { duration = d }
            else if knownDuration > 0 { duration = knownDuration }
        case "pause":
            isPlaying = UnsafePointer<Int64>(OpaquePointer(data)).pointee == 0
        case "width":
            videoWidth = UnsafePointer<Int64>(OpaquePointer(data)).pointee
            publishVideoSize()
        case "height":
            videoHeight = UnsafePointer<Int64>(OpaquePointer(data)).pointee
            publishVideoSize()
        case "eof-reached":
            let eof = UnsafePointer<Int64>(OpaquePointer(data)).pointee != 0
            if eof, !endFired {
                endFired = true
                isPlaying = false
                onEnd?()
            } else if !eof {
                endFired = false
            }
        case "video-params/sig-peak":
            // HDR 内容强制关 Anime4K（着色器按 SDR 调的，挂上会洗色/过曝）。
            let peak = UnsafePointer<Double>(OpaquePointer(data)).pointee
            if peak > 1, !hdrShaderCleared, DDAnime4KMode.current != .off, let handle {
                hdrShaderCleared = true
                mpv_set_property_string(handle, "glsl-shaders", "")
                DYLiveModel.log("DDMPV hdr sig-peak=\(peak) anime4k off")
            }
        default:
            break
        }
    }

    private func publishVideoSize() {
        if videoWidth > 0, videoHeight > 0 {
            videoSize = CGSize(width: CGFloat(videoWidth), height: CGFloat(videoHeight))
            // 自动档：高清（短边 >720）摘掉超分链，不白耗 GPU；低清保留效率档。
            if DDAnime4KMode.current == .auto, !autoShaderCleared,
               min(videoWidth, videoHeight) > 720, let handle {
                autoShaderCleared = true
                mpv_set_property_string(handle, "glsl-shaders", "")
                DYLiveModel.log("DDMPV anime4k auto off hd \(videoWidth)x\(videoHeight)")
            }
        }
    }
}
