import CoreGraphics
import Foundation
import Darwin

// Optional, read-only SkyLight boundary. No private mutation of foreign windows.
nonisolated struct WindowServerBackend: @unchecked Sendable {
    typealias Callback = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?) -> Void

    let start: @Sendable (Callback, UnsafeMutableRawPointer) -> Bool
    let stop: @Sendable (Callback, UnsafeMutableRawPointer) -> Void
    let watch: @Sendable ([CGWindowID]) -> Bool
    let ownerPID: @Sendable (CGWindowID) -> pid_t?
    let bounds: @Sendable (CGWindowID) -> CGRect?

    static func load() -> Self? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL) else { return nil }
        // Keep the framework loaded for the lifetime of its function pointers.
        func symbol<T>(_ name: String, _ type: T.Type) -> T? {
            dlsym(handle, name).map { unsafeBitCast($0, to: type) }
        }
        typealias Connection = @convention(c) () -> Int32
        typealias Notify = @convention(c) (Callback, UInt32, UnsafeMutableRawPointer?) -> Int32
        typealias Watch = @convention(c) (Int32, UnsafeMutablePointer<CGWindowID>?, Int32) -> Int32
        typealias Owner = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Int32>) -> Int32
        typealias PID = @convention(c) (Int32, UnsafeMutablePointer<pid_t>) -> Int32
        typealias Bounds = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<CGRect>) -> Int32
        typealias Ordered = @convention(c) (Int32, CGWindowID, UnsafeMutablePointer<Bool>) -> Int32
        guard let connection = symbol("SLSMainConnectionID", Connection.self),
              let register = symbol("SLSRegisterNotifyProc", Notify.self),
              let remove = symbol("SLSRemoveNotifyProc", Notify.self),
              let request = symbol("SLSRequestNotificationsForWindows", Watch.self),
              let owner = symbol("SLSGetWindowOwner", Owner.self),
              let pid = symbol("SLSConnectionGetPID", PID.self),
              let bounds = symbol("SLSGetWindowBounds", Bounds.self),
              let ordered = symbol("SLSWindowIsOrderedIn", Ordered.self) else { return nil }
        let cid = connection()
        guard cid != 0 else { return nil }
        return Self(start: { callback, context in
            guard register(callback, 806, context) == 0 else { return false }
            guard register(callback, 807, context) == 0 else {
                _ = remove(callback, 806, context)
                return false
            }
            return true
        }, stop: { callback, context in
            _ = remove(callback, 806, context)
            _ = remove(callback, 807, context)
        }, watch: { ids in
            guard ids.count <= Int32.max else { return false }
            var ids = ids
            return ids.withUnsafeMutableBufferPointer { request(cid, $0.baseAddress, Int32($0.count)) == 0 }
        }, ownerPID: { id in
            var ownerConnection: Int32 = 0
            var ownerPID: pid_t = 0
            guard owner(cid, id, &ownerConnection) == 0, pid(ownerConnection, &ownerPID) == 0 else { return nil }
            return ownerPID
        }, bounds: { id in
            var shown = false
            var frame = CGRect.zero
            guard ordered(cid, id, &shown) == 0, shown,
                  bounds(cid, id, &frame) == 0 else { return nil }
            return frame
        })
    }
}

