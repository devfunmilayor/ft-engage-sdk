#if os(iOS)
import FtEngage
import SwiftUI

let ratingFaces = ["😠", "😕", "😐", "🙂", "😍"]
let ratingWords = ["Very bad", "Bad", "Okay", "Good", "Loved it"]
let notoCodes = ["1f620", "1f615", "1f610", "1f642", "1f60d"]

@available(iOS 16.0, *)
struct ChatPalette {
    let accent: Color
    let dark: Bool
    let server: ChatColorSet?

    init(hex: String?, dark: Bool) {
        self.init(theme: ChatTheme(accent: hex), dark: dark)
    }

    /// The server's palette for this mode when it sends one; otherwise made from the accent.
    init(theme: ChatTheme, dark: Bool) {
        self.dark = dark
        server = dark ? theme.colors?.dark : theme.colors?.light
        accent = Self.hex(server?.accent ?? theme.accent) ?? Self.c(0x0E7C66)
    }

    static func hex(_ s: String?) -> Color? {
        guard let s, s.count == 7, s.hasPrefix("#"), let v = UInt64(s.dropFirst(), radix: 16) else { return nil }
        return c(UInt32(v))
    }

    private static func c(_ v: UInt32) -> Color { Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255) }
    var bg: Color { Self.hex(server?.background) ?? Self.c(dark ? 0x0E1014 : 0xF5F6F8) }
    var card: Color { Self.hex(server?.theirs) ?? (dark ? Self.c(0x16181D) : .white) }
    var ink: Color { Self.hex(server?.onTheirs) ?? Self.c(dark ? 0xF2F3F5 : 0x0A0B0E) }
    var muted: Color { Self.hex(server?.muted) ?? Self.c(dark ? 0xA7ADB8 : 0x5A606B) }
    var faint: Color { Self.c(dark ? 0x6B717C : 0x9AA0AA) }
    var line: Color { Self.c(dark ? 0x23262D : 0xE6E8EC) }
    var mine: Color { Self.hex(server?.mine) ?? accent.opacity(dark ? 0.28 : 0.14) }
    var onMine: Color { Self.hex(server?.onMine) ?? ink }
    var header: Color { Self.hex(server?.header) ?? accent }
    var onHeader: Color { Self.hex(server?.onHeader) ?? .white }
    var onAccent: Color { Self.hex(server?.onAccent) ?? .white }
    var tick: Color { Self.hex(server?.tick) ?? accent }
    var link: Color { Self.hex(server?.link) ?? accent }
}

@available(iOS 16.0, *)
enum ChatWords {
    /// System lines worded for the customer: "You ended the chat", "Ada joined the chat".
    static func system(_ m: ChatMessage) -> String {
        let meta = m.meta
        let who = meta?.by == "customer" ? "You" : (meta?.name ?? "The team")
        let r = min(4, max(0, (meta?.rating ?? 3) - 1))
        switch meta?.event {
        case "joined": return "\(meta?.name ?? "Someone from the team") joined the chat"
        case "ended": return meta?.by == "auto" ? "This chat closed after 24 hours without messages" : "\(who) ended the chat"
        case "screenshot": return "\(who) took a screenshot"
        case "recording_started": return "\(who) started recording the screen"
        case "recording_stopped": return "\(who) stopped recording the screen"
        case "rated": return "You rated this chat \(ratingFaces[r]) \(ratingWords[r])"
        default: return m.body
        }
    }

    static func author(_ m: ChatMessage) -> String {
        switch m.author {
        case "customer": return "You"
        case "bot": return "AI assistant"
        case "agent": return m.authorName ?? "Team"
        default: return ""
        }
    }

    static func preview(_ m: ChatMessage) -> String {
        if m.deleted == true { return "Deleted message" }
        switch m.kind {
        case "image": return m.body.isEmpty ? "📷 Photo" : "📷 \(m.body)"
        case "voice": return "🎤 Voice note"
        case "file": return "📄 \(m.attachment?.name ?? "Document")"
        default: return m.body
        }
    }

    static func clock(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }

    static func duration(_ ms: Int) -> String {
        let s = Int((Double(ms) / 1000).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

@available(iOS 16.0, *)
struct Ticks: View {
    let message: ChatMessage
    let conversation: ChatConversation?
    let palette: ChatPalette

    var body: some View {
        let read = conversation.map { message.seq <= $0.agentReadSeq } ?? false
        let pending = message.pending == true
        Group {
            if pending {
                Image(systemName: "clock")
            } else {
                ZStack {
                    Image(systemName: "checkmark").offset(x: -3)
                    Image(systemName: "checkmark").offset(x: 2)
                }
            }
        }
        .font(.system(size: 10, weight: .bold))
        .foregroundStyle(read ? palette.tick : palette.faint)
        .frame(width: 16)
        .animation(.easeOut(duration: 0.22), value: read)
        .accessibilityLabel(pending ? (message.failed == true ? "Waiting for the network" : "Sending") : read ? "Read" : "Delivered")
    }
}

@available(iOS 16.0, *)
struct TypingDots: View {
    let color: Color
    @State private var on = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3) { i in
                Circle().fill(color).frame(width: 7, height: 7)
                    .offset(y: on ? -3 : 2)
                    .animation(.easeInOut(duration: 0.45).repeatForever().delay(Double(i) * 0.15), value: on)
            }
        }
        .onAppear { on = true }
        .accessibilityLabel("Typing")
    }
}

@available(iOS 16.0, *)
struct ChatChip: View {
    let text: String
    let palette: ChatPalette
    var warn = false
    /// The rep's photo, on "joined" lines.
    var photo: String?

    var body: some View {
        HStack(spacing: 6) {
            if let photo, let url = URL(string: photo) {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { palette.line }
                    .frame(width: 18, height: 18).clipShape(Circle())
            }
            Text(text)
        }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(warn ? Color(red: 0.42, green: 0.31, blue: 0) : palette.muted)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(warn ? Color(red: 1, green: 0.96, blue: 0.84) : palette.card, in: Capsule())
            .overlay(Capsule().strokeBorder(palette.line))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
    }
}

/// A rep's photo or initial, or a sparkle for the AI assistant, beside the first bubble of a group.
@available(iOS 16.0, *)
struct RepAvatar: View {
    let message: ChatMessage
    let palette: ChatPalette

    var body: some View {
        ZStack {
            Circle().fill(palette.accent)
            if message.author == "bot" {
                Image(systemName: "sparkles").font(.system(size: 11, weight: .bold)).foregroundStyle(palette.onAccent)
            } else if let a = message.authorAvatarUrl, let url = URL(string: a) {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { initial }.clipShape(Circle())
            } else {
                initial
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }

    private var initial: some View {
        Text(String((message.authorName ?? "T").prefix(1)).uppercased()).font(.system(size: 11, weight: .bold)).foregroundStyle(palette.onAccent)
    }
}

@available(iOS 16.0, *)
struct QuoteBox: View {
    let message: ChatMessage
    let palette: ChatPalette
    var onTap: (() -> Void)?
    var onClose: (() -> Void)?

    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(palette.accent).frame(width: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(ChatWords.author(message)).font(.system(size: 12.5, weight: .bold)).foregroundStyle(palette.accent)
                Text(ChatWords.preview(message)).font(.system(size: 13)).foregroundStyle(palette.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(palette.muted) }
                    .accessibilityLabel("Cancel reply")
            }
        }
        .padding(8)
        .background(palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .contentShape(Rectangle())
        .onTapGesture { onTap?() }
    }
}
#endif
