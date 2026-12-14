import Foundation

struct ReadingSegments: IteratorProtocol {
    private var remaining: Substring
    private var first = true

    init(_ text: String) { remaining = text[...] }

    mutating func next() -> String? {
        while !remaining.isEmpty {
            let limit = first ? 60 : 120
            let prefix = remaining.prefix(limit)
            var end = prefix.endIndex
            if end != remaining.endIndex {
                let tail = prefix.suffix(limit / 3)
                if let boundary = tail.lastIndex(where: { "。！？；.!?;\n".contains($0) })
                    ?? tail.lastIndex(where: { $0.isWhitespace || "，、,:：".contains($0) }) {
                    end = remaining.index(after: boundary)
                }
            }
            let text = remaining[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            remaining = remaining[end...]
            if !text.isEmpty {
                first = false
                return text
            }
        }
        return nil
    }
}
