import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Soak: a 100,000-file tree, repeated plan / apply / undo cycles. What a cycle LEAVES BEHIND must stay flat: file
// descriptors, and the memory still allocated once the cycle's own plan, run, listing and report are gone.
// Opt-in because it takes minutes: SQUAREDAWAY_SEC_SOAK=1
// Knobs: SQUAREDAWAY_SEC_SOAK_FILES (default 100000), SQUAREDAWAY_SEC_SOAK_CYCLES (default 3).
//
// How memory is judged (changed 2026-11-28 after the Phase D red; the rule and the 64 MB limit are unchanged:
// the last cycle may not exceed cycle 1 by more than 64 MB):
// - WHEN: after the cycle has returned, so its 100,000-item plan, run, listing and report are released. The old
//   sample was taken while all four were still in scope, so it measured one cycle's working set, not what survives.
// - WHAT: live heap, malloc's own count of bytes allocated and not freed. It is the direct measure of what is still
//   held, and the test first proves it: 64 MB held in small blocks must show up, and must be gone once freed.
// - NOT resident size (the old number) and NOT phys_footprint: both include free memory the allocator keeps and
//   returns on its own schedule, and resident size also falls when pages are compressed. Measured on 24 cycles of
//   5,000 files (engine 503eb85): live heap rose steadily 1.4 -> 3.8 MB, while footprint wandered 19 to 51 MB and
//   resident size 33 to 62 MB with no trend, moving up to 16 MB between neighbouring cycles; at 100,000 files that
//   wander is larger than the limit (384/134/435 MB resident). malloc_zone_pressure_relief returned nothing in any
//   sample, so the allocator's share cannot be squeezed out first. Those numbers, malloc's reserved size and the
//   peak footprint during each cycle are printed as working-set figures for the engine lead, not judged.

@Suite("Soak", .enabled(if: SecurityRuntime.engineAvailable && Env.string("SQUAREDAWAY_SEC_SOAK") == "1"), .serialized)
struct SoakTests {
    @Test(.timeLimit(.minutes(60)))
    func repeatedCyclesStayFlat() async throws {
        let files = Env.int("SQUAREDAWAY_SEC_SOAK_FILES", 100_000)
        let cycles = Env.int("SQUAREDAWAY_SEC_SOAK_CYCLES", 3)
        // The planner works on a root's TOP level only (by design), so the files sit directly in the root:
        // one flat level of 100,000 is also the hardest case for listing, planning and the journal.
        let f = try SecFixture("soak")
        try f.dir("moved")
        for i in 0..<files {
            let fd = open(f.root.appendingPathComponent("s\(i).txt").path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
            guard fd >= 0 else { throw SecError.setup("create s\(i).txt errno \(errno)") }
            _ = "s".withCString { write(fd, $0, 1) }
            close(fd)
        }
        let e = try await f.live()

        do {   // scoped: the 100,001-entry listing is released before the first sample
            let t = Date()
            let firstLevel = try await e.scanner.children(of: f.root)
            print("soak: first level (\(firstLevel.count) entries) in \(Date().timeIntervalSince(t))s")
            #expect(firstLevel.count == files + 1)
        }

        // Prove the instrument before trusting it: 64 MB held in 65,536 small blocks (the shape a per-item leak would
        // have) must show up in the live heap, and must be gone from it once freed.
        do {
            let blocks = 65_536, each = 1_024
            let before = liveHeapBytes(), footprintBefore = footprintBytes()
            var held: [UnsafeMutableRawPointer] = []
            held.reserveCapacity(blocks)
            for _ in 0..<blocks { let p = UnsafeMutableRawPointer.allocate(byteCount: each, alignment: 16); memset(p, 0xA5, each); held.append(p) }
            let holding = liveHeapBytes(), footprintHolding = footprintBytes()
            held.forEach { $0.deallocate() }
            held = []
            let after = liveHeapBytes()
            print("soak: instrument check, 64 MB held in small blocks: live heap \(before >> 20) -> \(holding >> 20) -> \(after >> 20) MB " +
                  "(footprint \(footprintBefore >> 20) -> \(footprintHolding >> 20) MB)")
            #expect(holding >= before + (60 << 20), "live heap did not see a held 64 MB: \(before >> 20) -> \(holding >> 20) MB")
            #expect(after <= before + (8 << 20), "live heap did not fall after the free: \(before >> 20) -> \(after >> 20) MB")
        }

        // One whole cycle in its own function, so everything it creates is released when it returns.
        func oneCycle(_ cycle: Int) async throws -> String {
            var t = Date()
            let plan = try await e.planner.plan(ruleSet: crashRuleSet, roots: [f.root])
            let planned = Date().timeIntervalSince(t); t = Date()
            #expect(plan.items.filter { !$0.isBlocked }.count == files, "cycle \(cycle): planned \(plan.items.count) of \(files)")
            let run = try await e.applier.apply(plan, progress: { _ in })
            let applied = Date().timeIntervalSince(t); t = Date()
            let flat = try await e.scanner.children(of: f.root.appendingPathComponent("moved"))
            let listed = Date().timeIntervalSince(t); t = Date()
            let report = try await e.undoer.undo(run)
            let undone = Date().timeIntervalSince(t)
            #expect(report.restored == files)
            // Listing time is reported, not judged: it is a performance number for the engine lead (4.0 to 6.7 s for
            // 100,000 entries in one folder while other suites were running), and this soak is about flatness.
            // The bound only catches a hang.
            #expect(listed < 60, "listing a 100k-entry folder took \(listed)s")
            return "plan \(planned)s (\(plan.items.count) items), apply \(applied)s, list \(flat.count) in \(listed)s, " +
                   "undo \(undone)s (restored \(report.restored))"
        }

        let peaks = FootprintPeak()
        defer { peaks.stop() }
        var fds: [Int] = [], heap: [UInt64] = []
        for cycle in 0..<cycles {
            _ = peaks.take()                                  // this cycle's peak starts now
            let summary = try await oneCycle(cycle)
            let peak = peaks.take()
            fds.append(openFileDescriptorCount()); heap.append(liveHeapBytes())
            print("soak cycle \(cycle): \(summary), fds \(fds.last!), live heap \(heap.last! >> 10) KB; not judged: " +
                  "malloc reserves \(heapReservedBytes() >> 20) MB, footprint \(footprintBytes() >> 20) MB (peak in cycle \(peak >> 20) MB), " +
                  "rss \(residentBytes() >> 20) MB")
        }
        if let first = fds.first, let last = fds.last { #expect(last - first <= 4, "file descriptors grew \(first) -> \(last)") }
        if heap.count > 1 {
            #expect(heap.last! <= heap[1] + (64 << 20), "live heap grew \(heap[1] >> 20) -> \(heap.last! >> 20) MB")
            // On record every run, because small steady growth stays under the limit: what each later cycle added.
            let perCycle = (Double(heap.last!) - Double(heap[1])) / Double(max(heap.count - 2, 1))
            print("soak: live heap after cycle 1 -> last: \(heap[1] >> 10) -> \(heap.last! >> 10) KB, " +
                  "\(Int(perCycle / 1024)) KB per cycle, \(Int(perCycle / Double(max(files, 1)))) bytes per file per cycle")
        }
        print("soak: malloc zones at the end, MB in use / reserved: \(heapZones())")
        let runs = try await e.undoer.recentRuns(limit: 1_000)
        print("soak: \(runs.count) runs in the log; support directory \(allFiles(in: f.support).reduce(0) { $0 + ((try? Data(contentsOf: $1).count) ?? 0) } >> 20) MB")
    }
}
