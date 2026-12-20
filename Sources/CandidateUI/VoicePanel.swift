import SwiftUI

@MainActor
class NoticePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    func present(_ kind: VoiceNotice.Kind, text: String, offset: CGFloat = 0) {
        let notice = VoiceNotice(kind: kind, text: text) { [weak self] in
            self?.orderOut(nil)
            self?.contentView = nil
        }
        // Only borderless panels need their own outline. Settings sheets use the system corners.
        let shape = RoundedRectangle(cornerRadius: 24)
        let view = NSHostingView(rootView: notice
            .background(Color(nsColor: VoiceCapsuleStyle.background), in: shape)
            .overlay(shape.strokeBorder(Color(nsColor: VoiceCapsuleStyle.border), lineWidth: 0.5)))
        ignoresMouseEvents = false
        contentView = view
        position(size: view.fittingSize, offset: offset)
        orderFrontRegardless()
    }

    func position(size: NSSize, offset: CGFloat = 0) {
        let point = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main)?.visibleFrame ?? .zero
        setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 24 + offset,
                        width: size.width, height: size.height), display: true)
    }
}

@MainActor
final class VoicePanel: NoticePanel {
    private weak var voice: VoiceCoordinator?
    private let capsule = RecordingCapsule()
    private var animation: Task<Void, Never>?

    init(voice: VoiceCoordinator) {
        self.voice = voice
        super.init()
    }

    func refreshStatus() {
        guard let voice else { return }
        if voice.phase == .recording {
            capsule.update(text: voice.previewText, seconds: voice.seconds)
            if animation == nil || capsule.closing {
                animation?.cancel()
                ignoresMouseEvents = true
                contentView = capsule
                position(size: NSSize(width: 406, height: 54))
                capsule.begin()
                orderFrontRegardless()
                animation = Task { [weak self] in
                    while !Task.isCancelled {
                        self?.advanceRecording()
                        try? await Task.sleep(for: .milliseconds(16))
                    }
                }
            }
            return
        }
        let showResult = voice.phase == .idle && voice.needsCopy
        if showResult || (voice.phase == .idle && voice.hasError) {
            stopRecordingView()
            if showResult {
                present(.result, text: voice.lastText)
            } else {
                present(voice.microphoneDenied ? .microphone : .error, text: voice.status)
            }
        } else if animation == nil {
            orderOut(nil)
        } else {
            capsule.closing = true
        }
    }

    private func advanceRecording() {
        if !capsule.advance(level: voice?.recordingLevel ?? 0) {
            stopRecordingView()
        }
    }

    private func stopRecordingView() {
        animation?.cancel()
        animation = nil
        orderOut(nil)
        contentView = nil
        capsule.update(text: "", seconds: 0)
    }

}

enum VoiceCapsuleStyle {
    private static func adaptive(light: Int, dark: Int, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let rgb = isDark ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        }
    }

    static let background = adaptive(light: 0xFCFBFF, dark: 0x12131B, lightAlpha: 0.97, darkAlpha: 0.95)
    static let foreground = adaptive(light: 0x191923, dark: 0xFFFFFF)
    static let ink = Color(nsColor: foreground)
    static let sheetBackground = Color(nsColor: background.withAlphaComponent(1))
    static let border = adaptive(light: 0x8171BC, dark: 0xFFFFFF, lightAlpha: 0.16, darkAlpha: 0.22)
    static let colors = [
        adaptive(light: 0x6054D6, dark: 0xA39AFF),
        adaptive(light: 0x7946D8, dark: 0xB38BFF),
        adaptive(light: 0x9B3DCC, dark: 0xCE88FF),
        adaptive(light: 0xB63799, dark: 0xEC8DDF),
        adaptive(light: 0xCD396E, dark: 0xFFA7C5)
    ]

    static func barHeight(index: Int, phase: Double, amplitude: Double) -> CGFloat {
        let wave = sin(phase + Double(index) * (.pi + 0.28))
        return 3 + amplitude * (22 - Double(abs(index - 2)) * 2.5) * (0.8 + 0.2 * wave)
    }
}

private final class RecordingCapsule: NSView {
    private var meter = VoiceMeter()
    private var phase = 0.0
    private var lastFrame = 0.0
    private var expansion = 0.0
    private var opacity = 1.0
    private var transcript = NSAttributedString()
    private var clock = NSAttributedString()
    var closing = false

    func begin() {
        closing = false
        lastFrame = CACurrentMediaTime()
        meter = VoiceMeter()
        phase = 0
        expansion = 0
        opacity = 1
        needsDisplay = true
    }

