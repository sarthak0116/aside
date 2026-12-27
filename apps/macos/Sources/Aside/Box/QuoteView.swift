import AsideCore
import SwiftUI

/// The selected text above the input. It is always shown, so nobody sends text by accident.
struct QuoteView: View {
    let quote: Quote
    let textSize: Double
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                // The note takes the second line, so the quote stays two lines high.
                QuotePreview(quote: quote, textSize: textSize, lineLimit: quote.isShortened ? 1 : 2)
                if quote.isShortened {
                    Text("Shortened to the first \(Quote.limit.formatted()) characters")
                        .font(.system(size: textSize - 1, weight: .medium))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RemoveButton(label: "Remove the selected text", action: onRemove)
                .padding(.top, -4)
        }
        .foregroundStyle(Color(nsColor: .labelColor))
        .padding(EdgeInsets(top: 11, leading: 16, bottom: 0, trailing: 11))
    }
}

/// Removes something attached to the next question.
struct RemoveButton: View {
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(nsColor: .labelColor))
                .frame(width: 24, height: 24)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The start of a quote, marked with a quote symbol.
struct QuotePreview: View {
    let quote: Quote
    let textSize: Double
    var lineLimit = 2

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "text.quote").accessibilityHidden(true)
            Text(quote.preview)
                .lineLimit(lineLimit)
                .accessibilityLabel("Selected text: \(quote.preview)")
        }
        .font(.system(size: textSize - 1))
    }
}
