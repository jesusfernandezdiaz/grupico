enum WindowOrder {
    // The header follows the contiguous frontmost group, before the first
    // unrelated window. A member further back must not drag it below that app.
    static func headerAnchor<ID: Hashable>(in frontToBack: [ID], selected: ID,
                                           members: Set<ID>, header: ID) -> ID? {
        let windows = frontToBack.filter { $0 != header }
        guard windows.first == selected, members.contains(selected) else { return nil }
        return windows.prefix { members.contains($0) }.last
    }

    // Use the actual window-server order: app activation can reorder members
    // independently of our tab history.
    static func bottomMember<ID: Hashable>(in frontToBack: [ID], members: Set<ID>) -> ID? {
        frontToBack.last { members.contains($0) }
    }

    static func isImmediatelyBehind<ID: Equatable>(_ frame: ID, anchor: ID, in frontToBack: [ID]) -> Bool {
        guard let index = frontToBack.firstIndex(of: anchor), index + 1 < frontToBack.count else { return false }
        return frontToBack[index + 1] == frame
    }
}

// A missing window can be a transient result during a Space or session change.
// Count consecutive polls, not elapsed time across sleep or a stalled process.
struct WindowClosureTracker<ID: Hashable> {
    private var misses: [ID: Int] = [:]

    mutating func confirmed(missing: Set<ID>) -> Set<ID> {
        var next: [ID: Int] = [:]
        var closed = Set<ID>()
        for id in missing {
            let count = (misses[id] ?? 0) + 1
            if count >= 4 { closed.insert(id) }
            else { next[id] = count }
        }
        misses = next
        return closed
    }
}
