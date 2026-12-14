import AppKit
import Combine
import AVFoundation

// The settings process inherits one private, full-duplex socket as stdin.
// No listening port, shared notification payloads or credentials on the command line.
private enum SettingsMessage: Codable {
    case settings(SettingsValue)
    case show
    case engine(ready: Bool, error: String?)
    case voice(VoicePhase, String, canCancel: Bool)
    case history(String)
    case recordingShortcut(Bool)
    case requestMicrophone
    case refreshPermissions
    case microphone(Int)
    case accessibility(Bool)
    case testRecording
    case cancelRecording
}

private final class SettingsChannel {
    private let file: FileHandle
    private let writer = DispatchQueue(label: "im.voicetext.settings.write")

    init(_ file: FileHandle) {
        self.file = file
        _ = fcntl(file.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func send(_ message: SettingsMessage) {
        writer.async { [file] in
            guard var data = try? JSONEncoder().encode(message) else { return }
            data.append(10)
            try? file.write(contentsOf: data)
        }
    }

    func listen(receive: @escaping @MainActor (SettingsMessage) -> Void, closed: @escaping @MainActor () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [file] in
            var pending = Data()
            // Read the available bytes immediately. FileHandle.read(upToCount:)
            // can wait for the full buffer on a stream socket.
            var buffer = [UInt8](repeating: 0, count: 8192)
            while true {
                let count = Darwin.read(file.fileDescriptor, &buffer, buffer.count)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { break }
                pending.append(contentsOf: buffer.prefix(count))
                while let end = pending.firstIndex(of: 10) {
                    if let message = try? JSONDecoder().decode(SettingsMessage.self, from: pending[..<end]) {
                        DispatchQueue.main.async { receive(message) }
                    }
                    pending.removeSubrange(...end)
                }
            }
            DispatchQueue.main.async { closed() }
        }
    }

    func flush() { writer.sync {} }
    func close() { _ = shutdown(file.fileDescriptor, SHUT_RDWR) }
}

@MainActor
final class SettingsProcess {
    private let process = Process()
    private let channel: SettingsChannel
    private var engineStatus: AnyCancellable?
    var running: Bool { process.isRunning }

    init(runtime: AppRuntime) throws {
        var sockets: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0 else {
            throw VoiceTextError.message("无法创建设置窗口通信通道。")
        }
        channel = SettingsChannel(FileHandle(fileDescriptor: sockets[0], closeOnDealloc: true))
        let child = FileHandle(fileDescriptor: sockets[1], closeOnDealloc: true)
        defer { try? child.close() }
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent(
            "Contents/Helpers/VoiceText.app/Contents/MacOS/VoiceText Settings")
        process.arguments = ["--settings-ui"]
        process.standardInput = child
        try process.run()
        channel.listen(receive: { [weak self, weak runtime] message in
            guard let self, let runtime, runtime.preferences === self else { return }
            switch message {
            case .settings(let value):
                let enablingGlobalVoice = value.voiceEnabled && !runtime.settings.value.voiceEnabled
                runtime.settings.applyRemote(value)
                if enablingGlobalVoice && !AXIsProcessTrusted() {
                    AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
                }
            case .recordingShortcut(let recording): runtime.reader.recordShortcut(recording)
            case .requestMicrophone:
                runtime.voice.requestMicrophone()
            case .refreshPermissions:
                self.updatePermissions()
            case .testRecording: runtime.voice.toggle(testRecording: true)
            case .cancelRecording: runtime.voice.cancel()
            default: break
            }
        }, closed: { [weak self, weak runtime] in
            guard let self, let runtime, runtime.preferences === self else { return }
            runtime.preferences = nil
            runtime.reader.recordShortcut(false)
        })
        update(runtime.settings.value)
        updateVoice(runtime.voice)
        updateHistory(runtime.voice.lastText)
        engineStatus = runtime.engine.$ready.combineLatest(runtime.engine.$error).sink { [weak self] ready, error in
            self?.channel.send(.engine(ready: ready, error: error))
        }
    }

    func show() { updatePermissions(); channel.send(.show) }
    func update(_ value: SettingsValue) { channel.send(.settings(value)) }
    func updateHistory(_ text: String) { channel.send(.history(text)) }
    func updatePermissions() {
        channel.send(.accessibility(AXIsProcessTrusted()))
        channel.send(.microphone(AVCaptureDevice.authorizationStatus(for: .audio).rawValue))
    }

    func updateVoice(_ voice: VoiceCoordinator) {
        updatePermissions()
        channel.send(.voice(voice.phase, voice.showsStatusInSettings ? voice.status : "", canCancel: voice.canCancel))
    }
    func close() { channel.close() }
}

// Only created in the temporary UI process. The input method owns recording,
// hotkeys and Rime for the entire lifetime of the app.
@MainActor
final class SettingsSession: ObservableObject {
    static let shared = SettingsSession()
    let settings = AppSettings(client: true)
    let history = HistoryStore(url: AppPaths.support.appendingPathComponent("history.sqlite"))
    private let channel = SettingsChannel(.standardInput)
    private var window: SettingsWindowController?
    @Published private(set) var accessibility: Bool?
    @Published private(set) var microphone: AVAuthorizationStatus?
    @Published private(set) var ready = false
    @Published private(set) var error: String?
    @Published private(set) var phase: VoicePhase = .idle
    @Published private(set) var status = ""
    @Published private(set) var canCancel = false
    @Published private(set) var lastText = ""
    var busy: Bool { phase != .idle }

    func start() {
        settings.onEdit = { [weak self] value in self?.channel.send(.settings(value)) }
        channel.listen(receive: { [weak self] message in
            guard let self else { return }
            switch message {
            case .settings(let value):
                settings.applyRemote(value)
                if window == nil {
                    window = SettingsWindowController(settings: settings, session: self)
                    show()
                }
            case .show: show()
            case .engine(let ready, let error):
                self.ready = ready
                self.error = error
            case .voice(let phase, let status, let canCancel):
                self.phase = phase
                self.status = status
                self.canCancel = canCancel
            case .accessibility(let enabled): accessibility = enabled
            case .microphone(let raw):
                microphone = AVAuthorizationStatus(rawValue: raw)
            case .history(let text):
                lastText = text
                NotificationCenter.default.post(name: .voiceTextHistoryChanged, object: nil)
            default: break
            }
        }, closed: { NSApp.terminate(nil) })
    }

    func show() {
        guard let window else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.showWindow(nil)
        window.window?.makeKeyAndOrderFront(nil)
    }

    func flush() { channel.flush() }
    func recordShortcut(_ active: Bool) { channel.send(.recordingShortcut(active)) }
    func requestMicrophone() { channel.send(.requestMicrophone) }
    func refreshPermissions() { channel.send(.refreshPermissions) }
    func toggleTest() { channel.send(.testRecording) }
    func cancel() { channel.send(.cancelRecording) }
}
