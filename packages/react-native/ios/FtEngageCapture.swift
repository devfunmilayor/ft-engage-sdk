import UIKit
import Vision
#if canImport(AdServices)
import AdServices
#endif

private func holdsPersonalData(_ text: String) -> Bool {
    let plain = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    guard !plain.isEmpty else { return false }
    return redactText(plain, max: 100_000) != plain
}

private func holdsSecrets(_ text: String) -> Bool { !sensitiveSpans(text).isEmpty }

private func hideInput(_ field: UITextField) -> Bool {
    var secret = field.isSecureTextEntry || [.emailAddress, .phonePad, .namePhonePad].contains(field.keyboardType)
    if let content = field.textContentType, [.password, .newPassword, .oneTimeCode, .creditCardNumber, .emailAddress, .telephoneNumber].contains(content) { secret = true }
    let label = [field.placeholder, field.accessibilityLabel].compactMap { $0 }.joined(separator: " ")
    return hideField(value: field.text ?? "", label: label, secret: secret)
}

private func nativeId(_ view: UIView) -> String? {
    for name in ["nativeID", "nativeId"] where view.responds(to: NSSelectorFromString(name)) {
        if let value = view.value(forKey: name) as? String { return value }
    }
    return nil
}

private func alwaysHidden(_ view: UIView, level: String) -> Bool {
    if nativeId(view) == "ft-engage-sensitive" { return true }
    if level == "sensitive", let field = view as? UITextField { return hideInput(field) }
    if view is UITextField || view is UISearchBar { return level != "sensitive" }
    if let text = view as? UITextView, text.isEditable || text.isSecureTextEntry { return level != "sensitive" || text.isSecureTextEntry || holdsSecrets(text.text ?? "") }
    let name = NSStringFromClass(type(of: view))
    return ["WKWebView", "AVPlayer", "MKMapView", "AVCaptureVideoPreview", "RCTVideo", "Camera"].contains { name.contains($0) }
}

private func maskAreas(in window: UIWindow, level: String, showAmounts: Bool) -> [MaskArea] {
    var areas: [MaskArea] = []
    func visit(_ view: UIView) {
        guard !view.isHidden, view.alpha > 0.01 else { return }
        let frame = view.convert(view.bounds, to: window)
        guard frame.intersects(window.bounds) else { return }
        if alwaysHidden(view, level: level) {
            let kind: MaskKind = view is UITextField || view is UITextView ? .field : .surface
            areas.append(MaskArea(rect: frame, kind: kind, radius: view.layer.cornerRadius > 0 ? view.layer.cornerRadius : 8))
            return
        }
        if level == "sensitive", !showAmounts, let field = view as? UITextField, let value = field.text, !value.isEmpty,
           amountLabel([field.placeholder, field.accessibilityLabel].compactMap { $0 }.joined(separator: " ")) || !amountSpans(value).isEmpty {
            areas.append(MaskArea(rect: frame, kind: .field))
            return
        }
        if let label = view as? UILabel {
            let text = label.text ?? ""
            if level == "sensitive" {
                if holdsSecrets(text) { areas.append(MaskArea(rect: frame, kind: .text)) }
                else if !showAmounts, !amountSpans(text).isEmpty { areas.append(MaskArea(rect: frame, kind: .amount)) }
            } else if level != "inputs" || holdsPersonalData(text) {
                areas.append(MaskArea(rect: frame, kind: .text))
            }
        } else if level == "structure", view is UIImageView || NSStringFromClass(type(of: view)).contains("ImageView") {
            areas.append(MaskArea(rect: frame, kind: .image))
        }
        view.subviews.forEach(visit)
    }
    window.subviews.forEach(visit)
    return areas
}

private func averageHash(_ grey: [Int]) -> String {
    let mean = Double(grey.reduce(0, +)) / 64
    var bits: UInt64 = 0
    for v in grey { bits = (bits << 1) | (Double(v) >= mean ? 1 : 0) }
    return String(format: "%016llx", bits)
}

