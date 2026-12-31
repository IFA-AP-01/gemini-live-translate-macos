import SwiftUI
import AppKit
import QuartzCore

struct CaptionScrollTextView: NSViewRepresentable {
    let text: String
    let settings: AppSettings

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.verticalScroller?.controlSize = .small

        let textView = NSTextView()
        textView.drawsBackground = false
        textView.isEditable = false
        textView.isSelectable = false
        textView.textContainerInset = NSSize(width: 0, height: 8)
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.layoutManager?.allowsNonContiguousLayout = false

        scrollView.documentView = textView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView, let storage = textView.textStorage else { return }
        let coordinator = context.coordinator
        let styleChanged = coordinator.lastSettings != settings
        guard coordinator.lastText != text || styleChanged else { return }

        let followsText = coordinator.isScrolling || isNearBottom(scrollView)
        // Only the part that changed is replaced, so the lines above it are not laid out again.
        let kept = styleChanged ? 0 : (coordinator.lastText as NSString).commonPrefix(with: text, options: .literal).utf16.count
        let changed = (text as NSString).substring(from: kept)
        storage.replaceCharacters(in: NSRange(location: kept, length: storage.length - kept), with: attributedText(changed))

        coordinator.lastText = text
        coordinator.lastSettings = settings
        coordinator.reveal(text, in: textView, color: settings.subtitleColor.nsColor)

        if followsText {
            DispatchQueue.main.async {
                coordinator.scrollToBottom(of: scrollView)
            }
        }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.stopFading()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    private func attributedText(_ value: String) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        paragraph.alignment = .left

        let font = settings.subtitleFontName.nsFont(
            size: CGFloat(settings.subtitleFontSize),
            bold: settings.subtitleIsBold,
            italic: settings.subtitleIsItalic
        )

        var attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: settings.subtitleColor.nsColor,
            .paragraphStyle: paragraph
        ]

        if settings.subtitleIsUnderline {
            attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }

        return NSAttributedString(string: value, attributes: attributes)
    }

    private func isNearBottom(_ scrollView: NSScrollView) -> Bool {
        guard let documentView = scrollView.documentView else { return true }
        let maxY = max(0, documentView.bounds.height - scrollView.contentSize.height)
        let currentY = scrollView.contentView.bounds.origin.y
        return maxY - currentY < 50
    }

    final class Coordinator: NSObject {
        var lastText = ""
        var lastSettings: AppSettings?
        private(set) var isScrolling = false
        private var scrollTarget: CGFloat = 0
        private var wordReveal = WordReveal()
        private var color = NSColor.white
        private weak var textView: NSTextView?
        private var displayLink: CADisplayLink?

        func reveal(_ text: String, in textView: NSTextView, color: NSColor) {
            self.textView = textView
            self.color = color
            wordReveal.update(text: text, now: CACurrentMediaTime())
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            fadeWords()
            if displayLink == nil {
                displayLink = textView.displayLink(target: self, selector: #selector(fadeWords))
                displayLink?.add(to: .main, forMode: .common)
            }
        }

        func stopFading() {
            displayLink?.invalidate()
            displayLink = nil
        }

        /// Temporary attributes change only the drawing, never the layout.
        @objc private func fadeWords() {
            guard let layoutManager = textView?.layoutManager else { return stopFading() }
            let now = CACurrentMediaTime()
            var isFading = false
            // Words start in order, so everything before the first finished one is already visible.
            for (index, range) in wordReveal.words.enumerated().reversed() {
                let opacity = wordReveal.opacity(ofWord: index, now: now)
                if opacity < 1 {
                    isFading = true
                    let faded = color.withAlphaComponent(color.alphaComponent * opacity)
                    layoutManager.addTemporaryAttribute(.foregroundColor, value: faded, forCharacterRange: range)
                } else {
                    let visible = NSRange(location: 0, length: NSMaxRange(range))
                    layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: visible)
                    break
                }
            }
            if !isFading { stopFading() }
        }

        func scrollToBottom(of scrollView: NSScrollView) {
            guard let documentView = scrollView.documentView else { return }
            let target = max(0, documentView.bounds.height - scrollView.contentView.bounds.height)
            guard target != (isScrolling ? scrollTarget : scrollView.contentView.bounds.origin.y) else { return }
            scrollTarget = target
            isScrolling = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.35
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                scrollView.contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: target))
            } completionHandler: { [weak self] in
                guard let self, self.scrollTarget == target else { return }
                self.isScrolling = false
            }
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }
}
