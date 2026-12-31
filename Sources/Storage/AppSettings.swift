import AppKit
import Carbon

struct ReadingShortcut: Codable, Equatable {
    var code: UInt16
    var modifiers: UInt32
    var title: String

    static let toggle = Self(code: 15, modifiers: UInt32(optionKey), title: "⌥R")
    static let stop = Self(code: 15, modifiers: UInt32(optionKey | shiftKey), title: "⌥⇧R")
}

struct ReadingSettings: Codable, Equatable {
    var systemVoice = true
    var workspaceID = ""
    var useDoubao: Bool?
    var voiceID: String?
    var qwenSound: QwenSound?

    var tencentAppID: String?
    var tencentSecretID: String?
    var tencentSound: TencentSound?
    private var selectedCloud: ASRProvider?

    var cloudProvider: ASRProvider {
        get { selectedCloud ?? (useDoubao == true ? .doubao : .qwen) }
        set { selectedCloud = newValue }
    }
    var toggle = ReadingShortcut.toggle
    var stop = ReadingShortcut.stop
}


enum ThemeMode: String, Codable, CaseIterable {
    case system, light, dark

    var appAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}
enum CandidateLayout: String, Codable, CaseIterable { case horizontal, vertical }
struct CandidateColor: Codable, Equatable {
    var red: Double
    var green: Double
    var blue: Double
    init(_ hex: UInt32) {
        red = Double((hex >> 16) & 255) / 255
        green = Double((hex >> 8) & 255) / 255
        blue = Double(hex & 255) / 255
    }
    init(_ color: NSColor) {
        let rgb = color.usingColorSpace(.sRGB) ?? .black
        red = rgb.redComponent; green = rgb.greenComponent; blue = rgb.blueComponent
    }
    var color: NSColor { NSColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

struct CandidateTuning: Codable, Equatable {
    var systemMaterial = false
    var blur = 1.0
    var opacity = 0.5
    var lightBackground = CandidateColor(0xFFFFFF)
    var darkBackground = CandidateColor(0x333333)
    var lightText = CandidateColor(0x202020)
    var darkText = CandidateColor(0xF5F5F5)
    var selection = CandidateColor(0x6155F5)
    var selectedText = CandidateColor(0xFFFFFF)
    var border = CandidateColor(0x000000)
    var borderOpacity = 0.8
    var borderWidth = 0.0
    var shadow = true
    var capsule = true
    var selectionRadius = 20.0
    var padding = 2.0
    var spacing = 1.0
    var rowPadding = 1.0
    var wordPadding = 5.0
    var width = 400.0
    var showNumbers = true
    var numberSize = 8.0
    var numberOpacity = 0.65
    var offsetX = -16.0
    var offsetY = 6.0
}

struct AppearanceSettings: Codable, Equatable {
    var candidateTuning: CandidateTuning? = nil
    var candidateBackgroundDefaultsApplied: Bool? = true
    mutating func applyCandidateBackgroundDefaults() {
        guard candidateBackgroundDefaultsApplied != true else { return }
        let defaults = CandidateTuning()
        var updated = tuning
        updated.systemMaterial = defaults.systemMaterial
        updated.blur = defaults.blur; updated.opacity = defaults.opacity
        updated.lightBackground = defaults.lightBackground; updated.darkBackground = defaults.darkBackground
        updated.borderWidth = defaults.borderWidth; updated.width = defaults.width
        tuning = updated
        candidateBackgroundDefaultsApplied = true
    }
    var tuning: CandidateTuning {
        get { candidateTuning ?? CandidateTuning() }
        set { candidateTuning = newValue }
    }
    var theme: ThemeMode = .system
    var layout: CandidateLayout = .horizontal
    var fontName = "PingFangSC-Regular"
    var fontSize: Double = 16
    var cornerRadius: Double = 8
    var padding: Double = 4
    var spacing: Double = 2
}
struct SettingsValue: Codable {
    var simplified = true
    var asciiPunctuation = false
    var appearance = AppearanceSettings()
    var provider = ASRProvider.doubao
    private var previewByProvider: [String: Bool]? // Previous versions stored one switch per provider.
    private var livePreview: Bool?
    var previewEnabled: Bool {
        get { livePreview ?? true }
        set { livePreview = newValue }
    }

    mutating func migratePreviewSetting() {
        if livePreview == nil { livePreview = previewByProvider?[provider.rawValue] }
        previewByProvider = nil
    }

    var speechHotwords: String? = nil
    var doubao = ServiceConfiguration.preset(.doubao)
    var doubaoPolish: Bool? = nil
    var reading: ReadingSettings?
    var readSelection: Bool? = nil
    var qwenPolish: Bool? = nil
    var qwenPolishOptions: QwenPolishOptions?
    var polishOptions: QwenPolishOptions {
        get { qwenPolishOptions ?? .init() }
        set { qwenPolishOptions = newValue }
    }
    var qwenWorkspaceID: String? = nil
    var tencentAppID: String? = nil
    var tencentSecretID: String? = nil
    var xunfeiAppID: String? = nil
    var cleanupEnabled = false
    var cleanup = ServiceConfiguration(endpoint: "https://api.openai.com/v1/chat/completions", model: "")
    private var voiceInputEnabled: Bool?
    var voiceEnabled: Bool {
        get { voiceInputEnabled ?? true }
        set { voiceInputEnabled = newValue }
    }
    static let defaultVoiceKey: UInt16 = 61 // Right Option
    var voiceKeyCode = SettingsValue.defaultVoiceKey
    var voiceModifiers: UInt = 0 // Retained to migrate the previous combination shortcuts.
    var voiceKeyName: String? = nil
    mutating func resetVoiceShortcut() {
        voiceKeyCode = Self.defaultVoiceKey
        voiceModifiers = 0
        voiceKeyName = nil
    }

    func readingUsesKey(_ code: UInt16) -> Bool {
        guard let reading else { return false }
        return [reading.toggle, reading.stop].contains { $0.modifiers == 0 && $0.code == code }
    }

    var asrAccount: String {
        "asr.\(provider.rawValue)"
    }

    func asrConfiguration() throws -> ServiceConfiguration {
        switch provider {
        case .doubao: return doubao
        case .qwen: return try ASRProvider.qwenConfiguration(workspaceID: qwenWorkspaceID ?? "")
        case .tencent, .xunfei, .baidu, .soniox: return .preset(provider)
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let client: Bool
    private var receiving = false
    var onEdit: ((SettingsValue) -> Void)?

    func applyRemote(_ value: SettingsValue) {
        receiving = true
        self.value = value
        receiving = false
    }

    @Published var value: SettingsValue {
        didSet {
            if oldValue.appearance.theme != value.appearance.theme {
                NSApp.appearance = value.appearance.theme.appAppearance
            }
            if !client, let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data, forKey: "settings.v1") }
            if !receiving { onEdit?(value) }
            NotificationCenter.default.post(name: .voiceTextSettingsChanged, object: nil)
        }
    }
    init(client: Bool = false) {
        self.client = client
        if client { value = SettingsValue(); return }
        if UserDefaults.standard.data(forKey: "settings.v1") == nil,
           let data = UserDefaults.standard.persistentDomain(forName: "im.voicetext.inputmethod")?["settings.v1"] as? Data {
            UserDefaults.standard.set(data, forKey: "settings.v1")
        }
        let stored = UserDefaults.standard.data(forKey: "settings.v1")
        var loaded = stored
            .flatMap { try? JSONDecoder().decode(SettingsValue.self, from: $0) } ?? SettingsValue()
        // Older versions stored the main dictation switch under this key.
        struct LegacyVoiceSettings: Decodable { let globalVoice: Bool }
        if let stored, let legacy = try? JSONDecoder().decode(LegacyVoiceSettings.self, from: stored) {
            loaded.voiceEnabled = legacy.globalVoice
        }
        if loaded.reading == nil {
            var reading = ReadingSettings()
            if loaded.readSelection == true {
                reading.systemVoice = false // Legacy reading used Bailian exclusively.
                reading.workspaceID = loaded.qwenWorkspaceID ?? ""
                let store = CredentialStore.shared
                if (try? store.read(QwenReading.account)) == "",
                   let key = try? store.read("asr.qwen"), !key.isEmpty {
                    try? store.save(key, account: QwenReading.account)
                }
            }
            loaded.reading = reading
        }
        loaded.doubao = .preset(.doubao)
        // Update the old default appearance while preserving customized settings.
        if loaded.appearance.fontSize == 18 && loaded.appearance.cornerRadius == 12 &&
            loaded.appearance.padding == 10 && loaded.appearance.spacing == 8 {
            loaded.appearance.fontSize = 16; loaded.appearance.cornerRadius = 8
            loaded.appearance.padding = 4; loaded.appearance.spacing = 2
        }
        if loaded.voiceModifiers != 0 {
            loaded.resetVoiceShortcut()
        }
        // Do not intercept ordinary typing keys from legacy shortcuts.
        if SingleKeyShortcutTracker.modifierMask(for: loaded.voiceKeyCode) == nil,
           SingleKeyShortcutTracker.functionName(for: loaded.voiceKeyCode) == nil {
            loaded.resetVoiceShortcut()
            if loaded.readingUsesKey(loaded.voiceKeyCode) { loaded.voiceEnabled = false }
        }
        loaded.migratePreviewSetting()
        loaded.appearance.applyCandidateBackgroundDefaults()
        value = loaded
        NSApp.appearance = loaded.appearance.theme.appAppearance
        if let data = try? JSONEncoder().encode(loaded) { UserDefaults.standard.set(data, forKey: "settings.v1") }
    }
    func matchesVoice(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.keyCode == value.voiceKeyCode &&
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty
    }
}

extension Notification.Name {
    static let voiceTextSettingsChanged = Notification.Name("VoiceTextSettingsChanged")
    static let voiceTextHistoryChanged = Notification.Name("VoiceTextHistoryChanged")
}
