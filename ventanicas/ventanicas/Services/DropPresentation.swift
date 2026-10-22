import AppKit
import SwiftUI

@MainActor
final class DropPresentation {
    private var highlight: NSPanel?

    func showHighlight(frame: CGRect, adding: Bool) {
        if highlight == nil {
            let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.ignoresMouseEvents = true
            panel.level = .floating
            panel.hasShadow = false
            panel.isReleasedWhenClosed = false
            highlight = panel
        }
        highlight?.contentView = NSHostingView(rootView: DropHighlightView(adding: adding))
        highlight?.setFrame(frame, display: true)
        highlight?.orderFrontRegardless()
    }

    func hideHighlight() { highlight?.orderOut(nil) }

    func dismiss() { hideHighlight() }
}
