#if os(iOS)
import AVFoundation
import FtEngage
import SwiftUI
import UIKit

/// Consent, permission, ringing and the one call in this process, which outlives the messenger screen.
@available(iOS 16.0, *)
@MainActor
final class MessengerCalls: ObservableObject {
    static let shared = MessengerCalls()
    @Published var call: MessengerCall?
    @Published var minimised = false
    @Published var consent: (() -> Void)?
    @Published var notice: String?

    private func withMicrophone(_ go: @escaping () -> Void) {
        AVAudioSession.sharedInstance().requestRecordPermission { [weak self] ok in
            Task { @MainActor in
                if ok { go() } else { self?.notice = "Allow the microphone in Settings to talk to the team." }
            }
        }
    }

    private func audioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .voiceChat, options: [.allowBluetooth])
        try? session.setActive(true)
    }

    func place(_ data: MessengerData, _ factory: CallAudioFactory?, _ conversationId: String?, openChat: @escaping (String?) -> Void) {
        guard let factory, call == nil else { return }
        consent = { [weak self] in
            self?.withMicrophone {
                Task { @MainActor in
                    let chat = data.chat
                    if let conversationId, chat.snapshot.conversation?.id != conversationId { await chat.view(conversationId) }
                    let conv = chat.snapshot.conversation
                    guard let conv, !conv.ended, conv.state == "agent" else {
                        if let conv, !conv.ended {
                            openChat(conv.id)
                        } else {
                            chat.openNewConversation()
                            chat.send("Please call me.")
                            openChat(nil)
                            for _ in 0..<200 where chat.snapshot.conversation == nil { try? await Task.sleep(nanoseconds: 100_000_000) }
                        }
                        await chat.talkToPerson()
                        self?.notice = data.snapshot.teamOnline == false ? "Nobody is online. Leave a message and we will reply." : "We are finding a person. Call once they join."
                        return
                    }
                    guard let self, self.call == nil else { return }
                    let next = MessengerCall(data: data, name: conv.agentName ?? data.snapshot.theme?.teamName ?? "Support", factory: factory)
                    self.audioSession()
                    self.minimised = false
                    self.call = next
                    await next.start(conv.id)
                }
            }
        }
    }

    func follow(_ data: MessengerData, _ factory: CallAudioFactory?) {
        let incoming = data.snapshot.call
        if let incoming, incoming.ringingUs {
            if call == nil, let factory {
                minimised = false
                call = MessengerCall(data: data, name: incoming.agentName ?? data.snapshot.theme?.teamName ?? "Support", ringingId: incoming.id, factory: factory)
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        } else if let live = call, live.phase == .ringing {
            Task {
                await live.end(remote: true)
                call = nil
            }
        }
    }

    func answer(_ live: MessengerCall) {
        withMicrophone { [weak self] in
            self?.audioSession()
            Task { await live.answer() }
        }
    }
}

