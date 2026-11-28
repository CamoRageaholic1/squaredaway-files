import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// fable-review's F2, F4 and F5 (2026-11-28 10:13, chief 10:25): when the engine refuses the second half
/// of something it has already begun, is the journal still honest about where the user's bytes are, and
/// does its own cleanup leave alone what it did not make?
///
/// The engine's real planner, applier and undoer are wired to a grants provider the test scripts, the way
/// `SquaredAwayEngine.live` wires them to the added folders. "The folder is removed" happens at a point
/// the test can name (the moment a hidden temporary name exists), so no timing is involved.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct RefusalHonestyTests {
    private struct Parts { let log: OperationLog; let planner: RulePlanner; let applier: PlanApplier; let undoer: OperationUndoer }

    private func parts(_ f: SafetyFixture, grants: @escaping @Sendable () async -> [URL]) -> Parts {
        let log = OperationLog(supportDirectory: f.support)
        let registry = PlanRegistry()
        return Parts(log: log, planner: RulePlanner(grantedRoots: grants, registry: registry),
                     applier: PlanApplier(log: log, registry: registry, grantedRoots: grants),
                     undoer: OperationUndoer(log: log, grantedRoots: grants))
    }

    private func hiddenNames(_ folder: URL, _ prefix: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix(prefix) }
    }

    /// Where the journal and the recovery report say this run's one step is, as one searchable string.
    private func record(_ undoer: OperationUndoer, _ runID: UUID) async throws -> (OperationEntry, String) {
        let run = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        let entry = try #require(run.entries.first)
        let report = try? await undoer.recoveryReport(for: run)
        let said = [entry.message ?? "", entry.toPath ?? ""] + (report?.items.map(\.explanation) ?? [])
        return (entry, said.joined(separator: " | "))
    }

    // MARK: F4, a case-only rename refused halfway

    /// Apply: the folder is removed from the added folders once the file sits under its hidden temporary
    /// name. Wherever the file ends up, the journal must say so: a file under a hidden name with a step
    /// recorded as plainly failed is a file nobody will be pointed to.
    @Test func aCaseOnlyRenameRefusedHalfwayInApplyIsRecordedWhereItIs() async throws {
        let f = try SafetyFixture()
        let source = try f.file("draft.txt", "contents")
        let destination = f.root.appendingPathComponent("Draft.txt")
        guard FileIdentity.of(destination.path)?.isSameItem(try #require(FileIdentity.of(source.path))) == true else {
            print("REFUSAL-NOTE F4 apply: this volume tells draft.txt and Draft.txt apart; nothing to test"); return
        }
        let root = f.root
        let p = parts(f, grants: { [self] in hiddenNames(root, ".squaredaway-case-").isEmpty ? [root] : [] })
        let plan = try await p.planner.plan(manual: [.rename(from: source, to: destination)], roots: [root])
        try #require(plan.items.first?.isBlocked == false, "issues: \(String(describing: plan.items.first?.issues))")
        let run = try await p.applier.apply(plan, progress: { _ in })
        let names = try f.fm.contentsOfDirectory(atPath: root.path).sorted()
        let (entry, said) = try await record(p.undoer, run.id)
        print("REFUSAL-NOTE F4 apply: folder holds \(names); step is \(entry.outcome); the record says: \(said)")
        #expect(names.count == 1 && (try? f.content(root.appendingPathComponent(names[0]))) == "contents", "the bytes must exist exactly once: \(names)")
        if let hidden = names.first(where: { $0.hasPrefix(".squaredaway-case-") }) {
            #expect(said.contains(hidden), "the file is under the hidden name \(hidden) and nothing in the record says so")
            #expect(entry.outcome == .needsRecovery, "a step that left the file under a temporary name must stay recoverable, not \(entry.outcome)")
        } else if names == ["Draft.txt"] {
            #expect(entry.outcome == .done)
        } else {
            #expect(entry.outcome != .done, "the file is still draft.txt but the step is recorded as done")
        }
    }

    /// Undo of a case-only rename, refused halfway the same way. Before the fix the temporary name used by
    /// undo was not journaled at all and the step went back to "done" at a place the file had left.
    @Test func aCaseOnlyRenameRefusedHalfwayInUndoIsRecordedWhereItIs() async throws {
        let f = try SafetyFixture()
        let source = try f.file("draft.txt", "contents")
        let destination = f.root.appendingPathComponent("Draft.txt")
        guard FileIdentity.of(destination.path)?.isSameItem(try #require(FileIdentity.of(source.path))) == true else {
            print("REFUSAL-NOTE F4 undo: this volume tells draft.txt and Draft.txt apart; nothing to test"); return
        }
        let root = f.root
        let scripted = Mutex<Bool>(false)
        let p = parts(f, grants: { [self] in !scripted.get() || hiddenNames(root, ".squaredaway-case-").isEmpty ? [root] : [] })
        let plan = try await p.planner.plan(manual: [.rename(from: source, to: destination)], roots: [root])
        let run = try await p.applier.apply(plan, progress: { _ in })
        try #require(run.entries.first?.outcome == .done)
        try #require(try f.fm.contentsOfDirectory(atPath: root.path) == ["Draft.txt"])

        scripted.set(true)
        let report = try await p.undoer.undo(run)
        let names = try f.fm.contentsOfDirectory(atPath: root.path).sorted()
        let (entry, said) = try await record(p.undoer, run.id)
        print("REFUSAL-NOTE F4 undo: restored \(report.restored), skipped \(report.skipped.map { $0.message ?? "" }); folder holds \(names); step is \(entry.outcome); the record says: \(said)")
        #expect(names.count == 1 && (try? f.content(root.appendingPathComponent(names[0]))) == "contents", "the bytes must exist exactly once: \(names)")
        if let hidden = names.first(where: { $0.hasPrefix(".squaredaway-case-") }) {
            let told = said.contains(hidden) || report.skipped.contains { ($0.message ?? "").contains(hidden) }
            #expect(told, "the file is under the hidden name \(hidden) and neither the record nor undo's answer says so")
            #expect(entry.outcome != .done, "the step is recorded as done at a place the file has left")
        } else if names == ["draft.txt"] {
            #expect(report.restored == 1)
        } else {
            #expect(report.restored == 0, "undo reported the step put back while the file is still Draft.txt")
        }
    }

    // MARK: F5, a copy folder the engine could not remove

    /// A cross-volume move whose destination folder is removed once the engine's hidden copy folder exists.
    /// The move stops; the copy folder cannot be removed either (no authority). The step's record must
    /// name the leftover, because nothing else will ever point anyone to it.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyFolderTheEngineCouldNotRemoveIsNamedInTheRecord() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-refusal-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("f5-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let root = f.root
        let revoked = Mutex<Bool>(false)
        let p = parts(f, grants: { [self] in
            if !hiddenNames(destinationRoot, ".squaredaway-partial-").isEmpty { revoked.set(true) }
            return revoked.get() ? [root] : [root, destinationRoot]
        })
        let plan = try await p.planner.plan(manual: [.move(from: source, to: destination)], roots: [root, destinationRoot])
        try #require(plan.items.first?.isBlocked == false, "issues: \(String(describing: plan.items.first?.issues))")
        let run = try await p.applier.apply(plan, progress: { _ in })
        let leftovers = hiddenNames(destinationRoot, ".squaredaway-partial-")
        let (entry, said) = try await record(p.undoer, run.id)
        print("REFUSAL-NOTE F5: step is \(entry.outcome); copy folders left: \(leftovers); the record says: \(said)")
        #expect(entry.outcome != .done)
        #expect(try f.content(source) == "original", "the original must be untouched")
        #expect(!f.fm.fileExists(atPath: destination.path))
        if let leftover = leftovers.first {
            #expect(said.contains(leftover), "a copy folder was left at \(leftover) and nothing in the record names it")
        }
    }
}
