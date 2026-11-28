import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// Astra's class review (2026-11-28 09:24), cases R6 to R10: after its last pause and before it acts,
/// does the mover still have authority over the exact object it is about to act on? Each test drives
/// the real `Mover` through its own hooks (the places where apply writes the journal), so the change
/// that "someone else" makes happens at a known point and no timing is involved. Everything is in the
/// fixture or on test-owned disk images; nothing reaches the owner's Trash.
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
        #expect(thrown.map { "\($0)" }?.contains("holds something this step did not put there") == true,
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
