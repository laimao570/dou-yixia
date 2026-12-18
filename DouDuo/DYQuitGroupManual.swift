import SwiftUI
import WebKit

/// 退出群聊兜底：自动路径（会话内面板 / 列表菜单）都走不通时，把官方私信页可见化，
/// 高亮这个群的会话行，让用户自己长按/右键点「退出群聊」。App 轮询会话行，
/// 消失即判定退出成功并自动关闭。不编造协议，保证至少能完成。
struct DYQuitGroupManualSheet: View {
    let row: DYConversationRow
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = DYQuitGroupManualModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("在官方页面里退出「\(row.name)」")
                        .font(.headline)
                    Text("已帮你定位并标红这个群。长按（或点行尾的更多）→「退出群聊」→ 确认。退出后这里会自动关闭。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if model.status == .searching {
                        HStack(spacing: 8) { ProgressView(); Text("正在定位这个群…").font(.footnote) }
                    } else if model.status == .notFound {
                        Text("列表里还没找到这个群，向下滑动列表找找，标红的就是它。")
                            .font(.footnote).foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                DYQuitGroupWebView(model: model)
            }
            .navigationTitle("退出群聊")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("我已退出") { onDone(); dismiss() }
                }
            }
            .task { await model.run(row: row) { onDone(); dismiss() } }
        }
    }
}

@MainActor
final class DYQuitGroupManualModel: ObservableObject {
    enum Status { case searching, found, notFound }
    @Published var status: Status = .searching
    weak var web: WKWebView?
    private var sawRow = false

    func run(row: DYConversationRow, onGone: @escaping () -> Void) async {
        // 等网页加载并定位高亮（虚拟列表逐屏逼近，最长约 30 秒）
        for _ in 0..<60 {
            if Task.isCancelled { return }
            if let web, !web.isLoading {
                if await DYChatWebBridge.highlightConversation(row, web: web) == "found" {
                    status = .found; sawRow = true; break
                }
            }
            try? await Task.sleep(for: .milliseconds(500))
        }
        if !sawRow { status = .notFound }
        // 轮询：见过行之后行消失 = 已退出；没见过则继续尝试定位
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(1))
            guard let web else { continue }
            if sawRow {
                if await !DYChatWebBridge.conversationPresent(row, web: web) {
                    DYLiveModel.log("DDQUIT manual gone id=\(row.id.suffix(6))")
                    onGone()
                    return
                }
            } else if await DYChatWebBridge.highlightConversation(row, web: web) == "found" {
                status = .found; sawRow = true
            }
        }
    }
}

private struct DYQuitGroupWebView: UIViewRepresentable {
    let model: DYQuitGroupManualModel
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()   // 与私信页同一登录态
        let web = WKWebView(frame: .zero, configuration: config)
        web.customUserAgent = DouyinWeb.userAgent
        web.allowsBackForwardNavigationGestures = true
        model.web = web
        web.load(URLRequest(url: URL(string: "https://www.douyin.com/chat")!))
        return web
    }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
