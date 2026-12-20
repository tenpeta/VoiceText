import SwiftUI

@MainActor
final class ReadingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(playback: ReadingPlayback, stop: @escaping () -> Void) {
        let screen = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let size = ReadingControls.size
        let frame = NSRect(x: screen.midX - size.width / 2, y: screen.minY + 24, width: size.width, height: size.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
        hasShadow = true
        isOpaque = false
        backgroundColor = .clear
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = NSHostingView(rootView: ReadingControls(playback: playback, stop: stop))
    }
}

private struct ReadingControls: View {
    @ObservedObject var playback: ReadingPlayback
    let stop: () -> Void

    static let size = CGSize(width: 282, height: 54)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var playing: Bool { playback.started && !playback.paused }
    private var status: String { playback.paused ? "已暂停" : playback.started ? "正在朗读" : "准备朗读…" }
    private var progress: Double { min(1, max(0, playback.progress)) }

    var body: some View {
        HStack(spacing: 12) {
            waveform
            VStack(spacing: 5) {
                HStack {
                    Text(status).font(.system(size: 13, weight: .medium))
                    Spacer()
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(VoiceCapsuleStyle.ink.opacity(0.72))
                }
                GeometryReader { proxy in
                    Capsule().fill(VoiceCapsuleStyle.ink.opacity(0.2))
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(LinearGradient(colors: VoiceCapsuleStyle.colors.map { Color(nsColor: $0) },
                                                     startPoint: .leading, endPoint: .trailing))
                                .frame(width: proxy.size.width * progress)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: progress)
                        }
                }.frame(height: 3)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 6) {
                control(playback.paused ? "play.fill" : "pause.fill", playback.paused ? "继续" : "暂停",
                        primary: true, action: playback.togglePause)
                control("stop.fill", "终止朗读", primary: false, action: stop)
            }
        }
        .foregroundStyle(VoiceCapsuleStyle.ink)
        .padding(.leading, 18).padding(.trailing, 11)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Color(nsColor: VoiceCapsuleStyle.background), in: Capsule())
        .overlay(Capsule().strokeBorder(Color(nsColor: VoiceCapsuleStyle.border), lineWidth: 0.5))
    }

    private var waveform: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !playing || reduceMotion)) { time in
            let phase = reduceMotion ? 0 : time.date.timeIntervalSinceReferenceDate * 6
            HStack(spacing: 3) {
                ForEach(VoiceCapsuleStyle.colors.indices, id: \.self) { index in
                    Capsule()
                        .fill(Color(nsColor: VoiceCapsuleStyle.colors[index]))
                        .frame(width: 3, height: VoiceCapsuleStyle.barHeight(
                            index: index, phase: phase, amplitude: playing ? 0.82 : 0))
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: playing)
        }
        .frame(width: 27, height: 26)
        .accessibilityHidden(true)
    }

    private func control(_ icon: String, _ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: primary ? 13 : 11, weight: .semibold))
                .foregroundStyle(primary ? Color(nsColor: VoiceCapsuleStyle.background) : VoiceCapsuleStyle.ink)
                .frame(width: 32, height: 32)
                .background(VoiceCapsuleStyle.ink.opacity(primary ? 0.95 : 0.14), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .help(title)
    }
}
