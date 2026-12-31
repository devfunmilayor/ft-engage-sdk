#if os(iOS)
import Combine
import FtEngage
import SwiftUI
import UIKit

/// Lets your team see this app's screen during a chat, when the customer agrees. Call `EngageScreenShare.attach(chat)`
/// once you have the chat. Only your app is shared, never the rest of the phone: each picture is masked exactly like
/// replay, sent only when the screen changes, and never stored. A bar on every screen shows it is on and stops it.
@available(iOS 16.0, *)
@MainActor
public enum EngageScreenShare {
    private static var controller: ShareController?

    public static func attach(_ chat: FtEngageChat) {
        if controller?.chat === chat { return }
        controller?.close()
        controller = ShareController(chat: chat)
    }

    public static func detach() {
        controller?.close()
        controller = nil
    }
}

/// Touches pass through to the app except on the card and the bar.
private final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
    }
}

@available(iOS 16.0, *)
@MainActor
private final class ShareController {
    let chat: FtEngageChat
    private var window: UIWindow?
    private var sub: AnyCancellable?
    private var loop: Timer?
    private var lastHash = ""
    private var lastSent = Date.distantPast
    private var busy = false

    init(chat: FtEngageChat) {
        self.chat = chat
        sub = chat.$snapshot.sink { [weak self] s in
            Task { @MainActor in self?.follow(s) }
        }
    }

    private func follow(_ s: ChatSnapshot) {
        if s.screen != nil { showWindow() }
        if s.screen == "on", loop == nil {
            lastHash = ""
            loop = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in await self?.tick() }
            }
        } else if s.screen != "on" {
            loop?.invalidate()
            loop = nil
        }
        if s.screen == nil, s.point == nil { window?.isHidden = true }
    }

    private func showWindow() {
        if let window {
            window.isHidden = false
            return
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) else { return }
        let w = PassThroughWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: ShareOverlay(chat: chat))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        window = w
    }

    private func tick() async {
        guard !busy, chat.snapshot.screen == "on" else { return }
        busy = true
        defer { busy = false }
        guard let frame = await EngageFrames.take(FrameConfig(width: 360)) else { return }
        if frame.hash == lastHash, Date().timeIntervalSince(lastSent) < 20 { return }
        if await chat.sendScreenFrame("data:\(frame.mime);base64,\(frame.bytes.base64EncodedString())") {
            lastHash = frame.hash
            lastSent = Date()
        }
    }

    func close() {
        loop?.invalidate()
        loop = nil
        sub = nil
        window?.isHidden = true
        window = nil
    }
}

@available(iOS 16.0, *)
private struct ShareOverlay: View {
    @ObservedObject var chat: FtEngageChat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let s = chat.snapshot
        let p = ChatPalette(theme: s.theme, dark: scheme == .dark)
        let team = s.theme.teamName ?? "the team"
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color.clear
                if let point = s.point, Date().timeIntervalSince(point.at) < 2 {
                    PointPulse(color: p.accent).position(x: point.x * geo.size.width, y: point.y * (geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom) - geo.safeAreaInsets.top).id(point.at)
                }
                if s.screen == "on", let h = s.highlight {
                    let full = geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
                    RoundedRectangle(cornerRadius: 10).fill(p.accent.opacity(0.12)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(p.accent, lineWidth: 3))
                        .frame(width: h.w * geo.size.width, height: h.h * full)
                        .position(x: (h.x + h.w / 2) * geo.size.width, y: (h.y + h.h / 2) * full - geo.safeAreaInsets.top)
                        .allowsHitTesting(false)
                }
                if s.screen == "on" {
                    HStack(spacing: 8) {
                        Image(systemName: "rectangle.on.rectangle").foregroundStyle(.white)
                        Text("Sharing this app with \(team)").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Spacer()
                        Button("Stop") { Task { await chat.stopScreenShare() } }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.red)
                            .padding(.horizontal, 14).padding(.vertical, 6).background(.white, in: Capsule())
                    }
                    .padding(.leading, 14).padding(.trailing, 6).padding(.vertical, 6)
                    .background(Color(red: 0.9, green: 0.28, blue: 0.3), in: Capsule())
                    .padding(.horizontal, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                }
                if s.screen == "asked" {
                    VStack {
                        Spacer()
                        ConsentCard(who: s.screenAskedBy ?? team, palette: p) { accept in Task { await chat.answerScreenShare(accept: accept) } }
                            .padding(12)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: s.screen)
        }
        .background(ConversationMark())
    }
}

@available(iOS 16.0, *)
private struct ConsentCard: View {
    let who: String
    let palette: ChatPalette
    let answer: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "rectangle.on.rectangle").font(.system(size: 18)).foregroundStyle(palette.accent)
                    .frame(width: 40, height: 40).background(palette.accent.opacity(0.12), in: Circle())
                Text("\(who) wants to see this app's screen").font(.system(size: 16.5, weight: .bold)).foregroundStyle(palette.ink)
            }
            Text("Only this app is shared, never the rest of your phone. Passwords, card details and anything private stay hidden. You can stop at any time.")
                .font(.system(size: 14)).foregroundStyle(palette.muted)
            HStack(spacing: 10) {
                Button { answer(false) } label: { Text("Not now").frame(maxWidth: .infinity).frame(height: 44) }
                    .buttonStyle(.bordered)
                Button { answer(true) } label: { Text("Share").fontWeight(.semibold).frame(maxWidth: .infinity).frame(height: 44) }
                    .buttonStyle(.borderedProminent).tint(palette.accent)
            }
        }
        .padding(18)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.18), radius: 18, y: 6)
        .onAppear { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    }
}

@available(iOS 16.0, *)
private struct PointPulse: View {
    let color: Color
    @State private var t: CGFloat = 0

    var body: some View {
        Circle().strokeBorder(color, lineWidth: 4).background(Circle().fill(color.opacity(0.12)))
            .frame(width: 64, height: 64)
            .scaleEffect(0.4 + t)
            .opacity(1 - t)
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 1.6)) { t = 1 } }
    }
}
#endif
