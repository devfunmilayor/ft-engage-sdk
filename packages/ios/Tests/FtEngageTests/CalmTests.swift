import XCTest
@testable import FtEngage

final class CalmTests: XCTestCase {
    private final class Clock: @unchecked Sendable { var at = Date(timeIntervalSince1970: 1_764_234_000) }
    private final class Feed: @unchecked Sendable { var body: String? }
    private final class Seen: @unchecked Sendable {
        var shown: [InAppMessage] = []
        var gone: [String] = []
    }

    private let storage = MemoryStorage()
    private let clock = Clock()
    private let feed = Feed()

    private func message(_ id: String, essential: Bool = false, event: String = "app.opened", direct: Bool = false) -> [String: Any] {
        ["id": id, "trigger": ["event": event], "layout": "modal", "title": id, "body": "b", "delaySeconds": 0, "maxShows": 5, "minHoursBetween": 0, "essential": essential, "direct": direct]
    }

    private func set(_ calm: [String: Any], _ messages: [[String: Any]]) {
        let data = try! JSONSerialization.data(withJSONObject: ["messages": messages, "calm": calm])
        feed.body = String(data: data, encoding: .utf8)
    }

    private func make() -> (InAppEngine, Seen) {
        let clock = clock, feed = feed
        let engine = InAppEngine(storage: storage, now: { clock.at }, deliver: { $0() })
        engine.bind(report: { _, _ in }, fetch: { feed.body })
        let seen = Seen()
        engine.subscribe { seen.shown.append($0) }
        engine.onWithdraw { seen.gone.append($0.id) }
        return (engine, seen)
    }

    private func open(_ w: (InAppEngine, Seen), _ event: String = "app.opened", screen: String? = nil) -> InAppMessage? {
        let before = w.1.shown.count
        w.0.onEvent(event, screen: screen)
        return w.1.shown.count > before ? w.1.shown.last : nil
    }

    private func see(_ engine: InAppEngine, _ m: InAppMessage) {
        engine.shown(m)
        engine.dismissed(m)
    }

    func testTheDailyLimitHoldsAcrossMessagesRestartsAndOffline() async {
        set(["popupDailyCap": 2], [message("a"), message("b")])
        let one = make()
        await one.0.refresh(force: true)
        see(one.0, open(one)!)
        see(one.0, open(one)!)
        XCTAssertNil(open(one))
        feed.body = nil
        let later = make()
        XCTAssertNil(open(later))
        clock.at += 25 * 3600
        XCTAssertNotNil(open(later))
    }

    func testNothingShowsOnAMarkedScreenAndWhatIsUpComesDown() async {
        set(["sensitiveScreens": ["otp"]], [message("a"), message("reply", essential: true, direct: true)])
        let one = make()
        one.0.screenChanged("otp")
        await one.0.refresh(force: true)
        XCTAssertNil(open(one, screen: "otp"))
        one.0.offerHelp(code: "x", help: HelpText(title: "t", body: "b"))
        XCTAssertTrue(one.1.shown.isEmpty)
        XCTAssertNotNil(open(one, screen: "home"))
        one.0.screenChanged("otp")
        XCTAssertEqual(one.1.gone, one.1.shown.map(\.id))
        one.0.screenChanged("home")
        one.0.setSensitiveScreens(["pin"])
        XCTAssertNil(open(one, screen: "pin"))
    }

    func testAFailedPaymentHoldsPromotionsOfflineUntilOneWorks() async {
        set(["paymentHoldHours": 24], [message("offer"), message("rescue", essential: true, event: "payment.failed")])
        let one = make()
        await one.0.refresh(force: true)
        feed.body = nil
        let rescue = open(one, "payment.failed")!
        XCTAssertEqual(rescue.id, "rescue")
        see(one.0, rescue)
        let later = make()
        XCTAssertNil(open(later))
        later.0.onEvent("payment.succeeded", screen: nil)
        XCTAssertEqual(open(later)?.id, "offer")
    }
}
