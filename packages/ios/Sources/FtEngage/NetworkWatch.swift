import Foundation
#if canImport(Network)
import Network
#endif

/// Whether the device is on Wi-Fi or a wired network, where frames that are not about an error may be sent.
final class NetworkWatch: @unchecked Sendable {
    private let lock = NSLock()
    private var unmetered = false
    #if canImport(Network)
    private let monitor = NWPathMonitor()
    #endif

    init() {
        #if canImport(Network)
        monitor.pathUpdateHandler = { [weak self] path in
            self?.lock.withLock { self?.unmetered = path.status == .satisfied && !path.isExpensive && !path.isConstrained }
        }
        monitor.start(queue: DispatchQueue(label: "ft-engage-network"))
        #endif
    }

    var isUnmetered: Bool { lock.withLock { unmetered } }
}
