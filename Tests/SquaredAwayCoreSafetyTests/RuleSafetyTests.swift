import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct RuleSafetyTests {
    @Test func planningIsDeterministicAndLeavesEntireFixtureUnchanged() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("alpha.txt", "A"); _ = try f.file("nested/beta.txt", "B")
        _ = try f.folder("empty")
        try f.fm.createSymbolicLink(atPath: f.root.appendingPathComponent("link").path, withDestinationPath: "alpha.txt")
        let rules = RuleSet(name: "Pure", rules: [Rule(name: "Move", conditions: [.extensionIn(["txt"])], action: .move(toFolder: "new-folder"))])
        let before = try f.snapshot()
        let first = try await e.planner.plan(ruleSet: rules, roots: [f.root])
        let second = try await e.planner.plan(ruleSet: rules, roots: [f.root])
        #expect(first.items.count >= 1)
        #expect(equivalentPlans(first, second))
        #expect(try f.snapshot() == before)
    }

    @Test func firstMatchWinsAndDisabledRulesAreSkipped() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("Report.TXT", "payload")
        let disabled = Rule(name: "Disabled", isEnabled: false, conditions: [.isKind(.file)], action: .moveToTrash)
        let first = Rule(name: "First", conditions: [.extensionIn(["txt"])], action: .rename(template: "first.txt"))
        let second = Rule(name: "Second", conditions: [.isKind(.file)], action: .rename(template: "second.txt"))
        let preview = try await e.planner.plan(ruleSet: RuleSet(name: "Order", rules: [disabled, first, second]), roots: [f.root])
        #expect(preview.items.count == 1)
        #expect(preview.items.first?.ruleID == first.id)
    }

    @Test(arguments: [MatchMode.any, .all])
    func anyVersusAll(mode: MatchMode) async throws {
        let f = try SafetyFixture(); let e = try await f.live(); _ = try f.file("match.txt")
        let rule = Rule(name: "Mixed", matchMode: mode, conditions: [.extensionIn(["txt"]), .nameContains("absent")], action: .rename(template: "result"))
        let preview = try await e.planner.plan(ruleSet: RuleSet(name: "Modes", rules: [rule]), roots: [f.root])
        #expect(preview.items.count == (mode == .any ? 1 : 0))
    }

    @Test func globIsCaseInsensitiveAndRegexInvalidInputIsContained() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); _ = try f.file("RePoRt.TXT")
        let glob = try await f.plan(e, .rename(template: "result"), conditions: [.nameGlob("report.*")])
        #expect(glob.items.count == 1)
        let regex = try await f.plan(e, .rename(template: "result"), conditions: [.nameRegex("^RePoRt\\.TXT$")])
        #expect(regex.items.count == 1)
        do {
            let invalid = try await f.plan(e, .rename(template: "result"), conditions: [.nameRegex("[")])
            #expect(invalid.items.allSatisfy { $0.isBlocked })
        } catch { /* invalid pattern rejected */ }
    }

    @Test(arguments: [Int64(9), 10, 11])
    func sizeBoundariesAreInclusive(size: Int64) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("sized", String(repeating: "x", count: Int(size)))
        let lower = try await f.plan(e, .rename(template: "result"), conditions: [.sizeAtLeast(10)])
        let upper = try await f.plan(e, .rename(template: "result"), conditions: [.sizeAtMost(10)])
        #expect(lower.items.count == (size >= 10 ? 1 : 0))
        #expect(upper.items.count == (size <= 10 ? 1 : 0))
    }

    @Test func ageConditionsRespectBothSidesOfBoundary() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let recent = try f.file("recent"); let old = try f.file("old")
        let now = Date()
        try f.fm.setAttributes([.modificationDate: now.addingTimeInterval(-86400 + 120)], ofItemAtPath: recent.path)
        try f.fm.setAttributes([.modificationDate: now.addingTimeInterval(-86400 - 120)], ofItemAtPath: old.path)
        let older = try await f.plan(e, .rename(template: "{name}-old"), conditions: [.olderThan(days: 1)])
        let newer = try await f.plan(e, .rename(template: "{name}-new"), conditions: [.newerThan(days: 1)])
        #expect(older.items.map { operationSource($0.op).lastPathComponent } == ["old"])
        #expect(newer.items.map { operationSource($0.op).lastPathComponent } == ["recent"])
        // Exact wall-clock equality requires an injectable clock; not asserted with a moving Date().
    }

    @Test(arguments: [".hidden", "trailing ", "colon:name", "é.txt", "e\u{0301}.txt", "👩🏽‍💻.txt", String(repeating: "a", count: 240)])
    func unusualNamesSurviveTemplateRenameAndUndo(name: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file(name, "unique bytes")
        let preview = try await f.plan(e, .rename(template: "{name}-ok.{ext}"))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { !$0.isBlocked })
        let run = try await e.applier.apply(preview, progress: { _ in })
        let entry = try #require(run.entries.first { $0.outcome == .done })
        let dest = URL(fileURLWithPath: try #require(entry.toPath))
        #expect(dest.deletingLastPathComponent().resolvingSymlinksInPath().path == f.root.resolvingSymlinksInPath().path)
        #expect(try f.content(dest) == "unique bytes")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1); #expect(try f.content(source) == "unique bytes")
    }

    @Test func overlongNameIsBlockedBeforeApply() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); _ = try f.file("source")
        do {
            let preview = try await f.plan(e, .rename(template: String(repeating: "z", count: 256)))
            #expect(preview.items.count == 1); #expect(preview.items.allSatisfy { $0.isBlocked })
        } catch { /* template validation may reject the whole rule */ }
    }

    @Test func maximumASCIINameRemainsUsable() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file(String(repeating: "a", count: 255), "maximum name")
        let preview = try await f.plan(e, .rename(template: String(repeating: "b", count: 255)))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { !$0.isBlocked })
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        _ = try await e.undoer.undo(run)
        #expect(try f.content(source) == "maximum name")
    }

    @Test func canonicallyEquivalentDestinationNeverOverwritten() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source", "source")
        let target = try f.file("é.txt", "existing")
        let preview = try await f.plan(e, .rename(template: "e\u{0301}.txt"), conditions: [.nameContains("source")])
        _ = try await e.applier.apply(preview, progress: { _ in })
        // On normalization-insensitive volumes both spellings name the same destination.
        if f.exists(f.root.appendingPathComponent("e\u{0301}.txt")) && f.exists(source) {
            #expect(try f.content(target) == "existing")
        } else {
            #expect(try f.content(target) == "existing")
            #expect(try f.content(f.root.appendingPathComponent("e\u{0301}.txt")) == "source")
        }
    }

    @Test func traversalInRelativeMoveIsContained() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source", "original")
        let preview = try await f.plan(e, .move(toFolder: "../outside"))
        #expect(preview.items.count == 1); #expect(preview.items.allSatisfy { $0.isBlocked })
        _ = try await e.applier.apply(preview, progress: { _ in })
        #expect(try f.content(source) == "original")
        #expect(!f.exists(f.outside.appendingPathComponent("source")))
    }

    @Test(arguments: ["{", "null", "[]", String(repeating: "[", count: 512) + String(repeating: "]", count: 512)])
    func malformedOrDeepJSONIsRejected(json: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let input = try f.file("hostile.json", json, under: f.outside)
        let before = try await e.ruleSets.loadAll()
        var rejected = false
        do { _ = try await e.ruleSets.importRuleSet(from: input) } catch { rejected = true }
        #expect(rejected)
        #expect(try await e.ruleSets.loadAll() == before)
    }

    @Test func importedTraversalTemplateCannotEscape() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("source", "unchanged")
        let hostile = RuleSet(name: "Hostile", rules: [Rule(name: "Escape", conditions: [.isKind(.file)], action: .rename(template: "../outside/escaped"))])
        let input = f.outside.appendingPathComponent("rules.json")
        try JSONEncoder().encode(hostile).write(to: input)
        do {
            let imported = try await e.ruleSets.importRuleSet(from: input)
            let preview = try await e.planner.plan(ruleSet: imported, roots: [f.root])
            #expect(preview.items.count == 1); #expect(preview.items.allSatisfy { $0.isBlocked })
        } catch { /* rejecting at import or planning is acceptable */ }
        #expect(!f.exists(f.outside.appendingPathComponent("escaped")))
    }

    @Test func hugeRegexImportIsRejectedOrPlanningIsBounded() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); _ = try f.file("ordinary")
        let hostile = RuleSet(name: "Huge", rules: [Rule(name: "Huge", conditions: [.nameRegex(String(repeating: "a", count: 1_000_000))], action: .moveToTrash)])
        let input = f.outside.appendingPathComponent("huge.json")
        try JSONEncoder().encode(hostile).write(to: input)
        let start = Date()
        do {
            let imported = try await e.ruleSets.importRuleSet(from: input)
            let preview = try await e.planner.plan(ruleSet: imported, roots: [f.root])
            #expect(preview.items.isEmpty || preview.items.allSatisfy { $0.isBlocked })
        } catch { /* bounded validation rejection */ }
        #expect(Date().timeIntervalSince(start) < 5)
    }
}

@Suite struct SafetyContractTests {
    @Test func everyBlockingIssueBlocksManualPlanItems() {
        let url = URL(fileURLWithPath: "/not-accessed")
        let blockers: [PlanItem.Issue] = [.destinationExists(url), .destinationInsideSource, .outsideGrantedRoot,
                                        .protectedPath, .iCloudNotDownloaded, .sourceMissing, .sourceChanged, .invalidPlan]
        for issue in blockers {
            #expect(PlanItem(ruleID: UUID(), ruleName: "test", op: .trash(url: url), issues: [issue]).isBlocked)
        }
        for issue in [PlanItem.Issue.caseOnlyRename, .crossVolume, .noChange] {
            #expect(!PlanItem(ruleID: UUID(), ruleName: "test", op: .trash(url: url), issues: [issue]).isBlocked)
        }
    }
}
