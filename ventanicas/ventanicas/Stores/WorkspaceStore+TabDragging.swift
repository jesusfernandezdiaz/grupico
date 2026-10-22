import AppKit

@MainActor
extension WorkspaceStore {
    func beginTabDrag(for member: ManagedWindow, in group: Ventanica) -> TabDragPayload? {
        guard groups.contains(where: { $0.id == group.id }), group.windows.contains(where: { $0.id == member.id }) else { return nil }
        let payload = TabDragPayload(sessionID: UUID(), sourceGroupID: group.id, windowID: member.id)
        draggedTab = payload
        return payload
    }

    func canDropTab(in destination: Ventanica) -> Bool {
        guard let payload = draggedTab,
              groups.contains(where: { $0.id == destination.id }),
              let source = groups.first(where: { $0.id == payload.sourceGroupID }) else { return false }
        return source.windows.contains { $0.id == payload.windowID }
    }

    func finishTabDrag() {
        draggedTab = nil
        // The source panel can receive a mouse-up after a cross-window drop.
        // It must not activate the source group over the destination again.
        lastTabDrop = Date()
    }

    @discardableResult
    func dropTab(_ payload: TabDragPayload, into destinationID: UUID, at point: TabInsertionPoint) -> Bool {
        guard draggedTab == payload else { return false }
        defer { finishTabDrag() }
        guard let source = groups.first(where: { $0.id == payload.sourceGroupID }),
              let destination = groups.first(where: { $0.id == destinationID }),
              let sourceIndex = source.windows.firstIndex(where: { $0.id == payload.windowID }) else { return false }
        let member = source.windows[sourceIndex]

        if source.id == destination.id {
            if point == .before(member.id) { return true }
            var reordered = source.windows
            reordered.remove(at: sourceIndex)
            reordered.insert(member, at: insertionIndex(point, in: reordered))
            source.windows = reordered
            return true
        }

        guard let sourceController = controller(for: source.id),
              let destinationController = controller(for: destination.id),
              accessibility.isTrusted, accessibility.isAlive(member), accessibility.canManage(member) else {
            report("No se ha podido mover la pestaña. Comprueba que la ventana sigue abierta y que Accesibilidad está activada.")
            return false
        }

        sourceController.pauseSynchronization()
        destinationController.pauseSynchronization()
        defer {
            controller(for: source.id)?.resumeSynchronization()
            controller(for: destination.id)?.resumeSynchronization()
        }
        guard let previousFrame = accessibility.frame(member.element) else {
            report("La ventana de \(member.appName) no responde. La pestaña sigue en su ventanica de origen.")
            return false
        }
        let wasMinimized = accessibility.isMinimized(member)
        let previousSelection = destination.selectedID
        destination.windows.insert(member, at: insertionIndex(point, in: destination.windows))

        // The source remains paused and retains ownership until the destination
        // successfully positions and selects the real window. No original-frame
        // restoration is performed during a successful transfer.
        guard destinationController.select(member.id) else {
            destinationController.pauseSynchronization()
            destination.windows.removeAll { $0.id == member.id }
            destination.selectedID = previousSelection
            destinationController.reconcileMembership()
            _ = accessibility.setFrame(previousFrame, member)
            if accessibility.isMinimized(member) != wasMinimized { _ = accessibility.setMinimized(wasMinimized, member) }
            report("No se ha podido colocar la ventana en la ventanica de destino. La pestaña permanece en el origen.")
            return false
        }

        source.windows.removeAll { $0.id == member.id }
        if source.windows.isEmpty {
            closeEmptyGroup(source)
        } else {
            // Pick a remaining tab without bringing the source back to the front.
            sourceController.reconcileMembership()
        }
        return true
    }

    private func insertionIndex(_ point: TabInsertionPoint, in windows: [ManagedWindow]) -> Int {
        switch point {
        case .before(let id): windows.firstIndex { $0.id == id } ?? windows.endIndex
        case .end: windows.endIndex
        }
    }
}
