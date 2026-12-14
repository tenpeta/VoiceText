import CryptoKit
import Foundation

struct TencentVoice: Identifiable {
    let id: Int
    let name: String
    let detail: String
    var supportsLatex: Bool { (402000...402002).contains(id) }

    // 实时语音合成 · 超自然大模型 2.0
    // https://cloud.tencent.com/document/product/1073/92668
    static let all = [
        TencentVoice(id: 402000, name: "云晓芙", detail: "聊天女声"),
        TencentVoice(id: 402001, name: "云小团", detail: "温柔甜美女声"),
        TencentVoice(id: 402002, name: "云大围", detail: "磁性男声"),
        TencentVoice(id: 403000, name: "云小朵", detail: "特色女童声"),
        TencentVoice(id: 403001, name: "云小和", detail: "聊天女声"),
        TencentVoice(id: 403002, name: "云小帅", detail: "解说男声"),
        TencentVoice(id: 403003, name: "云小天", detail: "青春校园男声"),
        TencentVoice(id: 403004, name: "云大川", detail: "活力男老师"),
        TencentVoice(id: 403005, name: "云雅琴", detail: "沉稳女老师"),
        TencentVoice(id: 403006, name: "YunMia", detail: "美音女助手"),
        TencentVoice(id: 403007, name: "YunLeo", detail: "美音男助手"),
        TencentVoice(id: 403008, name: "云小洋", detail: "机灵男童"),
        TencentVoice(id: 403009, name: "云嘉尔", detail: "慵懒男声"),
        TencentVoice(id: 403010, name: "云嘉和", detail: "温和男声"),
        TencentVoice(id: 403011, name: "云嘉瑜", detail: "情感解说女声"),
        TencentVoice(id: 403012, name: "云嘉辉", detail: "激情解说男声"),
        TencentVoice(id: 403013, name: "云小璇", detail: "活力女青年"),
        TencentVoice(id: 403014, name: "云佳洁", detail: "轻熟姐姐"),
        TencentVoice(id: 403015, name: "云大渊", detail: "宽厚男声"),
        TencentVoice(id: 403016, name: "云小驰", detail: "活力男声"),
        TencentVoice(id: 403017, name: "云嘉言", detail: "干练女声"),
        TencentVoice(id: 403018, name: "云佳宁", detail: "柔和女声"),
        TencentVoice(id: 403019, name: "云小柚", detail: "俏皮女声"),
        TencentVoice(id: 403020, name: "云小灵", detail: "活泼女声"),
        TencentVoice(id: 403021, name: "云大岩", detail: "稳重男声"),
        TencentVoice(id: 404000, name: "云佳妍（广）", detail: "广粤亲和女声"),
        TencentVoice(id: 404001, name: "云阿仁（广）", detail: "广粤男声"),
        TencentVoice(id: 404002, name: "云佳妍（港）", detail: "港粤亲和女声"),
        TencentVoice(id: 404003, name: "云阿锦", detail: "川韵男声"),
        TencentVoice(id: 404004, name: "云佳蓉", detail: "川韵女声")
    ]
}

struct TencentSound: Codable, Equatable {
    var voiceID = 402000
    var speed = 0.0
    var volume = 0.0
    var segmentRate = 0
    var latex = false

    var voice: TencentVoice { TencentVoice.all.first { $0.id == voiceID } ?? TencentVoice.all[0] }
}

struct TencentReading {
    static let account = "tts.tencent"
    private let appID: String
    private let secretID: String
    private let secretKey: String
    private let sound: TencentSound

    init(appID: String, secretID: String, secretKey: String, sound: TencentSound) throws {
        self.appID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.secretID = secretID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.secretKey = secretKey
        self.sound = sound
        guard self.appID.range(of: #"^[0-9]+$"#, options: .regularExpression) != nil,
              self.secretID.range(of: #"^[a-zA-Z0-9]+$"#, options: .regularExpression) != nil,
              !secretKey.isEmpty else {
            throw VoiceTextError.message("请在「朗读 → 腾讯云」填写 AppID、SecretId 并保存 SecretKey。")
        }
    }

    func signedURL(text: String, timestamp: Int = Int(Date().timeIntervalSince1970),
                   sessionID: String = UUID().uuidString) throws -> URL {
        let endpoint = "tts.cloud.tencent.com/stream_ws"
        var parameters = [
            "Action": "TextToStreamAudioWS", "AppId": appID, "SecretId": secretID,
            "Timestamp": String(timestamp), "Expired": String(timestamp + 600), "SessionId": sessionID,
            "Codec": "pcm", "SampleRate": String(QwenReading.sampleRate), "Text": text,
            "VoiceType": String(sound.voice.id), "SegmentRate": String(sound.segmentRate),
            "Speed": String((sound.speed * 100).rounded() / 100), "Volume": String(sound.volume)
        ]
        if sound.voice.supportsLatex && sound.latex { parameters["EnableLatex"] = "true" }

        // Tencent signs the original text, before URL encoding.
        let sorted = parameters.sorted { $0.key < $1.key }
        let query = sorted.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        let signature = HMAC<Insecure.SHA1>.authenticationCode(
            for: Data("GET\(endpoint)?\(query)".utf8), using: SymmetricKey(data: Data(secretKey.utf8))
        )
        let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let encoded = sorted.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")" }
        guard let token = Data(signature).base64EncodedString().addingPercentEncoding(withAllowedCharacters: unreserved),
              let url = URL(string: "wss://\(endpoint)?\(encoded.joined(separator: "&"))&Signature=\(token)") else {
            throw VoiceTextError.message("无法生成腾讯云朗读请求。")
        }
        return url
    }

    static func isFinished(_ json: String) throws -> Bool {
        struct Status: Decodable {
            let code: Int
            let final: Int?
        }
        let status = try JSONDecoder().decode(Status.self, from: Data(json.utf8))
        guard status.code == 0 else {
            throw VoiceTextError.message("腾讯云语音合成失败（\(status.code)），请检查朗读密钥和音色权限。")
        }
        return status.final == 1
    }
}
