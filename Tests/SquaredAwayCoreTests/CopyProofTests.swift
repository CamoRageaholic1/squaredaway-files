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
        try await r.log.recordTempIdentity(step, boxID)
        try await r.log.recordCopy(step, top, verified: false)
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

    /// AS-053 (astra 18:56, fable-review 19:00): the opposite direction: a same-text link that carries every one of the
    /// original's attributes AND one of its own is not the copy; one carrying exactly the original's is.
    @Test func aSameTextLinkWithAnAttributeOfItsOwnIsRefused() async throws {
        let d = try TempDir(); defer { d.remove() }
        let (top, box, original) = try links(d)
        setAttribute(d.p("l"), "com.example.user", "the original's")
        #expect(symlink("somewhere/else", d.p("box/l")) == 0)
        setAttribute(d.p("box/l"), "com.example.user", "the original's")
        setAttribute(d.p("box/l"), "com.example.extra", "someone else's")
        #expect(throws: FileOps.Failure.self) { try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original) }
        _ = removexattr(d.p("box/l"), "com.example.extra", XATTR_NOFOLLOW)
        let copy = try FileOps.linkIdentity(of: "l", in: box, sameAs: .init(in: top, "l"), expected: original)
        #expect(copy.isSymlink && copy.volume != nil, "an attributed link copied exactly is accepted, with its volume")
    }

    /// fable-review 19:06 (E): a file or folder copy that is accepted carries exactly the original's user attributes:
    /// one put on the engine's target beforehand either does not survive the copy or the copy is refused.
    @Test func anAcceptedFileOrFolderCopyCarriesNoAttributeTheOriginalLacks() async throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a.txt", "hello")
        try FileManager.default.createDirectory(atPath: d.p("f/inner"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: d.p("box/f"), withIntermediateDirectories: true)
        try d.file("box/a.txt", "")
        setAttribute(d.p("box/a.txt"), "com.example.extra", "someone else's")
        setAttribute(d.p("box/f"), "com.example.extra", "someone else's")
        let top = try FileOps.openFolder(d.path), box = try FileOps.openFolder(d.p("box"))
        for (name, isFolder) in [("a.txt", false), ("f", true)] {
            let source = try #require(FileIdentity.of(d.p(name))), target = try #require(FileIdentity.of(d.p("box/" + name)))
            do {
                if isFolder { try FileOps.copyFolderVerified(from: .init(in: top, name), expected: source, into: box, name, target: target) }
                else { try FileOps.copyFileVerified(from: .init(in: top, name), expected: source, into: box, name, target: target) }
                #expect(getxattr(d.p("box/" + name), "com.example.extra", nil, 0, 0, XATTR_NOFOLLOW) < 0,
                        "\(name): a copy carrying an attribute the original lacks was accepted")
            } catch is FileOps.Failure {
                // refused: also right
            }
        }
    }

    // MARK: AS-051/AS-052: an item is known by its volume's UUID and its inode

    @Test func anItemIsTheSameOnlyByItsVolumeAndItsInode() throws {
        let d = try TempDir(); defer { d.remove() }
        try d.file("a.txt", "x")
        let seen = try #require(FileIdentity.of(d.p("a.txt")))
        #expect(seen.volume != nil, "a volume this app accepts reports its UUID")
        let folder = try FileOps.openFolder(d.path)
        #expect(FileOps.identity(in: folder, "a.txt")?.isSameItem(seen) == true)
        #expect(folder.volume == seen.volume && FileOps.volumeUUID(fd: folder.fd) == seen.volume)
        var replugged = seen; replugged.device += 7                 // the same disk back under another number
        #expect(replugged.isSameItem(seen))
        var other = seen; other.volume = UUID()                    // another disk, the same numbers
        #expect(!other.isSameItem(seen))
        var unknown = seen; unknown.volume = nil                   // no volume: the same as nothing, not even itself
        #expect(!unknown.isSameItem(seen) && !seen.isSameItem(unknown) && !unknown.isSameItem(unknown))
        // A snapshot the same way, and one encoded before the field existed decodes without a volume and matches nothing.
        let snapshot = try #require(FileSnapshot.of(d.p("a.txt")))
        #expect(snapshot.volume == seen.volume && snapshot.isSameObject(as: snapshot))
        let decoded = try JSONDecoder().decode(FileSnapshot.self, from: JSONEncoder().encode(snapshot))
        #expect(decoded == snapshot)
        let old = #"{"device":\#(snapshot.device),"fileID":\#(snapshot.fileID),"size":1,"modifiedNanoseconds":\#(snapshot.modifiedNanoseconds),"changedNanoseconds":\#(snapshot.changedNanoseconds),"kind":"file"}"#
        let older = try JSONDecoder().decode(FileSnapshot.self, from: Data(old.utf8))
        #expect(older.volume == nil && !older.isSameObject(as: snapshot) && !snapshot.isSameObject(as: older))
    }

    /// The UUID and the inode are one observation: a folder this process may not open is asked through a held folder
    /// on the same volume, or the identity carries no volume (never a device number matched afterwards).
    @Test func aFolderThatCannotBeOpenedIsAskedThroughAHeldFolderOrNotAtAll() throws {
        let d = try TempDir(); defer { _ = chmod(d.p("shut"), 0o700); d.remove() }
        try d.file("shut/a.txt", "x")
        let expected = try #require(FileIdentity.of(d.p("shut/a.txt")))
        #expect(chmod(d.p("shut"), 0o100) == 0)                    // searchable, not readable: open fails, lstat works
        let bare = try #require(FileIdentity.of(d.p("shut/a.txt")))
        #expect(bare.volume == nil && !bare.isSameItem(expected))
        let witness = try FileOps.openFolder(d.path)
        let held = try #require(FileIdentity.of(d.p("shut/a.txt"), witness: witness))
        #expect(held.isSameItem(expected))
    }

    /// The journal: a step recorded without the volume proves nothing and says so (never 'did not start'); one recorded
    /// with it is recognised even when its disk comes back under another number (AS-051), and not when the volume differs.
    @Test(arguments: ["no volume", "another number", "another volume"])
    func recoveryKnowsTheCopyFolderByItsVolume(_ record: String) async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        let url = d.url
        try d.file("src.txt", "hello world")
        let run = UUID(), step = UUID()
        let box = "Dest/.squaredaway-partial-\(run.uuidString.prefix(8))-\(step.uuidString.prefix(8))"
        try FileManager.default.createDirectory(atPath: d.p(box), withIntermediateDirectories: true)
        try d.file(box + "/src.txt", "hello")
        let original = try #require(FileIdentity.of(d.p("src.txt"))), boxID = try #require(FileIdentity.of(d.p(box)))
        let partial = try #require(FileIdentity.of(d.p(box + "/src.txt")))
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "x", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: d.p("src.txt"), toPath: d.p("Dest/src.txt"),
                               tag: nil, state: .pending, message: nil, device: nil, inode: nil, resultIdentity: nil,
                               tempPath: nil, copyInode: nil, sourceTrashPath: nil, crossVolume: false, tagWasPresent: nil)])
        try await r.log.markStarted(step, original: original, tempPath: d.p(box), crossVolume: true)
        try await r.log.recordTempIdentity(step, boxID)
        try await r.log.recordCopy(step, partial, verified: false)
        let db = try SQLiteDatabase(path: Paths.join(Paths.canonicalFolder(r.support.p("Journal")), "operations.sqlite"))
        switch record {
        case "no volume":
            try db.run("UPDATE entries SET original_volume=NULL, temp_volume=NULL, copy_volume=NULL WHERE id=?", [.text(step.uuidString)])
        case "another number":
            try db.run("UPDATE entries SET device=device+7, temp_device=temp_device+7, copy_device=copy_device+7 WHERE id=?", [.text(step.uuidString)])
        default:
            try db.run("UPDATE entries SET original_volume=?, temp_volume=?, copy_volume=? WHERE id=?",
                       [.text(UUID().uuidString), .text(UUID().uuidString), .text(UUID().uuidString), .text(step.uuidString)])
        }
        try await r.log.recoverInterrupted(grants: { [url] })
        let entry = try #require(try await r.log.run(id: run)?.entries.first)
        switch record {
        case "no volume":
            #expect(entry.state == .needsRecovery && entry.message?.contains("without the lasting identity of its disk") == true,
                    "a record without the volume was settled as \(entry.state): \(entry.message ?? "")")
            #expect(d.exists(box), "a copy folder recorded without its volume was removed")
        case "another number":
            #expect(!d.exists(box), "the copy folder was not recognised when its disk came back under another number")
            #expect(entry.state == .skipped)
        default:
            #expect(d.exists(box), "a copy folder recorded on another volume was removed")
        }
        #expect(d.read("src.txt") == "hello world")
    }

    /// astra 19:19 (fable's UnpluggedDuringUndoTests is the image-level guard): an undo interrupted after the original
    /// came back, whose copy is recorded on a disk that is not the one at its place now, is never settled 'undone';
    /// it stays to be undone and its message names the copy. With the copy's own disk there, it settles as before.
    @Test(arguments: [true, false])
    func anInterruptedUndoWhoseCopyDiskIsAwayStaysToBeUndone(_ away: Bool) async throws {
        let d = try TempDir(); defer { d.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("src.txt", "hello")
        try d.file("Dest/copy.txt", "hello")
        let run = UUID(), step = UUID()
        let original = try #require(FileIdentity.of(d.p("src.txt")))
        var copy = try #require(FileIdentity.of(d.p("Dest/copy.txt")))
        let seen = try #require(FileSnapshot.of(d.p("Dest/copy.txt")))
        let volume = away ? UUID() : try #require(seen.volume)      // away: the copy was made on a disk that is not here
        copy.volume = volume
        let result = FileSnapshot(device: seen.device, fileID: seen.fileID, size: seen.size, modifiedNanoseconds: seen.modifiedNanoseconds,
                                  changedNanoseconds: seen.changedNanoseconds, kind: seen.kind, volume: volume)
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "x", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: d.p("src.txt"), toPath: d.p("Dest/copy.txt"),
                               tag: nil, state: .pending, message: nil, device: nil, inode: nil, resultIdentity: nil,
                               tempPath: nil, copyInode: nil, sourceTrashPath: nil, crossVolume: false, tagWasPresent: nil)])
        try await r.log.markStarted(step, original: original, crossVolume: true)
        try await r.log.recordCopy(step, copy, verified: true)
        try await r.log.finish(step, .done, result: result)
        try await r.log.finishRun(run, completion: .completed)
        try await r.log.markUndoing(step)                              // the original is back; the app stops here
        let url = d.url
        try await r.log.recoverInterrupted(grants: { [url] })
        let entry = try #require(try await r.log.run(id: run)?.entries.first)
        if away {
            #expect(entry.state == .done, "an undo whose copy is on a disk that is away was settled \(entry.state)")
            #expect(entry.message?.contains(d.p("Dest/copy.txt")) == true, "the copy on the disk that is away is not named: \(entry.message ?? "none")")
            #expect(try await r.log.run(id: run)?.isUndone == false)
        } else {
            #expect(entry.state == .done, "the copy is still here, so the undo is not finished")
            #expect(entry.message == nil)
        }
        #expect(d.read("src.txt") == "hello" && d.read("Dest/copy.txt") == "hello")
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
