#if os(iOS)
import SwiftUI
import UIKit
import XCTest
@testable import FtEngage
@testable import FtEngageChatUI

private final class Store: EngageStorage, @unchecked Sendable {
    var v: [String: String] = [:]
    func get(_ key: String) -> String? { v[key] }
    func set(_ key: String, _ value: String?) { v[key] = value }
}

private struct Offline: ChatHttp {
    func send(_ method: String, _ url: URL, headers: [String: String], body: Data?) async throws -> (Int, Data) { (500, Data()) }
    func put(_ url: URL, headers: [String: String], body: Data) async throws -> Int { 500 }
}

@available(iOS 16.0, *)
@MainActor
final class MessengerReadingTests: XCTestCase {
    private func settle() async throws {
        for _ in 0..<20 { try await Task.sleep(nanoseconds: 50_000_000) }
    }

    private func named(_ title: String, in view: UIView) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.frame = CGRect(x: 20, y: 200, width: 200, height: 44)
        view.addSubview(button)
        return button
    }

    func testNothingOnTheMessengerIsNamedOrRead() async throws {
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: Store(), http: Offline())
        defer { chat.dispose() }
        let host = UIHostingController(rootView: EngageMessengerView(chat: chat))
        host.title = "Ada"
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await settle()
        let button = named("Call Ada", in: host.view)
        XCTAssertNil(tapLabel(button))
        let read = readScreen(window: window)
        XCTAssertNil(read.title)
        XCTAssertEqual(read.buttons, [])
        XCTAssertEqual(read.texts, [])

        let alert = UIAlertController(title: "Ada is calling", message: nil, preferredStyle: .alert)
        host.present(alert, animated: false)
        try await settle()
        XCTAssertNil(readScreen(window: window).dialog)
        XCTAssertEqual(readScreen(window: window).texts, [])
    }

    func testNothingOnAWideMessengerIsReadEither() async throws {
        let chat = await FtEngageChat.start(chatKey: "ck_test_x", endpoint: URL(string: "https://api.test")!, storage: Store(), http: Offline())
        defer { chat.dispose() }
        let host = UIHostingController(rootView: EngageMessengerView(chat: chat))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 1024, height: 768))
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await settle()
        let read = readScreen(window: window)
        XCTAssertEqual(read.buttons, [])
        XCTAssertEqual(read.texts, [])
    }

    func testTheSameButtonElsewhereKeepsItsWords() async throws {
        let plain = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = plain
        window.makeKeyAndVisible()
        let button = named("Send", in: plain.view)
        XCTAssertEqual(tapLabel(button), "Send")
        XCTAssertEqual(readScreen(window: window).buttons, ["Send"])
    }
}
#endif
