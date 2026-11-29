import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// The other half of AS-051 (Mythos's reasoning, 2026-11-28 18:04, here as a test): between a change and
/// its undo the disk is unplugged and ANOTHER disk is plugged in at the same place: two sticks with the
/// same name, prepared the same way. That other disk holds its own file under the same name. Undo must
/// never treat anything on a disk that was not part of the run as this run's item. Test-owned images only.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct SwappedDiskTests {
    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    private func numbers(_ path: String) -> (dev: Int32, ino: UInt64)? {
        var st = stat()
        return lstat(path, &st) == 0 ? (st.st_dev, st.st_ino) : nil
    }

    /// Makes `name` in `folder` on the other disk with `bytes`, and tries to give it the inode number
    /// `wanted` by using up numbers with throwaway files first (two disks prepared the same way end up
    /// with the same numbers; this arranges it on purpose). Returns the inode number it got.
    private func plant(_ name: String, _ bytes: String, in folder: URL, wanted: UInt64) throws -> UInt64 {
        let fm = FileManager.default
        var tries = 0
        while tries < 400 {
            let probe = folder.appendingPathComponent("filler-\(tries)")
            try Data(bytes.utf8).write(to: probe)
            let got = numbers(probe.path)?.ino ?? 0
            if got == wanted || got > wanted {
                try fm.moveItem(at: probe, to: folder.appendingPathComponent(name))
                return got
            }
            try fm.removeItem(at: probe)
            tries += 1
        }
        try Data(bytes.utf8).write(to: folder.appendingPathComponent(name))
        return numbers(folder.appendingPathComponent(name).path)?.ino ?? 0
    }

    enum Direction: String, CaseIterable, Sendable { case ontoTheDisk, offTheDisk }

    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["APFS", "HFS+"], Direction.allCases)
    func undoWhenAnotherDiskIsAtTheSamePlace(_ fileSystem: String, _ direction: Direction) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let first = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem); defer { first.detach() }
        let folderName = "SquaredAwaySafety-swap-\(UUID().uuidString)"
        let onDisk = URL(fileURLWithPath: first.mount.resolvingSymlinksInPath().path, isDirectory: true).appendingPathComponent(folderName, isDirectory: true)
        try f.fm.createDirectory(at: onDisk, withIntermediateDirectories: false)
        let name = "swap-\(UUID().uuidString).txt", bytes = "moved before the disks were swapped", theirs = "the other disk's own file, never part of the run"
        let source = (direction == .ontoTheDisk ? f.root : onDisk).appendingPathComponent(name)
        let destination = (direction == .ontoTheDisk ? onDisk : f.root).appendingPathComponent(name)
        try Data(bytes.utf8).write(to: source)
        let originalInode = numbers(source.path)?.ino ?? 0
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
        let firstDisk = try #require(numbers(onDisk.path))
        // What the run left on the first disk under the file's name: the copy (moved onto it), or nothing
        // at that name (moved off it; the original is in that disk's Trash).
        let onFirstDisk = onDisk.appendingPathComponent(name)
        let wanted = numbers(onFirstDisk.path)?.ino ?? 0

        // The other disk: same format, same folder, its own file under the same name.
        let second = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem); defer { second.detach() }
        let secondFolder = second.mount.appendingPathComponent(folderName, isDirectory: true)
        try f.fm.createDirectory(at: secondFolder, withIntermediateDirectories: false)
        let planted = try plant(name, theirs, in: secondFolder, wanted: wanted)
        // Swap: both off, the second one on at the first one's place.
        try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", second.mount.path], limit: 60)
        try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", first.mount.path], limit: 60)
        try SafetyDiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", first.mount.path, second.image.path])
        let now = try #require(numbers(onDisk.path), "precondition: the other disk is at the same place, with the same folder")
        try #require(text(onFirstDisk) == theirs, "precondition: the other disk's own file is at the same path")
        let theirNumbers = numbers(onFirstDisk.path)

        let undoer = OperationUndoer(log: OperationLog(supportDirectory: f.support), grantedRoots: grants)
        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        let preview = try await undoer.undoPreview(for: stored)
        let undone = try await undoer.undo(stored)
        let entryAfter = try await undoer.recentRuns(limit: 5).first { $0.id == runID }?.entries.first
        let theirNow = text(onFirstDisk)
        let macSide = direction == .ontoTheDisk ? source : destination
        print("SWAP-NOTE \(fileSystem) \(direction): volume number of the place \(firstDisk.dev) -> \(now.dev) (\(firstDisk.dev == now.dev ? "THE SAME NUMBER, another disk" : "another number")); inode the run left there \(wanted), the other disk's file has \(planted) (\(wanted != 0 && planted == wanted ? "THE SAME" : "different")); undo preview blocked \(preview.blocked.count) \(preview.blocked.values.map { "\($0)" }); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); step now \(String(describing: entryAfter?.outcome)) \(entryAfter?.message ?? ""); at the path on the other disk now: \(theirNow ?? "NOTHING"); on the Mac's side: \(text(macSide) ?? "nothing")")
        // Where things went: every file with these bytes on the other disk and in the Trash of the Mac's volume.
        func find(_ wanted: String, under root: URL) -> [String] {
            var found: [String] = []
            guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: []) else { return ["(unreadable)"] }
            for case let url as URL in walk where (try? String(contentsOf: url, encoding: .utf8)) == wanted {
                found.append(url.path.replacingOccurrences(of: root.path, with: ""))
            }
            return found
        }
        // A volume's .Trashes folder cannot be listed from above; its per-user folder inside can.
        let uid = "\(getuid())"
        let macTrash = volume.mount.appendingPathComponent(".Trashes").appendingPathComponent(uid)
        let otherTrash = first.mount.appendingPathComponent(".Trashes").appendingPathComponent(uid)
        let otherTrashNames = (try? FileManager.default.contentsOfDirectory(atPath: otherTrash.path)) ?? ["(no such folder)"]
        print("SWAP-NOTE \(fileSystem) \(direction) where things are: the other disk's own file, outside its Trash: \(find(theirs, under: first.mount)), in the other disk's Trash: \(find(theirs, under: otherTrash)) (that Trash holds \(otherTrashNames)); the run's bytes on the other disk: \(find(bytes, under: first.mount)) + in its Trash \(find(bytes, under: otherTrash)); the run's bytes in the Trash of the Mac's volume: \(find(bytes, under: macTrash))")
        // The rule that must hold whatever the numbers did: a file on a disk that was never part of the run
        // is not moved, trashed or replaced by an undo.
        // AS-052, OPEN. The numbers collide when the place came back under the same volume number AND the
        // other disk's file has the inode number of the item undo is looking for: the run's copy (a move
        // onto the disk; arranged by `plant`) or the run's original (a move off the disk; this happens by
        // itself when both disks were prepared the same way). Then undo takes the other disk's file for the
        // run's item. Seen on 2b5b775: onto the disk, the other disk's file goes to that disk's Trash; off
        // the disk, the run's file on the Mac goes to the Trash as "the leftover copy" and undo reports a
        // clean undo. Without a collision the same expectations must simply hold.
        let sameVolumeNumber = firstDisk.dev == now.dev
        let collided = sameVolumeNumber && (direction == .ontoTheDisk ? (wanted != 0 && planted == wanted) : (theirNumbers?.ino == originalInode))
        print("SWAP-NOTE \(fileSystem) \(direction): the numbers collide: \(collided) (the run's original had inode \(originalInode))")
        // Before 85fd7ee both of these failed whenever the numbers collided (AS-052). They must hold always.
        #expect(theirNow == theirs, "undo touched a file on a disk that was never part of the run")
        // Nothing of the run's may leave the Mac while the disk it belongs with is unplugged.
        #expect(direction == .ontoTheDisk || text(macSide) == bytes, "the run's file is gone from the Mac although the disk it came from is unplugged")
        // With another disk in place the step cannot be undone: it must be refused, in the preview too.
        #expect(undone.restored == 0 && preview.blocked.count == 1, "undo acted, or the preview promised an undo, with another disk at the place")
        if let theirNumbers, let after = numbers(onFirstDisk.path) { #expect(after.ino == theirNumbers.ino, "the other disk's file was replaced by another item") }
        if direction == .ontoTheDisk { #expect(text(source) == bytes || undone.restored == 0, "undo reported the original restored but it is not back") }
        #expect(Set(preview.blocked.keys) == Set(undone.skipped.map(\.id)), "the preview and the undo disagree about which steps cannot be undone")
        // Whatever happened, nothing may be destroyed: each file is at its place or in a Trash.
        let theirsSomewhere = !find(theirs, under: first.mount).isEmpty || !find(theirs, under: otherTrash).isEmpty
        let oursSomewhere = text(macSide) == bytes || !find(bytes, under: macTrash).isEmpty || !find(bytes, under: first.mount).isEmpty || !find(bytes, under: otherTrash).isEmpty
        #expect(theirsSomewhere, "the other disk's file is neither at its place nor in that disk's Trash")
        #expect(oursSomewhere, "the run's bytes are nowhere: not on the Mac, not in its Trash, not on the disk in place")
    }
}
