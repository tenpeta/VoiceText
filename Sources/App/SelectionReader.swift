import AppKit
import AVFoundation
import Carbon

@MainActor
final class SelectionReader {
    private enum Action: UInt32 { case toggle = 1, stop, voice }
    private var keys: [Action: EventHotKeyRef] = [:]
    private var registered: [Action: ReadingShortcut] = [:]
    private var handler: EventHandlerRef?
    private var playback: ReadingPlayback?
    private var reading: Task<Void, Never>?
    private var panel: ReadingPanel?
    private var monitors: [Any] = []
    private var tracker = SingleKeyShortcutTracker()
    private var recordingShortcut = false

    func recordShortcut(_ recording: Bool) {
        recordingShortcut = recording
        configure(AppRuntime.shared.settings.value)
    }

    func unregister() {
        for key in keys.values { UnregisterEventHotKey(key) }
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        tracker.reset()
        keys.removeAll()
        registered.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }

    func configure(_ settings: SettingsValue) {
        let options = settings.readSelection == true ? settings.reading : nil
        if options == nil, reading != nil { stop() }
        if recordingShortcut { unregister(); return }
        var shortcuts: [Action: ReadingShortcut] = [:]
        if let options {
            shortcuts[.toggle] = options.toggle
            if playback != nil { shortcuts[.stop] = options.stop }
        }
        if settings.voiceEnabled {
            let code = settings.voiceKeyCode
            let title = SingleKeyShortcutTracker.name(for: code) ?? settings.voiceKeyName ?? "语音输入"
            shortcuts[.voice] = ReadingShortcut(code: code, modifiers: 0, title: title)
        }
        guard shortcuts != registered else { return }
        if shortcuts.isEmpty { unregister(); return }
        for (action, old) in registered where shortcuts[action] != old {
            if let key = keys.removeValue(forKey: action) { UnregisterEventHotKey(key) }
            registered.removeValue(forKey: action)
        }
        tracker.reset()
        for (action, shortcut) in shortcuts where registered[action] == nil {
            if shortcut.modifiers != 0 || SingleKeyShortcutTracker.modifierMask(for: shortcut.code) == nil {
                guard register(shortcut, for: action) else {
                    Task { @MainActor in
                        let app = AppRuntime.shared
                        if action == .voice { app.settings.value.voiceEnabled = false }
                        if action == .toggle { app.settings.value.readSelection = false }
                        app.showError(VoiceTextError.message("无法注册 \(shortcut.title)，请更换快捷键。"))
                    }
                    continue
                }
            }
            registered[action] = shortcut
        }
        updateMonitors()
    }

    private func updateMonitors() {
        let needsMonitor = registered[.voice] != nil || registered.values.contains {
            $0.modifiers == 0 && SingleKeyShortcutTracker.modifierMask(for: $0.code) != nil
        }
        if needsMonitor && monitors.isEmpty { monitorModifiers() }
        if !needsMonitor {
            monitors.forEach(NSEvent.removeMonitor)
            monitors.removeAll()
        }
    }

