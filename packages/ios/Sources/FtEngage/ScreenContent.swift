import Foundation

public struct ScreenField: Equatable {
    public var label: String
    public var filled: Bool
    public var error: String?
    public init(label: String, filled: Bool, error: String? = nil) {
        self.label = label
        self.filled = filled
        self.error = error
    }
}

public struct ScreenError: Equatable {
    public var placement: String
    public var message: String
    public var field: String?
    public init(placement: String, message: String, field: String? = nil) {
        self.placement = placement
        self.message = message
        self.field = field
    }
}

/// What is on a screen, in words. Built by the UIKit reader or by the app, masked before it is sent.
public struct ScreenContent: Equatable {
    public var title: String?
    public var texts: [String]
    public var buttons: [String]
    public var fields: [ScreenField]
    public var errors: [ScreenError]
    public var images: Int
    public var listItems: Int
    public var dialog: String?

    public init(title: String? = nil, texts: [String] = [], buttons: [String] = [], fields: [ScreenField] = [], errors: [ScreenError] = [], images: Int = 0, listItems: Int = 0, dialog: String? = nil) {
        self.title = title
        self.texts = texts
        self.buttons = buttons
        self.fields = fields
        self.errors = errors
        self.images = images
        self.listItems = listItems
        self.dialog = dialog
    }

    struct Normalised {
        let props: [String: Any]
        let errors: [ScreenError]
        let fingerprint: String
        let empty: Bool
    }

    private static func clean(_ items: [String], _ cap: Int, _ hidden: (String, Int) -> String?) -> [String] {
        var out: [String] = []
        for raw in items {
            guard let t = hidden(raw, 60), !out.contains(t) else { continue }
            out.append(t)
            if out.count >= cap { break }
        }
        return out
    }

    private static func join(_ parts: [String]) -> String? {
        var out = ""
        for p in parts {
            let next = out.isEmpty ? p : "\(out) | \(p)"
            if next.count > 256 { break }
            out = next
        }
        return out.isEmpty ? nil : hideNames(out)
    }

    func normalised(strict: Bool = false) -> Normalised {
        let hidden: (String, Int) -> String? = { shownText($0, strict: strict, max: $1) }
        let t = Self.clean(texts, 24, hidden)
        let b = Self.clean(buttons, 16, hidden)
        let f = fields.prefix(16).map { ScreenField(label: hidden($0.label, 60) ?? "Field", filled: $0.filled, error: $0.error.flatMap { hidden($0, 120) }) }
        let e = errors.prefix(8).compactMap { x in hidden(x.message, 120).map { ScreenError(placement: x.placement, message: $0, field: x.field.flatMap { hidden($0, 60) }) } }
        let title = self.title.flatMap { hidden($0, 120) }
        let dialog = self.dialog.flatMap { hidden($0, 120) }
        let fieldText = f.map { "\($0.label) (\($0.filled ? "filled" : "empty")\($0.error == nil ? "" : ", error"))" }
        var props: [String: Any] = ["text_count": t.count, "button_count": b.count, "field_count": f.count, "error_count": e.count, "image_count": images, "list_items": listItems]
        props["title"] = title
        props["texts"] = Self.join(t)
        props["buttons"] = Self.join(b)
        props["fields"] = Self.join(fieldText)
        props["errors"] = Self.join(e.map(\.message))
        props["dialog"] = dialog
        let print = [title ?? "", b.joined(separator: ","), fieldText.joined(separator: ","), e.map { "\($0.placement)|\($0.field ?? "")|\($0.message)" }.joined(separator: ","), dialog ?? "", t.prefix(4).joined(separator: ",")].joined(separator: "#")
        return Normalised(props: props, errors: e, fingerprint: print, empty: title == nil && dialog == nil && e.isEmpty && t.isEmpty && b.isEmpty && f.isEmpty)
    }
}
