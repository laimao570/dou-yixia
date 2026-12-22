import SwiftUI

/// 冷启动开屏：与项目图标、名称对齐——蓝底（AppIcon 同色 #1A6EE0）+
/// 项目 AppIcon 原图（LaunchIcon 资源，由dou一下双包自己的 AppIcon 同图缩放）入场，
/// 汇聚后真的只抖一下，文字「dou一下双包 / 刷抖音也有很多种方式」随后浮现，
/// 整体淡出露出已在加载的首页。
/// 只在冷启动出现一次（根视图 @State），回前台不重播；点按可跳过；
/// 首页在开屏底下照常创建加载，开屏不拖慢首屏数据。
struct DDLaunchSplash: View {
    let onFinish: () -> Void

    /// 调试探针 / 本地视频入口不播开屏，免得挡住截图与自动化。
    /// 探针环境变量在本仓仍是 DOUYIXIA_ 前缀（与 DouYixiaApp 入口一致）。
    static var shouldShow: Bool {
        let env = ProcessInfo.processInfo.environment
        if env.keys.contains(where: { $0.hasPrefix("DOUYIXIA_") }) { return false }
        if LocalVideoLaunch.target != nil { return false }
        return true
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var shakeX: CGFloat = 0
    @State private var exiting = false
    @State private var finished = false

    /// 项目 AppIcon 底色，图标图与开屏底同色，方形图边缘无缝融入。
    private let brandBlue = Color(red: 26 / 255, green: 110 / 255, blue: 224 / 255) // #1A6EE0
    /// AppIcon 图形浅蓝错位影同色，用作分隔线两端。
    private let lightBlue = Color(red: 169 / 255, green: 214 / 255, blue: 255 / 255) // #A9D6FF

    var body: some View {
        ZStack {
            brandBlue.ignoresSafeArea()

            // 图标与两行文字共用同一条竖直中轴：整组按全屏（含安全区外）
            // 精确居中，不被刘海/底部横条的安全区差把中心顶偏。
            VStack(alignment: .center, spacing: 30) {
                logo
                VStack(alignment: .center, spacing: 12) {
                    Text(DDBrand.displayName)
                        .font(.system(size: 42, weight: .heavy))
                        .tracking(2)
                        // tracking 会在末字后也留一份间距，补回一半，
                        // 否则字面中心比中轴偏左 1pt。
                        .offset(x: 1)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white)
                    Capsule()
                        .fill(LinearGradient(colors: [lightBlue, .white, lightBlue],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: appeared ? 72 : 8, height: 3)
                    Text("刷抖音也有很多种方式")
                        .font(.system(size: 17, weight: .medium))
                        .tracking(3)
                        .offset(x: 1.5)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.82))
                }
                .frame(maxWidth: .infinity, alignment: .center)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .ignoresSafeArea()
            .offset(x: shakeX, y: exiting ? -24 : 0)
            .scaleEffect(exiting ? 1.04 : 1)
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
            .frame(width: 168, height: 168)
            .scaleEffect(appeared ? 1 : 0.82)
            .opacity(appeared ? 1 : 0)
            .accessibilityHidden(true)
    }

    private func play() async {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) {
            appeared = true
        }
        try? await ddSleep(milliseconds: Double(reduceMotion ? 650 : 540))
        guard !finished else { return }
        if !reduceMotion {
            // 真的就抖一下：一组衰减横移后停稳，不循环。
            for x: CGFloat in [-7, 6, -4, 2, 0] {
                withAnimation(.linear(duration: 0.045)) { shakeX = x }
                try? await ddSleep(milliseconds: Double(45))
                guard !finished else { return }
            }
        }
        try? await ddSleep(milliseconds: Double(reduceMotion ? 250 : 620))
        finish()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        withAnimation(.easeIn(duration: 0.32)) { exiting = true }
        Task { @MainActor in
            try? await ddSleep(milliseconds: Double(340))
            onFinish()
        }
    }
}
