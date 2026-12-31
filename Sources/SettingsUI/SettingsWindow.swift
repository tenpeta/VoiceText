import AppKit
import Carbon
import SwiftUI
import AVFoundation

private final class SettingsWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        let isMouseDown = event.type == .leftMouseDown || event.type == .rightMouseDown
        if isMouseDown, event.window === self, let editingView = activeEditingView {
            let point = editingView.convert(event.locationInWindow, from: nil)
            if !editingView.visibleRect.contains(point) {
                makeFirstResponder(nil)
            }
        }

        super.sendEvent(event)

        if event.type == .leftMouseUp, event.window === self, activeEditor == nil,
           (firstResponder as? ShortcutRecorderButton)?.listening != true {
            makeFirstResponder(nil)
        }
    }

    private var activeEditingView: NSView? {
        if let recorder = firstResponder as? ShortcutRecorderButton, recorder.listening {
            return recorder
        }
        guard let editor = activeEditor else { return nil }
        return editor.isFieldEditor ? (editor.delegate as? NSView ?? editor) : editor
    }

    private var activeEditor: NSTextView? {
        guard let editor = firstResponder as? NSTextView, editor.isEditable else { return nil }
        return editor
    }
}

@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    init(settings: AppSettings, session: SettingsSession) {
        let window = SettingsWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 634),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "VoiceText"; window.minSize = NSSize(width: 760, height: 540)
        window.titleVisibility = .hidden
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.titlebarAppearsTransparent = true; window.isReleasedWhenClosed = false
        super.init(window: window)
        window.contentViewController = NSHostingController(rootView: SettingsRoot(settings: settings, session: session))
        window.delegate = self
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }
}

private enum SettingsPage: String, CaseIterable, Identifiable {
    case input = "输入", appearance = "外观", voice = "语音", reading = "朗读", history = "历史"
    var id: String { rawValue }
    var icon: String {
        switch self { case .input: return "keyboard"; case .appearance: return "paintpalette"; case .voice: return "mic"; case .reading: return "speaker.wave.2"; case .history: return "clock.arrow.circlepath" }
    }
}

private struct CompactSwitch: ToggleStyle {
    var showsLabel = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 9) {
                if showsLabel { configuration.label }
                Capsule()
                    .fill(configuration.isOn ? Color.indigo : Color.secondary.opacity(0.4))
                    .frame(width: 31, height: 18)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(.white).frame(width: 14, height: 14)
                            .shadow(color: .black.opacity(0.15), radius: 1, y: 1).padding(2)
                    }
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
            }.frame(minHeight: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(configuration).toggleStyle(.switch) }
    }
}

struct SettingsAction: ButtonStyle {
    var footer = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: footer ? 13 : 12, weight: .medium))
            .foregroundStyle(configuration.role == .destructive ? Color.red : Color.primary)
            .padding(.horizontal, footer ? 14 : 10).frame(minHeight: footer ? 28 : 25)
            .background(Color.primary.opacity(configuration.isPressed ? 0.16 : 0.08), in: Capsule())
            .opacity(enabled ? 1 : 0.5)
    }
}

private struct SettingsScroll<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .toggleStyle(CompactSwitch())
        .labeledContentStyle(SettingsLabelStyle())
    }
}

private struct SettingsLabelStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            configuration.content
        }
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var actionDisabled = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !title.isEmpty {
                HStack {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if let actionTitle, let action {
                        Button(actionTitle, action: action).controlSize(.small).disabled(actionDisabled)
                    }
                }.frame(minHeight: 23).padding(.horizontal, 6)
            }
            VStack(alignment: .leading, spacing: 8, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(SettingsSurface(layer: .card))
        }
    }
}

private struct SettingsRoot: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var session: SettingsSession
    @State private var page: SettingsPage = .input
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Image(systemName: "character.cursor.ibeam").font(.system(size: 25, weight: .medium)).foregroundStyle(.indigo)
                    Text("VoiceText").font(.system(size: 16, weight: .semibold))
                }.padding(.top, 8).padding(.leading, 8).padding(.bottom, 18)
                ForEach(SettingsPage.allCases) { item in
                    let selected = page == item
                    let tint: Color = scheme == .dark ? .white : .indigo
                    Button { page = item } label: {
                        HStack(spacing: 10) {
                            Image(systemName: item.icon).font(.system(size: 16)).frame(width: 22)
                            Text(item.rawValue).fontWeight(selected ? .semibold : .regular)
                        }
                        .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 37, alignment: .leading)
                        .background(Capsule().fill(tint.opacity(selected ? 0.12 : 0)))
                        .overlay(Capsule().strokeBorder(tint.opacity(selected ? 0.27 : 0), lineWidth: 1))
                        .contentShape(Capsule())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer()
                Text("原生输入 · 云端识别").font(.caption).foregroundStyle(.secondary).padding(8)
            }
            .padding(12).frame(width: 188)
            .background(SettingsSurface(layer: .sidebar))
            VStack(alignment: .leading, spacing: 0) {
                if page != .history {
                    HStack {
                        Text(page.rawValue).font(.system(size: 22, weight: .semibold))
                        Spacer()
                        if page == .voice {
                            Toggle("语音输入", isOn: $settings.value.voiceEnabled)
                                .disabled(session.busy)
                        } else if page == .reading {
                            Toggle("选区朗读", isOn: Binding(get: { settings.value.readSelection == true },
                                                         set: { settings.value.readSelection = $0 }))
                        }
                    }.toggleStyle(CompactSwitch()).padding(.horizontal, 24).padding(.bottom, 16)
                }
                switch page {
                case .input: InputSettings(settings: settings, engine: session)
                case .appearance: AppearanceSettingsView(settings: settings)
                case .voice: VoiceSettings(settings: settings, voice: session)
                case .reading: ReadingSettingsView(settings: settings)
                case .history: HistoryView(history: session.history, lastText: session.lastText)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.top, 10)
        }.font(.system(size: 13)).buttonStyle(SettingsAction())
        .padding(.top, 26).padding(10).background(SettingsSurface(layer: .window)).ignoresSafeArea().tint(.indigo)
    }
}

struct SettingsSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let items: [(String, Value)]
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items, id: \.1) { item in
                let selected = item.1 == selection
                Button { selection = item.1 } label: {
                    Text(item.0).font(.system(size: 12, weight: selected ? .semibold : .medium))
                        .foregroundStyle(selected ? Color.primary : .secondary)
                        .padding(.horizontal, 10).frame(height: 25)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(scheme == .dark ? Color(white: 0.37) : .white)
                                    .overlay(RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(.white.opacity(scheme == .dark ? 0.22 : 0), lineWidth: 0.8))
                                    .shadow(color: .black.opacity(0.16), radius: 2, y: 1)
                            }
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }.padding(3)
        .background(Color.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
        .accessibilityElement(children: .contain).accessibilityLabel(title)
    }
}

