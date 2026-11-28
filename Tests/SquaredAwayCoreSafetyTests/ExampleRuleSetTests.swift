import Foundation
import Testing
@testable import SquaredAwayCore

/// Grok's starter rule sets in docs/examples/: each must import through the real RuleSetStore,
/// pass RuleValidator, and plan against a small disposable fixture with at least one change and
/// no blocked item. PLAN-ONLY: nothing is applied, so the Trash rule never reaches any Trash.
@Suite(.serialized)
struct ExampleRuleSetTests {
    static let examples = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("docs/examples")

    static let files = ["downloads-by-type.json", "invoices-tagged.json", "large-old-files-flagged.json",
                        "old-installers-to-trash.json", "project-archives.json", "screenshots-by-date.json"]

    @Test func everyExampleFileIsCovered() throws {
        let present = try FileManager.default.contentsOfDirectory(atPath: Self.examples.path)
            .filter { $0.hasSuffix(".json") }.sorted()
        #expect(present == Self.files.sorted(), "docs/examples changed; update this test's list")
    }

    @Test(arguments: files)
    func exampleImportsValidatesAndPlans(_ file: String) async throws {
        let f = try SafetyFixture()
        let old = Date().addingTimeInterval(-2 * 365 * 86_400)
        // One fixture item that each example is meant to act on, all old enough for the age rules.
        // Both screenshot spellings share one date on purpose: {seq} counts per rule, so an example
        // that splits them across two rules gives both "<date>-1" and the second is blocked
        // (safe: never overwritten, but left unsorted). Found 2026-11-28, routed to grok.
        let names = ["report.pdf", "photo.png", "clip.mov", "bundle.zip", "invoice-march.txt",
                     "Screen Shot 2026-01-02 at 10.00.00.png", "Screenshot 2026-01-03 at 11.00.00.png",
                     "setup.dmg"]
        for name in names {
            let url = try f.file(name, "contents")
            try f.fm.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        }
        let large = f.root.appendingPathComponent("disk-backup.bin")
        try Data(count: 100_000_001).write(to: large)
        try f.fm.setAttributes([.modificationDate: old], ofItemAtPath: large.path)
        let before = try f.snapshot(f.root)

        let store = RuleSetStore(supportDirectory: f.support)
        let imported = try await store.importRuleSet(from: Self.examples.appendingPathComponent(file))
        try RuleValidator.validate(imported)
        #expect(!imported.rules.isEmpty)
        #expect(try await store.loadAll().map(\.id).contains(imported.id))

        let engine = try await f.live()
        let preview = try await engine.planner.plan(ruleSet: imported, roots: [f.root])
        #expect(!preview.items.isEmpty, "\(file) planned no change on a fixture made for it")
        #expect(preview.items.allSatisfy { !$0.isBlocked }, "\(file): \(preview.items.map { ($0.op, $0.issues) })")
        #expect(try f.snapshot(f.root) == before, "planning must not change the fixture")
        await engine.roots.stopAccessingAll()
    }
}
