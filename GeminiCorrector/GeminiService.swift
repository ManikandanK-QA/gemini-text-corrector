import Foundation

enum GeminiError: LocalizedError {
    case missingAPIKey
    case invalidResponse
    case apiError(String)
    case emptyOutput

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Please enter your Gemini API key in the menu bar popover."
        case .invalidResponse:
            return "Unexpected response from Gemini API."
        case .apiError(let message):
            return "Gemini API error: \(message)"
        case .emptyOutput:
            return "Gemini returned empty text."
        }
    }
}

struct GeminiService {
    private let models = [
        "gemini-3.8-flash",
        "gemini-3.5-flash-lite",
        "gemini-3.1-flash-lite",
        "gemini-flash-lite-latest",
        "gemini-3.7-flash"
    ]

    func correctText(_ text: String, systemPrompt: String, apiKey: String) async throws -> String {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw GeminiError.missingAPIKey
        }

        var lastError: Error = GeminiError.invalidResponse

        for (index, model) in models.enumerated() {
            let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(model):generateContent")!

            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 45
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue(trimmedKey, forHTTPHeaderField: "x-goog-api-key")

            let payload = GenerateContentRequest(
                systemInstruction: .init(parts: [.init(text: systemPrompt)]),
                contents: [.init(parts: [.init(text: text)])],
                generationConfig: .init(temperature: 0.1)
            )
            request.httpBody = try JSONEncoder().encode(payload)

            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw GeminiError.invalidResponse
            }

            if (200...299).contains(httpResponse.statusCode) {
                let decoded = try JSONDecoder().decode(GenerateContentResponse.self, from: data)
                guard var result = decoded.candidates?.first?.content.parts.first?.text,
                      !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    throw GeminiError.emptyOutput
                }
                if !text.hasSuffix("\n") && result.hasSuffix("\n") {
                    result.removeLast()
                }
                return result
            }

            let message: String
            if let errorEnvelope = try? JSONDecoder().decode(APIErrorEnvelope.self, from: data) {
                message = errorEnvelope.error.message
            } else {
                message = "HTTP \(httpResponse.statusCode)"
            }
            lastError = GeminiError.apiError(message)

            let isKeyError = message.lowercased().contains("api key")
            let shouldFallback = !isKeyError && [400, 403, 404, 429, 503].contains(httpResponse.statusCode)

            if shouldFallback && index < models.count - 1 {
                continue
            }
            throw lastError
        }

        throw lastError
    }
}

private struct GenerateContentRequest: Encodable {
    struct Part: Encodable { let text: String }
    struct Content: Encodable { let parts: [Part] }
    struct GenerationConfig: Encodable { let temperature: Double }

    let systemInstruction: Content
    let contents: [Content]
    let generationConfig: GenerationConfig
}

private struct GenerateContentResponse: Decodable {
    struct Candidate: Decodable {
        struct Content: Decodable {
            struct Part: Decodable { let text: String? }
            let parts: [Part]
        }
        let content: Content
    }
    let candidates: [Candidate]?
}

private struct APIErrorEnvelope: Decodable {
    struct Detail: Decodable { let message: String }
    let error: Detail
}
