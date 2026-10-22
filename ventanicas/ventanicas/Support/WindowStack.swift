// IDs are stored from the back of the group to its front. Tabs retain their
// visual order; changing selection only changes the real windows' stacking.
struct WindowStack<ID: Hashable> {
    private(set) var backToFront: [ID] = []

    mutating func select(_ selected: ID, among members: [ID], previous: ID?) {
        guard members.contains(selected) else { return }
        let valid = Set(members)
        backToFront.removeAll { !valid.contains($0) }
        for member in members where !backToFront.contains(member) {
            backToFront.append(member)
        }
        if let previous, previous != selected, valid.contains(previous) {
            backToFront.removeAll { $0 == previous }
            backToFront.insert(previous, at: 0)
        }
        backToFront.removeAll { $0 == selected }
        backToFront.append(selected)
    }
}