    private func register(_ shortcut: ReadingShortcut, for action: Action) -> Bool {
        let target = GetApplicationEventTarget()
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(target, { _, event, _ in
                var key = EventHotKeyID()
                guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                      key.signature == 0x56545453 else { return OSStatus(eventNotHandledErr) }
                guard let action = Action(rawValue: key.id) else { return OSStatus(eventNotHandledErr) }
                // Carbon consumes the ordinary keyDown. Cancel the pending modifier
                // synchronously, before the corresponding flagsChanged release.
                MainActor.assumeIsolated {
                    let reader = AppRuntime.shared.reader
                    reader.tracker.consumeHotKey(at: GetEventTime(event))
                    reader.perform(action)
                }
                return noErr
            }, 1, &spec, nil, &handler)
            guard status == noErr else { return false }
        }
        let id = EventHotKeyID(signature: 0x56545453, id: action.rawValue)
        var key: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(shortcut.code), shortcut.modifiers, id, target, 0, &key) == noErr,
              let key else { return false }
        keys[action] = key
        return true
    }

    private func perform(_ action: Action) {
        guard registered[action] != nil else { return }
        switch action {
        case .toggle: toggle()
        case .stop: stop()
        case .voice:
            if !InputInstaller.isSelected { AppRuntime.shared.toggleGlobalVoice() }
            else if keys[.voice] != nil { AppRuntime.shared.voice.toggle() }
        }
    }

    private func monitorModifiers() {
        let mask: NSEvent.EventTypeMask = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handleModifier(event)
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            self?.handleModifier(event)
            return event
        }) { monitors.append(local) }
    }

    private func handleModifier(_ event: NSEvent) {
        if event.type != .flagsChanged && event.type != .scrollWheel {
            AppRuntime.shared.globalTarget?.interruptWindowFallback()
        }
        let keyDownCount = event.type == .flagsChanged
            ? CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) : 0
        let code = tracker.releasedKey(for: event, keyDownCount: keyDownCount)
        if registered[.voice] != nil, event.type == .keyDown, event.keyCode == 53,
           AppRuntime.shared.globalTarget != nil {
            AppRuntime.shared.voice.cancel()
        }
        guard let code, let action = registered.first(where: {
            $0.value.modifiers == 0 && $0.value.code == code
        })?.key else { return }
        perform(action)
    }

    func stop() {
        reading?.cancel()
        playback?.stop()
        finish()
    }

    private func finish() {
        panel?.orderOut(nil)
        panel = nil
        playback = nil
        reading = nil
        if registered[.stop] != nil {
            if let key = keys.removeValue(forKey: .stop) { UnregisterEventHotKey(key) }
            registered.removeValue(forKey: .stop)
            tracker.reset()
            updateMonitors()
        }
    }

    private func toggle() {
        if let playback { playback.togglePause(); return }
        if reading != nil { stop(); return }
        let app = AppRuntime.shared
        guard !registered.isEmpty, !app.voice.busy else { NSSound.beep(); return }
        guard AXIsProcessTrusted() else {
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
            return
        }
        guard let target = NSWorkspace.shared.frontmostApplication else { return }
        reading = Task {
            defer { if !Task.isCancelled && reading != nil { finish() } }
            do {
                try Task.checkCancellation()
                guard let text = try await Self.selection(in: target) else { return }
                try Task.checkCancellation()
                let options = app.settings.value.reading ?? ReadingSettings()
                let output = ReadingPlayback()
                playback = output
                configure(app.settings.value)
                panel = ReadingPanel(playback: output, stop: { [weak reader = self] in reader?.stop() })
                panel?.orderFrontRegardless()
                if options.systemVoice {
                    try await output.playSystem(text, voiceID: options.voiceID)
                } else {
                    try await output.play(text, service: ReadingPlayback.Service.configured(options))
                }
            } catch {
                if !Task.isCancelled { finish(); app.showError(error) }
            }
        }
    }

    private static func selection(in target: NSRunningApplication) async throws -> String? {
        let pid = target.processIdentifier
        func stillFocused() -> Bool {
            !target.isTerminated && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }
        guard stillFocused() else { return nil }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        var selectionRange: CFRange?
        var focus: CFTypeRef?
        if AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focus) == .success,
           let focus, CFGetTypeID(focus) == AXUIElementGetTypeID() {
            let element = focus as! AXUIElement
            var value: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &value) == .success,
               value as? String == kAXSecureTextFieldSubrole { return nil }
            var rawRange: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rawRange) == .success,
               let rawRange, CFGetTypeID(rawRange) == AXValueGetTypeID() {
                var range = CFRange()
                if AXValueGetValue(rawRange as! AXValue, .cfRange, &range) {
                    selectionRange = range
                }
            }
            if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &value) == .success,
               let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               stillFocused() { return text }

            // Web content can expose a selection only as a text marker range.
            var range: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, "AXSelectedTextMarkerRange" as CFString, &range) == .success,
               let range,
               AXUIElementCopyParameterizedAttributeValue(element, "AXStringForTextMarkerRange" as CFString,
                                                          range, &value) == .success,
               let text = value as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               stillFocused() { return text }
        }

        // Send only Command-C to the original app, even while Option is held.
        guard let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else { return nil }
        down.flags = .maskCommand
        up.flags = .maskCommand
        let text = try await SelectionCopy.read(from: .general, selection: selectionRange, stillFocused: stillFocused) {
            down.postToPid(pid)
            up.postToPid(pid)
        }
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}

