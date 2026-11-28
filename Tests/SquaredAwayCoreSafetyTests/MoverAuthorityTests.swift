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
        mover.onCopied = { _ in
            guard let t = temp.get(), rename(t, held.path) == 0 else { return }
            try? Data("REPLACEMENT".utf8).write(to: URL(fileURLWithPath: t))
        }
        var thrown: Error?, message: String?
        do { message = try await moveAsApply(mover, from: source, to: destination, expected: try #require(FileIdentity.of(source.path))) }
        catch { thrown = error }
        let published = text(destination), originalStill = f.exists(source)
        print("AUTHORITY-NOTE R7a: at the destination name: \(published ?? "nothing"); original still in place: \(originalStill); verified copy parked: \(text(held) ?? "gone"); message: \(message ?? "none"); error: \(thrown.map { "\($0)" } ?? "none")")
        withKnownIssue("AS-030: a temp replaced after verification is published and the original is trashed") {
            #expect(published != "REPLACEMENT", "a file that was never verified got the destination name")
            #expect(originalStill, "the original went to the Trash although the verified copy was not what got its name")
        }
        #expect(text(held) == "the verified original")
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
        withKnownIssue("AS-031: a file that already had the temporary name is trashed when the copy fails") {
            #expect(text(preexisting) == "not the mover's file", "a file that was there before this attempt was sent to the Trash")
        }
        #expect(try f.content(source) == "original")
        #expect(!f.fm.fileExists(atPath: destination.path))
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
        withKnownIssue("AS-032: after the copy is journaled the mover publishes and trashes without asking the grants again") {
            #expect(!published, "the copy was given its name in a folder that had been removed")
            #expect(originalStill, "the original was sent to the Trash from a folder that had been removed")
        }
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
        withKnownIssue("AS-033: destination folders are created before the current grants are asked") {
            #expect(!made, "folders were created under a grant that is no longer current")
        }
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
        withKnownIssue("AS-034: a source folder relocated outside the added folder is still acted on") {
            #expect(pulledIn == nil, "a file in a folder that is now outside the added folder was moved")
            #expect(leftOutside == "payload")
        }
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
        withKnownIssue("AS-034: a file is moved into a destination folder that was relocated outside the added folder") {
            #expect(pushedOut == nil, "a file was moved into a folder that is now outside the added folder")
            #expect(stayed == "payload")
        }
        #expect([pushedOut, stayed].compactMap { $0 } == ["payload"], "the bytes must exist exactly once")
    }
}
