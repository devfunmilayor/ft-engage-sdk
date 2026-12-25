import Foundation

let deviceSecretHeader = "x-engage-device-secret"
private let deviceSecretKey = "device_secret"

/// The secret already kept on this device, or nil.
public func storedDeviceSecret(_ storage: EngageStorage) -> String? { storage.get(deviceSecretKey) }

/// A secret only this device holds, made on first use and kept beside the install id. The public key and the install id
/// are both readable by others, so the server asks for this before it shows the device's chat.
public func keptDeviceSecret(_ storage: EngageStorage) -> String {
    if let kept = storedDeviceSecret(storage) { return kept }
    var random = SystemRandomNumberGenerator()
    let made = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &random)) }.joined()
    storage.set(deviceSecretKey, made)
    return made
}

func forgetDeviceSecret(_ storage: EngageStorage) { storage.set(deviceSecretKey, nil) }
