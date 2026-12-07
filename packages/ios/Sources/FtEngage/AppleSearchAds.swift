import Foundation
#if canImport(AdServices)
import AdServices
#endif

/// The Apple Search Ads attribution token from AdServices, on iOS 14.3 and later. Reading it needs no permission
/// prompt; the server exchanges it with Apple and only learns whether the install came from a Search Ads campaign.
enum AppleSearchAds {
    static func token() -> String? {
        #if canImport(AdServices) && !targetEnvironment(simulator)
        if #available(iOS 14.3, macOS 11.1, macCatalyst 14.3, *) {
            return try? AAAttribution.attributionToken()
        }
        #endif
        return nil
    }
}