// Callback delivery is bounded to one queued main-thread block per burst.
// The callback may run outside the main thread and must not touch AppKit.
nonisolated private final class WindowServerInbox: @unchecked Sendable {
    private let lock = NSLock()
    private var tracked = Set<CGWindowID>()
    private var pending = Set<CGWindowID>()
    private var scheduled = false
    private let deliver: @MainActor @Sendable (Set<CGWindowID>) -> Void

    init(deliver: @escaping @MainActor @Sendable (Set<CGWindowID>) -> Void) { self.deliver = deliver }

    func setTracked(_ ids: Set<CGWindowID>) {
        lock.lock()
        tracked = ids
        pending.formIntersection(ids)
        lock.unlock()
    }

    func receive(_ id: CGWindowID) {
        lock.lock()
        guard tracked.contains(id) else { lock.unlock(); return }
        pending.insert(id)
        let schedule = !scheduled
        scheduled = true
        lock.unlock()
        if schedule {
            // A main-queue block can be held behind a nested AppKit tracking
            // loop. Common-mode run-loop blocks keep delivering during a drag.
            CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { [weak self] in
                guard let self else { return }
                let ids = self.takePending()
                if !ids.isEmpty { MainActor.assumeIsolated { self.deliver(ids) } }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }

    private func takePending() -> Set<CGWindowID> {
        lock.lock()
        defer { lock.unlock() }
        let ids = pending
        pending.removeAll(keepingCapacity: true)
        scheduled = false
        return ids
    }
}

// C contexts are monotonically increasing IDs, never pointers to Swift objects.
// Late/in-flight callbacks after unregistration cannot dereference freed memory.
nonisolated private final class WindowServerCallbackRouter: @unchecked Sendable {
    static let shared = WindowServerCallbackRouter()
    private let lock = NSLock()
    private var nextID: UInt = 1
    private var inboxes: [UInt: WindowServerInbox] = [:]

    func add(_ inbox: WindowServerInbox) -> UnsafeMutableRawPointer {
        lock.lock()
        defer { lock.unlock() }
        let id = nextID
        nextID += 1
        inboxes[id] = inbox
        return UnsafeMutableRawPointer(bitPattern: id)!
    }

    func remove(_ context: UnsafeMutableRawPointer) {
        lock.lock()
        inboxes.removeValue(forKey: UInt(bitPattern: context))
        lock.unlock()
    }

    func receive(_ id: CGWindowID, context: UnsafeMutableRawPointer) {
        lock.lock()
        let inbox = inboxes[UInt(bitPattern: context)]
        lock.unlock()
        inbox?.receive(id)
    }

    static let callback: WindowServerBackend.Callback = { event, data, length, context in
        guard event == 806 || event == 807,
              length >= MemoryLayout<CGWindowID>.size, let data, let context else { return }
        let id = data.loadUnaligned(as: CGWindowID.self)
        shared.receive(id, context: context)
    }
}

nonisolated private final class WindowServerSession {
    private let backend: WindowServerBackend
    private let context: UnsafeMutableRawPointer
    private var registered = false

    init?(backend: WindowServerBackend, inbox: WindowServerInbox) {
        self.backend = backend
        context = WindowServerCallbackRouter.shared.add(inbox)
        guard backend.start(WindowServerCallbackRouter.callback, context) else {
            WindowServerCallbackRouter.shared.remove(context)
            return nil
        }
        registered = true
    }

    deinit {
        WindowServerCallbackRouter.shared.remove(context)
        if registered { backend.stop(WindowServerCallbackRouter.callback, context) }
    }
}

@MainActor
final class WindowServerMonitor {
    static let shared = WindowServerMonitor(backend: .load())

    struct Window: Equatable {
        let id: CGWindowID
        let pid: pid_t
    }

    nonisolated final class Subscription: @unchecked Sendable {
        private let id: UUID
        private let monitor: WindowServerMonitor

        @MainActor fileprivate init(id: UUID, monitor: WindowServerMonitor) {
            self.id = id
            self.monitor = monitor
        }

        @MainActor func setWindow(_ window: Window?) { monitor.setWindow(window, for: id) }
        @MainActor func stop() { monitor.remove(id) }
        @MainActor var isActive: Bool { monitor.session != nil && monitor.subscriptions[id]?.window != nil }

        deinit {
            Task { @MainActor [monitor, id] in monitor.remove(id) }
        }
    }

    private struct Observer {
        var window: Window?
        let changed: @MainActor (CGWindowID) -> Void
    }

    private let backend: WindowServerBackend?
    private var subscriptions: [UUID: Observer] = [:]
    private var windows: [CGWindowID: pid_t] = [:]
    private var validatedOwners: [CGWindowID: pid_t] = [:]
    private var session: WindowServerSession?
    private lazy var inbox = WindowServerInbox { [weak self] ids in self?.deliver(ids) }

    init(backend: WindowServerBackend?) { self.backend = backend }

    func observe(_ window: Window?, changed: @escaping @MainActor (CGWindowID) -> Void) -> Subscription {
        let id = UUID()
        subscriptions[id] = Observer(window: window, changed: changed)
        updateWindows()
        return Subscription(id: id, monitor: self)
    }

    private func setWindow(_ window: Window?, for id: UUID) {
        guard subscriptions[id] != nil else { return }
        subscriptions[id]?.window = window
        updateWindows()
    }

    private func remove(_ id: UUID) {
        guard subscriptions.removeValue(forKey: id) != nil else { return }
        updateWindows()
    }

    private func updateWindows() {
        var next: [CGWindowID: pid_t] = [:]
        for observer in subscriptions.values {
            if let window = observer.window { next[window.id] = window.pid }
        }
        guard next != windows else { return }
        windows = next
        validatedOwners = validatedOwners.filter { next[$0.key] == $0.value }
        inbox.setTracked(Set(next.keys))
        guard !next.isEmpty, let backend else {
            if session != nil { _ = backend?.watch([]) }
            session = nil
            return
        }
        if session == nil { session = WindowServerSession(backend: backend, inbox: inbox) }
        guard session != nil, backend.watch(next.keys.sorted()) else {
            inbox.setTracked([])
            session = nil
            return
        }
    }

    private func deliver(_ ids: Set<CGWindowID>) {
        // Snapshot handlers: a callback may select/remove a group while handling an event.
        for key in Array(subscriptions.keys) {
            guard let observer = subscriptions[key] else { continue }
            if let id = observer.window?.id, ids.contains(id) { observer.changed(id) }
        }
    }

    // Returns WindowServer coordinates (top-left origin), like the public query.
    // Invalid/off-screen/foreign-owner results fall back to the public path.
    func frame(of window: Window) -> CGRect? {
        guard windows[window.id] == window.pid, let backend else { return nil }
        if validatedOwners[window.id] != window.pid {
            guard backend.ownerPID(window.id) == window.pid else { return nil }
            validatedOwners[window.id] = window.pid
        }
        guard let frame = backend.bounds(window.id),
              frame.origin.x.isFinite, frame.origin.y.isFinite,
              frame.width.isFinite, frame.height.isFinite,
              frame.width > 0, frame.height > 0 else { return nil }
        return frame
    }
}
