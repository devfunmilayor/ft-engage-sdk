import Foundation

/// How strict sealed calls are. Both settings are off by default.
public struct SealPolicy: Sendable, Equatable {
    /// Never send plain: a server without a key fails the call.
    public var requireSealed: Bool
    /// The server public keys (base64, as `GET /v1/envelope/key` gives them) the app accepts. Setting any also requires sealing.
    public var pinnedServerKeys: [String]

    public init(requireSealed: Bool = false, pinnedServerKeys: [String] = []) {
        self.requireSealed = requireSealed
        self.pinnedServerKeys = pinnedServerKeys
    }

    public var isRequired: Bool { requireSealed || !pinnedServerKeys.isEmpty }

    func check(_ publicKey: Data) throws {
        guard !pinnedServerKeys.isEmpty else { return }
        if !pinnedServerKeys.contains(where: { Data(base64Encoded: $0) == publicKey }) { throw EnvelopeError.keyNotPinned }
    }
}
