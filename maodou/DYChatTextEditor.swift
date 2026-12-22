import SwiftUI
import UIKit

/// A native text responder avoids WKWebView's form-navigation accessory bar.
/// UITextView preserves marked Chinese input, selection, undo and multiline text.
struct DYChatTextEditor: UIViewRepresentable {
    let text: String
    let active: Bool
    let editable: Bool
    @Binding var focused: Bool
    let onEdit: (String, NSRange) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> DYChatTextView {
        let view = DYChatTextView()
        view.backgroundColor = .clear
        // 跟随浅/深色：浅色主题黑字、深色主题白字（以前写死 .white，浅色下打字看不见）
        view.textColor = .label
        view.tintColor = UIColor(red: 1, green: 0.17, blue: 0.33, alpha: 1)
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.keyboardAppearance = .default
        view.inputAccessoryView = nil
        view.inputAssistantItem.leadingBarButtonGroups = []
        view.inputAssistantItem.trailingBarButtonGroups = []
        view.accessibilityLabel = "发送消息"
        view.accessibilityIdentifier = "douyin.messages.composer.editor"
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    func updateUIView(_ view: DYChatTextView, context: Context) {
        context.coordinator.parent = self
        view.isEditable = editable
        if view.text != text, view.markedTextRange == nil {
            context.coordinator.updating = true
            let selection = view.selectedRange
            view.text = text
            view.selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
            context.coordinator.updating = false
            // 外部改文本（表情插入/发送清空）也要让 iOS 15 的 intrinsic 高度重算
            view.invalidateIntrinsicContentSize()
        }
        if !active || !focused {
            if view.isFirstResponder {
                context.coordinator.updating = true
                view.resignFirstResponder()
                context.coordinator.updating = false
            }
        }
    }

    // ProposedViewSize / UIViewRepresentable.sizeThatFits 是 iOS 16+；
    // iOS 15 不走这里，高度由 DYChatTextView.intrinsicContentSize 兜底（同一套算法）
    @available(iOS 16.0, *)
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: DYChatTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        // 同文本同宽同字号直接回缓存：键盘动画/父视图重算时反复 sizeThatFits 是输入卡顿源
        let fontSize = uiView.font?.pointSize ?? 0
        if let c = context.coordinator.sizeCache, c.text == text, c.width == width, c.fontSize == fontSize {
            uiView.isScrollEnabled = c.scrollable
            return c.size
        }
        let fitted = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        // Let the HStack center a single line beside the 44 pt actions. Giving
        // UITextView a taller minimum leaves its glyphs pinned to the top.
        let height = max(ceil(uiView.font?.lineHeight ?? 20), min(112, fitted.height))
        uiView.isScrollEnabled = fitted.height > 112
        let size = CGSize(width: width, height: height)
        context.coordinator.sizeCache = (text, width, fontSize, size, fitted.height > 112)
        return size
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: DYChatTextEditor
        var updating = false
        var sizeCache: (text: String, width: CGFloat, fontSize: CGFloat, size: CGSize, scrollable: Bool)?
        init(_ parent: DYChatTextEditor) { self.parent = parent }
        func textViewDidBeginEditing(_ textView: UITextView) { parent.focused = true }
        func textViewDidEndEditing(_ textView: UITextView) {
            if !updating && parent.focused { parent.focused = false }
        }
        func textViewDidChange(_ textView: UITextView) {
            guard !updating else { return }
            parent.onEdit(textView.text, textView.selectedRange)
            textView.invalidateIntrinsicContentSize()
        }
        func textViewDidChangeSelection(_ textView: UITextView) {
            guard !updating, textView.isFirstResponder, textView.markedTextRange == nil else { return }
            parent.onEdit(textView.text, textView.selectedRange)
        }
    }
}

/// iOS 15 高度兜底：没有 sizeThatFits(proposal:) 时 SwiftUI 按 intrinsicContentSize 定高。
/// 算法与 iOS 16+ 的 sizeThatFits 一致：单行高起步、封顶 112、超了内部滚动。
/// 宽度交给父布局（noIntrinsicMetric + 横向低压缩阻力），宽度/字号变了主动失效重算。
final class DYChatTextView: UITextView {
    private var lastWidth: CGFloat = 0
    private var lastFontSize: CGFloat = 0
    private var cache: (text: String, width: CGFloat, fontSize: CGFloat, height: CGFloat, scrollable: Bool)?
    /// 测量专用替身：本视图滚动开启时 sizeThatFits 不再反映全文高，
    /// 在替身上量（关滚动）就不用拨动本视图的 isScrollEnabled / contentOffset。
    private static let measuringView: UITextView = {
        let view = UITextView()
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        return view
    }()

    override var intrinsicContentSize: CGSize {
        let lineHeight = ceil(font?.lineHeight ?? 20)
        let width = bounds.width
        guard width > 0 else {
            return CGSize(width: UIView.noIntrinsicMetric, height: lineHeight)
        }
        let fontSize = font?.pointSize ?? 0
        let currentText = text ?? ""
        if let cache, cache.text == currentText, cache.width == width, cache.fontSize == fontSize {
            if isScrollEnabled != cache.scrollable { isScrollEnabled = cache.scrollable }
            return CGSize(width: UIView.noIntrinsicMetric, height: cache.height)
        }
        let measure = Self.measuringView
        measure.font = font
        measure.attributedText = attributedText
        let fitted = measure.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let height = max(lineHeight, min(112, fitted.height))
        let scrollable = fitted.height > 112
        cache = (currentText, width, fontSize, height, scrollable)
        if isScrollEnabled != scrollable { isScrollEnabled = scrollable }
        return CGSize(width: UIView.noIntrinsicMetric, height: height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let fontSize = font?.pointSize ?? 0
        if bounds.width != lastWidth || fontSize != lastFontSize {
            lastWidth = bounds.width
            lastFontSize = fontSize
            invalidateIntrinsicContentSize()
        }
    }
}
