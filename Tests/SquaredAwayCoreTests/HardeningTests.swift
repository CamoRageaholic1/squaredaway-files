import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.serialized) struct HardeningTests {
    @Test func linksAndPipesAreNeverTagged() async throws {
        let d = try TempDir(); defer { d.remove() }
        let outside = try TempDir("outside"); defer { outside.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try outside.file("target", "T")
        try d.link("link", to: outside.p("target"))
        #expect(mkfifo(d.p("pipe"), 0o600) == 0)
        func refused(_ item: PlanItem) -> Bool {
            item.isBlocked && item.issues.contains { if case .cannotApply = $0 { return true } else { return false } }
        }
        let manual = try await r.manual([.addTag(url: d.at("link"), tag: "X"), .addTag(url: d.at("pipe"), tag: "X")])
        #expect(manual.items.count == 2 && manual.items.allSatisfy(refused))
        let p = try await r.planner.plan(ruleSet: RuleSet(name: "t", rules: [
            Rule(name: "all", matchMode: .any, conditions: [.isKind(.symlink), .isKind(.file)], action: .addTag("X"))]), roots: [d.url])
        #expect(p.items.count == 2 && p.items.allSatisfy(refused))      // shown, blocked, with the reason
        let run = try await r.applier.apply(p, progress: { _ in })
        #expect(run.entries.allSatisfy { $0.outcome == .skipped })
        #expect(outside.tags("target").isEmpty)
    }

    @Test func sourceFolderSwappedForLinkMovesNothingOutside() async throws {
        let d = try TempDir(); defer { d.remove() }
        let outside = try TempDir("outside"); defer { outside.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("sub/a.pdf", "inside"); try d.folder("dest")
        try outside.file("a.pdf", "outside")
        for op in [PlanItem.Op.addTag(url: d.at("sub/a.pdf"), tag: "X"),
                   .rename(from: d.at("sub/a.pdf"), to: d.at("sub/b.pdf")),
                   .move(from: d.at("sub/a.pdf"), to: d.at("dest/a.pdf"))] {
            let plan = try await r.manual([op])
            try FileManager.default.moveItem(atPath: d.p("sub"), toPath: d.p("sub-real"))
            try d.link("sub", to: outside.path)
            let run = try await r.applier.apply(plan, progress: { _ in })
            #expect(run.entries.allSatisfy { $0.outcome != .done })
            #expect(outside.read("a.pdf") == "outside" && outside.tags("a.pdf").isEmpty && !outside.exists("b.pdf"))
            #expect(!d.exists("dest/a.pdf"))
            try FileManager.default.removeItem(atPath: d.p("sub"))   // the test's own link
            try FileManager.default.moveItem(atPath: d.p("sub-real"), toPath: d.p("sub"))
        }
    }

    @Test func folderHandlesReportWhereTheyReallyAre() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("box-real/a", "A")
        try d.link("box", to: d.p("box-real"))
        // A link is resolved before opening (O_NOFOLLOW_ANY then guards the window after), so every grant
        // and protection check runs on the real location, never on the link's spelling.
        let folder = try FileOps.openFolder(d.p("box"))
        #expect(folder.realPath == Paths.canonicalFolder(d.p("box-real")))
        // The kernel side of the guard: a non-canonical spelling with a link in it is refused outright.
        #expect(open(d.p("box"), O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY) == -1 && errno == ELOOP)
    }
}
