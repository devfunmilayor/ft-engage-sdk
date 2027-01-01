#if os(iOS)
import FtEngage
import SwiftUI
import UIKit

@available(iOS 16.0, *)
struct ChatBubbleView: View {
    let message: ChatMessage
    let first: Bool
    let snapshot: ChatSnapshot
    let chat: FtEngageChat
    let palette: ChatPalette
    let highlight: Bool
    var query = ""
    let onReply: (ChatMessage) -> Void
    let onJump: (String) -> Void
    /// True while the company has reactions on.
    var reactions = false

    @State private var drag: CGFloat = 0
    @State private var armed = false

    private var ended: Bool { snapshot.conversation?.ended ?? false }
    private var canDelete: Bool {
        message.mine && message.pending != true && message.deleted != true && !ended && Date().timeIntervalSince(message.date) < 3600
    }

    private var canReact: Bool {
        reactions && !ended && message.deleted != true && message.pending != true && message.failed != true
    }

    private func react(_ emoji: String?) {
        Task { await chat.react(message.id, emoji) }
    }

    @ViewBuilder private var marks: some View {
        if message.deleted != true, let all = message.reactions, !all.isEmpty {
            HStack(spacing: 4) {
                ForEach(all, id: \.by) { r in
                    let own = r.by == "customer"
                    let face = Text(r.emoji).font(.system(size: 15))
                        .frame(minWidth: 34, minHeight: 28).background(palette.card, in: Capsule())
                        .overlay(Capsule().stroke(own ? palette.accent : palette.line))
                    if own && canReact {
                        Button { react(nil) } label: { face }.buttonStyle(.plain).accessibilityLabel("Your reaction \(r.emoji), remove")
                    } else {
                        face.accessibilityLabel("\(own ? "Your reaction" : "Reaction from the team") \(r.emoji)")
                    }
                }
            }
        }
    }

    private var shape: BubbleShape {
        BubbleShape(topLeading: !message.mine && first ? 4 : 18, topTrailing: message.mine && first ? 4 : 18)
    }

    @ViewBuilder private var content: some View {
        let m = message
        VStack(alignment: .leading, spacing: 4) {
            if first && !m.mine {
                Text(ChatWords.author(m)).font(.system(size: 12.5, weight: .bold)).foregroundStyle(palette.link)
            }
            if let q = snapshot.message(m.replyTo) {
                QuoteBox(message: q, palette: palette, onTap: { onJump(q.id) })
            }
            if m.deleted == true {
                Text("This message was deleted").italic().foregroundStyle(palette.faint)
            } else {
                if m.kind == "image", let a = m.attachment { ChatPictureView(attachment: a, chat: chat, dataSaver: snapshot.dataSaver) }
                if m.kind == "voice", m.attachment != nil { VoiceNoteView(message: m, chat: chat, palette: palette) }
                if m.kind == "file", let a = m.attachment {
                    Label(a.name ?? "Document.pdf", systemImage: "doc.richtext").foregroundStyle(palette.ink)
                }
                if !m.body.isEmpty {
                    Text(marked(m.body)).font(.system(size: 16)).foregroundStyle(m.mine ? palette.onMine : palette.ink).textSelection(.enabled)
                }
            }
            HStack(spacing: 3) {
                if m.masked == true {
                    Image(systemName: "lock.shield").font(.system(size: 10)).foregroundStyle(palette.faint).accessibilityLabel("Sensitive details hidden")
                }
                Text(ChatWords.clock(m.date)).font(.system(size: 11)).foregroundStyle(palette.faint)
                if let u = snapshot.upload, m.pending == true, u.clientId == m.clientId {
                    Text("Uploading \(u.percent)%").font(.system(size: 11)).foregroundStyle(palette.faint)
                }
                if m.mine { Ticks(message: m, conversation: snapshot.conversation, palette: palette) }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 6)
        .background(highlight ? Color.yellow.opacity(0.35) : m.mine ? palette.mine : palette.card, in: shape)
        .overlay(shape.stroke(m.mine ? Color.clear : palette.line))
        .shadow(color: .black.opacity(0.04), radius: 1.5, y: 1)
        .animation(.easeOut(duration: 0.3), value: highlight)
    }

    private func marked(_ text: String) -> AttributedString {
        var out = AttributedString(text)
        for r in matchRanges(text, query) {
            guard let from = AttributedString.Index(r.lowerBound, within: out), let to = AttributedString.Index(r.upperBound, within: out) else { continue }
            out[from..<to].backgroundColor = palette.accent.opacity(0.3)
            out[from..<to].inlinePresentationIntent = .stronglyEmphasized
        }
        return out
    }

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            if message.mine { Spacer(minLength: 56) }
            if !message.mine && (message.author == "agent" || message.author == "bot") {
                if first { RepAvatar(message: message, palette: palette).padding(.top, 2) } else { Color.clear.frame(width: 24, height: 1) }
            }
            VStack(alignment: message.mine ? .trailing : .leading, spacing: 3) {
            content
                .fixedSize(horizontal: false, vertical: true)
                .contextMenu {
                    if canReact {
                        Menu {
                            ForEach(chatReactions, id: \.self) { emoji in
                                Button(message.myReaction == emoji ? "\(emoji)  Remove" : emoji) { react(message.myReaction == emoji ? nil : emoji) }
                            }
                        } label: { Label("React", systemImage: "face.smiling") }
                    }
                    if !ended, message.deleted != true {
                        Button { onReply(message) } label: { Label("Reply", systemImage: "arrowshape.turn.up.left") }
                    }
                    if !message.body.isEmpty {
                        Button { UIPasteboard.general.string = message.body } label: { Label("Copy", systemImage: "doc.on.doc") }
                    }
                    if canDelete {
                        Button(role: .destructive) { Task { await chat.remove(message.id) } } label: { Label("Delete for everyone", systemImage: "trash") }
                    }
                }
            marks
            }
            if !message.mine { Spacer(minLength: 56) }
        }
        .padding(.top, first ? 8 : 2)
        .offset(x: drag)
        .background(alignment: .leading) {
            Image(systemName: "arrowshape.turn.up.left.fill")
                .foregroundStyle(palette.muted)
                .opacity(Double(min(1, drag / 72)))
                .scaleEffect(armed ? 1.15 : 0.85)
                .padding(.leading, 6)
        }
        .gesture(ended || message.deleted == true ? nil : DragGesture(minimumDistance: 14)
            .onChanged { v in
                guard abs(v.translation.width) > abs(v.translation.height) else { return }
                drag = min(72, max(0, v.translation.width * 0.6))
                let now = drag > 54
                if now && !armed { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                withAnimation(.spring(response: 0.25, dampingFraction: 0.6)) { armed = now }
            }
            .onEnded { _ in
                if armed { onReply(message) }
                armed = false
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = 0 }
            })
        .accessibilityAction(named: "Reply") { onReply(message) }
    }
}

struct BubbleShape: Shape {
    var topLeading: CGFloat
    var topTrailing: CGFloat
    var bottom: CGFloat = 18

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + topLeading, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - topTrailing, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + topTrailing), radius: topTrailing)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - bottom))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - bottom, y: r.maxY), radius: bottom)
        p.addLine(to: CGPoint(x: r.minX + bottom, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - bottom), radius: bottom)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + topLeading))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + topLeading, y: r.minY), radius: topLeading)
        p.closeSubpath()
        return p
    }
}
#endif
