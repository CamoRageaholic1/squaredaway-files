import Darwin
import Foundation
import Testing
@testable import ArborCore

// Soak: a 100,000-file tree, repeated plan / apply / undo cycles. File-descriptor count and resident memory
// must stay flat across cycles. Opt-in because it takes minutes: ARBOR_SEC_SOAK=1
// Knobs: ARBOR_SEC_SOAK_FILES (default 100000), ARBOR_SEC_SOAK_CYCLES (default 3).

@Suite("Soak", .enabled(if: SecurityRuntime.engineAvailable && Env.string("ARBOR_SEC_SOAK") == "1"), .serialized)
struct SoakTests {
    @Test(.timeLimit(.minutes(60)))
    func repeatedCyclesStayFlat() async throws {
        let files = Env.int("ARBOR_SEC_SOAK_FILES", 100_000)
        let cycles = Env.int("ARBOR_SEC_SOAK_CYCLES", 3)
        let f = try SecFixture("soak")
        for i in 0..<files { try f.file("tree/\(i / 1_000)/s\(i).txt", "s") }
        try f.dir("moved")
        let e = try await f.live()

        var t = Date()
        let firstLevel = try await e.scanner.children(of: f.root.appendingPathComponent("tree"))
        print("soak: first level (\(firstLevel.count) folders) in \(Date().timeIntervalSince(t))s")

        var fds: [Int] = [], memory: [UInt64] = []
        for cycle in 0..<cycles {
            t = Date()
            let plan = try await e.planner.plan(ruleSet: crashRuleSet, roots: [f.root])
            let planned = Date().timeIntervalSince(t); t = Date()
            let run = try await e.applier.apply(plan, progress: { _ in })
            let applied = Date().timeIntervalSince(t); t = Date()
            let flat = try await e.scanner.children(of: f.root.appendingPathComponent("moved"))
            let listed = Date().timeIntervalSince(t); t = Date()
            let report = try await e.undoer.undo(run)
            let undone = Date().timeIntervalSince(t)
            fds.append(openFileDescriptorCount()); memory.append(residentBytes())
            print("soak cycle \(cycle): plan \(planned)s (\(plan.items.count) items), apply \(applied)s, list \(flat.count) in \(listed)s, " +
                  "undo \(undone)s (restored \(report.restored)), fds \(fds.last!), rss \(memory.last! >> 20) MB")
            #expect(report.restored == files)
            #expect(listed < 5, "listing a 100k-entry folder took \(listed)s")
        }
        if let first = fds.first, let last = fds.last { #expect(last - first <= 4, "file descriptors grew \(first) -> \(last)") }
        if memory.count > 1 { #expect(memory.last! <= memory[1] + (64 << 20), "resident memory grew \(memory[1] >> 20) -> \(memory.last! >> 20) MB") }
        let runs = try await e.undoer.recentRuns(limit: 1_000)
        print("soak: \(runs.count) runs in the log; support directory \(allFiles(in: f.support).reduce(0) { $0 + ((try? Data(contentsOf: $1).count) ?? 0) } >> 20) MB")
    }
}