private struct InputSettings: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var engine: SettingsSession
    @State private var message = ""
    var body: some View {
        SettingsScroll {
            SettingsGroup(title: "全拼") {
                if !engine.ready {
                    LabeledContent("全拼", value: engine.error ?? "正在准备词库…")
                }
                LabeledContent("简繁切换") {
                    SettingsSegments(title: "简繁切换", selection: $settings.value.simplified,
                                     items: [("简体", true), ("繁体", false)])
                }
                Divider()
                LabeledContent("使用英文标点") {
                    Toggle("使用英文标点", isOn: $settings.value.asciiPunctuation).toggleStyle(CompactSwitch(showsLabel: false))
                }
                Divider()
                LabeledContent("用户词典") {
                    Button("打开目录 ↗") { NSWorkspace.shared.open(AppPaths.rime) }
                }
            }
            SettingsGroup(title: "快捷键") {
                LabeledContent("切换中英文") {
                    Text("⇧ Shift").padding(.horizontal, 10).frame(height: 26)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
                        .help("左、右 Shift 均可")
                }
            }
            SettingsGroup(title: "系统设置") {
                LabeledContent("输入法") {
                    Button("注册输入法") {
                        do { try InputInstaller.install(); message = "" }
                        catch { message = error.localizedDescription }
                    }.help("注册后，在系统键盘设置中添加 VoiceText。")
                    Button("打开键盘设置 ↗") { InputInstaller.openSystemSettings() }
                }
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
                Divider()
                LabeledContent("辅助功能") {
                    if let allowed = engine.accessibility {
                        Circle().fill(allowed ? Color.green : .orange).frame(width: 6, height: 6)
                        Text(allowed ? "已允许" : "未允许").foregroundStyle(.secondary)
                    }
                    Button("打开辅助功能设置 ↗") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                }
            }
            Text("选区朗读需要辅助功能权限。").font(.system(size: 12)).foregroundStyle(.secondary).padding(.leading, 6)
        }
            .onAppear { engine.refreshPermissions() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                engine.refreshPermissions()
            }
    }

}

private protocol ShortcutButtonView: NSViewRepresentable where NSViewType == ShortcutRecorderButton {}

@MainActor private extension ShortcutButtonView {
    func shortcutSize() -> some View {
        // Let the label set the row height while keeping the full button clickable.
        Color.clear.frame(width: 124, height: 22).overlay { self.frame(height: 22) }.help("点击设置快捷键")
    }

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton()
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.focusRingType = .none
        return button
    }

    static func dismantleNSView(_ button: ShortcutRecorderButton, coordinator: ()) {
        if button.listening { SettingsSession.shared.recordShortcut(false) }
    }
}

private struct ShortcutRecorder: ShortcutButtonView {
    @ObservedObject var settings: AppSettings

    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        button.savedTitle = SingleKeyShortcutTracker.name(for: settings.value.voiceKeyCode)
            ?? settings.value.voiceKeyName ?? "按键 \(settings.value.voiceKeyCode)"
        button.onCapture = { code, name in
            var value = settings.value
            value.voiceKeyCode = code; value.voiceModifiers = 0; value.voiceKeyName = name
            settings.value = value
        }
        if !button.listening { button.title = button.savedTitle }
    }
}

private final class ShortcutRecorderButton: NSButton {
    var savedTitle = ""
    var onCombination: ((ReadingShortcut) -> Bool)?
    var onCapture: ((UInt16, String) -> Void)?
    private(set) var listening = false
    private var tracker = SingleKeyShortcutTracker()
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        tracker.reset(); listening = true
        SettingsSession.shared.recordShortcut(true)
        if onCombination != nil {
            title = "请按快捷键…"
        } else { title = "请按一个键…" }
    }

    override func resignFirstResponder() -> Bool {
        stopRecording()
        return super.resignFirstResponder()
    }

    override func keyDown(with event: NSEvent) {
        guard listening else { super.keyDown(with: event); return }
        tracker.reset()
        if event.keyCode == 53 {
            window?.makeFirstResponder(nil)
            return
        }
        if let onCombination {
            guard !event.isARepeat else { return }
            let flags = event.modifierFlags
            let key = event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
            let function = SingleKeyShortcutTracker.functionName(for: event.keyCode)
            guard function != nil || (!flags.intersection([.control, .option, .command]).isEmpty && !key.isEmpty) else {
                title = "请用修饰键或 F 键"; return
            }
            var title = ""
            var mask: UInt32 = 0
            for (flag, bit, symbol) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"),
                                        (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")] where flags.contains(flag) {
                mask |= UInt32(bit)
                title += symbol
            }
            title += function ?? SingleKeyShortcutTracker.name(for: event.keyCode) ?? key
            guard onCombination(ReadingShortcut(code: event.keyCode, modifiers: mask, title: title)) else {
                self.title = "快捷键重复"; return
            }
            savedTitle = title
            window?.makeFirstResponder(nil)
            return
        }
        guard !event.isARepeat,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let name = SingleKeyShortcutTracker.functionName(for: event.keyCode) else {
            title = "请用修饰键或 F 键"; return
        }
        save(event.keyCode, name: name)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if listening && onCombination != nil && event.type == .keyDown { keyDown(with: event); return true }
        return super.performKeyEquivalent(with: event)
    }

    override func flagsChanged(with event: NSEvent) {
        guard listening else { super.flagsChanged(with: event); return }
        if let code = tracker.releasedKey(for: event) {
            guard code != 56 && code != 60 else { title = "Shift 已用于切换中英文"; return }
            save(code, name: SingleKeyShortcutTracker.name(for: code) ?? "按键 \(code)")
        }
    }

    private func save(_ code: UInt16, name: String) {
        if let onCombination {
            guard onCombination(ReadingShortcut(code: code, modifiers: 0, title: name)) else {
                title = "快捷键重复"; return
            }
            savedTitle = name
            window?.makeFirstResponder(nil)
            return
        }
        let settings = SettingsSession.shared.settings.value
        if settings.readingUsesKey(code) {
            title = "该键已用于朗读"; return
        }
        stopRecording()
        savedTitle = name; title = name
        onCapture?(code, name)
        window?.makeFirstResponder(nil)
    }

    private func stopRecording() {
        if listening { SettingsSession.shared.recordShortcut(false) }
        listening = false; tracker.reset(); title = savedTitle
    }
}

