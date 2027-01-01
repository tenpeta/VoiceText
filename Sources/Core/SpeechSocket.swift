import Foundation

// CFNetwork can retain completed WebSocket tasks (including TLS state) for the
// lifetime of the input method. Keep one connection in a short-lived worker.
// Only the inherited socket carries credentials, audio and recognition results.
private enum Frame: Codable {
    case open(URLRequestInfo)
    case ping, receive, done
    case text(String), binary(Data)
    case failure(Int, Int?, Bool)

    struct URLRequestInfo: Codable {
        let url: URL
        let headers: [String: String]
        let timeout: Double
        let resourceTimeout: Double
    }
}

private struct Packet: Codable {
    let id: Int
    let frame: Frame
}

private final class Channel: @unchecked Sendable {
    let file: FileHandle
    private let writer = NSLock()

    init(_ file: FileHandle) {
        self.file = file
        _ = fcntl(file.fileDescriptor, F_SETNOSIGPIPE, 1)
    }

    func write(_ packet: Packet) throws {
        let data = try PropertyListEncoder().encode(packet)
        var size = UInt32(data.count).bigEndian
        writer.lock()
        defer { writer.unlock() }
        try file.write(contentsOf: withUnsafeBytes(of: &size) { Data($0) })
        try file.write(contentsOf: data)
    }

    func read() throws -> Packet {
        func bytes(_ count: Int) throws -> Data {
            var data = Data(count: count)
            let n = data.withUnsafeMutableBytes { recv(file.fileDescriptor, $0.baseAddress, count, MSG_WAITALL) }
            guard n == count else { throw URLError(.networkConnectionLost) }
            return data
        }
        let count = try bytes(4).withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).bigEndian) }
        guard (1...32*1024*1024).contains(count) else { throw URLError(.badServerResponse) }
        return try PropertyListDecoder().decode(Packet.self, from: bytes(count))
    }

    func stop() { shutdown(file.fileDescriptor, SHUT_RDWR) }
}

