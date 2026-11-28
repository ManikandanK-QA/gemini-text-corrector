import AppKit
import Combine
import SwiftUI

@main
struct GeminiCorrectorApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(appState: appState)
        } label: {
            Image(systemName: appState.isProcessing ? "sparkles" : "wand.and.stars")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppState: ObservableObject {
    @AppStorage("gemini_system_prompt") var systemPrompt: String =
        "You are a copy editor. Fix spelling, grammar, and punctuation errors in the user's text while preserving their original tone, formatting, line breaks, and Markdown. Return ONLY the corrected text with no explanations, quotes, or preamble."

    /// Kept in the Keychain, never in UserDefaults.
    @Published var apiKey: String = "" {
        didSet {
            guard !isRestoringKey, apiKey != oldValue else { return }
            if !KeychainStore.write(apiKey) {
                statusMessage = "Could not save the API key to the Keychain."
            }
        }
    }

    @Published var isProcessing = false
    @Published var statusMessage: String = "Ready (Option + Shift + G)"
    @Published var hasAccessibility = TextReplacer.hasAccessibilityPermission(prompt: false)

    private var isRestoringKey = false
    private var hotKeyManager: HotKeyManager?
    private let replacer = TextReplacer()
    private let gemini = GeminiService()

    init() {
        isRestoringKey = true
        apiKey = KeychainStore.read() ?? ""
        isRestoringKey = false

        migrateLegacyKeyIfNeeded()

        hotKeyManager = HotKeyManager { [weak self] in
            Task { @MainActor in
                await self?.runCorrection()
            }
        }
    }

    /// Earlier versions stored the key in `UserDefaults`; move it once and
    /// scrub the plaintext copy.
    private func migrateLegacyKeyIfNeeded() {
        let defaults = UserDefaults.standard
        guard let legacy = defaults.string(forKey: "gemini_api_key") else { return }

        let trimmed = legacy.trimmingCharacters(in: .whitespacesAndNewlines)
        if apiKey.isEmpty && !trimmed.isEmpty {
            apiKey = trimmed
        }
        defaults.removeObject(forKey: "gemini_api_key")
    }

    func refreshAccessibilityStatus() {
        hasAccessibility = TextReplacer.hasAccessibilityPermission(prompt: false)
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func runCorrection() async {
        guard !isProcessing else { return }

        guard !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            statusMessage = "Add your Gemini API key first."
            return
        }

        isProcessing = true
        statusMessage = "Correcting selection..."

        defer {
            isProcessing = false
            refreshAccessibilityStatus()
        }

        do {
            var original = ""
            let fixed = try await replacer.replaceSelectedText { [gemini, systemPrompt, apiKey] text in
                original = text
                return try await gemini.correctText(text, systemPrompt: systemPrompt, apiKey: apiKey)
            }

            if fixed == original {
                statusMessage = "No changes needed: \"\(fixed.prefix(45))\""
            } else {
                statusMessage = "Fixed: \"\(fixed.prefix(55))\""
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

struct PopoverView: View {
    @ObservedObject var appState: AppState
    @State private var showAPIKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Gemini Corrector")
                    .font(.headline)
                Spacer()
                if appState.isProcessing {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            if !appState.hasAccessibility {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.yellow)
                    Text("Accessibility access needed")
                        .font(.caption)
                    Spacer()
                    Button("Grant") {
                        appState.openAccessibilitySettings()
                    }
                    .controlSize(.small)
                }
                .padding(8)
                .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Gemini API Key")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(showAPIKey ? "Hide" : "Show") {
                        showAPIKey.toggle()
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }

                HStack(spacing: 6) {
                    Group {
                        if showAPIKey {
                            TextField("Paste API key", text: $appState.apiKey)
                        } else {
                            SecureField("Paste API key", text: $appState.apiKey)
                        }
                    }
                    .textFieldStyle(.roundedBorder)

                    Button("Paste") {
                        if let clip = NSPasteboard.general.string(forType: .string) {
                            appState.apiKey = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                            appState.statusMessage = "API key updated"
                        }
                    }
                    .controlSize(.small)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Correction Prompt")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextEditor(text: $appState.systemPrompt)
                    .font(.caption)
                    .frame(height: 75)
                    .padding(4)
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.25))
                    )
            }

            Text(appState.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            Divider()

            HStack {
                Text("Shortcut: ⌥⇧G")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit") {
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            }
        }
        .padding(14)
        .frame(width: 320)
        .onAppear {
            appState.refreshAccessibilityStatus()
        }
    }
}
