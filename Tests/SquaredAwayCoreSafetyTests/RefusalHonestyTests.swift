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
// T2: this suite sets an engine test seam (`UserFiles.betweenCaseSteps`), so it is nested in the one
// serialized parent that holds every seam-setting suite (see `ChokePointSeamSuites` in TestSupport.swift).
extension ChokePointSeamSuites {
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

    // MARK: P1, the stranded branch of a case-only rename (through opus's test seam)

    /// Arms the seam between the two renames so that, for THIS fixture only, another file takes the name
    /// at that moment: on a volume that ignores case, one file at `draft.txt` blocks both the second step
    /// (to `Draft.txt`) and the way back. Other tests' renames pass through untouched.
    private func strandNextCaseRename(in root: URL) {
        UserFiles.betweenCaseSteps = { [self] in
            guard !hiddenNames(root, ".squaredaway-case-").isEmpty else { return }
            try? Data("occupant".utf8).write(to: root.appendingPathComponent("draft.txt"))
        }
    }

    /// What P1 asks for, checked end to end: the stranded file is listed in ONE place, Check Again settles
    /// it, and once the name is free again undo puts the file back.
    private func expectRecoverable(_ f: SafetyFixture, _ p: Parts, runID: UUID, label: String) async throws {
        let root = f.root
        let hidden = try #require(hiddenNames(root, ".squaredaway-case-").first, "\(label): precondition: the file is under its hidden temporary name")
        #expect(try f.content(root.appendingPathComponent(hidden)) == "contents", "\(label): the stranded file must hold the user's bytes")
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let entry = try #require(run.entries.first)
        let report = try await p.undoer.recoveryReport(for: run)
        let item = report.items.first
        print("REFUSAL-NOTE P1 \(label): step is \(entry.outcome); message: \(entry.message ?? ""); places: \(String(describing: item?.places)); can undo after check: \(String(describing: item?.canUndoAfterCheck))")
        #expect(entry.outcome == .needsRecovery, "\(label): a stranded step must be recoverable, not \(entry.outcome)")
        #expect((entry.message ?? "").contains(hidden) || (item?.explanation ?? "").contains(hidden), "\(label): the record must name where the file is")
        #expect(item?.places.count == 1, "\(label): one file must be listed in one place, got \(String(describing: item?.places))")
        #expect(item?.canUndoAfterCheck == true, "\(label): Check Again must be able to settle it")

        // The user frees the name; then Check Again and Undo, as the message promises.
        try f.fm.removeItem(at: root.appendingPathComponent("draft.txt"))   // the test's own occupant file
        _ = try await p.undoer.checkAgain(run)
        let settled = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let undone = try await p.undoer.undo(settled)
        let names = try f.fm.contentsOfDirectory(atPath: root.path).sorted()
        print("REFUSAL-NOTE P1 \(label): after Check Again and Undo: restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); folder holds \(names)")
        #expect(undone.restored == 1, "\(label): undo must put the stranded file back")
        #expect(names == ["draft.txt"] && (try? f.content(root.appendingPathComponent("draft.txt"))) == "contents", "\(label): the file must be back under its original name: \(names)")
    }

    @Test func aStrandedCaseOnlyRenameInApplyCanBeCheckedAndUndone() async throws {
        let f = try SafetyFixture()
        let source = try f.file("draft.txt", "contents")
        let destination = f.root.appendingPathComponent("Draft.txt")
        guard FileIdentity.of(destination.path)?.isSameItem(try #require(FileIdentity.of(source.path))) == true else {
            print("REFUSAL-NOTE P1 apply: this volume tells draft.txt and Draft.txt apart; nothing to test"); return
        }
        let root = f.root
        let p = parts(f, grants: { [root] })
        let plan = try await p.planner.plan(manual: [.rename(from: source, to: destination)], roots: [root])
        strandNextCaseRename(in: root); defer { UserFiles.betweenCaseSteps = nil }
        let run = try await p.applier.apply(plan, progress: { _ in })
        UserFiles.betweenCaseSteps = nil
        #expect((try? f.content(source)) == "occupant", "precondition: the seam put the occupant in place")
        try await expectRecoverable(f, p, runID: run.id, label: "apply")
    }

