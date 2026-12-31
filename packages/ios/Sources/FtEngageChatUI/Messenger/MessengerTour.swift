#if os(iOS)
import FtEngage
import SwiftUI
import UIKit

struct TourStep: Equatable {
    var name: String
    var title: String
    var body: String
    var anchor: String?
    var tab: MessengerTab?
    var inChat = false
}

/// A step is dropped when its part is switched off; the company's wording replaces ours.
func tourSteps(_ s: MessengerSnapshot, help: Bool, calls: Bool, topics: Bool = false) -> [TourStep] {
    let f = s.features
    let tabs = visibleTabs(f, help: help)
    let chats = tabs.contains(.chats)
    var out = [TourStep(name: "welcome", title: "Welcome to \(s.theme?.teamName ?? "our") support", body: f.assistant ? "Message us here. Our assistant answers first, and you can ask for a person at any time." : "A quick tour of where everything is. It takes under a minute.")]
    if chats, f.history { out.append(TourStep(name: "history", title: "Every chat is kept", body: "Scroll back through past conversations, or search for a word someone said.", anchor: "history", tab: .chats)) }
    if chats {
        out.append(TourStep(name: "newChat", title: "Start a new chat", body: topics ? "Pick a topic and you reach the right team first time." : "One tap and you are talking to the team.", anchor: "newChat", tab: .chats))
        out.append(TourStep(name: "composer", title: "Say it your way", body: (f.attachments && f.voiceNotes ? "Type, send a photo or document, or record a voice note." : "Type your message and see when it is read.") + " Card numbers, PINs and codes are hidden.", anchor: "composer", tab: .chats, inChat: true))
    }
    if chats, calls { out.append(TourStep(name: "callButton", title: "Call from any chat", body: "The person who answers already knows what you wrote. Calls are recorded.", anchor: "callButton", tab: .chats, inChat: true)) }
    if f.screenShare, calls { out.append(TourStep(name: "share", title: "Show us what you see", body: "During a call you can share this app's screen. Private values stay hidden and you can stop at any time.")) }
    if tabs.contains(.calls) { out.append(TourStep(name: "calls", title: "Your calls in one place", body: "Missed, received and dialled calls, each with a call back button.", anchor: "tab-calls", tab: .calls)) }
    if tabs.contains(.updates) { out.append(TourStep(name: "updates", title: "News from us lands here", body: "Offers, safety notices and account news, with a badge when unread.", anchor: "tab-updates", tab: .updates)) }
    if tabs.contains(.help) { out.append(TourStep(name: "help", title: "Answers without waiting", body: "Search short articles. If one does not help, chat with us from the same page.", anchor: "tab-help", tab: .help)) }
    out.append(TourStep(name: "done", title: "You are set", body: "You can replay this tour from the More menu at any time."))
    return out.map { step in
        var step = step
        step.body = f.walkthrough.text[step.name] ?? step.body
        return step
    }
}

@available(iOS 16.0, *)
struct TourOverlay: View {
    let colors: MessengerColors
    let steps: [TourStep]
    let anchors: [String: CGRect]
    let show: (TourStep) -> Void
    let done: (String, Int) -> Void
    @State private var index = 0
    @State private var paused = false
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    /// Someone reading with VoiceOver, or with motion reduced, moves on their own.
    private var still: Bool { reduce || voiceOver }

    var body: some View {
        let at = min(index, steps.count - 1)
        let step = steps[at]
        GeometryReader { geo in
            let origin = geo.frame(in: .global).origin
            let hole = step.anchor.flatMap { anchors[$0] }.map { $0.offsetBy(dx: -origin.x, dy: -origin.y).insetBy(dx: -6, dy: -6) }
            ZStack {
                Canvas { ctx, size in
                    var path = Path(CGRect(origin: .zero, size: size))
                    if let hole { path.addRoundedRect(in: hole, cornerSize: CGSize(width: 14, height: 14)) }
                    ctx.fill(path, with: .color(.black.opacity(0.6)), style: FillStyle(eoFill: true))
                }
                .contentShape(Rectangle())
                .onTapGesture {}
                VStack {
                    if let hole, hole.midY <= geo.size.height / 2 { Spacer() }
                    if hole == nil { Spacer() }
                    card(step, at)
                    if let hole, hole.midY > geo.size.height / 2 { Spacer() }
                    if hole == nil { Spacer() }
                }
                .padding(20)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { done("skipped", at) }
        .task(id: "\(at)-\(paused)") {
            show(steps[at])
            guard !paused, !still, at < steps.count - 1 else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            if !Task.isCancelled { index = at + 1 }
        }
    }

    private func card(_ step: TourStep, _ at: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(at + 1) of \(steps.count)").font(.system(size: 12)).foregroundStyle(colors.muted)
            Text(step.title).font(.system(size: 18, weight: .bold)).foregroundStyle(colors.ink)
            Text(step.body).foregroundStyle(colors.muted)
            HStack(spacing: 14) {
                Button("Skip") { done("skipped", at) }.foregroundStyle(colors.muted)
                if !still { Button(paused ? "Play" : "Pause") { paused.toggle() }.foregroundStyle(colors.muted) }
                Spacer()
                if at > 0 {
                    Button("Back") {
                        paused = true
                        index = at - 1
                    }
                    .foregroundStyle(colors.accentText)
                }
                PrimaryButton(colors: colors, title: at == steps.count - 1 ? "Done" : "Next") {
                    if at == steps.count - 1 { done("completed", at) } else { index = at + 1 }
                }
            }
        }
        .padding(18)
        .background(colors.bg, in: RoundedRectangle(cornerRadius: 20))
    }
}
#endif
