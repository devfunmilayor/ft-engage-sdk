import Foundation

/// Money an event earned, kept apart from the event's properties so the platform can total it without ever
/// reading free text.
///
/// `amountMinor` is the smallest unit of the currency (kobo for NGN, cents for USD), so `250000` with `"NGN"`
/// is ₦2,500. `currency` is the three letter ISO code in capitals.
public struct Revenue: Sendable, Equatable {
    public let amountMinor: Int64
    public let currency: String

    /// Throws `RevenueError` for an amount outside 0 to 1,000,000,000,000 or a currency that is not three capital letters.
    public init(_ amountMinor: Int64, _ currency: String) throws {
        guard (0...1_000_000_000_000).contains(amountMinor) else { throw RevenueError.amount }
        guard currency.utf8.count == 3, currency.utf8.allSatisfy({ (65...90).contains($0) }) else { throw RevenueError.currency }
        self.amountMinor = amountMinor
        self.currency = currency
    }

    var json: [String: Any] { ["amount": amountMinor, "currency": currency] }
}

public enum RevenueError: Error {
    /// Not a whole number of the smallest unit from 0 to 1,000,000,000,000.
    case amount
    /// Not a three letter ISO code in capitals, such as NGN.
    case currency
}
