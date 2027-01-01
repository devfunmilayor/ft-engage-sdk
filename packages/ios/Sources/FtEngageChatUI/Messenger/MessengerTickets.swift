#if os(iOS)
import FtEngage
import SwiftUI

@available(iOS 16.0, *)
private func word(_ status: String) -> String { status.prefix(1).uppercased() + status.dropFirst() }

@available(iOS 16.0, *)
private func when(_ iso: String) -> String {
    let full = ISO8601DateFormatter()
    full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = full.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
    return date.formatted(.dateTime.day().month(.abbreviated).hour().minute())
}

@available(iOS 16.0, *)
private struct TicketBadge: View {
    let colors: MessengerColors
    let ticket: TicketItem

    var body: some View {
        Text(word(ticket.status)).font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(ticket.done ? colors.muted : colors.accentText)
            .padding(.horizontal, 9).padding(.vertical, 2)
            .background(ticket.done ? colors.alt : colors.soft, in: Capsule())
    }
}

@available(iOS 16.0, *)
struct TicketsView: View {
    let colors: MessengerColors
    let s: MessengerSnapshot
    let back: () -> Void
    let open: (String) -> Void
    let retry: () -> Void
    let more: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(colors: colors, title: "Your tickets", back: back)
            ScrollView {
                if let tickets = s.tickets {
                    if tickets.isEmpty { Blank(colors: colors, title: "No tickets yet", text: "When the team needs to follow something up, it shows here.") }
                    LazyVStack(spacing: 0) {
                        ForEach(tickets) { row($0) }
                        if s.ticketsCursor != nil { GhostButton(colors: colors, title: "Show more", action: more).padding(16) }
                    }
                } else if s.ticketsFailed {
                    Blank(colors: colors, title: "Could not load your tickets", text: "Check your connection and try again.", action: "Try again", run: retry)
                } else {
                    SkeletonRows(colors: colors, rows: 4)
                }
            }
        }
    }

    private func row(_ t: TicketItem) -> some View {
        Button { open(t.id) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(t.subject).font(.system(size: 16, weight: .semibold)).foregroundStyle(colors.ink).lineLimit(2)
                    Text("#\(t.number) · Updated \(MessengerWords.listTime(t.updatedAt))").font(.system(size: 13)).foregroundStyle(colors.muted)
                }
                Spacer(minLength: 8)
                TicketBadge(colors: colors, ticket: t)
            }
            .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.0, *)
struct TicketView: View {
    let colors: MessengerColors
    let data: MessengerData
    let id: String
    let changed: Int
    let back: () -> Void
    let openChat: (String) -> Void
    @State private var ticket: TicketItem?
    @State private var failed = false
    @State private var tries = 0

    var body: some View {
        VStack(spacing: 0) {
            BackHeader(colors: colors, title: ticket.map { "Ticket #\($0.number)" } ?? "Ticket", back: back)
            ScrollView {
                if let t = ticket {
                    detail(t)
                } else if failed {
                    Blank(colors: colors, title: "Could not load this ticket", text: "Check your connection and try again.", action: "Try again") {
                        failed = false
                        tries += 1
                    }
                } else {
                    SkeletonRows(colors: colors, rows: 3)
                }
            }
        }
        .task(id: "\(id) \(changed) \(tries)") {
            let found = await data.ticket(id)
            if let found { ticket = found }
            failed = ticket == nil
        }
    }

    private func detail(_ t: TicketItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(t.subject).font(.system(size: 20, weight: .bold)).foregroundStyle(colors.ink).accessibilityAddTraits(.isHeader)
            TicketBadge(colors: colors, ticket: t)
            if let due = t.dueAt { Text("Expected by \(when(due))").font(.system(size: 14)).foregroundStyle(colors.muted) }
            ForEach(Array(t.timeline.enumerated()), id: \.offset) { _, step in
                HStack(spacing: 10) {
                    colors.accent.frame(width: 2)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(step.note ?? word(step.status)).font(.system(size: 15, weight: .semibold)).foregroundStyle(colors.ink)
                        Text(when(step.at)).font(.system(size: 12.5)).foregroundStyle(colors.muted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            if let chat = t.conversationId { PrimaryButton(colors: colors, title: "Open the chat", wide: true) { openChat(chat) } }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
