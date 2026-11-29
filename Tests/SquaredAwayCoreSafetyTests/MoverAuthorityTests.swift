import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// Astra's class review (2026-11-28 09:24), cases R6 to R10: after its last pause and before it acts,
/// does the mover still have authority over the exact object it is about to act on? Each test drives
/// the real `Mover` through its own hooks (the places where apply writes the journal), so the change
/// that "someone else" makes happens at a known point and no timing is involved. Everything is in the
/// fixture or on test-owned disk images; nothing reaches the owner's Trash.
// T2: this suite sets engine test seams (`UserFiles.betweenFileCreateAndIdentity`, `betweenFolderCreateAndOpen`,
// `betweenLinkCopyAndIdentity`), so it is nested in the one serialized parent that holds every seam-setting suite.
extension ChokePointSeamSuites {
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct MoverAuthorityTests {
    private func secondVolume() throws -> (SafetyDiskImage, URL) {
        let image = try SafetyDiskImage(megabytes: 64)
        let root = image.mount.appendingPathComponent("SquaredAwaySafety-authority-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return (image, URL(fileURLWithPath: root.resolvingSymlinksInPath().path, isDirectory: true))
    }

    private func text(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    // MARK: R7, the temporary copy

    /// R7a: the copy is verified under its temporary name, then the journal is written, then the copy is
    /// given its real name. If something else sits at the temporary name by then, it must not be published
    /// as the moved file, and the original must not go to the Trash on the strength of a copy that is gone.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aTempReplacedAfterVerificationIsNotPublished() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("r7a-\(UUID().uuidString).txt", "the verified original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let held = image.mount.appendingPathComponent("held-\(UUID().uuidString)")
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let temp = Mutex<String?>(nil)
        mover.onStart = { path, _ in temp.set(path) }
        // Since 38bda54 the temporary place is a hidden folder of the mover's own and the copy sits inside
        // it under the destination's name. The copy, not the folder, is what gets replaced here.
        let name = destination.lastPathComponent
        let replacedAt = Mutex<String?>(nil)
        mover.onCopied = { _ in
            guard let t = temp.get() else { return }
            let copy = t + "/" + name
            guard rename(copy, held.path) == 0 else { return }
            if (try? Data("REPLACEMENT".utf8).write(to: URL(fileURLWithPath: copy))) != nil { replacedAt.set(copy) }
        }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let published = text(destination), originalStill = f.exists(source)
        print("AUTHORITY-NOTE R7a: at the destination name: \(published ?? "nothing"); original still in place: \(originalStill); verified copy parked: \(text(held) ?? "gone"); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        let replacement = try #require(replacedAt.get(), "precondition: the hook put the replacement in place")
        print("AUTHORITY-NOTE R7a: replacement still where it was put: \(text(URL(fileURLWithPath: replacement)) ?? "gone")")
        // AS-030: before 4af37b7 the replacement got the destination name and the original was trashed.
        #expect(published != "REPLACEMENT", "a file that was never verified got the destination name")
        #expect(originalStill, "the original went to the Trash although the verified copy was not what got its name")
        // Astra, 09:30: a fix that refuses to publish must not then clean the replacement away either.
        // Between 4af37b7 and 5f75484 the cleanup sent the copy folder to the Trash with that file in it.
        #expect(text(URL(fileURLWithPath: replacement)) == "REPLACEMENT", "the file someone else put there was removed by the cleanup")
        // Since 53d615f the sentence is the narrowed claim: what the folder holds is not PROVED to be only
        // this step's own copy (before: "holds something this step did not put there").
        #expect(thrown.map { "\($0)" }?.contains("holds something that is not proved to be only this step") == true,
                "the refusal must say why the copy folder was left")
        #expect(text(held) == "the verified original")
    }

    // MARK: AC7 (Astra, 2026-11-28 14:12): the file made for the copy is known by what was made, not by its name

    /// The engine makes an empty file for the copy and journals its identity. If another file takes that
    /// name right after the creation, the engine must still know its OWN file: the other file is never
    /// written to, never given the destination name and never sent to the Trash, and the original stays.
    /// The swap is made through opus's test seam between the creation and the identity read, for THIS
    /// fixture only and once; other tests' file creations pass through untouched.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aFileThatTookTheNameOfTheNewCopyFileIsNeverWrittenPublishedOrTrashed() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let original = "the verified original", fixture = "not the engine's file"   // same size, other bytes
        try #require(fixture.utf8.count == original.utf8.count)
        let source = try f.file("ac7-\(UUID().uuidString).txt", original)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let held = image.mount.appendingPathComponent("held-\(UUID().uuidString)")
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let temp = Mutex<String?>(nil)
        mover.onStart = { path, _ in temp.set(path) }
        let journaledTarget = Mutex<FileIdentity?>(nil)
        mover.onCopyTarget = { identity in journaledTarget.set(identity) }
        let name = destination.lastPathComponent
        let swappedAt = Mutex<String?>(nil), once = NSLock()
        UserFiles.betweenFileCreateAndIdentity = {
            once.lock(); defer { once.unlock() }
            guard swappedAt.get() == nil, let t = temp.get() else { return }
            let made = t + "/" + name
            guard rename(made, held.path) == 0 else { return }        // park the engine's new empty file
            if (try? Data(fixture.utf8).write(to: URL(fileURLWithPath: made))) != nil { swappedAt.set(made) }
        }
        defer { UserFiles.betweenFileCreateAndIdentity = nil }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        UserFiles.betweenFileCreateAndIdentity = nil
        let swapped = try #require(swappedAt.get(), "precondition: the seam put the other file at the new file's name")
        let other = URL(fileURLWithPath: swapped)
        let otherID = FileIdentity.of(swapped), parkedID = FileIdentity.of(held.path)
        let target = journaledTarget.get()
        var targetIsOwn: Bool?, targetIsOther: Bool?
        if let target, let parkedID { targetIsOwn = target.isSameItem(parkedID) }
        if let target, let otherID { targetIsOther = target.isSameItem(otherID) }
        let parkedBytes = (try? Data(contentsOf: held).count) ?? -1
        let atDestination = text(destination), otherNow = text(other), sourceNow = text(source)
        print("AUTHORITY-NOTE AC7: other file now: \(otherNow ?? "gone"); at the destination name: \(atDestination ?? "nothing"); original: \(sourceNow ?? "gone"); the engine's parked file holds \(parkedBytes) bytes; journaled target is the engine's own file: \(String(describing: targetIsOwn)), is the other file: \(String(describing: targetIsOther)); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(otherNow == fixture, "the file someone else put there was written to, moved or trashed")
        #expect(atDestination == nil, "nothing may get the destination name when the copy file is not the engine's")
        #expect(sourceNow == original, "the original must stay")
        #expect(thrown != nil, "the move must be refused, not reported as done")
        #expect(targetIsOther != true, "the journal names the other file as this run's copy")
        #expect(targetIsOwn == true, "the journaled copy must be the file the engine made")
    }

    // MARK: AC8 (fable-review and Mythos, 2026-11-28 14:39): a folder the engine made is known by what was made

    /// AC8, the copy folder itself: the engine makes its hidden folder and then opens it by name. If someone
    /// else's folder stands at that name by then, it must not be used: nothing is copied into it, it is not
    /// sent to the Trash, and the original stays. Two kinds: a folder with a file in it, and an empty folder
    /// that is older than this step. (An empty folder made in that same instant cannot be told from the
    /// engine's own and holds nothing of anyone's; opus 15:01. That case is not tested.)
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: PlantedFolder.allCases)
    func aFolderAtTheNewCopyFoldersNameIsUsedOnlyIfEmpty(_ kind: PlantedFolder) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("ac8-\(UUID().uuidString).txt", "the verified original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let held = image.mount.appendingPathComponent("held-\(UUID().uuidString)")
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let temp = Mutex<String?>(nil)
        mover.onStart = { path, _ in temp.set(path) }
        let plantedAt = Mutex<String?>(nil), once = NSLock()
        UserFiles.betweenFolderCreateAndOpen = {
            once.lock(); defer { once.unlock() }
            guard plantedAt.get() == nil, let t = temp.get() else { return }
            guard rename(t, held.path) == 0 else { return }           // park the engine's new empty folder
            if plantFolder(kind, at: t) { plantedAt.set(t) }
        }
        defer { UserFiles.betweenFolderCreateAndOpen = nil }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        UserFiles.betweenFolderCreateAndOpen = nil
        let planted = try #require(plantedAt.get(), "precondition: the seam put the other folder at the new folder's name")
        let inside = (try? FileManager.default.contentsOfDirectory(atPath: planted))?.sorted()
        print("AUTHORITY-NOTE AC8 copy folder (\(kind)): other folder now holds: \(inside.map { "\($0)" } ?? "GONE"); at the destination name: \(text(destination) ?? "nothing"); original: \(text(source) ?? "gone"); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        switch kind {
        case .holdsAFile:
            // The guard: a folder that holds anything is never used, filled or trashed.
            #expect(inside == ["theirs.txt"], "someone else's folder was written into, emptied or removed")
            #expect(text(URL(fileURLWithPath: planted + "/theirs.txt")) == "someone else's")
            #expect(text(destination) == nil, "nothing may get the destination name through a folder that was not empty")
            #expect(text(source) == "the verified original", "the original must stay")
            #expect(thrown.map { "\($0)" }?.contains("was not empty when this step opened it") == true, "the refusal must say why")
        case .emptyButOlder:
            // NARROWED CLAIM since 53d615f (chief 15:10, opus 16:03): a new folder is PROVED EMPTY, not proved
            // made by the engine; the creation-date test was dropped because FAT and network volumes cannot
            // be trusted on it. So an EMPTY folder at the name is used: the move finishes, and that folder
            // ends where the engine's own copy folder ends, in the Trash. Nothing of anyone's was in it.
            // On fa75120 this case was refused. This records what the engine does now, so a change is seen.
            #expect(thrown == nil, "an empty folder at the name stopped the move: \(String(describing: thrown))")
            #expect(text(destination) == "the verified original", "the move must finish whole")
            #expect(text(source) == nil, "after a finished move the original is gone from its place")
            #expect(inside == nil, "record: the empty folder that was used is discarded like the engine's own")
        }
    }

    /// AC8, the top of a FOLDER's copy (the one whose identity is journaled as the copy target): if someone
    /// else's folder stands at that name inside the copy folder, it must not be adopted as this run's copy,
    /// filled, or sent to the Trash together with the copy folder.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: PlantedFolder.allCases)
    func aFolderAtTheNameOfAFolderCopysTopIsUsedOnlyIfEmpty(_ kind: PlantedFolder) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = f.root.appendingPathComponent("ac8-folder-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: source, withIntermediateDirectories: false)
        let inner = source.appendingPathComponent("inner.txt")
        try Data("the user's file".utf8).write(to: inner)
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent, isDirectory: true)
        let held = image.mount.appendingPathComponent("held-\(UUID().uuidString)")
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let temp = Mutex<String?>(nil)
        mover.onStart = { path, _ in temp.set(path) }
        let journaledTarget = Mutex<FileIdentity?>(nil)
        mover.onCopyTarget = { identity in journaledTarget.set(identity) }
        let name = destination.lastPathComponent
        let plantedAt = Mutex<String?>(nil), once = NSLock()
        UserFiles.betweenFolderCreateAndOpen = {
            once.lock(); defer { once.unlock() }
            guard plantedAt.get() == nil, let t = temp.get() else { return }
            let top = t + "/" + name
            var st = stat()
            guard lstat(top, &st) == 0 else { return }                // the first call makes the copy folder: not yet
            guard rename(top, held.path) == 0 else { return }         // park the engine's new empty top folder
            if plantFolder(kind, at: top) { plantedAt.set(top) }
        }
        defer { UserFiles.betweenFolderCreateAndOpen = nil }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        UserFiles.betweenFolderCreateAndOpen = nil
        let planted = try #require(plantedAt.get(), "precondition: the seam put the other folder at the top folder's name")
        let inside = (try? FileManager.default.contentsOfDirectory(atPath: planted))?.sorted()
        let plantedID = FileIdentity.of(planted)
        var adopted: Bool?
        if let target = journaledTarget.get(), let plantedID { adopted = target.isSameItem(plantedID) }
        let atDestination = f.fm.fileExists(atPath: destination.path)
        print("AUTHORITY-NOTE AC8 folder copy's top (\(kind)): other folder now holds: \(inside.map { "\($0)" } ?? "GONE"); journaled as this run's copy: \(String(describing: adopted)); something at the destination name: \(atDestination); original folder's file: \(text(inner) ?? "gone"); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        switch kind {
        case .holdsAFile:
            // The guard: a folder that holds anything is never adopted, filled or trashed.
            #expect(inside == ["theirs.txt"], "someone else's folder was filled, emptied or removed")
            #expect(text(URL(fileURLWithPath: planted + "/theirs.txt")) == "someone else's")
            #expect(adopted != true, "someone else's folder was journaled as this run's copy")
            #expect(!atDestination, "nothing may get the destination name")
            #expect(text(inner) == "the user's file", "the original folder must stay as it is")
            #expect(thrown.map { "\($0)" }?.contains("was not empty when this step opened it") == true, "the refusal must say why")
        case .emptyButOlder:
            // NARROWED CLAIM since 53d615f, as in the test above: an EMPTY folder at the name is used as the
            // top of the copy. It is filled with the copy, checked against the original and given the
            // destination name; the move finishes. On fa75120 this case was refused.
            #expect(thrown == nil, "an empty folder at the name stopped the move: \(String(describing: thrown))")
            #expect(text(destination.appendingPathComponent("inner.txt")) == "the user's file", "the move must finish whole")
            #expect(text(inner) == nil, "after a finished move the original is gone from its place")
        }
    }