/// Masked screen capture for FT.Engage replay in React Native. The same rules as the iOS SDK: inputs, secure
/// fields, views with nativeID "ft-engage-sensitive", web views and video are painted over, and on-device Vision
/// text recognition boxes personal data. A frame whose masking fails or runs late is never returned.
@objc(FtEngageCapture)
class FtEngageCapture: NSObject {
    @objc static func requiresMainQueueSetup() -> Bool { false }

    @objc(capture:width:budgetMs:showAmounts:resolver:rejecter:)
    func capture(_ level: String, width: NSNumber, budgetMs: NSNumber, showAmounts: Bool, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
        DispatchQueue.main.async {
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first,
                  window.bounds.width > 0 else { return resolve(nil) }
            let started = Date()
            let masks = maskAreas(in: window, level: level, showAmounts: showAmounts)
            let scale = CGFloat(truncating: width) / window.bounds.width
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            let raw = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
            DispatchQueue.global(qos: .utility).async {
                guard let cg = raw.cgImage else { return resolve(nil) }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .fast
                request.usesLanguageCorrection = false
                do {
                    try VNImageRequestHandler(cgImage: cg).perform([request])
                } catch {
                    return resolve(nil)
                }
                let size = raw.size
                var areas = masks
                for o in request.results ?? [] {
                    guard let text = o.topCandidates(1).first?.string else { continue }
                    let money = level == "sensitive" && !showAmounts && !amountSpans(text).isEmpty
                    guard money || (level == "sensitive" ? holdsSecrets(text) : level != "inputs" || holdsPersonalData(text)) else { continue }
                    let b = o.boundingBox
                    let rect = CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height)
                    if !masks.contains(where: { $0.rect.contains(CGPoint(x: rect.midX, y: rect.midY)) }) {
                        areas.append(MaskArea(rect: rect, kind: money && !holdsSecrets(text) ? .amount : .text))
                    }
                }
                guard let painted = paintSkeletons(raw, areas, scale: scale),
                      Date().timeIntervalSince(started) * 1000 <= budgetMs.doubleValue,
                      let jpeg = painted.image.jpegData(compressionQuality: 0.6), let mcg = painted.image.cgImage else { return resolve(nil) }
                var pixels = [UInt8](repeating: 0, count: 64)
                guard let ctx = CGContext(data: &pixels, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return resolve(nil) }
                ctx.draw(mcg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
                resolve([
                    "data": jpeg.base64EncodedString(),
                    "mime": "image/jpeg",
                    "width": Int(painted.image.size.width),
                    "height": Int(painted.image.size.height),
                    "masks": painted.shapes.prefix(100).map(\.wire),
                    "hash": averageHash(pixels.map { Int($0) }),
                    "kind": "image",
                ])
            }
        }
    }

    @objc(integrityChecks:resolver:rejecter:)
    func integrityChecks(_ bundleId: String?, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        resolve(RnIntegrity.checks(bundleId: bundleId))
    }

    @objc(integrityToken:resolver:rejecter:)
    func integrityToken(_ nonce: String, resolver resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        Task { resolve(await RnAppAttest.token(nonce: nonce)) }
    }

    @objc(appId:rejecter:)
    func appId(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        resolve(Bundle.main.bundleIdentifier)
    }

    @objc(integrityVerified:rejecter:)
    func integrityVerified(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        RnAppAttest.attested()
        resolve(nil)
    }

    /// The Apple Search Ads attribution token on iOS 14.3 and later. It needs no permission prompt.
    @objc(installSource:rejecter:)
    func installSource(_ resolve: @escaping RCTPromiseResolveBlock, rejecter reject: @escaping RCTPromiseRejectBlock) {
        DispatchQueue.global(qos: .utility).async {
            var found: [String: String] = [:]
            #if canImport(AdServices) && !targetEnvironment(simulator)
            if #available(iOS 14.3, *), let token = try? AAAttribution.attributionToken() {
                found["appleToken"] = token
            }
            #endif
            resolve(found)
        }
    }
}
