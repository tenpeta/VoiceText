import XCTest
import AVFoundation
import AppKit
@testable import VoiceTextCore

final class VoiceTextCoreTests: XCTestCase {
    func testCleanupDisablesThinkingForAllModels() throws {
        for model in ["doubao-seed-evolving", "other-model"] {
            let data = try ASRRequests.cleanupBody("嗯，我同意。", model: model)
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(body["model"] as? String, model)
            XCTAssertEqual(body["thinking"] as? [String: String], ["type": "disabled"])
        }
    }

    func testCleanupRetriesWithoutRejectedThinkingParameter() async throws {
        let url = URL(string: "https://example.com")!
        var bodies = [[String: Any]]()
        let text = try await ASRRequests.cleanup("嗯，我同意。", model: "other-model") { data in
            bodies.append(try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any]))
            let first = bodies.count == 1
            let reply = first ? #"{"error":{"message":"Unknown parameter: thinking"}}"#
                              : #"{"choices":[{"message":{"content":"我同意。"}}]}"#
            return (Data(reply.utf8), HTTPURLResponse(url: url, statusCode: first ? 400 : 200,
                                                      httpVersion: nil, headerFields: nil)!)
        }
        XCTAssertEqual(text, "我同意。")
        XCTAssertEqual(bodies.count, 2)
        XCTAssertNotNil(bodies.first?["thinking"])
        XCTAssertNil(bodies.last?["thinking"])
    }

    func testVoiceMeterRangeAndResponse() {
        XCTAssertEqual(VoiceMeter.level(meanSquare: 0), 0)
        XCTAssertEqual(VoiceMeter.level(meanSquare: 0.001), 25.0 / 45, accuracy: 0.001)
        XCTAssertEqual(VoiceMeter.level(meanSquare: 0.1), 1)
        var meter = VoiceMeter()
        for _ in 0..<3 { meter.advance(level: 1, seconds: 0.01) }
        XCTAssertEqual(meter.amplitude, 0.18, accuracy: 0.02)
        for _ in 0..<60 { meter.advance(level: 1, seconds: 0.01) }
        XCTAssertGreaterThan(meter.amplitude, 0.99)
        for _ in 0..<14 { meter.advance(level: 0, seconds: 0.01) }
        XCTAssertEqual(meter.amplitude, 0.42, accuracy: 0.04)
        for _ in 0..<100 { meter.advance(level: 0, seconds: 0.01) }
        XCTAssertEqual(meter.amplitude, 0)
    }

    @MainActor
    func testClipboardFallbackLimits() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let large = String(repeating: "a", count: SelectionCopy.byteLimit)
        for type in [NSPasteboard.PasteboardType.png, .html] {
            board.clearContents()
            let item = NSPasteboardItem()
            item.setString("原文", forType: .string)
            item.setData(type == .png ? Data([1]) : Data(large.utf8), forType: type)
            XCTAssertTrue(board.writeObjects([item]))
            let before = board.changeCount
            let result = try await SelectionCopy.read(from: board, selection: CFRange(location: 0, length: 4), stillFocused: { true }) { XCTFail() }
            XCTAssertNil(result)
            XCTAssertEqual(board.changeCount, before)
        }
        board.clearContents()
        board.setString("原文", forType: .string)
        let result = try await SelectionCopy.read(from: board, selection: CFRange(location: 0, length: 4), stillFocused: { true }) {
            board.clearContents()
            board.setString(large + "a", forType: .string)
        }
        XCTAssertNil(result)
        XCTAssertEqual(board.string(forType: .string), "原文")
    }

    @MainActor
    func testSelectionCopyOnlyReturnsNewTextAndRestoresClipboard() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let original = NSPasteboardItem()
        original.setString("旧内容", forType: .string)
        original.setString("<b>旧内容</b>", forType: .html)
        let token = NSPasteboard.PasteboardType("org.chromium.internal.source-rfh-token")
        let source = NSPasteboard.PasteboardType("org.chromium.source-url")
        let custom = NSPasteboard.PasteboardType("org.chromium.web-custom-data")
        original.setData(Data([1, 0, 255]), forType: custom)
        original.setData(Data([0, 255, 1]), forType: token)
        original.setString("https://example.com", forType: source)
        XCTAssertTrue(board.writeObjects([original]))
        let before = board.changeCount
        let empty = try await SelectionCopy.read(from: board, selection: CFRange(location: 3, length: 0),
                                                 stillFocused: { true }) { XCTFail("空选区不应触发复制") }
        XCTAssertNil(empty)
        XCTAssertEqual(board.changeCount, before)
        let missing = try await SelectionCopy.read(from: board, selection: nil, stillFocused: { true }) {}
        XCTAssertNil(missing)
        let rewritten = try await SelectionCopy.read(from: board, selection: nil, stillFocused: { true }) {
            board.clearContents()
            board.setString("旧内容", forType: .string)
        }
        XCTAssertNil(rewritten)
        let selected = try await SelectionCopy.read(from: board, selection: nil, stillFocused: { true }) {
            board.clearContents()
            board.setString("网页选区", forType: .string)
        }
        XCTAssertEqual(selected, "网页选区")
        XCTAssertEqual(board.string(forType: .string), "旧内容")
        XCTAssertEqual(board.string(forType: .html), "<b>旧内容</b>")
        XCTAssertEqual(board.data(forType: custom), Data([1, 0, 255]))
        XCTAssertEqual(board.data(forType: token), Data([0, 255, 1]))
        XCTAssertEqual(board.string(forType: source), "https://example.com")
        let changed = try await SelectionCopy.read(from: board, selection: CFRange(location: 0, length: 4), stillFocused: { true }) {
            board.clearContents()
            board.setString("网页选区", forType: .string)
            board.clearContents()
            board.setString("其他复制", forType: .string)
        }
        XCTAssertNil(changed)
        XCTAssertEqual(board.string(forType: .string), "其他复制")
    }

    func testReadingDoesNotPrefetchWhenPausedOrAhead() {
        XCTAssertFalse(QwenReading.ready(paused: true, queuedFrames: 0))
        XCTAssertFalse(QwenReading.ready(paused: false, queuedFrames: 4 * QwenReading.sampleRate + 1))
        XCTAssertTrue(QwenReading.ready(paused: false, queuedFrames: 4 * QwenReading.sampleRate))
    }

    func testReadingUsesQwen4PCMAndSplitsAtSentences() throws {
        let json = try QwenReading.start(taskID: "read")
        let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        let payload = try XCTUnwrap(object?["payload"] as? [String: Any])
        XCTAssertEqual(payload["model"] as? String, "qwen-audio-4-tts")
        let parameters = try XCTUnwrap(payload["parameters"] as? [String: Any])
        XCTAssertEqual(parameters["format"] as? String, "pcm")
        XCTAssertEqual(parameters["sample_rate"] as? Int, QwenReading.sampleRate)

        let sentence = String(repeating: "文", count: 45) + "。"
        let tail = String(repeating: "👨‍💻", count: 121)
        var parts = ReadingSegments("  " + sentence + tail + "  ")
        XCTAssertEqual(parts.next(), sentence)
        XCTAssertEqual(parts.next(), String(tail.prefix(120)))
        XCTAssertEqual(parts.next(), "👨‍💻")
        XCTAssertNil(parts.next())
        var long = ReadingSegments(String(repeating: "字", count: 10000))
        XCTAssertEqual(long.next()?.count, 60)
        XCTAssertEqual(long.next()?.count, 120)
    }

    func testQwen4VoiceOptionsAndLanguageHints() throws {
        func parameters(_ sound: QwenSound) throws -> [String: Any] {
            let data = Data(try QwenReading.start(taskID: "test", sound: sound).utf8)
            let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
            let payload = try XCTUnwrap(json?["payload"] as? [String: Any])
            return try XCTUnwrap(payload["parameters"] as? [String: Any])
        }
        XCTAssertEqual(Set(QwenVoice.all.map(\.id)).count, 33)
        var sound = QwenSound()
        let defaults = try parameters(sound)
        XCTAssertEqual(defaults["voice"] as? String, "longanhuan_v4")
        XCTAssertNil(defaults["instruction"])
        XCTAssertNil(defaults["language_hints"])
        XCTAssertEqual(try JSONDecoder().decode(QwenSound.Dialect.self, from: Data(#""zh-nb""#.utf8)), .automatic)
        sound.dialect = .cantonese
        XCTAssertEqual(try parameters(sound)["language_hints"] as? [String], ["zh-yue"])
        sound.voiceID = "loongbella_v3.1"
        XCTAssertEqual(sound.voice.id, "longanhuan_v4")
        sound.voiceID = "xunanchuan_v3.1"
        sound.rate = 1.15
        sound.pitch = 0.9
        sound.volume = 65
        sound.style = .custom
        sound.customInstruction = "  语气轻松  "
        let saved = try JSONDecoder().decode(QwenSound.self, from: JSONEncoder().encode(sound))
        let values = try parameters(saved)
        XCTAssertEqual(values["voice"] as? String, "xunanchuan_v4")
        XCTAssertEqual(values["language_hints"] as? [String], ["zh-yue"])
        XCTAssertEqual(values["rate"] as? Double, 1.15)
        XCTAssertEqual(values["pitch"] as? Double, 0.9)
        XCTAssertEqual(values["volume"] as? Int, 65)
        XCTAssertEqual(values["instruction"] as? String, "语气轻松")
    }

    func testDoubaoReadingRequestAndStream() throws {
        let request = try DoubaoReading.request(key: "test-key", text: "测试第一段")
        XCTAssertEqual(request.url?.host, "voice.cn-beijing.volces.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Api-Key"), "test-key")
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        XCTAssertEqual(body?["model_id"] as? String, "doubao-seed-tts-3.0")
        XCTAssertEqual(body?["text"] as? String, "测试第一段")
        let format = body?["output_format"] as? [String: Any]
        XCTAssertEqual(format?["sample_rate"] as? Int, 24000)
        XCTAssertEqual(format?["format"] as? String, "pcm")
        XCTAssertEqual(try DoubaoReading.parse(#"{"event":"ready"}"#), .metadata)
        XCTAssertEqual(try DoubaoReading.parse(#"{"event":"audio","audio":"AQI="}"#), .audio(Data([1,2])))
        XCTAssertEqual(try DoubaoReading.parse(#"{"event":"final","reason":"TTS_STREAM_FINAL_REASON_CLOSED"}"#), .finished)
        XCTAssertThrowsError(try DoubaoReading.parse(#"{"event":"error"}"#))
        XCTAssertThrowsError(try DoubaoReading.parse(#"{"event":"final","reason":"failed"}"#))
    }

    func testSingleModifierShortcutsDistinguishSidesAndFireOnlyOnRelease() throws {
        var tracker = SingleKeyShortcutTracker()
        for code: UInt16 in [54, 55, 56, 60, 58, 61, 59, 62, 63] {
            let mask = try XCTUnwrap(SingleKeyShortcutTracker.modifierMask(for: code))
            let down = try XCTUnwrap(NSEvent.keyEvent(with: .flagsChanged, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: mask), timestamp: 0, windowNumber: 0,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            let up = try XCTUnwrap(NSEvent.keyEvent(with: .flagsChanged, location: .zero,
                modifierFlags: [], timestamp: 1, windowNumber: 0, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
            XCTAssertNil(tracker.releasedKey(for: down))
            XCTAssertEqual(tracker.releasedKey(for: up), code)
            XCTAssertNil(tracker.releasedKey(for: up))
        }
    }

    func testCommandChordDoesNotTriggerReadingOnRelease() throws {
        func command(_ time: TimeInterval, down: Bool) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .flagsChanged, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: down ? 0x100010 : 0), timestamp: time,
                windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 54))
        }
        // Idle: the foreground app handles Command-P. Only modifier events arrive.
        var idle = SingleKeyShortcutTracker()
        XCTAssertNil(idle.releasedKey(for: try command(1, down: true), keyDownCount: 10))
        XCTAssertNil(idle.releasedKey(for: try command(3, down: false), keyDownCount: 11))
        XCTAssertNil(idle.releasedKey(for: try command(4, down: true), keyDownCount: 11))
        XCTAssertEqual(idle.releasedKey(for: try command(5, down: false), keyDownCount: 11), 54)

        for delayed in [false, true] {
            var tracker = SingleKeyShortcutTracker()
            let press = try command(1, down: true)
            if !delayed { XCTAssertNil(tracker.releasedKey(for: press)) }
            tracker.consumeHotKey(at: 2) // Carbon handles Command-P without forwarding P.
            if delayed { XCTAssertNil(tracker.releasedKey(for: press)) }
            XCTAssertNil(tracker.releasedKey(for: try command(3, down: false)))
            XCTAssertNil(tracker.releasedKey(for: try command(4, down: true)))
            XCTAssertEqual(tracker.releasedKey(for: try command(5, down: false)), 54)
        }
    }

    func testModifierShortcutsIgnoreTypingChordsAndSessionChanges() throws {
        func event(_ code: UInt16, _ flags: UInt, type: NSEvent.EventType = .flagsChanged) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero,
                modifierFlags: NSEvent.ModifierFlags(rawValue: flags), timestamp: 0, windowNumber: 0,
                context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code))
        }
        var tracker = SingleKeyShortcutTracker()
        XCTAssertNil(tracker.releasedKey(for: try event(56, 0x20002)))
        XCTAssertNil(tracker.releasedKey(for: try event(0, 0x20002, type: .keyDown)))
        XCTAssertNil(tracker.releasedKey(for: try event(56, 0)))
        // IMK may send only device-independent flags, unlike local AppKit events.
        XCTAssertNil(tracker.releasedKey(for: try event(61, 0x80000)))
        XCTAssertEqual(tracker.releasedKey(for: try event(61, 0)), 61)
        XCTAssertNil(tracker.releasedKey(for: try event(60, 0x20000)))
        XCTAssertEqual(tracker.releasedKey(for: try event(60, 0)), 60)
        // Both Option keys share the same generic flag but have distinct physical flags.
        XCTAssertNil(tracker.releasedKey(for: try event(58, 0x80020)))
        XCTAssertNil(tracker.releasedKey(for: try event(61, 0x80060)))
        XCTAssertNil(tracker.releasedKey(for: try event(58, 0x80040)))
        XCTAssertNil(tracker.releasedKey(for: try event(61, 0)))
        XCTAssertNil(tracker.releasedKey(for: try event(62, 0x42000)))
        tracker.reset()
        XCTAssertNil(tracker.releasedKey(for: try event(62, 0)))
    }

    func testShiftDoesNotSwitchLanguageWhenUsedWithMouse() throws {
        let down = try XCTUnwrap(NSEvent.keyEvent(with: .flagsChanged, location: .zero,
            modifierFlags: .shift, timestamp: 0, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56))
        let up = try XCTUnwrap(NSEvent.keyEvent(with: .flagsChanged, location: .zero,
            modifierFlags: [], timestamp: 1, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56))
        var tracker = SingleKeyShortcutTracker()
        XCTAssertNil(tracker.releasedKey(for: down))
        tracker.cancelShift()
        XCTAssertNil(tracker.releasedKey(for: up))
        XCTAssertNil(tracker.releasedKey(for: down))
        XCTAssertEqual(tracker.releasedKey(for: up), 56)
    }

    func testEmptyTranscriptIsNoSpeechWhileMalformedResponseRemainsAnError() throws {
        let responses = [
            (ASRRequests.chatTranscript, #"{"choices":[{"message":{"content":"  "}}]}"#)
        ]
        for (parse, json) in responses {
            XCTAssertThrowsError(try parse(Data(json.utf8))) {
                XCTAssertEqual($0 as? VoiceTextError, .noSpeech)
            }
            XCTAssertThrowsError(try parse(Data("{}".utf8))) {
                XCTAssertNotEqual($0 as? VoiceTextError, .noSpeech)
            }
        }
    }

    func testVoiceInsertionAcceptsIndependentCaretAndTextEvidence() {
        let original = NSRange(location: 5, length: 2)
        let unavailable = NSRange(location: NSNotFound, length: NSNotFound)
        let text = "你好😀"
        XCTAssertTrue(VoiceInsertionCheck.confirmed(text: text, original: original,
            current: NSRange(location: 9, length: 0), textAtOriginal: nil, textBeforeCaret: nil))
        XCTAssertTrue(VoiceInsertionCheck.confirmed(text: text, original: original,
            current: unavailable, textAtOriginal: text, textBeforeCaret: nil))
        XCTAssertTrue(VoiceInsertionCheck.confirmed(text: text, original: unavailable,
            current: NSRange(location: 9, length: 0), textAtOriginal: nil, textBeforeCaret: text))
        XCTAssertFalse(VoiceInsertionCheck.confirmed(text: text, original: original,
            current: original, textAtOriginal: "旧文字", textBeforeCaret: nil))
        XCTAssertFalse(VoiceInsertionCheck.confirmed(text: text, original: unavailable,
            current: unavailable, textAtOriginal: nil, textBeforeCaret: nil))
    }

    func testLocalCredentialsPersistDeleteAndRestrictAccess() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("credentials.json")
        let store = CredentialStore(file: file)
        XCTAssertEqual(try store.read("asr.doubao"), "")
        try store.save("asr-secret", account: "asr.doubao")
        try store.save("cleanup-secret", account: "cleanup")
        try store.save("dictation", account: "asr.qwen")
        try store.save("reading", account: QwenReading.account)
        XCTAssertEqual(try store.read("asr.qwen"), "dictation")
        try store.save("", account: QwenReading.account)
        XCTAssertEqual(try store.read(QwenReading.account), "")
        XCTAssertEqual(try store.read("asr.qwen"), "dictation")
        XCTAssertEqual(try CredentialStore(file: file).read("asr.doubao"), "asr-secret")
        try store.save("", account: "asr.doubao")
        XCTAssertEqual(try store.read("asr.doubao"), "")
        XCTAssertEqual(try store.read("cleanup"), "cleanup-secret")
        let manager = FileManager.default
        XCTAssertEqual((try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual((try manager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    }

    func testCorruptCredentialsAreNotOverwritten() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("credentials.json")
        let original = Data("not-json".utf8)
        try original.write(to: file)
        let store = CredentialStore(file: file)
        XCTAssertThrowsError(try store.save("replacement", account: "asr.doubao"))
        XCTAssertEqual(try Data(contentsOf: file), original)
    }

    func testDoubaoHandshakeErrorsExplainAuthenticationAndPreserveCancellation() throws {
        let url = try ServiceConfiguration.preset(.doubao).url(streaming: true)
        for status in [401, 403, 404, 429, 500] {
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            let error = DoubaoWebSocket.connectionFailure(URLError(.badServerResponse), response: response)
            XCTAssertThrowsError(try ASRRequests.check(response)) { expected in
                XCTAssertEqual(error.localizedDescription, expected.localizedDescription)
            }
        }
        let error = DoubaoWebSocket.connectionFailure(URLError(.badServerResponse), response: nil)
        XCTAssertTrue(error.localizedDescription.contains("密钥"))
        XCTAssertTrue(DoubaoWebSocket.connectionFailure(CancellationError(), response: nil) is CancellationError)
    }

    func testUTF8OffsetsBecomeCocoaRanges() {
        let text = "中😀e\u{301}文"
        XCTAssertEqual(TextOffsets.utf16Offset(3, in: text), 1)
        XCTAssertEqual(TextOffsets.utf16Offset(7, in: text), 3)
        XCTAssertEqual(TextOffsets.utf16Offset(text.utf8.count, in: text), text.utf16.count)
        XCTAssertEqual(TextOffsets.utf16Offset(-5, in: text), 0)
        XCTAssertEqual(TextOffsets.utf16Offset(999, in: text), text.utf16.count)
    }

    func testDoubao2APIKeyAuthentication() throws {
        let config = ServiceConfiguration.preset(.doubao)
        let request = try DoubaoSession.makeRequest(configuration: config, key: "api-key")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Api-Resource-Id"), "volc.seedasr.sauc.duration")
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Api-Key"), "api-key")
        XCTAssertThrowsError(try DoubaoSession.makeRequest(configuration: .init(endpoint: ASRProvider.doubao.defaultEndpoint, model: "invalid"), key: "key"))
    }

    func testDoubaoPacketsUseGzipAndExplicitFinalFlag() throws {
        let pcm = Data(repeating: 0x17, count: 6400)
        let frame = try DoubaoProtocol.audio(pcm, final: true)
        XCTAssertEqual(Array(frame.prefix(4)), [0x11, 0x22, 0x01, 0])
        var cursor = 4
        XCTAssertEqual(try frame.readUInt32(at: &cursor), UInt32(frame.count - 8))
        XCTAssertEqual(try DoubaoProtocol.gunzip(frame.subdata(in: 8..<frame.count)), pcm)
        let request = try DoubaoProtocol.request()
        let body = try DoubaoProtocol.gunzip(request.subdata(in: 8..<request.count))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let audio = try XCTUnwrap(json["audio"] as? [String: Any])
        XCTAssertEqual(audio["rate"] as? Int, 16000)
        XCTAssertEqual((json["request"] as? [String: Any])?["model_name"] as? String, "bigmodel")
        XCTAssertEqual((json["request"] as? [String: Any])?["enable_ddc"] as? Bool, false)

        let polishedRequest = try DoubaoProtocol.request(polish: true)
        let polishedBody = try DoubaoProtocol.gunzip(Data(polishedRequest.dropFirst(8)))
        let polishedJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: polishedBody) as? [String: Any])
        XCTAssertEqual((polishedJSON["request"] as? [String: Any])?["enable_ddc"] as? Bool, true)
    }

    func testDoubaoResponsesAreSnapshotsAndRecognizeLastPacket() throws {
        let interim = try response(text: "你好", final: false)
        let final = try response(text: "你好世界。", final: true)
        XCTAssertEqual(try DoubaoProtocol.parse(interim), .init(text: "你好", final: false))
        XCTAssertEqual(try DoubaoProtocol.parse(final), .init(text: "你好世界。", final: true))
        for count in [0, 3, 7, final.count - 1] { XCTAssertThrowsError(try DoubaoProtocol.parse(Data(final.prefix(count)))) }
        var error = Data([0x11, 0xf0, 0x10, 0]); error.appendUInt32(45000001); error.appendUInt32(0)
        XCTAssertThrowsError(try DoubaoProtocol.parse(error))
        XCTAssertThrowsError(try DoubaoProtocol.gunzip(Data("bad gzip".utf8)))
    }

    func testTencentSignsPCMRequest() throws {
        let url = try TencentSession.signedURL(configuration: .preset(.tencent), appID: "123456",
                                               secretID: "TestID", secretKey: "test-key",
                                               timestamp: 1700000000, nonce: 42, voiceID: "voice-test")
        XCTAssertEqual(url.absoluteString, "wss://asr.cloud.tencent.com/asr/v2/123456?engine_model_type=Hy-ASR&expired=1700000600&nonce=42&secretid=TestID&timestamp=1700000000&voice_format=1&voice_id=voice-test&signature=9Um%2BwpIxHMBKSBSfMy08B%2BBAG%2Fg%3D")
    }

    func testXunfeiSignsRequestAndUsesDefaultRecognitionParameters() throws {
        let configuration = ServiceConfiguration.preset(.xunfei)
        let url = try XunfeiSession.signedURL(configuration: configuration,
                                             credentials: .init(apiKey: "test-key", apiSecret: "test-secret"),
                                             date: Date(timeIntervalSince1970: 1700000000))
        XCTAssertEqual(url.path, "/v1")
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "host" }?.value, "iat.cn-huabei-1.xf-yun.com")
        XCTAssertEqual(items.first { $0.name == "date" }?.value, "Tue, 14 Nov 2023 22:13:20 GMT")
        let encoded = try XCTUnwrap(items.first { $0.name == "authorization" }?.value)
        let authorization = try XCTUnwrap(Data(base64Encoded: encoded))
        XCTAssertEqual(String(decoding: authorization, as: UTF8.self),
                       #"api_key="test-key", algorithm="hmac-sha256", headers="host date request-line", signature="RRZ8e71v6O6qh73c64bXGCZNFwDITgM1dJlb56Br6uY=""#)

        let oversized = String(repeating: "词", count: 700)
        let hotwords = SpeechHotwords("Codex\n\(oversized)\n项目名", provider: .xunfei)
        XCTAssertEqual(hotwords.words, ["Codex", "项目名"])
        XCTAssertEqual(hotwords.skippedCount, 1)
        let context = try SpeechHotwords.xunfeiContext(hotwords.words)
        for status in 0...2 {
            let audio = status == 2 ? Data() : Data([1, 2])
            let frame = try XunfeiSession.audioFrame(audio, status: status, sequence: status + 1,
                                                    appID: "app", model: configuration.model, context: context)
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(frame.utf8)) as? [String: Any])
            let payload = try XCTUnwrap(json["payload"] as? [String: [String: Any]])
            XCTAssertEqual(payload["audio"]?["status"] as? Int, status)
            XCTAssertEqual(payload["audio"]?["seq"] as? Int, status + 1)
            XCTAssertEqual(payload["audio"]?["audio"] as? String, audio.base64EncodedString())
            if status == 0 {
                let iat = try XCTUnwrap((json["parameter"] as? [String: [String: Any]])?["iat"])
                XCTAssertEqual(Set(iat.keys), ["domain", "language", "accent", "result", "bos", "eos", "context"])
                XCTAssertEqual(iat["bos"] as? Int, 60_000)
                XCTAssertEqual(iat["eos"] as? Int, 60_000)
                XCTAssertEqual(iat["domain"] as? String, "spark_asr_v2")
                XCTAssertEqual(iat["context"] as? String, context)
            } else {
                XCTAssertNil(json["parameter"])
            }
        }
    }

    func testQwenPolishModes() throws {
        for mode in QwenPolishOptions.Mode.allCases {
            for enabled in [false, true] {
                let options = QwenPolishOptions(mode: mode, prompt: "  保留原话  ")
                let body = try ASRRequests.qwenStart(taskID: "test", model: ASRProvider.qwen.defaultModel,
                                                     polish: enabled, options: options, hotwords: [])
                let json = try JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
                let payload = json?["payload"] as? [String: Any]
                let params = try XCTUnwrap(payload?["parameters"] as? [String: Any])
                XCTAssertEqual(params["max_sentence_silence"] as? Int, 1200)
                XCTAssertEqual(params["smooth_level"] as? Int, enabled && mode.rawValue > 0 ? mode.rawValue : nil)
                XCTAssertEqual(params["smooth_prompt"] as? String, enabled && mode == .custom ? "保留原话" : nil)
            }
        }
    }

    func testPreviewRequestFlags() throws {
        let frame = try XunfeiSession.audioFrame(Data(), status: 0, sequence: 1, appID: "app",
                                                 model: ASRProvider.xunfei.defaultModel, context: nil, preview: true)
        let request = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(frame.utf8)) as? [String: Any])
        let parameters = try XCTUnwrap(request["parameter"] as? [String: [String: Any]])
        XCTAssertEqual(parameters["iat"]?["dwa"] as? String, "wpgs")
        let command = try ASRRequests.qwenStart(taskID: "test", model: ASRProvider.qwen.defaultModel,
                                                polish: false, hotwords: [], preview: false)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(command.utf8)) as? [String: Any])
        let payload = try XCTUnwrap(json["payload"] as? [String: Any])
        XCTAssertEqual((payload["parameters"] as? [String: Any])?["intermediate_result_enabled"] as? Bool, false)
    }

    func testXunfeiDecodesFinalTranscriptAndReportsServiceErrors() throws {
        func response(_ text: String) -> Data {
            let encoded = Data(text.utf8).base64EncodedString()
            return Data(#"{"header":{"code":0,"status":2},"payload":{"result":{"seq":8,"text":"\#(encoded)"}}}"#.utf8)
        }
        let revision = try XunfeiSession.decodeResponse(response(#"{"sn":4,"pgs":"rpl","rg":[2,3],"ws":[{"cw":[{"w":"世界"}]}]}"#))
        var segments = [1: "你好", 2: "世", 3: "界面"]
        try XCTUnwrap(revision.segment).apply(to: &segments)
        XCTAssertEqual(segments, [1: "你好", 4: "世界"])
        let result = try XunfeiSession.decodeResponse(response(#"{"sn":3,"ws":[{"cw":[{"w":"你好"}]},{"cw":[{"w":"，"}]},{"cw":[{"w":"Codex"}]}]}"#))
        XCTAssertTrue(result.finished)
        XCTAssertEqual(result.segment?.sequence, 3)
        XCTAssertEqual(result.segment?.text, "你好，Codex")
        XCTAssertThrowsError(try XunfeiSession.decodeResponse(response(#"{"ret":10005}"#)))
        XCTAssertThrowsError(try XunfeiSession.decodeResponse(Data(#"{"header":{"code":10005,"message":"error"}}"#.utf8)))
    }

    func testQwenBeijingConfigurationAndWebSocketRequest() throws {
        let configuration = try ASRProvider.qwenConfiguration(workspaceID: " ws-example ")
        XCTAssertEqual(try configuration.url(streaming: true).absoluteString,
                       "wss://ws-example.cn-beijing.maas.aliyuncs.com/api-ws/v1/inference")
        XCTAssertThrowsError(try ASRProvider.qwenConfiguration(workspaceID: ""))
        for polish in [false, true] {
            let body = try ASRRequests.qwenStart(taskID: "example", model: configuration.model, polish: polish, hotwords: [])
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any])
            XCTAssertEqual(json["header"] as? [String: String],
                           ["action": "run-task", "task_id": "example", "streaming": "duplex"])
            let payload = try XCTUnwrap(json["payload"] as? [String: Any])
            XCTAssertEqual(payload["model"] as? String, "qwen-audio-4-asr-streaming")
            let parameters = try XCTUnwrap(payload["parameters"] as? [String: Any])
            XCTAssertEqual(parameters["format"] as? String, "pcm")
            XCTAssertEqual(parameters["sample_rate"] as? Int, 16000)
            XCTAssertEqual(parameters["intermediate_result_enabled"] as? Bool, true)
            XCTAssertEqual(parameters["disfluency_removal_enabled"] as? Bool, polish)
        }
        XCTAssertEqual(try ASRRequests.chatTranscript(Data(#"{"choices":[{"message":{"content":"完成。"}}]}"#.utf8)), "完成。")
        XCTAssertThrowsError(try ServiceConfiguration(endpoint: "http://example.com", model: "m").url())
        XCTAssertThrowsError(try ServiceConfiguration(endpoint: "https://key@example.com", model: "m").url())
        XCTAssertEqual(try ServiceConfiguration.preset(.doubao).url(streaming: true).scheme, "wss")
    }

    func testSharedHotwordsInAllRecognitionRequests() throws {
        let text = " Codex \r\n语音识别\nCodex\n\nC++\nClaude Code"
        let hotwords = SpeechHotwords(text, provider: .doubao)
        XCTAssertEqual(hotwords.words, ["Codex", "语音识别", "C++", "Claude Code"])
        XCTAssertEqual(hotwords.skippedCount, 0)
        let qwenHotwords = SpeechHotwords(text, provider: .qwen)
        XCTAssertEqual(qwenHotwords.words, hotwords.words)
        let tencentHotwords = SpeechHotwords(text + "\nbad,word\nbad|word\n一二三四五六七八九十甲", provider: .tencent)
        XCTAssertEqual(tencentHotwords.words, ["Codex", "语音识别", "C++"])
        XCTAssertEqual(tencentHotwords.skippedCount, 4)

        let frame = try DoubaoProtocol.request(hotwords: hotwords.words)
        let body = try DoubaoProtocol.gunzip(Data(frame.dropFirst(8)))
        let doubao = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let request = try XCTUnwrap(doubao["request"] as? [String: Any])
        let corpus = try XCTUnwrap(request["corpus"] as? [String: String])
        let context = try XCTUnwrap(corpus["context"])
        let decoded = try JSONSerialization.jsonObject(with: Data(context.utf8)) as? [String: [[String: String]]]
        XCTAssertEqual(decoded?["hotwords"]?.compactMap { $0["word"] }, hotwords.words)

        let qwenBody = try ASRRequests.qwenStart(taskID: "example", model: ASRProvider.qwen.defaultModel,
                                                 polish: true, hotwords: qwenHotwords.words)
        let qwen = try JSONSerialization.jsonObject(with: Data(qwenBody.utf8)) as? [String: Any]
        let payload = qwen?["payload"] as? [String: Any]
        let parameters = payload?["parameters"] as? [String: Any]
        XCTAssertEqual(parameters?["disfluency_removal_enabled"] as? Bool, true)
        XCTAssertEqual(parameters?["vocabulary"] as? [String: Int], ["Codex": 4, "语音识别": 4, "C++": 4, "Claude Code": 4])

        let url = try TencentSession.signedURL(configuration: .preset(.tencent), appID: "123456",
                                              secretID: "TestID", secretKey: "test-key", hotwords: tencentHotwords.words,
                                              timestamp: 1700000000, nonce: 42, voiceID: "voice-test")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first { $0.name == "hotword_list" }?.value, "Codex|5,语音识别|5,C++|5")
        XCTAssertTrue(url.absoluteString.contains("C%2B%2B"))
        XCTAssertEqual(items?.first { $0.name == "signature" }?.value, "nQs+jaWjLeoPwitIv+Dm+Hk+QHE=")
    }

    func testBaiduRealtimeFramesDistinguishSentenceResultsFromStreamCompletion() throws {
        let service = RealtimePCMSession.Service.baidu
        let configuration = ServiceConfiguration.preset(.baidu)
        let request = try service.request(configuration: configuration, key: "example-key")
        XCTAssertEqual(request.url?.host, "aip.baidubce.com")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-key")
        let hotwords = SpeechHotwords("Codex", provider: .baidu)
        XCTAssertTrue(hotwords.words.isEmpty)
        let start = try service.startMessage(model: configuration.model, hotwords: hotwords.words)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(start.utf8)) as? [String: Any])
        let parameters = try XCTUnwrap(body["data"] as? [String: Any])
        XCTAssertEqual(body["type"] as? String, "START")
        XCTAssertEqual(parameters["model"] as? String, "qianfan-asr-v1")
        XCTAssertEqual(parameters["format"] as? String, "pcm")
        XCTAssertEqual(parameters["sample"] as? Int, 16000)
        XCTAssertEqual(service.finishMessage, #"{"type":"FINISH"}"#)

        let interim = try service.decode(#"{"type":"MID_TEXT","err_no":0,"result":"语音"}"#)
        XCTAssertTrue(interim.text.isEmpty)
        XCTAssertEqual(interim.interim, "语音")
        let sentence = try service.decode(#"{"type":"FIN_TEXT","err_no":0,"result":"语音识别。"}"#)
        XCTAssertEqual(sentence.text, "语音识别。")
        XCTAssertFalse(sentence.finished)
        XCTAssertNil(try service.decode(#"{"type":"FIN_TEXT","err_no":-3005}"#).sentenceError)
        XCTAssertNotNil(try service.decode(#"{"type":"FIN_TEXT","err_no":-3013}"#).sentenceError)
        XCTAssertThrowsError(try service.decode(#"{"type":"FIN_TEXT","err_no":-3004}"#))
    }

    func testSonioxRealtimeFramesSendHotwordsAndKeepOnlyFinalTokens() throws {
        let service = RealtimePCMSession.Service.soniox
        let configuration = ServiceConfiguration.preset(.soniox)
        let request = try service.request(configuration: configuration, key: "example-key")
        XCTAssertEqual(request.url?.absoluteString, "wss://stt-rt.soniox.com/transcribe-websocket")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer example-key")
        let hotwords = SpeechHotwords("Codex\nClaude Code", provider: .soniox)
        let start = try service.startMessage(model: configuration.model, hotwords: hotwords.words)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(start.utf8)) as? [String: Any])
        XCTAssertEqual(body["model"] as? String, "stt-rt-v6")
        XCTAssertEqual(body["audio_format"] as? String, "pcm_s16le")
        XCTAssertEqual(body["sample_rate"] as? Int, 16000)
        XCTAssertEqual(body["num_channels"] as? Int, 1)
        XCTAssertEqual(body["context"] as? [String: [String]], ["terms": ["Codex", "Claude Code"]])
        XCTAssertEqual(service.finishMessage, "")

        let result = try service.decode("""
            {"finished":true,"tokens":[{"text":"你好","is_final":true},{"text":" Codex","is_final":true},
                {"text":"<end>","is_final":true},{"text":"<fin>","is_final":true},{"text":"未确认","is_final":false}]}
            """)
        XCTAssertEqual(result.text, "你好 Codex")
        XCTAssertEqual(result.interim, "未确认")
        XCTAssertTrue(result.finished)
        XCTAssertThrowsError(try service.decode(#"{"error_code":401,"error_message":"Invalid API key"}"#))
    }

    func testWAVHeaderLengthAndCleanup() throws {
        let wave = try WAVFile()
        let url = wave.url
        try wave.append(Data(repeating: 1, count: 32000))
        try wave.finish(); try wave.finish()
        let data = try Data(contentsOf: url)
        XCTAssertEqual(data.count, 32044)
        XCTAssertEqual(String(data: data.prefix(4), encoding: .ascii), "RIFF")
        XCTAssertEqual(Array(data[24..<28]), [0x80, 0x3e, 0, 0])
        XCTAssertEqual(Array(data[40..<44]), [0, 0x7d, 0, 0])
        wave.remove(); XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testHardwareFormatConversionAndFinalTailWithoutMicrophone() async throws {
        let sourceFormat = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, channels: 2, interleaved: false))
        let target = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true))
        let converter = try XCTUnwrap(AVAudioConverter(from: sourceFormat, to: target))
        let source = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: 48000))
        source.frameLength = 48000
        let channels = try XCTUnwrap(source.floatChannelData)
        for channel in 0..<2 {
            for sample in 0..<48000 { channels[channel][sample] = Float(sin(Double(sample) * 2 * .pi * 440 / 48000)) * 0.2 }
        }
        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .bufferingOldest(25))
        let processor = AudioProcessor(converter: converter, format: target, continuation: continuation)
        processor.push(source)
        await processor.finish()
        var bytes = Data()
        var sizes: [Int] = []
        for try await packet in stream { bytes.append(packet); sizes.append(packet.count) }
        XCTAssertEqual(bytes.count, 32000, accuracy: 64)
        XCTAssertTrue(sizes.dropLast().allSatisfy { $0 == 6400 })
        XCTAssertTrue(bytes.contains { $0 != 0 })
    }

    func testStreamingSessionOnlyCompletesAfterFinalAndSendsOneEndPacket() async throws {
        let transport = MockDoubaoTransport()
        let session = DoubaoSession(configuration: .preset(.doubao), key: "test-only", makeTransport: { _ in transport })
        try await session.start()
        try await session.append(Data(repeating: 1, count: 6400))
        try await session.append(Data(repeating: 2, count: 6400))
        let result = try await session.finish()
        XCTAssertEqual(result.text, "你好世界。")
        XCTAssertEqual(transport.audioFlags, [0, 2])
        do { _ = try await session.finish(); XCTFail("finish must not emit a second result") } catch {}
        XCTAssertEqual(transport.audioFlags, [0, 2])
        XCTAssertTrue(transport.closed)
    }

    func testCancelUnblocksFinalWaitAndNeverRestartsOldSession() async throws {
        let transport = MockDoubaoTransport(autoFinal: false)
        let endSent = expectation(description: "end packet sent")
        transport.onFinal = { endSent.fulfill() }
        let session = DoubaoSession(configuration: .preset(.doubao), key: "test-only", makeTransport: { _ in transport })
        try await session.start(); try await session.append(Data(repeating: 1, count: 6400))
        let waiting = Task { try await session.finish() }
        await fulfillment(of: [endSent], timeout: 2)
        await session.cancel()
        do { _ = try await waiting.value; XCTFail("cancelled final must not be returned") }
        catch { XCTAssertTrue(error is CancellationError) }
        do { try await session.start(); XCTFail("cancelled session must not restart") } catch {}
        XCTAssertTrue(transport.closed)
    }

    func testFinalTimeoutClosesConnection() async throws {
        let transport = MockDoubaoTransport(autoFinal: false)
        let session = DoubaoSession(configuration: .preset(.doubao), key: "test-only", finalTimeout: .milliseconds(20), makeTransport: { _ in transport })
        try await session.start(); try await session.append(Data(repeating: 1, count: 6400))
        do { _ = try await session.finish(); XCTFail("missing final must time out") }
        catch { XCTAssertTrue(error.localizedDescription.contains("超时")) }
        XCTAssertTrue(transport.closed)
    }

    func testBlockedAudioSendTimesOutWhileRecording() async throws {
        let transport = MockDoubaoTransport(blockAudio: true)
        let session = DoubaoSession(configuration: .preset(.doubao), key: "test-only", sendTimeout: .milliseconds(20), makeTransport: { _ in transport })
        try await session.start()
        try await session.append(Data(repeating: 1, count: 6400))
        do { try await session.append(Data(repeating: 2, count: 6400)); XCTFail("blocked audio must not wait indefinitely") }
        catch { XCTAssertTrue(error.localizedDescription.contains("发送超时")) }
        XCTAssertTrue(transport.closed)
    }

    func testHistoryPersistsRawAndFinalWithPagination() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("history.sqlite")
        let first = HistoryStore(url: url)
        let id = try await first.insert(.init(text: "原始转写", provider: .doubao, model: "volc.seedasr.sauc.duration"))
        try await first.update(id: id, finalText: "整理后的文本。")
        for i in 0..<34 { _ = try await first.insert(.init(text: "记录 \(i)", provider: .qwen, model: ASRProvider.qwen.defaultModel)) }
        let reopened = HistoryStore(url: url)
        let page1 = try await reopened.page(limit: 30)
        let page2 = try await reopened.page(offset: 30, limit: 30)
        XCTAssertEqual(page1.count, 30); XCTAssertEqual(page2.count, 5)
        let original = try XCTUnwrap(page2.first { $0.id == id })
        XCTAssertEqual(original.rawText, "原始转写"); XCTAssertEqual(original.finalText, "整理后的文本。")
        try await reopened.delete(id: id)
        let remaining = try await reopened.page(offset: 30)
        XCTAssertEqual(remaining.count, 4)
        try await reopened.clear()
        let empty = try await reopened.page(); XCTAssertTrue(empty.isEmpty)
    }

    private func response(text: String, final: Bool) throws -> Data {
        let body = try DoubaoProtocol.gzip(JSONSerialization.data(withJSONObject: ["result": ["text": text]]))
        var data = Data([0x11, final ? 0x93 : 0x91, 0x11, 0])
        data.appendUInt32(final ? UInt32.max : 1); data.appendUInt32(UInt32(body.count)); data.append(body)
        return data
    }
}

private final class MockDoubaoTransport: DoubaoTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var inbox: [Data] = []
    private var pending: CheckedContinuation<Data, Error>?
    private var pendingSend: CheckedContinuation<Void, Error>?
    private var flags: [UInt8] = []
    private var isClosed = false
    private let autoFinal: Bool
    private let blockAudio: Bool
    var onFinal: (() -> Void)?
    var audioFlags: [UInt8] { lock.withLock { flags } }
    var closed: Bool { lock.withLock { isClosed } }
    init(autoFinal: Bool = true, blockAudio: Bool = false) { self.autoFinal = autoFinal; self.blockAudio = blockAudio }
    func connect() async throws {}
    func send(_ data: Data) async throws {
        guard data[1] >> 4 == 2 else { return }
        let final = data[1] & 2 != 0
        lock.withLock { flags.append(data[1] & 15) }
        if blockAudio && !final {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if isClosed { lock.unlock(); continuation.resume(throwing: CancellationError()) }
                else { pendingSend = continuation; lock.unlock() }
            }
        }
        if final { onFinal?() }
        if !final || autoFinal {
            let body = try DoubaoProtocol.gzip(JSONSerialization.data(withJSONObject: ["result": ["text": final ? "你好世界。" : "你好"]]))
            var response = Data([0x11, final ? 0x93 : 0x91, 0x11, 0])
            response.appendUInt32(final ? UInt32.max : 1); response.appendUInt32(UInt32(body.count)); response.append(body)
            let waiter = lock.withLock { () -> CheckedContinuation<Data, Error>? in
                if let waiter = pending { pending = nil; return waiter }
                inbox.append(response); return nil
            }
            waiter?.resume(returning: response)
        }
    }
    func receive() async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if isClosed { lock.unlock(); continuation.resume(throwing: CancellationError()) }
            else if !inbox.isEmpty { let first = inbox.removeFirst(); lock.unlock(); continuation.resume(returning: first) }
            else { pending = continuation; lock.unlock() }
        }
    }
    func close() {
        let (waiter, sender) = lock.withLock { () -> (CheckedContinuation<Data, Error>?, CheckedContinuation<Void, Error>?) in
            isClosed = true
            let waiter = pending, sender = pendingSend
            pending = nil; pendingSend = nil
            return (waiter, sender)
        }
        waiter?.resume(throwing: CancellationError())
        sender?.resume(throwing: CancellationError())
    }
}

extension VoiceTextCoreTests {
    func testTencentReadingSignatureAndVoiceOptions() throws {
        var sound = TencentSound(voiceID: 402001, speed: 1.25, volume: -2, segmentRate: 2, latex: true)
        func request() throws -> String {
            let reading = try TencentReading(appID: "123", secretID: "testId", secretKey: "testKey", sound: sound)
            return try reading.signedURL(text: "你好 & C++?", timestamp: 1700000000, sessionID: "abc").absoluteString
        }
        let url = try request()
        XCTAssertTrue(url.contains("Text=%E4%BD%A0%E5%A5%BD%20%26%20C%2B%2B%3F"))
        XCTAssertTrue(url.hasSuffix("&Signature=u2%2BPIVndys60gsNwyJZ5DJJ5Vjw%3D"))
        sound.voiceID = 404002
        let cantonese = try request()
        XCTAssertTrue(cantonese.contains("VoiceType=404002"))
        XCTAssertFalse(cantonese.contains("EnableLatex"))
        XCTAssertEqual(Set(TencentVoice.all.map(\.id)).count, 30)
    }

    func testTencentReadingStatus() throws {
        XCTAssertFalse(try TencentReading.isFinished(#"{"code":0,"final":0}"#))
        XCTAssertTrue(try TencentReading.isFinished(#"{"code":0,"final":1}"#))
        XCTAssertThrowsError(try TencentReading.isFinished(#"{"code":1001,"final":1}"#))
    }
}
