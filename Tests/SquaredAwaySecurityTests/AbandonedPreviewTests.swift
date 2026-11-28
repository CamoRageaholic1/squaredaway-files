import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// SEC-049: a preview that is never applied must not stay in memory for the life of the app.
//
// As found (engine 78ee40b): the engine kept every preview it issued (operations and source snapshots for every
// file) so that apply accepts only what the engine issued, and a preview left that registry only by being applied,
// or after 4,096 newer previews. The app makes a new preview every time it comes back to the front with a preview
// open, and whenever the user refreshes one or closes one without applying, so abandoned previews piled up: about
// 1.2 KB per file per preview (24 MB for each abandoned preview of 20,000 files). Fixed in ebf62ef.
//
// Measured in a child process: live heap is a whole-process number, and other tests run in the parent.

@Suite("Child entry points (previews)", .enabled(if: Env.isChild))
struct PreviewChildEntryPoints {
    @Test(.enabled(if: Env.child("childAbandonPreviews")))
    func childAbandonPreviews() async throws {
        let f = SecFixture(existingBase: Env.childArg)
        let e = try await f.relaunch()
        // Each preview is made and dropped inside this function, as the app drops a replaced or cancelled one.
        func abandonOne() async throws -> Int { try await e.planner.plan(ruleSet: crashRuleSet, roots: [f.root]).items.count }
        var items = 0
        for _ in 0..<2 { items = try await abandonOne() }          // warm-up: first allocations and caches
        let before = liveHeapBytes()
        let previews = 24
        for _ in 0..<previews { items = try await abandonOne() }
        let after = liveHeapBytes()
        print("PREVIEWS items=\(items) previews=\(previews) beforeKB=\(before >> 10) afterKB=\(after >> 10)")
    }
}

@Suite("SEC-049: abandoned previews", .enabled(if: SecurityRuntime.engineAvailable))
struct AbandonedPreviewTests {
    @Test(.timeLimit(.minutes(5)))
    func previewsThatAreNeverAppliedDoNotPileUp() async throws {
        let files = 2_000
        let f = try SecFixture("previews")
        try f.dir("moved")
        for i in 0..<files { try f.file("p\(i).txt", "p") }
        let e = try await f.live()
        await e.roots.stopAccessingAll()

        let outcome = try Child.run("childAbandonPreviews", arg: f.base.path, timeout: 240)
        #expect(outcome.cleanExit, "the child failed: \(outcome)")
        let line = try #require(outcome.output.split(separator: "\n").first { $0.hasPrefix("PREVIEWS ") }, "no result line from the child: \(outcome)")
        var numbers: [String: Int] = [:]
        for part in line.split(separator: " ").dropFirst() {
            let pair = part.split(separator: "=")
            if pair.count == 2 { numbers[String(pair[0])] = Int(pair[1]) }
        }
        let items = try #require(numbers["items"]), previews = try #require(numbers["previews"])
        let before = try #require(numbers["beforeKB"]), after = try #require(numbers["afterKB"])
        #expect(items == files, "each preview should cover all \(files) files; it covered \(items)")
        let grewKB = after - before
        print("SEC-049: \(previews) abandoned previews of \(items) files: live heap \(before) -> \(after) KB, \(grewKB / max(previews, 1)) KB per preview")

        // Before the fix (engine 78ee40b) one abandoned preview of 2,000 files kept about 2.3 MB, 53 MB for all 24.
        // Since ebf62ef the engine keeps a fingerprint per item (about 100 bytes), drops previews older than 24 hours
        // and caps the total, so 24 of them stay far under this bound.
        if underAddressSanitizer {
            // Not a pass: this build cannot measure it. The plain build (the release gate) judges the bound.
            print("SEC-049: memory NOT judged in this build: AddressSanitizer's allocator does not report live heap (it read \(before) -> \(after) KB)")
        } else {
            #expect(grewKB <= 16 * 1024, "abandoned previews pile up: \(grewKB >> 10) MB held after \(previews) previews of \(items) files nobody applied")
        }
    }
}
