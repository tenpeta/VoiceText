import AppKit
import AVFoundation

enum VoicePhase: String, Codable { case idle, connecting, recording, recognizing, cleaning }

actor VoiceAudioSink {
    private let settings: SettingsValue
    private let configuration: ServiceConfiguration
    private let key: String
    private let hotwords: [String]
    private var doubao: DoubaoSession?
    private var tencent: TencentSession?
    private var qwen: QwenSession?
    private var xunfei: XunfeiSession?
    private var realtimePCM: RealtimePCMSession?
    private var samples = 0

    init(settings: SettingsValue, configuration: ServiceConfiguration, key: String) {
        self.settings = settings; self.configuration = configuration; self.key = key
        hotwords = SpeechHotwords(settings.speechHotwords ?? "", provider: settings.provider).words
    }

    func start(testingConnection: Bool = false, preview callback: SpeechPreview? = nil) async throws {
        let preview = settings.previewEnabled ? callback : nil
        switch settings.provider {
        case .doubao:
            let session = DoubaoSession(configuration: configuration, key: key)
            doubao = session
            try await session.start(polish: settings.doubaoPolish ?? false, hotwords: hotwords, preview: preview)
        case .qwen:
            let session = try QwenSession(configuration: configuration, key: key)
            qwen = session
            try await session.start(polish: settings.qwenPolish ?? false, options: settings.polishOptions,
                                    hotwords: hotwords, preview: preview)
        case .tencent:
            let session = try TencentSession(configuration: configuration, appID: settings.tencentAppID ?? "",
                                             secretID: settings.tencentSecretID ?? "", secretKey: key, hotwords: hotwords)
            tencent = session; try await session.start(preview: preview)
        case .xunfei:
            let credentials = try JSONDecoder().decode(XunfeiCredentials.self, from: Data(key.utf8))
            let session = try XunfeiSession(configuration: configuration, appID: settings.xunfeiAppID ?? "",
                                            credentials: credentials, hotwords: hotwords)
            xunfei = session
            try await session.start(testingConnection: testingConnection, preview: preview)
        case .baidu, .soniox:
            let service: RealtimePCMSession.Service = settings.provider == .baidu ? .baidu : .soniox
            let session = try RealtimePCMSession(service: service, configuration: configuration, key: key)
            realtimePCM = session
            try await session.start(hotwords: hotwords, testingConnection: testingConnection, preview: preview)
        }
    }
    func append(_ pcm: Data) async throws -> Bool {
        samples += pcm.count / 2
        if let xunfei { return try await xunfei.append(pcm) }
        if let doubao { try await doubao.append(pcm) }
        else if let tencent { try await tencent.append(pcm) }
        else if let realtimePCM { try await realtimePCM.append(pcm) }
        else { try await qwen?.append(pcm) }
        return true
    }
    func finish() async throws -> ASRResult {
        let interval = Performance.voice.beginInterval("FinalASR")
        defer { Performance.voice.endInterval("FinalASR", interval) }
        guard samples >= 4800 else { throw VoiceTextError.noSpeech }
        if let doubao { return try await doubao.finish() }
        if let tencent { return try await tencent.finish() }
        if let qwen { return try await qwen.finish() }
        if let xunfei { return try await xunfei.finish() }
        if let realtimePCM { return try await realtimePCM.finish() }
        throw CancellationError()
    }
    func cancel() async {
        await doubao?.cancel(); doubao = nil
        await tencent?.cancel(); tencent = nil
        await qwen?.cancel(); qwen = nil
        await xunfei?.cancel(); xunfei = nil
        await realtimePCM?.cancel(); realtimePCM = nil
    }
}

