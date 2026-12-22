import AVFoundation
import Speech
import SwiftUI

struct DYChatComposer: View {
    @ObservedObject var model: DYChatComposerModel
    var active: Bool
    var bridge: DouyinBridge? = nil
    @State private var focused = false
    @State private var emojiOpen = false
    @State private var plusOpen = false
    @State private var voiceMode = false
    @StateObject private var dictation = DYChatDictation()
    @State private var photoDraft: DYCommentImageDraft?
    @State private var photoLoading = false
    @State private var photoError: String?

    var body: some View {
        VStack(spacing: 8) {
            if let error = model.error {
                HStack(spacing: 12) {
                    Text(error)
                    Button("复制输入并恢复") { Task { await model.copyAndRecover() } }
                }
                    .font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .ddLiquidGlassCapsule(interactive: false)
                    .accessibilityIdentifier("douyin.messages.composer.error")
            }
            if emojiOpen {
                DYChatEmojiPanel(onInsert: model.insert, onDelete: model.deleteBackward)
                    .equatable()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if plusOpen {
                plusPanel
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if let note = dictation.note {
                Text(note).font(.footnote)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .ddLiquidGlassCapsule(interactive: false)
            }
            // 微信式玻璃底栏：语音/键盘圆钮 + 输入胶囊 + 表情圆钮 + 加号圆钮
            HStack(spacing: 8) {
                circleButton(voiceMode ? "keyboard" : "waveform",
                             label: voiceMode ? "键盘" : "按住说话",
                             id: "douyin.messages.composer.voiceToggle") {
                    voiceMode.toggle()
                    if voiceMode { focused = false }
                    emojiOpen = false; plusOpen = false
                }
                Group {
                    if voiceMode {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform").font(.body.weight(.semibold))
                            Text(dictation.listening ? "松开 转文字" : "按住 说话")
                                .font(.body.weight(.medium))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.capsule)
                        .gesture(DragGesture(minimumDistance: 0)
                            .onChanged { _ in
                                if !dictation.listening { dictation.start() }
                            }
                            .onEnded { _ in
                                dictation.stop { text in
                                    if !text.isEmpty { model.insert(text); voiceMode = false }
                                }
                            })
                        .accessibilityLabel("按住说话，松开转文字")
                        .accessibilityIdentifier("douyin.messages.composer.holdToTalk")
                    } else {
                        HStack(spacing: 0) {
                            DYChatTextEditor(text: model.text, active: active, editable: !model.working, focused: $focused, onEdit: model.edit)
                                .padding(.vertical, 8)
                                .overlay(alignment: .topLeading) {
                                    if model.text.isEmpty {
                                        Text("发送消息").font(.body).foregroundStyle(DDPalette.textSecondary)
                                            .padding(.top, 8).allowsHitTesting(false)
                                            .accessibilityHidden(true)
                                    }
                                }
                                .padding(.leading, 16).padding(.trailing, 6)
                            if focused {
                                Button { focused = false } label: {
                                    Image(systemName: "chevron.down").font(.caption.weight(.bold))
                                        .frame(width: 32, height: 32).contentShape(.circle)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("收起键盘")
                                .accessibilityIdentifier("douyin.messages.composer.hideKeyboard")
                            }
                            if model.canSend {
                                Button { Task { await model.perform(.send) } } label: {
                                    Text("发送").font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 14).frame(height: 34)
                                        .background(Color(red: 0.03, green: 0.76, blue: 0.38), in: .capsule)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 5)
                                .accessibilityLabel("发送")
                                .accessibilityIdentifier("douyin.messages.composer.send")
                                .disabled(model.working || !active)
                            }
                        }
                        .frame(minHeight: 44)
                    }
                }
                .ddLiquidGlassCapsule(interactive: false)
                circleButton(emojiOpen ? "keyboard" : "face.smiling",
                             label: emojiOpen ? "收起表情" : "表情",
                             id: "douyin.messages.composer.emoji") {
                    focused = false; plusOpen = false; voiceMode = false
                    emojiOpen.toggle()
                }
                circleButton("plus", label: "更多", id: "douyin.messages.composer.plus") {
                    focused = false; emojiOpen = false
                    plusOpen.toggle()
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("douyin.messages.composer")
        }
        .ddOnGeometryChange(for: CGFloat.self) { $0.size.height } action: { model.height = $0 }
        .animation(.easeOut(duration: 0.15), value: focused)
        .animation(.easeOut(duration: 0.2), value: emojiOpen)
        .animation(.easeOut(duration: 0.2), value: plusOpen)
        .animation(.easeOut(duration: 0.15), value: voiceMode)
        .ddOnChange(of: active) { _, active in if !active { focused = false; emojiOpen = false; plusOpen = false; dictation.cancel() } }
        .ddOnChange(of: focused) { _, focused in
            model.isEditing = focused
            if focused { emojiOpen = false; plusOpen = false }
        }
        .task(id: emojiOpen) {
            if emojiOpen, let bridge { await DYEmojiStore.shared.load(bridge: bridge) }
        }
        .sheet(item: Binding(get: { photoDraft.map(DYChatPhotoConfirm.Item.init) }, set: { if $0 == nil { photoDraft = nil } })) { item in
            DYChatPhotoConfirm(image: item.draft.preview, sending: model.working,
                onCancel: { photoDraft = nil },
                onSend: {
                    let draft = item.draft
                    Task {
                        _ = await model.sendImage(draft)
                        photoDraft = nil
                    }
                })
                .ddPresentationDetents([.height(380)])
                .ddPresentationDragIndicator(.visible)
                .interactiveDismissDisabled(model.working)
        }
        .alert("图片不能发送", isPresented: Binding(get: { photoError != nil }, set: { if !$0 { photoError = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(photoError ?? "") }
        .onDisappear { model.isEditing = false }
    }

    private func circleButton(_ icon: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20, weight: .regular))
                .frame(width: 44, height: 44).contentShape(.circle)
        }
        .buttonStyle(.plain)
        .ddLiquidGlassCircle()
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .disabled(model.working || !active)
    }

    /// 加号面板：只放真能用的（相册发图 / 表情 / 语音转文字），不摆死按钮
    private var plusPanel: some View {
        HStack(spacing: 12) {
            DDPhotoPicker(onPick: { raw in Task { await loadPhoto(raw) } }) {
                plusItem("photo.on.rectangle", "相册")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("发送图片")
            .accessibilityIdentifier("douyin.messages.composer.attachment")
            .disabled(model.working || !active || photoLoading)
            .simultaneousGesture(TapGesture().onEnded { plusOpen = false; focused = false })
            Button { plusOpen = false; voiceMode = false; emojiOpen = true } label: {
                plusItem("face.smiling", "表情")
            }
            .buttonStyle(.plain)
            Button { plusOpen = false; emojiOpen = false; focused = false; voiceMode = true } label: {
                plusItem("waveform", "语音转文字")
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .ddLiquidGlassCard(cornerRadius: 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.messages.composer.plusPanel")
    }

    private func plusItem(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 24, weight: .regular))
                .frame(width: 56, height: 56)
                .background(DDPalette.card, in: RoundedRectangle(cornerRadius: 14))
            Text(title).font(.caption).foregroundStyle(DDPalette.textSecondary)
        }
        .frame(width: 68)
        .contentShape(Rectangle())
    }

    /// raw 是 DDPhotoPicker（PHPicker 桥接）回调的原始图片数据，
    /// nil = 读取失败；用户取消选图不会走到这里。
    private func loadPhoto(_ raw: Data?) async {
        photoLoading = true
        defer { photoLoading = false }
        guard let raw else {
            photoError = "没能读取这张图片"
            return
        }
        let prepared = await Task.detached(priority: .userInitiated) { DYCommentImagePrep.prepare(raw) }.value
        if let prepared { photoDraft = prepared } else { photoError = "这张图片用不了（格式不支持或太大）" }
    }

}

/// Equatable 隔离：打字/键盘状态变化引起输入栏整体重算时，表情网格不跟着重排；
/// 表情图到货由它自己观察 store 更新，不靠父视图。
private struct DYChatEmojiPanel: View, Equatable {
    static func == (a: DYChatEmojiPanel, b: DYChatEmojiPanel) -> Bool { true }
    @ObservedObject private var store = DYEmojiStore.shared
    let onInsert: (String) -> Void
    let onDelete: () -> Void
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 8)

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 6) {
                ForEach(store.names, id: \.self) { name in
                    Button { onInsert(name) } label: {
                        if let img = store.images[name] {
                            Image(uiImage: img).resizable().scaledToFit()
                                .frame(width: 30, height: 30)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                }
            }
            .padding(10)
            .padding(.bottom, 36)
        }
        .frame(height: 220)
        .overlay { if store.names.isEmpty { ProgressView() } }
        .overlay(alignment: .bottomTrailing) {
            Button(action: onDelete) {
                Image(systemName: "delete.left").font(.system(size: 18, weight: .regular))
                    .frame(width: 52, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .ddLiquidGlassCapsule(interactive: false)
            .padding(8)
            .accessibilityLabel("删除")
            .accessibilityIdentifier("douyin.messages.composer.emoji.delete")
        }
        .ddLiquidGlassCard(cornerRadius: 20)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("douyin.messages.composer.emojiPanel")
    }
}

private struct DYChatPhotoConfirm: View {
    struct Item: Identifiable {
        let id = UUID()
        let draft: DYCommentImageDraft
    }
    let image: UIImage
    let sending: Bool
    let onCancel: () -> Void
    let onSend: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("发送图片").font(.headline)
            Image(uiImage: image)
                .resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            HStack(spacing: 12) {
                Button(role: .cancel, action: onCancel) { Text("取消").frame(maxWidth: .infinity) }
                    .ddGlassButton().controlSize(.large)
                    .disabled(sending)
                Button(action: onSend) {
                    Group { if sending { ProgressView() } else { Text("发送") } }.frame(maxWidth: .infinity)
                }
                .ddGlassButton()
                .disabled(sending)
                .accessibilityIdentifier("douyin.messages.photo.send")
            }
        }
        .padding(20)
        .accessibilityIdentifier("douyin.messages.photo.confirm")
    }
}

/// 按住说话转文字：系统语音识别（中文），松开把识别文字填进输入框，
/// 不自动发送——抖音私信没有语音消息发送通道，假装发语音等于丢消息。
@MainActor
final class DYChatDictation: ObservableObject {
    @Published private(set) var listening = false
    @Published private(set) var note: String?
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var transcript = ""

    func start() {
        guard !listening else { return }
        note = nil
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                guard status == .authorized else {
                    self.note = "语音识别没开权限，可在系统设置里打开"
                    return
                }
                // AVAudioApplication 是 iOS 17+；iOS 15/16 用 AVAudioSession 的同名权限请求
                let onPermission: @Sendable (Bool) -> Void = { [weak self] granted in
                    Task { @MainActor in
                        guard let self else { return }
                        guard granted else {
                            self.note = "麦克风没开权限，可在系统设置里打开"
                            return
                        }
                        self.begin()
                    }
                }
                if #available(iOS 17.0, *) {
                    AVAudioApplication.requestRecordPermission(completionHandler: onPermission)
                } else {
                    AVAudioSession.sharedInstance().requestRecordPermission(onPermission)
                }
            }
        }
    }

    private func begin() {
        guard let recognizer, recognizer.isAvailable, !listening else {
            note = "语音识别暂时不可用"
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            request = req
            transcript = ""
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                req.append(buffer)
            }
            engine.prepare()
            try engine.start()
            listening = true
            task = recognizer.recognitionTask(with: req) { [weak self] result, _ in
                guard let self, let result else { return }
                Task { @MainActor in self.transcript = result.bestTranscription.formattedString }
            }
        } catch {
            note = "录音没能开始，请重试"
            teardown()
        }
    }

    func stop(_ done: @escaping (String) -> Void) {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        teardown()
        // 识别结果常在松手后才补全最后一截：稍等再取
        Task { @MainActor in
            try? await ddSleep(milliseconds: Double(350))
            let late = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            done(late.isEmpty ? text : late)
            if late.isEmpty && text.isEmpty { note = "没听清，再试一次" }
        }
    }

    func cancel() { teardown() }

    private func teardown() {
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.finish()
        request = nil
        task = nil
        listening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
