import SwiftUI

@MainActor
final class ReadingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init(playback: ReadingPlayback, stop: @escaping () -> Void) {
        let screen = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame ?? .zero
        let frame = NSRect(x: screen.midX - 125, y: screen.minY + 72, width: 250, height: 62)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .floating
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

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Label(playback.paused ? "已暂停" : playback.started ? "正在朗读" : "准备朗读…",
                      systemImage: "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .medium))
                ProgressView(value: playback.progress).controlSize(.small)
            }
            Button(action: playback.togglePause) {
                Image(systemName: playback.paused ? "play.fill" : "pause.fill")
                    .frame(width: 30, height: 30).background(Color.indigo, in: Circle()).foregroundStyle(.white)
            }.help(playback.paused ? "继续" : "暂停")
            Button(action: stop) {
                Image(systemName: "stop.fill").frame(width: 28, height: 28).background(.quaternary, in: Circle())
            }.help("终止朗读")
        }
        .buttonStyle(.plain).padding(.horizontal, 16).frame(width: 250, height: 62)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16)).tint(.indigo)
    }
}
