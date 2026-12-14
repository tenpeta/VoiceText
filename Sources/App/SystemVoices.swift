import AVFoundation

enum SystemVoices {
    private static func isChinese(_ voice: AVSpeechSynthesisVoice) -> Bool {
        let language = voice.language.split(separator: "-").first
        return language == "zh" || language == "yue" || language == "cmn"
    }

    static func available() -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter(isChinese).sorted {
            func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
                voice.language == "zh-CN" ? 0 : 1
            }
            return (rank($0), -$0.quality.rawValue, $0.language, $0.name, $0.identifier)
                < (rank($1), -$1.quality.rawValue, $1.language, $1.name, $1.identifier)
        }
    }

    static func resolve(_ id: String?) -> AVSpeechSynthesisVoice? {
        if let id, let voice = AVSpeechSynthesisVoice(identifier: id), isChinese(voice) { return voice }
        return available().first { $0.language == "zh-CN" } ?? AVSpeechSynthesisVoice(language: "zh-CN")
    }

    static func title(_ voice: AVSpeechSynthesisVoice) -> String {
        let language = Locale.current.localizedString(forIdentifier: voice.language) ?? voice.language
        let quality = voice.quality == .premium ? " · 优质" : voice.quality == .enhanced ? " · 增强" : ""
        return "\(voice.name) · \(language)\(quality)"
    }
}
