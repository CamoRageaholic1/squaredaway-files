import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// AS-055 (Astra's C1, 2026-11-28 23:59; confirmed by fable-review's read 2026-11-29 00:02; routed by the
/// chief 00:01). A move to another disk leaves a verified copy on that disk. Undo ends by sending that copy
/// to the Trash, and the next launch after a stop decides from the disk what happened. In all of these the
/// engine takes a copy it cannot FIND, or cannot PROVE, as gone or as not its own. But "cannot be read" is
/// not "is not there":
///  - the folder that holds the copy may be opened but not searched (mode r--): every read of the copy
///    fails with "permission denied" while the copy is there and the disk is the right one;
///  - another disk is mounted OVER the copied folder: what answers at its path is on another volume, so
///    its identity comes back without a volume, while the copy is still underneath.
/// Then undo, the next launch after an interrupted undo, and the next launch after an interrupted move must
/// not settle the step as if nothing were left: the copy remains, so the step stays open and names it.
/// The journal is seeded with the engine's own calls; the copy is on a test-owned disk image.
/// Controls in the same fixture: a readable copy, and a copy that is truly gone from its own disk.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct UnreadableCopyTests {
    enum CopyState: String, CaseIterable, Sendable {
        /// r--: the folder opens, a lookup inside it fails (EACCES). The copy is there.
        case folderNotSearchable
        /// --x: the folder does not open, a lookup by path works. The copy is there.
        case folderNotReadable
        /// The copy is a folder and another volume is mounted on it. The copy is underneath.
        case anotherDiskMountedOverIt
        case present, absent
        var hidesTheCopy: Bool { self != .present && self != .absent }
    }
    enum Moment: String, CaseIterable, Sendable { case liveUndo, nextLaunchAfterAnInterruptedUndo, nextLaunchAfterAnInterruptedMove }

    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: CopyState.allCases, Moment.allCases)
    func aCopyThatCannotBeReadIsNotTakenAsGone(_ state: CopyState, _ moment: Moment) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let asFolder = state == .anotherDiskMountedOverIt
        // The copy's volume: a second test image. For the mount-over case it is the jail's own temp folder on the
        // Mac's disk instead (the original is on the shared test image, so it is still another volume): in the
        // jail a disk image cannot be attached onto a folder that is itself on a disk image (seen 2026-11-29,
        // hdiutil attach exit 1). Nothing in that case may reach a Trash; the write-jail would refuse it anyway.
        let disk = asFolder ? nil : try SafetyDiskImage(megabytes: 64); defer { disk?.detach() }
        let holderName = "SquaredAwaySafety-unreadable-\(UUID().uuidString)"
        let onDisk: URL
        if let disk {
            onDisk = URL(fileURLWithPath: disk.mount.resolvingSymlinksInPath().path, isDirectory: true).appendingPathComponent(holderName, isDirectory: true)
        } else {
            let temp = try #require(ProcessInfo.processInfo.environment["SQUAREDAWAY_TEST_TEMP_ROOT"])
            onDisk = URL(fileURLWithPath: temp, isDirectory: true).resolvingSymlinksInPath().appendingPathComponent(holderName, isDirectory: true)
        }
        let box = onDisk.appendingPathComponent("kept", isDirectory: true)
        try f.fm.createDirectory(at: box, withIntermediateDirectories: true)
        defer { chmod(box.path, 0o700); if disk == nil { try? f.fm.removeItem(at: onDisk) } }
        let name = "unreadable-\(UUID().uuidString)" + (asFolder ? "" : ".txt"), bytes = "moved to the disk; the original is at its place"
        /// The text of the item: the file itself, or the one file inside the folder.
        func text(_ url: URL) -> String? { try? String(contentsOf: asFolder ? url.appendingPathComponent("inside.txt") : url, encoding: .utf8) }
        func make(_ url: URL) throws {
            if asFolder { try f.fm.createDirectory(at: url, withIntermediateDirectories: false) }
            try Data(bytes.utf8).write(to: asFolder ? url.appendingPathComponent("inside.txt") : url)
        }
        // The state before the copy is dealt with: the original at its place, the verified copy on the disk.
        let source = f.root.appendingPathComponent(name), copy = box.appendingPathComponent(name)
        try make(source); try make(copy)
        let sourceID = try #require(FileIdentity.of(source.path)), copyID = try #require(FileIdentity.of(copy.path))
        try #require(sourceID.volume != nil && copyID.volume != nil && sourceID.volume != copyID.volume, "precondition: the original and the copy must be on two volumes")
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "A copy that cannot be read", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: copy.path, state: .pending, crossVolume: false)])
            try await log.markStarted(step, original: sourceID, crossVolume: true)
            try await log.recordCopy(step, copyID, verified: true)
            if moment != .nextLaunchAfterAnInterruptedMove {
                try await log.finish(step, .done, result: FileSnapshot.of(copy.path))
                try await log.finishRun(runID, completion: .completed)
            }
            if moment == .nextLaunchAfterAnInterruptedUndo { try await log.markUndoing(step) }
        }
        // The copy becomes unreadable (or goes, or stays as it is).
        let root = f.root
        var st = stat(), spare: SafetyDiskImage?
        switch state {
        case .folderNotSearchable:
            try #require(chmod(box.path, 0o400) == 0)
            let answer = lstat(copy.path, &st), code = errno
            try #require(answer != 0 && code == EACCES, "precondition: reading the copy must fail with EACCES, got \(answer) errno \(code)")
            let fd = open(box.path, O_RDONLY | O_DIRECTORY); if fd >= 0 { close(fd) }
            try #require(fd >= 0, "precondition: the folder itself must still open")
        case .folderNotReadable:
            try #require(chmod(box.path, 0o100) == 0)
            try #require(lstat(copy.path, &st) == 0, "precondition: the copy must still answer by its path")
            let fd = open(box.path, O_RDONLY | O_DIRECTORY), code = errno; if fd >= 0 { close(fd) }
            try #require(fd < 0 && code == EACCES, "precondition: the folder must not open")
        case .anotherDiskMountedOverIt:
            if moment == .liveUndo {
                // Read-only: before the other disk is there, this undo is promised. So a refusal afterwards is about the mount.
                let before = OperationUndoer(log: OperationLog(supportDirectory: f.support), grantedRoots: { [root, onDisk] })
                let run = try #require(try await before.recentRuns(limit: 5).first { $0.id == runID })
                let promised = try await before.undoPreview(for: run)
                try #require(promised.blocked.isEmpty, "precondition: without the other disk the undo must be promised, got \(promised.blocked.values.map { "\($0)" })")
            }
            let other = try SafetyDiskImage(megabytes: 64)
            spare = other
            try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", other.mount.path], limit: 60)
            try SafetyDiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", copy.path, other.image.path])
            var folder = stat()
            try #require(lstat(copy.path, &st) == 0 && lstat(box.path, &folder) == 0 && st.st_dev != folder.st_dev,
                         "precondition: what answers at the copy's path must be on another volume")
            try #require(text(copy) == nil, "precondition: the copy must be hidden under the other disk")
        case .absent: try f.fm.removeItem(at: copy)
        case .present: break
        }
        defer { spare?.detach() }
        // Undo now, or the next launch.
        let undoer = OperationUndoer(log: OperationLog(supportDirectory: f.support), grantedRoots: { [root, onDisk] })
        var stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        var restored: Int?, said: [String] = [], previewAgrees = true, blocked = 0
        if moment == .liveUndo {
            let preview = try await undoer.undoPreview(for: stored)
            let report = try await undoer.undo(stored)
            restored = report.restored; blocked = preview.blocked.count
            said = preview.blocked.values.map { "\($0)" } + report.skipped.map { $0.message ?? "" }
            previewAgrees = Set(preview.blocked.keys) == Set(report.skipped.map(\.id))
            stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        }
        let entry = try #require(stored.entries.first)
        said.append(entry.message ?? "")
        // The copy is made visible again, to see whether it is still there.
        chmod(box.path, 0o700)
        if state == .anotherDiskMountedOverIt { try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", copy.path], limit: 60) }
        let copyNow = text(copy)
        print("UNREADABLE-NOTE \(state) \(moment): step \(entry.outcome); run undone: \(stored.isUndone); preview blocked \(blocked); restored \(restored.map(String.init) ?? "-"); said: \(said.filter { !$0.isEmpty }); the copy at its place afterwards: \(copyNow == nil ? "NOT THERE" : "STILL THERE"); original: \(text(source) ?? "NOTHING")")

        #expect(text(source) == bytes, "the original must stay at its place")
        let namesTheCopy = said.contains { $0.contains(name) }
        if state.hidesTheCopy {
            #expect(copyNow == bytes, "nothing could have removed the copy; the fixture is wrong if it is gone")
            // AS-055. Seen on 85fd7ee (2026-11-29 00:15, a scratch copy of the committed tree), six cases failed:
            //  r-- folder: all three moments (undone, undone, skipped; nothing said about the copy);
            //  --x folder: only the interrupted move (skipped, copy not named); undo was refused, with the words for a disk that is away;
            //  a disk over the copy: the interrupted undo (undone) and the interrupted move (skipped); live undo was refused.
            // Fixed by opus 95e9f3d (one look: absent, present, away or unknown); the known-issue wrapper is gone.
            do {
                #expect(entry.outcome != .undone, "the step is settled as undone although the copy is still on its disk")
                #expect(!stored.isUndone, "the run is recorded as undone although the copy is still on its disk")
                #expect(namesTheCopy, "the step must name the copy that is still there")
                switch moment {
                case .liveUndo:
                    #expect(restored == 0, "undo reported the step undone although it could not deal with the copy")
                    #expect(previewAgrees, "the preview and the undo disagree about this step")
                case .nextLaunchAfterAnInterruptedMove:
                    #expect(entry.outcome != .skipped, "the step is settled as 'nothing was done' although its verified copy is on the disk")
                case .nextLaunchAfterAnInterruptedUndo: break
                }
            }
            // Astra 00:06: once the copy can be read again, the same undo must finish (the copy is on a test image
            // here, so its Trash is the image's own; not asked for the mount-over case, whose copy is on the Mac's disk).
            if state != .anotherDiskMountedOverIt, moment != .nextLaunchAfterAnInterruptedMove, entry.outcome == .done {
                let again = try await undoer.undo(try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID }))
                let after = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
                print("UNREADABLE-NOTE \(state) \(moment): readable again, undo once more: restored \(again.restored), skipped \(again.skipped.map { $0.message ?? "" }); step \(String(describing: after.entries.first?.outcome)); the copy at its place: \(text(copy) == nil ? "NOT THERE" : "STILL THERE")")
                #expect(again.restored == 1 && after.entries.first?.outcome == .undone, "readable again, the undo must finish")
                #expect(text(copy) == nil, "readable again, the copy must leave its place (to that disk's Trash)")
                #expect(text(source) == bytes, "the original must stay at its place")
            }
        } else if state == .present {
            switch moment {
            case .liveUndo:
                #expect(entry.outcome == .undone && restored == 1, "control: a readable copy on its own disk must be undone")
                #expect(copyNow == nil, "control: the readable copy must have left its place (to that disk's Trash)")
            case .nextLaunchAfterAnInterruptedUndo:
                #expect(entry.outcome != .undone && copyNow == bytes, "control: while the copy is still there an interrupted undo is not finished")
            case .nextLaunchAfterAnInterruptedMove:
                #expect(entry.outcome == .done && copyNow == bytes, "control: a verified copy found at its place is adopted")
            }
        } else {
            switch moment {
            case .liveUndo, .nextLaunchAfterAnInterruptedUndo:
                #expect(entry.outcome == .undone, "control: a copy that is truly gone from its own disk leaves nothing to do; undone is right")
                if moment == .liveUndo { #expect(restored == 1) }
            case .nextLaunchAfterAnInterruptedMove:
                #expect(entry.outcome == .skipped, "control: no copy on its own disk and the original in place: nothing was done")
            }
        }
    }
}
