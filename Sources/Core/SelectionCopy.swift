import AppKit

@MainActor
enum SelectionCopy {
    static let byteLimit = 1024 * 1024
    private static let textTypes: Set<NSPasteboard.PasteboardType> = [
        .string, .html, .rtf, .URL, .init("public.utf16-plain-text"),
        .init("public.utf16-external-plain-text"), .init("public.url-name")
    ]

    private static let chromiumMetadata: Set<NSPasteboard.PasteboardType> = [
        .init("org.chromium.internal.source-rfh-token"), .init("org.chromium.source-url"),
        .init("org.chromium.web-custom-data")
    ]

    private static func snapshot(_ board: NSPasteboard) -> [NSPasteboardItem]? {
        guard let items = board.pasteboardItems, items.count <= 1 else { return nil }
        guard let item = items.first else { return [] }
        // Check every format before requesting any potentially lazy data.
        let types = item.types
        guard types.contains(where: textTypes.contains),
              types.allSatisfy({ textTypes.contains($0) || chromiumMetadata.contains($0) }) else { return nil }
        let saved = NSPasteboardItem()
        var remaining = byteLimit
        for type in types {
            guard let data = item.data(forType: type), data.count <= remaining,
                  saved.setData(data, forType: type) else { return nil }
            remaining -= data.count
        }
        return [saved]
    }

    private static func copiedText(_ board: NSPasteboard) -> String? {
        guard let items = board.pasteboardItems, items.count == 1,
              let data = items[0].data(forType: .string), data.count <= byteLimit else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func paste(_ text: String, into board: NSPasteboard, stillFocused: () -> Bool,
                      send: () -> Void) async -> Bool {
        let before = board.changeCount
        guard !text.isEmpty, let previous = snapshot(board), stillFocused(),
              !Task.isCancelled, board.changeCount == before else { return false }
        board.clearContents()
        let written = board.setString(text, forType: .string)
        let changed = board.changeCount
        if written {
            send()
            try? await Task.sleep(for: .milliseconds(350))
        }
        if board.changeCount == changed {
            board.clearContents()
            if !previous.isEmpty { board.writeObjects(previous) }
        }
        return written
    }

    static func read(from board: NSPasteboard, selection: CFRange?, stillFocused: () -> Bool,
                     copy: () -> Void) async throws -> String? {
        // Some editors copy the current line even with just a caret.
        if let selection, selection.location < 0 || selection.length <= 0 { return nil }
        let before = board.changeCount
        guard let previous = snapshot(board) else { return nil }
        // Browsers may omit AXSelectedTextRange. A rewrite of the old text
        // alone is not evidence of a selection in that case.
        let oldText = previous.first?.string(forType: .string)
        try Task.checkCancellation()
        guard stillFocused(), board.changeCount == before else { return nil }
        copy()
        for _ in 0..<40 {
            if board.changeCount != before {
                let changed = board.changeCount
                guard changed == before + 1, stillFocused() else { return nil }
                let text = copiedText(board)
                guard board.changeCount == changed, stillFocused() else { return nil }
                board.clearContents()
                if !previous.isEmpty { board.writeObjects(previous) }
                try Task.checkCancellation()
                if selection == nil, text == oldText { return nil }
                return text
            }
            guard stillFocused() else { return nil }
            try await Task.sleep(for: .milliseconds(20))
        }
        return nil
    }
}
