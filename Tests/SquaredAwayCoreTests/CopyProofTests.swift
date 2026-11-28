import Foundation
import Testing
@testable import SquaredAwayCore

/// AC8 and AC9, narrowed (chief 15:30, astra and fable-review 15:20): a folder or a link the engine copied is
/// never taken as its own because a creation call succeeded. A copy folder goes to the Trash only if what it holds
/// is accounted for all the way down at that moment; a link's copy is the link proved equal to the original on the
/// descriptors whose identity is returned; a new folder is proved EMPTY, nothing more.
@Suite(.serialized) struct CopyProofTests {
    private struct Fixture {
        let d: TempDir
        let parent: FileOps.Folder
        let box: FileIdentity
        let child: FileIdentity
        let original: FileIdentity
        var grants: UserFiles.Grants
        func contents(source: String? = nil, original: FileIdentity? = nil) -> UserFiles.Contents {
            .atMostCopyOf(name: "src", identity: child, source: source ?? d.p("src"), original: original ?? self.original, sourceIn: .added)
        }
        func trash(_ contents: UserFiles.Contents) async throws {
            try await UserFiles.trash(.init(in: parent, ".box"), expected: box, contents: contents, grants: grants)
        }
    }

    /// The source folder `src` (a.txt, sub/b.txt) and the copy folder `.box` holding `src`, a copy cut short:
    /// a.txt only partly written, sub empty.
    private func fixture() throws -> Fixture {
        let d = try TempDir()
        try d.file("src/a.txt", "hello world")
        try d.file("src/sub/b.txt", "bee")
        try FileManager.default.createDirectory(atPath: d.p(".box/src/sub"), withIntermediateDirectories: true)
        try d.file(".box/src/a.txt", "hello")
        let url = d.url
        return Fixture(d: d, parent: try FileOps.openFolder(d.path),
                       box: try #require(FileIdentity.of(d.p(".box"))), child: try #require(FileIdentity.of(d.p(".box/src"))),
                       original: try #require(FileIdentity.of(d.p("src"))), grants: { [url] })
    }

    private func setAttribute(_ path: String, _ name: String, _ value: String) {
        _ = value.withCString { setxattr(path, name, $0, strlen($0), 0, XATTR_NOFOLLOW) }
    }

    @Test func aCopyCutShortThatIsProvedEqualToItsSourceGoesToTheTrash() async throws {
        let f = try fixture(); defer { f.d.remove() }
        try await f.trash(f.contents())
        #expect(!f.d.exists(".box"))
        #expect(f.d.read("src/a.txt") == "hello world" && f.d.read("src/sub/b.txt") == "bee")
    }

    /// Astra 15:05: a file put into the adopted folder after it was made is never trashed with it.
    @Test func aCopyHoldingAnythingTheSourceDoesNotIsLeftAndNamed() async throws {
        let f = try fixture(); defer { f.d.remove() }
        try f.d.file(".box/src/sentinel.txt", "someone else's")
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(f.contents()) }
        #expect(f.d.read(".box/src/sentinel.txt") == "someone else's")
        let f2 = try fixture(); defer { f2.d.remove() }
        try f2.d.file(".box/src/a.txt", "hello, not a prefix")
        await #expect(throws: UserFiles.Refused.self) { try await f2.trash(f2.contents()) }
        #expect(f2.d.exists(".box/src/a.txt"))
        let f3 = try fixture(); defer { f3.d.remove() }
        #expect(mkfifo(f3.d.p(".box/src/pipe"), 0o600) == 0)
        await #expect(throws: UserFiles.Refused.self) { try await f3.trash(f3.contents()) }
        #expect(f3.d.exists(".box/src/pipe"))
    }

