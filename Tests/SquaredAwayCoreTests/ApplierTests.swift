import Foundation
import Testing
@testable import SquaredAwayCore

/// Planner, applier and undoer over one journal, granted exactly the test folder (no bookmarks needed).
struct Rig {
    let d: TempDir
    let support: TempDir
    let log: OperationLog
    let registry = PlanRegistry()
    let planner: RulePlanner
    let applier: PlanApplier
    let undoer: OperationUndoer

    init(_ d: TempDir, support: TempDir? = nil, grants: [URL]? = nil) throws {
        self.d = d
        self.support = try support ?? TempDir("support")
        log = OperationLog(supportDirectory: self.support.url)
        let granted = grants ?? [d.url]
        let g: @Sendable () async -> [URL] = { granted }
        planner = RulePlanner(grantedRoots: g, registry: registry)
        applier = PlanApplier(log: log, registry: registry, grantedRoots: g)
        undoer = OperationUndoer(log: log, grantedRoots: g)
    }

    func manual(_ ops: [PlanItem.Op]) async throws -> Plan { try await planner.plan(manual: ops, roots: [d.url]) }

    func run(_ ops: [PlanItem.Op]) async throws -> OperationRun {
        try await applier.apply(try await manual(ops), progress: { _ in })
    }

    func done(_ run: OperationRun) -> Int { run.entries.filter { $0.outcome == .done }.count }
}

