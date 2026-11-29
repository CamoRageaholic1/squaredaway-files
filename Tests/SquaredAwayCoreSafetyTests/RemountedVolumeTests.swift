import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// An external disk is unplugged and plugged in again between a change and its undo. The journal knows an
/// item by its volume number and inode number, and a volume can come back under another volume number
/// (seen on a test image, 2026-11-28). What does undo do then? Through the real planner, applier, undo
/// preview and undo, on test-owned images inside the write-jail. Another image is mounted in between so
/// that the old volume number is taken and the disk has to come back under a new one.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct RemountedVolumeTests {
    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    private func volumeNumber(_ path: String) -> Int32? {
        var st = stat()
        return lstat(path, &st) == 0 ? st.st_dev : nil
    }

    enum Direction: String, CaseIterable, Sendable { case ontoTheDisk, offTheDisk }

    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["APFS", "HFS+"], Direction.allCases)
    func undoAfterTheDiskWasTakenAwayAndMountedAgain(_ fileSystem: String, _ direction: Direction) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let disk = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem); defer { disk.detach() }
        let made = disk.mount.appendingPathComponent("SquaredAwaySafety-remount-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let onDisk = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let name = "remount-\(UUID().uuidString).txt", bytes = "moved before the disk was unplugged"
        let source = (direction == .ontoTheDisk ? f.root : onDisk).appendingPathComponent(name)
        let destination = (direction == .ontoTheDisk ? onDisk : f.root).appendingPathComponent(name)
        try Data(bytes.utf8).write(to: source)
        let root = f.root
        let grants: @Sendable () async -> [URL] = { [root, onDisk] }
        let runID: UUID
        do {
            let log = OperationLog(supportDirectory: f.support)
            let registry = PlanRegistry()
            let plan = try await RulePlanner(grantedRoots: grants, registry: registry).plan(manual: [.move(from: source, to: destination)], roots: [root, onDisk])
            runID = try await PlanApplier(log: log, registry: registry, grantedRoots: grants).apply(plan, progress: { _ in }).id
        }
        try #require(text(destination) == bytes && !f.fm.fileExists(atPath: source.path), "precondition: the move finished")
        let before = try #require(volumeNumber(onDisk.path))

        // Unplug; let another disk take the number; plug in again at the same place.
        try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", disk.mount.path], limit: 60)
        let other = try SafetyDiskImage(megabytes: 64); defer { other.detach() }
        try SafetyDiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", disk.mount.path, disk.image.path])
        let after = try #require(volumeNumber(onDisk.path), "precondition: the disk is back at its place")

        // The next launch: a fresh journal handle and a fresh undoer.
        let undoer = OperationUndoer(log: OperationLog(supportDirectory: f.support), grantedRoots: grants)
        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        let entry = stored.entries.first
        let preview = try await undoer.undoPreview(for: stored)
        let undone = try await undoer.undo(stored)
        let atSource = text(source), atDestination = text(destination)
        print("REMOUNT-NOTE \(fileSystem) \(direction): volume number \(before) -> \(after) (\(before == after ? "the same" : "CHANGED")); step after the relaunch: \(String(describing: entry?.outcome)) \(entry?.message ?? ""); undo preview blocked \(preview.blocked.count) \(preview.blocked.values.map { "\($0)" }); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); back at the original place: \(atSource ?? "no"); still at the moved place: \(atDestination ?? "no")")
        let afterUndo = try await undoer.recentRuns(limit: 5).first { $0.id == runID }
        let entryAfter = afterUndo?.entries.first
        print("REMOUNT-NOTE \(fileSystem) \(direction) the record after the undo: run undone: \(String(describing: afterUndo?.isUndone)); step: \(String(describing: entryAfter?.outcome)); message: \(entryAfter?.message ?? "(none)")")
        // What must hold whatever the volume number did: nothing is lost, the bytes are whole somewhere under
        // one of the two names, and the preview does not promise what undo then does not do.
        #expect(atSource == bytes || atDestination == bytes, "the file is whole at neither place")
        #expect(atSource == nil || atSource == bytes, "something else is at the original place")
        #expect(atDestination == nil || atDestination == bytes, "something else is at the moved place")
        #expect(Set(preview.blocked.keys) == Set(undone.skipped.map(\.id)), "the preview and the undo disagree about which steps cannot be undone")
        // AS-051, OPEN: when the disk came back under another volume number, undoing a move ONTO it puts the
        // original back, leaves the copy on the disk and reports a clean undo (restored 1, no message).
        // What must be true instead: either the copy is gone too, or the step is not reported cleanly undone
        // and its message names the copy that was left.
        let said = (entryAfter?.message ?? "") + undone.skipped.map { $0.message ?? "" }.joined()
        // Before 85fd7ee, when the volume number changed, undo of a move ONTO the disk reported restored 1
        // with no message and left the copy on the disk. Since 85fd7ee an item is known by its volume's UUID
        // and its inode, so the same disk is recognised under a new number.
        #expect(atDestination == nil || said.contains(destination.lastPathComponent),
                "undo left the copy on the disk and neither its report nor the record names it")
        if undone.restored == 1 && undone.skipped.isEmpty {
            #expect(atSource == bytes && atDestination == nil, "undo reported a clean undo but the file is at both places")
        }
    }
}
