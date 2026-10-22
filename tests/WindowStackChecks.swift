@main
enum WindowStackChecks {
    static func main() {
        var stack = WindowStack<Int>()
        stack.select(1, among: [1, 2, 3], previous: nil)
        precondition(stack.backToFront == [2, 3, 1], "The selected tab must be at the front")
        stack.select(3, among: [1, 2, 3], previous: 1)
        precondition(stack.backToFront == [1, 2, 3], "The deactivated tab must be behind all other members")
        stack.select(2, among: [1, 2, 3], previous: 3)
        precondition(stack.backToFront == [3, 1, 2])
        stack.select(2, among: [1, 2, 3], previous: 2)
        precondition(stack.backToFront == [3, 1, 2], "Reselecting must preserve the stack")
        stack.select(4, among: [1, 2, 3, 4], previous: 2)
        precondition(stack.backToFront == [2, 3, 1, 4], "Adding a tab must retain every existing window")
        stack.select(1, among: [1, 3, 4], previous: 4)
        precondition(stack.backToFront == [4, 3, 1], "Detached windows must leave the stack")
        stack.select(99, among: [1, 3, 4], previous: 1)
        precondition(stack.backToFront == [4, 3, 1], "A closed target must not disturb the stack")
        for selected in [3, 4, 1, 4, 3, 1] {
            let previous = stack.backToFront.last
            stack.select(selected, among: [1, 3, 4], previous: previous)
            precondition(stack.backToFront.count == 3 && Set(stack.backToFront) == Set([1, 3, 4]))
            precondition(stack.backToFront.last == selected)
            precondition(stack.backToFront.first == previous)
        }
        print("Stack checks passed: tab switching, deactivation, adding, detaching and repeated selection.")
    }
}