private struct AppearanceSettingsView: View {
    @ObservedObject var settings: AppSettings
    var body: some View {
        SettingsScroll {
            SettingsGroup(title: "实时预览") {
                ViewThatFits(in: .horizontal) {
                    preview
                    ScrollView(.horizontal) { preview }
                }.frame(maxWidth: .infinity).padding(.vertical, 20)
            }
            SettingsGroup(title: "主题与文字") {
                LabeledContent("候选窗主题") {
                    SettingsSegments(title: "候选窗主题", selection: $settings.value.appearance.theme,
                                     items: [("跟随系统", .system), ("浅色", .light), ("深色", .dark)])
                }
                Divider()
                LabeledContent("候选布局") {
                    SettingsSegments(title: "候选布局", selection: $settings.value.appearance.layout,
                                     items: [("横排", .horizontal), ("竖排", .vertical)])
                }
                Divider()
                LabeledContent("字体") {
                    Picker("字体", selection: $settings.value.appearance.fontName) {
                        Text("苹方").tag("PingFangSC-Regular")
                        Text("宋体").tag("SongtiSC-Regular")
                        Text("系统字体").tag("")
                    }.labelsHidden().fixedSize().tint(.primary)
                }
                Divider()
                SliderRow(title: "字号", value: $settings.value.appearance.fontSize, range: 13...28)
            }
        }
    }

    private var preview: some View {
        CandidatePreview(style: settings.value.appearance).fixedSize()
    }
}

private struct SliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var body: some View { LabeledContent(title) { Slider(value: $value, in: range, step: 1).frame(maxWidth: 200); Text("\(Int(value))").monospacedDigit().frame(width: 26) } }
}

private struct SpeechVocabularySettings: View {
    @Binding var text: String
    let provider: ASRProvider
    @State private var newWord = ""
    @State private var reorder: ReorderPreview?

    private struct ReorderPreview {
        let word: String
        let origin: CGRect
        var entries: [String]
        var translation: CGSize = .zero
    }
    @State private var tagFrames: [String: CGRect] = [:]
    @GestureState private var draggedWord: String?
    @State private var editor: Editor?
    @State private var draft = ""

    private enum Editor: Identifiable {
        case edit(String), bulk
        var id: String {
            switch self {
            case .edit(let word): return "edit-\(word)"
            case .bulk: return "bulk"
            }
        }
    }

    var body: some View {
        let entries = SpeechHotwords.entries(in: text)
        let active = Set(SpeechHotwords(text, provider: provider).words)
        SettingsGroup(title: "热词") {
            HStack {
                Text("输入词或短语")
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                TextField("", text: $newWord)
                    .accessibilityLabel("输入词或短语")
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .focusEffectDisabled()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color(nsColor: .separatorColor))
                            .allowsHitTesting(false)
                    }
                    .frame(width: 140)
                    .onSubmit(addWord)
                Button("添加", action: addWord)
                    .disabled(SpeechHotwords.entries(in: newWord).isEmpty)
                Button("批量添加…") {
                    draft = ""
                    editor = .bulk
                }
            }
            if !entries.isEmpty {
                VocabularyTagLayout {
                    ForEach(reorder?.entries ?? entries, id: \.self) { word in
                        tag(word, active: active.contains(word))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .topLeading) {
                    if let reorder {
                        tagContent(reorder.word, active: active.contains(reorder.word))
                            .frame(width: reorder.origin.width, height: reorder.origin.height)
                            .offset(x: reorder.origin.minX + reorder.translation.width,
                                    y: reorder.origin.minY + reorder.translation.height)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .coordinateSpace(name: "VocabularyTags")
            }
            Text(provider == .baidu ? providerLimits : "添加易误识别的词语或专有名词。")
                .font(.caption)
                .foregroundStyle(.secondary)
            if provider != .baidu, active.count < entries.count {
                Text("带提示图标的热词会保留在本机，当前服务商会跳过。\(providerLimits)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: draggedWord) {
            if draggedWord == nil { reorder = nil }
        }
        .sheet(item: $editor) { mode in
            VStack(alignment: .leading, spacing: 12) {
                switch mode {
                case .edit:
                    Text("编辑词条").font(.headline)
                    TextField("词或短语", text: $draft)
                        .autocorrectionDisabled()
                case .bulk:
                    Text("批量添加词条").font(.headline)
                    Text("每行粘贴一个词或短语。").foregroundStyle(.secondary)
                    TextEditor(text: $draft)
                        .autocorrectionDisabled()
                        .accessibilityLabel("待添加的词条")
                        .frame(height: 150)
                }
                HStack {
                    Spacer()
                    Button("取消") { editor = nil }
                        .keyboardShortcut(.cancelAction)
                    Button(sheetActionTitle(mode)) { saveDraft(mode) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(SpeechHotwords.entries(in: draft).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 420)
        }
    }

    private var providerLimits: String {
        let limit = "最多发送 \(SpeechHotwords.limit) 个词条。"
        switch provider {
        case .doubao, .soniox: return limit
        case .qwen: return limit + "英文短语最多 7 个单词，含中文等非 ASCII 字符时最多 15 个字符。"
        case .tencent: return limit + "腾讯云要求每条最多 30 个字符（最多 10 个汉字），且不能含空格、英文逗号或竖线。"
        case .xunfei: return limit + "讯飞单次发送的热词上下文最多 2 KB。"
        case .baidu: return "百度智能云当前模型不支持热词，词条仍会保存在本机。"
        }
    }

    private func tag(_ word: String, active: Bool) -> some View {
        tagContent(word, active: active)
            .contentShape(Rectangle())
            .opacity(reorder?.word == word ? 0 : 1)
            .onGeometryChange(for: CGRect.self) { geometry in
                geometry.frame(in: .named("VocabularyTags"))
            } action: { frame in
                tagFrames[word] = frame
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 5, coordinateSpace: .named("VocabularyTags"))
                    .updating($draggedWord) { _, current, _ in current = word }
                    .onChanged { drag in updateReorder(word, drag: drag) }
                    .onEnded { drag in
                        updateReorder(word, drag: drag)
                        if let reorder {
                            text = reorder.entries.joined(separator: "\n")
                        }
                        reorder = nil
                    }
            )
    }

    private func tagContent(_ word: String, active: Bool) -> some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                if !active {
                    Image(systemName: "exclamationmark.circle")
                }
                Text(word).multilineTextAlignment(.leading)
            }
            .foregroundStyle(active ? .primary : .secondary)
            .contentShape(Rectangle())
            .onTapGesture {
                draft = word
                editor = .edit(word)
            }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                draft = word
                editor = .edit(word)
            }
            .help(active ? "编辑 \(word)" : "当前服务商会跳过此词条。\(providerLimits)")
            .accessibilityLabel("编辑 \(word)")
            .accessibilityHint(active ? "" : "当前服务商会跳过此词条")

            Button {
                text = SpeechHotwords.entries(in: text).filter { $0 != word }.joined(separator: "\n")
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .help("删除 \(word)")
            .accessibilityLabel("删除 \(word)")
        }
        .buttonStyle(.borderless)
        .padding(.leading, 9)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private func updateReorder(_ word: String, drag: DragGesture.Value) {
        guard let origin = tagFrames[word] else { return }
        var preview = reorder ?? ReorderPreview(word: word, origin: origin,
                                                entries: SpeechHotwords.entries(in: text))
        preview.translation = drag.translation
        guard let source = preview.entries.firstIndex(of: word),
              let target = preview.entries.indices.first(where: { index in
                  guard index != source, let frame = tagFrames[preview.entries[index]],
                        frame.insetBy(dx: -3, dy: -3).contains(drag.location) else { return false }
                  return index < source ? drag.location.x <= frame.midX : drag.location.x >= frame.midX
              }) else {
            reorder = preview
            return
        }
        preview.entries.remove(at: source)
        preview.entries.insert(word, at: target)
        withAnimation(.easeInOut(duration: 0.15)) {
            reorder = preview
        }
    }

    private func addWord() {
        append(SpeechHotwords.entries(in: newWord))
        newWord = ""
    }

    private func append(_ entries: [String]) {
        guard !entries.isEmpty else { return }
        text = SpeechHotwords.entries(in: ([text] + entries).joined(separator: "\n")).joined(separator: "\n")
    }

    private func sheetActionTitle(_ mode: Editor) -> String {
        switch mode {
        case .edit: return "保存"
        case .bulk: return "添加"
        }
    }

    private func saveDraft(_ mode: Editor) {
        let entries = SpeechHotwords.entries(in: draft)
        switch mode {
        case .edit(let word):
            guard let replacement = entries.first else { return }
            let updated = SpeechHotwords.entries(in: text).map { $0 == word ? replacement : $0 }
            text = SpeechHotwords.entries(in: updated.joined(separator: "\n")).joined(separator: "\n")
        case .bulk:
            append(entries)
        }
        editor = nil
    }
}

private struct VocabularyTagLayout: Layout {
    private let spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrangement(width: proposal.width ?? bounds.width, subviews: subviews).frames
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = ideal.width <= width
                ? ideal
                : subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            usedWidth = max(usedWidth, x + size.width)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), frames)
    }
}

