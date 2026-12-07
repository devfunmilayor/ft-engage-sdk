import Flutter
import UIKit
#if canImport(AdServices)
import AdServices
#endif

/// Reads the Apple Search Ads attribution token from AdServices on iOS 14.3 and later. It needs no permission
/// prompt; the server exchanges it with Apple and only learns whether the install came from a Search Ads campaign.
public class FtEngageFlutterPlugin: NSObject, FlutterPlugin {
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "ft_engage/install_source", binaryMessenger: registrar.messenger())
        registrar.addMethodCallDelegate(FtEngageFlutterPlugin(), channel: channel)
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard call.method == "read" else {
            result(FlutterMethodNotImplemented)
            return
        }
        DispatchQueue.global(qos: .utility).async {
            var found: [String: String] = [:]
            if let token = FtEngageFlutterPlugin.appleToken() { found["appleToken"] = token }
            DispatchQueue.main.async { result(found) }
        }
    }

    static func appleToken() -> String? {
        #if canImport(AdServices) && !targetEnvironment(simulator)
        if #available(iOS 14.3, *) {
            return try? AAAttribution.attributionToken()
        }
        #endif
        return nil
    }
}
