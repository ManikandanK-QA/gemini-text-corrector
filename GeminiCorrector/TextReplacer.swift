import AppKit
import Carbon.HIToolbox
import Foundation

enum TextReplacerError: LocalizedError {
    case accessibilityDenied
    case noTextSelected
    case targetAppChanged

    var errorDescription: String? {
        switch self {
        case .accessibilityDenied:
            return "Accessibility permission is required. Enable it in System Settings."
        case .noTextSelected:
            return "No selected text was found."
        case .targetAppChanged:
            return "Active app changed before correction finished; paste cancelled."
        }
    }
}

@MainActor
final class TextReplacer {
    static func hasAccessibilityPermission(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    @discardableResult
    func replaceSelectedText(transform: (String) async throws -> String) async throws -> String {
        guard Self.hasAccessibilityPermission(prompt: true) else {
            throw TextReplacerError.accessibilityDenied
        }

        for _ in 0..<25 {
            let flags = CGEventSource.flagsState(.combinedSessionState)
            if !flags.contains(.maskAlternate) && !flags.contains(.maskShift) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }

        let targetPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let pasteboard = NSPasteboard.general
        let savedClipboard = capturePasteboard(pasteboard)

        let initialChangeCount = pasteboard.changeCount
        await postCommandKey(virtualKey: CGKeyCode(kVK_ANSI_C))

        var copied = false
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(20))
            if pasteboard.changeCount != initialChangeCount {
                copied = true
                break
            }
        }

        guard copied,
              let selectedText = pasteboard.string(forType: .string),
              !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            restorePasteboard(savedClipboard, to: pasteboard)
            throw TextReplacerError.noTextSelected
        }

        let correctedText: String
        do {
            correctedText = try await transform(selectedText)
        } catch {
            restorePasteboard(savedClipboard, to: pasteboard)
            throw error
        }

        if let targetPID,
           NSWorkspace.shared.frontmostApplication?.processIdentifier != targetPID {
            restorePasteboard(savedClipboard, to: pasteboard)
            throw TextReplacerError.targetAppChanged
        }

        pasteboard.clearContents()
        pasteboard.setString(correctedText, forType: .string)
        let pastedChangeCount = pasteboard.changeCount
        try await Task.sleep(for: .milliseconds(40))

        await postCommandKey(virtualKey: CGKeyCode(kVK_ANSI_V))

        try await Task.sleep(for: .milliseconds(600))
        if pasteboard.changeCount == pastedChangeCount {
            restorePasteboard(savedClipboard, to: pasteboard)
        }

        return correctedText
    }

    private func postCommandKey(virtualKey: CGKeyCode) async {
        let source = CGEventSource(stateID: .privateState)

        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: virtualKey, keyDown: false) else {
            return
        }

        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand

        keyDown.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(15))
        keyUp.post(tap: .cghidEventTap)
    }

    private func capturePasteboard(_ pasteboard: NSPasteboard) -> [[(NSPasteboard.PasteboardType, Data)]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.map { item in
            item.types.compactMap { type in
                guard let data = item.data(forType: type) else { return nil }
                return (type, data)
            }
        }
    }

    private func restorePasteboard(_ snapshot: [[(NSPasteboard.PasteboardType, Data)]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        let items: [NSPasteboardItem] = snapshot.map { entries in
            let item = NSPasteboardItem()
            for (type, data) in entries {
                item.setData(data, forType: type)
            }
            return item
        }
        if !items.isEmpty {
            pasteboard.writeObjects(items)
        }
    }
}
