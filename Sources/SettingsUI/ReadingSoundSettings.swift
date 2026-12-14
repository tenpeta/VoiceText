import SwiftUI

struct ReadingSoundSettings: View {
    @Binding var options: ReadingSettings
    let showingProviderSheet: Bool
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
        Section("声音设置") {
            HStack {
                if isTencent {
                    Picker("音色", selection: tencent.voiceID) {
                        ForEach(TencentVoice.all) { voice in
                            Text("\(voice.name) · \(voice.detail)").tag(voice.id)
                        }
                    }
                } else {
                    Picker("音色", selection: Binding(get: { sound.voice.id }, set: { sound.voiceID = $0 })) {
                        ForEach(QwenVoice.Group.allCases, id: \.self) { group in
                            Section(group.rawValue) {
                                ForEach(QwenVoice.all.filter { $0.group == group }) { voice in
                                    Text("\(voice.name) · \(voice.detail)").tag(voice.id)
                                }
                            }
                        }
                    }
                }
                Button(action: togglePreview) {
                    Label(preview == nil ? "试听" : "停止", systemImage: preview == nil ? "play.fill" : "stop.fill")
                }
                .disabled(preview == nil && sampleText.isEmpty)
                .help("用当前设置调用当前服务商，按实际用量计费")
            }
            if isTencent { tencentControls } else { qwenControls }
            Picker("试听文本", selection: $sample) {
                ForEach(Sample.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            if sample == .custom {
                TextField("输入想听的一句话", text: Binding(get: { customText }, set: { customText = String($0.prefix(60)) }),
                          axis: .vertical).lineLimit(2...3)
            } else {
                Text(sampleText).foregroundStyle(.secondary).font(.callout)
            }
            if !errorMessage.isEmpty { Text(errorMessage).foregroundStyle(.red).font(.caption) }
            Button("恢复默认声音设置") {
                if isTencent { tencent.wrappedValue = TencentSound() }
                else { sound = QwenSound() }
            }
        }
        .onChange(of: options.tencentSound) { cancelPreview() }
        .onChange(of: sound) { cancelPreview() }
        .onChange(of: sampleText) { cancelPreview() }
        .onChange(of: showingProviderSheet) { cancelPreview() }
        .onDisappear { cancelPreview() }
    }

    @ViewBuilder private var tencentControls: some View {
        slider("语速", value: tencent.speed, range: -2...6, step: 0.05, format: "%.2f")
        slider("音量", value: tencent.volume, range: -10...10, step: 1, format: "%.0f")
        Picker("断句", selection: tencent.segmentRate) {
            Text("自动（默认）").tag(0)
            Text("减少断句").tag(1)
            Text("优先按标点断句").tag(2)
        }
        if tencent.wrappedValue.voice.supportsLatex {
            Toggle("朗读 LaTeX 公式", isOn: tencent.latex)
                .help("支持中文文本中的 $...$ 或 $$...$$，开启后可能增加延迟")
        }
    }

    @ViewBuilder private var qwenControls: some View {
        if sound.voice.group == .multilingual {
            Picker("方言", selection: binding(\.dialect)) {
                ForEach(QwenSound.Dialect.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        }
        slider("语速", value: binding(\.rate), range: 0.5...2, step: 0.05, format: "%.2f×")
        slider("音调", value: binding(\.pitch), range: 0.5...2, step: 0.05, format: "%.2f")
        slider("音量", value: Binding(get: { Double(sound.volume) }, set: { sound.volume = Int($0.rounded()) }),
               range: 0...100, step: 1, format: "%.0f")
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

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, format: String) -> some View {
        LabeledContent(title) {
            Slider(value: value, in: range, step: step).frame(maxWidth: 230)
            Text(String(format: format, value.wrappedValue)).monospacedDigit().frame(width: 54, alignment: .trailing)
        }
    }

    private func cancelPreview() {
        preview?.cancel()
        preview = nil
        errorMessage = ""
    }

    private func togglePreview() {
        if preview != nil { cancelPreview(); return }
        let text = sampleText
        let configuration = options
        errorMessage = ""
        preview = Task { @MainActor in
            defer { if !Task.isCancelled { preview = nil } }
            do {
                try Task.checkCancellation()
                let service = try ReadingPlayback.Service.configured(configuration)
                try await ReadingPlayback().play(text, service: service)
            } catch {
                if !Task.isCancelled { errorMessage = error.localizedDescription }
            }
        }
    }
}
