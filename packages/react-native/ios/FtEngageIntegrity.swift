import CryptoKit
import Darwin
import DeviceCheck
import Foundation
import MachO

/// Checks of this device and this app.
enum RnIntegrity {
    static let jailbreakPaths = [
        "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app", "/Library/MobileSubstrate/MobileSubstrate.dylib",
        "/bin/bash", "/usr/sbin/sshd", "/etc/apt", "/private/var/lib/apt/", "/usr/bin/ssh", "/var/jb", "/private/preboot/jb",
        "/usr/lib/libjailbreak.dylib", "/.installed_unc0ver", "/.bootstrapped_electra",
    ]
    static let hookNames = ["frida", "fridagadget", "cynject", "libcycript", "mobilesubstrate", "substrateloader", "substitute", "libhooker", "sslkillswitch", "ellekit", "tweakinject"]

    /// Everything this device and app show. Pass your bundle id as `bundleId` to detect a repackaged app.
    static func checks(bundleId: String? = nil) -> [String] {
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


enum RnAppAttest {
    static func token(nonce: String) async -> [String: Any]? {
        guard #available(iOS 14.0, *), DCAppAttestService.shared.isSupported else { return nil }
        let service = DCAppAttestService.shared
        let hash = Data(SHA256.hash(data: Data(nonce.utf8)))
        let defaults = UserDefaults.standard
        do {
            if let keyId = defaults.string(forKey: "ft_engage.integrity.key"), defaults.bool(forKey: "ft_engage.integrity.attested") {
                let assertion = try await service.generateAssertion(keyId, clientDataHash: hash)
                return ["kind": "app_attest_assertion", "keyId": keyId, "assertion": assertion.base64EncodedString()]
            }
            let keyId = try await service.generateKey()
            let attestation = try await service.attestKey(keyId, clientDataHash: hash)
            defaults.set(keyId, forKey: "ft_engage.integrity.key")
            return ["kind": "app_attest", "keyId": keyId, "attestation": attestation.base64EncodedString()]
        } catch {
            return nil
        }
    }

    static func attested() { UserDefaults.standard.set(true, forKey: "ft_engage.integrity.attested") }
}
