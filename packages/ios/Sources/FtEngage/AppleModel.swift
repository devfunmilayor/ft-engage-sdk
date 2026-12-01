import Foundation
#if canImport(FoundationModels)
@_weakLinked import FoundationModels
#endif

/// Apple's on-device language model (Apple Intelligence, iOS 26 and macOS 26 or later). Returns nil from `available`
/// on devices without it, so `explain` uses the prepared help there.
public enum AppleModel {
    public static var available: OnDeviceModel? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), SystemLanguageModel.default.isAvailable { return FoundationAnswer() }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
struct FoundationAnswer: OnDeviceModel {
    func answer(instructions: String, prompt: String) async throws -> String? {
        let session = LanguageModelSession(instructions: instructions)
        return try await session.respond(to: prompt).content
    }
}
#endif
