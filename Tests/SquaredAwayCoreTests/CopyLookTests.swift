import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// C1 (astra 23:59, chief 00:01; the plan as agreed with fable-review 00:05 and astra 00:06): a copy that cannot be
/// read is not a copy that is gone. Only ENOENT through a folder held on the copy's own disk (by its UUID), confirmed
/// by the path, or another item proved at its place, lets a step settle as if the copy were not there. Anything else
/// keeps a live undo retryable, keeps an undo stopped mid-way retryable at the next launch, and leaves a move stopped
/// after its verified copy uncertain. Each names the copy, and each finishes once the copy can be read.
/// One volume stands in for two: the step is journaled as cross-volume, its copy with its own UUID and inode.
@Suite(.serialized) struct CopyLookTests {
    /// What the copy's folder `Dest`, or the copy in it, is like when the engine looks.
    enum Copy: String, CaseIterable, Sendable {
        case readable          // control
        case notSearchable     // Dest at 0600: it opens and its UUID is read, then the lookup fails (EACCES)
        case notOpenable       // Dest at 0100: it does not open
        case injectedError     // the seam answers EIO for the copy
        case noVolume          // the seam: the disk there gives no UUID
        case parentReplaced    // the seam, between the open and the lookup: Dest renamed away, a new Dest holds the copy
        case parentReplacedOverAnother  // C2: the same, and another file takes the copy's name in the displaced Dest
        case parentReplacedWithCopy     // C2: Dest renamed away still holding the copy; the new Dest is empty
        case gone              // control: the copy deleted from its own disk
        case folderGone        // control: Dest itself removed (the walk-up case)
        case movedAway         // control: the seam moves the copy alone out of an unchanged Dest
        case anotherItem       // control: another file proved at the copy's name; never touched
        var hidesTheCopy: Bool {
            [.notSearchable, .notOpenable, .injectedError, .noVolume, .parentReplaced, .parentReplacedOverAnother,
             .parentReplacedWithCopy].contains(self)
        }
    }

