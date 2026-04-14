import SwiftUI
import UIKit

struct TeleprompterTextView: UIViewRepresentable {
    let text: String
    let fontSize: CGFloat
    let highlightedRange: NSRange?

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UITextView {
        let textView = UITextView()
        textView.isEditable = false
        textView.isSelectable = false
        textView.isScrollEnabled = true
        textView.showsVerticalScrollIndicator = false
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 24, left: 0, bottom: 160, right: 0)
        textView.textContainer.lineFragmentPadding = 0
        textView.adjustedContentInsetDidChange()
        return textView
    }

    func updateUIView(_ uiView: UITextView, context: Context) {
        let didChangeText = context.coordinator.lastText != text
            || context.coordinator.lastFontSize != fontSize
            || context.coordinator.lastRange != highlightedRange

        guard didChangeText else {
            return
        }

        uiView.attributedText = makeAttributedText()

        context.coordinator.lastText = text
        context.coordinator.lastFontSize = fontSize

        if context.coordinator.lastRange != highlightedRange {
            context.coordinator.lastRange = highlightedRange
            centerHighlightedRange(in: uiView)
        }
    }

    private func makeAttributedText() -> NSAttributedString {
        let attributedString = NSMutableAttributedString(string: text)
        let fullRange = NSRange(location: 0, length: attributedString.length)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing
        paragraphStyle.alignment = .left

        attributedString.addAttributes(
            [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .semibold),
                .foregroundColor: UIColor.white,
                .paragraphStyle: paragraphStyle
            ],
            range: fullRange
        )

        if let highlightedRange,
           highlightedRange.location != NSNotFound,
           NSMaxRange(highlightedRange) <= attributedString.length {
            attributedString.addAttributes(
                [
                    .foregroundColor: UIColor.white,
                    .backgroundColor: UIColor(white: 0.34, alpha: 0.9)
                ],
                range: highlightedRange
            )
        }

        return attributedString
    }

    private func centerHighlightedRange(in textView: UITextView) {
        guard let highlightedRange,
              highlightedRange.location != NSNotFound,
              NSMaxRange(highlightedRange) <= textView.attributedText.length else {
            return
        }

        textView.layoutManager.ensureLayout(for: textView.textContainer)
        let glyphRange = textView.layoutManager.glyphRange(
            forCharacterRange: highlightedRange,
            actualCharacterRange: nil
        )

        var rect = textView.layoutManager.boundingRect(
            forGlyphRange: glyphRange,
            in: textView.textContainer
        )
        rect.origin.y += textView.textContainerInset.top

        let desiredTopOffset = effectiveLineHeight * 1.15
        let anchoredOffset = max(-textView.adjustedContentInset.top, rect.minY - desiredTopOffset)

        guard abs(textView.contentOffset.y - anchoredOffset) > 2 else {
            return
        }

        textView.setContentOffset(CGPoint(x: 0, y: anchoredOffset), animated: true)
    }

    private var lineSpacing: CGFloat {
        max(12, fontSize * 0.22)
    }

    private var effectiveLineHeight: CGFloat {
        UIFont.systemFont(ofSize: fontSize, weight: .semibold).lineHeight + lineSpacing
    }

    final class Coordinator {
        var lastText = ""
        var lastFontSize: CGFloat = 0
        var lastRange: NSRange?
    }
}
