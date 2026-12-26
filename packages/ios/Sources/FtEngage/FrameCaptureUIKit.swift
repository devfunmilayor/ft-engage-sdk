#if canImport(UIKit)
import UIKit
#if canImport(Vision)
import Vision
#endif

private func holdsPersonalData(_ text: String) -> Bool {
    let plain = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard !plain.isEmpty else { return false }
    return redactText(plain, max: 100_000) != plain
}

@MainActor private func secretTraits(_ traits: UITextInputTraits) -> Bool {
    if traits.isSecureTextEntry ?? false { return true }
    if let kind = traits.keyboardType, [.emailAddress, .phonePad, .namePhonePad].contains(kind) { return true }
    guard let content = traits.textContentType ?? nil else { return false }
    return [.password, .newPassword, .oneTimeCode, .creditCardNumber, .emailAddress, .telephoneNumber].contains(content)
}

@MainActor private func alwaysHidden(_ view: UIView, level: PrivacyLevel) -> Bool {
    if view.engageSensitive || view.engageSecureEntry { return true }
    if let field = view as? UITextField {
        if level != .sensitive { return true }
        let label = [field.placeholder, field.accessibilityLabel].compactMap { $0 }.joined(separator: " ")
        return hideField(value: field.text ?? "", label: label, secret: secretTraits(field))
    }
    if view is UISearchBar { return level != .sensitive }
    if let text = view as? UITextView, text.isEditable || text.isSecureTextEntry {
        if level != .sensitive { return true }
        return hideField(value: text.text ?? "", label: text.accessibilityLabel ?? "", secret: secretTraits(text))
    }
    let name = NSStringFromClass(type(of: view))
    return ["WKWebView", "AVPlayer", "MKMapView", "AVCaptureVideoPreview", "PreviewView"].contains { name.contains($0) }
}

/// The areas to hide, in window points. Default-deny: inputs, sensitive views, web views, video, maps and cameras
/// are always covered, and labels holding personal data or amounts are covered at the default level.
@MainActor func maskAreas(in window: UIWindow, level: PrivacyLevel, showAmounts: Bool = false) -> [MaskArea] {
    var areas: [MaskArea] = []
    func visit(_ view: UIView, _ clip: CGRect, _ shown: Bool) {
        guard !view.isHidden, view.alpha > 0.01 else { return }
        let frame = view.convert(view.bounds, to: window).intersection(clip)
        let open = shown || view.engageVisible
        let input = view is UITextField || view is UITextView
        if !frame.isEmpty {
            if alwaysHidden(view, level: level) {
                areas.append(MaskArea(rect: frame, kind: view.engageSecureEntry ? .keypad : input ? .field : .surface, radius: view.layer.cornerRadius > 0 ? view.layer.cornerRadius : 8))
                return
            }
            if level == .sensitive, !showAmounts, !open, let field = view as? UITextField, let value = field.text, !value.isEmpty,
               amountLabel([field.placeholder, field.accessibilityLabel].compactMap { $0 }.joined(separator: " ")) || !amountSpans(value).isEmpty {
                areas.append(MaskArea(rect: frame, kind: .field, radius: view.layer.cornerRadius > 0 ? view.layer.cornerRadius : 8))
                return
            }
            if let label = view as? UILabel {
                let text = label.text ?? ""
                if level == .sensitive {
                    if !sensitiveSpans(text).isEmpty { areas.append(MaskArea(rect: frame, kind: .text)) }
                    else if !showAmounts, !open, !amountSpans(text).isEmpty { areas.append(MaskArea(rect: frame, kind: .amount)) }
                } else if level != .inputs || holdsPersonalData(text) {
                    areas.append(MaskArea(rect: frame, kind: .text))
                }
            } else if level == .structure, view is UIImageView {
                areas.append(MaskArea(rect: frame, kind: .image))
            }
        } else if view.clipsToBounds {
            return
        }
        let inner = view.clipsToBounds ? frame : clip
        view.subviews.forEach { visit($0, inner, open) }
    }
    window.subviews.forEach { visit($0, window.bounds, false) }
    return areas
}

/// The rectangles of `maskAreas`.
@MainActor func maskRects(in window: UIWindow, level: PrivacyLevel, showAmounts: Bool = false) -> [CGRect] {
    maskAreas(in: window, level: level, showAmounts: showAmounts).map(\.rect)
}

/// A masked picture of the app's key window, masked exactly like replay frames. Used for screen sharing in chat.
public enum EngageFrames {
    @MainActor public static func take(_ config: FrameConfig = FrameConfig()) async -> CapturedFrame? { await FrameCapture.take(config) }
}

enum FrameCapture {
    /// Takes a masked frame of the key window. Returns nil, and nothing is sent, when masking fails or runs late.
    @MainActor static func take(_ config: FrameConfig, showAmounts: Bool = false) async -> CapturedFrame? {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first,
              window.bounds.width > 0 else { return nil }
        let started = Date()
        let masks = maskAreas(in: window, level: config.level, showAmounts: showAmounts)
        let scale = config.width / window.bounds.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        let raw = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        let level = config.level
        let budget = config.maskBudget
        return await Task.detached(priority: .utility) { () -> CapturedFrame? in
            guard let cg = raw.cgImage else { return nil }
            guard let found = textToHide(in: cg, level: level, showAmounts: showAmounts) else { return nil }
            let size = raw.size
            var areas = masks
            for found in found {
                let r = found.box
                let rect = CGRect(x: r.minX * size.width, y: (1 - r.maxY) * size.height, width: r.width * size.width, height: r.height * size.height)
                if !masks.contains(where: { $0.rect.contains(CGPoint(x: rect.midX, y: rect.midY)) }) {
                    areas.append(MaskArea(rect: rect, kind: found.kind))
                }
            }
            guard let painted = paintSkeletons(raw, areas, scale: scale),
                  Date().timeIntervalSince(started) <= budget, let jpeg = painted.image.jpegData(compressionQuality: 0.6),
                  let hash = greyHash(painted.image) else { return nil }
            return CapturedFrame(bytes: jpeg, mime: "image/jpeg", width: Int(painted.image.size.width), height: Int(painted.image.size.height), hash: hash, masks: painted.shapes)
        }.value
    }

    /// Normalised boxes of recognised text that must be hidden, or nil when recognition failed (the frame is dropped).
    static func textToHide(in image: CGImage, level: PrivacyLevel, showAmounts: Bool = false) -> [(box: CGRect, kind: MaskKind)]? {
        #if canImport(Vision)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return nil
        }
        return (request.results ?? []).flatMap { o -> [(box: CGRect, kind: MaskKind)] in
            guard let top = o.topCandidates(1).first else { return [] }
            if level == .sensitive {
                let secrets = sensitiveSpans(top.string)
                let money = showAmounts ? [] : amountSpans(top.string).filter { span in !secrets.contains { $0.overlaps(span) } }
                return (secrets.map { ($0, MaskKind.text) } + money.map { ($0, MaskKind.amount) }).map { span, kind in
                    ((try? top.boundingBox(for: span))?.boundingBox ?? o.boundingBox, kind)
                }
            }
            return level != .inputs || holdsPersonalData(top.string) ? [(o.boundingBox, .text)] : []
        }
        #else
        return level == .inputs || level == .sensitive ? [] : nil
        #endif
    }

    private static func greyHash(_ image: UIImage) -> String? {
        guard let cg = image.cgImage else { return nil }
        var pixels = [UInt8](repeating: 0, count: 64)
        guard let ctx = CGContext(data: &pixels, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
        return averageHash(pixels.map { Int($0) })
    }
}
#endif
