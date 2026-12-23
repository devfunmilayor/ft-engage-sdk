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
    if view.engageSensitive { return true }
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

/// The areas to paint over, in window points. Default-deny: inputs, sensitive views, web views, video, maps and
/// cameras are always covered, and labels holding personal data are covered at the default level.
@MainActor func maskRects(in window: UIWindow, level: PrivacyLevel) -> [CGRect] {
    var rects: [CGRect] = []
    func visit(_ view: UIView) {
        guard !view.isHidden, view.alpha > 0.01 else { return }
        let frame = view.convert(view.bounds, to: window)
        guard frame.intersects(window.bounds) else { return }
        if alwaysHidden(view, level: level) {
            rects.append(frame)
            return
        }
        if let label = view as? UILabel {
            let text = label.text ?? ""
            let hide = level == .sensitive ? !sensitiveSpans(text).isEmpty : level != .inputs || holdsPersonalData(text)
            if hide { rects.append(frame) }
        } else if level == .structure, view is UIImageView {
            rects.append(frame)
        }
        view.subviews.forEach(visit)
    }
    window.subviews.forEach(visit)
    return rects
}

/// A masked picture of the app's key window, masked exactly like replay frames. Used for screen sharing in chat.
public enum EngageFrames {
    @MainActor public static func take(_ config: FrameConfig = FrameConfig()) async -> CapturedFrame? { await FrameCapture.take(config) }
}

enum FrameCapture {
    /// Takes a masked frame of the key window. Returns nil, and nothing is sent, when masking fails or runs late.
    @MainActor static func take(_ config: FrameConfig) async -> CapturedFrame? {
        guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first,
              window.bounds.width > 0 else { return nil }
        let started = Date()
        let masks = maskRects(in: window, level: config.level)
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
            guard let found = textToHide(in: cg, level: level) else { return nil }
            let size = raw.size
            let masked = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
                raw.draw(at: .zero)
                UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1).setFill()
                for r in masks + found.map({ CGRect(x: $0.minX * size.width, y: (1 - $0.maxY) * size.height, width: $0.width * size.width, height: $0.height * size.height) }) {
                    UIBezierPath(roundedRect: r.insetBy(dx: -1, dy: -1), cornerRadius: 4).fill()
                }
                _ = ctx
            }
            guard Date().timeIntervalSince(started) <= budget, let jpeg = masked.jpegData(compressionQuality: 0.6),
                  let hash = greyHash(masked) else { return nil }
            return CapturedFrame(bytes: jpeg, mime: "image/jpeg", width: Int(size.width * scale), height: Int(size.height * scale), hash: hash)
        }.value
    }

    /// Normalised boxes of recognised text that must be hidden, or nil when recognition failed (the frame is dropped).
    static func textToHide(in image: CGImage, level: PrivacyLevel) -> [CGRect]? {
        #if canImport(Vision)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: image).perform([request])
        } catch {
            return nil
        }
        return (request.results ?? []).flatMap { o -> [CGRect] in
            guard let top = o.topCandidates(1).first else { return [] }
            if level == .sensitive {
                return sensitiveSpans(top.string).map { (try? top.boundingBox(for: $0))?.boundingBox ?? o.boundingBox }
            }
            return level != .inputs || holdsPersonalData(top.string) ? [o.boundingBox] : []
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
