import AppKit

/// A single-line native field, mounted over the tab's title for one edit session.
@MainActor
final class TabNameEditor: NSTextField, NSTextFieldDelegate {
    private var completion: ((String?) -> Void)?

    override var needsPanelToBecomeKey: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    init(name: String, placeholder: String, completion: @escaping (String?) -> Void) {
        super.init(frame: .zero)
        stringValue = name
        placeholderString = placeholder
        isEditable = true
        isSelectable = true
        isBordered = false
        drawsBackground = true
        backgroundColor = .textBackgroundColor
        textColor = .textColor
        focusRingType = .exterior
        usesSingleLineMode = true
        cell?.isScrollable = true
        delegate = self
        setAccessibilityLabel("Nombre de la pestaña")
        self.completion = completion
    }

    required init?(coder: NSCoder) { fatalError("Use init(name:placeholder:completion:)") }

    func finish(commit: Bool) {
        finish(commit: commit, removingView: true)
    }

    private func finish(commit: Bool, removingView: Bool) {
        guard let completion else { return }
        self.completion = nil
        delegate = nil
        let name = stringValue
        (window as? VentanicaPanel)?.endInlineEditing(self)
        if removingView { removeFromSuperview() }
        completion(commit ? name : nil)
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        finish(commit: true)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.cancelOperation(_:)):
            finish(commit: false)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)),
             #selector(NSResponder.insertBacktab(_:)):
            finish(commit: true)
        default:
            return false
        }
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { finish(commit: false, removingView: false) }
        super.viewWillMove(toWindow: newWindow)
    }
}