struct SoundBanner<Content: View>: View {
    @ViewBuilder let content: () -> Content
    private let colors = VoiceCapsuleStyle.colors.map { Color(nsColor: $0) }

    var body: some View {
        ZStack {
            LinearGradient(colors: [.indigo.opacity(0.18), .purple.opacity(0.15), .pink.opacity(0.19)],
                           startPoint: .leading, endPoint: .trailing)
            Canvas { context, size in
                context.scaleBy(x: size.width / 750, y: size.height / 120)
                for index in 0..<36 {
                    let u = CGFloat(index) / 35
                    var path = Path()
                    path.move(to: CGPoint(x: -10, y: 37 + u * 55))
                    path.addCurve(to: CGPoint(x: 213, y: 63), control1: CGPoint(x: 75, y: 180 - u * 158),
                                  control2: CGPoint(x: 114, y: -45 + u * 151))
                    path.addCurve(to: CGPoint(x: 510, y: 60), control1: CGPoint(x: 312, y: 171 - u * 151),
                                  control2: CGPoint(x: 415, y: 88))
                    path.addCurve(to: CGPoint(x: 760, y: 35 + 64 * u), control1: CGPoint(x: 605, y: 32),
                                  control2: CGPoint(x: 620, y: 177 - 200 * u))
                    context.stroke(path, with: .linearGradient(Gradient(colors: colors), startPoint: .zero,
                                                             endPoint: CGPoint(x: 750, y: 0)), lineWidth: 1)
                }
            }.opacity(0.26)
            content().shadow(color: .black.opacity(0.15), radius: 7, y: 3)
        }.frame(height: 102).clipped()
    }
}

private struct RecordingExample: View {
    let expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let colors = VoiceCapsuleStyle.colors.map { Color(nsColor: $0) }

    var body: some View {
        SoundBanner {
            HStack(spacing: 12) {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { time in
                    let phase = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate * 6
                    HStack(spacing: 3) {
                        ForEach(colors.indices, id: \.self) { i in
                            Capsule().fill(colors[i]).frame(width: 3, height: VoiceCapsuleStyle.barHeight(index: i, phase: phase, amplitude: 0.72))
                        }
                    }
                }.frame(width: 27, height: 26)
                if expanded { Text("今天阳光真好，出去散散步吧。").font(.system(size: 15)) }
                Text("00:03").monospacedDigit().opacity(0.72)
            }
            .foregroundStyle(VoiceCapsuleStyle.ink)
            .padding(.horizontal, 18).frame(height: 48)
            .background(Color(nsColor: VoiceCapsuleStyle.background), in: Capsule())
            .animation(.easeInOut(duration: reduceMotion ? 0 : 0.25), value: expanded)
        }
        .accessibilityLabel("录音浮窗示例")
    }
}

