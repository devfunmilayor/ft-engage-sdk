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

    /// The model code from the system, such as iPhone15,4, shown by name when it is a known iPhone.
    static func deviceModel() -> String {
        var info = utsname()
        uname(&info)
        let code = withUnsafePointer(to: &info.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        let known: [String: String] = [
            "iPhone12,1": "iPhone 11", "iPhone12,3": "iPhone 11 Pro", "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone13,1": "iPhone 12 mini", "iPhone13,2": "iPhone 12", "iPhone13,3": "iPhone 12 Pro", "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,4": "iPhone 13 mini", "iPhone14,5": "iPhone 13", "iPhone14,2": "iPhone 13 Pro", "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,7": "iPhone 14", "iPhone14,8": "iPhone 14 Plus", "iPhone15,2": "iPhone 14 Pro", "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15", "iPhone15,5": "iPhone 15 Plus", "iPhone16,1": "iPhone 15 Pro", "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,3": "iPhone 16", "iPhone17,4": "iPhone 16 Plus", "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone14,6": "iPhone SE (3rd generation)", "iPhone12,8": "iPhone SE (2nd generation)",
        ]
        if code == "x86_64" || code == "arm64" { return "iOS Simulator" }
        return known[code] ?? code
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        if call.method == "appId" {
            result(Bundle.main.bundleIdentifier)
            return
        }
        if call.method == "installDates" {
            result(FtEngageFlutterPlugin.installDates())
            return
        }
        if call.method == "timezone" {
            result(TimeZone.current.identifier)
            return
        }
        if call.method == "deviceModel" {
            result(FtEngageFlutterPlugin.deviceModel())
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

    /// The Documents folder is made at first install and survives updates; the
    /// app binary is replaced by each update.
    static func installDates() -> [String: Int] {
        let files = FileManager.default
        var dates: [String: Int] = [:]
        if let documents = files.urls(for: .documentDirectory, in: .userDomainMask).first,
           let made = (try? files.attributesOfItem(atPath: documents.path))?[.creationDate] as? Date {
            dates["installed"] = Int(made.timeIntervalSince1970 * 1000)
        }
        if let binary = Bundle.main.executablePath,
           let changed = (try? files.attributesOfItem(atPath: binary))?[.modificationDate] as? Date {
            dates["updated"] = Int(changed.timeIntervalSince1970 * 1000)
        }
        return dates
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
