#if os(iOS)
import FtEngage
import SwiftUI

@available(iOS 16.0, *)
struct Avatar: View {
    let colors: MessengerColors
    var name: String?
    var url: String?
    var size: CGFloat = 44
    var online: Bool?
    var assistant = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack {
                Circle().fill(colors.accent)
                if let url, let u = URL(string: url), u.scheme == "https" {
                    AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { initial }.clipShape(Circle())
                } else if assistant {
                    Image(systemName: "sparkles").font(.system(size: size * 0.42)).foregroundStyle(colors.onAccent)
                } else {
                    initial
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
            if online == true {
                Circle().fill(colors.online).frame(width: size * 0.28, height: size * 0.28)
                    .overlay(Circle().stroke(colors.bg, lineWidth: 2)).accessibilityLabel("Online")
            }
        }
    }

    private var initial: some View {
        Text(String((name ?? "").prefix(1)).uppercased()).font(.system(size: size * 0.4, weight: .bold)).foregroundStyle(colors.onAccent)
    }
}

@available(iOS 16.0, *)
struct CountBadge: View {
    let count: Int
    let fill: Color
    var on: Color = .white

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)").font(.system(size: 11, weight: .bold)).foregroundStyle(on)
            .padding(.horizontal, 6).frame(minWidth: 19, minHeight: 19).background(fill, in: Capsule())
    }
}

@available(iOS 16.0, *)
struct PrimaryButton: View {
    let colors: MessengerColors
    let title: String
    var wide = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(colors.onAccent)
                .padding(.horizontal, 18).frame(maxWidth: wide ? .infinity : nil, minHeight: 46).background(colors.accent, in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.0, *)
struct GhostButton: View {
    let colors: MessengerColors
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(colors.ink)
                .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 46).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(colors.line)).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

@available(iOS 16.0, *)
struct Chips: View {
    let colors: MessengerColors
    let labels: [String]
    let selected: Int
    let pick: (Int) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(labels.enumerated()), id: \.offset) { i, label in
                    let on = i == selected
                    Button { pick(i) } label: {
                        Text(label).font(.system(size: 14)).foregroundStyle(on ? colors.bg : colors.ink)
                            .padding(.horizontal, 16).frame(minHeight: 40)
                            .background(on ? colors.ink : colors.bg, in: Capsule()).overlay(Capsule().strokeBorder(on ? colors.ink : colors.line))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 8)
        }
    }
}

@available(iOS 16.0, *)
struct Blank: View {
    let colors: MessengerColors
    let title: String
    let text: String
    var action: String?
    var run: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(colors.ink)
            Text(text).foregroundStyle(colors.muted)
            if let action { PrimaryButton(colors: colors, title: action, action: run) }
        }
        .multilineTextAlignment(.center).padding(32).frame(maxWidth: .infinity)
    }
}

/// Loading rows: the shape of the list with a light moving across it.
@available(iOS 16.0, *)
struct SkeletonRows: View {
    let colors: MessengerColors
    var rows = 6
    @State private var t: CGFloat = -1
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let fill = LinearGradient(colors: [colors.alt, colors.line, colors.alt], startPoint: UnitPoint(x: t, y: 0), endPoint: UnitPoint(x: t + 1, y: 0))
        VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { _ in
                HStack(spacing: 12) {
                    Circle().fill(fill).frame(width: 44, height: 44)
                    VStack(alignment: .leading, spacing: 8) {
                        RoundedRectangle(cornerRadius: 6).fill(fill).frame(width: 150, height: 14)
                        RoundedRectangle(cornerRadius: 6).fill(fill).frame(width: 230, height: 12)
                    }
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .accessibilityElement().accessibilityLabel("Loading")
        .onAppear { if !reduce { withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { t = 1 } } }
    }
}

@available(iOS 16.0, *)
struct MessengerHeader<Actions: View>: View {
    let colors: MessengerColors
    let title: String
    let onClose: (() -> Void)?
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 24, weight: .bold)).foregroundStyle(colors.ink).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
            Spacer()
            actions()
            if let onClose {
                Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 18, weight: .semibold)).foregroundStyle(colors.ink).frame(width: 44, height: 44) }
                    .accessibilityLabel("Close support")
            }
        }
        .padding(.leading, 16).padding(.trailing, 6).padding(.vertical, 6)
    }
}

@available(iOS 16.0, *)
extension MessengerHeader where Actions == EmptyView {
    init(colors: MessengerColors, title: String, onClose: (() -> Void)?) { self.init(colors: colors, title: title, onClose: onClose) { EmptyView() } }
}

@available(iOS 16.0, *)
struct BackHeader: View {
    let colors: MessengerColors
    let title: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: back) { Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).foregroundStyle(colors.ink).frame(width: 44, height: 44) }
                .accessibilityLabel("Back")
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(colors.ink).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 4)
    }
}

@available(iOS 16.0, *)
struct SearchField: View {
    let colors: MessengerColors
    let hint: String
    @Binding var text: String
    let search: (String) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(colors.muted)
            TextField(hint, text: $text).font(.system(size: 16)).foregroundStyle(colors.ink).submitLabel(.search)
                .onSubmit { search(text.trimmingCharacters(in: .whitespaces)) }
        }
        .padding(.horizontal, 14).frame(minHeight: 44).background(colors.alt, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16).padding(.vertical, 4)
    }
}
#endif