    // MARK: AC9 (fable-review, 2026-11-28 14:39): a link's copy is known as the object that was checked

    /// A link is copied whole and then identified. If another object takes the copy's name in between, it
    /// must not be taken for the copy: it is not given the destination name, not changed and not sent to
    /// the Trash, and the original link stays. Two kinds: a regular file, and a link with another text.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: PlantedObject.allCases)
    func anObjectThatTookTheNameOfALinksCopyIsNeverPublishedOrTrashed(_ kind: PlantedObject) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = f.root.appendingPathComponent("ac9-\(UUID().uuidString)")
        try #require(symlink("no-such-target-in-this-fixture", source.path) == 0)
        let sourceID = try #require(FileIdentity.of(source.path))
        try #require(sourceID.isSymlink, "precondition: the item to move is a link")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let held = image.mount.appendingPathComponent("held-\(UUID().uuidString)")
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let temp = Mutex<String?>(nil)
        mover.onStart = { path, _ in temp.set(path) }
        let name = destination.lastPathComponent
        let plantedAt = Mutex<String?>(nil), once = NSLock()
        UserFiles.betweenLinkCopyAndIdentity = {
            once.lock(); defer { once.unlock() }
            guard plantedAt.get() == nil, let t = temp.get() else { return }
            let copy = t + "/" + name
            guard rename(copy, held.path) == 0 else { return }        // park the engine's own copy of the link
            let ok: Bool
            switch kind {
            case .aFile: ok = (try? Data("someone else's".utf8).write(to: URL(fileURLWithPath: copy))) != nil
            case .aLinkWithAnotherText: ok = symlink("somewhere-else-in-this-fixture", copy) == 0
            }
            if ok { plantedAt.set(copy) }
        }
        defer { UserFiles.betweenLinkCopyAndIdentity = nil }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: sourceID) }
        catch { thrown = error }
        UserFiles.betweenLinkCopyAndIdentity = nil
        let planted = try #require(plantedAt.get(), "precondition: the seam put the other object at the copy's name")
        let plantedNow: String?
        switch kind {
        case .aFile: plantedNow = text(URL(fileURLWithPath: planted))
        case .aLinkWithAnotherText: plantedNow = try? f.fm.destinationOfSymbolicLink(atPath: planted)
        }
        let atDestination = FileIdentity.of(destination.path) != nil
        let originalText = try? f.fm.destinationOfSymbolicLink(atPath: source.path)
        print("AUTHORITY-NOTE AC9 (\(kind)): other object now: \(plantedNow ?? "GONE"); something at the destination name: \(atDestination); original link points to: \(originalText ?? "GONE"); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(plantedNow == kind.content, "the object someone else put there was changed, moved or trashed")
        #expect(!atDestination, "an object the engine did not copy got the destination name")
        #expect(originalText == "no-such-target-in-this-fixture", "the original link must stay")
        #expect(FileIdentity.of(source.path)?.isSameItem(sourceID) == true, "the original link must be the same item")
        #expect(thrown != nil, "the move must be refused, not reported as done")
    }

    // MARK: AC9 remainder (Astra, 2026-11-28 18:56): a look-alike link with an attribute of its own

    /// A link's copy is called "proved equal" to the original. Astra read that the proof asks only that
    /// every attribute of the ORIGINAL is on the candidate, not that the candidate has none of its own. So
    /// here another link takes the copy's name between the copy and its identification: same text, every
    /// attribute the original has, plus one the original does not have. Through the real planner, applier
    /// and undoer: it must not be taken for this run's copy, so it is never given the destination name and
    /// never sent to the Trash by the undo, and the user's link is still there at the end.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aLookAlikeLinkWithAnAttributeOfItsOwnIsNotTakenForTheCopy() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let linkText = "no-such-target-in-this-fixture", shared = "com.squaredaway.test.original", extra = "com.squaredaway.test.someone-else"
        let source = f.root.appendingPathComponent("ac9x-\(UUID().uuidString)")
        try #require(symlink(linkText, source.path) == 0)
        try #require("original".withCString { setxattr(source.path, shared, $0, 8, 0, XATTR_NOFOLLOW) } == 0, "precondition: the original link carries an attribute")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        let held = image.mount.appendingPathComponent("held-\(UUID().uuidString)")
        let name = destination.lastPathComponent
        func inode(_ path: String) -> UInt64? { var st = stat(); return lstat(path, &st) == 0 ? st.st_ino : nil }
        func hasExtra(_ path: String) -> Bool { getxattr(path, extra, nil, 0, 0, XATTR_NOFOLLOW) > 0 }
        let plantedAt = Mutex<String?>(nil), plantedInode = Mutex<UInt64>(0), once = NSLock()
        UserFiles.betweenLinkCopyAndIdentity = {
            once.lock(); defer { once.unlock() }
            guard plantedAt.get() == nil,
                  let box = (try? FileManager.default.contentsOfDirectory(atPath: destinationRoot.path))?.first(where: { $0.hasPrefix(".squaredaway-partial-") }) else { return }
            let copy = destinationRoot.path + "/" + box + "/" + name
            guard rename(copy, held.path) == 0, symlink(linkText, copy) == 0 else { return }   // park the engine's copy; a look-alike takes its name
            _ = "original".withCString { setxattr(copy, shared, $0, 8, 0, XATTR_NOFOLLOW) }
            _ = "theirs".withCString { setxattr(copy, extra, $0, 6, 0, XATTR_NOFOLLOW) }
            var st = stat()
            if lstat(copy, &st) == 0 { plantedInode.set(st.st_ino); plantedAt.set(copy) }
        }
        defer { UserFiles.betweenLinkCopyAndIdentity = nil }
        let root = f.root
        let grants: @Sendable () async -> [URL] = { [root, destinationRoot] }
        let log = OperationLog(supportDirectory: f.support)
        let registry = PlanRegistry()
        let plan = try await RulePlanner(grantedRoots: grants, registry: registry).plan(manual: [.move(from: source, to: destination)], roots: [root, destinationRoot])
        let run = try await PlanApplier(log: log, registry: registry, grantedRoots: grants).apply(plan, progress: { _ in })
        UserFiles.betweenLinkCopyAndIdentity = nil
        let planted = try #require(plantedAt.get(), "precondition: the seam put the look-alike at the copy's name")
        let lookAlike = plantedInode.get()
        try #require(hasExtra(planted) || hasExtra(destination.path), "precondition: the look-alike carries its own attribute")
        let published = inode(destination.path) == lookAlike
        let undoer = OperationUndoer(log: log, grantedRoots: grants)
        let stored = try #require(try await undoer.recentRuns(limit: 5).first { $0.id == run.id })
        let applied = stored.entries.first
        let undone = try await undoer.undo(stored)
        let stillSomewhere = inode(planted) == lookAlike || inode(destination.path) == lookAlike
        let originalText = try? f.fm.destinationOfSymbolicLink(atPath: source.path)
        print("AUTHORITY-NOTE AC9 extra attribute: step after apply: \(String(describing: applied?.outcome)) \(applied?.message ?? ""); the look-alike got the destination name: \(published); undo restored \(undone.restored), skipped \(undone.skipped.map { $0.message ?? "" }); the look-alike is still where it was put or at the destination: \(stillSomewhere); the user's link at its place points to: \(originalText ?? "NOTHING")")
        // AS-053: before 85fd7ee the look-alike got the destination name and the undo sent it to the Trash.
        #expect(!published, "a link the engine did not copy got the destination name as this run's copy")
        #expect(stillSomewhere, "the look-alike link was sent to the Trash by the undo")
        #expect(applied?.outcome != .done, "the step was recorded done on a copy that is not the engine's")
        // Nothing of the user's is lost either way: the link is at its place, or still where the move put it.
        let atDestinationText = try? f.fm.destinationOfSymbolicLink(atPath: destination.path)
        #expect(originalText == linkText || atDestinationText == linkText, "the user's link is at neither place")
    }

    /// F2, second place (fable-review 10:13): after the verified copy has been given its name, the copy
    /// folder is discarded. If someone put another file into that folder meanwhile, the folder is not the
    /// engine's empty leftover any more: it must stay, with that file, and the move itself still succeeds.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aCopyFolderThatGainedAFileIsLeftAfterThePublish() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("f2b-\(UUID().uuidString).txt", "the verified original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let roots = [f.root, destinationRoot]
        mover.currentGrants = { roots }
        let temp = Mutex<String?>(nil), extra = Mutex<String?>(nil)
        mover.onStart = { path, _ in temp.set(path) }
        mover.onCopied = { _ in
            guard let box = temp.get() else { return }
            let path = box + "/someone-elses.txt"
            if (try? Data("not the mover's".utf8).write(to: URL(fileURLWithPath: path))) != nil { extra.set(path) }
        }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let extraPath = try #require(extra.get(), "precondition: the hook put the extra file into the copy folder")
        print("AUTHORITY-NOTE F2b: destination: \(text(destination) ?? "nothing"); extra file: \(text(URL(fileURLWithPath: extraPath)) ?? "gone"); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(text(URL(fileURLWithPath: extraPath)) == "not the mover's", "a file the mover did not make went to the Trash with the copy folder")
        let copies = [text(source), text(destination)].compactMap { $0 }
        #expect(!copies.isEmpty && copies.allSatisfy { $0 == "the verified original" }, "the bytes must still exist, unchanged")
        if text(destination) != nil {
            #expect((message ?? "").contains(".squaredaway-partial-") || thrown.map { "\($0)".contains(".squaredaway-partial-") } == true,
                    "the copy folder was left behind and the step does not say so")
        }
    }

    // MARK: Astra's read of 38bda54: the mover's own copy folder

    /// The destination folder is removed from the added folders while the copy folder's creation is being
    /// journaled. The move must stop, and the cleanup after that refusal must not send the copy folder to
    /// the Trash either: at that moment the mover has no authority there.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func theCopyFolderIsLeftAloneOnceItsFolderIsRemoved() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("box-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let sourceRoot = f.root
        let grants = Mutex<[URL]>([sourceRoot, destinationRoot])
        let temp = Mutex<String?>(nil)
        mover.currentGrants = { grants.get() }
        mover.onStart = { path, _ in temp.set(path) }
        mover.onTempCreated = { _ in grants.set([sourceRoot]) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let box = try #require(temp.get())
        let boxStill = f.fm.fileExists(atPath: box)
        print("AUTHORITY-NOTE copy folder after its folder was removed: still there: \(boxStill); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil, "the move must stop when the destination folder is no longer added")
        // AS-036: before e90f3e5 the cleanup trashed the copy folder there with no fresh grant check.
        #expect(boxStill, "the copy folder was sent to the Trash from a folder that is no longer added")
        #expect(try f.content(source) == "original")
        #expect(!f.fm.fileExists(atPath: destination.path))
    }

    /// The destination folder is moved aside while the copy folder's creation is being journaled, and a
    /// different folder with the same names is put at the old path. The cleanup proves the copy folder
    /// through the open folder handle; it must not then act on the look-alike at the remembered path.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aLookAlikeAtTheOldPathIsNotTrashedByTheCleanup() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("twin-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        mover.tempTag = "twinfixed"
        let parked = image.mount.appendingPathComponent("parked-\(UUID().uuidString)")
        let lookAlike = destinationRoot.appendingPathComponent(".squaredaway-partial-twinfixed")
        let marker = lookAlike.appendingPathComponent("someone-elses.txt")
        struct Stop: Error {}
        mover.onTempCreated = { _ in
            guard rename(destinationRoot.path, parked.path) == 0 else { throw Stop() }
            try FileManager.default.createDirectory(at: lookAlike, withIntermediateDirectories: true)
            try Data("not the mover's".utf8).write(to: marker)
            throw Stop()
        }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        print("AUTHORITY-NOTE look-alike at the old path: marker now: \(text(marker) ?? "gone"); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil)
        // AS-037: before e90f3e5 the cleanup trashed the look-alike at the remembered path.
        #expect(text(marker) == "not the mover's", "a folder the mover did not make was sent to the Trash")
        #expect(try f.content(source) == "original")
    }

    /// R7b: a file with the temporary name is there BEFORE this attempt. The copy refuses to overwrite it;
    /// the cleanup after that refusal must not send it to the Trash, because the mover did not make it.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aTempThatWasThereBeforeIsNotTrashedWhenTheCopyFails() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("r7b-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        mover.tempTag = "r7bfixed"
        let preexisting = destinationRoot.appendingPathComponent(".squaredaway-partial-r7bfixed")
        try Data("not the mover's file".utf8).write(to: preexisting)
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        print("AUTHORITY-NOTE R7b: preexisting temp now: \(text(preexisting) ?? "gone"); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil, "the copy must refuse a name that is taken")
        // AS-031: before 38bda54 this file was sent to the Trash when the copy refused.
        #expect(text(preexisting) == "not the mover's file", "a file that was there before this attempt was sent to the Trash")
        #expect(try f.content(source) == "original")
        #expect(!f.fm.fileExists(atPath: destination.path))
    }

    // MARK: T1 (fable-review, 2026-11-28 12:19): the copy's own grant read and proofs

    /// T1: the folders are removed in the ONLY pause between making the copy's target and copying into it
    /// (`onCopyTarget`). Every step before it has passed with the folders still added, so what must stop
    /// the move here is the copy's own grant read. The target stays as it was made (empty), the original
    /// stays, nothing gets the destination name. For a file and for a folder.
    @Test(.enabled(if: SafetyDiskImage.shared != nil), arguments: CopiedKind.allCases)
    func nothingIsCopiedIntoTheTargetOnceTheFoldersAreRemoved(_ kind: CopiedKind) async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source: URL
        switch kind {
        case .file: source = try f.file("t1-\(UUID().uuidString).txt", "original")
        case .folder:
            source = f.root.appendingPathComponent("t1-folder-\(UUID().uuidString)", isDirectory: true)
            try f.fm.createDirectory(at: source, withIntermediateDirectories: false)
            try Data("inside".utf8).write(to: source.appendingPathComponent("inner.txt"))
        }
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let grants = Mutex<[URL]>([f.root, destinationRoot])
        let temp = Mutex<String?>(nil), reached = Mutex<Bool>(false)
        mover.currentGrants = { grants.get() }
        mover.onStart = { path, _ in temp.set(path) }
        mover.onCopyTarget = { _ in reached.set(true); grants.set([]) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        try #require(reached.get(), "precondition: the target was made and the pause after it was reached")
        let target = try #require(temp.get()) + "/" + destination.lastPathComponent
        var st = stat()
        let exists = lstat(target, &st) == 0
        let holds: String
        switch kind {
        case .file: holds = exists ? "\(st.st_size) bytes" : "missing"
        case .folder: holds = (try? f.fm.contentsOfDirectory(atPath: target)).map { "\($0)" } ?? "missing"
        }
        let originalThere = kind == .file ? text(source) == "original" : text(source.appendingPathComponent("inner.txt")) == "inside"
        print("AUTHORITY-NOTE T1 \(kind) (grants removed after the target was made): the target holds \(holds); original intact: \(originalThere); something at the destination: \(f.fm.fileExists(atPath: destination.path)); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil, "the move must stop")
        #expect(holds == (kind == .file ? "0 bytes" : "[]"), "something was copied into a folder that is no longer added")
        #expect(originalThere, "the original must stay as it is")
        #expect(!f.fm.fileExists(atPath: destination.path), "nothing may get the destination name")
    }

    /// T1 for a link: no target is made for a link, so the pause before its copy is the journal write of
    /// the copy folder (`onTempCreated`). With the folders removed there, the copy folder must stay empty.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func aLinkIsNotCopiedOnceTheFoldersAreRemoved() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = f.root.appendingPathComponent("t1-link-\(UUID().uuidString)")
        try #require(symlink("no-such-target-in-this-fixture", source.path) == 0)
        let sourceID = try #require(FileIdentity.of(source.path))
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let grants = Mutex<[URL]>([f.root, destinationRoot])
        let temp = Mutex<String?>(nil), reached = Mutex<Bool>(false)
        mover.currentGrants = { grants.get() }
        mover.onStart = { path, _ in temp.set(path) }
        mover.onTempCreated = { _ in reached.set(true); grants.set([]) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: sourceID) }
        catch { thrown = error }
        try #require(reached.get(), "precondition: the copy folder was made and the pause after it was reached")
        let inside = try? f.fm.contentsOfDirectory(atPath: try #require(temp.get()))
        let originalText = try? f.fm.destinationOfSymbolicLink(atPath: source.path)
        print("AUTHORITY-NOTE T1 link: the copy folder holds \(inside.map { "\($0)" } ?? "missing"); original link points to: \(originalText ?? "GONE"); something at the destination: \(FileIdentity.of(destination.path) != nil); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil, "the move must stop")
        #expect(inside == [], "a link was copied into a folder that is no longer added")
        #expect(originalText == "no-such-target-in-this-fixture", "the original link must stay")
        #expect(FileIdentity.of(destination.path) == nil, "nothing may get the destination name")
    }

    /// T1, the source side: the folder the original is in is moved aside in the same pause. The copy must
    /// prove its source again: the move stops saying the folder was moved, and the target stays empty.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func nothingIsCopiedOnceTheSourceFolderWasMovedAside() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let from = f.root.appendingPathComponent("t1-from-\(UUID().uuidString)", isDirectory: true)
        try f.fm.createDirectory(at: from, withIntermediateDirectories: false)
        let source = from.appendingPathComponent("t1.txt")
        try Data("original".utf8).write(to: source)
        let destination = destinationRoot.appendingPathComponent("t1.txt")
        let held = f.outside.appendingPathComponent("t1-held-\(UUID().uuidString)")
        let roots = [f.root, destinationRoot]
        var mover = Mover(gate: SafetyGate(grantedRoots: roots))
        let temp = Mutex<String?>(nil), reached = Mutex<Bool>(false)
        mover.currentGrants = { roots }
        mover.onStart = { path, _ in temp.set(path) }
        mover.onCopyTarget = { _ in reached.set(rename(from.path, held.path) == 0) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        try #require(reached.get(), "precondition: the source's folder was moved aside after the target was made")
        let target = try #require(temp.get()) + "/t1.txt"
        var st = stat()
        // The folders are still added here, so after the refusal the engine may clean up its own copy folder
        // with the empty target in it (seen on fa75120). Either way no byte may have been copied: the target
        // is empty, or it is gone together with the copy folder.
        let size = lstat(target, &st) == 0 ? Int(st.st_size) : -1
        let stillThere = text(held.appendingPathComponent("t1.txt"))
        print("AUTHORITY-NOTE T1 source moved aside: the target holds \(size) bytes (-1: removed with the copy folder); the file in the moved folder: \(stillThere ?? "gone"); something at the destination: \(f.fm.fileExists(atPath: destination.path)); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown.map { "\($0)" }?.contains("was moved") == true, "the move must stop and say the folder was moved")
        #expect(size <= 0, "bytes were copied from a folder that is not where it was checked")
        #expect(stillThere == "original", "the file must stay in the folder it is in")
        #expect(!f.fm.fileExists(atPath: destination.path), "nothing may get the destination name")
    }

    // MARK: Astra's acceptance cases on the choke point (e90f3e5, 2026-11-28 10:07)

    /// AC1: both folders are removed from the added folders while the copy folder's creation is journaled.
    /// Copying bytes into the copy folder is a change to a user's disk too: nothing may be written there
    /// after that. (The later publish and cleanup already refuse; the copy itself must as well.)
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func noBytesAreCopiedOnceTheFoldersAreRemoved() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("ac1-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let grants = Mutex<[URL]>([f.root, destinationRoot])
        let temp = Mutex<String?>(nil)
        mover.currentGrants = { grants.get() }
        mover.onStart = { path, _ in temp.set(path) }
        mover.onTempCreated = { _ in grants.set([]) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let box = try #require(temp.get())
        let payload = box + "/" + destination.lastPathComponent
        let copied = f.fm.fileExists(atPath: payload)
        print("AUTHORITY-NOTE AC1: bytes written into the copy folder after the folders were removed: \(copied); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil, "the move must stop")
        #expect(!copied, "bytes were copied into a folder that is no longer added")
        #expect(try f.content(source) == "original")
        #expect(!f.fm.fileExists(atPath: destination.path))
    }

    /// AC3: a rename that changes only the case of a name goes through a temporary name in two steps. The
    /// folder is removed from the added folders after the first step. Refusing the second step is right;
    /// leaving the file under the hidden temporary name without saying so is not.
    @Test func aRefusedCaseOnlyRenameDoesNotStrandTheFile() async throws {
        let f = try SafetyFixture()
        let source = try f.file("draft.txt", "contents")
        let destination = f.root.appendingPathComponent("Draft.txt")
        let original = try #require(FileIdentity.of(source.path))
        guard FileIdentity.of(destination.path)?.isSameItem(original) == true else {
            print("AUTHORITY-NOTE AC3: this volume tells draft.txt and Draft.txt apart, so there is no case-only rename to test")
            return
        }
        let root = f.root
        var mover = Mover(gate: SafetyGate(grantedRoots: [root]))
        mover.tempTag = "ac3fixed"
        let hidden = ".squaredaway-case-ac3fixed"
        let hiddenPath = root.appendingPathComponent(hidden).path
        // The folder stays added until the file sits under the temporary name, and is gone from then on.
        mover.currentGrants = { FileManager.default.fileExists(atPath: hiddenPath) ? [] : [root] }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: original) } catch { thrown = error }
        let names = try f.fm.contentsOfDirectory(atPath: root.path).sorted()
        let saysWhere = thrown.map { "\($0)".contains(hidden) } ?? false
        print("AUTHORITY-NOTE AC3: folder now holds \(names); the error names the temporary place: \(saysWhere); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(names.count == 1, "the file must exist exactly once: \(names)")
        #expect(try names.map { try f.content(root.appendingPathComponent($0)) } == ["contents"])
        #expect(!names.contains(hidden) || saysWhere, "the file was left under its hidden temporary name and the refusal does not say so")
    }

    // MARK: R6, grants after the copy is journaled

    /// R6: both folders are removed while the "copied" journal write is in progress. After that write the
    /// mover publishes the copy and trashes the original; it must ask the grants again first.
    @Test(.enabled(if: SafetyDiskImage.shared != nil))
    func foldersRemovedWhileTheCopyIsJournaledStopTheMove() async throws {
        let volume = try #require(SafetyDiskImage.shared)
        let f = try SafetyFixture(on: volume)
        let (image, destinationRoot) = try secondVolume(); defer { image.detach() }
        let source = try f.file("r6-\(UUID().uuidString).txt", "original")
        let destination = destinationRoot.appendingPathComponent(source.lastPathComponent)
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root, destinationRoot]))
        let grants = Mutex<[URL]>([f.root, destinationRoot])
        mover.currentGrants = { grants.get() }
        mover.onCopied = { _ in grants.set([]) }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let published = f.fm.fileExists(atPath: destination.path), originalStill = f.exists(source)
        print("AUTHORITY-NOTE R6: published in the removed folder: \(published); original still in place: \(originalStill); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        // AS-032: before 4af37b7 the copy was still given its name and the original still went to the Trash.
        #expect(!published, "the copy was given its name in a folder that had been removed")
        #expect(originalStill, "the original was sent to the Trash from a folder that had been removed")
        #expect(thrown != nil)
        let copies = [text(source), text(destination)].compactMap { $0 }
        #expect(copies.allSatisfy { $0 == "original" })
    }

    // MARK: R8, folders created under a grant that is gone

    /// R8: the mover creates missing destination folders with the grants it was built with, before it
    /// asks for the current ones. With no current grant, nothing may be created.
    @Test func noFolderIsCreatedOnceTheGrantIsGone() async throws {
        let f = try SafetyFixture()
        let source = try f.file("r8.txt", "stays")
        let destination = f.root.appendingPathComponent("new/sub/r8.txt")
        var mover = Mover(gate: SafetyGate(grantedRoots: [f.root]))
        mover.currentGrants = { [] }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let made = f.exists(f.root.appendingPathComponent("new"))
        print("AUTHORITY-NOTE R8: folder created: \(made); error: \(thrown.map { "\($0)" } ?? "none")")
        #expect(thrown != nil, "a move with no current grant must be refused")
        // AS-033: before 4af37b7 `new/sub` had been created by the time the move was refused.
        #expect(!made, "folders were created under a grant that is no longer current")
        #expect(try f.content(source) == "stays")
    }

    // MARK: R10, a folder relocated while the step is journaled

    /// R10a: the folder holding the source is moved out of the added folder during the journal write. The
    /// mover still holds that folder open; it must notice that the folder is no longer where it was.
    @Test func aSourceFolderMovedOutOfTheAddedFolderIsNotActedOn() async throws {
        let f = try SafetyFixture()
        let from = f.root.appendingPathComponent("from"), to = f.root.appendingPathComponent("to")
        try f.fm.createDirectory(at: from, withIntermediateDirectories: false)
        try f.fm.createDirectory(at: to, withIntermediateDirectories: false)
        let source = from.appendingPathComponent("r10a.txt")
        try Data("payload".utf8).write(to: source)
        let destination = to.appendingPathComponent("r10a.txt")
        let held = f.outside.appendingPathComponent("from-held")
        let root = f.root
        var mover = Mover(gate: SafetyGate(grantedRoots: [root]))
        mover.currentGrants = { [root] }
        mover.onStart = { _, _ in _ = rename(from.path, held.path) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let pulledIn = text(destination), leftOutside = text(held.appendingPathComponent("r10a.txt"))
        print("AUTHORITY-NOTE R10a: at the destination: \(pulledIn ?? "nothing"); still in the relocated folder: \(leftOutside ?? "gone"); error: \(thrown.map { "\($0)" } ?? "none")")
        // AS-034: before 4af37b7 the file was taken out of the relocated folder into the added folder.
        #expect(pulledIn == nil, "a file in a folder that is now outside the added folder was moved")
        #expect(leftOutside == "payload")
        #expect(thrown != nil)
        #expect([pulledIn, leftOutside].compactMap { $0 } == ["payload"], "the bytes must exist exactly once")
    }

    /// R10b: the same for the destination folder: the file must not follow it out of the added folder.
    @Test func aDestinationFolderMovedOutOfTheAddedFolderGetsNothing() async throws {
        let f = try SafetyFixture()
        let from = f.root.appendingPathComponent("from"), to = f.root.appendingPathComponent("to")
        try f.fm.createDirectory(at: from, withIntermediateDirectories: false)
        try f.fm.createDirectory(at: to, withIntermediateDirectories: false)
        let source = from.appendingPathComponent("r10b.txt")
        try Data("payload".utf8).write(to: source)
        let destination = to.appendingPathComponent("r10b.txt")
        let held = f.outside.appendingPathComponent("to-held")
        let root = f.root
        var mover = Mover(gate: SafetyGate(grantedRoots: [root]))
        mover.currentGrants = { [root] }
        mover.onStart = { _, _ in _ = rename(to.path, held.path) }
        var thrown: Error?
        do { _ = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let pushedOut = text(held.appendingPathComponent("r10b.txt")), stayed = text(source)
        print("AUTHORITY-NOTE R10b: in the relocated folder outside: \(pushedOut ?? "nothing"); still at the source: \(stayed ?? "gone"); error: \(thrown.map { "\($0)" } ?? "none")")
        // AS-034: before 4af37b7 the file followed the relocated folder out of the added folder.
        #expect(pushedOut == nil, "a file was moved into a folder that is now outside the added folder")
        #expect(stayed == "payload")
        #expect(thrown != nil)
        #expect([pushedOut, stayed].compactMap { $0 } == ["payload"], "the bytes must exist exactly once")
    }
}
}   // extension ChokePointSeamSuites

/// T1: what is moved.
enum CopiedKind: String, CaseIterable, Sendable { case file, folder }

/// AC8: what stands at the new folder's name when the engine opens it.
enum PlantedFolder: String, CaseIterable, Sendable {
    case holdsAFile, emptyButOlder
    var contents: [String] { self == .holdsAFile ? ["theirs.txt"] : [] }
}

/// Makes someone else's folder at `path` (same owner, same narrow mode as the engine asks for): with a file
/// in it, or empty with a creation date long before this step.
func plantFolder(_ kind: PlantedFolder, at path: String) -> Bool {
    guard mkdir(path, 0o700) == 0 else { return false }
    switch kind {
    case .holdsAFile:
        return (try? Data("someone else's".utf8).write(to: URL(fileURLWithPath: path + "/theirs.txt"))) != nil
    case .emptyButOlder:
        return (try? FileManager.default.setAttributes([.creationDate: Date(timeIntervalSince1970: 1_000_000_000)], ofItemAtPath: path)) != nil
    }
}

/// AC9: what stands at the name of a link's copy when the engine identifies it.
enum PlantedObject: String, CaseIterable, Sendable {
    case aFile, aLinkWithAnotherText
    var content: String { self == .aFile ? "someone else's" : "somewhere-else-in-this-fixture" }
}
