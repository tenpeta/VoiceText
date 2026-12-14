import Foundation

enum QwenReading {
    static let model = "qwen-audio-3.1-tts-flash"
    static let account = "tts.qwen"
    static let sampleRate = 24000

    static func ready(paused: Bool, queuedFrames: Int, thresholdSeconds: Int = 4) -> Bool {
        !paused && queuedFrames <= thresholdSeconds * sampleRate
    }

    static func start(taskID: String, sound: QwenSound = QwenSound()) throws -> String {
        var parameters: [String: Any] = [
            "text_type": "PlainText", "voice": sound.voice.id,
            "format": "pcm", "sample_rate": sampleRate, "enable_ssml": false,
            "rate": sound.rate, "pitch": sound.pitch, "volume": sound.volume
        ]
        if sound.voice.group == .multilingual && sound.dialect != .automatic {
            parameters["language_hints"] = [sound.dialect.rawValue]
        }
        if !sound.instruction.isEmpty { parameters["instruction"] = sound.instruction }
        return try ASRRequests.qwenCommand("run-task", taskID: taskID, payload: [
            "task_group": "audio", "task": "tts", "function": "SpeechSynthesizer",
            "model": model,
            "parameters": parameters,
            "input": [:]
        ])
    }
}
