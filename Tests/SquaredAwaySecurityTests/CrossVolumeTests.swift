import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Cross-volume moves on real second volumes: sparse APFS disk images created and mounted inside the write jail's
// temp root (hdiutil, -nobrowse), detached on cleanup.
//
// NOTHING HERE MAY REACH THE USER'S REAL TRASH. The source side of every test lives on `TrashVolume.shared`, a
// disk image the test process owns, so "trash the original" lands in <that volume>/.Trashes/<uid>. (An earlier
// version kept the source on the boot volume and a 256 MB fixture file ended up in the owner's ~/.Trash.)
//
// Covers copy-verify-then-trash (invariant 4), disk full mid-copy, a read-only destination volume, and the
// destination volume vanishing mid-copy. The rule everywhere: the source is never removed before a verified
// copy exists, and nothing incomplete ever carries the final name.

final class DiskImage {
    let image: URL, mount: URL
    private(set) var attached = false

    init(in home: URL, megabytes: Int, readOnly: Bool = false) throws {
        // `hdiutil create` formats the image with newfs_apfs, and on 2026-11-28 that step went to sleep for good twice
        // on this Mac (once for 10 minutes in this suite, once for hours in another), hanging the whole run. So the
        // call has a time limit and the image is tried again under a new name. Every retry is printed.
        var made: URL?, failure = ""
        for attempt in 1...3 where made == nil {
            let candidate = home.appendingPathComponent("vol-\(UUID().uuidString.prefix(6)).sparseimage")
            do {
                try Self.hdiutil(["create", "-quiet", "-size", "\(megabytes)m", "-fs", "APFS", "-volname", "SquaredAwaySec",
                                  "-type", "SPARSE", candidate.path])
                made = candidate
            } catch {
                failure = "\(error)"
                print("note: disk image attempt \(attempt) of 3 failed (\(error))")
                try? FileManager.default.removeItem(at: candidate)
            }
        }
        guard let made else { throw SecError.setup("no disk image after 3 attempts: \(failure)") }
        image = made
        mount = home.appendingPathComponent("mnt-" + made.deletingPathExtension().lastPathComponent.dropFirst(4))
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try attach(readOnly: readOnly)
    }

    func attach(readOnly: Bool = false) throws {
        var args = ["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", mount.path]
        if readOnly { args.append("-readonly") }
        try Self.hdiutil(args + [image.path])
        attached = true
    }

    func detach(force: Bool = true) {
        guard attached else { return }
        _ = try? Self.hdiutil(["detach", "-quiet"] + (force ? ["-force"] : []) + [mount.path])
        attached = false
    }

    deinit { detach() }

    /// Runs hdiutil with a time limit. A call that is still running at the limit is stopped from the leaves up: its
    /// deepest helpers first (so hdiutil can clean up and exit by itself), then whatever is left.
    @discardableResult
    static func hdiutil(_ args: [String], timeout: TimeInterval = 90) throws -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline { usleep(50_000) }
        if p.isRunning {
            let tree = descendants(of: p.processIdentifier)
            for pid in tree.reversed() { kill(pid, SIGTERM) }
            let grace = Date().addingTimeInterval(15)
            while p.isRunning && Date() < grace { usleep(50_000) }
            if p.isRunning { for pid in tree.reversed() + [p.processIdentifier] { kill(pid, SIGKILL) } }
            p.waitUntilExit()
            throw SecError.setup("hdiutil \(args.first ?? "") did not finish in \(Int(timeout)) s and was stopped")
        }
        guard p.terminationStatus == 0 else { throw SecError.setup("hdiutil \(args.first ?? "") exited \(p.terminationStatus)") }
        return p.terminationStatus
    }

    /// Children, grandchildren and so on of `pid`, parents before children.
    private static func descendants(of pid: pid_t) -> [pid_t] {
        var found: [pid_t] = [], frontier = [pid]
        while let parent = frontier.popLast() {
            let p = Process(), out = Pipe()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
            p.arguments = ["-P", String(parent)]
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { continue }
            let text = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            p.waitUntilExit()
            let children = text.split(separator: "\n").compactMap { pid_t($0) }
            found += children; frontier += children
        }
        return found
    }
}

