import Foundation

// What the resolver of adaptive designs takes and returns. The same rules run in every FT.Engage SDK and are
// checked against `packages/contracts/fixtures/adapt/`. Colours are `#RRGGBB`.

struct EngageScheme: Equatable, Sendable {
    var surface: String?
    var onSurface: String?
    var onSurfaceMuted: String?
    var outline: String?
    var primary: String?
    var onPrimary: String?
}

struct EngageShape: Equatable, Sendable {
    var card: Double?
    var button: Double?
    var buttonHeight: Double?
    var font: String?
    var headingFont: String?
    var baseSize: Double?
    var space: Double?
}

struct EngageLookEnv: Sendable {
    var width: Double
    var height: Double
    var dark = false
    var highContrast = false
    var forcedColors = false
    var reducedMotion = false
    var rtl = false
    var textScale: Double = 1
    var mappedLight = EngageScheme()
    var mappedDark = EngageScheme()
    var mapped = EngageShape()
    var auto = EngageScheme()
    var autoShape = EngageShape()
    var system = EngageScheme()
}

struct EngageColors: Equatable, Sendable {
    var surface: String
    var onSurface: String
    var muted: String
    var outline: String
    var primary: String
    var onPrimary: String
    var accentText: String
}

struct EngageFrame: Equatable, Sendable {
    enum Window: String, Sendable { case compact, medium, expanded }
    enum Presentation: String, Sendable { case dialog, sheet, full, banner }
    enum Place: String, Sendable { case top, center, bottom, topEnd, bottomEnd }
    var window: Window
    var short: Bool
    var presentation: Presentation
    var width: Double
    var place: Place
    var imageBeside: Bool
    var maxLines: Int?
    var stackButtons: Bool
}

struct EngageRow: Equatable, Sendable {
    var blocks: [Int]
    var stacked: Bool
}

struct EngagePageLook: Equatable, Sendable {
    var rows: [EngageRow]
    var aligns: [InAppAlign?]
}

struct EngageLook: Equatable, Sendable {
    var colors: EngageColors
    var primaryOutline: Bool
    var cardRadius: Double
    var buttonRadius: Double
    var buttonHeight: Double
    var font: String?
    var headingFont: String?
    var baseSize: Double
    var space: Double
    var frame: EngageFrame
    var pages: [EngagePageLook]
    var motion: String
    var rtl: Bool
    var textScale: Double
    var dark: Bool
}
