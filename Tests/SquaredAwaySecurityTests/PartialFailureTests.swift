import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Things going wrong in the MIDDLE of a long run: permission denied on item 500 of 1,000, a source that vanished
// after the preview, a source that was replaced after the preview. The run must carry on, report each problem on
// its own entry, change nothing it did not report, and undo must put back exactly what was moved.

@Suite("Durability: partial failures mid-run", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct PartialFailureTests {

    @Test(.timeLimit(.minutes(10)))
    func deniedVanishedAndReplacedItemsDoNotStopOrCorruptTheRun() async throws {
        let f = try SecFixture("partial"); let e = try await f.live()
        let count = 1_000
        try f.dir("moved")
        let locked = try f.dir("locked")
        func source(_ i: Int) -> URL { f.root.appendingPathComponent("p\(i).txt") }
        func target(_ i: Int) -> URL { f.root.appendingPathComponent(i == 500 ? "locked/p\(i).txt" : "moved/p\(i).txt") }
        var ops: [PlanItem.Op] = []
        for i in 0..<count {
            try f.file("p\(i).txt", "p\(i)")
            ops.append(f.move(source(i), target(i)))
        }
        let preview = try await e.planner.plan(manual: ops, roots: [f.root])
        #expect(preview.items.count == count)

        // After the preview, before apply:
        #expect(chmod(locked.path, 0o555) == 0)                               // item 500: destination folder refuses writes
        f.cleanup.append { chmod(locked.path, 0o755) }
        #expect(unlink(source(700).path) == 0)                                // item 700: our own fixture file vanishes
        let replacement = try f.file(".replacement", "a different file")       // item 800: atomic save, new inode
        #expect(rename(replacement.path, source(800).path) == 0)

        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.count == count, "the run reports \(run.entries.count) entries for \(count) items")
        #expect(run.completion == .completed, "three bad items ended the whole run as \(run.completion)")

        func entry(_ i: Int) -> OperationEntry? { run.entries.first { URL(fileURLWithPath: $0.fromPath).lastPathComponent == "p\(i).txt" } }
        for i in [500, 700, 800] {
            let e = entry(i)
            #expect(e != nil && e?.outcome != .done, "item \(i) is reported as \(e.map { "\($0.outcome)" } ?? "missing")")
            #expect(e?.message?.isEmpty == false, "item \(i) has no explanation")
        }
        #expect(f.content(source(500)) == "p500", "item 500 left its place although its destination was not writable")
        #expect(!f.exists(target(500)))
        #expect(!f.exists(target(700)))
        #expect(f.content(source(800)) == "a different file", "the replaced file was moved although nobody previewed it")
        #expect(!f.exists(target(800)))

        var wrong: [Int] = []
        for i in 0..<count where ![500, 700, 800].contains(i) {
            if f.exists(source(i)) || f.content(target(i)) != "p\(i)" || entry(i)?.outcome != .done { wrong.append(i) }
        }
        #expect(wrong.isEmpty, "items that should have moved cleanly did not: \(wrong.prefix(10))")

        chmod(locked.path, 0o755)
        let report = try await e.undoer.undo(run)
        #expect(report.restored == count - 3, "undo restored \(report.restored) of \(count - 3)")
        var notBack: [Int] = []
        for i in 0..<count where ![700, 800].contains(i) { if f.content(source(i)) != "p\(i)" { notBack.append(i) } }
        #expect(notBack.isEmpty, "not restored: \(notBack.prefix(10))")
        #expect(f.content(source(800)) == "a different file")
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.appendingPathComponent("moved").path).isEmpty)
    }
}
