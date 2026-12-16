import AppKit
import ApplicationServices

@MainActor
final class WindowCreationMonitor: NSObject {
    private final class Subscription {
        let observer: AXObserver
        let application: AXUIElement
        var pending: [AXUIElement] = []
        var launched = false
        var scheduled = false

        init(_ observer: AXObserver, _ application: AXUIElement) {
            self.observer = observer
            self.application = application
        }
    }

    private var subscriptions: [pid_t: Subscription] = [:]
    private var handler: ((pid_t, [AXUIElement], Bool) -> Bool)?

    func start(_ handler: @escaping (pid_t, [AXUIElement], Bool) -> Bool) {
        guard self.handler == nil else { return }
        self.handler = handler
        let workspace = NSWorkspace.shared
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspace.notificationCenter.addObserver(self, selector: #selector(applicationChanged(_:)),
                                                     name: event, object: nil)
        }
        for app in workspace.runningApplications { subscribe(app, launched: false) }
    }

    func stop() {
        handler = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        for pid in Array(subscriptions.keys) { remove(pid) }
    }

    @objc private func applicationChanged(_ notification: Notification) {
        guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        if notification.name == NSWorkspace.didTerminateApplicationNotification {
            remove(app.processIdentifier)
        } else {
            subscribe(app, launched: true)
        }
    }

    private func remove(_ pid: pid_t) {
        guard let item = subscriptions.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(item.observer), .defaultMode)
        AXObserverRemoveNotification(item.observer, item.application, kAXWindowCreatedNotification as CFString)
    }

    private func subscribe(_ app: NSRunningApplication, launched: Bool, retry: Bool = true) {
        let pid = app.processIdentifier
        guard handler != nil, pid != getpid(), !app.isTerminated, app.activationPolicy == .regular,
              subscriptions[pid] == nil else { return }
        let application = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(application, 0.05)
        var observer: AXObserver?
        guard AXObserverCreate(pid, Self.callback, &observer) == .success, let observer,
              AXObserverAddNotification(observer, application, kAXWindowCreatedNotification as CFString,
                                        Unmanaged.passUnretained(self).toOpaque()) == .success else {
            if retry {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                    self?.subscribe(app, launched: launched, retry: false)
                }
            }
            return
        }
        let item = Subscription(observer, application)
        subscriptions[pid] = item
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        // Restored windows can predate the workspace launch notification.
        if launched {
            item.launched = true
            schedule(pid, item)
        }
    }

    private static let callback: AXObserverCallback = { _, element, _, context in
        guard let context else { return }
        MainActor.assumeIsolated {
            var pid: pid_t = 0
            let monitor = Unmanaged<WindowCreationMonitor>.fromOpaque(context).takeUnretainedValue()
            guard AXUIElementGetPid(element, &pid) == .success, let item = monitor.subscriptions[pid] else { return }
            item.pending.append(element)
            monitor.schedule(pid, item)
        }
    }

    // Batch bursts and allow the new window's AX bounds to settle. Never poll at idle.
    private func schedule(_ pid: pid_t, _ item: Subscription, retry: Bool = false) {
        guard !item.scheduled else { return }
        item.scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + (retry ? 0.45 : 0.15)) { [weak self, weak item] in
            guard let self, let item, self.subscriptions[pid] === item, let handler = self.handler else { return }
            let pending = item.pending
            let launched = item.launched
            item.pending = []
            item.launched = false
            item.scheduled = false
            if !handler(pid, pending, launched), !retry {
                item.pending += pending
                item.launched = launched
                self.schedule(pid, item, retry: true)
            }
        }
    }
}
