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
        let capture = FlutterMethodChannel(name: "ft_engage/chat_capture", binaryMessenger: registrar.messenger())
        let watcher = ChatCaptureWatcher(channel: capture)
        capture.setMethodCallHandler(watcher.handle)
        ChatCaptureWatcher.current = watcher
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        if call.method == "appId" {
            result(Bundle.main.bundleIdentifier)
            return
        }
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

/// Tells the chat about screenshots and screen recordings of the app while the chat is open (iOS reports both).
final class ChatCaptureWatcher {
    static var current: ChatCaptureWatcher?
    private let channel: FlutterMethodChannel
    private var observers: [NSObjectProtocol] = []

    init(channel: FlutterMethodChannel) {
        self.channel = channel
    }

    func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "start":
            start()
            result(nil)
        case "stop":
            stop()
            result(nil)
        default:
            result(FlutterMethodNotImplemented)
        }
    }

    private func start() {
        stop()
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { [weak self] _ in
            self?.channel.invokeMethod("captured", arguments: "screenshot")
        })
        observers.append(center.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { [weak self] note in
            let captured = (note.object as? UIScreen)?.isCaptured ?? UIScreen.main.isCaptured
            self?.channel.invokeMethod("captured", arguments: captured ? "recording_started" : "recording_stopped")
        })
        if UIScreen.main.isCaptured { channel.invokeMethod("captured", arguments: "recording_started") }
    }

    private func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }
}
