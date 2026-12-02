// Optional longer explanations from Apple's on-device model. Nothing leaves the Mac.
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// True when Apple Intelligence's on-device model can answer on this Mac.
func appleAIAvailable() -> Bool {
    #if canImport(FoundationModels)
    if #available(macOS 26.0, *) {
        if case .available = SystemLanguageModel.default.availability { return true }
    }
    #endif
    return false
}

/// Asks the on-device model. Returns the answer or an error message.
func askAppleAI(_ prompt: String) async -> (text: String?, error: String?) {
    #if canImport(FoundationModels)
    if #available(macOS 26.0, *), case .available = SystemLanguageModel.default.availability {
        do {
            let session = LanguageModelSession(instructions: "You explain IT monitoring to the employee who uses this Mac. Be accurate and calm. Only claim what the SQL and data show. Plain words, under 200 words, Markdown bullets.")
            let response = try await session.respond(to: prompt)
            return (response.content, nil)
        } catch {
            return (nil, error.localizedDescription)
        }
    }
    #endif
    return (nil, "Apple Intelligence is not available on this Mac.")
}
