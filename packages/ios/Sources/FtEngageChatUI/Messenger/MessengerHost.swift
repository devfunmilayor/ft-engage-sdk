#if os(iOS)
import FtEngage
import SwiftUI
import UIKit

/// What the messenger can be given by the app. All optional.
public struct EngageMessengerOptions {
    /// Voice calls: pass `engageCallAudio` from `FtEngageCalls`. Without it there are no call buttons.
    public var calls: CallAudioFactory?
    public var help: EngageHelpSource?
    public var topics: [EngageTopic]
    /// Opens the action of an update; without it `https` links open in the browser.
    public var onOpenUpdate: ((InboxMessage, String?) -> Void)?
    public var tab: MessengerTab?

    public init(calls: CallAudioFactory? = nil, help: EngageHelpSource? = nil, topics: [EngageTopic] = [], onOpenUpdate: ((InboxMessage, String?) -> Void)? = nil, tab: MessengerTab? = nil) {
        self.calls = calls
        self.help = help
        self.topics = topics
        self.onOpenUpdate = onOpenUpdate
        self.tab = tab
    }
}

/// Keeps the messenger and its own cards out of screen text and tap labels.
struct ConversationMark: UIViewRepresentable {
    func makeUIView(context: Context) -> EngageConversationView {
        let view = EngageConversationView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: EngageConversationView, context: Context) {}
}

enum MessengerDetail: Equatable {
    case thread
    case tickets
    case ticket(String)
    case update(String)
    case article(HelpArticle)
    case call(CallItem)
}

/// What the messenger adds to the chat screen it shows. Nil when the chat screen is used on its own.
struct ChatExtras {
    var canCall: Bool
    var onCall: () -> Void
    var onBack: () -> Void
    var attachments: Bool
    var voiceNotes: Bool
    var pinned = false
    var onPin: () -> Void = {}
    var reactions = false
    /// Nil when one chat cannot be muted on its own.
    var muted: Bool?
    var onMute: () -> Void = {}
    /// Present when the signed in person can have this chat emailed to them.
    var onEmail: (() -> Void)?
}

private struct ChatExtrasKey: EnvironmentKey {
    static let defaultValue: ChatExtras? = nil
}

extension EnvironmentValues {
    var chatExtras: ChatExtras? {
        get { self[ChatExtrasKey.self] }
        set { self[ChatExtrasKey.self] = newValue }
    }
}

/// Where the walkthrough's spotlight goes: each real control reports its own place.
struct AnchorKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) { value.merge(nextValue()) { _, b in b } }
}

extension View {
    func tourAnchor(_ name: String) -> some View {
        background(GeometryReader { g in Color.clear.preference(key: AnchorKey.self, value: [name: g.frame(in: .global)]) })
    }
}

@available(iOS 16.0, *)
struct MessengerColors {
    let palette: ChatPalette
    let dark: Bool

    init(theme: ChatTheme, dark: Bool) {
        palette = ChatPalette(theme: theme, dark: dark)
        self.dark = dark
    }

    private func pick(_ light: UInt32, _ night: UInt32) -> Color {
        let v = dark ? night : light
        return Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }

    var accent: Color { palette.accent }
    /// Black or white, whichever reads on the company colour.
    var onAccent: Color { luminance(accent) > 0.4 ? pick(0x13181B, 0x13181B) : .white }
    var bg: Color { pick(0xFFFFFF, 0x15181A) }
    var alt: Color { pick(0xF3F5F6, 0x1D2124) }
    var line: Color { pick(0xE3E7E9, 0x2B3034) }
    var ink: Color { pick(0x13181B, 0xEEF1F2) }
    var muted: Color { pick(0x596268, 0xA3ADB3) }
    var red: Color { pick(0xC8322B, 0xFF7A72) }
    var green: Color { pick(0x13803F, 0x13803F) }
    var online: Color { pick(0x22A861, 0x22A861) }
    var soft: Color { accent.opacity(dark ? 0.24 : 0.11) }

    /// Coloured text: a light company colour is darkened (or lifted in dark mode) until it reads.
    var accentText: Color {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(accent).getRed(&r, green: &g, blue: &b, alpha: &a)
        let back = luminance(bg)
        for _ in 0..<20 {
            let l = luminance(Color(red: r, green: g, blue: b))
            if (max(l, back) + 0.05) / (min(l, back) + 0.05) >= 4.5 { break }
            let to: CGFloat = dark ? 1 : 0
            r += (to - r) * 0.1
            g += (to - g) * 0.1
            b += (to - b) * 0.1
        }
        return Color(red: r, green: g, blue: b)
    }

    private func luminance(_ c: Color) -> CGFloat {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(c).getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ v: CGFloat) -> CGFloat { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }
}

@available(iOS 16.0, *)
enum MessengerWords {
    static func date(_ at: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: at) ?? ISO8601DateFormatter().date(from: at)
    }

    static func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func listTime(_ d: Date?) -> String {
        guard let d else { return "" }
        let cal = Calendar.current
        let ago = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0
        if ago <= 0 { return clock(d) }
        if ago == 1 { return "Yesterday" }
        return ago < 7 ? d.formatted(.dateTime.weekday(.abbreviated)) : d.formatted(.dateTime.day().month(.abbreviated))
    }

    static func listTime(_ at: String) -> String { listTime(date(at)) }
    static func spoken(_ s: Int) -> String { s < 60 ? "\(s) s" : "\(s / 60) min \(String(format: "%02d", s % 60)) s" }
    static func timer(_ s: Int) -> String { "\(s / 60):\(String(format: "%02d", s % 60))" }
    static func callName(_ c: CallItem) -> String { c.agentName ?? "Support line" }

    static func callLine(_ c: CallItem) -> String {
        let word = c.direction == "missed" ? "Missed" : c.direction == "dialled" ? "Dialled" : "Received"
        if let s = c.seconds { return "\(word), \(spoken(s))" }
        if c.reason == "no_answer", c.direction == "dialled" { return "\(word), no answer" }
        if c.reason == "declined" { return "\(word), declined" }
        if c.reason == "cancelled", c.direction == "dialled" { return "\(word), cancelled" }
        return word
    }
}
#endif
