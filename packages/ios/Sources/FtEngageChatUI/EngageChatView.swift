#if os(iOS)
import FtEngage
import SwiftUI
import UIKit

/// The ready-made chat screen: replies, photos, voice notes, read ticks, typing, offline sending, locked endings and an
/// animated rating. Present it in a sheet or push it: `EngageChatView(chat: chat)`.
@available(iOS 16.0, *)
public struct EngageChatView: View {
    @ObservedObject private var chat: FtEngageChat
    private let emojiBase: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @State private var replyTo: ChatMessage?
    @State private var flash: String?
    @State private var search: String?
    private var searching: Bool { !(search ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
    @State private var rating = false
    @State private var asked: Set<String> = []
    @State private var backOnline = false
    @State private var observers: [NSObjectProtocol] = []

    /// `emojiBase`: where the animated rating emoji come from (your own copy of Noto Animated Emoji, for example).
    public init(chat: FtEngageChat, emojiBase: String = "https://fonts.gstatic.com/s/e/notoemoji/latest") {
        self.chat = chat
        self.emojiBase = emojiBase
    }

    @Environment(\.chatExtras) private var extras
    private var snap: ChatSnapshot { chat.snapshot }
    private var palette: ChatPalette { ChatPalette(theme: snap.theme, dark: scheme == .dark) }

    private var status: String {
        if let t = snap.agentTyping { return "\(t) is typing…" }
        switch snap.conversation?.state {
        case "agent": return "Online"
        case "queued": return "Connecting you to a person"
        case "ended": return "Chat ended"
        case "bot": return "AI assistant"
        default: return "We usually reply in a few minutes"
        }
    }

    public var body: some View {
        let p = palette
        Group {
            if snap.blockScreenshots {
                SecureContainer { screen(p) }.ignoresSafeArea()
            } else {
                screen(p)
            }
        }
        .onAppear(perform: appear)
        .onDisappear(perform: disappear)
        .onChange(of: snap.conversation?.id) { _ in search = nil }
        .onChange(of: snap.status) { [old = snap.status] new in
            if old == "offline", new == "ready" {
                withAnimation { backOnline = true }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { withAnimation { backOnline = false } }
            }
        }
        .onChange(of: snap.conversation?.ended ?? false) { ended in
            guard ended, let c = snap.conversation, c.rating == nil, !asked.contains(c.id) else { return }
            asked.insert(c.id)
            rating = true
        }
        .sheet(isPresented: $rating) {
            ChatRatingSheet(palette: p, emojiBase: emojiBase) { r, comment in Task { await chat.rate(r, comment: comment) } }
        }
    }

    private func screen(_ p: ChatPalette) -> some View {
        VStack(spacing: 0) {
            header(p)
            searchBar(p)
            banner
            thread(p)
            conductNotice
            footer(p)
        }
        .background(p.bg.ignoresSafeArea())
    }

    private func header(_ p: ChatPalette) -> some View {
        let head = extras == nil ? p.header : p.card
        let onHead = extras == nil ? p.onHeader : p.ink
        return HStack(spacing: 10) {
            Button { if let extras { extras.onBack() } else { dismiss() } } label: { Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)) }
                .accessibilityLabel("Back")
            let team = snap.theme.teamName ?? "Support"
            let withRep = snap.conversation?.state == "agent"
            let name = withRep ? (snap.conversation?.agentName ?? team) : team
            let photo = withRep ? (snap.conversation?.agentAvatarUrl ?? snap.theme.avatarUrl) : snap.theme.avatarUrl
            ZStack(alignment: .bottomTrailing) {
                ZStack {
                    Circle().fill(onHead.opacity(0.18))
                    if let a = photo, let url = URL(string: a) {
                        AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Text(String(name.prefix(1))) }.clipShape(Circle())
                    } else {
                        Text(String(name.prefix(1))).font(.system(size: 16, weight: .bold))
                    }
                }
                .frame(width: 36, height: 36)
                if withRep {
                    Circle().fill(Color(red: 0.13, green: 0.77, blue: 0.37)).frame(width: 11, height: 11)
                        .overlay(Circle().stroke(head, lineWidth: 2)).accessibilityLabel("Online")
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(name).font(.system(size: 16, weight: .bold)).lineLimit(1)
                HStack(spacing: 4) {
                    if snap.conversation?.state == "bot", snap.agentTyping == nil {
                        Image(systemName: "sparkles").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                    }
                    Text(status).font(.system(size: 12.5)).lineLimit(1)
                }
                .opacity(0.85).id(status).transition(.opacity)
            }
            .animation(.easeOut(duration: 0.2), value: status)
            Spacer()
            if let c = snap.conversation, !c.ended, c.state != "agent" {
                Button { Task { await chat.talkToPerson() } } label: { Image(systemName: "person.wave.2") }
                    .accessibilityLabel("Talk to a person")
            }
            if let extras, extras.canCall {
                Button(action: extras.onCall) { Image(systemName: "phone") }
                    .accessibilityLabel("Call")
                    .tourAnchor("callButton")
            }
            Menu {
                Toggle(isOn: Binding(get: { snap.notify }, set: { on in Task { await chat.setNotifications(on) } })) {
                    Label("Chat notifications", systemImage: "bell")
                }
                if extras != nil {
                    Button { search = "" } label: { Label("Search in this chat", systemImage: "magnifyingglass") }
                }
                if let extras, snap.conversation != nil {
                    Button(action: extras.onPin) { Label(extras.pinned ? "Unpin chat" : "Pin chat", systemImage: extras.pinned ? "pin.slash" : "pin") }
                }
                if let extras, snap.conversation != nil, let muted = extras.muted {
                    Button(action: extras.onMute) { Label(muted ? "Unmute this chat" : "Mute this chat", systemImage: muted ? "bell" : "bell.slash") }
                }
                if snap.conversation != nil, let email = extras?.onEmail {
                    Button(action: email) { Label("Email me a copy", systemImage: "envelope") }
                }
                if let c = snap.conversation, !c.ended {
                    Button(role: .destructive) { Task { await chat.end() } } label: { Label("End chat", systemImage: "xmark.circle") }
                }
            } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
        }
        .font(.system(size: 19))
        .foregroundStyle(onHead)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(head.ignoresSafeArea(edges: .top))
    }

