import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// Astra, 2026-11-28 19:19: the undo of a move to another disk has two parts: the original comes back, then
/// the copy goes to that disk's Trash. If the app stops between the two and the copy's disk is then
/// unplugged, or another disk is plugged in at its place, the next launch cannot see the copy. It must not
/// conclude that the copy is gone and settle the step as cleanly undone: the copy is still on the disk that
/// is away. The step has to stay open and name the copy. The journal is seeded with the engine's own calls.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct UnpluggedDuringUndoTests {
    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    enum CopyDisk: String, CaseIterable, Sendable { case unplugged, replacedByAnotherDisk }

    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: CopyDisk.allCases)
    func anInterruptedUndoIsNotSettledAsUndoneWhileItsCopyIsOnADiskThatIsAway(_ state: CopyDisk) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let first = try SafetyDiskImage(megabytes: 64); defer { first.detach() }
        let folderName = "SquaredAwaySafety-undoing-\(UUID().uuidString)"
        let onDisk = URL(fileURLWithPath: first.mount.resolvingSymlinksInPath().path, isDirectory: true).appendingPathComponent(folderName, isDirectory: true)
        try f.fm.createDirectory(at: onDisk, withIntermediateDirectories: false)
        let name = "undoing-\(UUID().uuidString).txt", bytes = "moved to the disk, then the undo was interrupted", theirs = "the other disk's own file"
        // The state an undo leaves when it stops between its two parts: the original is back at its place,
        // the verified copy is still on the disk.
        let source = try f.file(name, bytes)
        let copy = onDisk.appendingPathComponent(name)
        try Data(bytes.utf8).write(to: copy)
        let sourceID = try #require(FileIdentity.of(source.path)), copyID = try #require(FileIdentity.of(copy.path))
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "An undo that stopped half way", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: copy.path, state: .pending, crossVolume: false)])
            try await log.markStarted(step, original: sourceID, crossVolume: true)
            try await log.recordCopy(step, copyInode: copyID.inode, device: copyID.device, verified: true)
            try await log.finish(step, .done, result: FileSnapshot.of(copy.path))
            try await log.finishRun(runID, completion: .completed)
            try await log.markUndoing(step)
        }
        // The copy's disk goes away.
        try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", first.mount.path], limit: 60)
        var second: SafetyDiskImage?
        if state == .replacedByAnotherDisk {
            let other = try SafetyDiskImage(megabytes: 64)
            let folder = other.mount.appendingPathComponent(folderName, isDirectory: true)
            try f.fm.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data(theirs.utf8).write(to: folder.appendingPathComponent(name))
            try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", other.mount.path], limit: 60)
            try SafetyDiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", first.mount.path, other.image.path])
            try #require(text(copy) == theirs, "precondition: the other disk's own file is at the copy's path")
            second = other
        } else {
            try #require(!f.fm.fileExists(atPath: copy.path), "precondition: the copy's disk is unplugged")
        }
        defer { second?.detach() }
        // The next launch.
        let root = f.root
        let undoer = OperationUndoer(log: OperationLog(supportDirectory: f.support), grantedRoots: { [root, onDisk] })
        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        let entry = try #require(stored.entries.first)
        print("UNDOING-NOTE copy disk \(state): step after the next launch: \(entry.outcome); run undone: \(stored.isUndone); message: \(entry.message ?? "(none)"); original at its place: \(text(source) ?? "NOTHING"); at the copy's path now: \(text(copy) ?? "nothing")")
        withKnownIssue("Astra 19:19: an interrupted undo is settled as cleanly undone although its copy is on a disk that is away") {
            #expect(entry.outcome != .undone, "the step was settled as undone although the copy was never dealt with")
            #expect(!stored.isUndone, "the run is recorded as undone although the copy is still on the disk that is away")
            #expect((entry.message ?? "").contains(name), "the step must name the copy that is still on that disk")
        }
        #expect(text(source) == bytes, "the original must stay at its place")
        if state == .replacedByAnotherDisk { #expect(text(copy) == theirs, "the other disk's own file must not be touched") }
    }
}