private struct VoiceSettings: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var voice: SettingsSession
    @State private var showingProviderSheet = false
    @State private var inspectedProvider: ProviderChoice?
    @State private var asrKey = ""
    @State private var xunfeiAPIKey = ""
    @State private var cleanupKey = ""
    @State private var testingConnection = false
    @State private var connectionPassed = false
    @State private var connectionError: String?
    @State private var asrMessage: String?
    @State private var message = ""

    var body: some View {
        SettingsScroll {
            VStack(spacing: 0) {
                RecordingExample(expanded: settings.value.previewEnabled)
                HStack {
                    microphoneStatus
                    Spacer()
                    if voice.canCancel { Button("取消") { voice.cancel() } }
                    if voice.busy { ProgressView().controlSize(.small) }
                    Button(voice.phase == .recording ? "结束录音" : "测试录音") { voice.toggleTest() }
                        .disabled(!settings.value.voiceEnabled || testingConnection || (voice.busy && voice.phase != .recording))
                }.padding(.horizontal, 14).frame(minHeight: 41)
                if !voice.status.isEmpty { Text(voice.status).font(.caption).foregroundStyle(.secondary).padding(.bottom, 8) }
            }.background(SettingsSurface(layer: .card)).clipShape(RoundedRectangle(cornerRadius: 15))
            HStack(alignment: .top, spacing: 14) {
                ProviderRow(current: .cloud(settings.value.provider), open: openProviderSheet)
                    .disabled(voice.busy)
                SettingsGroup(title: "听写控制", actionTitle: "恢复默认",
                              action: { settings.value.resetVoiceShortcut() },
                              actionDisabled: settings.value.readingUsesKey(SettingsValue.defaultVoiceKey)) {
                    HStack {
                        Text("快捷键")
                        Spacer()
                        ShortcutRecorder(settings: settings).shortcutSize()
                    }.help("开始或结束语音，按 Esc 取消设置或录音。")
                    Divider()
                    HStack {
                        Text("流式预览")
                        Spacer()
                        Toggle("流式预览", isOn: $settings.value.previewEnabled)
                            .toggleStyle(CompactSwitch(showsLabel: false)).disabled(voice.busy)
                    }
                }
            }
            SpeechVocabularySettings(text: Binding(get: { settings.value.speechHotwords ?? "" },
                                                   set: { settings.value.speechHotwords = $0 }),
                                     provider: settings.value.provider)
            SettingsGroup(title: "文本整理") {
                LabeledContent("识别后去除多余语气词和无意重复") {
                    Toggle("识别后去除多余语气词和无意重复", isOn: $settings.value.cleanupEnabled).toggleStyle(CompactSwitch(showsLabel: false))
                }
                if settings.value.cleanupEnabled {
                    TextField("文本整理接口完整地址", text: $settings.value.cleanup.endpoint)
                    TextField("文本模型名称", text: $settings.value.cleanup.model)
                    SecureField("文本整理 API Key", text: $cleanupKey)
                    Button("保存整理密钥") { message = save(cleanupKey, account: "cleanup") }
                    Text("整理失败时使用原始转写。").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
            .sheet(isPresented: $showingProviderSheet) { providerSheet }
            .onAppear { voice.refreshPermissions() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                voice.refreshPermissions()
            }
            .onChange(of: connectionInputs) { resetConnectionResult() }
            .onChange(of: asrAccount, initial: true) {
                asrMessage = nil
                asrKey = ""
                xunfeiAPIKey = ""
                do {
                    let stored = try CredentialStore.shared.read(asrAccount)
                    if providerConfiguration.provider == .xunfei {
                        if !stored.isEmpty {
                            let credentials = try JSONDecoder().decode(XunfeiCredentials.self, from: Data(stored.utf8))
                            xunfeiAPIKey = credentials.apiKey
                            asrKey = credentials.apiSecret
                        }
                    } else {
                        asrKey = stored
                    }
                } catch { asrMessage = error.localizedDescription }
            }
            .onAppear {
                do { cleanupKey = try CredentialStore.shared.read("cleanup") }
                catch { message = error.localizedDescription }
            }
    }

    private var microphoneStatus: some View {
        HStack {
            switch voice.microphone {
            case .authorized:
                Label("麦克风已授权", systemImage: "checkmark.circle.fill")
            case .denied:
                Label("未允许 VoiceText 使用麦克风", systemImage: "mic.slash")
                Spacer()
                Button("打开麦克风设置") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                }
            case .restricted:
                Label("麦克风受系统限制", systemImage: "mic.slash")
            case .notDetermined:
                Label("需要麦克风授权", systemImage: "mic")
                Spacer()
                Button("启用麦克风") { voice.requestMicrophone() }
            default:
                Text("正在检查麦克风权限…")
            }
        }
    }

    private func openProviderSheet(_ provider: ProviderChoice?) {
        inspectedProvider = provider
        showingProviderSheet = true
    }

    private var providerSheet: some View {
        ProviderSheet(title: "选择语音识别服务", providers: ASRProvider.allCases.map(ProviderChoice.cloud),
                      current: .cloud(settings.value.provider), inspectedProvider: $inspectedProvider,
                      busy: voice.busy || testingConnection, select: { choice in
            if let provider = choice.provider { settings.value.provider = provider }
        }) { choice in
            if let provider = choice.provider { providerSettings(for: provider) }
        }
    }

    private func providerSettings(for provider: ASRProvider) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                LabeledContent("模型名称", value: provider.modelTitle)
                LabeledContent("模型 ID", value: provider.modelID)
                switch provider {
                case .qwen:
                    LabeledContent("地域", value: "华北2（北京）")
                    ProviderField(title: "业务空间 ID", text: Binding(get: { settings.value.qwenWorkspaceID ?? "" }, set: { settings.value.qwenWorkspaceID = $0 }))
                case .tencent:
                    ProviderField(title: "AppID", text: Binding(get: { settings.value.tencentAppID ?? "" }, set: { settings.value.tencentAppID = $0 }))
                    ProviderField(title: "SecretId", text: Binding(get: { settings.value.tencentSecretID ?? "" }, set: { settings.value.tencentSecretID = $0 }))
                case .xunfei:
                    ProviderField(title: "AppID", text: Binding(get: { settings.value.xunfeiAppID ?? "" }, set: { settings.value.xunfeiAppID = $0 }))
                case .doubao, .baidu, .soniox:
                    EmptyView()
                }
                ProviderField(title: asrKeyLabel(for: provider), text: $asrKey, secret: true)
                if provider == .xunfei {
                    ProviderField(title: "APIKey", text: $xunfeiAPIKey, secret: true)
                }
                if provider == .qwen {
                    Toggle("文本润色", isOn: Binding(get: { settings.value.qwenPolish ?? false },
                                                   set: { settings.value.qwenPolish = $0 }))
                    if settings.value.qwenPolish == true { qwenPolishControls }
                } else if provider == .doubao {
                    Toggle("语义顺滑", isOn: Binding(get: { settings.value.doubaoPolish ?? false },
                                                   set: { settings.value.doubaoPolish = $0 }))
                }
                Divider()
                HStack {
                    Button("保存密钥") {
                        resetConnectionResult()
                        saveASRCredentials()
                    }
                    .disabled(testingConnection)
                    Spacer()
                    Button(testingConnection ? "连接中…" : "测试连接") { testConnection() }
                        .disabled(voice.busy || testingConnection)
                    if connectionPassed {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.monochrome)
                            .foregroundStyle(.secondary)
                            .help("连接测试通过")
                            .accessibilityLabel("连接测试通过")
                    }
                }
                if let asrMessage {
                    Text(asrMessage).font(.caption).foregroundStyle(.secondary)
                }
                if let connectionError {
                    Text(connectionError).font(.caption).foregroundStyle(.secondary)
                }
                if provider == .doubao {
                    Text("使用小时版，按语音时长计费。").font(.caption).foregroundStyle(.secondary)
                } else if provider == .xunfei {
                    Text("单次录音最长 60 秒。实时预览需开通动态修正。").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var qwenPolishControls: some View {
        Group {
            Picker("润色方式", selection: $settings.value.polishOptions.mode) {
                ForEach(QwenPolishOptions.Mode.allCases, id: \.self) { mode in
                    switch mode {
                    case .standard: Text("模型默认").tag(mode)
                    case .custom: Text("自定义指令").tag(mode)
                    default: Text("等级 \(mode.rawValue)").tag(mode)
                    }
                }
            }
            if settings.value.polishOptions.mode == .custom {
                TextField("留空使用默认指令", text: $settings.value.polishOptions.prompt, axis: .vertical)
                    .lineLimit(3...6)
                    .textFieldStyle(.roundedBorder)
                Button("恢复默认指令") {
                    settings.value.polishOptions.prompt = QwenPolishOptions.defaultPrompt
                }
            }
        }
    }

    private var providerConfiguration: SettingsValue {
        var configuration = settings.value
        if let provider = inspectedProvider?.provider { configuration.provider = provider }
        return configuration
    }

    private var asrAccount: String { providerConfiguration.asrAccount }

    private var connectionInputs: [String] {
        let value = providerConfiguration
        switch value.provider {
        case .doubao: return [value.asrAccount, String(value.doubaoPolish ?? false), asrKey]
        case .qwen: return [value.asrAccount, value.qwenWorkspaceID ?? "", String(value.qwenPolish ?? false),
                            String(value.polishOptions.mode.rawValue), value.polishOptions.prompt, asrKey]
        case .tencent: return [value.asrAccount, value.tencentAppID ?? "", value.tencentSecretID ?? "", asrKey]
        case .xunfei: return [value.asrAccount, value.xunfeiAppID ?? "", xunfeiAPIKey, asrKey]
        case .baidu, .soniox: return [value.asrAccount, asrKey]
        }
    }

    private func resetConnectionResult() {
        connectionPassed = false
        connectionError = nil
    }

    private func asrKeyLabel(for provider: ASRProvider) -> String {
        switch provider {
        case .doubao, .qwen, .baidu, .soniox: return "API Key"
        case .tencent: return "SecretKey"
        case .xunfei: return "APISecret"
        }
    }

    private func testConnection() {
        let configuration = providerConfiguration
        let testedInputs = connectionInputs
        testingConnection = true
        resetConnectionResult()
        Task { @MainActor in
            defer { testingConnection = false }
            var sink: VoiceAudioSink?
            do {
                let key = try CredentialStore.shared.read(configuration.asrAccount)
                guard !key.isEmpty else { throw VoiceTextError.message("请先填写并保存密钥，再测试连接。") }
                let service = try configuration.asrConfiguration()
                let connection = VoiceAudioSink(settings: configuration, configuration: service, key: key)
                sink = connection
                try await connection.start(testingConnection: true)
                if testedInputs == connectionInputs { connectionPassed = true }
            } catch {
                if testedInputs == connectionInputs { connectionError = error.localizedDescription }
            }
            await sink?.cancel()
        }
    }
    private func saveASRCredentials() {
        guard providerConfiguration.provider == .xunfei else {
            asrMessage = save(asrKey, account: asrAccount)
            return
        }
        let apiKey = xunfeiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiSecret = asrKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if apiKey.isEmpty && apiSecret.isEmpty {
            asrMessage = save("", account: asrAccount)
            return
        }
        guard !apiKey.isEmpty, !apiSecret.isEmpty else {
            asrMessage = "请同时填写 APIKey 和 APISecret。"
            return
        }
        do {
            let credentials = XunfeiCredentials(apiKey: apiKey, apiSecret: apiSecret)
            asrMessage = save(String(decoding: try JSONEncoder().encode(credentials), as: UTF8.self),
                              account: asrAccount)
        } catch { asrMessage = error.localizedDescription }
    }

    private func save(_ value: String, account: String) -> String {
        let key = value.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try CredentialStore.shared.save(key, account: account)
            return key.isEmpty ? "已删除密钥。" : "已保存到本机。"
        } catch { return error.localizedDescription }
    }
}

