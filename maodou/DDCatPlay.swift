import SwiftUI

/// 猫抖趣味动效（洋洋定，1.5.3）：抓娃娃刷 / 猫尾巴扫屏 / 爪爪下拉。
/// 三个开关默认开，设置→播放里可关；纯装饰层不吃点按、不挡手势，
/// 动画只走 transform/opacity 合成，不逐帧重绘内容，不卡顿。
enum DDCatPlay {
    static let clawKey = "maodou_catplay_claw_v1"       // 抓娃娃刷
    static let tailKey = "maodou_catplay_tail_v1"       // 猫尾巴扫屏
    static let pawKey = "maodou_catplay_paw_v1"         // 爪爪下拉
    static func on(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
}

/// 下拉偏移隔离盒：下拉逐帧只重画爪子层，不重绘整页（不卡顿）。
final class DDPullOffsetBox: ObservableObject {
    @Published var offset: CGFloat = 0
    func set(_ v: CGFloat) {
        let q = (v / 2).rounded() * 2   // 2pt 量化，减半发布次数
        if abs(q - offset) >= 2 || (q <= 6) != (offset <= 6) { offset = q }
    }
}

/// 主页下拉趣味层：拖动时爪爪扒拉，刷新触发后抓娃娃爪夹卡。
struct DDPullPlayOverlay: View {
    @ObservedObject var box: DDPullOffsetBox
    let refreshing: Bool
    @AppStorage(DDCatPlay.pawKey) private var pawOn = true
    @AppStorage(DDCatPlay.clawKey) private var clawOn = true
    @State private var clawToken = 0

