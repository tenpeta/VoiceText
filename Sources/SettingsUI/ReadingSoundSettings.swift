import SwiftUI

struct ReadingSoundSettings<Controls: View>: View {
    @Binding var options: ReadingSettings
    let showingProviderSheet: Bool
    @ViewBuilder let controls: () -> Controls
    @State private var player = ReadingPlayback()
    @State private var sample = Sample.chinese
    @State private var customText = ""
    @State private var preview: Task<Void, Never>?
    @State private var errorMessage = ""

    private enum Sample: String, CaseIterable {
        case chinese = "中文"
        case mixed = "中英混读"
        case custom = "自定义"
    }

    private var sampleText: String {
        switch sample {
        case .chinese: return "雨刚停，楼下那家面包店就开门了。你想吃刚出炉的牛角包，还是上次那种红豆面包？"
        case .mixed: return "周六下午我约了 Lily 去看电影。她刚发来一条消息，说 See you at three！"
        case .custom: return customText.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private var sound: QwenSound {
        get { options.qwenSound ?? QwenSound() }
        nonmutating set { options.qwenSound = newValue }
    }

    private var isTencent: Bool { options.cloudProvider == .tencent }
    private var tencent: Binding<TencentSound> {
        Binding(get: { options.tencentSound ?? TencentSound() }, set: { options.tencentSound = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(spacing: 0) {
                SoundBanner {
                    PreviewControls(playback: player, active: preview != nil, start: togglePreview, stop: cancelPreview)
                        .disabled(sampleText.isEmpty)
                }
                HStack {
                    SettingsSegments(title: "试听文本", selection: $sample, items: Sample.allCases.map { ($0.rawValue, $0) })
                    Spacer()
                    Button(action: togglePreview) {
                        HStack(spacing: 6) {
                            Image(systemName: preview == nil ? "speaker.wave.2" : "stop.fill").frame(width: 16)
                            Text(preview == nil ? "试听" : "停止")
                        }.frame(width: 54)
                    }
                    .disabled(preview == nil && sampleText.isEmpty)
                    .help(options.systemVoice ? "使用系统声音试听" : "用当前设置调用当前服务商，按实际用量计费")
                }.padding(.horizontal, 14).padding(.top, 11)
                Group {
                    if sample == .custom {
                        TextField("输入想听的一句话", text: Binding(get: { customText }, set: { customText = String($0.prefix(60)) }),
                                  axis: .vertical).lineLimit(2...3)
                    } else {
                        Text(sampleText).font(.system(size: 13)).foregroundStyle(.primary.opacity(0.8))
                            .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 15).padding(.top, 12).padding(.bottom, 16)
                if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(.red).font(.caption) }
            }.background(SettingsSurface(layer: .card)).clipShape(RoundedRectangle(cornerRadius: 15))
            controls()
            if !options.systemVoice && (isTencent || options.cloudProvider == .qwen) {
                SettingsGroup(title: "声音") {
                    if isTencent {
                        Picker("音色", selection: tencent.voiceID) {
                            ForEach(TencentVoice.all) { voice in
                                Text("\(voice.name) · \(voice.detail)").tag(voice.id)
                            }
                        }
                    } else {
                        LabeledContent("音色") {
                            Menu {
                                Picker("音色", selection: Binding(get: { sound.voice.id }, set: { sound.voiceID = $0 })) {
                                    qwenVoiceItems
                                }
                                .pickerStyle(.inline)
                            } label: {
                                Text("\(sound.voice.name) · \(sound.voice.group.rawValue)")
                            }
                            .fixedSize()
                        }
                    }
                    if isTencent { tencentControls } else { qwenControls }
                    Divider()
                    Button("恢复默认声音设置") {
                        if isTencent { tencent.wrappedValue = TencentSound() }
                        else { sound = QwenSound() }
                    }
                }.tint(.primary)
            }
        }
        .onChange(of: options.tencentSound) { cancelPreview() }
        .onChange(of: sound) { cancelPreview() }
        .onChange(of: sampleText) { cancelPreview() }
        .onChange(of: showingProviderSheet) { cancelPreview() }
        .onDisappear { cancelPreview() }
    }

    private var qwenVoiceItems: some View {
        ForEach(QwenVoice.Group.allCases, id: \.self) { group in
            Section(group.rawValue) {
                ForEach(QwenVoice.all.filter { $0.group == group }) { voice in
                    Text("\(voice.name) · \(voice.detail)").tag(voice.id)
                }
            }
        }
    }

    @ViewBuilder private var tencentControls: some View {
        slider("语速", value: tencent.speed, range: -2...6, step: 0.05, format: "%.2f")
        slider("音量", value: tencent.volume, range: -10...10, step: 1, format: "%.0f")
        Divider()
        Picker("断句", selection: tencent.segmentRate) {
            Text("自动（默认）").tag(0)
            Text("减少断句").tag(1)
            Text("优先按标点断句").tag(2)
        }
        if tencent.wrappedValue.voice.supportsLatex {
            Divider()
            Toggle("朗读 LaTeX 公式", isOn: tencent.latex)
                .help("支持中文文本中的 $...$ 或 $$...$$，开启后可能增加延迟")
        }
    }

    @ViewBuilder private var qwenControls: some View {
        Divider()
        Picker("方言", selection: binding(\.dialect)) {
            ForEach(QwenSound.Dialect.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        slider("语速", value: binding(\.rate), range: 0.5...2, step: 0.05, format: "%.2f×")
        slider("音调", value: binding(\.pitch), range: 0.5...2, step: 0.05, format: "%.2f")
        slider("音量", value: Binding(get: { Double(sound.volume) }, set: { sound.volume = Int($0.rounded()) }),
               range: 0...100, step: 1, format: "%.0f")
        Divider()
        Picker("朗读风格", selection: binding(\.style)) {
            ForEach(QwenSound.Style.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        if sound.style == .custom {
            TextField("自定义指令", text: binding(\.customInstruction),
                      prompt: Text("像和老朋友聊天一样，语气轻松一些"), axis: .vertical).lineLimit(2...4)
        }
    }

    private func binding<T>(_ path: WritableKeyPath<QwenSound, T>) -> Binding<T> {
        Binding(get: { sound[keyPath: path] }, set: { sound[keyPath: path] = $0 })
    }

    @ViewBuilder private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, format: String) -> some View {
        Divider()
        LabeledContent(title) {
            Slider(value: value, in: range, step: step).controlSize(.small).tint(.indigo).frame(maxWidth: 200)
            Text(String(format: format, value.wrappedValue)).monospacedDigit().frame(width: 54, alignment: .trailing)
        }
    }

    private func cancelPreview() {
        guard let task = preview else { errorMessage = ""; return }
        task.cancel()
        player.stop()
        player = ReadingPlayback()
        preview = nil
        errorMessage = ""
    }

    private func togglePreview() {
        if preview != nil { cancelPreview(); return }
        let text = sampleText
        let configuration = options
        let playback = player
        errorMessage = ""
        preview = Task { @MainActor in
            defer { if !Task.isCancelled { preview = nil; player = ReadingPlayback() } }
            do {
                try Task.checkCancellation()
                if configuration.systemVoice {
                    try await playback.playSystem(text, voiceID: configuration.voiceID)
                } else {
                    let service = try ReadingPlayback.Service.configured(configuration)
                    try await playback.play(text, service: service)
                }
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }
}

private struct PreviewControls: View {
    @ObservedObject var playback: ReadingPlayback
    let active: Bool
    let start: () -> Void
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
                control(playing ? "pause.fill" : "play.fill", playing ? "暂停" : (active ? "继续" : "试听"),
                        primary: true, action: active ? playback.togglePause : start)
                    .disabled(active && !playback.started)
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
