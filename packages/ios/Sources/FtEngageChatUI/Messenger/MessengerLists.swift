#if os(iOS)
import FtEngage
import SwiftUI

@available(iOS 16.0, *)
struct ChatsTab: View {
    let colors: MessengerColors
    let s: MessengerSnapshot
    @ObservedObject var chat: FtEngageChat
    let topics: [EngageTopic]
    let onClose: (() -> Void)?
    let open: (String) -> Void
    let new: (String?) -> Void
    let served: (ChatTopicChoice) -> Void
    let replay: () -> Void
    let search: (String) -> Void
    let more: () -> Void
    var tickets: (() -> Void)? = nil
    var retry: () -> Void = {}
    @State private var filter = 0
    @State private var query = ""
    @State private var picking = false

    /// Without history the company keeps only the open chat and the ones this device already holds.
    private var rows: [HistoryItem]? {
        if s.features.history { return s.history }
        let now = chat.snapshot
        return ([now.conversation].compactMap { $0 } + now.earlier).map {
            HistoryItem(id: $0.id, state: $0.state, agentName: $0.agentName, agentAvatarUrl: $0.agentAvatarUrl)
        }
    }

    private var shown: [HistoryItem] {
        (rows ?? []).filter { filter == 1 ? $0.unread > 0 : filter == 2 ? !$0.ended : filter == 3 ? $0.ended : true }
    }

    private func start() {
        if topics.isEmpty && s.features.topics.isEmpty { new(nil) } else { picking = true }
    }