    private struct Seeded {
        let d: TempDir
        let r: Rig
        let run: UUID
        let step: UUID
        var copyPath: String { d.p("Dest/copy.txt") }
        func entry() async throws -> OperationLog.Entry { try #require(try await r.log.run(id: run)?.entries.first) }
        func stored() async throws -> OperationRun { try #require(try await r.log.run(id: run)).publicRun }
        func remove() { chmod(d.p("Dest"), 0o755); d.remove(); r.support.remove() }
    }

    /// The original at src.txt (or `from`), the verified copy at Dest/copy.txt, journaled as the engine does. `.done`:
    /// the move finished (the original came back by hand: undo only has the copy left to send to the Trash).
    /// `.undoing`: an undo stopped after the original came back. `.started`: the move stopped after the verified mark.
    private func seed(_ state: OperationLog.State, from: String = "src.txt") async throws -> Seeded {
        let d = try TempDir()
        let r = try Rig(d)
        try d.file(from, "hello")
        try d.file("Dest/copy.txt", "hello")
        let run = UUID(), step = UUID()
        let original = try #require(FileIdentity.of(d.p(from)))
        let copy = try #require(FileIdentity.of(d.p("Dest/copy.txt")))
        let result = try #require(FileSnapshot.of(d.p("Dest/copy.txt")))
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "x", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: d.p(from), toPath: d.p("Dest/copy.txt"),
                               tag: nil, state: .pending, message: nil, device: nil, inode: nil, resultIdentity: nil,
                               tempPath: nil, copyInode: nil, sourceTrashPath: nil, crossVolume: false, tagWasPresent: nil)])
        try await r.log.markStarted(step, original: original, crossVolume: true)
        try await r.log.recordCopy(step, copy, verified: true)
        if state != .started {
            try await r.log.finish(step, .done, result: result)
            try await r.log.finishRun(run, completion: .completed)
        }
        if state == .undoing { try await r.log.markUndoing(step) }
        return Seeded(d: d, r: r, run: run, step: step)
    }

    /// Puts the copy, or its folder, into state `c`; returns what makes the copy readable again.
    private func make(_ c: Copy, _ s: Seeded) throws -> () -> Void {
        let dest = s.d.p("Dest"), copy = s.copyPath
        switch c {
        case .readable: return {}
        case .notSearchable: chmod(dest, 0o600); return { chmod(dest, 0o755) }
        case .notOpenable: chmod(dest, 0o100); return { chmod(dest, 0o755) }
        case .injectedError: FileOps.lookSeam = { $0 == copy ? .error(EIO) : nil }; return { FileOps.lookSeam = nil }
        case .noVolume: FileOps.lookSeam = { $0 == copy ? .noVolume : nil }; return { FileOps.lookSeam = nil }
        case .parentReplaced, .parentReplacedOverAnother, .parentReplacedWithCopy:
            let once = Once()
            FileOps.lookSeam = { path in
                guard path == copy, once.first() else { return nil }
                Self.displace(dest, "copy.txt", c)
                return nil
            }
            return { FileOps.lookSeam = nil }
        case .gone: unlink(copy); return {}
        case .folderGone: unlink(copy); rmdir(dest); return {}
        case .movedAway:
            let once = Once(), elsewhere = s.d.p("elsewhere.txt")
            FileOps.lookSeam = { path in
                guard path == copy, once.first() else { return nil }
                rename(copy, elsewhere)
                return nil
            }
            return { FileOps.lookSeam = nil }
        case .anotherItem: unlink(copy); try s.d.file("Dest/copy.txt", "other"); return {}
        }
    }

    /// `folder` is renamed to `folder.old` and a new, empty folder is made at its path. `.parentReplaced`: the item
    /// `name` moves into the new folder (the displaced one answers ENOENT). `.parentReplacedOverAnother` (C2): the
    /// same, and another file takes its name in the displaced folder. `.parentReplacedWithCopy` (C2): the item stays
    /// in the displaced folder.
    private static func displace(_ folder: String, _ name: String, _ c: Copy) {
        let old = folder + ".old"
        rename(folder, old); mkdir(folder, 0o755)
        guard c != .parentReplacedWithCopy else { return }
        rename(old + "/" + name, folder + "/" + name)
        guard c == .parentReplacedOverAnother else { return }
        // Plain POSIX: Foundation's atomic createFile fails here (EPERM) while the look holds the folder.
        let fd = open(old + "/" + name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        guard fd >= 0 else { return }
        _ = "other".withCString { write(fd, $0, 5) }
        close(fd)
    }

    private final class Once: @unchecked Sendable {
        private var done = false
        func first() -> Bool { defer { done = true }; return !done }
    }

    private final class Counter: @unchecked Sendable {
        private var n = 0
        func next() -> Int { n += 1; return n }
    }

    @Test(arguments: Copy.allCases)
    func theLookAnswersOnlyWhatItCanProve(_ c: Copy) async throws {
        let s = try await seed(.done); defer { s.remove() }
        let copy = try #require(FileIdentity.of(s.copyPath)), volume = try #require(copy.volume)
        let restore = try make(c, s); defer { restore() }
        let answer = FileOps.look(s.copyPath, onVolume: volume)
        switch (c, answer) {
        case (.readable, .present(let now)): #expect(now.isSameItem(copy))
        case (.anotherItem, .present(let now)): #expect(!now.isSameItem(copy) && now.volume == volume)
        case (.gone, .absent), (.folderGone, .absent), (.movedAway, .absent): break
        case (.notSearchable, .unknown(let why)), (.notOpenable, .unknown(let why)), (.noVolume, .unknown(let why)):
            #expect(!why.isEmpty)
        case (.parentReplaced, .unknown(let why)), (.parentReplacedOverAnother, .unknown(let why)),
             (.parentReplacedWithCopy, .unknown(let why)):
            // C2: what the displaced folder holds at the name (nothing, another file, or the copy) is never an answer.
            #expect(why.contains("changed while it was checked"), "\(c): \(why)")
            let held: String? = c == .parentReplacedOverAnother ? "other" : c == .parentReplacedWithCopy ? "hello" : nil
            #expect(s.d.read("Dest.old/copy.txt") == held, "\(c): the displaced folder does not hold what this case is about")
        case (.injectedError, .unknown(let why)): #expect(why == String(cString: strerror(EIO)))
        default: Issue.record("\(c): the look answered \(answer)")
        }
        if c == .readable {
            if case .away = FileOps.look(s.copyPath, onVolume: UUID()) {} else { Issue.record("a record from another disk was not answered as away") }
            if case .unknown = FileOps.look(s.copyPath, onVolume: nil) {} else { Issue.record("a record without its disk was answered") }
        }
    }

    @Test(arguments: [Copy.readable, .notSearchable, .notOpenable, .injectedError, .noVolume, .gone, .folderGone, .movedAway, .anotherItem])
    func aLiveUndoNeverTakesACopyItCannotReadAsGone(_ c: Copy) async throws {
        let s = try await seed(.done); defer { s.remove() }
        var restore = try make(c, s); defer { restore() }
        let preview = try await s.r.undoer.undoPreview(for: try await s.stored())
        let report = try await s.r.undoer.undo(try await s.stored())
        if c.hidesTheCopy {
            let said = try #require(preview.blocked[s.step], "\(c): the preview promised to undo a step whose copy it cannot read")
            #expect(said.contains(s.copyPath) && said.contains("could not be checked"), "\(c): \(said)")
            #expect(report.restored == 0 && report.skipped.first?.message == said, "\(c): \(report.skipped.map(\.message))")
            let refused = try await s.entry().state
            #expect(refused == .done, "\(c): an undo whose copy could not be read was recorded \(refused)")
            #expect(try await s.r.log.run(id: s.run)?.isUndone == false)
            restore(); restore = {}
            let again = try await s.r.undoer.undo(try await s.stored())
            #expect(again.restored == 1, "\(c): once the copy can be read, undo does not finish: \(again.skipped.map(\.message))")
            #expect(!FileIdentity.exists(s.copyPath), "\(c): the copy is still at its place after the undo finished")
        } else {
            #expect(preview.blocked[s.step] == nil, "\(c): \(preview.blocked[s.step] ?? "")")
            #expect(report.restored == 1, "\(c): \(report.skipped.map(\.message))")
            if c == .anotherItem {
                #expect(s.d.read("Dest/copy.txt") == "other", "another item at the copy's name was touched")
            } else {
                #expect(!FileIdentity.exists(s.copyPath))
            }
        }
        #expect(try await s.entry().state == .undone)
        #expect(s.d.read("src.txt") == "hello")
    }

    @Test(arguments: Copy.allCases)
    func anUndoStoppedMidWayIsSettledByOneLookAtItsCopy(_ c: Copy) async throws {
        let s = try await seed(.undoing); defer { s.remove() }
        var restore = try make(c, s); defer { restore() }
        let url = s.d.url
        try await s.r.log.recoverInterrupted(grants: { [url] })
        let entry = try await s.entry()
        if c.hidesTheCopy {
            #expect(entry.state == .done, "\(c): an undo whose copy could not be read was settled \(entry.state)")
            #expect(entry.message?.contains(s.copyPath) == true && entry.message?.contains("could not be checked") == true,
                    "\(c): the copy is not named with the state it caused: \(entry.message ?? "none")")
            #expect(try await s.r.log.run(id: s.run)?.isUndone == false)
            restore(); restore = {}
            let report = try await s.r.undoer.undo(try await s.stored())
            #expect(report.restored == 1, "\(c): once the copy can be read, undo does not finish: \(report.skipped.map(\.message))")
            #expect(!FileIdentity.exists(s.copyPath))
            #expect(try await s.entry().state == .undone)
        } else if c == .readable {
            #expect(entry.state == .done && entry.message == nil, "\(c): \(entry.state) \(entry.message ?? "")")
        } else {
            #expect(entry.state == .undone && entry.message == nil, "\(c): \(entry.state) \(entry.message ?? "")")
        }
        #expect(s.d.read("src.txt") == "hello")
    }

    /// The seam cannot reach this read (the settle proves a found copy by its own read first), so only the cases a
    /// disk can show: at 0100 the copy is still proved, by lstat while a folder on the same disk is held.
    @Test(arguments: [Copy.readable, .notSearchable, .notOpenable, .gone, .folderGone, .anotherItem])
    func aMoveStoppedAfterItsVerifiedCopyIsNeverSkippedOverACopyItCannotRead(_ c: Copy) async throws {
        let s = try await seed(.started); defer { s.remove() }
        var restore = try make(c, s); defer { restore() }
        let url = s.d.url
        try await s.r.log.recoverInterrupted(grants: { [url] })
        let entry = try await s.entry()
        switch c {
        case .notSearchable:
            #expect(entry.state == .needsRecovery, "a move whose verified copy could not be read was settled \(entry.state)")
            #expect(entry.message?.contains(s.copyPath) == true && entry.message?.contains("could not be checked") == true,
                    "the copy is not named: \(entry.message ?? "none")")
            let unread = try await s.r.undoer.recoveryReport(for: try await s.stored())
            #expect(unread.items.first?.explanation.contains("A verified copy may be at \(s.copyPath)") == true,
                    "\(unread.items.first?.explanation ?? "no item")")
            restore(); restore = {}
            let read = try await s.r.undoer.recoveryReport(for: try await s.stored())
            #expect(read.items.first?.explanation.contains("A verified copy is at \(s.copyPath)") == true,
                    "\(read.items.first?.explanation ?? "no item")")
        case .readable, .notOpenable:
            #expect(entry.state == .done, "\(c): \(entry.state) \(entry.message ?? "")")
        default:
            #expect(entry.state == .skipped, "\(c): \(entry.state) \(entry.message ?? "")")
        }
        #expect(s.d.read("src.txt") == "hello")
    }

    /// astra 00:06 (3): the check before the change passes, the one at the action fails.
    @Test func anErrorOnlyAtTheActionLeavesTheCopyNamedAndTheUndoRetryable() async throws {
        let s = try await seed(.done); defer { s.remove() }
        let copy = s.copyPath, calls = Counter()
        FileOps.lookSeam = { path in
            guard path == copy else { return nil }
            return calls.next() > 1 ? .error(EIO) : nil
        }
        defer { FileOps.lookSeam = nil }
        let report = try await s.r.undoer.undo(try await s.stored())
        let said = report.skipped.first?.message ?? ""
        #expect(report.restored == 0 && said.hasPrefix("The original is back") && said.contains(copy)
                    && said.contains(String(cString: strerror(EIO))), "\(said)")
        #expect(try await s.entry().state == .done)
        #expect(s.d.read("Dest/copy.txt") == "hello" && s.d.read("src.txt") == "hello")
        FileOps.lookSeam = nil
        let again = try await s.r.undoer.undo(try await s.stored())
        #expect(again.restored == 1, "\(again.skipped.map(\.message))")
        #expect(!FileIdentity.exists(copy))
        #expect(try await s.entry().state == .undone)
    }

    /// C2 (astra 04:59, chief 05:02; the plan as agreed with fable-review 05:03 and astra 05:03): Dest is displaced
    /// between the open and the lookup, at the undo's first look at its copy (the check before the change) or at its
    /// last (at the Trash). Whether another file or the copy itself is then at the name in the displaced folder, the
    /// step does not finish: it stays done, names the copy, touches nothing, and finishes on the next undo.
    @Test(arguments: [Copy.parentReplacedOverAnother, .parentReplacedWithCopy], [1, 2])
    func aLiveUndoNeverSettlesThroughADisplacedFolder(_ c: Copy, _ at: Int) async throws {
        let s = try await seed(.done); defer { s.remove() }
        let dest = s.d.p("Dest"), copy = s.copyPath, calls = Counter()
        FileOps.lookSeam = { path in
            guard path == copy, calls.next() == at else { return nil }
            Self.displace(dest, "copy.txt", c)
            return nil
        }
        defer { FileOps.lookSeam = nil }
        let report = try await s.r.undoer.undo(try await s.stored())
        let said = report.skipped.first?.message ?? ""
        #expect(report.restored == 0 && said.contains(copy) && said.contains("could not be checked")
                    && said.contains("changed while it was checked"), "\(c) at look \(at): \(said)")
        #expect(try await s.entry().state == .done)
        #expect(try await s.r.log.run(id: s.run)?.isUndone == false)
        let displaced = c == .parentReplacedOverAnother ? "other" : "hello"
        #expect(s.d.read("Dest.old/copy.txt") == displaced && s.d.read("src.txt") == "hello")
        if c == .parentReplacedOverAnother { #expect(s.d.read("Dest/copy.txt") == "hello") }
        FileOps.lookSeam = nil
        let again = try await s.r.undoer.undo(try await s.stored())
        #expect(again.restored == 1, "\(c) at look \(at): \(again.skipped.map(\.message))")
        #expect(!FileIdentity.exists(copy))
        #expect(s.d.read("Dest.old/copy.txt") == displaced, "\(c): the item left in the displaced folder was touched")
        #expect(try await s.entry().state == .undone)
    }

    /// C2, astra 05:03: Recovery.verifiedCopyDoubt (Recovery.swift:266-268). A move stopped after its verified copy;
    /// when the settle first reads the copy's place another file is there, and then, between the look's open and its
    /// lookup, a folder holding the real copy is put at the recorded path. The move stays uncertain and names the
    /// copy; it is never skipped as if the copy were not there.
    @Test func aVerifiedCopyBehindADisplacedFolderLeavesTheMoveUncertain() async throws {
        let s = try await seed(.started); defer { s.remove() }
        let dest = s.d.p("Dest"), next = s.d.p("Next"), copy = s.copyPath
        mkdir(next, 0o755)
        rename(copy, next + "/copy.txt")
        try s.d.file("Dest/copy.txt", "other")
        let once = Once()
        FileOps.lookSeam = { path in
            guard path == copy, once.first() else { return nil }
            rename(dest, dest + ".old"); rename(next, dest)
            return nil
        }
        defer { FileOps.lookSeam = nil }
        let url = s.d.url
        try await s.r.log.recoverInterrupted(grants: { [url] })
        let entry = try await s.entry()
        #expect(entry.state == .needsRecovery, "a move whose verified copy was behind a displaced folder was settled \(entry.state)")
        #expect(entry.message?.contains(copy) == true && entry.message?.contains("could not be checked") == true,
                "the copy is not named: \(entry.message ?? "none")")
        #expect(s.d.read("Dest.old/copy.txt") == "other" && s.d.read("Dest/copy.txt") == "hello" && s.d.read("src.txt") == "hello")
    }

    /// C2, astra 05:03: the report's look at a verified copy (RecoveryReporting.swift:108) through Dest displaced
    /// between the open and the lookup says the copy may be there: never that it is, and never nothing.
    @Test(arguments: [Copy.parentReplacedOverAnother, .parentReplacedWithCopy])
    func theReportNeverStatesACopySeenThroughADisplacedFolder(_ c: Copy) async throws {
        let s = try await seed(.started); defer { s.remove() }
        try await settleUncertain(s)
        let restore = try make(c, s); defer { restore() }
        let item = try #require(try await s.r.undoer.recoveryReport(for: try await s.stored()).items.first)
        #expect(item.explanation.contains("A verified copy may be at \(s.copyPath); it could not be checked")
                    && item.explanation.contains("changed while it was checked"), "\(c): \(item.explanation)")
        #expect(s.d.read("Dest.old/copy.txt") == (c == .parentReplacedOverAnother ? "other" : "hello"), "\(c): the fixture")
    }

    /// C2, astra 05:03: the report's look at the original (RecoveryReporting.swift:87) through its folder displaced
    /// between the open and the lookup: that place is reported as not checked; never as where the item is, nor as a
    /// place it is not.
    @Test(arguments: [Copy.parentReplacedOverAnother, .parentReplacedWithCopy])
    func theReportNeverPlacesAnOriginalSeenThroughADisplacedFolder(_ c: Copy) async throws {
        let s = try await seed(.started, from: "Src/src.txt"); defer { s.remove() }
        try await settleUncertain(s)
        let folder = s.d.p("Src"), from = s.d.p("Src/src.txt"), once = Once()
        FileOps.lookSeam = { path in
            guard path == from, once.first() else { return nil }
            Self.displace(folder, "src.txt", c)
            return nil
        }
        defer { FileOps.lookSeam = nil }
        let item = try #require(try await s.r.undoer.recoveryReport(for: try await s.stored()).items.first)
        #expect(!item.places.contains(.original(from)), "\(c): the original was placed where it was not proved: \(item.places)")
        #expect(item.explanation.contains("\(from) (") && item.explanation.contains("could not be checked, so it may be there"),
                "\(c): \(item.explanation)")
        #expect(s.d.read("Src.old/src.txt") == (c == .parentReplacedOverAnother ? "other" : "hello"), "\(c): the fixture")
    }

    /// A move stopped after its verified copy, settled while Dest cannot be searched: needsRecovery, as in the C1 test.
    private func settleUncertain(_ s: Seeded) async throws {
        let dest = s.d.p("Dest"), url = s.d.url
        chmod(dest, 0o600)
        try await s.r.log.recoverInterrupted(grants: { [url] })
        chmod(dest, 0o755)
        #expect(try await s.entry().state == .needsRecovery)
    }
}
