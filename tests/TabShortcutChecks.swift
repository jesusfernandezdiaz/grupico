import AppKit

@main
enum TabShortcutChecks {
    @MainActor static func main() {
        for row in [[18, 19, 20, 21, 23, 22, 26, 28, 25], [83, 84, 85, 86, 87, 88, 89, 91, 92]] {
            for (index, key) in row.enumerated() {
                precondition(TabShortcutMonitor.index(key: key, flags: .maskCommand) == index)
                precondition(TabShortcutMonitor.index(key: key, flags: [.maskCommand, .maskAlphaShift]) == index)
                precondition(TabShortcutMonitor.index(key: key, flags: []) == nil)
                for extra: CGEventFlags in [.maskShift, .maskAlternate, .maskControl, .maskSecondaryFn] {
                    precondition(TabShortcutMonitor.index(key: key, flags: [.maskCommand, extra]) == nil)
                }
            }
        }
        precondition(TabShortcutMonitor.index(key: 29, flags: .maskCommand) == nil)
        precondition(TabShortcutMonitor.index(key: 0, flags: .maskCommand) == nil)
        print("Shortcut checks passed: Command 1–9, keypad and modifiers.")
    }
}
