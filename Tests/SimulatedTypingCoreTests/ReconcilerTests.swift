import SimulatedTypingCore
import Testing

@Suite struct ReconcilerTests {
    @Test func appendsWhenTheTargetExtendsTheText() throws {
        let reconciler = StreamReconciler(committed: "Hello")
        #expect(try reconciler.edit(to: "Hello, world") == TailEdit(deleteCount: 0, insertion: ", world"))
    }

    @Test func backspacesToTheCommonPrefix() throws {
        let reconciler = StreamReconciler(committed: "I scream")
        #expect(try reconciler.edit(to: "Ice cream") == TailEdit(deleteCount: 7, insertion: "ce cream"))
    }

    @Test func countsGraphemeClustersNotCodeUnits() throws {
        let reconciler = StreamReconciler(committed: "ok 👨‍👩‍👧🇹🇷")
        #expect(try reconciler.edit(to: "ok 👨‍👩‍👧!") == TailEdit(deleteCount: 1, insertion: "!"))
    }

    @Test func reportsRevisionsBeyondTheLimit() {
        let reconciler = StreamReconciler(committed: String(repeating: "a", count: 50), maxBackspaces: 10)
        #expect(throws: TypingError.backspaceLimitExceeded(required: 50, limit: 10)) {
            try reconciler.edit(to: "b")
        }
    }

    @Test func randomRevisionsAlwaysConverge() throws {
        var generator = SeededGenerator(seed: 99)
        let alphabet = Array("ab c👍é")
        for _ in 0..<200 {
            var reconciler = StreamReconciler(maxBackspaces: .max)
            var target = ""
            for _ in 0..<12 {
                // Keep a random prefix of the last target and add a random tail.
                let keep = Int.random(in: 0...target.count, using: &generator)
                let tail = (0..<Int.random(in: 0...6, using: &generator)).map { _ in
                    alphabet.randomElement(using: &generator)!
                }
                target = String(target.prefix(keep)) + String(tail)

                let edit = try reconciler.edit(to: target)
                #expect(edit.deleteCount <= reconciler.committed.count)
                // Carry the edit out through the planner, typos included.
                let plan = TypingPlanner(configuration: .init(accuracy: 0.8))
                    .plan(edit: edit, using: &generator)
                #expect(plan.replay(onto: reconciler.text) == target)
                for step in plan.steps { reconciler.apply(step.action) }
                reconciler.commit(insertion: plan.immediateTail)
                #expect(reconciler.text == target)
            }
        }
    }
}
