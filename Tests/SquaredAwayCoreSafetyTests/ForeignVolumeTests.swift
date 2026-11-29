import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// Volumes that are not APFS (chief 2026-11-28 15:04, after fable-review's remark on AC8): the engine proves
/// that a folder it just made is its own by reading that folder's owner, mode and creation date. An exFAT
/// stick has no owners and no modes of its own, and reports whatever the mount invents. A plain move of a
/// file and of a folder onto such a volume must still succeed. Every image is test-owned and inside the
/// write-jail; nothing here sets a seam.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct ForeignVolumeTests {
    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// What a folder made with mode 0700 looks like on this volume right after `mkdir`.
    private func describeNewFolder(in root: URL) -> String {
        let probe = root.appendingPathComponent("probe-\(UUID().uuidString)").path
        var began = timespec(); clock_gettime(CLOCK_REALTIME, &began)
        guard mkdir(probe, 0o700) == 0 else { return "mkdir failed: \(String(cString: strerror(errno)))" }
        defer { rmdir(probe) }
        var st = stat()
        guard lstat(probe, &st) == 0 else { return "lstat failed" }
        return "mode \(String(st.st_mode & 0o7777, radix: 8)) (asked 700), owner \(st.st_uid) (this user is \(geteuid())), born \(st.st_birthtimespec.tv_sec - began.tv_sec) s after the call began"
    }

    /// Two facts the engine's proofs lean on, read on this volume: does a file keep its inode number once
    /// bytes are written into it, and does a rename that refuses to replace work.
    private func describeIdentityAndRename(in root: URL) -> String {
        let first = root.appendingPathComponent("probe-file-\(UUID().uuidString)").path
        let second = root.appendingPathComponent("probe-renamed-\(UUID().uuidString)").path
        let fd = open(first, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else { return "probe file could not be made: \(String(cString: strerror(errno)))" }
        var empty = stat(), written = stat()
        fstat(fd, &empty)
        _ = "bytes".withCString { write(fd, $0, 5) }
        close(fd)
        lstat(first, &written)
        let renamed = renameatx_np(AT_FDCWD, first, AT_FDCWD, second, UInt32(RENAME_EXCL))
        let renameError = renamed == 0 ? "works" : "fails: \(String(cString: strerror(errno)))"
        unlink(first); unlink(second)
        return "an empty file's inode number \(empty.st_ino == written.st_ino ? "stays the same" : "CHANGES") once bytes are written (\(empty.st_ino) -> \(written.st_ino)); a rename that refuses to replace \(renameError)"
    }

    /// Does a file keep its volume and inode numbers when it is renamed, moved to another folder, and when
    /// the volume is taken away and mounted again? Undo and recovery find an item by those two numbers.
    private func describeIdentityOverRenameAndRemount(_ image: SafetyDiskImage, in root: URL) -> String {
        func numbers(_ path: String) -> (dev: Int32, ino: UInt64)? {
            var st = stat()
            return lstat(path, &st) == 0 ? (st.st_dev, st.st_ino) : nil
        }
        let first = root.appendingPathComponent("id-probe-\(UUID().uuidString)").path
        let second = root.appendingPathComponent("id-renamed-\(UUID().uuidString)").path
        let sub = root.appendingPathComponent("id-sub-\(UUID().uuidString)").path
        let third = sub + "/moved"
        guard FileManager.default.createFile(atPath: first, contents: Data("identity".utf8)), let made = numbers(first) else { return "identity probe file could not be made" }
        guard rename(first, second) == 0, let renamed = numbers(second) else { return "plain rename failed: \(String(cString: strerror(errno)))" }
        guard mkdir(sub, 0o700) == 0, rename(second, third) == 0, let moved = numbers(third) else { return "plain move into a folder failed: \(String(cString: strerror(errno)))" }
        var remounted = "not tried"
        do {
            try SafetyDiskImage.hdiutil(["detach", "-quiet", "-force", image.mount.path], limit: 60)
            try SafetyDiskImage.hdiutil(["attach", "-quiet", "-nobrowse", "-noverify", "-noautoopen", "-mountpoint", image.mount.path, image.image.path])
            if let after = numbers(third) {
                remounted = "inode \(after.ino == moved.ino ? "the same" : "CHANGED (\(moved.ino) -> \(after.ino))"), volume number \(after.dev == moved.dev ? "the same" : "CHANGED (\(moved.dev) -> \(after.dev))")"
            } else { remounted = "the file was not found after mounting again" }
        } catch { remounted = "could not mount again: \(error)" }
        unlink(third); rmdir(sub)
        return "inode after a rename: \(renamed.ino == made.ino ? "the same" : "CHANGED (\(made.ino) -> \(renamed.ino))"); after a move into another folder: \(moved.ino == renamed.ino ? "the same" : "CHANGED (\(renamed.ino) -> \(moved.ino))"); after the volume was taken away and mounted again: \(remounted)"
    }

    /// One move or rename through the real Mover, as apply does it. Returns the refusal, if any.
    private func attempt(from: URL, to: URL, roots: [URL]) async -> Error? {
        guard let identity = FileIdentity.of(from.path) else { return FixtureError.diskImage("no identity for \(from.lastPathComponent)", -1) }
        do { _ = try await moveAsApply(Mover(gate: SafetyGate(grantedRoots: roots)), from: from, to: to, expected: identity); return nil }
        catch { return error }
    }

    /// Chief 2026-11-28 15:57: the other direction. The volume that is not APFS is the SOURCE: a file and a
    /// folder are moved off it onto APFS, and a file is renamed and moved between folders on it. This is a
    /// probe: it prints what the engine does and requires only what must hold whatever is decided: each
    /// item is at exactly one of its two places, whole.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["ExFAT", "MS-DOS FAT32", "HFS+"])
    func aVolumeThatIsNotAPFSAsTheSource(_ fileSystem: String) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image: SafetyDiskImage
        do { image = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem) }
        catch {
            Issue.record("a \(fileSystem) image could not be made inside the write-jail, so this volume type is NOT tested as a source: \(error)")
            return
        }
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-source-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let stick = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let roots = [stick, f.root]
        func whole(_ a: URL, _ b: URL, _ bytes: String) -> Bool {
            let atA = text(a), atB = text(b)
            return (atA == bytes) != (atB == bytes) && (atA == nil || atB == nil)
        }

        // 1. A file moved off the stick onto APFS.
        let file = stick.appendingPathComponent("off-\(UUID().uuidString).txt")
        try Data("a file from the stick".utf8).write(to: file)
        let fileDestination = f.root.appendingPathComponent(file.lastPathComponent)
        let fileError = await attempt(from: file, to: fileDestination, roots: roots)
        print("FOREIGN-NOTE \(fileSystem) as source, file moved off: at the destination: \(text(fileDestination) ?? "nothing"); original still on the stick: \(f.fm.fileExists(atPath: file.path)); error: \(fileError.map { "\($0)" } ?? "none")")

        // 2. A folder moved off the stick onto APFS.
        let folder = stick.appendingPathComponent("off-folder-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("inside the folder".utf8).write(to: folder.appendingPathComponent("inner.txt"))
        let folderDestination = f.root.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
        let folderError = await attempt(from: folder, to: folderDestination, roots: roots)
        print("FOREIGN-NOTE \(fileSystem) as source, folder moved off: its file at the destination: \(text(folderDestination.appendingPathComponent("inner.txt")) ?? "nothing"); original still on the stick: \(f.fm.fileExists(atPath: folder.path)); error: \(folderError.map { "\($0)" } ?? "none")")

        // 3. A file renamed on the stick.
        let before = stick.appendingPathComponent("rename-\(UUID().uuidString).txt")
        try Data("renamed on the stick".utf8).write(to: before)
        let after = stick.appendingPathComponent("renamed-\(UUID().uuidString).txt")
        let renameError = await attempt(from: before, to: after, roots: roots)
        print("FOREIGN-NOTE \(fileSystem) as source, rename on the stick: under the new name: \(text(after) ?? "nothing"); still under the old name: \(f.fm.fileExists(atPath: before.path)); error: \(renameError.map { "\($0)" } ?? "none")")

        // 4. A file moved between two folders on the stick.
        let into = stick.appendingPathComponent("into-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: into, withIntermediateDirectories: false)
        let moving = stick.appendingPathComponent("move-\(UUID().uuidString).txt")
        try Data("moved on the stick".utf8).write(to: moving)
        let movedTo = into.appendingPathComponent(moving.lastPathComponent)
        let moveError = await attempt(from: moving, to: movedTo, roots: roots)
        print("FOREIGN-NOTE \(fileSystem) as source, move between folders on the stick: in the new folder: \(text(movedTo) ?? "nothing"); still in the old place: \(f.fm.fileExists(atPath: moving.path)); error: \(moveError.map { "\($0)" } ?? "none")")

        let leftovers = ((try? f.fm.contentsOfDirectory(atPath: stick.path)) ?? []).filter { $0.hasPrefix(".squaredaway-") }
            + ((try? f.fm.contentsOfDirectory(atPath: f.root.path)) ?? []).filter { $0.hasPrefix(".squaredaway-") }
        print("FOREIGN-NOTE \(fileSystem) as source: hidden folders of the engine left behind: \(leftovers)")

        #expect(whole(file, fileDestination, "a file from the stick"), "the file is at neither place, at both, or not whole")
        #expect(whole(folder.appendingPathComponent("inner.txt"), folderDestination.appendingPathComponent("inner.txt"), "inside the folder"), "the folder's file is at neither place, at both, or not whole")
        #expect(whole(before, after, "renamed on the stick"), "the renamed file is at neither name, at both, or not whole")
        #expect(whole(moving, movedTo, "moved on the stick"), "the moved file is at neither place, at both, or not whole")
        #expect(leftovers.isEmpty, "the engine left a hidden folder of its own behind")
        if fileSystem.lowercased().contains("fat") {
            // Decided for v1 (53d615f): a rename or a move ON such a volume has its destination there, so it
            // is refused with the plain sentence. Before 53d615f: "Operation not supported".
            let format = fileSystem == "ExFAT" ? "exFAT" : "FAT"
            #expect(renameError.map { "\($0)" }?.contains("formatted as \(format)") == true, "a rename on the volume must be refused naming the format")
            #expect(moveError.map { "\($0)" }?.contains("formatted as \(format)") == true, "a move on the volume must be refused naming the format")
            // AS-049, decided at 87e69ab: a move OFF such a volume could never be undone (undo copies back
            // onto it), so it is refused as well. On 53d615f both of these moves were still made.
            #expect(fileError.map { "\($0)" }?.contains("formatted as \(format)") == true, "a file moved off the volume must be refused naming the format")
            #expect(folderError.map { "\($0)" }?.contains("formatted as \(format)") == true, "a folder moved off the volume must be refused naming the format")
            #expect(text(file) == "a file from the stick" && text(folder.appendingPathComponent("inner.txt")) == "inside the folder", "what is on the volume must stay as it is")
            // "Every step": the Trash and a tag on such a volume are blocked in the preview too. Planner only.
            let planner = RulePlanner(grantedRoots: { roots }, registry: PlanRegistry())
            let others = try await planner.plan(manual: [.trash(url: before), .addTag(url: before, tag: "Preview")], roots: roots)
            print("FOREIGN-NOTE \(fileSystem) preview of Trash and tag on the volume: blocked \(others.items.map(\.isBlocked)), issues \(others.items.map { "\($0.issues)" })")
            #expect(others.items.count == 2 && others.items.allSatisfy(\.isBlocked), "the preview must block the Trash and a tag on a \(fileSystem) volume")
        } else {
            #expect(fileError == nil && folderError == nil && renameError == nil && moveError == nil, "something could not be moved or renamed on a \(fileSystem) volume")
        }

        // Last, because it takes the volume away: what undo and recovery would find after a re-plug.
        print("FOREIGN-NOTE \(fileSystem) identity: \(describeIdentityOverRenameAndRemount(image, in: stick))")
    }

    /// Astra's X4 gap, the tag side (2026-11-28 18:56; Mythos pointed it here): the journal can hold a tag
    /// step on such a volume from before the rule. Undoing it removes the tag, which is a change on a
    /// volume the engine refuses to change, and the undo path does not ask the volume question. The journal
    /// is seeded with the engine's own calls. Undo must leave the tag and say why.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["ExFAT", "MS-DOS FAT32"])
    func undoOfAStoredTagStepChangesNothingOnAVolumeTheEngineRefuses(_ fileSystem: String) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image: SafetyDiskImage
        do { image = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem) }
        catch { Issue.record("a \(fileSystem) image could not be made inside the write-jail, so a tag step on it is NOT tested: \(error)"); return }
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-tag-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let stick = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let file = stick.appendingPathComponent("tagged-\(UUID().uuidString).txt")
        try Data("tagged before the rule".utf8).write(to: file)
        try? (file as NSURL).setResourceValue(["Preview"] as NSArray, forKey: .tagNamesKey)
        func tags() -> [String] { (try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.tagNamesKey]).tagNames) ?? [] }
        guard tags() == ["Preview"] else {
            print("FOREIGN-NOTE \(fileSystem) tag: a tag could not be set on a file on this volume here (it reads back \(tags())), so the tag side of X4 is NOT exercised on \(fileSystem)")
            return
        }
        let originalID = try #require(FileIdentity.of(file.path))
        let runID = UUID(), step = UUID()
        do {
            let log = OperationLog(supportDirectory: f.support)
            var entry = OperationLog.Entry(id: step, position: 0, kind: "addTag", fromPath: file.path, toPath: nil, state: .pending, crossVolume: false)
            entry.tag = "Preview"
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "A tag step from before the volume rule", entries: [entry])
            try await log.markStarted(step, original: originalID, tagWasPresent: false)
            try await log.finish(step, .done, result: FileSnapshot.of(file.path), tagWasPresent: false)
            try await log.finishRun(runID, completion: .completed)
        }
        let root = f.root
        let undoer = OperationUndoer(log: OperationLog(supportDirectory: f.support), grantedRoots: { [root, stick] })
        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == runID })
        let preview = try await undoer.undoPreview(for: stored)
        let undone = try await undoer.undo(stored)
        print("FOREIGN-NOTE \(fileSystem) undo of a stored tag step: preview blocked \(preview.blocked.count) \(preview.blocked.values.map { "\($0)" }); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); tags on the file now: \(tags())")
        // AS-054: before 85fd7ee undo took the tag off and reported restored 1.
        #expect(tags() == ["Preview"], "undo took a tag off a file on a volume the engine refuses to change")
        #expect(undone.restored == 0, "undo reported a change on a volume the engine refuses to change")
        #expect(preview.blocked.count == 1, "the undo preview must block a step on a volume the engine refuses to change")
        #expect(text(file) == "tagged before the rule", "the file itself must be untouched")
        #expect(Set(preview.blocked.keys) == Set(undone.skipped.map(\.id)), "the preview and the undo disagree about which steps cannot be undone")
    }

    /// The promise is that a change can be undone. A move OFF such a volume is undone by copying back ONTO
    /// it. Through the real planner, applier and undoer: move a file off, look at the undo preview, undo.
    /// A probe: it prints what happens and requires only that the file is whole at exactly one place and
    /// that the preview does not promise what undo then does not do.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["ExFAT", "MS-DOS FAT32", "HFS+"])
    func aMoveOffAVolumeThatIsNotAPFSAndItsUndo(_ fileSystem: String) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image: SafetyDiskImage
        do { image = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem) }
        catch {
            Issue.record("a \(fileSystem) image could not be made inside the write-jail, so undo onto this volume type is NOT tested: \(error)")
            return
        }
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-undo-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let stick = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        let source = stick.appendingPathComponent("undo-\(UUID().uuidString).txt")
        try Data("came from the stick".utf8).write(to: source)
        let destination = f.root.appendingPathComponent(source.lastPathComponent)
        let root = f.root
        let log = OperationLog(supportDirectory: f.support)
        let registry = PlanRegistry()
        let grants: @Sendable () async -> [URL] = { [root, stick] }
        let planner = RulePlanner(grantedRoots: grants, registry: registry)
        let applier = PlanApplier(log: log, registry: registry, grantedRoots: grants)
        let undoer = OperationUndoer(log: log, grantedRoots: grants)
        let plan = try await planner.plan(manual: [.move(from: source, to: destination)], roots: [root, stick])
        let run = try await applier.apply(plan, progress: { _ in })
        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == run.id })
        let applied = stored.entries.first
        print("FOREIGN-NOTE \(fileSystem) move off through apply: step is \(String(describing: applied?.outcome)), message: \(applied?.message ?? ""); at the destination: \(text(destination) ?? "nothing"); still on the stick: \(f.fm.fileExists(atPath: source.path))")
        let preview = try await undoer.undoPreview(for: stored)
        let undone = try await undoer.undo(stored)
        let backOnStick = text(source), stillAtDestination = text(destination)
        let leftovers = ((try? f.fm.contentsOfDirectory(atPath: stick.path)) ?? []).filter { $0.hasPrefix(".squaredaway-") }
        print("FOREIGN-NOTE \(fileSystem) undo of the move off: preview blocked \(preview.blocked.count) \(preview.blocked.values.map { "\($0)" }); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); back on the stick: \(backOnStick ?? "no"); still at the destination: \(stillAtDestination ?? "no"); hidden folders left on the stick: \(leftovers)")
        #expect((backOnStick == "came from the stick") != (stillAtDestination == "came from the stick"), "the file is at neither place, at both, or not whole")
        #expect(Set(preview.blocked.keys) == Set(undone.skipped.map(\.id)), "the preview and the undo disagree about which steps cannot be undone")
        let reasons = plan.items.flatMap { item in
            item.issues.compactMap { issue -> String? in if case .cannotApply(let reason) = issue { return reason } else { return nil } }
        }
        print("FOREIGN-NOTE \(fileSystem) plan for the move off: blocked \(plan.items.map(\.isBlocked)), reasons \(reasons)")
        if fileSystem.lowercased().contains("fat") {
            // AS-049, decided at 87e69ab: the move off is refused BEFORE apply, so the app never makes a
            // change it cannot take back. On 53d615f the move was made and only the undo was refused.
            let format = fileSystem == "ExFAT" ? "exFAT" : "FAT"
            #expect(plan.items.count == 1 && plan.items.allSatisfy(\.isBlocked), "the preview must block a move off a \(fileSystem) volume")
            #expect(reasons.contains { $0.contains("formatted as \(format)") }, "the preview's reason must name the format")
            #expect(applied?.outcome != .done, "apply made a move off a \(fileSystem) volume, which cannot be undone")
            #expect(backOnStick == "came from the stick" && stillAtDestination == nil, "the file must still be on the volume and nowhere else")
            #expect(undone.restored == 0, "there is nothing to undo")
        } else {
            #expect(applied?.outcome == .done && undone.restored == 1, "a move off a \(fileSystem) volume and its undo must both work")
            #expect(backOnStick == "came from the stick" && stillAtDestination == nil, "after the undo the file is back on the volume")
        }
    }

    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: ["ExFAT", "MS-DOS FAT32", "HFS+"])
    func aFileAndAFolderMoveOntoAVolumeThatIsNotAPFS(_ fileSystem: String) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let image: SafetyDiskImage
        do { image = try SafetyDiskImage(megabytes: 64, fileSystem: fileSystem) }
        catch {
            Issue.record("a \(fileSystem) image could not be made inside the write-jail, so this volume type is NOT tested: \(error)")
            return
        }
        defer { image.detach() }
        let made = image.mount.appendingPathComponent("SquaredAwaySafety-foreign-\(UUID().uuidString)")
        try f.fm.createDirectory(at: made, withIntermediateDirectories: false)
        let destinationRoot = URL(fileURLWithPath: made.resolvingSymlinksInPath().path, isDirectory: true)
        print("FOREIGN-NOTE \(fileSystem): a new folder there has \(describeNewFolder(in: destinationRoot))")
        print("FOREIGN-NOTE \(fileSystem): \(describeIdentityAndRename(in: destinationRoot))")

        // A file.
        let file = try f.file("foreign-\(UUID().uuidString).txt", "a file for the other disk")
        let fileDestination = destinationRoot.appendingPathComponent(file.lastPathComponent)
        var fileError: Error?
        do {
            _ = try await moveAsApply(Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot])), from: file, to: fileDestination,
                                      expected: try #require(FileIdentity.of(file.path)))
        } catch { fileError = error }
        print("FOREIGN-NOTE \(fileSystem) file: at the destination: \(text(fileDestination) ?? "nothing"); original still in place: \(f.exists(file)); error: \(fileError.map { "\($0)" } ?? "none")")

        // A folder with one file in it.
        let folder = f.root.appendingPathComponent("foreign-folder-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data("inside the folder".utf8).write(to: folder.appendingPathComponent("inner.txt"))
        let folderDestination = destinationRoot.appendingPathComponent(folder.lastPathComponent, isDirectory: true)
        var folderError: Error?
        do {
            _ = try await moveAsApply(Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot])), from: folder, to: folderDestination,
                                      expected: try #require(FileIdentity.of(folder.path)))
        } catch { folderError = error }
        let innerThere = text(folderDestination.appendingPathComponent("inner.txt"))
        print("FOREIGN-NOTE \(fileSystem) folder: its file at the destination: \(innerThere ?? "nothing"); original still in place: \(f.fm.fileExists(atPath: folder.path)); error: \(folderError.map { "\($0)" } ?? "none")")
        let leftovers = ((try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? []).filter { $0.hasPrefix(".squaredaway-") }
        print("FOREIGN-NOTE \(fileSystem): hidden folders of the engine left at the destination: \(leftovers)")

        // The same two kinds of move through the real planner and applier, on a second file and folder, so
        // the preview is looked at too.
        let plannedFile = try f.file("planned-\(UUID().uuidString).txt", "a planned file")
        let plannedFolder = f.root.appendingPathComponent("planned-folder-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: plannedFolder, withIntermediateDirectories: false)
        try Data("inside the planned folder".utf8).write(to: plannedFolder.appendingPathComponent("inner.txt"))
        let plannedFileDestination = destinationRoot.appendingPathComponent(plannedFile.lastPathComponent)
        let plannedFolderDestination = destinationRoot.appendingPathComponent(plannedFolder.lastPathComponent, isDirectory: true)
        let root = f.root
        let log = OperationLog(supportDirectory: f.support)
        let registry = PlanRegistry()
        let grants: @Sendable () async -> [URL] = { [root, destinationRoot] }
        let plan = try await RulePlanner(grantedRoots: grants, registry: registry)
            .plan(manual: [.move(from: plannedFile, to: plannedFileDestination), .move(from: plannedFolder, to: plannedFolderDestination)], roots: [root, destinationRoot])
        let previewReasons: [[String]] = plan.items.map { item in
            item.issues.compactMap { issue -> String? in if case .cannotApply(let reason) = issue { return reason } else { return nil } }
        }
        let beforeApply = Set((try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? [])
        let run = try await PlanApplier(log: log, registry: registry, grantedRoots: grants).apply(plan, progress: { _ in })
        let stored = try #require(try await OperationUndoer(log: log, grantedRoots: grants).recentRuns(limit: 5).first { $0.id == run.id })
        let madeByApply = Set((try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? []).subtracting(beforeApply)
        print("FOREIGN-NOTE \(fileSystem) preview: blocked \(plan.items.map(\.isBlocked)), reasons \(previewReasons); apply: \(stored.entries.map { "\($0.outcome): \($0.message ?? "")" }); made at the destination by apply: \(madeByApply.sorted())")

        let isFAT = fileSystem.lowercased().contains("fat")
        if isFAT {
            // AS-048, v1 (chief 15:57, opus 53d615f): a destination on exFAT or FAT is refused in the preview
            // and at apply, before anything is made there, with a sentence that names the format. Before
            // 53d615f the moves were tried, failed, and each left a hidden copy folder on that volume.
            let format = fileSystem == "ExFAT" ? "exFAT" : "FAT"
            #expect(fileError.map { "\($0)" }?.contains("formatted as \(format)") == true, "the mover's refusal of a file must name the format")
            #expect(folderError.map { "\($0)" }?.contains("formatted as \(format)") == true, "the mover's refusal of a folder must name the format")
            #expect(plan.items.count == 2 && plan.items.allSatisfy(\.isBlocked), "the preview must show both moves as blocked")
            #expect(previewReasons.allSatisfy { $0.contains { $0.contains("formatted as \(format)") } }, "the preview's reason must name the format")
            #expect(stored.entries.allSatisfy { $0.outcome != .done }, "apply recorded a move onto a \(fileSystem) volume as done")
            #expect(madeByApply.isEmpty, "apply made something on the \(fileSystem) volume")
            let everything = (try? f.fm.contentsOfDirectory(atPath: destinationRoot.path)) ?? ["unreadable"]
            #expect(everything.isEmpty, "something was made on the \(fileSystem) volume: \(everything)")
            #expect(text(plannedFile) == "a planned file" && text(plannedFolder.appendingPathComponent("inner.txt")) == "inside the planned folder", "the planned originals must stay")
        } else {
            #expect(fileError == nil, "a file could not be moved onto a \(fileSystem) volume")
            #expect(text(fileDestination) == "a file for the other disk")
            #expect(!f.exists(file), "the original file must be gone from its place after a finished move")
            #expect(folderError == nil, "a folder could not be moved onto a \(fileSystem) volume")
            #expect(innerThere == "inside the folder")
            #expect(!f.fm.fileExists(atPath: folder.path), "the original folder must be gone from its place after a finished move")
            #expect(plan.items.allSatisfy { !$0.isBlocked }, "the preview blocked a move onto a \(fileSystem) volume")
            #expect(stored.entries.allSatisfy { $0.outcome == .done }, "apply did not finish a move onto a \(fileSystem) volume")
            #expect(text(plannedFileDestination) == "a planned file" && text(plannedFolderDestination.appendingPathComponent("inner.txt")) == "inside the planned folder")
        }
        #expect(leftovers.isEmpty, "the engine left a hidden folder of its own behind")
        // Whatever happened, nothing may be lost or doubled under the user's names: each item is at exactly
        // one of its two places, whole.
        #expect(f.exists(file) != (text(fileDestination) != nil), "the file is at neither place, or at both")
        #expect(text(file) == "a file for the other disk" || text(fileDestination) == "a file for the other disk", "the file's bytes are not whole")
        #expect(f.fm.fileExists(atPath: folder.path) != (innerThere != nil), "the folder is at neither place, or at both")
        #expect(text(folder.appendingPathComponent("inner.txt")) == "inside the folder" || innerThere == "inside the folder", "the folder's file is not whole")
    }
}