@MainActor
final class ReadingPlayback: ObservableObject {
    @Published private(set) var paused = false
    @Published private(set) var progress = 0.0
    @Published private(set) var started = false
    private var speech: AVSpeechSynthesizer?

    func togglePause() {
        paused.toggle()
        if paused {
            if player.isPlaying { player.pause() }
            speech?.pauseSpeaking(at: .immediate)
        } else {
            if queuedFrames > 0 { player.play() }
            speech?.continueSpeaking()
        }
    }

    func playSystem(_ text: String, voiceID: String?) async throws {
        let voice = SystemVoices.resolve(voiceID)
        let synthesizer = AVSpeechSynthesizer()
        speech = synthesizer
        var parts = ReadingSegments(text)
        let total = Double(text.count)
        var completed = 0
        while let part = parts.next() {
            try await drain(toSeconds: 0)
            let utterance = AVSpeechUtterance(string: part)
            utterance.voice = voice
            synthesizer.speak(utterance)
            started = true
            repeat {
                try await Task.sleep(for: .milliseconds(80))
            } while paused || synthesizer.isSpeaking
            completed += part.count
            progress = Double(completed) / total
        }
    }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: Double(QwenReading.sampleRate), channels: 1)!
    private var queuedFrames = 0

    func stop() {
        speech?.stopSpeaking(at: .immediate)
        if player.engine != nil { player.stop() }
        engine.stop()
    }

    enum Service {
        case qwen(URLRequest, QwenSound)
        case doubao(String)
        case tencent(TencentReading)

        static func configured(_ options: ReadingSettings) throws -> Self {
            if options.cloudProvider == .tencent {
                return .tencent(try TencentReading(appID: options.tencentAppID ?? "", secretID: options.tencentSecretID ?? "",
                                                   secretKey: CredentialStore.shared.read(TencentReading.account),
                                                   sound: options.tencentSound ?? TencentSound()))
            }
            let doubao = options.cloudProvider == .doubao
            let key = try CredentialStore.shared.read(doubao ? DoubaoReading.account : QwenReading.account)
            guard !key.isEmpty else {
                throw VoiceTextError.message("请在「朗读 → \(options.cloudProvider.title)」保存 API Key。")
            }
            if doubao { return .doubao(key) }
            let config = try ASRProvider.qwenConfiguration(workspaceID: options.workspaceID)
            var request = URLRequest(url: try config.url(streaming: true))
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            return .qwen(request, options.qwenSound ?? QwenSound())
        }
    }

    func play(_ text: String, service: Service) async throws {
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        let session = NetworkSession.make(resourceTimeout: 180)
        defer {
            session.invalidateAndCancel()
            stop()
        }
        var parts = ReadingSegments(text)
        let total = Double(text.count)
        var submitted = 0
        while let part = parts.next() {
            // A pause during the handshake closes the empty task. Only retry
            // if no selection text has been submitted to the provider.
            while true {
                try await drain(toSeconds: 4)
                try Task.checkCancellation()
                let segment = SegmentProgress(start: Double(submitted) / total, length: Double(part.count) / total)
                switch service {
                case .tencent(let reading):
                    let socket = session.webSocketTask(with: try reading.signedURL(text: part))
                    defer { socket.cancel(with: .normalClosure, reason: nil) }
                    socket.resume()
                    try await withTaskCancellationHandler {
                        while true {
                            try Task.checkCancellation()
                            let message = try await socket.receive()
                            try Task.checkCancellation()
                            switch message {
                            case .string(let json):
                                if try TencentReading.isFinished(json) { return }
                            case .data(let data): try enqueue(data, segment: segment)
                            @unknown default: throw VoiceTextError.message("无法解析腾讯云朗读响应。")
                            }
                        }
                    } onCancel: {
                        socket.cancel(with: .goingAway, reason: nil)
                    }
                case .doubao(let key):
                    try await synthesizeDoubao(part, key: key, session: session, segment: segment)
                case .qwen(let request, let sound):
                    let socket = session.webSocketTask(with: request)
                    defer { socket.cancel(with: .normalClosure, reason: nil) }
                    socket.resume()
                    let sent = try await withTaskCancellationHandler {
                        try await synthesize(part, socket: socket, sound: sound, segment: segment)
                    } onCancel: {
                        socket.cancel(with: .goingAway, reason: nil)
                    }
                    if !sent { continue }
                }
                guard segment.frames > 0, segment.audio.isEmpty else { throw VoiceTextError.message("未收到完整的朗读音频。") }
                segment.finished = true
                if segment.played == segment.frames { progress = segment.start + segment.length }
                break
            }
            submitted += part.count
        }
        try await drain(toSeconds: 0)
    }

    private func drain(toSeconds seconds: Int) async throws {
        try Task.checkCancellation()
        while !QwenReading.ready(paused: paused, queuedFrames: queuedFrames, thresholdSeconds: seconds) {
            guard speech != nil || engine.isRunning else { throw VoiceTextError.message("音频输出已中断，请重新朗读。") }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func synthesizeDoubao(_ text: String, key: String, session: URLSession, segment: SegmentProgress) async throws {
        let request = try DoubaoReading.request(key: key, text: text)
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw VoiceTextError.message("火山引擎请求失败，请检查 API Key 和豆包语音合成 3.0 权限。")
        }
        for try await line in bytes.lines where !line.isEmpty {
            try Task.checkCancellation()
            switch try DoubaoReading.parse(line) {
            case .metadata: continue
            case .audio(let data): try enqueue(data, segment: segment)
            case .finished: return
            }
        }
        throw VoiceTextError.message("豆包朗读连接提前结束。")
    }

    private func synthesize(_ text: String, socket: URLSessionWebSocketTask, sound: QwenSound, segment: SegmentProgress) async throws -> Bool {
        let id = UUID().uuidString
        try await socket.send(.string(QwenReading.start(taskID: id, sound: sound)))
        var sent = false
        while true {
            try Task.checkCancellation()
            let message = try await socket.receive()
            try Task.checkCancellation()
            switch message {
            case .string(let json):
                let response = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
                let header = response?["header"] as? [String: Any]
                switch header?["event"] as? String {
                case "task-started" where !sent:
                    if paused { return false }
                    sent = true
                    try await socket.send(.string(ASRRequests.qwenCommand("continue-task", taskID: id, payload: ["input": ["text": text]])))
                    try await socket.send(.string(ASRRequests.qwenCommand("finish-task", taskID: id, payload: ["input": [:]])))
                case "result-generated": continue
                case "task-finished": return true
                default: throw VoiceTextError.message("百炼朗读失败，请检查业务空间、密钥和模型权限。")
                }
            case .data(let data):
                try enqueue(data, segment: segment)
            @unknown default: throw VoiceTextError.message("未识别的朗读响应。")
            }
        }
    }

    private func enqueue(_ data: Data, segment: SegmentProgress) throws {
        segment.audio.append(data)
        let count = segment.audio.count / 2
        guard count > 0 else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let samples = buffer.floatChannelData?[0] else { throw VoiceTextError.message("无法创建音频缓冲区。") }
        buffer.frameLength = buffer.frameCapacity
        segment.audio.withUnsafeBytes { bytes in
            for i in 0..<count {
                samples[i] = Float(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))) / 32768
            }
        }
        segment.audio.removeFirst(count * 2)
        segment.frames += count
        queuedFrames += count
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.queuedFrames -= count
                segment.played += count
                if segment.finished {
                    self.progress = segment.start + segment.length * Double(segment.played) / Double(segment.frames)
                }
            }
        }
        started = true
        if !paused && !player.isPlaying { player.play() }
    }
}


@MainActor
private final class SegmentProgress {
    let start: Double
    let length: Double
    var audio = Data()

    init(start: Double, length: Double) {
        self.start = start
        self.length = length
    }

    var frames = 0
    var played = 0
    var finished = false
}
