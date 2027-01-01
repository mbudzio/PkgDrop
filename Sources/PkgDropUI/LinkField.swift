import AppKit
import SwiftUI

/// A one-line field for links. It has its own plain-text editor, so the text always has the app's color, and a pasted
/// link loses its formatting and line breaks, which could push it out of sight.
struct LinkField: View {
    @Binding var text: String
    @Binding var typing: Bool
    var hint: String
    var label: String
    var size: CGFloat = 13
    var height: CGFloat = 30
    /// Puts the cursor in the field as soon as it appears.
    var ready = false
    var send: () -> Void

    var body: some View {
        LinkInputView(text: $text, typing: $typing, hint: hint, label: label, size: size, ready: ready, send: send)
            .padding(.horizontal, 10).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.page))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(typing ? Color.act : Color.mute.opacity(0.7), lineWidth: typing ? 2 : 1))
            .contentShape(Rectangle()).onTapGesture { typing = true }
    }

    /// The first line that isn't empty, without spaces around it.
    static func clean(_ s: String) -> String {
        for l in s.prefix(20_000).split(whereSeparator: \.isNewline) {
            let t = l.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return String(t.prefix(8_000)) }
        }
        return ""
    }
}

private struct LinkInputView: NSViewRepresentable {
    @Binding var text: String
    @Binding var typing: Bool
    var hint: String, label: String, size: CGFloat, ready: Bool
    var send: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> LinkInput {
        let f = LinkInput(frame: .zero)
        f.font = .systemFont(ofSize: size)
        f.ready = ready
        f.delegate = context.coordinator
        f.onFocus = { [weak c = context.coordinator] in c?.focus(true) }
        return f
    }

    func updateNSView(_ f: LinkInput, context: Context) {
        context.coordinator.view = self
        if f.stringValue != text { f.stringValue = text }
        if f.placeholderAttributedString?.string != hint {
            f.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.foregroundColor: Token.mute.ns, .font: NSFont.systemFont(ofSize: size)])
            f.setAccessibilityLabel(label)
        }
        if typing, f.currentEditor() == nil {
            DispatchQueue.main.async { if f.currentEditor() == nil { f.window?.makeFirstResponder(f) } }
        }
    }

    // The width comes from the window, never from the length of the link.
    func sizeThatFits(_ p: ProposedViewSize, nsView: LinkInput, context: Context) -> CGSize? {
        let w = p.width ?? 200
        return CGSize(width: w.isFinite ? max(40, w) : 10_000, height: ceil(nsView.cell?.cellSize.height ?? 20))
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var view: LinkInputView
        init(_ v: LinkInputView) { view = v }

        func focus(_ on: Bool) { DispatchQueue.main.async { if self.view.typing != on { self.view.typing = on } } }

        func controlTextDidChange(_ n: Notification) {
            if let f = n.object as? NSTextField { view.text = f.stringValue }
        }

        func controlTextDidEndEditing(_ n: Notification) { focus(false) }

        func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
            guard s == #selector(NSResponder.insertNewline(_:)) else { return false }
            view.text = textView.string
            view.send()
            return true
        }
    }
}

final class LinkInput: NSTextField {
    var onFocus: () -> Void = {}
    var ready = false
    let editor = LinkEditor.make()

    override class var cellClass: AnyClass? {
        get { LinkCell.self }
        set {}
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isEditable = true
        isSelectable = true
        isBordered = false
        isBezeled = false
        drawsBackground = false
        focusRingType = .none
        allowsEditingTextAttributes = false
        importsGraphics = false
        isAutomaticTextCompletionEnabled = false
        textColor = Token.ink.ns
        usesSingleLineMode = true
        maximumNumberOfLines = 1
        cell?.isScrollable = true
        cell?.wraps = false
        // Shows the beginning and the file name when the link doesn't fit.
        lineBreakMode = .byTruncatingMiddle
        setContentCompressionResistancePriority(.init(1), for: .horizontal)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: super.intrinsicContentSize.height) }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus() }
        return ok
    }

    // macOS puts the cursor in the first field of a new window; outside a form it should wait for a click.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let w = self.window else { return }
            if self.ready { w.makeFirstResponder(self) } else if self.currentEditor() != nil, self.stringValue.isEmpty { w.makeFirstResponder(nil) }
        }
    }
}

final class LinkCell: NSTextFieldCell {
    override func fieldEditor(for v: NSView) -> NSTextView? { (v as? LinkInput)?.editor }

    override func setUpFieldEditorAttributes(_ t: NSText) -> NSText {
        let t = super.setUpFieldEditorAttributes(t)
        (t as? LinkEditor)?.dress(font ?? .systemFont(ofSize: 13))
        return t
    }
}

final class LinkEditor: NSTextView {
    static func make() -> LinkEditor {
        let e = LinkEditor(usingTextLayoutManager: false)
        e.isFieldEditor = true
        e.isRichText = false
        e.importsGraphics = false
        e.allowsUndo = true
        // None of the writing aids help with an address, and they slow down long ones.
        e.isContinuousSpellCheckingEnabled = false
        e.isGrammarCheckingEnabled = false
        e.isAutomaticSpellingCorrectionEnabled = false
        e.isAutomaticTextReplacementEnabled = false
        e.isAutomaticTextCompletionEnabled = false
        e.isAutomaticQuoteSubstitutionEnabled = false
        e.isAutomaticDashSubstitutionEnabled = false
        e.isAutomaticLinkDetectionEnabled = false
        e.isAutomaticDataDetectionEnabled = false
        e.smartInsertDeleteEnabled = false
        if #available(macOS 15.0, *) { e.writingToolsBehavior = .none }
        return e
    }

    func dress(_ font: NSFont) {
        drawsBackground = false
        textColor = Token.ink.ns
        insertionPointColor = Token.ink.ns
        typingAttributes = [.foregroundColor: Token.ink.ns, .font: font]
    }

    override func paste(_ sender: Any?) {
        let s = LinkField.clean(NSPasteboard.general.string(forType: .string) ?? "")
        guard !s.isEmpty else { return NSSound.beep() }
        insertText(s, replacementRange: selectedRange())
        scrollRangeToVisible(selectedRange())
    }

    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
    override func pasteAsRichText(_ sender: Any?) { paste(sender) }
}
