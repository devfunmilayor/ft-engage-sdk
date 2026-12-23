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

/// Passwords, codes, identity, card and account numbers, email addresses and phone numbers. Nothing else.
private func holdsSecrets(_ text: String) -> Bool {
    if text.range(of: "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", options: .regularExpression) != nil { return true }
    guard let runs = try? NSRegularExpression(pattern: "\\+?\\(?\\d(?:[\\d ()\\-/.]*\\d)?") else { return true }
    return runs.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains { match in
        guard let range = Range(match.range, in: text) else { return false }
        let run = String(text[range])
        if run.filter(\.isNumber).count < 6 { return false }
        if run.range(of: "^(?:\\d{4}[-/.]\\d{1,2}[-/.]\\d{1,2}|\\d{1,2}[-/.]\\d{1,2}[-/.]\\d{2,4}|\\d{1,3}(?:,\\d{3})+(?:\\.\\d+)?|\\d+\\.\\d{1,2})$", options: .regularExpression) != nil { return false }
        let before = String(text[..<range.lowerBound])
        return before.range(of: "(?:[₦$€£¥₵]|NGN|USD|EUR|GBP|GHS|KES|ZAR|CAD)\\s?$", options: .regularExpression) == nil
    }
}

private func hideInput(_ field: UITextField) -> Bool {
    if field.isSecureTextEntry { return true }
    if [.emailAddress, .phonePad].contains(field.keyboardType) { return true }
    if let content = field.textContentType, [.password, .newPassword, .oneTimeCode, .creditCardNumber, .emailAddress, .telephoneNumber].contains(content) { return true }
    let label = [field.placeholder, field.accessibilityLabel].compactMap { $0 }.joined(separator: " ")
    let names = "pass[\\s_-]?(?:word|code)|\\bpin\\b|\\botp\\b|one.?time|\\bcvv\\b|card[\\s_-]?number|account[\\s_-]?number|\\bbvn\\b|\\bnin\\b|\\bssn\\b|social security|\\bsin\\b|passport|national id|id number|date of birth"
    if label.range(of: names, options: [.regularExpression, .caseInsensitive]) != nil { return true }
    let value = (field.text ?? "").replacingOccurrences(of: " ", with: "")
    return holdsSecrets(field.text ?? "") || (label.isEmpty && value.count >= 3 && value.allSatisfy(\.isNumber))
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

private func maskRects(in window: UIWindow, level: String) -> [CGRect] {
    var rects: [CGRect] = []
    func visit(_ view: UIView) {
        guard !view.isHidden, view.alpha > 0.01 else { return }
        let frame = view.convert(view.bounds, to: window)
        guard frame.intersects(window.bounds) else { return }
        if alwaysHidden(view, level: level) {
            rects.append(frame)
            return
        }
        if let label = view as? UILabel, level == "sensitive" ? holdsSecrets(label.text ?? "") : level != "inputs" || holdsPersonalData(label.text ?? "") {
            rects.append(frame)
        } else if level == "structure", view is UIImageView || NSStringFromClass(type(of: view)).contains("ImageView") {
            rects.append(frame)
        }
        view.subviews.forEach(visit)
    }
    window.subviews.forEach(visit)
    return rects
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

    @objc(capture:width:budgetMs:resolver:rejecter:)
    func capture(_ level: String, width: NSNumber, budgetMs: NSNumber, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
        DispatchQueue.main.async {
            guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.windows.first { $0.isKeyWindow } }).first,
                  window.bounds.width > 0 else { return resolve(nil) }
            let started = Date()
            let masks = maskRects(in: window, level: level)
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
                let found = (request.results ?? []).compactMap { o -> CGRect? in
                    guard let text = o.topCandidates(1).first?.string,
                          level == "sensitive" ? holdsSecrets(text) : level != "inputs" || holdsPersonalData(text) else { return nil }
                    let b = o.boundingBox
                    return CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height)
                }
                let masked = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    raw.draw(at: .zero)
                    UIColor(red: 0.08, green: 0.09, blue: 0.11, alpha: 1).setFill()
                    for r in masks + found { UIBezierPath(roundedRect: r.insetBy(dx: -1, dy: -1), cornerRadius: 4).fill() }
                }
                guard Date().timeIntervalSince(started) * 1000 <= budgetMs.doubleValue,
                      let jpeg = masked.jpegData(compressionQuality: 0.6), let mcg = masked.cgImage else { return resolve(nil) }
                var pixels = [UInt8](repeating: 0, count: 64)
                guard let ctx = CGContext(data: &pixels, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 8,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return resolve(nil) }
                ctx.draw(mcg, in: CGRect(x: 0, y: 0, width: 8, height: 8))
                resolve([
                    "data": jpeg.base64EncodedString(),
                    "mime": "image/jpeg",
                    "width": Int(size.width * scale),
                    "height": Int(size.height * scale),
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
