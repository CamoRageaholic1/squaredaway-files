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
        case gone              // control: the copy deleted from its own disk
        case folderGone        // control: Dest itself removed (the walk-up case)
        case movedAway         // control: the seam moves the copy alone out of an unchanged Dest
        case anotherItem       // control: another file proved at the copy's name; never touched
        var hidesTheCopy: Bool { [.notSearchable, .notOpenable, .injectedError, .noVolume, .parentReplaced].contains(self) }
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

    /// The original at src.txt, the verified copy at Dest/copy.txt, journaled as the engine does. `.done`: the move
    /// finished (the original came back by hand: undo only has the copy left to send to the Trash). `.undoing`: an
    /// undo stopped after the original came back. `.started`: the move stopped after the verified mark.
    private func seed(_ state: OperationLog.State) async throws -> Seeded {
        let d = try TempDir()
        let r = try Rig(d)
        try d.file("src.txt", "hello")
        try d.file("Dest/copy.txt", "hello")
        let run = UUID(), step = UUID()
        let original = try #require(FileIdentity.of(d.p("src.txt")))
        let copy = try #require(FileIdentity.of(d.p("Dest/copy.txt")))
        let result = try #require(FileSnapshot.of(d.p("Dest/copy.txt")))
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "x", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: d.p("src.txt"), toPath: d.p("Dest/copy.txt"),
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
        case .parentReplaced:
            let once = Once()
            FileOps.lookSeam = { path in
                guard path == copy, once.first() else { return nil }
                rename(dest, dest + ".old"); mkdir(dest, 0o755); rename(dest + ".old/copy.txt", copy)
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
        case (.notSearchable, .unknown(let why)), (.notOpenable, .unknown(let why)), (.noVolume, .unknown(let why)),
             (.parentReplaced, .unknown(let why)):
            #expect(!why.isEmpty)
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
}
