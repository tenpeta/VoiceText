import Foundation

enum DoubaoReading {
    static let account = "tts.doubao"
    static let model = "doubao-seed-tts-3.0"

    static func request(key: String, text: String) throws -> URLRequest {
        let url = URL(string: "https://voice.cn-beijing.volces.com/api/v3/text-to-speech/multi_female_tuanzi_v3_uranus_bigtts/streaming")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(key, forHTTPHeaderField: "X-Api-Key")
        request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Request-Id")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "model_id": model, "text": text,
            "output_format": ["format": "pcm", "sample_rate": QwenReading.sampleRate]
        ])
        return request
    }

    enum Event: Equatable {
        case metadata, audio(Data), finished
    }

    static func parse(_ line: String) throws -> Event {
        struct Message: Decodable {
            let event: String
            let audio: Data?
            let reason: String?
        }
        let message = try JSONDecoder().decode(Message.self, from: Data(line.utf8))
        switch message.event {
        case "ready", "alignment": return .metadata
        case "audio":
            if let data = message.audio { return .audio(data) }
        case "final" where message.reason == "TTS_STREAM_FINAL_REASON_CLOSED": return .finished
        default: break
        }
        throw VoiceTextError.message("豆包语音合成失败，请检查 API Key、模型和音色权限。")
    }
}