/// A Trash the tests own. One sparse APFS image per test process, mounted inside the jail's temp root. A fixture
/// created on it (`SecFixture(label, on: volume)`) trashes into <volume>/.Trashes/<uid>, never into ~/.Trash.
/// Every test whose PASSING path sends something to the Trash must use it, and is skipped when it cannot be made.
enum TrashVolume {
    static var keepAlive: DiskImage?

    static let shared: DiskImage? = {
        // A child process works inside its parent's fixture and never makes a volume of its own.
        guard !Env.isChild, FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil"),
              let root = try? TestTempRoot.url() else { return nil }
        let home = root.appendingPathComponent("SquaredAwaySec-volume-\(getpid())")
        guard (try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)) != nil,
              let image = try? DiskImage(in: home, megabytes: 1_024) else {
            print("note: hdiutil cannot create or mount a disk image here; tests that need a fixture-owned Trash are skipped")
            return nil
        }
        keepAlive = image
        atexit { TrashVolume.keepAlive?.detach() }
        return image
    }()

    static var available: Bool { shared != nil }

    /// True when `path` is inside the test-owned volume (so not in the user's real Trash).
    static func owns(_ path: String) -> Bool {
        guard let mount = shared?.mount.path else { return false }
        return path.hasPrefix(mount + "/")
    }
}

