import ApplicationServices
import Foundation

// The run loop retains its source, so removing a controller must also remove
// that source even if explicit shutdown was skipped during teardown.
nonisolated private final class AXRunLoopRegistration {
    let source: CFRunLoopSource

    init(observer: AXObserver) {
        source = AXObserverGetRunLoopSource(observer)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    deinit { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
}

// Adapted from Tabbed's AX observer bridges. See THIRD_PARTY_NOTICES.md.
// All callbacks run on the main run loop, including native event tracking.
@MainActor
final class WindowObservation {
    var minimizationChanged: ((CGWindowID, Bool) -> Void)?
    var geometryChanged: ((CGWindowID) -> Void)?
    var focusChanged: ((pid_t) -> Void)?
    var windowsMayHaveClosed: ((pid_t) -> Void)?
    var windowDestroyed: ((CGWindowID) -> Void)?
    var titleChanged: ((CGWindowID) -> Void)?

    private struct Observation {
        let observer: AXObserver
        let application: AXUIElement
        let registration: AXRunLoopRegistration
        var windows: [CGWindowID: AXUIElement] = [:]
    }

    private var observations: [pid_t: Observation] = [:]

    func setWindows(_ windows: [ManagedWindow]) {
        let byPID = Dictionary(grouping: windows, by: \.pid)
        for pid in Array(observations.keys) where byPID[pid] == nil { remove(pid) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        for (pid, members) in byPID {
            if observations[pid] == nil {
                var observer: AXObserver?
                guard AXObserverCreate(pid, Self.callback, &observer) == .success,
                      let observer else { continue }
                let application = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(application, 0.05)
                for name in Self.applicationNotifications {
                    _ = AXObserverAddNotification(observer, application, name as CFString, context)
                }
                observations[pid] = Observation(observer: observer, application: application,
                    registration: AXRunLoopRegistration(observer: observer))
            }
            guard var observation = observations[pid] else { continue }
            let ids = Set(members.map(\.id))
            for id in Array(observation.windows.keys) where !ids.contains(id) {
                if let element = observation.windows.removeValue(forKey: id) {
                    for notification in Self.windowNotifications {
                        _ = AXObserverRemoveNotification(observation.observer, element, notification as CFString)
                    }
                }
            }
            for member in members where observation.windows[member.id] == nil {
                for notification in Self.windowNotifications {
                    _ = AXObserverAddNotification(observation.observer, member.element,
                                                  notification as CFString, context)
                }
                observation.windows[member.id] = member.element
            }
            observations[pid] = observation
        }
    }

    func stop() {
        for pid in Array(observations.keys) { remove(pid) }
    }

    private func remove(_ pid: pid_t) {
        guard let observation = observations.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observation.observer), .commonModes)
        for name in Self.applicationNotifications {
            _ = AXObserverRemoveNotification(observation.observer, observation.application, name as CFString)
        }
        for element in observation.windows.values {
            for notification in Self.windowNotifications {
                _ = AXObserverRemoveNotification(observation.observer, element, notification as CFString)
            }
        }
    }

    private static let applicationNotifications = [kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification]
    private static let windowNotifications = [kAXMovedNotification, kAXResizedNotification, kAXTitleChangedNotification,
                                              kAXUIElementDestroyedNotification, kAXWindowMiniaturizedNotification,
                                              kAXWindowDeminiaturizedNotification]

    private static let callback: AXObserverCallback = { observer, element, notification, context in
        guard let context else { return }
        MainActor.assumeIsolated {
            let service = Unmanaged<WindowObservation>.fromOpaque(context).takeUnretainedValue()
            guard let (pid, observation) = service.observations.first(where: {
                CFEqual($0.value.observer, observer)
            }) else { return }
            if WindowObservation.applicationNotifications.contains(notification as String) {
                service.windowsMayHaveClosed?(pid)
                service.focusChanged?(pid)
            } else if let id = observation.windows.first(where: { CFEqual($0.value, element) })?.key {
                if notification as String == kAXWindowMiniaturizedNotification {
                    service.minimizationChanged?(id, true)
                } else if notification as String == kAXWindowDeminiaturizedNotification {
                    service.minimizationChanged?(id, false)
                } else if notification as String == kAXUIElementDestroyedNotification {
                    service.windowDestroyed?(id)
                } else if notification as String == kAXTitleChangedNotification {
                    service.titleChanged?(id)
                } else {
                    service.geometryChanged?(id)
                }
            } else if notification as String == kAXUIElementDestroyedNotification {
                service.windowsMayHaveClosed?(pid)
            }
        }
    }
}
