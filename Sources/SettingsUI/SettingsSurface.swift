import SwiftUI
import AppKit

private struct MaterialBackdrop: NSViewRepresentable {
    var strength: Double
    var radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = radius == 0 ? .headerView : .contentBackground
        view.blendingMode = radius == 0 ? .behindWindow : .withinWindow
        view.state = .active
        if radius > 0 {
            let size = NSSize(width: radius * 2 + 2, height: radius * 2 + 2)
            let mask = NSImage(size: size, flipped: false) { rect in
                NSColor.black.setFill()
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                return true
            }
            mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
            mask.resizingMode = .stretch
            view.maskImage = mask
        }
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.alphaValue = strength / 100
        view.isHidden = strength == 0
    }
}

struct SettingsSurface: View {
    enum Layer { case window, sidebar, card }
    let layer: Layer
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let dark = scheme == .dark
        let color: Color = switch layer {
        case .window: dark ? Color(red: 0.17, green: 0.18, blue: 0.21) : Color(red: 0.78, green: 0.83, blue: 0.91)
        case .sidebar: dark ? Color(white: 0.075) : Color(red: 0.985, green: 0.99, blue: 1)
        case .card: dark ? Color(red: 0.095, green: 0.10, blue: 0.125) : .white
        }
        let opacity: Double = switch layer {
        case .window: dark ? 0.50 : 0.40
        case .sidebar: dark ? 0.60 : 0.70
        case .card: dark ? 0.45 : 0.55
        }
        let radius: CGFloat = layer == .window ? 0 : (layer == .sidebar ? 21 : 15)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            if !reduceTransparency {
                MaterialBackdrop(strength: layer == .window ? 100 : 40, radius: radius)
            }
            shape.fill(color.opacity(reduceTransparency ? 1 : opacity))
                .shadow(color: .black.opacity(layer == .window ? 0 : 0.09), radius: 5, y: 2)
            if layer != .window {
                shape.strokeBorder(dark ? Color.white.opacity(0.17) : Color.black.opacity(0.13), lineWidth: 0.8)
            }
        }
        .allowsHitTesting(false)
    }
}