    /// Astra 15:20 (3): a byte-equal file carrying a Finder comment, a tag or any attribute of its own that the
    /// source item does not carry is not accounted for; nor is the copy folder carrying one itself.
    @Test func anAttributeTheSourceDoesNotCarryKeepsTheCopyWhereItIs() async throws {
        let f = try fixture(); defer { f.d.remove() }
        setAttribute(f.d.p(".box/src/a.txt"), "com.apple.metadata:kMDItemFinderComment", "mine alone")
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(f.contents()) }
        #expect(f.d.exists(".box/src/a.txt"))
        let f2 = try fixture(); defer { f2.d.remove() }
        setAttribute(f2.d.p(".box/src"), "com.example.user", "on the top folder")
        await #expect(throws: UserFiles.Refused.self) { try await f2.trash(f2.contents()) }
        let f3 = try fixture(); defer { f3.d.remove() }
        setAttribute(f3.d.p(".box"), "com.example.user", "on the copy folder")
        await #expect(throws: UserFiles.Refused.self) { try await f3.trash(f3.contents()) }
        #expect(f3.d.exists(".box/src/a.txt"))
        // One the source carries with the same value is accounted for; one the copy lacks is a copy cut short.
        let f4 = try fixture(); defer { f4.d.remove() }
        setAttribute(f4.d.p("src/a.txt"), "com.example.user", "both")
        setAttribute(f4.d.p(".box/src/a.txt"), "com.example.user", "both")
        setAttribute(f4.d.p("src/sub"), "com.example.user", "source only")
        try await f4.trash(f4.contents())
        #expect(!f4.d.exists(".box"))
    }

    /// Astra 15:20 (2): the source must be the journaled original, inside the folders added right now.
    @Test func aReplacedMissingOrUngrantedSourceProvesNothing() async throws {
        let f = try fixture(); defer { f.d.remove() }
        try FileManager.default.moveItem(atPath: f.d.p("src"), toPath: f.d.p("src-moved"))
        try f.d.file("src/a.txt", "hello world"); try f.d.file("src/sub/b.txt", "bee")
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(f.contents()) }
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(f.contents(source: f.d.p("nothing-here"))) }
        #expect(f.d.exists(".box/src/a.txt"))
        let outside = try TempDir("outside"); defer { outside.remove() }
        try outside.file("src/a.txt", "hello world")
        let elsewhere = try #require(FileIdentity.of(outside.p("src")))
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(f.contents(source: outside.p("src"), original: elsewhere)) }
        #expect(f.d.exists(".box/src/a.txt") && outside.read("src/a.txt") == "hello world")
    }

    /// fable-review 15:20 (3): a folder proved EMPTY, carrying nothing of anyone's, needs no source.
    @Test func anEmptyTopFolderNeedsNoSource() async throws {
        let f = try fixture(); defer { f.d.remove() }
        try FileManager.default.removeItem(atPath: f.d.p(".box/src"))
        try FileManager.default.createDirectory(atPath: f.d.p(".box/src"), withIntermediateDirectories: false)
        let empty = try #require(FileIdentity.of(f.d.p(".box/src")))
        let fixtureEmpty = Fixture(d: f.d, parent: f.parent, box: f.box, child: empty, original: f.original, grants: f.grants)
        try await fixtureEmpty.trash(fixtureEmpty.contents(source: f.d.p("nothing-here")))
        #expect(!f.d.exists(".box"))
    }

    // MARK: X1 (fable-review 16:06): the strict rule in recovery and in the failed-step retry

    /// The child is judged by what it IS on its own descriptor, whatever rule the caller named: under the
    /// identity-only rule a folder passes only proved empty, and a link never.
    @Test func theIdentityOnlyRuleNeverPassesAFolderWithContentsOrALink() async throws {
        let f = try fixture(); defer { f.d.remove() }
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(.atMost(name: "src", identity: f.child)) }
        #expect(f.d.read(".box/src/a.txt") == "hello")
        try FileManager.default.removeItem(atPath: f.d.p(".box/src"))
        #expect(symlink("anywhere", f.d.p(".box/src")) == 0)
        let link = try #require(FileIdentity.of(f.d.p(".box/src")))
        await #expect(throws: UserFiles.Refused.self) { try await f.trash(.atMost(name: "src", identity: link)) }
        try FileManager.default.removeItem(atPath: f.d.p(".box/src"))
        try FileManager.default.createDirectory(atPath: f.d.p(".box/src"), withIntermediateDirectories: false)
        let empty = try #require(FileIdentity.of(f.d.p(".box/src")))
        try await f.trash(.atMost(name: "src", identity: empty))
        #expect(!f.d.exists(".box"))
    }

    enum Stop: CaseIterable { case interruptedWithSentinel, interruptedCutShort, failedWithSentinel, failedCutShort }

    /// A cross-volume copy of a FOLDER stopped halfway (or failed, AS-038's retry): recovery leaves the copy folder
    /// when the copy holds something the original does not, and sends a copy cut short to the Trash, whether or not
    /// the record has the original's kind (a record without one gets the strict rule).
    @Test(arguments: [true, false], Stop.allCases)
    func recoveryJudgesAFolderCopyByProofNotByItsIdentity(_ kindRecorded: Bool, _ stop: Stop) async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        let url = d.url
        try d.file("src/a.txt", "hello world")
        let run = UUID(), step = UUID()
        let box = "Dest/.squaredaway-partial-\(run.uuidString.prefix(8))-\(step.uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: d.p(box + "/src"), withIntermediateDirectories: true)
        try d.file(box + "/src/a.txt", "hello")
        let withSentinel = stop == .interruptedWithSentinel || stop == .failedWithSentinel
        if withSentinel { try d.file(box + "/src/sentinel.txt", "someone else's") }
        let original = try #require(FileIdentity.of(d.p("src"))), boxID = try #require(FileIdentity.of(d.p(box)))
        let top = try #require(FileIdentity.of(d.p(box + "/src")))
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "x", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: d.p("src"), toPath: d.p("Dest/src"),
                               tag: nil, state: .pending, message: nil, device: nil, inode: nil, resultIdentity: nil,
                               tempPath: nil, copyInode: nil, sourceTrashPath: nil, crossVolume: false, tagWasPresent: nil)])
        try await r.log.markStarted(step, original: original, tempPath: d.p(box), crossVolume: true)
        try await r.log.recordTempIdentity(step, device: boxID.device, inode: boxID.inode)
        try await r.log.recordCopy(step, copyInode: top.inode, device: top.device)
        if !kindRecorded {
            try SQLiteDatabase(path: Paths.join(Paths.canonicalFolder(r.support.p("Journal")), "operations.sqlite"))
                .run("UPDATE entries SET original_kind=NULL WHERE id=?", [.text(step.uuidString)])
        }
        if stop == .failedWithSentinel || stop == .failedCutShort {
            try await r.log.finish(step, .failed, message: "stopped")
            try await r.log.finishRun(run, completion: .completed)
        }
        try await r.log.recoverInterrupted(grants: { [url] })
        // Read only now: reading the history first would settle the step without grants (it acts on nothing).
        #expect(try await r.log.run(id: run)?.entries.first?.originalKind == (kindRecorded ? "folder" : nil))
        if withSentinel {
            #expect(d.read(box + "/src/sentinel.txt") == "someone else's", "a copy folder holding a file the original does not was sent to the Trash")
        } else {
            #expect(!d.exists(box), "a folder copy cut short, all of it the original's own data, was not cleaned up")
        }
        #expect(d.read("src/a.txt") == "hello world")
    }

    // MARK: X2: link targets as bytes

    @Test func linkTargetsThatDifferOnlyInCompositionAreNotEqual() async throws {
        let d = try TempDir(); defer { d.remove() }
        try FileManager.default.createDirectory(atPath: d.p("box"), withIntermediateDirectories: false)
        let composed = "caf\u{E9}", decomposed = "cafe\u{301}"
        #expect(composed == decomposed, "precondition: Swift calls these two spellings equal")
        #expect(symlink(composed, d.p("l")) == 0 && symlink(decomposed, d.p("box/l")) == 0)
        let original = try #require(FileIdentity.of(d.p("l")))
        let (top, box) = (try FileOps.openFolder(d.path), try FileOps.openFolder(d.p("box")))
        #expect(throws: FileOps.Failure.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
    }

    // MARK: X4: by capability

    @Test func aVolumeThatKeepsIdentitiesAndRenamesWithoutReplacingIsAccepted() {
        guard let d = try? TempDir() else { Issue.record("no fixture"); return }
        defer { d.remove() }
        #expect(FileOps.uncheckableVolume(atPath: d.path) == nil)
        #expect(FileOps.uncheckableVolume(atPath: d.p("not/made/yet")) == nil, "the nearest existing folder decides")
        // X5: what is not a folder is asked by path, never opened (a pipe here would wait for a writer if it were).
        #expect(mkfifo(d.p("pipe"), 0o600) == 0)
        #expect(FileOps.uncheckableVolume(atPath: d.p("pipe")) == nil)
    }

    // MARK: AC9: the link's copy, on the descriptors whose identity is returned

    private func links(_ d: TempDir) throws -> (FileOps.Folder, FileOps.Folder, FileIdentity) {
        try FileManager.default.createDirectory(atPath: d.p("box"), withIntermediateDirectories: false)
        #expect(symlink("somewhere/else", d.p("l")) == 0)
        return (try FileOps.openFolder(d.path), try FileOps.openFolder(d.p("box")), try #require(FileIdentity.of(d.p("l"))))
    }

    @Test func aLinkCopyIsTheLinkProvedEqualToTheOriginal() async throws {
        let d = try TempDir(); defer { d.remove() }
        let (top, box, original) = try links(d)
        #expect(symlink("somewhere/else", d.p("box/l")) == 0)
        let copy = try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original)
        let atName = try #require(FileIdentity.of(d.p("box/l")))
        #expect(copy.isSymlink && copy.isSameItem(atName))
    }

    /// Astra 15:05: a same-text link that lacks an attribute the original carries is not a verified copy.
    @Test func aSameTextLinkWithoutTheOriginalsAttributesIsRefused() async throws {
        let d = try TempDir(); defer { d.remove() }
        let (top, box, original) = try links(d)
        setAttribute(d.p("l"), "com.example.user", "the original's")
        #expect(symlink("somewhere/else", d.p("box/l")) == 0)
        #expect(throws: FileOps.Failure.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
        setAttribute(d.p("box/l"), "com.example.user", "the original's")
        #expect(throws: Never.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
        // The original replaced by another link with the same text and attributes: not the source this step checked.
        try FileManager.default.removeItem(atPath: d.p("l"))
        #expect(symlink("somewhere/else", d.p("l")) == 0)
        setAttribute(d.p("l"), "com.example.user", "the original's")
        #expect(throws: FileOps.Failure.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
    }

    /// Astra 15:05: a pipe at the copy's name (or the original's) is refused at once, never waited on.
    @Test func aPipeAtEitherNameIsRefusedWithoutWaiting() async throws {
        let d = try TempDir(); defer { d.remove() }
        let (top, box, original) = try links(d)
        #expect(mkfifo(d.p("box/l"), 0o600) == 0)
        let began = Date()
        #expect(throws: FileOps.Failure.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
        try FileManager.default.removeItem(atPath: d.p("box/l"))
        #expect(symlink("somewhere/else", d.p("box/l")) == 0)
        try FileManager.default.removeItem(atPath: d.p("l"))
        #expect(mkfifo(d.p("l"), 0o600) == 0)
        #expect(throws: FileOps.Failure.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
        #expect(Date().timeIntervalSince(began) < 5)
    }

    // MARK: AC8: a new folder is proved EMPTY, nothing more (and no mode or birth test: AS-048)

    @Test func aNewFolderIsProvedEmptyAndNothingMore() async throws {
        let d = try TempDir(); defer { d.remove() }
        let url = d.url
        let parent = try FileOps.openFolder(d.path)
        // A folder wider than asked, as exFAT and FAT report every folder: still used, it holds nothing.
        UserFiles.betweenFolderCreateAndOpen = { _ = rmdir(Paths.join(url.path, "wide")); _ = mkdir(Paths.join(url.path, "wide"), 0o777); _ = chmod(Paths.join(url.path, "wide"), 0o777) }
        defer { UserFiles.betweenFolderCreateAndOpen = nil }
        let (made, _) = try await UserFiles.makeFolder("wide", in: parent, mode: 0o700, grants: { [url] })
        #expect(Paths.sameBytes(made.realPath, Paths.join(parent.realPath, "wide")))
        // One that holds anything is never used, and is left as it is.
        UserFiles.betweenFolderCreateAndOpen = { try? Data("theirs".utf8).write(to: url.appendingPathComponent("full/theirs.txt")) }
        do {
            _ = try await UserFiles.makeFolder("full", in: parent, mode: 0o700, grants: { [url] })
            Issue.record("a folder holding a file was used as a new folder")
        } catch let refused as UserFiles.Refused {
            #expect(refused.reason.contains("was not empty when this step opened it"))
        }
        UserFiles.betweenFolderCreateAndOpen = nil
        #expect(d.read("full/theirs.txt") == "theirs")
    }
}
