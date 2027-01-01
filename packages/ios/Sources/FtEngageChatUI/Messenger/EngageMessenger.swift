#if os(iOS)
import FtEngage
import SwiftUI
import UIKit

/// The messenger: chats, calls, updates and help in one place. `EngageChatView` still works on its own.
@available(iOS 16.0, *)
@MainActor
public enum EngageMessenger {
    /// Presents the messenger over whatever is showing.
    public static func open(_ chat: FtEngageChat, options: EngageMessengerOptions = EngageMessengerOptions()) {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              var top = scene.windows.first(where: \.isKeyWindow)?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        EngageScreenShare.attach(chat)
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        host.rootView = AnyView(EngageMessengerView(chat: chat, options: options) { [weak host] in host?.dismiss(animated: true) })
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
    }
}

/// The messenger as a view, for apps that place it themselves.
@available(iOS 16.0, *)
public struct EngageMessengerView: View {
    @ObservedObject private var chat: FtEngageChat
    @StateObject private var data: MessengerData
    @ObservedObject private var calls = MessengerCalls.shared
    private let options: EngageMessengerOptions
    private let onClose: (() -> Void)?
    @State private var chosen: MessengerTab?
    @State private var detail: MessengerDetail?
    @State private var touring: [TourStep]?
    @State private var offered = false
    @State private var anchors: [String: CGRect] = [:]
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase

    public init(chat: FtEngageChat, options: EngageMessengerOptions = EngageMessengerOptions(), onClose: (() -> Void)? = nil) {
        self.chat = chat
        self.options = options
        self.onClose = onClose
        _data = StateObject(wrappedValue: MessengerData(chat: chat))
        _chosen = State(initialValue: options.tab)
    }
    @State private var emailLine: String?

    private var s: MessengerSnapshot { data.snapshot }
    private var theme: ChatTheme { s.theme.flatMap { $0.accent == nil ? nil : $0 } ?? chat.snapshot.theme }
    private var colors: MessengerColors { MessengerColors(theme: theme, dark: scheme == .dark) }
    private var help: EngageHelpSource? { options.help ?? (s.features.help ? data.servedHelp : nil) }
    private var tabs: [MessengerTab] { visibleTabs(s.features, help: help != nil) }
    private var current: MessengerTab { (chosen ?? s.features.first).flatMap { tabs.contains($0) ? $0 : nil } ?? tabs[0] }
    private var canCall: Bool { options.calls != nil && data.live && s.features.calls && s.features.customerCalls && s.status == "ready" }

    private func load(_ tab: MessengerTab) {
        let f = s.features
        Task {
            switch tab {
            case .chats: if f.history { await data.loadHistory() }
            case .calls:
                if f.calls, f.history {
                    await data.loadCalls()
                    await data.seeCalls()
                }
            case .updates: if f.inbox { await data.loadInbox() }
            case .help: break
            }
        }
    }

    private func show(_ next: MessengerDetail?) {
        detail = next
        if next != .thread {
            chat.leaveView()
            chat.hide()
        }
    }

    private func showTab(_ tab: MessengerTab) {
        chosen = tab
        show(nil)
        load(tab)
    }

    private func showTickets() {
        show(.tickets)
        Task { await data.loadTickets() }
    }

    private func openChat(_ id: String?) {
        chosen = .chats
        detail = .thread
        if let id { Task { await chat.view(id) } }
    }

    private func newChat(_ topic: String? = nil) {
        if let unfinished = s.history?.first(where: { !$0.ended && $0.thisDevice }) {
            openChat(unfinished.id)
        } else {
            if chat.snapshot.conversation?.ended != false { chat.openNewConversation() }
            chosen = .chats
            detail = .thread
        }
        if let topic { chat.send(topic) }
    }

    /// The project's own topics, which place the chat they open in the right queue.
    private func newChat(served topic: ChatTopicChoice) {
        newChat()
        chat.send(topic.title, topicId: topic.id)
    }

    private var chatExtras: ChatExtras {
        let id = chat.snapshot.conversation?.id
        let muted = id.map { s.features.mutedChats.contains($0) } ?? false
        var extras = ChatExtras(canCall: canCall, onCall: { callTeam(id) }, onBack: { showTab(.chats) }, attachments: s.features.attachments, voiceNotes: s.features.voiceNotes)
        extras.pinned = s.pins.contains(id ?? "")
        extras.onPin = { if let id { data.togglePin(id) } }
        extras.reactions = s.features.reactions
        if s.features.mute, let id {
            extras.muted = muted
            extras.onMute = { Task { await data.setChatMuted(id, !muted) } }
        }
        if s.features.emailCopy, let id { extras.onEmail = { Task { emailLine = await data.emailChat(id) } } }
        return extras
    }