@available(iOS 16.0, *)
struct CallScreen: View {
    let colors: MessengerColors
    let data: MessengerData
    @ObservedObject var call: MessengerCall
    @ObservedObject var chat: FtEngageChat
    let screenShare: Bool
    @ObservedObject private var calls = MessengerCalls.shared
    @State private var offering = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if call.phase != .ringing, call.phase != .refused {
                    Button { calls.minimised = true } label: { Image(systemName: "chevron.down").font(.system(size: 20, weight: .semibold)).foregroundStyle(colors.ink).frame(width: 44, height: 44) }
                        .accessibilityLabel("Minimise the call")
                }
                Spacer()
            }
            if let frame = agentFrame {
                Text("\(call.name) is showing you their screen").foregroundStyle(colors.muted)
                Image(uiImage: frame).resizable().scaledToFit().frame(maxHeight: .infinity).accessibilityLabel("The screen \(call.name) is showing")
            } else {
                Spacer()
                Avatar(colors: colors, name: call.name, size: 104)
                Text(call.name).font(.system(size: 24, weight: .bold)).foregroundStyle(colors.ink).padding(.top, 16)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(line(ctx.date)).monospacedDigit().foregroundStyle(colors.muted).multilineTextAlignment(.center).padding(.top, 6)
                }
                if call.phase == .connected || call.phase == .connecting { Text("This call is recorded").font(.system(size: 12)).foregroundStyle(colors.muted) }
                if chat.snapshot.screen == "on" { Text("You are sharing this app. Private values stay hidden.").font(.system(size: 13)).foregroundStyle(colors.red).multilineTextAlignment(.center) }
                Spacer()
            }
            controls
        }
        .padding(24)
        .background(colors.bg.ignoresSafeArea())
        .confirmationDialog("Share this app's screen?", isPresented: $offering, titleVisibility: .visible) {
            Button("Share") {
                calls.minimised = true
                Task { await chat.shareScreen(tools: ["point", "highlight"]) }
            }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("\(call.name) will see only this app, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.")
        }
        .onChange(of: call.phase) { phase in
            guard phase == .ended else { return }
            Task {
                try? await Task.sleep(nanoseconds: 900_000_000)
                if chat.snapshot.screen != nil { await chat.stopScreenShare() }
                calls.call = nil
                data.overview(["chats", "calls"])
            }
        }
    }

    private var agentFrame: UIImage? {
        guard let f = chat.snapshot.agentFrame, let comma = f.firstIndex(of: ","), let bytes = Data(base64Encoded: String(f[f.index(after: comma)...])) else { return nil }
        return UIImage(data: bytes)
    }

    private func line(_ now: Date) -> String {
        switch call.phase {
        case .ringing: return "Incoming voice call"
        case .connecting: return "Connecting"
        case .connected: return MessengerWords.timer(max(0, Int(now.timeIntervalSince(call.connectedAt ?? now))))
        case .ended: return "Call ended"
        case .refused: return refusalText(call.refusal)
        }
    }

    @ViewBuilder private var controls: some View {
        HStack {
            switch call.phase {
            case .ringing:
                Spacer()
                round("phone.down.fill", "Decline", colors.red, .white) {
                    Task {
                        await call.end(action: "decline")
                        calls.call = nil
                    }
                }
                Spacer()
                round("phone.fill", "Answer", colors.green, .white) { calls.answer(call) }
                Spacer()
            case .refused:
                PrimaryButton(colors: colors, title: "Close", wide: true) { calls.call = nil }
            default:
                Spacer()
                round(call.muted ? "mic.slash.fill" : "mic.fill", call.muted ? "Unmute" : "Mute", call.muted ? colors.ink : colors.alt, call.muted ? colors.bg : colors.ink) { call.mute(!call.muted) }
                Spacer()
                round("speaker.wave.2.fill", "Speaker", call.speaker ? colors.ink : colors.alt, call.speaker ? colors.bg : colors.ink) { call.speaker(!call.speaker) }
                Spacer()
                if screenShare {
                    if chat.snapshot.screen == "on" {
                        round("rectangle.on.rectangle.slash", "Stop sharing", colors.red, .white) { Task { await chat.stopScreenShare() } }
                    } else {
                        round("rectangle.on.rectangle", "Share screen", colors.alt, colors.ink) { offering = true }
                    }
                    Spacer()
                }
                round("phone.down.fill", "End", colors.red, .white) { Task { await call.end() } }
                Spacer()
            }
        }
    }

    private func round(_ icon: String, _ label: String, _ fill: Color, _ tint: Color, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 6) {
            Button(action: action) { Image(systemName: icon).font(.system(size: 22)).foregroundStyle(tint).frame(width: 64, height: 64).background(fill, in: Circle()) }
                .accessibilityLabel(label)
            Text(label).font(.system(size: 12)).foregroundStyle(colors.muted).accessibilityHidden(true)
        }
    }
}
#endif
