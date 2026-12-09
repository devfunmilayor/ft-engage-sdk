#if os(iOS)
import SwiftUI
import UIKit

/// Five animated emoji from "Very bad" to "Loved it", an optional comment and a short thank-you.
@available(iOS 16.0, *)
struct ChatRatingSheet: View {
    let palette: ChatPalette
    let emojiBase: String
    let onRate: (Int, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = 0
    @State private var comment = ""
    @State private var sent = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if sent {
                Text("\(ratingFaces[chosen - 1])  Thank you!")
                    .font(.system(size: 22, weight: .bold)).foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Text("How was this chat?").font(.system(size: 20, weight: .bold)).foregroundStyle(palette.ink)
                Text("Your rating helps the team.").foregroundStyle(palette.muted)
                HStack {
                    ForEach(0..<5) { i in
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.45)) { chosen = i + 1 }
                        } label: {
                            AnimatedEmoji(index: i, base: emojiBase)
                                .scaleEffect(chosen == i + 1 ? 1.3 : 1)
                                .opacity(chosen == 0 || chosen == i + 1 ? 1 : 0.35)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ratingWords[i])
                        .accessibilityAddTraits(chosen == i + 1 ? .isSelected : [])
                        if i < 4 { Spacer() }
                    }
                }
                .padding(.vertical, 8)
                Text(chosen == 0 ? " " : ratingWords[chosen - 1])
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.ink)
                    .frame(maxWidth: .infinity).id(chosen).transition(.opacity)
                if chosen > 0 {
                    TextField("Anything to add? (optional)", text: $comment, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(12)
                        .background(palette.card, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.line))
                    Button {
                        onRate(chosen, String(comment.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000)))
                        withAnimation(.spring()) { sent = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { dismiss() }
                    } label: {
                        Text("Send").font(.system(size: 16, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48)
                    }
                    .buttonStyle(.borderedProminent).tint(palette.accent)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .padding(20)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
#endif
