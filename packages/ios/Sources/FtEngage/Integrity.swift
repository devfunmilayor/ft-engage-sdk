import CryptoKit
import Foundation
#if canImport(DeviceCheck)
import DeviceCheck
#endif
#if canImport(Darwin)
import Darwin
import MachO
#endif

/// App integrity: what the device and the app look like, scored the same way on every platform.
public let riskWeights: [String: Int] = [
    "hooked": 45, "tampered": 40, "automation": 40, "root": 35, "jailbreak": 35, "headless": 30,
    "debugger": 25, "emulator": 20, "simulator": 20, "untrusted_installer": 10, "dev_build": 5,
]

public func riskOf(_ checks: [String]) -> Int { min(100, Set(checks).reduce(0) { $0 + (riskWeights[$1] ?? 0) }) }

public func bandOf(_ risk: Int) -> String { risk < 30 ? "low" : risk < 60 ? "medium" : "high" }

public struct IntegrityResult: Sendable, Equatable {
    public let risk: Int
    public let band: String
    public let checks: [String]
    public let verified: Bool
}

/// Gives a platform attestation bound to the server's one-time challenge, or nil.
public protocol IntegrityTokenProvider: Sendable {
    func token(nonce: String, storage: EngageStorage) async -> [String: Any]?
}

/// Checks of this device and this app.
public enum IOSIntegrity {
    static let jailbreakPaths = [
        "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app", "/Library/MobileSubstrate/MobileSubstrate.dylib",
        "/bin/bash", "/usr/sbin/sshd", "/etc/apt", "/private/var/lib/apt/", "/usr/bin/ssh", "/var/jb", "/private/preboot/jb",
        "/usr/lib/libjailbreak.dylib", "/.installed_unc0ver", "/.bootstrapped_electra",
    ]
    static let hookNames = ["frida", "fridagadget", "cynject", "libcycript", "mobilesubstrate", "substrateloader", "substitute", "libhooker", "sslkillswitch", "ellekit", "tweakinject"]

    /// Everything this device and app show. Pass your bundle id as `bundleId` to detect a repackaged app.
    public static func checks(bundleId: String? = nil) -> [String] {
        var out: [String] = []
        #if targetEnvironment(simulator)
        out.append("simulator")
        #else
        if jailbroken() { out.append("jailbreak") }
        #endif
        if debuggerAttached() { out.append("debugger") }
        if hooked() { out.append("hooked") }
        if let bundleId, Bundle.main.bundleIdentifier != bundleId { out.append("tampered") }
        if Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil { out.append("dev_build") }
        return out
    }

    static func jailbroken() -> Bool {
        if jailbreakPaths.contains(where: { FileManager.default.fileExists(atPath: $0) }) { return true }
        let probe = "/private/ft-engage-\(UUID().uuidString)"
        if (try? "x".write(toFile: probe, atomically: true, encoding: .utf8)) != nil {
            try? FileManager.default.removeItem(atPath: probe)
            return true
        }
        return false
    }

    static func debuggerAttached() -> Bool {
        #if canImport(Darwin)
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0 else { return false }
        return (info.kp_proc.p_flag & P_TRACED) != 0
        #else
        return false
        #endif
    }

    static func hooked() -> Bool {
        if let inserted = ProcessInfo.processInfo.environment["DYLD_INSERT_LIBRARIES"], !inserted.isEmpty { return true }
        #if canImport(Darwin)
        for i in 0..<_dyld_image_count() {
            guard let name = _dyld_get_image_name(i) else { continue }
            let lower = String(cString: name).lowercased()
            if hookNames.contains(where: { lower.contains($0) }) { return true }
        }
        #endif
        return false
    }
}

/// Apple App Attest: a key kept in the Secure Enclave proves the request comes from your genuine app on a real
/// device. The first report carries an attestation, later ones an assertion. Nil on devices without it.
public struct AppAttest: IntegrityTokenProvider {
    public init() {}

    public static var supported: Bool {
        #if canImport(DeviceCheck) && !os(watchOS)
        if #available(iOS 14.0, macOS 11.0, tvOS 15.0, *) { return DCAppAttestService.shared.isSupported }
        #endif
        return false
    }

    public func token(nonce: String, storage: EngageStorage) async -> [String: Any]? {
        #if canImport(DeviceCheck) && !os(watchOS)
        guard #available(iOS 14.0, macOS 11.0, tvOS 15.0, *), DCAppAttestService.shared.isSupported else { return nil }
        let service = DCAppAttestService.shared
        let hash = Data(SHA256.hash(data: Data(nonce.utf8)))
        do {
            if let keyId = storage.get("integrity.key"), storage.get("integrity.attested") == "yes" {
                let assertion = try await service.generateAssertion(keyId, clientDataHash: hash)
                return ["kind": "app_attest_assertion", "keyId": keyId, "assertion": assertion.base64EncodedString()]
            }
            let keyId = try await service.generateKey()
            let attestation = try await service.attestKey(keyId, clientDataHash: hash)
            storage.set("integrity.key", keyId)
            return ["kind": "app_attest", "keyId": keyId, "attestation": attestation.base64EncodedString()]
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }
}