private enum ProviderChoice: Hashable {
    case cloud(ASRProvider)
    case system

    var provider: ASRProvider? {
        if case .cloud(let provider) = self { return provider }
        return nil
    }

    var title: String { provider?.title ?? "macOS 系统" }

    var readingModelTitle: String {
        switch self {
        case .system: "系统语音合成"
        case .cloud(.qwen): "千问语音合成 4 TTS"
        case .cloud(.tencent): "超自然大模型 2.0"
        case .cloud(.doubao): "豆包语音合成 3.0"
        case .cloud(let provider): provider.modelTitle
        }
    }

    @ViewBuilder var icon: some View {
        if let provider { SpeechProviderIcon(provider: provider) }
        else { Image(systemName: "apple.logo").font(.title2).foregroundStyle(.primary).frame(width: 32, height: 32) }
    }
}

private struct ProviderRow: View {
    let current: ProviderChoice
    var reading = false
    var subtitle: String? = nil
    let open: (ProviderChoice?) -> Void

    var body: some View {
        SettingsGroup(title: reading ? "语音合成" : "识别服务", actionTitle: "切换", action: { open(nil) }) {
            Button { open(current) } label: {
                HStack(spacing: 10) {
                    current.icon
                    VStack(alignment: .leading, spacing: 4) {
                        Text(current.title).fontWeight(.medium)
                        if let subtitle {
                            Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
                        } else if !reading, let provider = current.provider {
                            Text(provider.modelTitle).font(.system(size: 12)).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, minHeight: 61).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }
}

private struct ProviderField: View {
    let title: String
    @Binding var text: String
    var secret = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
            Group {
                if secret { SecureField(title, text: $text) }
                else { TextField(title, text: $text) }
            }
            .labelsHidden().textFieldStyle(.plain)
            .padding(.horizontal, 11).frame(height: 35)
            .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.14)))
        }
    }
}

private struct ProviderDetails<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var bounds = CGRect.zero
    private let maxHeight: CGFloat = 310

    var body: some View {
        let height = bounds.height > 0 ? min(bounds.height, maxHeight) : maxHeight
        ScrollView(.vertical, showsIndicators: false) {
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(3)
                .padding(.trailing, 6)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .scrollView) } action: { bounds = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .frame(height: height)
        .overlay(alignment: .topTrailing) {
            if bounds.height > height + 1 {
                let scale = height / bounds.height
                Capsule().fill(.secondary.opacity(0.5))
                    .frame(width: 3, height: height * scale)
                    .offset(y: min(max(0, -bounds.minY * scale), height * (1 - scale)))
                    .allowsHitTesting(false)
            }
        }
    }
}

