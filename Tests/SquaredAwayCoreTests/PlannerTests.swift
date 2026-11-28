import Foundation
import Testing
@testable import SquaredAwayCore

/// A planner whose only grant is the test's folder, plus the registry it issues into.
private func planner(_ d: TempDir, grants: [URL]? = nil) -> (RulePlanner, PlanRegistry) {
    let registry = PlanRegistry()
    let granted = grants ?? [d.url]
    return (RulePlanner(grantedRoots: { granted }, registry: registry), registry)
}

private func rule(_ name: String = "r", _ conditions: [Condition], _ action: RuleAction,
                  mode: MatchMode = .all, enabled: Bool = true) -> Rule {
    Rule(name: name, isEnabled: enabled, matchMode: mode, conditions: conditions, action: action)
}

private func plan(_ d: TempDir, _ rules: [Rule], grants: [URL]? = nil) async throws -> Plan {
    try await planner(d, grants: grants).0.plan(ruleSet: RuleSet(name: "Test", rules: rules), roots: [d.url])
}

private func names(_ p: Plan) -> [String] { p.items.map { $0.op.source.lastPathComponent } }
private func targets(_ p: Plan) -> [String] { p.items.compactMap { $0.op.destination?.lastPathComponent } }

@Suite struct PlannerTests {
    @Test func firstMatchWinsDisabledSkippedEmptyRefused() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("Report.PDF"); try d.file("notes.txt")
        await #expect(throws: SquaredAwayError.self) { _ = try await plan(d, [rule("empty", [], .moveToTrash)]) }
        let p = try await plan(d, [
            rule("off", [.isKind(.file)], .moveToTrash, enabled: false),
            rule("pdf", [.extensionIn(["pdf"])], .addTag("PDF")),
            rule("files", [.isKind(.file)], .addTag("File")),
        ])
        #expect(p.items.map(\.ruleName) == ["files", "pdf"])   // Finder order: notes.txt, Report.PDF
        #expect(names(p) == ["notes.txt", "Report.PDF"])
    }

    @Test func anyAndAll() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a.txt")
        let conds: [Condition] = [.extensionIn(["txt"]), .nameContains("zzz")]
        #expect(try await plan(d, [rule("r", conds, .addTag("t"), mode: .any)]).items.count == 1)
        #expect(try await plan(d, [rule("r", conds, .addTag("t"), mode: .all)]).items.isEmpty)
    }

    @Test func nameConditions() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("archive.tar.gz"); try d.file("Photo 👩🏽‍💻.JPG"); try d.file("x1.log"); try d.folder("Folder.txt")
        func count(_ c: Condition) async throws -> Int { try await plan(d, [rule("r", [c], .addTag("t"))]).items.count }
        #expect(try await count(.extensionIn(["gz"])) == 1)
        #expect(try await count(.extensionIn(["TAR.GZ"])) == 1)
        #expect(try await count(.extensionIn([".jpg"])) == 1)
        #expect(try await count(.extensionIn(["txt"])) == 0)          // folders have no extension
        #expect(try await count(.nameContains("PHOTO")) == 1)
        #expect(try await count(.nameGlob("photo ?.jpg")) == 1)       // ? is one visible character, emoji included
        #expect(try await count(.nameGlob("x[0-9].LOG")) == 1)
        #expect(try await count(.nameGlob("x[!0-9].log")) == 0)
        #expect(try await count(.nameRegex("^x\\d\\.log$")) == 1)
        #expect(try await count(.nameRegex("^X1")) == 0)              // regexes are case-sensitive unless (?i)
    }

    @Test func badAndHostileRegexesAreRefused() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file(String(repeating: "a", count: 60) + "!")
        for pattern in ["[", "^(a+)+$", "(x+x+)+y", String(repeating: "a", count: 5_000)] {
            let start = Date()
            await #expect(throws: SquaredAwayError.self) { _ = try await plan(d, [rule("r", [.nameRegex(pattern)], .moveToTrash)]) }
            #expect(Date().timeIntervalSince(start) < 2)
        }
    }

    @Test func sizeAndAgeBoundaries() async throws {
        let d = try TempDir(); defer { d.remove() }
        let now = Date()
        try d.bytes("nine", count: 9); try d.bytes("ten", count: 10); try d.bytes("eleven", count: 11)
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-days(3) - 60)], ofItemAtPath: d.p("nine"))
        try FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(-days(3) + 60)], ofItemAtPath: d.p("ten"))
        #expect(names(try await plan(d, [rule("r", [.sizeAtLeast(10)], .addTag("t"))])).sorted() == ["eleven", "ten"])
        #expect(names(try await plan(d, [rule("r", [.sizeAtMost(10)], .addTag("t"))])).sorted() == ["nine", "ten"])
        #expect(names(try await plan(d, [rule("r", [.olderThan(days: 3)], .addTag("t"))])) == ["nine"])
        #expect(names(try await plan(d, [rule("r", [.newerThan(days: 3)], .addTag("t"))])).sorted() == ["eleven", "ten"])
        await #expect(throws: SquaredAwayError.self) { _ = try await plan(d, [rule("r", [.sizeAtLeast(-1)], .addTag("t"))]) }
    }

    @Test func tagsMatchCaseInsensitively() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a", tags: ["Work"]); try d.file("b")
        #expect(names(try await plan(d, [rule("r", [.hasTag("work")], .addTag("x"))])) == ["a"])
        // Already tagged: the step would change nothing.
        let p = try await plan(d, [rule("r", [.hasTag("Work")], .addTag("WORK"))])
        #expect(p.items.first?.issues == [.noChange])
    }

    @Test func renameTemplatesAreLiteralWholeNames() async throws {
        let d = try TempDir(); defer { d.remove() }
        let date = Template.calendar.date(from: DateComponents(year: 2024, month: 3, day: 7, hour: 12))!
        try d.file("b.txt", modified: date); try d.file("a.txt", modified: date); try d.file("README", modified: date)
        let p = try await plan(d, [rule("r", [.isKind(.file)], .rename(template: "{year}-{month}-{day} {parent} {seq} {name}.{ext}"))])
        let parent = d.url.lastPathComponent
        #expect(targets(p) == ["2024-03-07 \(parent) 1 a.txt", "2024-03-07 \(parent) 2 b.txt", "2024-03-07 \(parent) 3 README"])
        #expect(targets(try await plan(d, [rule("r", [.nameContains("README")], .rename(template: "{name}-old"))])) == ["README-old"])
        #expect(targets(try await plan(d, [rule("r", [.nameContains("a.txt")], .rename(template: "{name}"))])) == ["a"])
    }

    @Test func renameTemplateValidation() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a.txt")
        for bad in ["", "a/b", "../x", ".", "..", ".hidden-{name}", "{nope}", String(repeating: "z", count: 256)] {
            await #expect(throws: SquaredAwayError.self, "\(bad)") { _ = try await plan(d, [rule("r", [.isKind(.file)], .rename(template: bad))]) }
        }
        // Braces that are not tokens stay text.
        #expect(targets(try await plan(d, [rule("r", [.isKind(.file)], .rename(template: "{ {name} }{2024}.{ext}"))])) == ["{ a }{2024}.txt"])
    }

    @Test func hiddenFilesKeepTheirDotAndStayInPlace() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file(".env"); try d.file(".DS_Store")
        let p = try await plan(d, [rule("r", [.isKind(.file)], .rename(template: "{name}-ok.{ext}"))])
        #expect(targets(p) == [".env-ok"])
    }

    @Test func moveDestinations() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a.pdf")
        let rel = try await plan(d, [rule("r", [.isKind(.file)], .move(toFolder: "Docs/{ext}"))])
        #expect(rel.items.first?.op.destination?.path == d.p("Docs/pdf/a.pdf"))
        #expect(rel.items.first?.isBlocked == false)
        try d.file("B.PDF")
        let lower = try await plan(d, [rule("r", [.isKind(.file)], .move(toFolder: "Docs/{ext}"))])
        #expect(Set(lower.items.compactMap { $0.op.destination?.deletingLastPathComponent().lastPathComponent }) == ["pdf"])
        try FileManager.default.removeItem(atPath: d.p("B.PDF"))
        let abs = try await plan(d, [rule("r", [.isKind(.file)], .move(toFolder: d.p("Elsewhere")))])
        #expect(abs.items.first?.op.destination?.path == d.p("Elsewhere/a.pdf"))
        let same = try await plan(d, [rule("r", [.isKind(.file)], .move(toFolder: d.path))])
        #expect(same.items.first?.issues == [.noChange])
        await #expect(throws: SquaredAwayError.self) { _ = try await plan(d, [rule("r", [.isKind(.file)], .move(toFolder: "{name}"))]) }
    }

    @Test func traversalAndProtectedDestinationsAreBlocked() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.folder("root"); try d.file("root/a")
        let root = d.at("root")
        func issues(_ folder: String) async throws -> [PlanItem.Issue] {
            try await planner(d, grants: [root]).0.plan(ruleSet: RuleSet(name: "t", rules: [rule("r", [.isKind(.file)], .move(toFolder: folder))]), roots: [root])
                .items.first?.issues ?? []
        }
        #expect(try await issues("../outside").contains(.outsideGrantedRoot))
        #expect(try await issues("../../../../../../../../../../System").contains(.protectedPath))
        for p in ["/", "/System", "/Library", "/Applications", "/usr", "/bin", "/private", Paths.realHome, Paths.realHome + "/Library", "~"] {
            #expect(try await issues(p).contains(.protectedPath), "\(p)")
        }
        // Nothing was granted at all: everything is outside.
        let none = try await planner(d, grants: []).0.plan(ruleSet: RuleSet(name: "t", rules: [rule("r", [.isKind(.file)], .addTag("x"))]), roots: [root])
        #expect(none.items.first?.issues.contains(.outsideGrantedRoot) == true)
    }

    @Test func collisionsBetweenItems() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a"); try d.file("b"); try d.file("taken"); try d.file("Report.txt")
        let p = try await plan(d, [
            rule("one", [.nameGlob("[ab]")], .rename(template: "same")),
            rule("two", [.nameContains("Report")], .rename(template: "report.txt")),
            rule("three", [.nameContains("taken")], .rename(template: "a")),
        ])
        let byName = Dictionary(uniqueKeysWithValues: p.items.map { ($0.op.source.lastPathComponent, $0) })
        #expect(byName["a"]?.isBlocked == false)
        #expect(byName["b"]?.issues.contains(.destinationExists(d.at("same"))) == true)
        #expect(byName["Report.txt"]?.issues == [.caseOnlyRename])
        #expect(byName["taken"]?.isBlocked == true)          // "a" exists now
    }

    @Test func folderMovesCannotLandInsideMovingFolders() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.folder("Box"); try d.file("x.txt")
        let p = try await plan(d, [
            rule("box", [.isKind(.folder)], .move(toFolder: "Box/Inner")),
            rule("files", [.isKind(.file)], .move(toFolder: "Box")),
        ])
        let byName = Dictionary(uniqueKeysWithValues: p.items.map { ($0.op.source.lastPathComponent, $0) })
        #expect(byName["Box"]?.issues.contains(.destinationInsideSource) == true)
        #expect(byName["x.txt"]?.isBlocked == false)
    }

    @Test func placeholdersAndPackages() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file(".Movie.mov.icloud"); try d.bytes("Tool.app/Contents/x", count: 3)
        let p = try await plan(d, [rule("r", [.isKind(.file)], .moveToTrash), rule("p", [.isKind(.package)], .rename(template: "Renamed.app"))])
        let stub = try #require(p.items.first { $0.op.source.lastPathComponent == ".Movie.mov.icloud" })
        #expect(stub.issues.contains(.iCloudNotDownloaded))
        #expect(p.items.contains { $0.op.destination?.lastPathComponent == "Renamed.app" && !$0.isBlocked })
    }

    @Test func planningIsPureDeterministicAndRegistered() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a.txt"); try d.file("Sub/b.txt"); try d.link("link", to: "a.txt")
        let (planner, registry) = planner(d)
        let set = RuleSet(name: "Pure", rules: [rule("r", [.extensionIn(["txt"])], .move(toFolder: "New/{year}"))])
        let before = d.snapshot()
        let one = try await planner.plan(ruleSet: set, roots: [d.url])
        let two = try await planner.plan(ruleSet: set, roots: [d.url])
        #expect(d.snapshot() == before)
        #expect(one.items.map(\.op) == two.items.map(\.op) && one.items.map(\.issues) == two.items.map(\.issues))
        let snapshot = try #require(one.items.first?.expectedSource)
        #expect(snapshot.kind == .file && snapshot.size == 1 && snapshot.fileID == FileIdentity.of(d.p("a.txt"))?.inode)
        #expect(registry.consume(one.id)?.seals.count == one.items.count)
        #expect(registry.consume(one.id) == nil)              // single use
        #expect(registry.consume(UUID()) == nil)              // unknown
    }

    @Test func manualOperationsGetTheSameChecks() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a"); try d.file("b"); try d.folder("F/child")
        let (planner, registry) = planner(d)
        let p = try await planner.plan(manual: [
            .rename(from: d.at("a"), to: d.at("a2")),
            .move(from: d.at("b"), to: d.at("a")),                 // occupied
            .move(from: d.at("F"), to: d.at("F/child/F")),         // into itself
            .trash(url: d.at("missing")),
            .move(from: d.at("a"), to: URL(fileURLWithPath: "/System/a")),
        ], roots: [d.url])
        #expect(p.items.map(\.ruleName) == ["Rename", "Move", "Move", "Move to Trash", "Move"])
        #expect(p.items.allSatisfy { $0.ruleID == RulePlanner.manualRuleID })
        #expect(!p.items[0].isBlocked && p.items[0].expectedSource != nil)
        #expect(p.items[1].issues.contains(.destinationExists(d.at("a"))))
        #expect(p.items[2].issues.contains(.destinationInsideSource))
        #expect(p.items[3].issues == [.sourceMissing] && p.items[3].expectedSource == nil)
        #expect(p.items[4].issues.contains(.protectedPath))
        #expect(registry.consume(p.id) != nil)
        // An impossible name is shown blocked with a reason, never thrown or dropped.
        let long = try await planner.plan(manual: [.rename(from: d.at("a"), to: d.at(String(repeating: "n", count: 300)))], roots: [d.url])
        #expect(long.items.count == 1 && long.items[0].isBlocked)
        #expect(long.items[0].issues.contains { if case .cannotApply = $0 { return true } else { return false } })
    }

    @Test func registryKeepsFingerprintsWithinBoundsAndNeverTheNewest() {
        func plan(_ n: Int, created: Date = Date()) -> Plan {
            Plan(createdAt: created, roots: [], items: (0..<n).map { i in
                PlanItem(ruleID: UUID(), ruleName: "r", op: .trash(url: URL(fileURLWithPath: "/tmp/x\(i)")))
            })
        }
        let registry = PlanRegistry(capacity: 8, maximumItems: 1_000)
        var ids: [UUID] = []
        for _ in 0..<20 { let p = plan(300); ids.append(p.id); registry.register(p, name: "p") }
        #expect(registry.storedItemCount <= 1_000)
        #expect(registry.consume(ids.last!) != nil)          // the newest (the one on screen) is kept
        #expect(registry.consume(ids.first!) == nil)         // abandoned old ones are gone
        let huge = plan(5_000)                                // bigger than the whole budget: still accepted alone
        registry.register(huge, name: "huge")
        #expect(registry.consume(huge.id)?.seals.count == 5_000)

        let expired = plan(10, created: Date().addingTimeInterval(-25 * 3600))
        registry.register(expired, name: "old")
        registry.register(plan(10), name: "new")             // registering sweeps what is past 24 h
        #expect(registry.consume(expired.id) == nil)
    }
}