    func update(text: String, seconds: Int) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingHead
        transcript = NSAttributedString(string: text.trimmingCharacters(in: .whitespacesAndNewlines).suffix(100).split(whereSeparator: \.isNewline).joined(separator: " "),
            attributes: [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: VoiceCapsuleStyle.foreground, .paragraphStyle: style])
        clock = NSAttributedString(string: String(format: "%02d:%02d", seconds / 60, seconds % 60),
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
                         .foregroundColor: VoiceCapsuleStyle.foreground.withAlphaComponent(0.72)])
        needsDisplay = true
    }

    func advance(level: Double) -> Bool {
        let now = CACurrentMediaTime()
        let dt = now - lastFrame
        lastFrame = now
        meter.advance(level: level, seconds: dt)
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if !reduced { phase += dt * 6 * (0.8 + 0.45 * meter.amplitude) }
        let target = closing || transcript.length == 0 ? 0.0 : 1.0
        expansion = reduced ? target : expansion + (target - expansion) * (1 - exp(-dt / (closing ? 0.065 : 0.14)))
        if closing { opacity = max(0, opacity - dt / 0.21) }
        needsDisplay = true
        return opacity > 0
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.clear(bounds)
        context.setAlpha(opacity)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        defer { context.endTransparencyLayer() }
        let w = 116 + expansion * 290
        let h = 46 + expansion * 8
        let rect = NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
        let shape = NSBezierPath(roundedRect: rect, xRadius: h / 2, yRadius: h / 2)
        VoiceCapsuleStyle.background.setFill()
        shape.fill()
        VoiceCapsuleStyle.border.setStroke()
        shape.lineWidth = 0.5
        shape.stroke()
        for (j, color) in VoiceCapsuleStyle.colors.enumerated() {
            let height = VoiceCapsuleStyle.barHeight(index: j, phase: phase, amplitude: meter.amplitude)
            let bar = NSRect(x: rect.minX + 18 + CGFloat(j * 6), y: rect.midY - height / 2,
                             width: 3, height: height)
            color.setFill()
            NSBezierPath(roundedRect: bar, xRadius: 1.5, yRadius: 1.5).fill()
        }
        clock.draw(at: NSPoint(x: rect.maxX - 18 - clock.size().width, y: rect.midY - clock.size().height / 2))
        if w > 154 {
            context.setAlpha(min(1, (w - 154) / 160))
            transcript.draw(in: NSRect(x: rect.minX + 57, y: rect.midY - 11, width: w - 130, height: 22))
        }
    }
}

struct VoiceNotice: View {
    enum Kind {
        case result, error, microphone, accessibility
        case confirm(String, String, () -> Void)

        var header: (title: String, icon: String) {
            switch self {
            case .result: return ("听写结果", "text.alignleft")
            case .error: return ("VoiceText", "exclamationmark.triangle.fill")
            case .microphone: return ("需要麦克风权限", "mic.slash.fill")
            case .accessibility: return ("需要辅助功能权限", "accessibility")
            case .confirm(let title, _, _): return (title, "trash.fill")
            }
        }
    }

    let kind: Kind
    let text: String
    let close: () -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: kind.header.icon)
                    .foregroundStyle(LinearGradient(colors: VoiceCapsuleStyle.colors.map { Color(nsColor: $0) },
                                                    startPoint: .leading, endPoint: .trailing))
                    .accessibilityHidden(true)
                Text(kind.header.title).accessibilityAddTraits(.isHeader)
            }
            .font(.system(size: 15, weight: .semibold))
            ViewThatFits(in: .vertical) {
                message.fixedSize(horizontal: false, vertical: true)
                ScrollView { message.fixedSize(horizontal: false, vertical: true).padding(.vertical, 12) }
                    .mask(LinearGradient(stops: [
                        .init(color: .clear, location: 0), .init(color: .black, location: 0.05),
                        .init(color: .black, location: 0.95), .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom))
            }
            .frame(maxHeight: 216)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Spacer()
                actions
            }
            .buttonStyle(NoticeButton())
        }
        .padding(20)
        .frame(width: 406)
        .foregroundStyle(VoiceCapsuleStyle.ink)
    }

    private var message: some View {
        Text(text).font(.system(size: 14)).lineSpacing(4)
            .foregroundStyle(VoiceCapsuleStyle.ink.opacity(0.88))
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var actions: some View {
        switch kind {
        case .result:
            Button("关闭", action: close)
            Button {
                NSPasteboard.general.clearContents()
                copied = NSPasteboard.general.setString(text, forType: .string)
            } label: {
                Label(copied ? "已复制" : "复制全文", systemImage: copied ? "checkmark" : "doc.on.doc")
            }.buttonStyle(NoticeButton(primary: true))
        case .error:
            Button("知道了", action: close).buttonStyle(NoticeButton(primary: true))
        case .microphone, .accessibility:
            Button("关闭", action: close)
            Button("打开系统设置") {
                let pane: String
                if case .microphone = kind { pane = "Microphone" } else { pane = "Accessibility" }
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)"),
                   NSWorkspace.shared.open(url) { close() }
            }.buttonStyle(NoticeButton(primary: true))
        case .confirm(_, let title, let confirm):
            Button("取消", role: .cancel, action: close).keyboardShortcut(.cancelAction)
            Button(title, role: .destructive) { close(); confirm() }
        }
    }

    private struct NoticeButton: ButtonStyle {
        var primary = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(configuration.role == .destructive ? Color.white : (primary ? Color(nsColor: VoiceCapsuleStyle.background) : VoiceCapsuleStyle.ink))
                .padding(.horizontal, 16).frame(height: 32)
                .background(configuration.role == .destructive ? Color(red: 0.78, green: 0.12, blue: 0.2) : VoiceCapsuleStyle.ink.opacity(primary ? 0.95 : 0.12), in: Capsule())
                .contentShape(Capsule())
                .opacity(configuration.isPressed ? 0.7 : 1)
        }
    }
}