    @ViewBuilder private func searchBar(_ p: ChatPalette) -> some View {
        if search != nil {
            let n = searchMessages(snap.messages, search ?? "").count
            HStack(spacing: 8) {
                TextField("Search in this chat", text: Binding(get: { search ?? "" }, set: { search = $0 }))
                    .textFieldStyle(.roundedBorder).autocorrectionDisabled()
                if searching { Text(n == 1 ? "1 match" : "\(n) matches").font(.system(size: 12.5)).foregroundStyle(p.muted) }
                Button { search = nil } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel("Close search").tint(p.ink)
            }
            .padding(.leading, 14).padding(.trailing, 4).background(p.card)
        }
    }

    @ViewBuilder private var banner: some View {
        if snap.status == "offline" || backOnline {
            Text(backOnline ? "Back online" : "You're offline. Messages will send when you're back.")
                .font(.system(size: 12.5))
                .foregroundStyle(backOnline ? Color(red: 0.05, green: 0.36, blue: 0.21) : Color(red: 0.42, green: 0.31, blue: 0))
                .frame(maxWidth: .infinity).padding(8)
                .background(backOnline ? Color(red: 0.87, green: 0.96, blue: 0.91) : Color(red: 1, green: 0.96, blue: 0.84))
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder private var conductNotice: some View {
        if let c = snap.conduct {
            let tone = c.strict ? Color(red: 0.71, green: 0.14, blue: 0.09) : Color(red: 0.54, green: 0.35, blue: 0)
            let fill = c.strict ? Color(red: 1, green: 0.93, blue: 0.92) : Color(red: 1, green: 0.96, blue: 0.84)
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: c.strict ? "exclamationmark.shield.fill" : "exclamationmark.circle").font(.system(size: 18))
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.strict ? "Strict warning" : "Please keep it respectful").font(.system(size: 13, weight: .bold))
                    Text(c.text).font(.system(size: 12.5))
                }
                Spacer(minLength: 0)
                Button { chat.dismissConduct() } label: { Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)) }
                    .accessibilityLabel("Close")
            }
            .foregroundStyle(tone)
            .padding(12)
            .background(fill)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 10).padding(.bottom, 6)
            .accessibilityElement(children: .combine)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onAppear {
                guard !c.strict else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 9) { if chat.snapshot.conduct == c { chat.dismissConduct() } }
            }
        }
    }

    private func thread(_ p: ChatPalette) -> some View {
        let shown = searchMessages(snap.messages, search ?? "")
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if snap.hasOlder, searching {
                        Button("Search earlier messages") { Task { await chat.loadOlder() } }.tint(p.accent).frame(minHeight: 44)
                    } else if snap.hasOlder {
                        ProgressView().padding().onAppear { Task { await chat.loadOlder() } }
                    }
                    if searching, shown.isEmpty {
                        Text("No message has that word.").foregroundStyle(p.muted).padding(24)
                    } else if snap.messages.isEmpty {
                        Text(snap.theme.greeting).font(.system(size: 17, weight: .semibold)).foregroundStyle(p.ink)
                            .multilineTextAlignment(.center).padding(40)
                    }
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, m in
                        row(m, prev: i > 0 ? shown[i - 1] : nil, p).id(m.pending == true ? "c:\(m.clientId ?? m.id)" : m.id)
                    }
                    if snap.agentTyping != nil, !searching {
                        HStack {
                            TypingDots(color: p.faint).padding(.horizontal, 14).padding(.vertical, 13)
                                .background(p.card, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(p.line))
                            Spacer()
                        }
                        .padding(.top, 8).transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                    Color.clear.frame(height: 1).id("bottom").onAppear { chat.seen() }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
            }
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
            .onChange(of: snap.messages.last?.id) { _ in withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: flash) { id in if let id { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
        }
    }

    @ViewBuilder private func row(_ m: ChatMessage, prev: ChatMessage?, _ p: ChatPalette) -> some View {
        let cal = Calendar.current
        if prev == nil || !cal.isDate(prev!.date, inSameDayAs: m.date) {
            ChatChip(text: m.date.formatted(date: .abbreviated, time: .omitted), palette: p)
        }
        if m.isSystem, m.meta?.event == "call", let extras {
            callCard(m, extras, p)
        } else if m.isSystem {
            ChatChip(text: ChatWords.system(m), palette: p, warn: m.meta?.event == "screenshot" || m.meta?.event == "recording_started",
                     photo: m.meta?.event == "joined" ? m.meta?.avatarUrl : nil)
        } else {
            let first = prev == nil || prev!.author != m.author || prev!.isSystem || m.date.timeIntervalSince(prev!.date) > 180
            ChatBubbleView(message: m, first: first, snapshot: snap, chat: chat, palette: p, highlight: flash == m.id, query: search ?? "", onReply: { r in
                withAnimation(.easeOut(duration: 0.2)) { replyTo = r }
            }, onJump: { id in
                flash = id
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { if flash == id { flash = nil } }
            }, reactions: extras?.reactions ?? false)
            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
        }
    }

    /// A finished or missed call in the thread, with call back.
    private func callCard(_ m: ChatMessage, _ extras: ChatExtras, _ p: ChatPalette) -> some View {
        let missed = m.meta?.callStatus == "missed"
        let alert = m.meta?.callAlert == true
        let tint = alert ? Color.red : p.accent
        let detail = !missed && m.meta?.seconds != nil ? "\(MessengerWords.spoken(m.meta!.seconds!)), recorded" : MessengerWords.clock(m.date)
        return HStack(spacing: 12) {
            Image(systemName: missed ? "phone.down" : "phone").foregroundStyle(tint).frame(width: 40, height: 40).background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(m.meta?.callTitle ?? "Voice call").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.ink)
                Text(detail).font(.system(size: 12.5)).foregroundStyle(p.muted)
            }
            if extras.canCall {
                Button(snap.conversation?.ended == true ? "Request a call back" : "Call back", action: extras.onCall).font(.system(size: 14, weight: .semibold)).tint(p.accent)
            }
        }
        .padding(12).background(p.card, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(p.line))
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
    }

    @ViewBuilder private func footer(_ p: ChatPalette) -> some View {
        if snap.status == "paused" || snap.status == "off" {
            Text("Chat is unavailable right now. Please try again later.").foregroundStyle(p.muted).multilineTextAlignment(.center).padding(18)
        } else if let c = snap.conversation, c.ended {
            VStack(spacing: 10) {
                Label("This chat has ended.", systemImage: "lock.fill").font(.system(size: 14)).foregroundStyle(p.muted)
                Button { withAnimation { chat.startNewChat() } } label: {
                    Text("Start a new chat").font(.system(size: 15, weight: .semibold)).padding(.horizontal, 22).padding(.vertical, 12)
                        .foregroundStyle(p.bg).background(p.ink, in: Capsule())
                }
            }
            .padding(14)
        } else {
            ChatComposerView(chat: chat, palette: p, replyTo: $replyTo)
        }
    }

    private func appear() {
        chat.show()
        let center = NotificationCenter.default
        let chat = self.chat
        observers = [
            center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in chat.hide() }
            },
            center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in chat.show() }
            },
            center.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil, queue: .main) { _ in
                Task { @MainActor in await chat.captured("screenshot") }
            },
            center.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main) { note in
                let on = (note.object as? UIScreen)?.isCaptured ?? false
                Task { @MainActor in await chat.captured(on ? "recording_started" : "recording_stopped") }
            },
        ]
    }

    private func disappear() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        chat.hide()
    }
}

