import AppKit
import SwiftUI

struct NativeTabStrip: NSViewRepresentable {
    let group: Ventanica
    let windows: [ManagedWindow]
    let selectedID: CGWindowID
    let tint: NSColor?
    let store: WorkspaceStore
    let onFramesChanged: ([CGWindowID: CGRect]) -> Void

    func makeNSView(context: Context) -> NativeTabStripView {
        NativeTabStripView(group: group, store: store)
    }

    func updateNSView(_ view: NativeTabStripView, context: Context) {
        view.onFramesChanged = onFramesChanged
        view.configure(windows: windows, selectedID: selectedID, tint: tint)
    }
}

@MainActor
final class NativeTabStripView: NSView {
    let group: Ventanica
    weak var store: WorkspaceStore?
    var onFramesChanged: (([CGWindowID: CGRect]) -> Void)?
    private let scrollView = NSScrollView()
    private let document = TabStripDocumentView()
    private var cells: [CGWindowID: NativeTabCell] = [:]
    private var members: [ManagedWindow] = []
    private var gapIndex: Int?
    private var gapWidth: CGFloat = 0
    private var layoutFrames: [CGRect] = []
    private var boundsObserver: TabStripBoundsObservation?
    private var lastPublished: [CGWindowID: CGRect] = [:]

    override var isFlipped: Bool { true }

    init(group: Ventanica, store: WorkspaceStore) {
        self.group = group
        self.store = store
        super.init(frame: .zero)
        scrollView.drawsBackground = false
        scrollView.contentView.drawsBackground = false
        scrollView.autoresizingMask = [.width, .height]
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        scrollView.documentView = document
        document.wantsLayer = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        addSubview(scrollView)
        boundsObserver = TabStripBoundsObservation(NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.publishFrames() } })
        store.tabDragging.register(self)
    }

    required init?(coder: NSCoder) { fatalError("Use init(group:store:)") }

    override func layout() {
        super.layout()
        if scrollView.frame != bounds {
            scrollView.frame = bounds
            relayout(animated: false)
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed {
            scrollView.frame = bounds
            relayout(animated: false)
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        publishFrames()
    }

    func configure(windows: [ManagedWindow], selectedID: CGWindowID, tint: NSColor?) {
        let previousIDs = members.map(\.id)
        let previousWidths = orderedCells.map(\.preferredWidth)
        members = windows
        let ids = Set(windows.map(\.id))
        for id in Array(cells.keys) where !ids.contains(id) { cells.removeValue(forKey: id)?.removeFromSuperview() }
        for member in windows where member.id != store?.tabDragging.activeWindowID {
            if let cell = cells[member.id] {
                cell.configure(member: member, selected: selectedID == member.id, tint: tint)
            } else if let store {
                let cell = NativeTabCell(member: member, selected: selectedID == member.id, tint: tint,
                                         strip: self, store: store)
                cells[member.id] = cell
                document.addSubview(cell)
            }
        }
        // AppKit subview order controls both painting and mouse targeting.
        // Earlier tabs cover later ones; selection always comes to the front.
        for cell in orderedCells.reversed() {
            document.addSubview(cell, positioned: .above, relativeTo: nil)
        }
        if let active = cells[selectedID] {
            document.addSubview(active, positioned: .above, relativeTo: nil)
        }
        // Publishing control bounds updates the SwiftUI bridge too. Do not let
        // that feedback cancel a running gap animation with identical geometry.
        if previousIDs != windows.map(\.id) || previousWidths != orderedCells.map(\.preferredWidth) {
            relayout(animated: false)
        }
    }

    private var orderedCells: [NativeTabCell] { members.compactMap { cells[$0.id] } }

    func lift(_ id: CGWindowID) -> NativeTabCell? {
        let cell = cells.removeValue(forKey: id)
        cell?.removeFromSuperview()
        return cell
    }

    func adopt(_ cell: NativeTabCell) {
        cell.removeFromSuperview()
        cell.strip = self
        cell.autoresizingMask = []
        cells[cell.member.id] = cell
        document.addSubview(cell)
        configure(windows: group.windows, selectedID: group.selectedID, tint: group.tintColor)
        relayout(animated: false)
    }

    func showGap(at index: Int?, width: CGFloat, animated: Bool = true) {
        guard gapIndex != index || gapWidth != width else { return }
        gapIndex = index
        gapWidth = width
        relayout(animated: animated)
    }

    func insertionPoint(at screenCenter: CGPoint) -> (index: Int, point: TabInsertionPoint) {
        guard let window else { return (0, .end) }
        let local = document.convert(window.convertPoint(fromScreen: screenCenter), from: nil)
        let index = TabStripLayout.insertionIndex(centerX: local.x, frames: layoutFrames, current: gapIndex)
        let cells = orderedCells
        return (index, index < cells.count ? .before(cells[index].member.id) : .end)
    }

    func scrollToward(_ screenPoint: CGPoint, distance: CGFloat) {
        guard let window else { return }
        let clip = scrollView.contentView
        let local = clip.convert(window.convertPoint(fromScreen: screenPoint), from: nil)
        let relativeX = local.x - clip.bounds.minX
        let delta: CGFloat = relativeX < 24 ? -distance : (relativeX > clip.bounds.width - 24 ? distance : 0)
        let x = min(max(0, clip.bounds.minX + delta), max(0, document.frame.width - clip.bounds.width))
        guard x != clip.bounds.minX else { return }
        clip.scroll(to: CGPoint(x: x, y: 0))
        scrollView.reflectScrolledClipView(clip)
    }

    private func relayout(animated: Bool) {
        let cells = orderedCells
        let plan = TabStripLayout.frames(widths: cells.map(\.preferredWidth), gapIndex: gapIndex, gapWidth: gapWidth, spacing: group.style.tabSpacing, leadingInset: group.style.tabInset)
        layoutFrames = plan.tabs
        document.setFrameSize(NSSize(width: max(scrollView.contentSize.width, plan.width), height: 28))
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated && window != nil ? 0.14 : 0
            context.allowsImplicitAnimation = true
            for (cell, frame) in zip(cells, plan.tabs) {
                if !animated { cell.layer?.removeAllAnimations() }
                cell.setFrameSize(frame.size)
                if animated { cell.animator().setFrameOrigin(frame.origin) }
                else { cell.setFrameOrigin(frame.origin) }
            }
        }
        publishFrames()
    }

    private func publishFrames() {
        guard let root = window?.contentView else { return }
        let viewport = scrollView.contentView.convert(scrollView.contentView.bounds, to: root)
        var result: [CGWindowID: CGRect] = [:]
        for (cell, frame) in zip(orderedCells, layoutFrames) {
            let visible = document.convert(frame, to: root).intersection(viewport)
            if !visible.isNull, !visible.isEmpty { result[cell.member.id] = visible }
        }
        guard result != lastPublished else { return }
        lastPublished = result
        DispatchQueue.main.async { [weak self] in self?.onFramesChanged?(result) }
    }
}

