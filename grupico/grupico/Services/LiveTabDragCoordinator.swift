import AppKit

@MainActor
final class LiveTabDragCoordinator {
    private weak var store: WorkspaceStore?
    private let strips = NSHashTable<NativeTabStripView>.weakObjects()
    private(set) var activeWindowID: CGWindowID?
    private var cancelled = false

    init(store: WorkspaceStore) { self.store = store }

    func register(_ strip: NativeTabStripView) { strips.add(strip) }
    func cancel() { cancelled = true }

    func track(_ cell: NativeTabCell, from source: NativeTabStripView, mouseDown: CGPoint) {
        guard activeWindowID == nil, let store, let sourceWindow = source.window,
              let groupFrame = store.controller(for: source.group.id)?.groupFrame,
              let payload = store.beginTabDrag(for: cell.member, in: source.group) else { return }
        let frame = sourceWindow.convertToScreen(cell.convert(cell.bounds, to: nil))
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let initialFrame = animate ? frame : TabStripLayout.draggedFrame(frame, translationX: 0, in: groupFrame)
        let preferredWidth = cell.preferredWidth
        let originalIndex = source.group.windows.firstIndex { $0.id == cell.member.id } ?? 0
        activeWindowID = cell.member.id
        (sourceWindow as? VentanicaPanel)?.suppressActivationForMouseSequence()
        cancelled = false
        guard source.lift(cell.member.id) === cell else {
            activeWindowID = nil
            store.finishTabDrag()
            return
        }
        source.showGap(at: originalIndex, width: preferredWidth, animated: false)

        let floating = LiveTabDragPanel(contentRect: initialFrame, styleMask: [.borderless, .nonactivatingPanel],
                                        backing: .buffered, defer: false)
        floating.isReleasedWhenClosed = false
        floating.isOpaque = false
        floating.backgroundColor = .clear
        floating.level = .floating
        floating.hidesOnDeactivate = false
        floating.ignoresMouseEvents = true
        floating.hasShadow = true
        floating.animationBehavior = .none
        floating.collectionBehavior = [.transient, .ignoresCycle, .fullScreenNone]
        // Move the actual hosting view into this temporary window. There is no
        // bitmap, pasteboard drag image, duplicate tab, or second SwiftUI pill.
        cell.frame = CGRect(origin: .zero, size: initialFrame.size)
        cell.isLifted = true
        floating.contentView = cell
        floating.orderFrontRegardless()
        NSCursor.closedHand.push()
        let escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { MainActor.assumeIsolated { self?.cancel() } }
        }

        var order = TabStripLayout.DragOrder(pointerX: source.documentX(at: mouseDown))
        var destination = source
        var insertion: TabInsertionPoint = .end
        var released = false
        let pickupStart = ProcessInfo.processInfo.systemUptime
        var lastUpdate = pickupStart
        func updatePosition() {
            let now = ProcessInfo.processInfo.systemUptime
            let scrollDistance = CGFloat(min(0.05, max(0, now - lastUpdate)) * 480)
            lastUpdate = now
            let point = NSEvent.mouseLocation
            let dx = point.x - mouseDown.x
            let targetFrame = TabStripLayout.draggedFrame(frame, translationX: dx, in: groupFrame)
            let progress = animate ? TabStripLayout.pickupProgress(elapsed: now - pickupStart) : 1
            var dragged = targetFrame
            dragged.origin.x = initialFrame.minX + (targetFrame.minX - initialFrame.minX) * progress
            dragged.size.width = initialFrame.width + (targetFrame.width - initialFrame.width) * progress
            if floating.frame != dragged { floating.setFrame(dragged, display: true) }

            // Leaving the header vertically still reorders the source. Only
            // an explicit hit on another strip changes the drop destination.
            let target = targetStrip(at: point, excluding: CGWindowID(floating.windowNumber), store: store) ?? source
            if target !== destination {
                destination.showGap(at: nil, width: 0)
                destination = target
            }
            destination.scrollToward(point, distance: scrollDistance)
            let slot = destination.insertionPoint(at: point, preview: destination === source ? targetFrame : nil,
                                                  order: &order)
            destination.showGap(at: slot.index, width: preferredWidth)
            insertion = slot.point
        }
        while !cancelled {
            updatePosition()
            if let event = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown],
                                          until: Date(timeIntervalSinceNow: 1.0 / 60),
                                          inMode: .eventTracking, dequeue: true) {
                if event.type == .leftMouseUp { released = true; break }
                if event.type == .keyDown, event.keyCode == 53 { cancelled = true }
            } else if NSEvent.pressedMouseButtons & 1 == 0 {
                released = true
                break
            }
            if source.window == nil { cancelled = true }
        }

        if let escape { NSEvent.removeMonitor(escape) }
        NSCursor.pop()
        if released, !cancelled { updatePosition() }
        let committed = released && !cancelled && store.canDropTab(in: destination.group)
            && store.dropTab(payload, into: destination.group.id, at: insertion)
        store.finishTabDrag()
        let landing = committed ? destination : source
        if !committed {
            if destination !== source { destination.showGap(at: nil, width: 0) }
            source.showGap(at: originalIndex, width: preferredWidth)
        }

        // Keep the actual cell in its panel until it reaches the slot. The
        // strip clips its children, so adopting it earlier would cut off travel.
        if animate, let slot = landing.gapOnScreen, slot != floating.frame {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.30
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.25, 1)
                floating.animator().setFrame(slot, display: true)
            } completionHandler: { [self] in
                MainActor.assumeIsolated { finishLanding(cell, floating: floating) }
            }
        } else {
            finishLanding(cell, floating: floating)
        }
    }

    private func finishLanding(_ cell: NativeTabCell, floating: LiveTabDragPanel) {
        activeWindowID = nil
        floating.contentView = nil
        cell.removeFromSuperview()
        cell.isLifted = false
        // The transaction may reject a transfer or close the empty source. Find
        // the actual owner after committing so cancellation and rollback both
        // reinsert this same view into the correct original position.
        if let owner = store?.groups.first(where: { $0.windows.contains { $0.id == cell.member.id } }),
           let strip = strips.allObjects.first(where: { $0.group.id == owner.id && $0.window != nil }) {
            strip.adopt(cell)
        }
        for strip in strips.allObjects { strip.showGap(at: nil, width: 0, animated: false) }
        floating.close()
    }

    private func targetStrip(at point: CGPoint, excluding id: CGWindowID, store: WorkspaceStore) -> NativeTabStripView? {
        let candidates = strips.allObjects.filter { strip in
            guard let window = strip.window, window.isVisible, !window.isMiniaturized,
                  store.groups.contains(where: { $0.id == strip.group.id }) else { return false }
            return window.frame.contains(point)
        }
        guard !candidates.isEmpty, let hit = store.accessibility.topWindowID(at: point, excluding: id) else { return nil }
        return candidates.first { $0.window?.windowNumber == Int(hit) }
    }
}

@MainActor
private final class LiveTabDragPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
