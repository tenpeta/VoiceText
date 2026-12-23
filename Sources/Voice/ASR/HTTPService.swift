import Foundation

enum HTTPService {
    private static let session = NetworkSession.make()

    static func clean(_ text: String, configuration: ServiceConfiguration, key: String) async throws -> String {
        let interval = Performance.voice.beginInterval("CleanText")
        defer { Performance.voice.endInterval("CleanText", interval) }
        var request = URLRequest(url: try configuration.url(), timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return try await ASRRequests.cleanup(text, model: configuration.model) { body in
            request.httpBody = body
            return try await session.data(for: request)
        }
    }
}