private struct ProviderSheet<Detail: View>: View {
    let title: String
    let providers: [ProviderChoice]
    let current: ProviderChoice
    @Binding var inspectedProvider: ProviderChoice?
    let busy: Bool
    let select: (ProviderChoice) -> Void
    @ViewBuilder let detail: (ProviderChoice) -> Detail
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(inspectedProvider == nil ? title : "服务商设置")
                    .font(.system(size: 19, weight: .semibold)).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").frame(width: 24, height: 24).contentShape(Rectangle())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction).accessibilityLabel("关闭")
            }
            if let provider = inspectedProvider {
                HStack(spacing: 11) {
                    provider.icon
                    Text(provider.title).fontWeight(.semibold)
                }
                ProviderDetails {
                    detail(provider)
                }
                .id(provider)
            } else {
                Text("选择服务商，查看模型并配置连接。").foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(providers, id: \.self) { provider in
                        SpeechProviderCard(provider: provider, selected: provider == current) {
                            inspectedProvider = provider
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Spacer()
                if inspectedProvider != nil {
                    Button("返回列表") { inspectedProvider = nil }
                        .buttonStyle(SettingsAction(footer: true)).disabled(busy)
                }
                let switching = inspectedProvider != nil && inspectedProvider != current
                Button {
                    if let provider = inspectedProvider, switching { select(provider) }
                    dismiss()
                } label: {
                    Text(switching ? "使用此服务商" : "完成")
                        .fontWeight(.medium).padding(.horizontal, 14).frame(height: 28)
                        .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                        .background(Color.primary, in: Capsule())
                }.buttonStyle(.plain).disabled(busy && switching)
            }.padding(.top, 5)
        }
        .padding(23).frame(width: 476)
        .buttonStyle(SettingsAction()).toggleStyle(CompactSwitch())
        .labeledContentStyle(SettingsLabelStyle())
        .font(.system(size: 13))
        .presentationBackground(scheme == .dark ? Color(white: 0.13) : Color(red: 0.975, green: 0.978, blue: 1))
    }
}

private struct SpeechProviderCard: View {
    let provider: ProviderChoice
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        Button(action: action) {
            HStack(spacing: 10) {
                provider.icon
                Text(provider.title).fontWeight(.medium)
                Spacer(minLength: 2)
                if selected { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .padding(.horizontal, 13).frame(height: 60)
            .background(shape.fill(Color.indigo.opacity((selected ? 0.10 : 0) + (hovering ? 0.06 : 0))))
            .overlay(shape.strokeBorder(selected ? Color.indigo : .primary.opacity(0.14)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(provider.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint("打开服务商设置")
    }
}

private struct SpeechProviderIcon: View {
    let provider: ASRProvider

    var body: some View {
        Image("SpeechProvider-\(provider.rawValue)")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .foregroundStyle(.primary)
            .frame(width: 29, height: 29)
            .accessibilityHidden(true)
    }
}

private struct HistoryView: View {
    let history: HistoryStore
    let lastText: String
    @State private var records: [VoiceRecord] = []
    @State private var offset = 0
    @State private var hasNext = false
    @State private var error = ""
    @State private var confirmClear = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("历史").font(.system(size: 22, weight: .semibold))
                Spacer()
                Button("刷新") { Task { await load() } }
                Button("清空历史", role: .destructive) { confirmClear = true }.disabled(records.isEmpty)
            }
            Text("仅保存文字，不保存录音").font(.system(size: 14, weight: .semibold)).padding(.leading, 6)
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(.caption) }
            if records.isEmpty {
                VStack(spacing: 12) { Image(systemName: "text.bubble").font(.system(size: 36)).foregroundStyle(.tertiary); Text("还没有语音记录").font(.headline); Text("在语音页完成一次录音，结果就会保存在这里。").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(records) { record in
                            if record.id != records.first?.id { Divider().padding(.horizontal, 14) }
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(record.createdAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                                    Text(ASRProvider(rawValue: record.provider)?.title ?? record.provider).font(.caption).foregroundStyle(.secondary)
                                    Spacer()
                                    Button("复制") { copy(record.finalText) }.buttonStyle(.borderless)
                                    Button(role: .destructive) { Task { do { try await history.delete(id: record.id); await load() } catch { self.error = error.localizedDescription } } } label: { Image(systemName: "trash").foregroundStyle(.red) }.buttonStyle(.borderless)
                                }
                                Text(record.finalText).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                                if record.rawText != record.finalText { DisclosureGroup("识别原文") { Text(record.rawText).textSelection(.enabled).foregroundStyle(.secondary) }.font(.caption) }
                            }.padding(14)
                        }
                    }.background(SettingsSurface(layer: .card))
                }
            }
            HStack {
                Button("上一页") { offset = max(0, offset - 30) }.disabled(offset == 0)
                Text("第 \(offset / 30 + 1) 页").font(.caption).foregroundStyle(.secondary)
                Button("下一页") { offset += 30 }.disabled(!hasNext)
                Spacer()
                if !lastText.isEmpty { Button("复制最近一次结果") { copy(lastText) } }
            }
        }.padding(.horizontal, 24).padding(.bottom, 24)
            .task(id: offset) { await load() }
            .onReceive(NotificationCenter.default.publisher(for: .voiceTextHistoryChanged)) { _ in Task { await load() } }
            .sheet(isPresented: $confirmClear) {
                VoiceNotice(kind: .confirm("清空全部语音历史？", "清空", {
                    Task {
                        do { try await history.clear(); offset = 0; await load() }
                        catch { self.error = error.localizedDescription }
                    }
                }), text: "本机保存的识别原文和整理结果将被永久删除。") { confirmClear = false }
                .presentationBackground(VoiceCapsuleStyle.sheetBackground)
            }
    }
    private func load() async {
        do { let page = try await history.page(offset: offset, limit: 31); hasNext = page.count > 30; records = Array(page.prefix(30)); error = "" }
        catch { self.error = error.localizedDescription }
    }
    private func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}

private struct ReadingShortcutRecorder: ShortcutButtonView {
    @Binding var shortcut: ReadingShortcut
    let other: ReadingShortcut

    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        button.savedTitle = shortcut.title
        button.onCombination = { value in
            guard value.modifiers != 0 || value.code != SettingsSession.shared.settings.value.voiceKeyCode else { return false }
            guard other.code != value.code || other.modifiers != value.modifiers else { return false }
            shortcut = value
            return true
        }
        if !button.listening { button.title = shortcut.title }
    }
}

private struct ReadingSettingsView: View {
    @ObservedObject var settings: AppSettings
    @State private var showingProviderSheet = false
    @State private var inspectedProvider: ProviderChoice?

    private var current: ProviderChoice {
        options.wrappedValue.systemVoice ? .system : .cloud(options.wrappedValue.cloudProvider)
    }

