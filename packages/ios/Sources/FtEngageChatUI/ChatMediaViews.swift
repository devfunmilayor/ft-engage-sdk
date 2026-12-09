#if os(iOS)
import AVFoundation
import FtEngage
import ImageIO
import SwiftUI
import UIKit

@available(iOS 16.0, *)
struct ChatPictureView: View {
    let attachment: ChatAttachment
    let chat: FtEngageChat
    let dataSaver: Bool
    @State private var image: UIImage?
    @State private var asked = false
    @State private var zoomed = false

    private var ratio: CGFloat { min(2.2, max(0.5, CGFloat(attachment.w ?? 4) / CGFloat(attachment.h ?? 3))) }

    var body: some View {
        ZStack {
            if let t = attachment.thumb, let d = Data(base64Encoded: t), let u = UIImage(data: d) {
                Image(uiImage: u).resizable().scaledToFill().blur(radius: 6)
            } else {
                Color.black.opacity(0.08)
            }
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            }
            if attachment.key.isEmpty {
                ProgressView().tint(.white)
            } else if image == nil, !asked {
                Button { Task { await load() } } label: {
                    Image(systemName: "arrow.down.circle.fill").font(.system(size: 34)).foregroundStyle(.white, .black.opacity(0.35))
                }
                .accessibilityLabel("Download photo")
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
        .frame(maxWidth: 260, maxHeight: 320)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
        .onTapGesture { if image != nil { zoomed = true } }
        .task(id: attachment.key) { if !dataSaver { await load() } }
        .fullScreenCover(isPresented: $zoomed) { ZoomedPicture(image: image) }
        .accessibilityLabel("Photo")
    }

    private func load() async {
        asked = true
        guard image == nil, let url = await chat.mediaUrl(attachment.key), let (data, _) = try? await URLSession.shared.data(from: url), let u = UIImage(data: data) else { return }
        withAnimation(.easeOut(duration: 0.22)) { image = u }
    }
}

@available(iOS 16.0, *)
private struct ZoomedPicture: View {
    let image: UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let image {
                Image(uiImage: image).resizable().scaledToFit().scaleEffect(scale)
                    .gesture(MagnificationGesture().onChanged { scale = max(1, min(5, $0)) }.onEnded { _ in withAnimation(.spring()) { if scale < 1.2 { scale = 1 } } })
            }
        }
        .onTapGesture { dismiss() }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Close photo")
    }
}

@available(iOS 16.0, *)
@MainActor
final class VoicePlayback: ObservableObject {
    @Published var playing = false
    @Published var at: Double = 0
    @Published var speed: Float = 1
    private var player: AVPlayer?
    private var observer: Any?
    private var end: NSObjectProtocol?

    func toggle(_ url: @escaping () async -> URL?) async {
        if playing {
            player?.pause()
            playing = false
            return
        }
        if player == nil {
            guard let u = await url() else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            let p = AVPlayer(url: u)
            player = p
            observer = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { [weak self, weak p] t in
                guard let d = p?.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
                MainActor.assumeIsolated { self?.at = t.seconds / d }
            }
            end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak self, weak p] _ in
                p?.seek(to: .zero)
                MainActor.assumeIsolated {
                    self?.playing = false
                    self?.at = 0
                }
            }
        }
        player?.playImmediately(atRate: speed)
        playing = true
    }

    func nextSpeed() {
        speed = speed == 1 ? 1.5 : speed == 1.5 ? 2 : 1
        if playing { player?.rate = speed }
    }

    deinit {
        if let observer { player?.removeTimeObserver(observer) }
        if let end { NotificationCenter.default.removeObserver(end) }
    }
}

@available(iOS 16.0, *)
struct VoiceNoteView: View {
    let message: ChatMessage
    let chat: FtEngageChat
    let palette: ChatPalette
    @StateObject private var playback = VoicePlayback()

    var body: some View {
        let a = message.attachment
        let raw = a?.waveform?.isEmpty == false ? a!.waveform! : Array(repeating: 20, count: 28)
        let bars = (0..<28).map { raw[min(raw.count - 1, $0 * raw.count / 28)] }
        HStack(spacing: 8) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task { await playback.toggle { await chat.mediaUrl(a?.key ?? "") } }
            } label: {
                Image(systemName: playback.playing ? "pause.fill" : "play.fill")
                    .font(.system(size: 16, weight: .bold)).foregroundStyle(palette.onAccent)
                    .frame(width: 38, height: 38).background(palette.accent, in: Circle())
            }
            .disabled(a?.key.isEmpty ?? true)
            .accessibilityLabel(playback.playing ? "Pause" : "Play voice note")
            HStack(alignment: .center, spacing: 1.6) {
                ForEach(Array(bars.enumerated()), id: \.offset) { i, v in
                    Capsule().fill(Double(i) / Double(bars.count) <= playback.at && playback.at > 0 ? palette.accent : palette.faint)
                        .frame(width: 3, height: 4 + 24 * CGFloat(v) / 100)
                }
            }
            .frame(height: 30)
            Button { playback.nextSpeed() } label: {
                Text(playback.speed == 1.5 ? "1.5×" : "\(Int(playback.speed))×").font(.system(size: 12, weight: .bold)).foregroundStyle(palette.muted).fixedSize()
            }
            .accessibilityLabel("Playback speed")
            Text(ChatWords.duration(a?.durationMs ?? 0)).font(.system(size: 11.5)).foregroundStyle(palette.muted).monospacedDigit().fixedSize()
        }
    }
}

/// One Noto animated emoji (animated WebP, CC BY 4.0), played with ImageIO. A still emoji shows until it loads,
/// offline, and with Reduce Motion on.
@available(iOS 16.0, *)
struct AnimatedEmoji: View {
    let index: Int
    let base: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var frame: UIImage?
    @State private var player: AnimatedEmojiPlayer?

    var body: some View {
        ZStack {
            if let frame { Image(uiImage: frame).resizable().scaledToFit() } else { Text(ratingFaces[index]).font(.system(size: 40)) }
        }
        .frame(width: 52, height: 52)
        .task {
            guard !reduceMotion, let url = URL(string: "\(base)/\(notoCodes[index])/512.webp"), let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            let p = AnimatedEmojiPlayer()
            player = p
            p.play(data) { image in frame = image }
        }
        .onDisappear { player?.stop() }
    }
}

final class AnimatedEmojiPlayer: @unchecked Sendable {
    private var stopped = false

    func play(_ data: Data, onFrame: @escaping @MainActor (UIImage) -> Void) {
        let options = [kCGImageAnimationLoopCount: 0] as CFDictionary
        CGAnimateImageDataWithBlock(data as CFData, options) { [weak self] _, image, stop in
            if self?.stopped ?? true {
                stop.pointee = true
                return
            }
            let ui = UIImage(cgImage: image)
            MainActor.assumeIsolated { onFrame(ui) }
        }
    }

    func stop() { stopped = true }
}
#endif
