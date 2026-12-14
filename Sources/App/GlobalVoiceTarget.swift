import AppKit
import Carbon

@MainActor
final class GlobalVoiceTarget {
    private let app: NSRunningApplication
    private let field: AXUIElement?
    private let window: AXUIElement?
    private var interrupted = false

    func interruptWindowFallback() { interrupted = true }

    init?() {
        guard !IsSecureEventInputEnabled(), AXIsProcessTrusted(), let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != InputInstaller.identifier,
              app.bundleIdentifier != InputInstaller.settingsIdentifier else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.5)
        func focused(_ attribute: String) -> AXUIElement? {
            var value: CFTypeRef?
            guard AXUIElementCopyAttributeValue(root, attribute as CFString, &value) == .success,
                  let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
            return (value as! AXUIElement)
        }
        self.app = app
        field = focused(kAXFocusedUIElementAttribute)
        window = focused(kAXFocusedWindowAttribute)
        if let field {
            var subrole: CFTypeRef?
            AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &subrole)
            guard subrole as? String != kAXSecureTextFieldSubrole else { return nil }
        }
    }

    private func stillFocused() -> Bool {
        guard !app.isTerminated, let current = GlobalVoiceTarget(),
              current.app.processIdentifier == app.processIdentifier else { return false }
        if let field {
            guard let other = current.field else { return false }
            return CFEqual(field, other)
        }
        // Some apps expose only a window. Never paste after the user interacted elsewhere.
        guard !interrupted, current.field == nil, let window, let other = current.window else { return false }
        return CFEqual(window, other)
    }

    func insert(_ text: String) async -> Bool {
        guard !text.isEmpty, stillFocused(), !Task.isCancelled else { return false }
        if let field {
            let attribute = kAXSelectedTextAttribute as CFString
            var writable = DarwinBoolean(false)
            if AXUIElementIsAttributeSettable(field, attribute, &writable) == .success, writable.boolValue {
                // A timeout may mean the edit already happened. Never paste a second time.
                return AXUIElementSetAttributeValue(field, attribute, text as CFString) == .success
            }
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(field, kAXRoleAttribute as CFString, &role)
            guard let role = role as? String, [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role) else { return false }
        }
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        return await SelectionCopy.paste(text, into: .general, stillFocused: stillFocused) {
            down.postToPid(app.processIdentifier)
            up.postToPid(app.processIdentifier)
        }
    }
}