    private var options: Binding<ReadingSettings> {
        Binding(get: { settings.value.reading ?? ReadingSettings() }, set: { settings.value.reading = $0 })
    }

    var body: some View {
        SettingsScroll {
            ReadingSoundSettings(options: options, showingProviderSheet: showingProviderSheet) {
                HStack(alignment: .top, spacing: 14) {
                    ProviderRow(current: current, reading: true, subtitle: current.readingModelTitle) { choice in
                        inspectedProvider = choice
                        showingProviderSheet = true
                    }
                    SettingsGroup(title: "快捷键", actionTitle: "恢复默认", action: {
                        var value = options.wrappedValue
                        value.toggle = .toggle
                        value.stop = .stop
                        options.wrappedValue = value
                    }) {
                        HStack {
                            ViewThatFits(in: .horizontal) {
                                Text("开始 / 暂停 / 继续").fixedSize()
                                Text("播放 / 暂停").fixedSize()
                            }
                            Spacer()
                            ReadingShortcutRecorder(shortcut: options.toggle, other: options.wrappedValue.stop).shortcutSize()
                        }
                        Divider()
                        HStack {
                            Text("终止朗读")
                            Spacer()
                            ReadingShortcutRecorder(shortcut: options.stop, other: options.wrappedValue.toggle).shortcutSize()
                        }
                    }
                }
            }.id(current)
        }
        .sheet(isPresented: $showingProviderSheet) {
            ProviderSheet(title: "选择语音合成服务", providers: [.system, .cloud(.doubao), .cloud(.qwen), .cloud(.tencent)],
                          current: current, inspectedProvider: $inspectedProvider,
                          busy: false, select: { choice in
                var value = options.wrappedValue
                value.systemVoice = choice == .system
                if let provider = choice.provider { value.cloudProvider = provider }
                options.wrappedValue = value
            }) { choice in
                if let provider = choice.provider {
                    CloudReadingSettings(provider: provider, options: options).id(provider)
                } else {
                    SystemReadingSettings(voiceID: options.voiceID)
                }
            }
        }
    }
}

private struct SystemReadingSettings: View {
    @Binding var voiceID: String?
    @State private var voices = SystemVoices.available()
    @State private var preview = AVSpeechSynthesizer()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                Picker("声音", selection: $voiceID) {
                    Text("自动 · 优先优质普通话").tag(String?.none)
                    ForEach(voices, id: \.identifier) { voice in
                        Text(SystemVoices.title(voice)).tag(Optional(voice.identifier))
                    }
                }
                .tint(.primary)
                Button {
                    preview.stopSpeaking(at: .immediate)
                    let utterance = AVSpeechUtterance(string: "你好，这是选区朗读的声音。今天的天气很好，我们去散步吧。")
                    utterance.voice = SystemVoices.resolve(voiceID)
                    preview.speak(utterance)
                } label: {
                    Label("试听", systemImage: "speaker.wave.2")
                }
                .buttonStyle(SettingsAction())
                .tint(.primary)
            }
        }
        .onAppear {
            if !voices.contains(where: { $0.identifier == voiceID }) { voiceID = nil }
        }
        .onDisappear { preview.stopSpeaking(at: .immediate) }
    }
}

private struct CloudReadingSettings: View {
    let provider: ASRProvider
    @Binding var options: ReadingSettings
    @State private var key = ""
    @State private var message = ""
    @State private var passed = false
    @State private var test: Task<Void, Never>?
    @State private var confirmRemoval = false
    private var account: String {
        if provider == .tencent { return TencentReading.account }
        return provider == .qwen ? QwenReading.account : DoubaoReading.account
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Group {
                LabeledContent("模型名称", value: ProviderChoice.cloud(provider).readingModelTitle)
                if provider == .tencent {
                    LabeledContent("音色 ID", value: String((options.tencentSound ?? TencentSound()).voice.id))
                    ProviderField(title: "AppID", text: Binding(get: { options.tencentAppID ?? "" }, set: { options.tencentAppID = $0 }))
                    ProviderField(title: "SecretId", text: Binding(get: { options.tencentSecretID ?? "" }, set: { options.tencentSecretID = $0 }))
                    ProviderField(title: "SecretKey", text: $key, secret: true)
                } else {
                    LabeledContent("模型 ID", value: provider == .qwen ? QwenReading.model : DoubaoReading.model)
                    if provider == .qwen {
                        LabeledContent("地域", value: "华北2（北京）")
                        ProviderField(title: "业务空间 ID", text: $options.workspaceID)
                    }
                    ProviderField(title: "API Key", text: $key, secret: true)
                }
                Divider()
                HStack {
                    Button("保存密钥") {
                        if secret.isEmpty { confirmRemoval = true }
                        else { save(secret) }
                    }
                    Spacer()
                    Button(test == nil ? "测试连接" : "连接中…") { testConnection() }
                        .help("使用已保存的密钥合成并播放“你好”，可能产生费用")
                    if passed {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.secondary)
                            .help("连接测试通过").accessibilityLabel("连接测试通过")
                    }
                }
                if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
            }
            .disabled(test != nil)
        }
        .onAppear {
            do { key = try CredentialStore.shared.read(account) }
            catch { message = error.localizedDescription }
        }
        .onDisappear { test?.cancel() }
        .onChange(of: key) { passed = false }
        .onChange(of: options.workspaceID) { passed = false }
        .onChange(of: options.tencentAppID) { passed = false }
        .onChange(of: options.tencentSecretID) { passed = false }
        .sheet(isPresented: $confirmRemoval) {
            VoiceNotice(kind: .confirm("删除已保存的密钥？", "删除密钥", { save("") }),
                        text: "删除后，需要重新填写密钥才能使用此服务。") { confirmRemoval = false }
                .presentationBackground(VoiceCapsuleStyle.sheetBackground)
        }
    }

    private var secret: String { key.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func save(_ value: String) {
        passed = false
        do {
            try CredentialStore.shared.save(value, account: account)
            message = value.isEmpty ? "已删除密钥。" : "已保存到本机。"
        } catch { message = error.localizedDescription }
    }

    private func testConnection() {
        passed = false
        message = ""
        var configuration = options
        configuration.cloudProvider = provider
        test = Task { @MainActor in
            defer { test = nil }
            do {
                guard !secret.isEmpty, try CredentialStore.shared.read(account) == secret else {
                    message = "请先填写并保存密钥，再测试连接。"
                    return
                }
                let service = try ReadingPlayback.Service.configured(configuration)
                try await ReadingPlayback().play("你好", service: service)
                passed = true
            } catch { if !Task.isCancelled { message = error.localizedDescription } }
        }
    }
}
