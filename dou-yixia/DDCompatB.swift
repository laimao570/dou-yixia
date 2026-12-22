import SwiftUI
import UIKit

// MARK: - iOS 15 兼容封装（B 类：导航 / 分享 / 空状态 / 双击手势）
// 部署目标降到 iOS 15 后，NavigationStack（16+）、ShareLink（16+）、
// ContentUnavailableView（17+）、SpatialTapGesture（17+）都不能直接用。
// 这里集中分流：新系统走原 API 保持行为不变，iOS 15 走等价降级实现。

/// NavigationStack 的替代：iOS 16+ 用 NavigationStack，iOS 15 用
/// NavigationView + .stack 样式（单列推栈，与 NavigationStack 语义一致）。
/// 本工程没有 NavigationStack(path:) 用法，故只封装无 path 的形态。
struct DDNavStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content() }
        } else {
            NavigationView { content() }
                .navigationViewStyle(.stack)
        }
    }
}

/// navigationDestination(item:) 的替代：iOS 17+ 走原 API；
/// iOS 15/16 用隐藏 NavigationLink(isActive:) 推栈，item 置 nil 即返回，
/// 与原语义一致（绑定仍由调用方持有）。
private struct DDNavDestinationModifier<Item: Identifiable & Hashable, Destination: View>: ViewModifier {
    @Binding var item: Item?
    @ViewBuilder let destination: (Item) -> Destination

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.navigationDestination(item: $item) { destination($0) }
        } else {
            content.background(
                NavigationLink(
                    isActive: Binding(get: { item != nil },
                                      set: { if !$0 { item = nil } })
                ) {
                    if let item { destination(item) }
                } label: {
                    EmptyView()
                }
                .hidden()
                .accessibilityHidden(true)
            )
        }
    }
}

extension View {
    func ddNavigationDestination<Item: Identifiable & Hashable, Destination: View>(
        item: Binding<Item?>,
        @ViewBuilder destination: @escaping (Item) -> Destination
    ) -> some View {
        modifier(DDNavDestinationModifier(item: item, destination: destination))
    }
}

/// ShareLink 的替代：点按弹出 UIActivityViewController 系统分享面板。
/// 保留 item / subject / message / label 用法；subject 经
/// UIActivityItemSource 的 subjectForActivityType 传给邮件等活动，
/// message 作为伴随文本与链接一起分享（与 ShareLink 语义一致）。
struct DDShareLink<Label: View>: View {
    private let item: Any
    private let subject: String?
    private let message: String?
    @ViewBuilder private let label: () -> Label

    init(item: URL, subject: String? = nil, message: String? = nil,
         @ViewBuilder label: @escaping () -> Label) {
        self.item = item
        self.subject = subject
        self.message = message
        self.label = label
    }

    init(item: String, subject: String? = nil, message: String? = nil,
         @ViewBuilder label: @escaping () -> Label) {
        self.item = item
        self.subject = subject
        self.message = message
        self.label = label
    }

    var body: some View {
        Button { present() } label: { label() }
    }

    private func present() {
        var items: [Any] = []
        if let message, !message.isEmpty { items.append(message) }
        items.append(DDShareItemSource(item: item, subject: subject))
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        guard let presenter = Self.topViewController() else { return }
        // iPad 上分享面板是 popover，必须给锚点否则崩溃；锚到当前视图中心、无箭头。
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX,
                                        y: presenter.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        presenter.present(controller, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.first { $0.activationState == .foregroundActive }?.keyWindow
            ?? scenes.compactMap(\.keyWindow).first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

private final class DDShareItemSource: NSObject, UIActivityItemSource {
    private let item: Any
    private let subject: String?

    init(item: Any, subject: String?) {
        self.item = item
        self.subject = subject
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        item
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        item
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        subject ?? ""
    }
}

/// ContentUnavailableView 的替代：同签名（标题 / SF Symbol / 可选描述），
/// 自绘居中空状态。iOS 15 起可用，不再分流系统版本，观感全版本一致。
struct DDContentUnavailableView: View {
    private let title: String
    private let systemImage: String
    private let description: Text?

    init(_ title: String, systemImage: String, description: Text? = nil) {
        self.title = title
        self.systemImage = systemImage
        self.description = description
    }

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 44, weight: .light))
                .foregroundColor(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            if let description {
                description
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 双击 / 单击互斥手势：iOS 17+ 用 SpatialTapGesture 保留双击落点；
/// iOS 15/16 降级为 TapGesture，落点传 nil —— 调用方依赖落点的分支
/// （如双击顶部带刷新）在旧系统上不触发，双击统一走默认动作。
struct DDDoubleSingleTapModifier: ViewModifier {
    let onDoubleTap: (CGPoint?) -> Void
    let onSingleTap: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.simultaneousGesture(
                SpatialTapGesture(count: 2)
                    .exclusively(before: TapGesture(count: 1))
                    .onEnded { value in
                        switch value {
                        case .first(let tap): onDoubleTap(tap.location)
                        case .second: onSingleTap()
                        }
                    }
            )
        } else {
            content.simultaneousGesture(
                TapGesture(count: 2)
                    .exclusively(before: TapGesture(count: 1))
                    .onEnded { value in
                        switch value {
                        case .first: onDoubleTap(nil)
                        case .second: onSingleTap()
                        }
                    }
            )
        }
    }
}