/// Source root on the test-owned volume plus a second granted root on a per-test destination image.
func twoVolumeFixture(_ label: String, megabytes: Int = 64) async throws -> (SecFixture, DiskImage, URL, SquaredAwayEngine) {
    let source = try #require(TrashVolume.shared)
    let f = try SecFixture(label, on: source)
    // The destination image lives on the boot volume, inside the jail's temp root, next to (not inside) the fixture.
    let imageHome = try TestTempRoot.url().appendingPathComponent("SquaredAwaySec-image-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: imageHome, withIntermediateDirectories: true)
    let img = try DiskImage(in: imageHome, megabytes: megabytes)
    f.cleanup.append { img.detach(); try? FileManager.default.removeItem(at: imageHome) }   // our own image folder
    let dest = img.mount.appendingPathComponent("dest", isDirectory: true)
    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    let e = try await f.live()
    try await e.roots.addRoot(dest)
    return (f, img, dest, e)
}

private func noFinalNameOrComplete(_ url: URL, expected: Data) -> Bool {
    guard let data = FileManager.default.contents(atPath: url.path) else { return true }   // absent is fine
    return data == expected                                                                 // present must be complete
}

@Suite("Durability: cross-volume", .enabled(if: SecurityRuntime.engineAvailable && TrashVolume.available), .serialized)
struct CrossVolumeTests {

    // The other half of AS-051 (the data-integrity lead, 18:03: the SAME disk comes back under another volume number
    // and undo no longer knows its copy). Here a DIFFERENT disk comes up in the same place. The journal knows the
    // copy of a cross-volume move by volume number and inode, and a probe on this Mac (18:36) showed two images
    // prepared by the same steps come up with the same volume number and the same inodes. So: move a file onto disk
    // A; take A away; put disk B in A's place, with a file of its OWN at the same path, given the same inode where
    // the file system allows it; then do what a user does, launch, add the folder again, undo. B's file is not the
    // copy this run made, and it must stay where it is. The safety property is asserted whether or not the numbers
    // collide in a given run; the note says whether they did, because only then was the sharp case exercised.
    @Test(.timeLimit(.minutes(5)))
    func undoAfterAnotherDiskCameUpInTheSamePlaceLeavesItsFileAlone() async throws {
        let (f, a, dest, e) = try await twoVolumeFixture("swapped-disk")
        let name = "moved.txt"
        let source = try f.file(name, "the user's file")
        let run = try await f.applyOps(e, [f.move(source, dest.appendingPathComponent(name))], roots: [f.root, dest])
        #expect(run.entries.first?.outcome == .done, "the move onto the first disk did not finish: \(run.entries.first?.message ?? "")")
        let copy = dest.appendingPathComponent(name)
        var onA = stat()
        try #require(lstat(copy.path, &onA) == 0, "fixture: no copy on the first disk")
        await e.roots.stopAccessingAll()

        // Disk A goes, disk B comes up at the same mount point: its own image, made here, removed with the fixture.
        a.detach()
        let second = a.image.deletingLastPathComponent().appendingPathComponent("vol-second.sparseimage")
        try DiskImage.hdiutil(["create", "-quiet", "-size", "64m", "-fs", "APFS", "-volname", "SquaredAwaySec", "-type", "SPARSE", second.path])
        try DiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", a.mount.path, second.path])
        defer { _ = try? DiskImage.hdiutil(["detach", "-quiet", "-force", a.mount.path]) }
        try f.fm.createDirectory(at: dest, withIntermediateDirectories: true)
        // B's own file at the same path. Inode numbers on a fresh volume go up one by one, so make files until one
        // has the number the copy had on A, and give that one the name; if the numbers are already past it, the
        // file simply gets whatever number comes.
        let theirs = dest.appendingPathComponent(name)
        var sameInode = false
        for i in 0..<64 {
            let candidate = dest.appendingPathComponent(".made-\(i)")
            try Data("the other disk's own file".utf8).write(to: candidate)
            var st = stat()
            guard lstat(candidate.path, &st) == 0 else { break }
            if st.st_ino >= onA.st_ino {
                try f.fm.moveItem(at: candidate, to: theirs)
                sameInode = st.st_ino == onA.st_ino
                break
            }
        }
        if !f.exists(theirs) { try Data("the other disk's own file".utf8).write(to: theirs) }
        var onB = stat()
        try #require(lstat(theirs.path, &onB) == 0, "fixture: no file on the second disk")
        let collide = onB.st_dev == onA.st_dev && onB.st_ino == onA.st_ino
        print("note: swapped disk: the copy on the first disk was volume \(onA.st_dev) inode \(onA.st_ino); the second disk's own file at the same path is volume \(onB.st_dev) inode \(onB.st_ino); same numbers: \(collide) (inode matched by construction: \(sameInode))")

        // The next launch. First as it comes up, then with the folder added again, as a user with the "same" stick would.
        let fresh = try f.engine()
        let restored = try await fresh.roots.restoreRoots()
        let stored = try #require(try await fresh.undoer.recentRuns(limit: 5).first { $0.id == run.id }, "the run is gone from the journal")
        func promised() async -> Int { (try? await fresh.undoer.undoPreview(for: stored)).map { p in p.entries.filter { p.blocked[$0.id] == nil }.count } ?? -1 }
        let before = await promised()
        let comesBack = restored.contains { $0.path == dest.path || $0.resolvingSymlinksInPath().path == dest.resolvingSymlinksInPath().path }
        try? await fresh.roots.addRoot(dest)
        let after = await promised()
        let report = try? await fresh.undoer.undo(stored)
        let step = try? await fresh.undoer.recentRuns(limit: 5).first { $0.id == run.id }?.entries.first
        let trash = a.mount.appendingPathComponent(".Trashes/\(getuid())")
        let inTheirTrash = ((try? f.fm.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.hasPrefix("moved") }
        print("note: swapped disk: the folder on the second disk came back as added by itself: \(comesBack); undo promised \(before) step(s) before it was added again and \(after) after; undo report: \(report.map { "\($0)" } ?? "threw"); the step is now \(step.map { "\($0.outcome)" } ?? "?") (\(step?.message ?? "no message")); the second disk's file still in place: \(f.exists(theirs)), content: \(f.content(theirs) ?? "gone"); in that disk's Trash: \(inTheirTrash); the original back at its place: \(f.content(source) ?? "no")")
        // Holds today and must keep holding: while the folder on the other disk has not been added again, undo offers nothing.
        #expect(before < 1 && !comesBack, "undo is offered on another disk although its folder was never added again (promised \(before))")
        // SEC-057 (Medium; the audit's AS-052, case A), found on 2b5b775, the engine tagged at 18:02: with the folder
        // added again, undo promised the step, sent the other disk's own file to that disk's Trash as "the copy",
        // restored the original and reported a clean undo. It showed only when volume number and inode collided, so
        // a run of this test says something about that fault only if its note reads "same numbers: true".
        // Fixed in 85fd7ee: an item is known by its volume's UUID and its inode, so nothing on another disk is taken for
        // the copy, and the step is refused with the reason instead of being marked undone.
        #expect(f.content(theirs) == "the other disk's own file",
                "undo took a file on ANOTHER disk for this run's copy (same place\(collide ? ", same volume number and inode" : "")) and moved it; it is \(inTheirTrash.isEmpty ? "not even in that disk's Trash" : "in that disk's Trash")")
        #expect(after < 1 && (report?.restored ?? 0) == 0,
                "undo was offered or carried out while another disk sits where the copy's disk was (promised \(after), restored \(report?.restored ?? -1))")
        #expect(step?.outcome != .undone, "the step reads undone although its copy is on a disk that is not there")
        await fresh.roots.stopAccessingAll()

        // The way back, which is also the AS-051 direction: the first disk returns, under whatever volume number it is
        // given. The step must still be there to undo, and now the undo is true: the copy leaves the disk and the
        // original is back at its place.
        _ = try? DiskImage.hdiutil(["detach", "-quiet", "-force", a.mount.path])
        try DiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", a.mount.path, a.image.path])
        var returned = stat()
        let copyIsThere = lstat(copy.path, &returned) == 0
        let back = try f.engine()
        _ = try await back.roots.restoreRoots()
        try? await back.roots.addRoot(dest)
        let kept = try #require(try await back.undoer.recentRuns(limit: 5).first { $0.id == run.id }, "the run is gone from the journal")
        let undone = try? await back.undoer.undo(kept)
        let last = try? await back.undoer.recentRuns(limit: 5).first { $0.id == run.id }?.entries.first
        print("note: swapped disk: the first disk is back (its copy there: \(copyIsThere), volume \(returned.st_dev) inode \(returned.st_ino)); undo report: \(undone.map { "\($0)" } ?? "threw"); the step is now \(last.map { "\($0.outcome)" } ?? "?") (\(last?.message ?? "no message")); copy still on the disk: \(f.exists(copy)); the original back at its place: \(f.content(source) ?? "no")")
        #expect(copyIsThere, "fixture: the first disk came back without the copy")
        #expect((undone?.restored ?? 0) == 1 && f.content(source) == "the user's file" && !f.exists(copy),
                "with its own disk back the step could not be undone: restored \(undone?.restored ?? -1), copy still there: \(f.exists(copy))")
        await back.roots.stopAccessingAll()
    }

    @Test(.timeLimit(.minutes(5)))
    func crossVolumeMoveCopiesVerifiesThenTrashesAndUndoRestores() async throws {
        let (f, _, dest, e) = try await twoVolumeFixture("xvol")
        let name = "xvol-\(UUID().uuidString.prefix(8)).bin"
        let bytes = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        let source = f.root.appendingPathComponent(name)
        try bytes.write(to: source)
        try setXattr(source.path, "com.squaredaway.sec.marker", Data("xattr survives".utf8))
        try setTags(source, ["SquaredAwaySecXvol"])
        let preview = try await e.planner.plan(manual: [.move(from: source, to: dest.appendingPathComponent(name))], roots: [f.root, dest])
        #expect(preview.items.first?.issues.contains(.crossVolume) == true, "cross-volume move not flagged in the preview")
        let run = try await e.applier.apply(preview, progress: { _ in })
        let entry = try #require(run.entries.first)
        #expect(entry.outcome == .done, "cross-volume move did not complete: \(entry.message ?? "")")
        let copy = dest.appendingPathComponent(name)
        #expect(FileManager.default.contents(atPath: copy.path) == bytes)
        #expect(xattrs(copy.path)["com.squaredaway.sec.marker"] == Data("xattr survives".utf8), "xattrs lost in the copy")
        #expect(tags(copy).contains("SquaredAwaySecXvol"), "Finder tags lost in the copy")
        #expect(!f.exists(source), "source still at its place after a done cross-volume move")
        let trashed = try #require(entry.sourceTrashPath, "the original's Trash location was not recorded")
        #expect(TrashVolume.owns(trashed), "the original went to a Trash the test does not own: \(trashed)")
        #expect(FileManager.default.contents(atPath: trashed) == bytes, "the original in the Trash is not intact")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(FileManager.default.contents(atPath: source.path) == bytes, "undo did not bring the original back")
    }

    // A FOLDER across volumes. Its path through the engine changed in 6b0791a: the top of the copy is made first (mode
    // 0700), each item is copied into it, and the folder's own attributes are copied last. Everything a user can see
    // must still arrive: names, bytes, link text, modes, extended attributes and Finder tags of the folder itself and of
    // everything in it, and the times of its files; and undo must bring exactly that back. Folder times are printed,
    // not required: a rename into a new parent may touch them, which is the system's doing.
    @Test(.timeLimit(.minutes(5)))
    func crossVolumeFolderMoveKeepsContentsModesAndAttributes() async throws {
        let (f, _, dest, e) = try await twoVolumeFixture("xfolder")
        let source = f.root.appendingPathComponent("album"), target = dest.appendingPathComponent("album")
        try f.file("album/a.txt", "alpha")
        try f.file("album/inner/b.bin", String(repeating: "b", count: 70_000))
        try f.dir("album/empty")
        _ = try f.link("album/link", to: "a.txt")
        try setXattr(source.path, "com.squaredaway.sec.folder", Data("on the folder".utf8))
        try setXattr(source.appendingPathComponent("inner/b.bin").path, "com.squaredaway.sec.file", Data("on the file".utf8))
        try setTags(source, ["SquaredAwaySecFolder"])
        let old = Date(timeIntervalSince1970: 1_600_000_000)
        for (i, relative) in ["a.txt", "inner/b.bin", "inner", "empty"].enumerated() {
            try f.fm.setAttributes([.modificationDate: old.addingTimeInterval(Double(i) * 3_600)], ofItemAtPath: source.appendingPathComponent(relative).path)
        }
        #expect(chmod(source.appendingPathComponent("a.txt").path, 0o640) == 0 && chmod(source.appendingPathComponent("inner").path, 0o700) == 0)
        #expect(chmod(source.path, 0o750) == 0)
        try f.fm.setAttributes([.modificationDate: old.addingTimeInterval(86_400)], ofItemAtPath: source.path)

        /// Links keep their kind and text; their own mode and time are not compared.
        func seen(_ url: URL, folderTimes: Bool = false) throws -> [String: SecEntry] {
            try f.snapshot(url, directoryMtimes: folderTimes).mapValues { entry in
                var entry = entry
                if entry.type == "link" { entry.mtime = nil; entry.mode = 0 }
                return entry
            }
        }
        let before = try seen(source), beforeWithTimes = try seen(source, folderTimes: true)
        #expect(before.count == 6 && before["."]?.mode == 0o750, "the fixture is not what this test thinks it is: \(before.keys.sorted())")

        let run = try await f.applyOps(e, [f.move(source, target)], roots: [f.root, dest])
        let entry = try #require(run.entries.first)
        #expect(entry.outcome == .done, "cross-volume move of a folder did not complete: \(entry.message ?? "")")
        #expect(!f.exists(source), "the folder is still at its place after a done cross-volume move")
        let lost = snapshotDiff(before, try seen(target))
        #expect(lost.isEmpty, "the folder did not arrive as it left:\n\(lost.joined(separator: "\n"))")
        let folderTimes = snapshotDiff(beforeWithTimes, try seen(target, folderTimes: true))
        print("note: cross-volume folder move: \(lost.count) differences in names, bytes, modes, attributes and file times; with folder times compared too: \(folderTimes.count)\(folderTimes.isEmpty ? "" : " (\(folderTimes.joined(separator: "; ")))")")
        let hidden = ((try? f.fm.contentsOfDirectory(atPath: dest.path)) ?? []).filter { $0.utf8.first == UInt8(ascii: ".") && $0 != ".DS_Store" }
        #expect(hidden.isEmpty, "a finished cross-volume folder move left something hidden in the destination: \(hidden)")
        let trashed = try #require(entry.sourceTrashPath, "the original's Trash location was not recorded")
        #expect(TrashVolume.owns(trashed), "the original went to a Trash the test does not own: \(trashed)")

        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1, "undo did not put the folder back: \(report)")
        #expect(f.exists(source) && !f.exists(target), "after undo the folder is not back at its place, or its copy is still at the destination")
        if f.exists(source) {
            let changed = snapshotDiff(before, try seen(source))
            #expect(changed.isEmpty, "undo brought back a folder that differs from the one that left:\n\(changed.joined(separator: "\n"))")
        }
    }

    // Disk full: the copy cannot complete. Source untouched; nothing incomplete under the final name.
    @Test(.timeLimit(.minutes(5)))
    func diskFullDuringCopyLeavesSourceAndNoFinalName() async throws {
        let (f, _, dest, e) = try await twoVolumeFixture("xfull", megabytes: 20)
        let name = "big.bin"
        let source = f.root.appendingPathComponent(name)
        let bytes = Data(repeating: 0xA7, count: 48 << 20)   // 48 MB into a 20 MB volume
        try bytes.write(to: source)
        _ = try? await f.applyOps(e, [.move(from: source, to: dest.appendingPathComponent(name))], roots: [f.root, dest])
        #expect(FileManager.default.contents(atPath: source.path) == bytes, "source changed or vanished after a failed copy")
        #expect(noFinalNameOrComplete(dest.appendingPathComponent(name), expected: bytes), "a partial copy carries the final name")
    }

    // Read-only destination volume: refused, source untouched.
    @Test(.timeLimit(.minutes(5)))
    func readOnlyDestinationVolumeIsRefused() async throws {
        let (f, img, dest, e) = try await twoVolumeFixture("xro")
        let source = try f.file("ro.txt", "stays")
        img.detach()
        try img.attach(readOnly: true)
        _ = try? await f.applyOps(e, [.move(from: source, to: dest.appendingPathComponent("ro.txt"))], roots: [f.root, dest])
        #expect(f.content(source) == "stays")
        #expect(!f.exists(dest.appendingPathComponent("ro.txt")))
    }

    // The destination volume is force-detached right after the move starts. Two outcomes are acceptable, and the
    // test checks whichever happened:
    //   A. the volume vanished mid-copy: the source is intact at its place;
    //   B. the machine was fast and the move finished first: the destination holds the complete bytes and the
    //      original sits, intact, in the test-owned Trash at the recorded location.
    // Never acceptable: the source gone without a complete copy, or a partial file under the final name.
    @Test(.timeLimit(.minutes(5)))
    func destinationUnmountedMidCopyNeverLosesSource() async throws {
        let (f, img, dest, e) = try await twoVolumeFixture("xgone", megabytes: 400)
        let name = "large.bin"
        let source = f.root.appendingPathComponent(name)
        let target = dest.appendingPathComponent(name)
        let bytes = Data(repeating: 0x5D, count: 256 << 20)
        try bytes.write(to: source)
        let preview = try await e.planner.plan(manual: [.move(from: source, to: target)], roots: [f.root, dest])
        let started = DispatchSemaphore(value: 0), flag = CancelFlag()
        let task = Task { try await e.applier.apply(preview) { _ in if flag.mark() { started.signal() } } }
        _ = started.wait(timeout: .now() + 30)
        usleep(20_000)               // just long enough for the copy to begin
        img.detach(force: true)
        let result = await task.result
        try img.attach()
        let sourceIntact = FileManager.default.contents(atPath: source.path) == bytes
        #expect(noFinalNameOrComplete(target, expected: bytes), "a partial copy carries the final name")
        if sourceIntact {
            print("note: destination vanished mid-copy; the source stayed intact (outcome A)")
        } else {
            print("note: the move finished before the detach took effect; checking the completed move (outcome B)")
            #expect(FileManager.default.contents(atPath: target.path) == bytes, "the source is gone and the destination is not complete")
            let run = try result.get()
            let entry = try #require(run.entries.first)
            let trashed = try #require(entry.sourceTrashPath, "the source is gone and no Trash location was recorded")
            #expect(TrashVolume.owns(trashed), "the original went to a Trash the test does not own: \(trashed)")
            #expect(FileManager.default.contents(atPath: trashed) == bytes, "the original in the Trash is not intact")
        }
    }
}