    @Test func aStrandedCaseOnlyRenameInUndoCanBeCheckedAndUndone() async throws {
        let f = try SafetyFixture()
        let source = try f.file("draft.txt", "contents")
        let destination = f.root.appendingPathComponent("Draft.txt")
        guard FileIdentity.of(destination.path)?.isSameItem(try #require(FileIdentity.of(source.path))) == true else {
            print("REFUSAL-NOTE P1 undo: this volume tells draft.txt and Draft.txt apart; nothing to test"); return
        }
        let root = f.root
        let p = parts(f, grants: { [root] })
        let plan = try await p.planner.plan(manual: [.rename(from: source, to: destination)], roots: [root])
        let run = try await p.applier.apply(plan, progress: { _ in })
        try #require(run.entries.first?.outcome == .done)
        try #require(try f.fm.contentsOfDirectory(atPath: root.path) == ["Draft.txt"])
        strandNextCaseRename(in: root); defer { UserFiles.betweenCaseSteps = nil }
        let first = try await p.undoer.undo(run)
        UserFiles.betweenCaseSteps = nil
        print("REFUSAL-NOTE P1 undo: first undo restored \(first.restored), skipped \(first.skipped.map { $0.message ?? "" })")
        #expect(first.restored == 0, "an undo that left the file under a hidden name must not report it restored")
        try await expectRecoverable(f, p, runID: run.id, label: "undo")
    }

    // MARK: F2, third place: recovery and an interrupted copy's folder

