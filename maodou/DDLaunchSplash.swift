import SwiftUI

/// 冷启动开屏（猫系列统一）：蓝底 #1A6EE0、图标居中轻晃一次、
/// 「猫抖 / 刷抖音也有很多种方式」居中，约 1 秒淡出。
/// 图标动效、时长与节奏与猫果等猫系列一致：0.92 缩放入场、轻晃 6° 后回正。
/// 只在冷启动出现一次（根视图 @State），回前台不重播；点按可跳过；
/// 首页在开屏底下照常创建加载，开屏不拖慢首屏数据。
struct DDLaunchSplash: View {
    let onFinish: () -> Void

    /// 调试探针 / 本地视频入口不播开屏，免得挡住截图与自动化。
    /// 探针环境变量在本仓仍是 DOUYIXIA_ 前缀（与 MaodouApp 入口一致）。
    static var shouldShow: Bool {
        let env = ProcessInfo.processInfo.environment
        if env.keys.contains(where: { $0.hasPrefix("DOUYIXIA_") }) { return false }
        if LocalVideoLaunch.target != nil { return false }
        return true
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle: Double = 0
    @State private var scale: CGFloat = 0.92
    @State private var exiting = false
    @State private var finished = false

    /// 项目 AppIcon 底色，图标图与开屏底同色，方形图边缘无缝融入。
    private let brandBlue = Color(red: 26 / 255, green: 110 / 255, blue: 224 / 255) // #1A6EE0

    var body: some View {
        ZStack {
            brandBlue.ignoresSafeArea()

            // 图标与两行文字共用同一条竖直中轴：整组按全屏（含安全区外）
            // 精确居中，不被刘海/底部横条的安全区差把中心顶偏。
            VStack(alignment: .center, spacing: 18) {
                logo
                VStack(alignment: .center, spacing: 6) {
                    Text(DDBrand.displayName)
                        .font(.system(size: 34, weight: .bold))
                        .tracking(2)
                        // tracking 会在末字后也留一份间距，补回一半，
                        // 否则字面中心比中轴偏左 1pt。
                        .offset(x: 1)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Text("刷抖音也有很多种方式")
                        .font(.subheadline)
                        .tracking(3)
                        .offset(x: 1.5)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .ignoresSafeArea()
            .opacity(exiting ? 0 : 1)
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .statusBarHidden(true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DDBrand.displayName)，刷抖音也有很多种方式")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("点按跳过开屏")
        .task { await play() }
    }

    /// 项目 AppIcon 原图：白图形 + 浅蓝/深蓝错位影，底色与开屏底同色无缝；
    /// 入场由小放大浮现，不再用系统音符冒充图标。
    private var logo: some View {
        Image("LaunchIcon")
            .resizable()
            .scaledToFit()
            .frame(width: 96, height: 96)
            .rotationEffect(.degrees(angle))
            .scaleEffect(scale)
            .accessibilityHidden(true)
    }

    private func play() async {
        if !reduceMotion {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.45)) {
                angle = 6
                scale = 1
            }
            try? await ddSleep(milliseconds: 280)
            guard !finished else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5)) { angle = 0 }
            try? await ddSleep(milliseconds: 520)
        } else {
            scale = 1
            try? await ddSleep(milliseconds: 700)
        }
        guard !finished else { return }
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeOut(duration: 0.25)) { exiting = true }
        Task { @MainActor in
            try? await ddSleep(milliseconds: Double(260))
            onFinish()
        }
    }
}