@MainActor
private final class TabStripDocumentView: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class NativeTabCell: NSView {
    private(set) var member: ManagedWindow
    weak var strip: NativeTabStripView?
    private let hosting: FrameHostingView<VentanicaTabView>
    private var selected: Bool
    private var tint: NSColor?
    private var renderedGroupID: UUID
    var isLifted = false { didSet { needsDisplay = true } }
    var preferredWidth: CGFloat {
        let text = member.tabName as NSString
        return min(280, max(88, text.size(withAttributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold)]).width + (strip?.group.style == .pills ? 66 : 82)))
    }
    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func shouldDelayWindowOrdering(for event: NSEvent) -> Bool { true }

    init(member: ManagedWindow, selected: Bool, tint: NSColor?, strip: NativeTabStripView, store: WorkspaceStore) {
        self.member = member
        self.selected = selected
        self.tint = tint
        renderedGroupID = strip.group.id
        self.strip = strip
        hosting = FrameHostingView(rootView: VentanicaTabView(member: member, selected: selected,
                                                             tint: tint, group: strip.group, store: store))
        super.init(frame: .zero)
        wantsLayer = true
        hosting.sizingOptions = []
        hosting.wantsLayer = true
        hosting.safeAreaRegions = []
        hosting.autoresizingMask = [.width, .height]
        addSubview(hosting)
    }

    required init?(coder: NSCoder) { fatalError("Use init(member:selected:tint:strip:store:)") }

    func configure(member: ManagedWindow, selected: Bool, tint: NSColor?) {
        guard let strip, let store = strip.store else { return }
        let changed = self.member.title != member.title || self.member.customName != member.customName
            || self.selected != selected || self.tint != tint || renderedGroupID != strip.group.id
        self.member = member
        self.selected = selected
        self.tint = tint
        renderedGroupID = strip.group.id
        guard changed else { return }
        hosting.rootView = VentanicaTabView(member: member, selected: selected, tint: tint, group: strip.group, store: store)
    }

    override func layout() { super.layout(); hosting.frame = bounds }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        let inside = strip?.group.style == .pills
            ? Capsule().path(in: bounds).contains(local)
            : BrowserTabShape().path(in: bounds).contains(local)
        guard inside else { return nil }
        // Keep the native close button and SwiftUI context menu interactive.
        if NSApp.currentEvent?.type == .rightMouseDown || local.x > bounds.maxX - 40 {
            return super.hitTest(point)
        }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        NSApp.preventWindowOrdering()
        guard let strip, let store = strip.store, let window else { return }
        let origin = window.convertPoint(toScreen: event.locationInWindow)
        // Do not select or lift the tab until the gesture is known. A regular
        // click still selects it; a drag never creates a pasteboard preview.
        while let next = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown],
                                        until: .distantFuture, inMode: .eventTracking, dequeue: true) {
            if next.type == .leftMouseUp { store.selectTab(member, in: strip.group); return }
            if next.type == .keyDown, next.keyCode == 53 { return }
            let point = NSEvent.mouseLocation
            if next.type == .leftMouseDragged, hypot(point.x - origin.x, point.y - origin.y) >= 4 {
                store.tabDragging.track(self, from: strip, mouseDown: origin)
                return
            }
        }
    }
}

nonisolated private final class TabStripBoundsObservation {
    let token: NSObjectProtocol
    init(_ token: NSObjectProtocol) { self.token = token }
    deinit { NotificationCenter.default.removeObserver(token) }
}