    var body: some View {
        ZStack(alignment: .top) {
            if pawOn, !refreshing {
                DDPawPullView(offset: box.offset)
            }
            if clawOn, refreshing, clawToken > 0 {
                DDClawGrabView().id(clawToken)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .ddOnChange(of: refreshing) { _, now in
            if now { clawToken += 1 }
        }
    }
}

// MARK: - 爪爪下拉：下拉时猫爪从顶部伸下来扒拉

/// 跟随下拉偏移伸出的猫爪：拉得越多爪子伸得越长、肉垫越亮，
/// 到刷新阈值爪子张开提示松手。只画爪子本身，内容照常跟手。
struct DDPawPullView: View {
    /// 内容顶部下拉偏移（pt），<=0 不显示
    let offset: CGFloat
    private var stretch: CGFloat { min(max(offset, 0), 110) }
    private var ready: Bool { offset > 72 }

    var body: some View {
        if offset > 6 {
            VStack(spacing: 0) {
                // 条纹手臂
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.orange.opacity(0.92))
                        .frame(width: 34, height: stretch)
                    VStack(spacing: 12) {
                        ForEach(0..<3, id: \.self) { _ in
                            Capsule().fill(Color.orange.opacity(0.55))
                                .frame(width: 34, height: 6)
                        }
                    }
                    .frame(height: stretch)
                    .clipped()
                }
                // 爪子：主肉垫 + 四趾
                ZStack {
                    ForEach(0..<4, id: \.self) { i in
                        Ellipse()
                            .fill(Color.pink.opacity(0.95))
                            .frame(width: 13, height: 17)
                            .offset(x: CGFloat(i - 1) * 15 - 7.5 + (ready ? CGFloat(i - 1) * 3 : 0),
                                    y: -16 - (i == 1 || i == 2 ? 5 : 0))
                    }
                    Ellipse()
                        .fill(Color.pink)
                        .frame(width: 38, height: 30)
                    Ellipse()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 16, height: 10)
                        .offset(x: -6, y: -6)
                }
                .scaleEffect(ready ? 1.12 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: ready)
                if ready {
                    Text("松手刷新")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

// MARK: - 抓娃娃刷：刷新触发后爪子落下夹起卡片

/// 刷新进行中播一次：机框彩灯亮起 → 爪子落下夹住视频卡 → 升起放下。
/// 与系统 refreshable 转圈并存（转圈在内容里、本层在顶部），不冲突；
/// 播完自毁，刷新还没回来也不重复播。
struct DDClawGrabView: View {
    @State private var drop = false
    @State private var grab = false
    @State private var lift = false
    @State private var gone = false

    var body: some View {
        if !gone {
            VStack(spacing: 0) {
                // 机框顶梁 + 彩灯
                ZStack {
                    Capsule().fill(Color.blue.opacity(0.9))
                        .frame(width: 210, height: 22)
                    HStack(spacing: 14) {
                        ForEach(0..<7, id: \.self) { i in
                            Circle()
                                .fill([Color.red, .yellow, .green, .pink][i % 4])
                                .frame(width: 9, height: 9)
                                .opacity(drop ? 1 : 0.35)
                                .animation(.easeInOut(duration: 0.3).delay(Double(i) * 0.05), value: drop)
                        }
                    }
                }
                // 吊绳 + 爪子 + 夹住的卡片
                VStack(spacing: 0) {
                    Rectangle().fill(Color.secondary.opacity(0.7))
                        .frame(width: 3, height: drop && !lift ? 74 : 14)
                    ZStack {
                        // 三爪
                        ForEach([-1, 0, 1], id: \.self) { side in
                            Capsule()
                                .fill(Color.gray)
                                .frame(width: 7, height: 34)
                                .rotationEffect(.degrees(Double(side) * (grab ? 14 : 34)),
                                                anchor: .top)
                                .offset(x: CGFloat(side) * 13)
                        }
                        Circle().fill(Color.gray).frame(width: 18, height: 18)
                            .offset(y: -14)
                    }
                    // 被夹起的视频卡（示意封面）
                    if grab {
                        ZStack {
                            RoundedRectangle(cornerRadius: 10)
                                .fill(LinearGradient(colors: [.orange, .pink],
                                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 64, height: 84)
                            Image(systemName: "play.fill")
                                .foregroundStyle(.white)
                                .font(.title3)
                        }
                        .offset(y: 6)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                    }
                }
                .animation(.easeInOut(duration: 0.42), value: drop)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: grab)
                .animation(.easeInOut(duration: 0.42), value: lift)
            }
            .padding(.top, 4)
            .frame(maxWidth: .infinity, alignment: .center)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear {
                drop = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { grab = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.75) { lift = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) {
                    withAnimation(.easeOut(duration: 0.2)) { gone = true }
                }
            }
        }
    }
}

// MARK: - 猫尾巴扫屏：切视频时尾巴横扫转场

/// 切条瞬间尾巴从一侧扫到另一侧（约 0.45 秒），不挡画面主体太久、
/// 不吃点按；快滑连切时新扫覆盖旧扫，不排队不卡顿。
struct DDTailSweepView: View {
    let token: Int
    @State private var swept = false

    var body: some View {
        GeometryReader { geo in
            if token > 0 {
                ZStack {
                    // 尾巴本体：粗弧线 + 条纹 + 白尾尖
                    TailShape()
                        .stroke(Color.orange.opacity(0.95),
                                style: StrokeStyle(lineWidth: 30, lineCap: .round))
                    TailShape()
                        .stroke(Color.orange.opacity(0.45),
                                style: StrokeStyle(lineWidth: 30, lineCap: .round, dash: [16, 26]))
                    Circle().fill(Color.white)
                        .frame(width: 32, height: 32)
                        .position(x: geo.size.width * 0.86, y: geo.size.height * 0.34)
                    // 星光点缀
                    ForEach(0..<5, id: \.self) { i in
                        Image(systemName: "sparkle")
                            .foregroundStyle(Color.yellow)
                            .font(.system(size: 15))
                            .position(x: geo.size.width * (0.2 + 0.16 * Double(i)),
                                      y: geo.size.height * (0.42 + (i % 2 == 0 ? -0.05 : 0.05)))
                            .opacity(swept ? 0 : 0.9)
                    }
                }
                .offset(x: swept ? geo.size.width * 1.15 : -geo.size.width * 1.15)
                .opacity(swept ? 0 : 1)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .onAppear { run() }
                .ddOnChange(of: token) { _, _ in run() }
            }
        }
        .allowsHitTesting(false)
    }

    private func run() {
        swept = false
        // 下一帧再启动画，保证切条那帧先落定
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.45)) { swept = true }
        }
    }
}

/// 横扫的尾巴弧线：左低右高带弯。
private struct TailShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + 10, y: rect.height * 0.55))
        p.addCurve(to: CGPoint(x: rect.width * 0.86, y: rect.height * 0.34),
                   control1: CGPoint(x: rect.width * 0.35, y: rect.height * 0.30),
                   control2: CGPoint(x: rect.width * 0.60, y: rect.height * 0.58))
        return p
    }
}