@MainActor
final class VoiceCoordinator: ObservableObject {
    @Published private(set) var phase: VoicePhase = .idle
    @Published private(set) var status = ""
    private(set) var showsStatusInSettings = true
    @Published private(set) var seconds = 0
    @Published private(set) var lastText = ""
    private(set) var needsCopy = false
    private(set) var hasError = false
    private(set) var microphoneDenied = false
    private(set) var previewText = ""
    private(set) var recordingLevel = 0.0
    var previewChanged: (() -> Void)?
    var didChange: (() -> Void)?
    var insertText: ((String) async -> Bool)?
    private let settings: AppSettings
    let history: HistoryStore
    private var capture: AudioCapture?
    private var task: Task<Void, Never>?
    private var pump: Task<ASRResult, Error>?
    private var clock: Task<Void, Never>?
    private var sink: VoiceAudioSink?
    private var generation: UUID?
    private var cancelling = false

    init(settings: AppSettings, history: HistoryStore) { self.settings = settings; self.history = history }
    var busy: Bool { phase != .idle }
    private var savingTestResult = false
    var canCancel: Bool { busy && !cancelling && !savingTestResult }

    func toggle(testRecording: Bool = false) {
        if phase == .recording { stop() }
        else if !busy { start(testRecording: testRecording) }
    }
    private var requestingMicrophone = false

