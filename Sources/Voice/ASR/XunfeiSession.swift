import CryptoKit
import Foundation

struct XunfeiCredentials: Codable {
    var apiKey: String
    var apiSecret: String
}

actor XunfeiSession {
    private let session: URLSession
    private let socket: URLSessionWebSocketTask
    private let appID: String
    private let model: String
    private let context: String?
    private let audioLimit = ASRProvider.xunfei.maxRecordingSeconds * 16000 * 2
    private var audioBytes = 0
    private var sequence = 1
    private var receiver: Task<String, Error>?
    private var failure: Error?
    private var serverFinished = false

    init(configuration: ServiceConfiguration, appID: String, credentials: XunfeiCredentials, hotwords: [String]) throws {
        let appID = appID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appID.isEmpty else { throw VoiceTextError.message("请填写科大讯飞 AppID。") }
        let url = try Self.signedURL(configuration: configuration, credentials: credentials)
        let context = hotwords.isEmpty ? nil : try SpeechHotwords.xunfeiContext(hotwords)
        let session = NetworkSession.make(resourceTimeout: 120)
        self.session = session
        socket = session.webSocketTask(with: url)
        self.appID = appID
        model = configuration.model
        self.context = context
    }

    static func signedURL(configuration: ServiceConfiguration, credentials: XunfeiCredentials, date: Date = .now) throws -> URL {
        guard !credentials.apiKey.isEmpty, !credentials.apiSecret.isEmpty else {
            throw VoiceTextError.message("请填写并保存科大讯飞 APIKey 和 APISecret。")
        }
        let endpoint = try configuration.url(streaming: true)
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false), let host = components.host else {
            throw VoiceTextError.message("无法生成科大讯飞识别请求。")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let timestamp = formatter.string(from: date)
        let signed = "host: \(host)\ndate: \(timestamp)\nGET \(components.percentEncodedPath) HTTP/1.1"
        let signature = HMAC<SHA256>.authenticationCode(for: Data(signed.utf8), using: SymmetricKey(data: Data(credentials.apiSecret.utf8)))
        let authorization = "api_key=\"\(credentials.apiKey)\", algorithm=\"hmac-sha256\", headers=\"host date request-line\", signature=\"\(Data(signature).base64EncodedString())\""
        components.queryItems = [.init(name: "host", value: host), .init(name: "date", value: timestamp),
                                 .init(name: "authorization", value: Data(authorization.utf8).base64EncodedString())]
        // Query decoders may interpret a literal plus as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { throw VoiceTextError.message("无法生成科大讯飞识别请求。") }
        return url
    }

    private var preview: SpeechPreview?

    func start(testingConnection: Bool, preview: SpeechPreview? = nil) async throws {
        self.preview = preview
        socket.resume()
        if testingConnection {
            let timeout = watchdog(.seconds(10), message: "科大讯飞连接超时，请检查网络和语音识别配置。")
            defer { timeout.cancel() }
            // The service reads AppID from the first audio frame. A silent probe needs no microphone.
            try await send(Data(repeating: 0, count: 1024), status: 0)
            _ = try await receive()
            return
        }
        receiver = Task { try await self.receiveTranscript() }
    }

    func append(_ pcm: Data) async throws -> Bool {
        if let failure { throw failure }
        if serverFinished { return false }
        let audio = Data(pcm.prefix(audioLimit - audioBytes))
        guard !audio.isEmpty else { return audioBytes < audioLimit }
        let timeout = watchdog(.seconds(5), message: "科大讯飞音频发送超时，请检查网络后重试。")
        defer { timeout.cancel() }
        try await send(audio, status: sequence == 1 ? 0 : 1)
        audioBytes += audio.count
        return audioBytes < audioLimit && !serverFinished
    }

    func finish() async throws -> ASRResult {
        if let failure { throw failure }
        guard let receiver else { throw CancellationError() }
        let timeout = watchdog(.seconds(30), message: "科大讯飞最终识别结果等待超时。")
        defer { timeout.cancel() }
        if !serverFinished { try await send(Data(), status: 2) }
        return .init(text: try await receiver.value, provider: .xunfei, model: model)
    }

    func cancel() {
        socket.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
        receiver?.cancel()
        receiver = nil
    }

    private func send(_ audio: Data, status: Int) async throws {
        let frame = try Self.audioFrame(audio, status: status, sequence: sequence, appID: appID, model: model, context: context, preview: preview != nil)
        sequence += 1
        do { try await socket.send(.string(frame)) }
        catch {
            if serverFinished { return }
            throw failure ?? connectionError(error)
        }
    }

    static func audioFrame(_ audio: Data, status: Int, sequence: Int, appID: String, model: String, context: String?, preview: Bool = false) throws -> String {
        let payload: [String: Any] = ["encoding": "raw", "sample_rate": 16000, "channels": 1, "bit_depth": 16,
                                      "seq": sequence, "status": status, "audio": audio.base64EncodedString()]
        var frame: [String: Any] = ["header": ["app_id": appID, "status": status], "payload": ["audio": payload]]
        if status == 0 {
            var parameters: [String: Any] = ["domain": model, "language": "zh_cn", "accent": "mandarin",
                                              "result": ["encoding": "utf8", "compress": "raw", "format": "json"]]
            parameters["bos"] = 60_000
            parameters["eos"] = 60_000
            parameters["context"] = context
            if preview { parameters["dwa"] = "wpgs" }
            frame["parameter"] = ["iat": parameters]
        }
        return String(decoding: try JSONSerialization.data(withJSONObject: frame), as: UTF8.self)
    }

    private func receiveTranscript() async throws -> String {
        var segments: [Int: String] = [:]
        do {
            while true {
                let response = try await receive()
                if let segment = response.segment {
                    segment.apply(to: &segments)
                    await preview?(segments.sorted { $0.key < $1.key }.map(\.value).joined())
                }
                if response.finished {
                    serverFinished = true
                    return try ASRRequests.validatedText(segments.sorted { $0.key < $1.key }.map(\.value).joined())
                }
            }
        } catch {
            if failure == nil { failure = error }
            throw failure ?? error
        }
    }

    struct Update {
        let sequence: Int
        let text: String
        let replacement: ClosedRange<Int>?

        func apply(to segments: inout [Int: String]) {
            if let replacement {
                segments = segments.filter { !replacement.contains($0.key) }
            }
            segments[sequence] = text
        }
    }

    private func receive() async throws -> (finished: Bool, segment: Update?) {
        let message: URLSessionWebSocketTask.Message
        do { message = try await socket.receive() }
        catch { throw failure ?? connectionError(error) }
        guard case .string(let json) = message else {
            throw VoiceTextError.message("科大讯飞返回了非预期的消息格式。")
        }
        return try Self.decodeResponse(Data(json.utf8))
    }

    static func decodeResponse(_ data: Data) throws -> (finished: Bool, segment: Update?) {
        let decoder = JSONDecoder()
        let response = try decoder.decode(Response.self, from: data)
        guard response.header.code == 0 else {
            throw VoiceTextError.message("科大讯飞语音识别失败（\(response.header.code)）：\(response.header.message ?? "未知错误")")
        }
        let finished = response.header.status == 2
        guard let result = response.payload?.result, !result.text.isEmpty else { return (finished, nil) }
        guard let text = Data(base64Encoded: result.text) else {
            throw VoiceTextError.message("科大讯飞返回的听写结果无法解码。")
        }
        let transcript = try decoder.decode(Transcript.self, from: text)
        if let code = transcript.ret, code != 0 {
            throw VoiceTextError.message("科大讯飞语音识别失败（\(code)）。")
        }
        var replacement: ClosedRange<Int>?
        if (transcript.pgs ?? result.pgs) == "rpl" {
            guard let range = transcript.rg ?? result.rg, range.count == 2, range[0] <= range[1] else {
                throw VoiceTextError.message("科大讯飞返回的文字修正范围无效。")
            }
            replacement = range[0]...range[1]
        }
        let words = transcript.ws?.compactMap { $0.cw.first?.w }.joined() ?? ""
        return (finished, Update(sequence: transcript.sn ?? result.seq, text: words, replacement: replacement))
    }

    private func watchdog(_ duration: Duration, message: String) -> Task<Void, Never> {
        Task {
            do {
                try await Task.sleep(for: duration)
                try Task.checkCancellation()
                if failure == nil { failure = VoiceTextError.message(message) }
                cancel()
            } catch {}
        }
    }

    private func connectionError(_ error: Error) -> Error {
        if Task.isCancelled { return CancellationError() }
        if let response = socket.response as? HTTPURLResponse, response.statusCode >= 400 {
            return VoiceTextError.message("科大讯飞连接失败（HTTP \(response.statusCode)），请检查密钥和服务开通状态。")
        }
        return VoiceTextError.message("科大讯飞连接异常（\((error as NSError).code)），请检查网络、密钥和服务开通状态。")
    }

    private struct Response: Decodable {
        struct Header: Decodable { let code: Int; let message: String?; let status: Int? }
        struct Payload: Decodable {
            struct Result: Decodable {
                let seq: Int
                let text: String
                let pgs: String?
                let rg: [Int]?
            }
            let result: Result?
        }
        let header: Header
        let payload: Payload?
    }

    private struct Transcript: Decodable {
        struct Segment: Decodable {
            struct Candidate: Decodable { let w: String }
            let cw: [Candidate]
        }
        let ret: Int?
        let sn: Int?
        let pgs: String?
        let rg: [Int]?
        let ws: [Segment]?
    }
}
