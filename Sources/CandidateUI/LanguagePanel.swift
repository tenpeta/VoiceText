import AppKit
import QuartzCore

@MainActor
final class LanguagePanel: NSPanel {
    private let bubble = NSView(frame: NSRect(x: 5, y: 5, width: 32, height: 24))
    private let label = NSTextField(labelWithString: "")
    private var dismissal: Task<Void, Never>?
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: bubble.frame.insetBy(dx: -5, dy: -5).size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        // Leave transparent space around the badge for its soft shadow.
        contentView?.wantsLayer = true
        contentView?.addSubview(bubble)
        bubble.wantsLayer = true
        bubble.layer?.cornerRadius = 9
        bubble.layer?.cornerCurve = .continuous
        bubble.layer?.borderWidth = 0.5
        bubble.layer?.borderColor = NSColor(srgbRed: 212/255, green: 212/255, blue: 212/255, alpha: 0.30).cgColor
        bubble.layer?.shadowColor = NSColor.black.cgColor
        bubble.layer?.shadowOpacity = 0.27
        bubble.layer?.shadowRadius = 2
        bubble.layer?.shadowOffset = CGSize(width: 0, height: -1)
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textColor = .white
        label.alignment = .center
        bubble.addSubview(label)
    }

    func show(ascii: Bool, caret: NSRect, clientLevel: Int) {
        let valid = caret.height > 0 && caret.maxY.isFinite && caret.minY.isFinite && caret.minX.isFinite
        let screen = valid ? NSScreen.screens.first { $0.frame.contains(caret.origin) } : nil
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        cancelDismissal()
        let size = frame.size
        var x = visible.midX - size.width / 2
        var y = visible.minY + 80
        if screen != nil {
            x = caret.minX - size.width / 2
            y = caret.minY - size.height
            if y < visible.minY { y = caret.maxY }
        }
        setFrameOrigin(NSPoint(x: min(max(x, visible.minX), visible.maxX - size.width).rounded(),
                               y: min(max(y, visible.minY), visible.maxY - size.height).rounded()))
        level = NSWindow.Level(rawValue: clientLevel + 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        label.stringValue = ascii ? "A" : "中"
        let height = label.intrinsicContentSize.height
        label.frame = NSRect(x: 0, y: ((bubble.bounds.height - height) / 2).rounded(), width: bubble.bounds.width, height: height)
        bubble.layer?.backgroundColor = (ascii ? NSColor.darkGray : NSColor.systemBlue).withAlphaComponent(0.94).cgColor
        CATransaction.commit()
        if !isVisible { orderFrontRegardless() }
        dismissal = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(800))
                if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    fade.fromValue = 1
                    fade.toValue = 0
                    fade.duration = 0.15
                    fade.fillMode = .forwards
                    fade.isRemovedOnCompletion = false
                    self?.contentView?.layer?.add(fade, forKey: "fade")
                    try await Task.sleep(for: .milliseconds(150))
                }
                self?.hide()
            } catch { return }
        }
    }

    func hide() {
        guard dismissal != nil else { return }
        cancelDismissal()
        orderOut(nil)
    }

    private func cancelDismissal() {
        dismissal?.cancel()
        dismissal = nil
        contentView?.layer?.removeAnimation(forKey: "fade")
    }
}
