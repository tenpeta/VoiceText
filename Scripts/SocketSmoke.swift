// Compile with SpeechSocket.swift and NetworkSession.swift. See docs/development.md.
import Foundation
import Network

@main
enum SocketSmoke {
    static func main() async throws {
        if CommandLine.arguments.contains("--speech-socket") { SpeechSocket.runWorker(); return }
        let extended = CommandLine.arguments.contains("--extended")
        let timeout = extended ? 240 : 60
        alarm(UInt32(timeout))
        if CommandLine.arguments.contains("--echo") {
            try await serve(timeout: timeout)
            return
        }
        let server = Process()
        server.executableURL = Bundle.main.executableURL
        server.arguments = extended ? ["--echo", "--extended"] : ["--echo"]
        let pipe = Pipe()
        server.standardOutput = pipe
        try server.run()
        defer { if server.isRunning { server.terminate() } }
        let port = String(decoding: pipe.fileHandleForReading.availableData, as: UTF8.self)
        guard UInt16(port) != nil else { fatalError("Loopback listener failed") }
        let url = URL(string: "ws://127.0.0.1:\(port)/")!
        let baseline = CommandLine.arguments.contains("--baseline")
        let start = Date()
        for i in 1...(extended ? 3000 : 500) {
            let payload = Data(repeating: UInt8(truncatingIfNeeded: i), count: 3200)
            if baseline {
                let session = NetworkSession.make(resourceTimeout: 240)
                let task = session.webSocketTask(with: url)
                task.resume()
                try await task.send(.data(payload))
                _ = try await task.receive()
                task.cancel(with: .normalClosure, reason: nil)
                session.invalidateAndCancel()
            } else {
                let socket = SpeechSocket(URLRequest(url: url))
                try socket.resume()
                try await socket.ping()
                if i == 1 {
                    try await socket.send(.string("语音"))
                    guard case .string("语音") = try await socket.receive() else { fatalError("Invalid text") }
                }
                async let reply = socket.receive()
                try await socket.send(.data(payload))
                guard case .data(let received) = try await reply, received == payload else { fatalError("Invalid echo") }
                let blocked = Task { try await socket.receive() }
                try await Task.sleep(for: .milliseconds(1))
                socket.cancel()
                do { _ = try await blocked.value; fatalError("Expected cancellation") }
                catch is CancellationError {}
            }
            if [1, 25, 50, 100, 250, 500].contains(i) || i.isMultiple(of: 500) {
                try await Task.sleep(for: .milliseconds(150))
                var usage = rusage_info_v4()
                let status = withUnsafeMutablePointer(to: &usage) { pointer in
                    pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
                    }
                }
                precondition(status == 0)
                print(i, "connections", Double(usage.ri_phys_footprint) / 1048576, "MiB", Date().timeIntervalSince(start), "s")
                fflush(stdout)
            }
        }
        if !baseline {
            server.terminate()
            server.waitUntilExit()
            let failed = SpeechSocket(URLRequest(url: url))
            try failed.resume()
            defer { failed.cancel() }
            do { try await failed.ping(); fatalError("Expected connection failure") }
            catch let error as URLError { print("Closed endpoint", error.code) }
        }
    }

    static func serve(timeout: Int) async throws {
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            echo(connection)
        }
        listener.start(queue: .global())
        defer { listener.cancel() }
        while (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        print(listener.port!.rawValue, terminator: "")
        fflush(stdout)
        try await Task.sleep(for: .seconds(timeout))
    }

    static func echo(_ connection: NWConnection) {
        connection.receiveMessage { data, context, _, error in
            guard error == nil, let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition)
                as? NWProtocolWebSocket.Metadata, metadata.opcode != .close else { connection.cancel(); return }
            if metadata.opcode == .binary || metadata.opcode == .text {
                let response = NWConnection.ContentContext(identifier: "echo", metadata: [NWProtocolWebSocket.Metadata(opcode: metadata.opcode)])
                connection.send(content: data, contentContext: response, completion: .idempotent)
            }
            echo(connection)
        }
    }
}