@Suite(.serialized) struct ApplierTests {
    @Test func movesRenamesAndTagsWithIdentityRecorded() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A"); try d.file("b", "B"); try d.file("c", "C")
        let run = try await r.run([
            .rename(from: d.at("a"), to: d.at("a2")),
            .move(from: d.at("b"), to: d.at("New/Deeper/b")),
            .addTag(url: d.at("c"), tag: "SquaredAway"),
        ])
        #expect(run.completion == .completed && r.done(run) == 3)
        #expect(d.read("a2") == "A" && d.read("New/Deeper/b") == "B" && d.tags("c") == ["SquaredAway"])
        let move = try #require(run.entries.first { $0.kind == "move" })
        #expect(move.fromPath == d.p("b") && move.toPath == d.p("New/Deeper/b"))
        #expect(move.resultIdentity?.fileID == FileIdentity.of(d.p("New/Deeper/b"))?.inode)
        #expect(run.entries.first { $0.kind == "addTag" }?.tagWasPresent == false)
        #expect(try await r.log.createdFolders(run: run.id).map(\.path).map { Paths.lastComponent($0) } == ["New", "Deeper"])
    }

    @Test func onlyIssuedUnchangedPlansOnce() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a"); try d.file("b")
        let forged = Plan(roots: [d.url], items: [PlanItem(ruleID: UUID(), ruleName: "x", op: .trash(url: d.at("a")))])
        await #expect(throws: SquaredAwayError.self) { _ = try await r.applier.apply(forged, progress: { _ in }) }

        var edited = try await r.manual([.rename(from: d.at("a"), to: d.at("a2"))])
        edited.items[0].op = .trash(url: d.at("a"))
        await #expect(throws: SquaredAwayError.self) { _ = try await r.applier.apply(edited, progress: { _ in }) }
        #expect(d.exists("a"))

        // Unticking an item is allowed; the rest applies once.
        var two = try await r.manual([.rename(from: d.at("a"), to: d.at("a2")), .rename(from: d.at("b"), to: d.at("b2"))])
        let full = two
        two.items.removeLast()
        let run = try await r.applier.apply(two, progress: { _ in })
        #expect(r.done(run) == 1 && d.exists("a2") && d.exists("b"))
        await #expect(throws: SquaredAwayError.self) { _ = try await r.applier.apply(full, progress: { _ in }) }
        #expect(d.exists("b"))
    }

    @Test func staleDestinationSourceAndParentAreRefused() async throws {
        let d = try TempDir(); defer { d.remove() }
        let outside = try TempDir("outside"); defer { outside.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "A"); try d.file("b", "B"); try d.file("c", "C"); try d.folder("Dest")
        let plan = try await r.manual([
            .rename(from: d.at("a"), to: d.at("taken")),
            .rename(from: d.at("b"), to: d.at("b2")),
            .move(from: d.at("c"), to: d.at("Dest/c")),
        ])
        try d.file("taken", "newcomer")                                  // destination appears
        try FileManager.default.moveItem(atPath: d.p("b"), toPath: d.p("b-moved")); try d.file("b", "replacement")
        try FileManager.default.moveItem(atPath: d.p("Dest"), toPath: d.p("Dest-old"))
        try d.link("Dest", to: outside.path)                             // parent swapped for a link
        let run = try await r.applier.apply(plan, progress: { _ in })
        #expect(r.done(run) == 0 && run.entries.allSatisfy { $0.outcome == .skipped || $0.outcome == .failed })
        #expect(d.read("a") == "A" && d.read("taken") == "newcomer")
        #expect(d.read("b") == "replacement" && d.read("b-moved") == "B")
        #expect(d.read("c") == "C" && !outside.exists("c"))
    }

    @Test func editedFileIsNotTheOneThatWasPreviewed() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a", "small")
        let plan = try await r.manual([.trash(url: d.at("a"))])
        try d.file("a", "much larger content now")   // same inode, new size
        let run = try await r.applier.apply(plan, progress: { _ in })
        #expect(run.entries.first?.outcome == .skipped && d.exists("a"))
    }

    @Test func previewBlockersArePreserved() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("a"); try d.file("b"); try d.folder("F/child")
        let plan = try await r.manual([.move(from: d.at("a"), to: d.at("b")), .move(from: d.at("F"), to: d.at("F/child/F"))])
        try FileManager.default.removeItem(atPath: d.p("b"))   // the blocker is gone, the preview still says no
        let before = d.snapshot()
        let run = try await r.applier.apply(plan, progress: { _ in })
        #expect(run.entries.allSatisfy { $0.outcome == .skipped })
        #expect(d.snapshot() == before)
    }

    @Test func caseOnlyRenameUsesTwoSteps() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("Report.txt", "payload")
        let plan = try await r.manual([.rename(from: d.at("Report.txt"), to: d.at("report.txt"))])
        #expect(plan.items.first?.issues == [.caseOnlyRename])
        let run = try await r.applier.apply(plan, progress: { _ in })
        #expect(r.done(run) == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: d.path) == ["report.txt"])
        #expect(d.read("report.txt") == "payload")
    }

    @Test func oneRunAtATimeAcrossEngines() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        let other = try Rig(d, support: r.support)
        try d.file("a")
        let lease = try MutationLease.acquire(in: r.log.folder)
        let plan = try await other.manual([.trash(url: d.at("a"))])
        await #expect(throws: SquaredAwayError.busy) { _ = try await other.applier.apply(plan, progress: { _ in }) }
        lease.release()
        #expect(d.exists("a"))
    }

    @Test func cancellationReturnsThePartialRun() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        for n in ["a", "b", "c"] { try d.file(n) }
        let plan = try await r.manual(["a", "b", "c"].map { .rename(from: d.at($0), to: d.at($0 + "2")) })
        final class Box: @unchecked Sendable {
            let lock = NSLock(); var task: Task<OperationRun, Error>?
            func cancel() { lock.lock(); let t = task; lock.unlock(); t?.cancel() }
        }
        let box = Box()
        box.lock.lock()
        box.task = Task { try await r.applier.apply(plan) { p in if p.completed == 0 { box.cancel() } } }
        box.lock.unlock()
        let run = try await box.task!.value
        #expect(run.completion == .cancelled)
        #expect(run.entries.map(\.outcome) == [.done, .skipped, .skipped])
        // The tail is settled in the journal together, each with the reason (S17.2).
        #expect(run.entries.dropFirst().allSatisfy { $0.message == "Cancelled before this step." })
        #expect(d.exists("a2") && d.exists("b") && d.exists("c"))
        #expect(try await r.undoer.lastRun()?.id == run.id)
    }

    @Test func unusableSupportDirectoryChangesNothing() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a", "keep")
        let blocker = try TempDir("support"); defer { blocker.remove() }
        try blocker.file("Journal", "a file where the journal folder should be")
        let r = try Rig(d, support: blocker)
        let plan = try await r.manual([.rename(from: d.at("a"), to: d.at("b"))])
        await #expect(throws: SquaredAwayError.self) { _ = try await r.applier.apply(plan, progress: { _ in }) }
        #expect(d.read("a") == "keep" && !d.exists("b"))
    }

    @Test func journalHoldsPathsNotContentsAndIsPrivate() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        let canary = "CANARY-\(UUID().uuidString)"
        try d.file("a", canary)
        _ = try await r.run([.rename(from: d.at("a"), to: d.at("b"))])
        let journal = r.support.p("Journal")
        for name in try FileManager.default.contentsOfDirectory(atPath: journal) {
            let data = try Data(contentsOf: URL(fileURLWithPath: journal + "/" + name))
            #expect(data.range(of: Data(canary.utf8)) == nil, "\(name)")
        }
        let folderMode = try FileManager.default.attributesOfItem(atPath: journal)[.posixPermissions] as? Int
        let dbMode = try FileManager.default.attributesOfItem(atPath: journal + "/operations.sqlite")[.posixPermissions] as? Int
        #expect(folderMode == 0o700 && dbMode == 0o600)
    }

    @Test func interruptedStepsAreSettledFromTheDisk() async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("moved", "M"); try d.file("halfway", "H"); try d.file("untouched", "U")
        let ids = (0..<3).map { _ in UUID() }
        let run = UUID()
        func entry(_ i: Int, _ from: String, _ to: String) -> OperationLog.Entry {
            OperationLog.Entry(id: ids[i], position: i, kind: "rename", fromPath: d.p(from), toPath: d.p(to), state: .pending, crossVolume: false)
        }
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "crash", entries: [
            entry(0, "moved", "moved2"), entry(1, "halfway", "Halfway"), entry(2, "untouched", "untouched2")])
        // Simulate a process that died: step 0 finished on disk, step 1 stopped between its two renames.
        for (i, name) in ["moved", "halfway", "untouched"].enumerated() {
            try await r.log.markStarted(ids[i], original: try #require(FileIdentity.of(d.p(name))),
                                        tempPath: i == 1 ? d.p(".squaredaway-case-x") : nil)
        }
        try FileManager.default.moveItem(atPath: d.p("moved"), toPath: d.p("moved2"))
        try FileManager.default.moveItem(atPath: d.p("halfway"), toPath: d.p(".squaredaway-case-x"))

        let relaunched = try Rig(d, support: r.support)   // the run is not active in any live apply
        let settled = try #require(try await relaunched.undoer.lastRun())
        #expect(settled.id == run && settled.completion == .cancelled)
        #expect(settled.entries.map(\.outcome) == [.done, .done, .skipped])
        let report = try await relaunched.undoer.undo(settled)
        #expect(report.restored == 2)
        #expect(d.read("moved") == "M" && d.read("halfway") == "H" && d.read("untouched") == "U")
        #expect(!d.exists(".squaredaway-case-x"))
    }
}