    private func callTeam(_ conversationId: String?) {
        calls.place(data, options.calls, conversationId) { openChat($0) }
    }

    private func replay() {
        show(nil)
        touring = tourSteps(s, help: help != nil, calls: canCall, topics: !options.topics.isEmpty || !s.features.topics.isEmpty)
    }

    private func arrived() {
        guard s.status != "loading", !offered else { return }
        offered = true
        load(current)
        if s.status == "ready", data.tourDue { replay() }
    }

    public var body: some View {
        let c = colors
        ZStack {
            VStack(spacing: 0) {
                ribbon
                if s.status == "offline" {
                    Text("No network. Showing what is saved on this device.").font(.system(size: 12.5)).foregroundStyle(c.ink)
                        .frame(maxWidth: .infinity).padding(8).background(c.alt)
                }
                GeometryReader { geo in
                    // A tablet, or a wide window with room for the list and the open chat together.
                    if geo.size.width >= 720 {
                        HStack(spacing: 0) {
                            VStack(spacing: 0) {
                                list(c).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                                if tabs.count > 1 { tabBar(c) }
                            }
                            .frame(width: 340)
                            c.line.frame(width: 1)
                            Group {
                                if detail == nil {
                                    Blank(colors: c, title: "Nothing selected", text: "Pick something from the list.")
                                } else {
                                    page(c)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        }
                    } else {
                        VStack(spacing: 0) {
                            page(c).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            if detail == nil, tabs.count > 1 { tabBar(c) }
                        }
                    }
                }
            }
            .background(c.bg.ignoresSafeArea())
            .accessibilityHidden(touring != nil || (calls.call != nil && !calls.minimised))
            if let call = calls.call, !calls.minimised {
                CallScreen(colors: c, data: data, call: call, chat: chat, screenShare: s.features.screenShare)
            }
            if let touring {
                TourOverlay(colors: c, steps: touring, anchors: anchors, show: { step in
                    if let tab = step.tab { chosen = tab }
                    detail = step.inChat ? .thread : nil
                }, done: { status, index in
                    self.touring = nil
                    show(nil)
                    Task { await data.saveTour(status, step: index) }
                })
                .ignoresSafeArea()
            }
        }
        .background(ConversationMark())
        .onPreferenceChange(AnchorKey.self) { anchors = $0 }
        .alert("This call is recorded", isPresented: Binding(get: { calls.consent != nil }, set: { if !$0 { calls.consent = nil } })) {
            Button("Agree and call") {
                let go = calls.consent
                calls.consent = nil
                go?()
            }
            Button("Not now", role: .cancel) { calls.consent = nil }
        } message: { Text("We keep recordings to check the quality of our help. Never say your PIN or a one-time code.") }
        .alert(calls.notice ?? "", isPresented: Binding(get: { calls.notice != nil }, set: { if !$0 { calls.notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .task {
            await data.start()
            arrived()
        }
        .onChange(of: s.status) { _ in arrived() }
        .onChange(of: s.call) { _ in calls.follow(data, options.calls) }
        .onChange(of: phase) { p in
            if p == .active, s.status != "loading" { data.overview(["chats", "calls", "inbox", "tickets", "settings", "presence"]) }
            if p == .background { chat.hide() }
        }
        .onDisappear {
            chat.leaveView()
            chat.hide()
        }
    }

    @ViewBuilder private var ribbon: some View {
        if let call = calls.call, calls.minimised {
            Button { calls.minimised = false } label: {
                Text("On a call with \(call.name), tap to return").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 44).background(colors.green)
            }
            .onReceive(call.$phase) { if $0 == .ended { calls.call = nil } }
        }
    }

    @ViewBuilder private func page(_ c: MessengerColors) -> some View {
        switch detail {
        case .thread:
            EngageChatView(chat: chat)
                .environment(\.chatExtras, chatExtras)
                .alert(emailLine ?? "", isPresented: Binding(get: { emailLine != nil }, set: { if !$0 { emailLine = nil } })) { Button("OK", role: .cancel) {} }
        case .tickets:
            TicketsView(colors: c, s: s, back: { show(nil) }, open: { show(.ticket($0)) }, retry: { Task { await data.loadTickets() } }, more: { Task { await data.loadTickets(more: true) } })
        case .ticket(let id):
            TicketView(colors: c, data: data, id: id, changed: s.ticketsChanged, back: { showTickets() }, openChat: { openChat($0) }).id(id)
        case .update(let id):
            UpdateDetailView(colors: c, message: s.inbox?.first { $0.id == id }, back: { show(nil) }) { message, link in
                if let custom = options.onOpenUpdate { custom(message, link) }
                else if let link, link.hasPrefix("https://"), let url = URL(string: link) { UIApplication.shared.open(url) }
            }
        case .article(let article):
            ArticleView(colors: c, article: article, back: { show(nil) }, help: help, chat: s.features.chats ? { newChat() } : nil).id(article.id)
        case .call(let call):
            CallDetailView(colors: c, call: call, back: { show(nil) }, dial: canCall ? { callTeam(call.conversationId) } : nil, openChat: { openChat(call.conversationId) })
        case nil:
            list(c)
        }
    }

    @ViewBuilder private func list(_ c: MessengerColors) -> some View {
        let stopped = s.status == "paused" || s.status == "signin"
        let team = theme.teamName ?? "Support"
        if (current == .chats && !s.features.chats) || (stopped && (current == .chats || current == .calls)) {
            VStack(spacing: 0) {
                MessengerHeader(colors: c, title: current.label, onClose: onClose)
                if s.status == "signin" {
                    Blank(colors: c, title: "Chats could not be opened", text: "We could not confirm your account with \(team). Your history is safe.", action: "Try again") { Task { await data.reload() } }
                } else {
                    Blank(colors: c, title: stopped ? "\(team) chat is paused" : "Chat is not available", text: "Your history is safe. Help articles and updates still work.")
                }
            }
        } else {
            switch current {
            case .chats:
                ChatsTab(colors: c, s: s, chat: chat, topics: options.topics, onClose: onClose, open: { openChat($0) }, new: { newChat($0) }, served: { newChat(served: $0) }, replay: replay,
                         search: { q in Task { await data.loadHistory(q) } }, more: { Task { await data.loadHistory(more: true) } }, tickets: s.features.tickets ? { showTickets() } : nil, retry: { Task { await data.reload() } })
            case .calls:
                CallsTab(colors: c, s: s, onClose: onClose, filter: { f in Task { await data.loadCalls(f) } }, more: { Task { await data.loadCalls(more: true) } },
                         call: canCall ? { callTeam($0) } : nil, open: { detail = .call($0) })
            case .updates:
                UpdatesTab(colors: c, s: s, onClose: onClose, readAll: { ids in Task { await data.readInbox(ids) } }) { m in
                    if !m.read { Task { await data.readInbox([m.id]) } }
                    detail = .update(m.id)
                }
            case .help:
                HelpTab(colors: c, help: help, onClose: onClose, open: { detail = .article($0) }, chat: s.features.chats ? { newChat() } : nil)
            }
        }
    }

    private func tabBar(_ c: MessengerColors) -> some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.self) { t in
                let on = t == current
                let count = t == .chats ? s.badges.chats : t == .calls ? s.badges.missedCalls : t == .updates ? s.badges.inbox : nil
                let icon = t == .chats ? "bubble.left" : t == .calls ? "phone" : t == .updates ? "bell" : "questionmark.circle"
                Button { showTab(t) } label: {
                    VStack(spacing: 2) {
                        Image(systemName: icon).font(.system(size: 19)).foregroundStyle(on ? c.accentText : c.muted)
                            .padding(.horizontal, 16).padding(.vertical, 4).background(on ? c.soft : .clear, in: Capsule())
                            .overlay(alignment: .topTrailing) { if let count, count > 0 { CountBadge(count: count, fill: c.red).offset(x: 4, y: -4) } }
                        Text(t.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? c.accentText : c.muted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .tourAnchor("tab-\(t.rawValue)")
            }
        }
        .padding(.top, 6)
        .overlay(alignment: .top) { c.line.frame(height: 1) }
        .background(c.bg.ignoresSafeArea(edges: .bottom))
    }
}
#endif