/// When the company turns on "Block screenshots in chat", the chat is drawn inside a secure text field's layer, which
/// iOS leaves blank in screenshots and recordings. If iOS ever changes that layer, the chat simply shows as normal.
@available(iOS 16.0, *)
struct SecureContainer<Content: View>: UIViewRepresentable {
    @ViewBuilder let content: () -> Content

    final class Coordinator {
        var host: UIHostingController<Content>?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    private static func pin(_ v: UIView, to o: UIView) {
        v.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            v.leadingAnchor.constraint(equalTo: o.leadingAnchor), v.trailingAnchor.constraint(equalTo: o.trailingAnchor),
            v.topAnchor.constraint(equalTo: o.topAnchor), v.bottomAnchor.constraint(equalTo: o.bottomAnchor),
        ])
    }

    func makeUIView(context: Context) -> UIView {
        let box = UIView()
        let field = UITextField()
        field.isSecureTextEntry = true
        box.addSubview(field)
        Self.pin(field, to: box)
        let host = UIHostingController(rootView: content())
        host.view.backgroundColor = .clear
        context.coordinator.host = host
        let canvas = field.subviews.first ?? box
        canvas.isUserInteractionEnabled = true
        canvas.addSubview(host.view)
        Self.pin(host.view, to: box)
        return box
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.host?.rootView = content()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}
#endif