    /// Journals one cross-volume step that had made its copy folder and then stopped, with the engine's own
    /// calls, and creates that folder under the exact name recovery expects. Returns the folder.
    private func seedInterruptedCopy(_ f: SafetyFixture, log: OperationLog, into destinationRoot: URL,
                                     journaledDeviceOffset: Int64 = 0, journalIdentity: Bool = true) async throws -> (run: UUID, box: URL, source: URL) {
        let source = try f.file("f2c-\(UUID().uuidString).txt", "original")
        let runID = UUID(), step = UUID()
        let box = destinationRoot.appendingPathComponent(".squaredaway-partial-\(runID.uuidString.prefix(8))-\(step.uuidString.prefix(8))", isDirectory: true)
        try await log.beginRun(id: runID, date: Date(), ruleSetName: "Interrupted copy", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path,
                               toPath: destinationRoot.appendingPathComponent(source.lastPathComponent).path, state: .pending, crossVolume: false)])
        try await log.markStarted(step, original: try #require(FileIdentity.of(source.path)), tempPath: box.path, crossVolume: true)
        try f.fm.createDirectory(at: box, withIntermediateDirectories: false)
        let identity = try #require(FileIdentity.of(box.path))
        // Since 85fd7ee a folder is known by its volume's UUID and its inode; the mount number only routes.
        // A non-zero offset therefore also journals ANOTHER volume's UUID: "the right inode and name, but a
        // different disk", which is what the offset stood for before.
        // `journalIdentity: false` is a stop between making the folder and writing its identity down.
        if journalIdentity {
            try await log.recordTempIdentity(step, device: identity.device + journaledDeviceOffset, inode: identity.inode,
                                             volume: journaledDeviceOffset == 0 ? identity.volume : UUID())
        }
        return (runID, box, source)
    }

    /// Astra's R13: a copy folder is the engine's own only by VOLUME AND INODE. Here the journal holds the
    /// right inode and the right name but another volume number, as it would for a look-alike folder on a
    /// disk that was swapped in at the same place. Recovery must leave it alone and say so.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func recoveryLeavesACopyFolderWhoseVolumeDoesNotMatch() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let destinationRoot = f.base.appendingPathComponent("destination", isDirectory: true)
        try f.fm.createDirectory(at: destinationRoot, withIntermediateDirectories: false)
        let root = f.root
        let seeded: (run: UUID, box: URL, source: URL)
        do { seeded = try await seedInterruptedCopy(f, log: OperationLog(supportDirectory: f.support), into: destinationRoot, journaledDeviceOffset: 1) }
        let p = parts(f, grants: { [root, destinationRoot] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == seeded.run })
        let entry = try #require(run.entries.first)
        let boxStill = f.fm.fileExists(atPath: seeded.box.path)
        print("REFUSAL-NOTE R13: step is \(entry.outcome); copy folder still there: \(boxStill); message: \(entry.message ?? "")")
        #expect(boxStill, "recovery removed a folder whose volume is not the one journaled for this step")
        #expect((entry.message ?? "").contains(seeded.box.lastPathComponent), "the step must say what was left")
        #expect(try f.content(seeded.source) == "original")
    }

    /// Astra's X4 gap (2026-11-28 18:56): the rule is that nothing is changed on a volume the engine cannot
    /// check (exFAT, FAT). The rule is asked in the gate and the mover; recovery's cleanup goes straight to
    /// the Trash action. Here a step was interrupted after its copy folder was made on such a volume: the
    /// folder is empty, engine-named and correctly journaled, and the folders are added. At the next
    /// launch recovery must leave that folder where it is and name it, and change nothing on the volume.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["ExFAT", "MS-DOS FAT32"])
    func recoveryChangesNothingOnAVolumeTheEngineRefuses(_ fileSystem: String) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image: SafetyDiskImage
        do { image = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem) }
        catch { Issue.record("a \(fileSystem) image could not be made inside the write-jail, so recovery on it is NOT tested: \(error)"); return }
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-x4-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let root = f.root
        let seeded: (run: UUID, box: URL, source: URL)
        do { seeded = try await seedInterruptedCopy(f, log: OperationLog(supportDirectory: f.support), into: destinationRoot) }
        let before = ((try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? []).sorted()
        let p = parts(f, grants: { [root, destinationRoot] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == seeded.run })   // the next launch
        let entry = try #require(run.entries.first)
        let boxStill = f.fm.fileExists(atPath: seeded.box.path)
        let after = ((try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? []).sorted()
        print("REFUSAL-NOTE X4 recovery on \(fileSystem): step is \(entry.outcome); copy folder still there: \(boxStill); the folder on that volume held \(before), now \(after); message: \(entry.message ?? "")")
        // AS-054: before 85fd7ee recovery sent the folder to that volume's Trash.
        #expect(boxStill, "recovery changed a volume the engine refuses to change: the copy folder is gone from its place")
        #expect(before == after, "recovery changed what the folder on that volume holds")
        #expect((entry.message ?? "").contains(seeded.box.lastPathComponent), "the step must name the folder it left")
        #expect(try f.content(seeded.source) == "original", "the original must be untouched")
    }

    /// Opus saw, once and under load, an engine copy folder left behind after the app was killed in the
    /// middle of a move (20:46: his suspicion is the stop between MAKING the copy folder and JOURNALING
    /// its identity). This seeds exactly that stop, with no timing: the journal holds the step and the
    /// folder's path, the folder is on disk, its identity was never written down. It records what the
    /// engine does then, at the next launch and at the one after: the folder may be left (it cannot be
    /// proven to be the engine's), but it must be named each time, and the original must be untouched.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aStopBeforeTheCopyFoldersIdentityIsJournaledLeavesItNamed() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let destinationRoot = f.base.appendingPathComponent("destination", isDirectory: true)
        try f.fm.createDirectory(at: destinationRoot, withIntermediateDirectories: false)
        let root = f.root
        let seeded: (run: UUID, box: URL, source: URL)
        do { seeded = try await seedInterruptedCopy(f, log: OperationLog(supportDirectory: f.support), into: destinationRoot, journalIdentity: false) }
        var notes: [String] = []
        for launch in 1...2 {
            let p = parts(f, grants: { [root, destinationRoot] })
            let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == seeded.run })
            let entry = try #require(run.entries.first)
            let boxStill = f.fm.fileExists(atPath: seeded.box.path)
            notes.append("launch \(launch): step \(entry.outcome), folder still there: \(boxStill), named: \((entry.message ?? "").contains(seeded.box.lastPathComponent))")
            if boxStill { #expect((entry.message ?? "").contains(seeded.box.lastPathComponent), "launch \(launch): a folder the engine left behind must be named in the step's message") }
            #expect(entry.outcome != .done, "launch \(launch): an interrupted copy must not be recorded as done")
        }
        print("REFUSAL-NOTE stop before the copy folder's identity is journaled: \(notes); original: \((try? f.content(seeded.source)) ?? "GONE")")
        #expect(try f.content(seeded.source) == "original", "the original must be untouched")
    }

    /// Opus's second suspected stop (20:46): the copy folder's identity IS journaled, the engine has made the
    /// copy's empty file inside it under the destination name (FileOps, makeFile before onCopyTarget), and the
    /// file's identity was never written down. Same record as above, at the next launch and the one after:
    /// whatever is left must be named, the step is not done, the original is untouched.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aStopBeforeTheCopyFilesIdentityIsJournaledLeavesItNamed() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let destinationRoot = f.base.appendingPathComponent("destination", isDirectory: true)
        try f.fm.createDirectory(at: destinationRoot, withIntermediateDirectories: false)
        let root = f.root
        let seeded: (run: UUID, box: URL, source: URL)
        do { seeded = try await seedInterruptedCopy(f, log: OperationLog(supportDirectory: f.support), into: destinationRoot) }
        let copyFile = seeded.box.appendingPathComponent(seeded.source.lastPathComponent)
        #expect(f.fm.createFile(atPath: copyFile.path, contents: Data()), "the empty copy file could not be made")
        var notes: [String] = []
        for launch in 1...2 {
            let p = parts(f, grants: { [root, destinationRoot] })
            let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == seeded.run })
            let entry = try #require(run.entries.first)
            let boxStill = f.fm.fileExists(atPath: seeded.box.path)
            let named = (entry.message ?? "").contains(seeded.box.lastPathComponent)
            notes.append("launch \(launch): step \(entry.outcome), folder still there: \(boxStill), copy file still there: \(f.fm.fileExists(atPath: copyFile.path)), named: \(named)")
            if boxStill { #expect(named, "launch \(launch): a folder the engine left behind must be named in the step's message") }
            #expect(entry.outcome != .done, "launch \(launch): an interrupted copy must not be recorded as done")
        }
        print("REFUSAL-NOTE stop before the copy file's identity is journaled: \(notes); original: \((try? f.content(seeded.source)) ?? "GONE")")
        #expect(try f.content(seeded.source) == "original", "the original must be untouched")
        #expect(!f.fm.fileExists(atPath: destinationRoot.appendingPathComponent(seeded.source.lastPathComponent).path),
                "nothing may be published at the destination name")
    }

    /// Positive control and the case itself, in one fixture each: recovery may remove a copy folder it can
    /// prove is its own ONLY while that folder holds nothing it did not put there.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func recoveryLeavesACopyFolderThatHoldsSomethingElse() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        for withStranger in [false, true] {
            let f = try SafetyFixture(on: volume)
            let destinationRoot = f.base.appendingPathComponent("destination", isDirectory: true)
            try f.fm.createDirectory(at: destinationRoot, withIntermediateDirectories: false)
            let root = f.root
            let seeded: (run: UUID, box: URL, source: URL)
            do { seeded = try await seedInterruptedCopy(f, log: OperationLog(supportDirectory: f.support), into: destinationRoot) }
            let stranger = seeded.box.appendingPathComponent("someone-elses.txt")
            if withStranger { try Data("not the engine's".utf8).write(to: stranger) }

            // A new engine reads its history with both folders added: that is when recovery acts.
            let p = parts(f, grants: { [root, destinationRoot] })
            let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == seeded.run })
            let entry = try #require(run.entries.first)
            let boxStill = f.fm.fileExists(atPath: seeded.box.path)
            print("REFUSAL-NOTE F2c (stranger inside: \(withStranger)): step is \(entry.outcome); copy folder still there: \(boxStill); message: \(entry.message ?? "")")
            #expect(try f.content(seeded.source) == "original", "the interrupted step's original must be untouched")
            if withStranger {
                #expect(boxStill, "recovery sent a copy folder to the Trash with a file it did not put there")
                #expect((try? String(contentsOf: stranger, encoding: .utf8)) == "not the engine's")
                #expect((entry.message ?? "").contains(seeded.box.lastPathComponent), "the step must say what was left and where")
            } else {
                #expect(!boxStill, "control: an empty copy folder that is provably the engine's own should be removed")
            }
        }
    }

    // MARK: AS-038, a copy folder left after a refusal, once the destination is back (chief 12:25)

    /// The guard for AS-038's fix (option two: recovery also settles failed steps that journaled a copy
    /// folder). The same refused cross-volume move three times, then the history is read again:
    ///   - the destination is added again and the leftover is provably the engine's own: it goes to the Trash;
    ///   - the destination is added again but the leftover holds something else: it stays, with that file;
    ///   - the destination is still not added: it stays.
    /// The first is a known issue until the fix lands; the other two pass today and must keep passing.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyFolderLeftAfterARefusalIsRemovedOnlyWhenTheProofsHold() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        enum Later { case proofsHold, holdsSomethingElse, stillNotAdded }
        for later in [Later.proofsHold, .holdsSomethingElse, .stillNotAdded] {
            let f = try SafetyFixture(on: volume)
            let made = image.mount.appendingPathComponent("SquaredAwaySafety-as038-\(UUID().uuidString)")
            try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
            let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
            let source = try f.file("as038-\(UUID().uuidString).txt", "original")
            let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
            let root = f.root
            let revoked = Mutex<Bool>(false)
            let p = parts(f, grants: { [self] in
                if !hiddenNames(destinationRoot, ".squaredaway-partial-").isEmpty { revoked.set(true) }
                return revoked.get() ? [root] : [root, destinationRoot]
            })
            let plan = try await p.planner.plan(manual: [.move(from: source, to: destination)], roots: [root, destinationRoot])
            let run = try await p.applier.apply(plan, progress: { _ in })
            let leftover = try #require(hiddenNames(destinationRoot, ".squaredaway-partial-").first, "precondition: the refused move left its copy folder")
            let leftoverURL = destinationRoot.appendingPathComponent(leftover)
            let stranger = leftoverURL.appendingPathComponent("someone-elses.txt")
            if later == .holdsSomethingElse { try Data("not the engine's".utf8).write(to: stranger) }

            // A new engine reads its history; that is when recovery acts.
            let nowAdded = later == .stillNotAdded ? [root] : [root, destinationRoot]
            let p2 = parts(f, grants: { nowAdded })
            let again = try #require(try await p2.undoer.recentRuns(limit: 5).first { $0.id == run.id })
            _ = try? await p2.undoer.checkAgain(again)
            let stillThere = f.fm.fileExists(atPath: leftoverURL.path)
            let (entry, said) = try await record(p2.undoer, run.id)
            print("REFUSAL-NOTE AS-038 (\(later)): copy folder still there: \(stillThere); step is \(entry.outcome); message: \(entry.message ?? "")")
            #expect(try f.content(source) == "original", "\(later): the original must be untouched")
            #expect(!f.fm.fileExists(atPath: destination.path), "\(later): nothing may appear at the destination name")
            switch later {
            case .proofsHold:
                // AS-038: before 8017bf8 the folder stayed for good.
                #expect(!stillThere, "the destination is back and the folder is provably the engine's own, yet it was left")
                #expect(entry.outcome != .done, "a refused step must not turn into a done one because its leftover was cleaned")
                #expect((entry.message ?? "").contains("moved to the Trash"), "the step must say what was done with the leftover")
            case .holdsSomethingElse:
                #expect(stillThere, "recovery removed a copy folder that holds a file it did not put there")
                #expect((try? String(contentsOf: stranger, encoding: .utf8)) == "not the engine's")
                #expect(said.contains(leftover), "the record must keep naming what was left")
            case .stillNotAdded:
                #expect(stillThere, "recovery removed a copy folder in a folder that is not added")
                #expect(said.contains(leftover), "the record must keep naming what was left")
            }
        }
    }

    /// AS-038, the variant I had named as untested: the refusal comes AFTER the copy was made, so the copy
    /// folder holds a full copy of the user's file. Once the destination is added again that folder must
    /// go to the Trash (it holds nothing but the engine's own journaled copy), the original must still be
    /// in its place, and nothing may ever have been given the destination name.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyFolderHoldingTheEnginesOwnCopyIsRemovedOnceTheDestinationIsBack() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let f = try SafetyFixture(on: volume)
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-as038b-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("as038b-\(UUID().uuidString).txt", "original")
        let name = source.lastPathComponent
        let destination = destinationRoot.appendingPathComponent(name)
        let root = f.root
        let revoked = Mutex<Bool>(false)
        // The destination is dropped as soon as the copy inside the engine's folder has bytes in it.
        let p = parts(f, grants: { [self] in
            if let box = hiddenNames(destinationRoot, ".squaredaway-partial-").first,
               let size = (try? FileManager.default.attributesOfItem(atPath: destinationRoot.appendingPathComponent(box).appendingPathComponent(name).path))?[.size] as? Int,
               size > 0 { revoked.set(true) }
            return revoked.get() ? [root] : [root, destinationRoot]
        })
        let plan = try await p.planner.plan(manual: [.move(from: source, to: destination)], roots: [root, destinationRoot])
        let run = try await p.applier.apply(plan, progress: { _ in })
        let leftover = try #require(hiddenNames(destinationRoot, ".squaredaway-partial-").first, "precondition: the refused move left its copy folder")
        let leftoverURL = destinationRoot.appendingPathComponent(leftover)
        let copyInside = try? String(contentsOf: leftoverURL.appendingPathComponent(name), encoding: .utf8)
        let (first, _) = try await record(p.undoer, run.id)
        print("REFUSAL-NOTE AS-038 after the copy: step is \(first.outcome); copy inside the folder: \(copyInside ?? "none"); original: \((try? f.content(source)) ?? "gone")")
        try #require(copyInside == "original", "precondition: the refusal came after the copy was made")
        #expect(first.outcome != .done)
        #expect(try f.content(source) == "original", "the original must be untouched")
        #expect(!f.fm.fileExists(atPath: destination.path), "nothing may have been given the destination name")

        let p2 = parts(f, grants: { [root, destinationRoot] })
        let again = try #require(try await p2.undoer.recentRuns(limit: 5).first { $0.id == run.id })
        _ = try? await p2.undoer.checkAgain(again)
        let stillThere = f.fm.fileExists(atPath: leftoverURL.path)
        let (entry, _) = try await record(p2.undoer, run.id)
        print("REFUSAL-NOTE AS-038 after the copy, destination back: copy folder still there: \(stillThere); step is \(entry.outcome)")
        #expect(!stillThere, "the folder holds only the engine's own copy and its destination is back, yet it was left")
        #expect(entry.outcome != .done, "cleaning the leftover must not turn the refused step into a done one")
        #expect((entry.message ?? "").contains("moved to the Trash"))
        #expect(try f.content(source) == "original", "the original must still be in its place")
        #expect(!f.fm.fileExists(atPath: destination.path), "nothing may appear at the destination name")
    }

    // MARK: Astra's second-vendor read of 0d432c9 (2026-11-28 13:57): AC4 and AC5

    /// AC4: after the verified copy has been given its name, apply reads "what is at the destination" and
    /// journals that as the step's result. If another file is at that name by then, the run must not adopt
    /// it: a later undo would send a file the run never made to the Trash. Here the swap happens in the
    /// first grants read after the destination name appears; the grants stay valid throughout.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aFileThatReplacedThePublishedCopyIsNeverAdoptedOrTrashed() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let f = try SafetyFixture(on: volume)
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-ac4-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("ac4-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let parked = image.mount.appendingPathComponent("parked-\(UUID().uuidString).txt")
        let root = f.root
        let swapped = Mutex<Bool>(false)
        let p = parts(f, grants: {
            if !swapped.get(), FileManager.default.fileExists(atPath: destination.path), rename(destination.path, parked.path) == 0 {
                try? Data("REPLACEMENT".utf8).write(to: destination)
                swapped.set(true)
            }
            return [root, destinationRoot]
        })
        let plan = try await p.planner.plan(manual: [.move(from: source, to: destination)], roots: [root, destinationRoot])
        let run = try await p.applier.apply(plan, progress: { _ in })
        try #require(swapped.get(), "precondition: the published copy was parked and another file put at its name")
        let (entry, _) = try await record(p.undoer, run.id)
        let stored = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == run.id })
        let undone = try await p.undoer.undo(stored)
        let atDestination = try? String(contentsOf: destination, encoding: .utf8)
        print("REFUSAL-NOTE AC4: step after apply: \(entry.outcome); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); at the destination now: \(atDestination ?? "nothing"); parked copy: \((try? String(contentsOf: parked, encoding: .utf8)) ?? "gone"); original back: \((try? f.content(source)) ?? "no")")
        // AS-039: before bc8fc33 apply recorded the replacement as its result and undo trashed it.
        #expect(atDestination == "REPLACEMENT", "undo sent a file the run never made to the Trash")
        #expect((try? String(contentsOf: parked, encoding: .utf8)) == "original", "the verified copy the test parked must be untouched")
    }

    /// AC5: recovery decides that a cross-volume copy "is ours" by its inode number alone. Here the journal
    /// names a copy inode and a copy folder on one volume, and the destination holds an unrelated file on
    /// ANOTHER volume that happens to carry the same inode number. Recovery must not promote the step to
    /// done on that file, and undo must not send it to the Trash.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func anUnrelatedFileWithTheSameInodeNumberOnAnotherVolumeIsNotAdopted() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let f = try SafetyFixture(on: volume)
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-ac5-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("ac5-\(UUID().uuidString).txt", "original")
        let unrelated = destinationRoot.appendingPathComponent(source.lastPathComponent)
        try Data("someone else's file on the other volume".utf8).write(to: unrelated)
        let unrelatedID = try #require(FileIdentity.of(unrelated.path))
        let sourceID = try #require(FileIdentity.of(source.path))
        try #require(unrelatedID.device != sourceID.device, "precondition: two different volumes")
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            let box = destinationRoot.appendingPathComponent(".squaredaway-partial-\(runID.uuidString.prefix(8))-\(step.uuidString.prefix(8))")
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Interrupted copy", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: unrelated.path, state: .pending, crossVolume: false)])
            try await log.markStarted(step, original: sourceID, tempPath: box.path, crossVolume: true)
            // The journal says: the copy folder was on the SOURCE's volume number (so: not the volume the
            // unrelated file is on), and the copy's inode number is the one the unrelated file happens to have.
            try await log.recordTempIdentity(step, device: sourceID.device, inode: 424_242, volume: sourceID.volume)
            // Since schema 4 the copy's own volume is journaled too: here it is the source's volume, NOT the
            // one the unrelated file is on, so only the inode number matches.
            try await log.recordCopy(step, copyInode: unrelatedID.inode, device: sourceID.device, volume: sourceID.volume)
        }
        let root = f.root
        let p = parts(f, grants: { [root, destinationRoot] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let entry = try #require(run.entries.first)
        let undone = try? await p.undoer.undo(run)
        let stillThere = try? String(contentsOf: unrelated, encoding: .utf8)
        print("REFUSAL-NOTE AC5: step after recovery: \(entry.outcome), message: \(entry.message ?? ""); undo restored \(undone?.restored ?? -1), skipped \(undone?.skipped.map { $0.message ?? "" } ?? []); unrelated file: \(stillThere ?? "gone")")
        // AS-040: before bc8fc33 recovery promoted the step on the inode number alone and undo trashed the file.
        #expect(entry.outcome != .done, "recovery promoted the step to done on a file from another volume")
        #expect(stillThere == "someone else's file on the other volume", "undo sent an unrelated file to the Trash")
        #expect(try f.content(source) == "original", "the original must be untouched")
    }

    // MARK: fable-review's R1 (2026-11-28 14:13): a file made for a copy is not a verified copy

    /// The engine journals the file it MAKES for a copy before it copies a byte into it. If the app stops
    /// there and someone then moves that unfinished file out of the hidden folder to the destination name,
    /// the next launch finds "the journaled copy" at the destination. It must not call that copied and
    /// verified, must not record the step done, and must leave the original where it is.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func anUnfinishedCopyFoundAtTheDestinationNameIsNotCalledVerified() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let f = try SafetyFixture(on: volume)
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-r1-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("r1-\(UUID().uuidString).txt", "the whole original, every byte of it")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let sourceID = try #require(FileIdentity.of(source.path))
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            let box = destinationRoot.appendingPathComponent(".squaredaway-partial-\(runID.uuidString.prefix(8))-\(step.uuidString.prefix(8))", isDirectory: true)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Stopped before the copy was verified", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: destination.path, state: .pending, crossVolume: false)])
            try await log.markStarted(step, original: sourceID, tempPath: box.path, crossVolume: true)
            try f.fm.createDirectory(at: box, withIntermediateDirectories: false)
            let boxID = try #require(FileIdentity.of(box.path))
            try await log.recordTempIdentity(step, boxID)
            // The file the engine made for the copy, with only the first bytes in it, as a stop in the middle
            // of the copy leaves it. This is what onCopyTarget journals, before any byte is copied.
            let unfinished = box.appendingPathComponent(source.lastPathComponent)
            try Data("the whole".utf8).write(to: unfinished)
            let unfinishedID = try #require(FileIdentity.of(unfinished.path))
            try await log.recordCopy(step, unfinishedID, verified: false)
            // The app stops here. Then someone moves the unfinished file to the destination name.
            try f.fm.moveItem(at: unfinished, to: destination)
        }
        let root = f.root
        let p = parts(f, grants: { [root, destinationRoot] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })   // the next launch
        let entry = try #require(run.entries.first)
        let atDestination = try? String(contentsOf: destination, encoding: .utf8)
        let original = try? f.content(source)
        print("REFUSAL-NOTE R1: step after recovery: \(entry.outcome), message: \(entry.message ?? ""); at the destination: \(atDestination ?? "nothing"); original: \(original ?? "gone")")
        // AS-045: before fa75120 the step was done and said "Copied and verified".
        #expect(entry.outcome != .done, "a copy that was never verified was recorded as done")
        #expect(!(entry.message ?? "").localizedCaseInsensitiveContains("verified"), "the step says verified for a copy that was never verified")
        #expect(original == "the whole original, every byte of it", "the original must stay where it is")
        #expect(FileIdentity.of(source.path)?.isSameItem(sourceID) == true, "the original must be the same file")
        #expect(atDestination == "the whole", "the unfinished file must not be changed or removed by recovery")
    }

    /// The other side of R1, so the fix is known not to refuse everything: the same stop, but the journal
    /// carries the mark the engine writes after the compare, and the whole copy is at the destination (where
    /// the engine's own publish puts it). The next launch may call that copied and verified.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyTheJournalMarksVerifiedIsStillAdoptedAfterAStop() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let image = try SafetyDiskImage(megabytes: 64); defer { image.detach() }
        let f = try SafetyFixture(on: volume)
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-r1-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = try f.file("r1-\(UUID().uuidString).txt", "the whole original, every byte of it")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let sourceID = try #require(FileIdentity.of(source.path))
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            let box = destinationRoot.appendingPathComponent(".squaredaway-partial-\(runID.uuidString.prefix(8))-\(step.uuidString.prefix(8))", isDirectory: true)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Stopped after the copy was verified", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: destination.path, state: .pending, crossVolume: false)])
            try await log.markStarted(step, original: sourceID, tempPath: box.path, crossVolume: true)
            try f.fm.createDirectory(at: box, withIntermediateDirectories: false)
            let boxID = try #require(FileIdentity.of(box.path))
            try await log.recordTempIdentity(step, boxID)
            let copy = box.appendingPathComponent(source.lastPathComponent)
            try Data("the whole original, every byte of it".utf8).write(to: copy)
            let copyID = try #require(FileIdentity.of(copy.path))
            try await log.recordCopy(step, copyID, verified: true)   // what onCopied writes
            try f.fm.moveItem(at: copy, to: destination)                                                      // the publish
        }
        let root = f.root
        let p = parts(f, grants: { [root, destinationRoot] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let entry = try #require(run.entries.first)
        print("REFUSAL-NOTE R1 control: step after recovery: \(entry.outcome), message: \(entry.message ?? "")")
        #expect(entry.outcome == .done, "a copy the journal marks verified, found at the destination, is this run's finished copy")
        #expect((try? String(contentsOf: destination, encoding: .utf8)) == "the whole original, every byte of it")
        #expect((try? f.content(source)) == "the whole original, every byte of it", "the original must stay where it is")
    }

    // MARK: fable-review's S3 (2026-11-28 14:00): undo trusts the recorded result alone

    /// The journal holds two facts about a same-volume step: the item's identity BEFORE the step, and the
    /// result recorded AFTER it. A rename keeps the item, so the two must be the same item. Here they are
    /// not (the record of the result points to another file, as S1's window or an edited journal would
    /// leave it). Undo must not move the file that only the recorded result points to.
    @Test func undoDoesNotMoveAFileThatOnlyTheRecordedResultPointsTo() async throws {
        let f = try SafetyFixture()
        let a = try f.file("a.txt", "A")
        let a2 = f.root.appendingPathComponent("a-moved.txt")
        let originalID = try #require(FileIdentity.of(a.path))
        let parked = f.outside.appendingPathComponent("a-parked.txt")
        try f.fm.moveItem(at: a, to: parked)                       // the run's real item is somewhere else
        try Data("stranger".utf8).write(to: a2)                    // another file sits at the destination
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Result that is not the original", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "rename", fromPath: a.path, toPath: a2.path, state: .pending, crossVolume: false)])
            try await log.markStarted(step, original: originalID)
            try await log.finish(step, .done, result: FileSnapshot.of(a2.path))   // the stranger's snapshot
            try await log.finishRun(runID, completion: .completed)
        }
        let root = f.root
        let p = parts(f, grants: { [root] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let preview = try await p.undoer.undoPreview(for: run)
        let undone = try await p.undoer.undo(run)
        let atDestination = try? String(contentsOf: a2, encoding: .utf8), atOriginal = try? f.content(a)
        print("REFUSAL-NOTE S3 move: preview blocked \(preview.blocked.count); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); at the destination: \(atDestination ?? "nothing"); at the original place: \(atOriginal ?? "nothing")")
        // AS-042: before bc8fc33 undo moved the other file to the original place and reported restored 1.
        #expect(atDestination == "stranger" && atOriginal == nil, "undo moved a file the run never moved")
        #expect(undone.restored == 0 && preview.blocked.count == 1)
        #expect((try? String(contentsOf: parked, encoding: .utf8)) == "A")
    }

    /// The same for a tag: the recorded result points to another file at that path. Undo must not take
    /// the tag off a file the run never tagged.
    @Test func undoDoesNotUntagAFileThatOnlyTheRecordedResultPointsTo() async throws {
        let f = try SafetyFixture()
        let x = try f.file("x.txt", "X")
        let originalID = try #require(FileIdentity.of(x.path))
        let parked = f.outside.appendingPathComponent("x-parked.txt")
        try f.fm.moveItem(at: x, to: parked)
        try Data("stranger".utf8).write(to: x)                     // another file under the same name
        try (x as NSURL).setResourceValue(["Preview"] as NSArray, forKey: .tagNamesKey)
        func tags() -> [String] { (try? URL(fileURLWithPath: x.path).resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? [] }
        try #require(tags() == ["Preview"], "precondition: the stranger carries the tag")
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            var entry = OperationLog.Entry(id: step, position: 0, kind: "addTag", fromPath: x.path, toPath: nil, state: .pending, crossVolume: false)
            entry.tag = "Preview"
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Tag result that is not the original", entries: [entry])
            try await log.markStarted(step, original: originalID, tagWasPresent: false)
            try await log.finish(step, .done, result: FileSnapshot.of(x.path), tagWasPresent: false)   // the stranger's snapshot
            try await log.finishRun(runID, completion: .completed)
        }
        let root = f.root
        let p = parts(f, grants: { [root] })
        let run = try #require(try await p.undoer.recentRuns(limit: 5).first { $0.id == runID })
        let undone = try await p.undoer.undo(run)
        print("REFUSAL-NOTE S3 tag: undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); tags on the stranger now: \(tags())")
        // AS-042: before bc8fc33 undo took the tag off this file and reported restored 1.
        #expect(tags() == ["Preview"], "undo took the tag off a file the run never tagged")
        #expect(undone.restored == 0)
        #expect((try? f.content(x)) == "stranger")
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

        // The rest of F5: the folder is added again. Does an ordinary read of the history (which is when
        // recovery acts) or Check Again now deal with the leftover? Whatever the engine does, it must not
        // be silent: the folder is either gone, or still named in the step's record.
        revoked.set(false)
        let p2 = parts(f, grants: { [root, destinationRoot] })
        let again = try #require(try await p2.undoer.recentRuns(limit: 5).first { $0.id == run.id })
        _ = try? await p2.undoer.checkAgain(again)
        let after = hiddenNames(destinationRoot, ".squaredaway-partial-")
        let (entryAfter, saidAfter) = try await record(p2.undoer, run.id)
        print("REFUSAL-NOTE F5 later: with the folder added again, after a history read and Check Again: copy folders left: \(after); step is \(entryAfter.outcome)")
        if let still = after.first { #expect(saidAfter.contains(still), "the leftover is still there and the record no longer names it") }
        #expect(try f.content(source) == "original")
    }
}
}   // extension ChokePointSeamSuites