final class SpeechSocket: @unchecked Sendable {
    private let info: Frame.URLRequestInfo
    private let queue = DispatchQueue(label: "im.voicetext.socket")
    private var channel: Channel?
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<Frame, Error>] = [:]
    private var status: Int?
    private var normalClose = false
    var response: URLResponse? {
        queue.sync { status.flatMap { HTTPURLResponse(url: info.url, statusCode: $0, httpVersion: nil, headerFields: nil) } }
    }
    var closeCode: URLSessionWebSocketTask.CloseCode { queue.sync { normalClose ? .normalClosure : .invalid } }

    init(_ request: URLRequest, timeout: Double = 240) {
        info = .init(url: request.url!, headers: request.allHTTPHeaderFields ?? [:],
                     timeout: request.timeoutInterval, resourceTimeout: timeout)
    }

    // Repeated Foundation Process launches grew the input method's footprint
    // even after the workers exited. Spawn directly and reap on the reader queue.
    private static func launchWorker(input: Int32) throws -> pid_t {
        func check(_ status: Int32) throws {
            if status != 0 { throw POSIXError(POSIXErrorCode(rawValue: status) ?? .EIO) }
        }
        var actions: posix_spawn_file_actions_t?
        try check(posix_spawn_file_actions_init(&actions))
        defer { posix_spawn_file_actions_destroy(&actions) }
        var attributes: posix_spawnattr_t?
        try check(posix_spawnattr_init(&attributes))
        defer { posix_spawnattr_destroy(&attributes) }
        try check(posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_CLOEXEC_DEFAULT)))
        try check(posix_spawn_file_actions_adddup2(&actions, input, STDIN_FILENO))
        guard let path = Bundle.main.executablePath else { throw URLError(.fileDoesNotExist) }
        let args = [strdup(path), strdup("--speech-socket"), nil]
        defer { args.forEach { free($0) } }
        guard args[0] != nil, args[1] != nil else { throw POSIXError(.ENOMEM) }
        var pid: pid_t = 0
        try check(posix_spawn(&pid, path, &actions, &attributes, args, environ))
        return pid
    }

    func resume() throws {
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0 else { throw URLError(.cannotConnectToHost) }
        let local = Channel(FileHandle(fileDescriptor: pair[0], closeOnDealloc: true))
        let child = FileHandle(fileDescriptor: pair[1], closeOnDealloc: true)
        defer { try? child.close() }
        let pid = try Self.launchWorker(input: child.fileDescriptor)
        queue.sync { channel = local }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            while let packet = try? local.read() {
                self?.queue.async { [weak self] in self?.complete(packet) }
            }
            self?.queue.async { [weak self] in self?.stop(URLError(.networkConnectionLost)) }
            local.stop()
            while waitpid(pid, nil, 0) < 0 && errno == EINTR {}
        }
        do { try local.write(Packet(id: 0, frame: .open(info))) }
        catch { local.stop(); throw error }
    }

    private func complete(_ packet: Packet) {
        guard let waiter = pending.removeValue(forKey: packet.id) else { return }
        if case let .failure(code, http, closed) = packet.frame {
            status = http
            normalClose = closed
            waiter.resume(throwing: URLError(.init(rawValue: code)))
        } else { waiter.resume(returning: packet.frame) }
    }

    private func call(_ frame: Frame) async throws -> Frame {
        try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard let channel else { continuation.resume(throwing: CancellationError()); return }
                nextID += 1
                pending[nextID] = continuation
                do { try channel.write(Packet(id: nextID, frame: frame)) }
                catch { stop(error) }
            }
        }
    }

    func ping() async throws { _ = try await call(.ping) }
    func send(_ message: URLSessionWebSocketTask.Message) async throws {
        switch message {
        case .string(let text): _ = try await call(.text(text))
        case .data(let data): _ = try await call(.binary(data))
        @unknown default: throw URLError(.badServerResponse)
        }
    }

    func receive() async throws -> URLSessionWebSocketTask.Message {
        switch try await call(.receive) {
        case .text(let text): return .string(text)
        case .binary(let data): return .data(data)
        default: throw URLError(.badServerResponse)
        }
    }

    private func stop(_ error: Error) {
        channel?.stop()
        channel = nil
        for waiter in pending.values { waiter.resume(throwing: error) }
        pending.removeAll()
    }
    func cancel() { queue.async { self.stop(CancellationError()) } }
    deinit { channel?.stop() }

    static func runWorker() {
        let pipe = Channel(.standardInput)
        guard case .open(let info) = try? pipe.read().frame else { return }
        var request = URLRequest(url: info.url, timeoutInterval: info.timeout)
        request.allHTTPHeaderFields = info.headers
        let session = NetworkSession.make(resourceTimeout: info.resourceTimeout)
        let task = session.webSocketTask(with: request)
        task.maximumMessageSize = 8 * 1024 * 1024
        task.resume()
        while let packet = try? pipe.read() {
            // Receive can wait while the caller streams more audio.
            Task.detached {
                let reply: Frame
                do {
                    switch packet.frame {
                    case .ping:
                        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
                            task.sendPing { error in
                                if let error { waiter.resume(throwing: error) }
                                else { waiter.resume() }
                            }
                        }
                        reply = .done
                    case .text(let text): try await task.send(.string(text)); reply = .done
                    case .binary(let data): try await task.send(.data(data)); reply = .done
                    case .receive:
                        switch try await task.receive() {
                        case .data(let data): reply = .binary(data)
                        case .string(let text): reply = .text(text)
                        @unknown default: throw URLError(.badServerResponse)
                        }
                    default: throw URLError(.badServerResponse)
                    }
                } catch {
                    reply = .failure((error as? URLError)?.code.rawValue ?? NSURLErrorUnknown,
                                     (task.response as? HTTPURLResponse)?.statusCode, task.closeCode == .normalClosure)
                }
                do { try pipe.write(Packet(id: packet.id, frame: reply)) }
                catch { pipe.stop() }
            }
        }
        task.cancel(with: .normalClosure, reason: nil)
        session.invalidateAndCancel()
    }
}
