import Foundation

actor RealtimePCMSession {
    private let service: Service
    private let model: String
    private let session: URLSession
    private let socket: URLSessionWebSocketTask
    private var receiver: Task<String, Error>?
    private var failure: Error?
    private var finishing = false

    init(service: Service, configuration: ServiceConfiguration, key: String) throws {
        self.service = service
        model = configuration.model
        let request = try service.request(configuration: configuration, key: key)
        let session = NetworkSession.make(resourceTimeout: 240)
        self.session = session
        socket = session.webSocketTask(with: request)
    }

    private var preview: SpeechPreview?

    func start(hotwords: [String], testingConnection: Bool, preview: SpeechPreview? = nil) async throws {
        self.preview = preview
        socket.resume()
        let timeout = watchdog(.seconds(10), message: "连接超时，请检查网络和语音识别配置。")
        defer { timeout.cancel() }

        try await send(.string(service.startMessage(model: model, hotwords: hotwords)))
        try Task.checkCancellation()
        receiver = Task { try await self.receiveTranscript() }

        if testingConnection {
            // Complete a short silent stream to verify both credentials and model access.
            let silence = Data(repeating: 0, count: 6400)
            for _ in 0..<2 {
                try await send(.data(silence))
                try await Task.sleep(for: .milliseconds(200))
            }
            _ = try await endStream()
        }
    }

    func append(_ pcm: Data) async throws {
        let timeout = watchdog(.seconds(5), message: "音频发送超时，请检查网络后重试。")
        defer { timeout.cancel() }
        try await send(.data(pcm))
    }

    func finish() async throws -> ASRResult {
        let timeout = watchdog(.seconds(30), message: "最终识别结果等待超时。")
        defer { timeout.cancel() }
        let text = try await endStream()
        return .init(text: try ASRRequests.validatedText(text), provider: service.provider, model: model)
    }

    func cancel() {
        receiver?.cancel()
        receiver = nil
        socket.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }

    private func endStream() async throws -> String {
        if let failure { throw failure }
        guard let receiver else { throw CancellationError() }
        finishing = true
        try await send(.string(service.finishMessage))
        return try await receiver.value
    }

    private func send(_ message: URLSessionWebSocketTask.Message) async throws {
        if let failure { throw failure }
        do { try await socket.send(message) }
        catch { throw failure ?? connectionError(error) }
    }

    private func receiveTranscript() async throws -> String {
        var text = ""
        var sentenceError: VoiceTextError?
        do {
            while true {
                let update = try await receive()
                text += update.text
                await preview?(text + update.interim)
                if let error = update.sentenceError { sentenceError = error }
                if update.finished {
                    if text.isEmpty, let sentenceError { throw sentenceError }
                    return text
                }
            }
        } catch {
            if let failure { throw failure }
            failure = error
            throw error
        }
    }

    private func receive() async throws -> Service.Update {
        let message: URLSessionWebSocketTask.Message
        do { message = try await socket.receive() }
        catch {
            if let failure { throw failure }
            try Task.checkCancellation()
            // Baidu signals completion of the whole stream through the closing handshake.
            if service == .baidu, finishing, socket.closeCode == .normalClosure {
                return .init(finished: true)
            }
            throw connectionError(error)
        }
        guard case .string(let json) = message else {
            throw VoiceTextError.message("\(service.provider.title)返回了非预期的消息格式。")
        }
        return try service.decode(json)
    }

    private func watchdog(_ duration: Duration, message: String) -> Task<Void, Never> {
        Task {
            do {
                try await Task.sleep(for: duration)
                try Task.checkCancellation()
                if failure == nil { failure = VoiceTextError.message("\(service.provider.title)\(message)") }
                cancel()
            } catch {}
        }
    }

    private func connectionError(_ error: Error) -> Error {
        if Task.isCancelled { return CancellationError() }
        if let response = socket.response as? HTTPURLResponse, !(200..<300).contains(response.statusCode),
           response.statusCode != 101 {
            return VoiceTextError.message("\(service.provider.title)连接失败（HTTP \(response.statusCode)），请检查密钥和服务开通状态。")
        }
        return VoiceTextError.message("\(service.provider.title)连接异常（\((error as NSError).code)），请检查网络、密钥和服务开通状态。")
    }
}

extension RealtimePCMSession {
    enum Service {
        case baidu, soniox

        var provider: ASRProvider { self == .baidu ? .baidu : .soniox }

        func request(configuration: ServiceConfiguration, key: String) throws -> URLRequest {
            var url = try configuration.url(streaming: true)
            if self == .baidu {
                url = url.appending(queryItems: [.init(name: "sn", value: UUID().uuidString)])
            }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            return request
        }

        func startMessage(model: String, hotwords: [String]) throws -> String {
            let body: [String: Any]
            switch self {
            case .baidu:
                body = ["type": "START", "data": ["model": model, "format": "pcm", "sample": 16000]]
            case .soniox:
                var configuration: [String: Any] = ["model": model, "audio_format": "pcm_s16le",
                                                    "sample_rate": 16000, "num_channels": 1]
                if !hotwords.isEmpty { configuration["context"] = ["terms": hotwords] }
                body = configuration
            }
            return String(decoding: try JSONSerialization.data(withJSONObject: body), as: UTF8.self)
        }

        var finishMessage: String {
            switch self {
            case .baidu: return #"{"type":"FINISH"}"#
            case .soniox: return ""
            }
        }

        struct Update {
            var text = ""
            var interim = ""
            var finished = false
            var sentenceError: VoiceTextError? = nil
        }

        func decode(_ json: String) throws -> Update {
            let data = Data(json.utf8)
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            switch self {
            case .baidu:
                let response = try decoder.decode(BaiduResponse.self, from: data)
                switch response.errNo {
                case 0:
                    let value = response.result ?? ""
                    return .init(text: response.type == "FIN_TEXT" ? value : "",
                                 interim: response.type == "MID_TEXT" ? value : "")
                case -3005: return .init() // Invalid audio for one sentence, including the silent probe.
                case -3003, -3013:
                    return .init(sentenceError: serviceError(code: response.errNo, message: response.errMsg))
                default:
                    throw serviceError(code: response.errNo, message: response.errMsg)
                }
            case .soniox:
                let response = try decoder.decode(SonioxResponse.self, from: data)
                if let code = response.errorCode {
                    throw serviceError(code: code, message: response.errorMessage)
                }
                var update = Update(finished: response.finished == true)
                for token in response.tokens ?? [] where token.text != "<end>" && token.text != "<fin>" {
                    if token.isFinal { update.text += token.text }
                    else { update.interim += token.text }
                }
                return update
            }
        }

        private func serviceError(code: Int, message: String?) -> VoiceTextError {
            .message("\(provider.title)语音识别失败（\(code)）\(message.map { "，\($0)" } ?? "。")")
        }

        private struct BaiduResponse: Decodable {
            let type: String?
            let result: String?
            let errNo: Int
            let errMsg: String?
        }

        private struct SonioxResponse: Decodable {
            let tokens: [Token]?
            let finished: Bool?
            let errorCode: Int?
            let errorMessage: String?

            struct Token: Decodable {
                let text: String
                let isFinal: Bool
            }
        }
    }
}
