#if os(iOS)
import AVFoundation
import FtEngage
import PhotosUI
import SwiftUI
import UIKit

@available(iOS 16.0, *)
@MainActor
final class VoiceRecorder: ObservableObject {
    @Published var started: Date?
    @Published var levels: [CGFloat] = []
    private var samples: [CGFloat] = []
    private var recorder: AVAudioRecorder?
    private var timer: Timer?

    func start() async {
        let session = AVAudioSession.sharedInstance()
        let allowed = await withCheckedContinuation { c in session.requestRecordPermission { c.resume(returning: $0) } }
        guard allowed else { return }
        try? session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
        try? session.setActive(true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ft_chat_\(UUID().uuidString).m4a")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 22050, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 24000]
        guard let r = try? AVAudioRecorder(url: url, settings: settings) else { return }
        r.isMeteringEnabled = true
        guard r.record() else { return }
        recorder = r
        samples = []
        levels = []
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        started = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let r = self.recorder else { return }
                r.updateMeters()
                let v = CGFloat(max(0, min(1, (r.averagePower(forChannel: 0) + 50) / 50)))
                self.samples.append(v)
                self.levels.append(v)
                if self.levels.count > 36 { self.levels.removeFirst() }
                if let s = self.started, Date().timeIntervalSince(s) >= 300 { _ = self.stop() }
            }
        }
    }

    /// Stops; returns the note's bytes, length and waveform, or nil when cancelled or too short.
    func stop(keep: Bool = true) -> (Data, Int, [Int])? {
        timer?.invalidate()
        timer = nil
        let began = started
        started = nil
        guard let r = recorder else { return nil }
        r.stop()
        recorder = nil
        defer { try? FileManager.default.removeItem(at: r.url) }
        guard keep, let began else { return nil }
        let ms = Int(Date().timeIntervalSince(began) * 1000)
        guard ms >= 700, let data = try? Data(contentsOf: r.url) else { return nil }
        let count = 48
        let step = samples.isEmpty ? 1 : Double(samples.count) / Double(count)
        let wave = (0..<count).map { i -> Int in
            guard !samples.isEmpty else { return 4 }
            return max(4, min(100, Int(samples[min(samples.count - 1, Int(Double(i) * step))] * 100)))
        }
        return (data, ms, wave)
    }
}

@available(iOS 16.0, *)
enum ChatImages {
    /// Shrinks a photo to 1600px, re-encodes it (which drops location and other EXIF) and makes a 24px preview.
    static func prepare(_ data: Data) -> (Data, ChatAttachment)? {
        guard let source = UIImage(data: data) else { return nil }
        let scale = min(1, 1600 / max(source.size.width, source.size.height))
        let size = CGSize(width: (source.size.width * scale).rounded(), height: (source.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let full = UIGraphicsImageRenderer(size: size, format: format).image { _ in source.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = full.jpegData(compressionQuality: 0.78) else { return nil }
        let tiny = CGSize(width: 24, height: max(1, (24 * size.height / size.width).rounded()))
        let small = UIGraphicsImageRenderer(size: tiny, format: format).image { _ in full.draw(in: CGRect(origin: .zero, size: tiny)) }
        let thumb = small.jpegData(compressionQuality: 0.5)?.base64EncodedString()
        return (jpeg, ChatAttachment(mime: "image/jpeg", w: Int(size.width), h: Int(size.height), thumb: (thumb?.count ?? 9999) < 2200 ? thumb : nil))
    }
}

@available(iOS 16.0, *)
struct ChatComposerView: View {
    let chat: FtEngageChat
    let palette: ChatPalette
    @Binding var replyTo: ChatMessage?
    @State private var text = ""
    @State private var photo: PhotosPickerItem?
    @StateObject private var recorder = VoiceRecorder()
    @FocusState private var focused: Bool

    @Environment(\.chatExtras) private var extras
    private var voice: Bool { extras?.voiceNotes != false }
    private var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var recording: Bool { recorder.started != nil }

    var body: some View {
        VStack(spacing: 6) {
            if let reply = replyTo {
                QuoteBox(message: reply, palette: palette, onClose: { withAnimation(.easeOut(duration: 0.2)) { replyTo = nil } })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if extras == nil {
                HStack(alignment: .bottom, spacing: 8) {
                    attachButtons
                    inputField
                    sendButton
                }
            } else {
                // The messenger's composer: one rounded field, text on top and actions below.
                VStack(spacing: 0) {
                    inputField.frame(maxWidth: .infinity, alignment: .leading)
                    HStack {
                        attachButtons
                        Spacer()
                        sendButton
                    }
                }
                .padding(6)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(focused ? palette.accent : palette.line))
                .tourAnchor("composer")
            }
        }
        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 8)
        .animation(.easeOut(duration: 0.2), value: replyTo?.id)
        .onChange(of: photo) { item in
            guard let item else { return }
            Task {
                defer { photo = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let (jpeg, extra) = ChatImages.prepare(data) else { return }
                chat.sendMedia("image", bytes: jpeg, type: "image/jpeg", extra: extra, caption: text, replyTo: replyTo?.id)
                text = ""
                replyTo = nil
            }
        }
    }

    @ViewBuilder private var attachButtons: some View {
                if recording {
                    Button { _ = recorder.stop(keep: false) } label: {
                        Image(systemName: "trash").font(.system(size: 19)).foregroundStyle(.red).frame(width: 40, height: 46)
                    }
                    .accessibilityLabel("Cancel recording")
                } else if extras?.attachments != false {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 20)).foregroundStyle(palette.muted).frame(width: 40, height: 46)
                    }
                    .accessibilityLabel("Send a photo")
                }
    }

