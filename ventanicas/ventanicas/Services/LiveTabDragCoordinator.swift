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
              let payload = store.beginTabDrag(for: cell.member, in: source.group) else { return }
        let frame = sourceWindow.convertToScreen(cell.convert(cell.bounds, to: nil))
        let grab = CGPoint(x: mouseDown.x - frame.minX, y: mouseDown.y - frame.minY)
        let originalIndex = source.group.windows.firstIndex { $0.id == cell.member.id } ?? 0
        activeWindowID = cell.member.id
        (sourceWindow as? VentanicaPanel)?.suppressActivationForMouseSequence()
        cancelled = false
        guard source.lift(cell.member.id) === cell else {
            activeWindowID = nil
            store.finishTabDrag()
            return
        }
        source.showGap(at: originalIndex, width: frame.width, animated: false)

        let floating = LiveTabDragPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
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
        cell.frame = CGRect(origin: .zero, size: frame.size)
        cell.isLifted = true
        floating.contentView = cell
        floating.orderFrontRegardless()
        NSCursor.closedHand.push()
        let escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { MainActor.assumeIsolated { self?.cancel() } }
        }

        var destination: NativeTabStripView? = source
        var insertion: TabInsertionPoint = .end
        var released = false
        var lastUpdate = ProcessInfo.processInfo.systemUptime
        func updatePosition() {
            let now = ProcessInfo.processInfo.systemUptime
            let scrollDistance = CGFloat(min(0.05, max(0, now - lastUpdate)) * 480)
            lastUpdate = now
            let point = NSEvent.mouseLocation
            floating.setFrameOrigin(CGPoint(x: point.x - grab.x, y: point.y - grab.y))
            let target = targetStrip(at: point, excluding: CGWindowID(floating.windowNumber), store: store)
            if target !== destination {
                destination?.showGap(at: nil, width: 0)
                destination = target
            }
            if let destination {
                destination.scrollToward(point, distance: scrollDistance)
                let center = CGPoint(x: point.x - grab.x + frame.width / 2, y: point.y)
                let slot = destination.insertionPoint(at: center)
                destination.showGap(at: slot.index, width: frame.width)
                insertion = slot.point
            }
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
        if released, !cancelled, let destination, store.canDropTab(in: destination.group) {
            _ = store.dropTab(payload, into: destination.group.id, at: insertion)
        }
        store.finishTabDrag()
        activeWindowID = nil
        floating.contentView = nil
        cell.removeFromSuperview()
        cell.isLifted = false
        for strip in strips.allObjects { strip.showGap(at: nil, width: 0, animated: false) }
        // The transaction may reject a transfer or close the empty source. Find
        // the actual owner after committing so cancellation and rollback both
        // reinsert this same view into the correct original position.
        if let owner = store.groups.first(where: { $0.windows.contains { $0.id == cell.member.id } }),
           let strip = strips.allObjects.first(where: { $0.group.id == owner.id && $0.window != nil }) {
            strip.adopt(cell)
        }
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