// Trash behavior whose PASSING path really trashes something: always on the test-owned volume.
@Suite("Engine: Trash on a test-owned volume", .enabled(if: SecurityRuntime.engineAvailable && TrashVolume.available), .serialized)
struct OwnedTrashTests {

    // SEC-006: trashing a matched symlink moves the link, never the target.
    @Test func symlinkedFileTrashMovesLinkOnly() async throws {
        let f = try SecFixture("linktrash", on: try #require(TrashVolume.shared)); let e = try await f.live()
        let secret = try f.file("secret-\(UUID().uuidString).pdf", "outside", in: f.outside)
        let link = try f.link("link-\(UUID().uuidString).pdf", to: secret.path)
        let preview = try await f.plan(e, .moveToTrash, [.extensionIn(["pdf"])])
        #expect(preview.items.count == 1)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(f.content(secret) == "outside", "the link target outside the root was moved")
        let done = try #require(run.entries.first { $0.outcome == .done }, "the link was not trashed: \(run.entries.map { $0.message ?? "" })")
        let to = try #require(done.toPath)
        #expect(TrashVolume.owns(to), "trashed into a Trash the test does not own: \(to)")
        #expect(f.isSymlink(URL(fileURLWithPath: to)), "the Trash holds the target, not the link")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(f.isSymlink(link))
    }

    // A regular file: trashed into the volume's own Trash, bytes intact, undo restores it by identity.
    @Test func trashedFileIsRecoverableAndUndoRestoresIt() async throws {
        let f = try SecFixture("trashfile", on: try #require(TrashVolume.shared)); let e = try await f.live()
        let source = try f.file("old-\(UUID().uuidString).log", "recoverable")
        try setTags(source, ["SquaredAwaySecKeep"])
        let run = try await f.applyOps(e, [.trash(url: source)])
        let done = try #require(run.entries.first { $0.outcome == .done })
        let to = try #require(done.toPath)
        #expect(TrashVolume.owns(to)); #expect(!f.exists(source))
        #expect(f.content(URL(fileURLWithPath: to)) == "recoverable")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(f.content(source) == "recoverable"); #expect(tags(source).contains("SquaredAwaySecKeep"))
    }

    // Undo sends folders the run created back to the Trash only when they are empty; a folder the user has since
    // put something in stays, with its new content.
    @Test func undoLeavesCreatedFolderThatIsNoLongerEmpty() async throws {
        let f = try SecFixture("createdfolder", on: try #require(TrashVolume.shared)); let e = try await f.live()
        let a = try f.file("a.txt", "A"), b = try f.file("b.txt", "B")
        let run = try await f.applyOps(e, [f.move(a, f.root.appendingPathComponent("new-one/a.txt")),
                                           f.move(b, f.root.appendingPathComponent("new-two/b.txt"))])
        #expect(run.entries.filter { $0.outcome == .done }.count == 2)
        let mine = try f.file("new-two/users-own.txt", "added after the run")
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 2)
        #expect(f.content(a) == "A"); #expect(f.content(b) == "B")
        #expect(!f.exists(f.root.appendingPathComponent("new-one")), "the empty folder the run created was left behind")
        #expect(f.content(mine) == "added after the run", "undo removed a folder the user had put a file in")
    }
}