    private var inputField: some View {
                Group {
                    if recording {
                        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
                            HStack(spacing: 6) {
                                Circle().fill(.red).frame(width: 9, height: 9)
                                Text(ChatWords.duration(Int(ctx.date.timeIntervalSince(recorder.started ?? ctx.date) * 1000))).monospacedDigit().foregroundStyle(palette.ink)
                                Spacer()
                                HStack(spacing: 2) { ForEach(Array(recorder.levels.enumerated()), id: \.offset) { _, v in Capsule().fill(palette.accent).frame(width: 3, height: 4 + 22 * v) } }
                            }
                        }
                        .padding(.horizontal, 14).frame(height: 46)
                    } else {
                        TextField("Message", text: $text, axis: .vertical)
                            .lineLimit(1...6)
                            .focused($focused)
                            .font(.system(size: 16))
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .onChange(of: text) { new in
                                if new.count > 4000 { text = String(new.prefix(4000)) }
                                chat.typing()
                            }
                    }
                }
                .background(extras == nil ? palette.card : .clear, in: RoundedRectangle(cornerRadius: 23))
                .overlay(RoundedRectangle(cornerRadius: 23).strokeBorder(extras != nil ? .clear : focused ? palette.accent : palette.line, lineWidth: focused ? 1.4 : 1))
    }

    private var sendButton: some View {
                Button(action: primary) {
                    Image(systemName: hasText || recording || !voice ? "paperplane.fill" : "mic.fill")
                        .font(.system(size: 18, weight: .semibold)).foregroundStyle(palette.onAccent)
                        .frame(width: 46, height: 46).background(palette.accent, in: Circle())
                        .rotationEffect(.degrees(hasText || recording ? 0 : -12))
                        .scaleEffect(hasText || recording ? 1 : 0.96)
                        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: hasText || recording)
                }
                .accessibilityLabel(hasText || recording || !voice ? "Send" : "Record a voice note")
    }

    private func primary() {
        if recording {
            if let (data, ms, wave) = recorder.stop() {
                chat.sendMedia("voice", bytes: data, type: "audio/mp4", extra: ChatAttachment(mime: "audio/mp4", durationMs: ms, waveform: wave), replyTo: replyTo?.id)
                replyTo = nil
            }
        } else if hasText {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            chat.send(text, replyTo: replyTo?.id)
            text = ""
            replyTo = nil
        } else if voice {
            Task { await recorder.start() }
        }
    }
}
#endif