    var body: some View {
        VStack(spacing: 0) {
            MessengerHeader(colors: colors, title: "Chats", onClose: onClose) {
                Menu {
                    Button("Replay the tour", action: replay)
                    Toggle("Chat notifications", isOn: Binding(get: { chat.snapshot.notify }, set: { on in Task { await chat.setNotifications(on) } }))
                    if let reply = s.features.replyTime { Text(reply) }
                } label: { Image(systemName: "ellipsis").font(.system(size: 18, weight: .semibold)).foregroundStyle(colors.ink).frame(width: 44, height: 44) }
                    .accessibilityLabel("More")
                Button(action: start) {
                    Image(systemName: "square.and.pencil").font(.system(size: 18)).foregroundStyle(colors.onAccent)
                        .frame(width: 44, height: 44).background(colors.accent, in: RoundedRectangle(cornerRadius: 10))
                }
                .accessibilityLabel("New chat")
                .tourAnchor("newChat")
            }
            if s.features.history {
                SearchField(colors: colors, hint: "Search messages and people", text: $query, search: search)
                    .tourAnchor("history")
                    .onChange(of: query) { if $0.isEmpty { search("") } }
            }
            if let tickets {
                Button(action: tickets) {
                    HStack {
                        Text("Your tickets").font(.system(size: 15, weight: .semibold)).foregroundStyle(colors.ink)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(colors.muted).accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14).frame(minHeight: 44).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(colors.line)).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16).padding(.top, 4)
            }
            Chips(colors: colors, labels: ["All", "Unread", "Open", "Resolved"], selected: filter) { filter = $0 }
            ScrollView {
                if rows == nil, s.status == "loading" || s.status == "ready" {
                    SkeletonRows(colors: colors)
                } else if rows == nil, s.status == "offline" {
                    Blank(colors: colors, title: "Chats could not be loaded", text: "Check your connection and try again.", action: "Try again", run: retry)
                } else if shown.isEmpty, !(rows ?? []).isEmpty || !s.query.isEmpty {
                    Blank(colors: colors, title: "Nothing found", text: "Try another word or filter.")
                } else if shown.isEmpty {
                    Blank(colors: colors, title: "No chats yet", text: "Ask us anything. Your messages stay here.", action: "Start a chat", run: start)
                } else {
                    LazyVStack(spacing: 0) {
                        let pinned = shown.filter { s.pins.contains($0.id) }
                        let rest = shown.filter { !s.pins.contains($0.id) }
                        if !pinned.isEmpty { group("Pinned") }
                        ForEach(pinned) { row($0) }
                        if !pinned.isEmpty, !rest.isEmpty { group("Recent") }
                        ForEach(rest) { row($0) }
                        if s.features.history, s.historyCursor != nil { GhostButton(colors: colors, title: "Show older chats", action: more).padding(16) }
                    }
                }
            }
        }
        .onAppear { query = s.query }
        .confirmationDialog("What is it about?", isPresented: $picking, titleVisibility: .visible) {
            ForEach(topics) { t in Button(t.title) { new(t.title) } }
            if topics.isEmpty {
                ForEach(s.features.topics) { t in Button(t.title) { served(t) } }
                Button("Something else") { new(nil) }
            }
        } message: {
            if let reply = s.features.replyTime { Text(reply) }
        }
    }

    private func group(_ title: String) -> some View {
        Text(title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(colors.muted)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func highlighted(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        if !s.query.isEmpty, let r = out.range(of: s.query, options: .caseInsensitive) {
            out[r].backgroundColor = colors.soft
            out[r].foregroundColor = colors.accentText
        }
        return out
    }

    private func row(_ h: HistoryItem) -> some View {
        Button { open(h.id) } label: {
            HStack(spacing: 12) {
                Avatar(colors: colors, name: h.agentName ?? s.theme?.teamName, url: h.agentAvatarUrl, size: 48, online: h.agentOnline, assistant: h.agentName == nil)
                VStack(alignment: .leading, spacing: 2) {
                    Text(highlighted(h.title ?? h.agentName ?? "Ask anything")).font(.system(size: 16, weight: h.unread > 0 ? .bold : .semibold)).foregroundStyle(colors.ink).lineLimit(1)
                    if let p = h.preview { Text(highlighted(p)).font(.system(size: 14)).foregroundStyle(h.unread > 0 ? colors.ink : colors.muted).lineLimit(1) }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(MessengerWords.listTime(h.lastMessageAt)).font(.system(size: 12.5)).foregroundStyle(h.unread > 0 ? colors.accentText : colors.muted)
                    if h.unread > 0 {
                        CountBadge(count: h.unread, fill: colors.accent, on: colors.onAccent).accessibilityLabel("\(h.unread) unread")
                    } else if h.ended {
                        Text("Ended").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(colors.muted).padding(.horizontal, 8).padding(.vertical, 2).background(colors.alt, in: RoundedRectangle(cornerRadius: 6))
                    }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.0, *)
private struct CallArrow: View {
    let colors: MessengerColors
    let call: CallItem

    var body: some View {
        Image(systemName: call.direction == "missed" ? "phone.down" : call.direction == "dialled" ? "arrow.up.right" : "arrow.down.left")
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(call.direction == "missed" ? colors.red : colors.muted).accessibilityHidden(true)
    }
}

@available(iOS 16.0, *)
struct CallsTab: View {
    let colors: MessengerColors
    let s: MessengerSnapshot
    let onClose: (() -> Void)?
    let filter: (CallFilter) -> Void
    let more: () -> Void
    let call: ((String) -> Void)?
    let open: (CallItem) -> Void

    var body: some View {
        let filters = CallFilter.allCases.filter { $0 != .dialled || s.features.customerCalls }
        VStack(spacing: 0) {
            MessengerHeader(colors: colors, title: "Calls", onClose: onClose)
            Chips(colors: colors, labels: filters.map(\.label), selected: filters.firstIndex(of: s.filter) ?? 0) { filter(filters[$0]) }
            ScrollView {
                if let calls = s.calls {
                    if calls.isEmpty { Blank(colors: colors, title: "No calls yet", text: "Calls with the team show here.") }
                    LazyVStack(spacing: 0) {
                        ForEach(calls) { row($0) }
                        if s.callsCursor != nil { GhostButton(colors: colors, title: "Show older calls", action: more).padding(16) }
                    }
                } else {
                    SkeletonRows(colors: colors)
                }
            }
        }
    }

    private func row(_ c: CallItem) -> some View {
        HStack(spacing: 8) {
            Button { open(c) } label: {
                HStack(spacing: 12) {
                    Avatar(colors: colors, name: MessengerWords.callName(c))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(MessengerWords.callName(c)).font(.system(size: 16, weight: .semibold)).foregroundStyle(c.direction == "missed" ? colors.red : colors.ink).lineLimit(1)
                        HStack(spacing: 4) {
                            CallArrow(colors: colors, call: c)
                            Text(MessengerWords.callLine(c)).font(.system(size: 13.5)).foregroundStyle(colors.muted).lineLimit(1)
                        }
                    }
                    Spacer()
                    Text(MessengerWords.listTime(c.startedAt)).font(.system(size: 12.5)).foregroundStyle(colors.muted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let call {
                Button { call(c.conversationId) } label: { Image(systemName: "phone").foregroundStyle(colors.accentText).frame(width: 44, height: 44) }
                    .accessibilityLabel("Call back")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
    }
}

@available(iOS 16.0, *)
struct CallDetailView: View {
    let colors: MessengerColors
    let call: CallItem
    let back: () -> Void
    let dial: (() -> Void)?
    let openChat: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(colors: colors, title: "Call details", back: back)
            VStack(spacing: 10) {
                Avatar(colors: colors, name: MessengerWords.callName(call), size: 80)
                Text(MessengerWords.callName(call)).font(.system(size: 20, weight: .bold)).foregroundStyle(colors.ink)
                HStack(spacing: 6) {
                    CallArrow(colors: colors, call: call)
                    Text(MessengerWords.callLine(call)).foregroundStyle(colors.muted)
                }
                Text([MessengerWords.listTime(call.startedAt), call.chatTitle ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 13)).foregroundStyle(colors.muted)
                if let dial { PrimaryButton(colors: colors, title: "Call back", wide: true, action: dial) }
                GhostButton(colors: colors, title: "Open the chat", action: openChat)
                Spacer()
            }
            .padding(24)
        }
    }
}

@available(iOS 16.0, *)
private struct Picture: View {
    let url: URL?
    let height: CGFloat

    var body: some View {
        if let url, url.scheme == "https" {
            AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.clear }
                .frame(maxWidth: .infinity).frame(height: height).clipped().accessibilityHidden(true)
        }
    }
}

@available(iOS 16.0, *)
struct UpdatesTab: View {
    let colors: MessengerColors
    let s: MessengerSnapshot
    let onClose: (() -> Void)?
    let readAll: ([String]) -> Void
    let open: (InboxMessage) -> Void

    var body: some View {
        let unread = (s.inbox ?? []).filter { !$0.read }.map(\.id)
        VStack(spacing: 0) {
            MessengerHeader(colors: colors, title: "Updates", onClose: onClose) {
                if !unread.isEmpty { Button("Mark all read") { readAll(unread) }.foregroundStyle(colors.accentText) }
            }
            ScrollView {
                if s.inboxSignIn {
                    Blank(colors: colors, title: "Sign in to see updates", text: "Updates are kept for signed in customers.")
                } else if let items = s.inbox {
                    if items.isEmpty { Blank(colors: colors, title: "Nothing new", text: "News from us lands here.") }
                    LazyVStack(spacing: 12) { ForEach(items) { card($0) } }.padding(.horizontal, 16).padding(.vertical, 6)
                } else {
                    SkeletonRows(colors: colors, rows: 4)
                }
            }
        }
    }

    private func card(_ m: InboxMessage) -> some View {
        Button { open(m) } label: {
            VStack(alignment: .leading, spacing: 0) {
                Picture(url: m.imageUrl, height: 140)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if !m.read { Circle().fill(colors.accent).frame(width: 9, height: 9).accessibilityLabel("Unread") }
                        Text(m.title).font(.system(size: 15.5, weight: m.read ? .semibold : .bold)).foregroundStyle(colors.ink)
                        Spacer()
                        Text(MessengerWords.listTime(m.createdAt)).font(.system(size: 12)).foregroundStyle(colors.muted)
                    }
                    if !m.body.isEmpty { Text(m.body).font(.system(size: 14)).foregroundStyle(colors.muted).lineLimit(2).multilineTextAlignment(.leading) }
                }
                .padding(14)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(colors.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.0, *)
struct UpdateDetailView: View {
    let colors: MessengerColors
    let message: InboxMessage?
    let back: () -> Void
    let open: (InboxMessage, String?) -> Void

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(colors: colors, title: "Updates", back: back)
            if let m = message {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Picture(url: m.imageUrl, height: 200).clipShape(RoundedRectangle(cornerRadius: 14))
                        Text(m.title).font(.system(size: 22, weight: .bold)).foregroundStyle(colors.ink)
                        Text(m.body).font(.system(size: 16)).foregroundStyle(colors.ink)
                        ForEach(Array(m.buttons.enumerated()), id: \.offset) { i, b in
                            if i == 0 { PrimaryButton(colors: colors, title: b.label, wide: true) { open(m, b.link) } }
                            else { GhostButton(colors: colors, title: b.label) { open(m, b.link) } }
                        }
                        if m.buttons.isEmpty, m.deepLink != nil { PrimaryButton(colors: colors, title: "Open", wide: true) { open(m, m.deepLink) } }
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Blank(colors: colors, title: "This update has gone", text: "It may have expired.")
                Spacer()
            }
        }
    }
}

@available(iOS 16.0, *)
struct HelpTab: View {
    let colors: MessengerColors
    let help: EngageHelpSource?
    let onClose: (() -> Void)?
    let open: (HelpArticle) -> Void
    let chat: (() -> Void)?
    @State private var query = ""
    @State private var articles: [HelpArticle]?

    private func find(_ q: String) {
        Task { articles = (try? await help?.search(q)) ?? [] }
    }

    var body: some View {
        VStack(spacing: 0) {
            MessengerHeader(colors: colors, title: "How can we help?", onClose: onClose)
            SearchField(colors: colors, hint: "Search help articles", text: $query, search: find)
            ScrollView {
                if let found = articles {
                    if found.isEmpty { Blank(colors: colors, title: "No articles found", text: "Try other words, or ask us.") }
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(found) { a in
                            Button { open(a) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(a.title).fontWeight(.semibold).foregroundStyle(colors.ink)
                                    if !a.topic.isEmpty { Text(a.topic).font(.system(size: 13)).foregroundStyle(colors.muted) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else {
                    SkeletonRows(colors: colors, rows: 4)
                }
            }
            if let chat { GhostButton(colors: colors, title: "Chat with us", action: chat).padding(16) }
        }
        .onAppear { if articles == nil { find(query) } }
    }
}

@available(iOS 16.0, *)
struct ArticleView: View {
    let colors: MessengerColors
    let article: HelpArticle
    let back: () -> Void
    let help: EngageHelpSource?
    let chat: (() -> Void)?
    @State private var answered: Bool?
    @State private var full: HelpArticle?

    private func answer(_ yes: Bool) {
        answered = yes
        Task { await help?.helpful(article.id, yes) }
    }

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(colors: colors, title: article.topic.isEmpty ? "Help" : article.topic, back: back)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(article.title).font(.system(size: 22, weight: .bold))
                    if !article.summary.isEmpty { Text(article.summary) }
                    ForEach(Array((full ?? article).body.enumerated()), id: \.offset) { _, line in Text(line) }
                    ForEach(Array((full ?? article).steps.enumerated()), id: \.offset) { i, step in Text("\(i + 1). \(step)") }
                    Text(answered == true ? "Thank you." : "Did this answer it?").foregroundStyle(colors.muted)
                    if answered == nil {
                        HStack(spacing: 10) {
                            PrimaryButton(colors: colors, title: "Yes", wide: true) { answer(true) }
                            GhostButton(colors: colors, title: "No") { answer(false) }
                        }
                    }
                    if answered == false, let chat { PrimaryButton(colors: colors, title: "Chat with us", wide: true, action: chat) }
                }
                .foregroundStyle(colors.ink).padding(16).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .task { full = try? await help?.article(article.id) }
    }
}
#endif