    func requestMicrophone() {
        guard !requestingMicrophone else { return }
        requestingMicrophone = true
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            requestingMicrophone = false
            if !busy {
                hasError = false
                update(.idle, "", showInSettings: false)
            } else { didChange?() }
        }
    }

    func start(testRecording: Bool = false) {
        guard settings.value.voiceEnabled, !busy else { return }
        needsCopy = false; hasError = false; microphoneDenied = false
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            requestMicrophone()
            return
        case .restricted:
            hasError = true
            update(.idle, "麦克风受系统限制，暂时无法录音。")
            return
        default:
            hasError = true
            microphoneDenied = true
            update(.idle, "请在系统设置 → 隐私与安全性 → 麦克风中允许 VoiceText。")
            return
        }
        let configuration = settings.value
        let key: String
        let service: ServiceConfiguration
        do {
            key = try CredentialStore.shared.read(configuration.asrAccount)
            guard !key.isEmpty else { throw VoiceTextError.message("请先在设置的语音页保存 ASR 密钥。") }
            service = try configuration.asrConfiguration()
        } catch { hasError = true; update(.idle, error.localizedDescription); return }
        let id = UUID(); generation = id; seconds = 0
        let capture = AudioCapture(); self.capture = capture
        update(.connecting, "正在连接\(configuration.provider.title)语音识别…")
        task = Task { [self] in
            guard self.generation == id, !Task.isCancelled else { return }
            let sink = VoiceAudioSink(settings: configuration, configuration: service, key: key)
            self.sink = sink
            do {
                try await sink.start { [weak self] text in
                    guard let self, self.generation == id, self.phase == .recording,
                          self.previewText != text else { return }
                    self.previewText = text
                    self.previewChanged?()
                }
                try Task.checkCancellation()
                guard self.generation == id else { throw CancellationError() }
                let audio = try capture.start { [weak self] level in
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.generation == id, self.phase == .recording else { return }
                        self.recordingLevel = level
                    }
                }
                update(.recording, "正在录音")
                clock = Task {
                    do {
                        while !Task.isCancelled {
                            try await Task.sleep(for: .seconds(1))
                            guard self.generation == id, self.phase == .recording else { return }
                            self.seconds += 1; self.didChange?()
                            if self.seconds >= configuration.provider.maxRecordingSeconds { self.stop(); return }
                        }
                    } catch {}
                }
                let pump = Task {
                    for try await packet in audio {
                        try Task.checkCancellation()
                        let shouldContinue = try await sink.append(packet)
                        if !shouldContinue {
                            await self.beginStopping()?.stop()
                            break
                        }
                    }
                    try Task.checkCancellation()
                    return try await sink.finish()
                }
                self.pump = pump
                let result = try await pump.value
                // The final transcript no longer needs a live recognition worker.
                await sink.cancel()
                try Task.checkCancellation()
                guard generation == id else { throw CancellationError() }
                self.sink = nil; self.pump = nil; self.capture = nil
                lastText = result.text
                var warning: String?
                var recordID: String?
                if !testRecording {
                    do { recordID = try await history.insert(result) }
                    catch { warning = "历史保存失败，当前结果仍可复制。" }
                    NotificationCenter.default.post(name: .voiceTextHistoryChanged, object: nil)
                    try Task.checkCancellation()
                    guard generation == id else { throw CancellationError() }
                }
                if configuration.cleanupEnabled {
                    update(.cleaning, "正在整理文本…")
                    do {
                        let cleanupKey = try CredentialStore.shared.read("cleanup")
                        guard !cleanupKey.isEmpty else { throw VoiceTextError.message("未配置文本整理密钥。") }
                        let cleaned = try await HTTPService.clean(result.text, configuration: configuration.cleanup, key: cleanupKey)
                        try Task.checkCancellation()
                        guard generation == id else { throw CancellationError() }
                        lastText = cleaned
                    } catch is CancellationError { throw CancellationError() }
                    catch {
                        try Task.checkCancellation()
                        guard generation == id else { throw CancellationError() }
                        warning = "整理未完成，已保留识别原文。"; lastText = result.text
                    }
                    if let recordID {
                        do { try await history.update(id: recordID, finalText: lastText) }
                        catch { warning = "整理结果保存失败，当前结果仍可复制。" }
                    }
                }
                try Task.checkCancellation()
                guard generation == id else { throw CancellationError() }
                if testRecording {
                    savingTestResult = true
                    update(.recognizing, "正在保存测试结果…")
                    do { _ = try await history.insert(result, finalText: lastText) }
                    catch { warning = "历史保存失败，当前结果仍可复制。" }
                }
                let submitted = testRecording ? false : (await insertText?(lastText) ?? false)
                try Task.checkCancellation()
                guard generation == id else { throw CancellationError() }
                needsCopy = !submitted && !lastText.isEmpty
                NotificationCenter.default.post(name: .voiceTextHistoryChanged, object: nil)
                self.task = nil; self.generation = nil
                savingTestResult = false
                update(.idle, warning ?? "录音已结束", showInSettings: warning != nil)
            } catch {
                await capture.stop(); await sink.cancel()
                guard generation == id else { return }
                clock?.cancel(); clock = nil
                self.capture = nil; self.sink = nil; self.pump = nil; self.task = nil; generation = nil
                if error is CancellationError { update(.idle, "已取消", showInSettings: false) }
                else if (error as? VoiceTextError) == .noSpeech { update(.idle, "录音已结束", showInSettings: false) }
                else { hasError = true; update(.idle, error.localizedDescription) }
            }
        }
    }
    func stop() {
        guard let capture = beginStopping() else { return }
        Task { await capture.stop() }
    }
    private func beginStopping() -> AudioCapture? {
        guard phase == .recording else { return nil }
        clock?.cancel(); clock = nil
        update(.recognizing, "正在等待最终识别结果…")
        return capture
    }
    func cancel() {
        guard canCancel else { return }
        cancelling = true
        generation = nil
        task?.cancel(); task = nil; pump?.cancel(); pump = nil
        clock?.cancel(); clock = nil
        let sink = self.sink; self.sink = nil
        let capture = self.capture; self.capture = nil
        // Mark the UI busy until the microphone and old session have actually stopped.
        update(.recognizing, "正在取消…")
        Task {
            await sink?.cancel(); await capture?.stop()
            cancelling = false
            update(.idle, "已取消", showInSettings: false)
        }
    }
    func inputSourceDidChange(selected: Bool) {
        if !selected && (phase == .recording || phase == .connecting) { cancel() }
    }
    private func update(_ phase: VoicePhase, _ text: String, showInSettings: Bool = true) {
        showsStatusInSettings = showInSettings
        if phase != .recording { previewText = ""; recordingLevel = 0 }
        self.phase = phase; status = text; didChange?()
    }
}
