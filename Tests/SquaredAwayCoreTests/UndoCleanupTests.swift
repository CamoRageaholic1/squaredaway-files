import Foundation
import Testing
@testable import SquaredAwayCore

/// AS-026, AS-027/028 and SEC-052: a preview creates nothing, and a cross-volume cleanup never touches a copy
/// whose place is not inside the added folders.
@Suite(.serialized) struct UndoCleanupTests {
    @Test func aPreviewOnAFreshEngineCreatesNoJournal() async throws {
        let d = try TempDir(); defer { d.remove() }
        let support = try TempDir("support"); defer { support.remove() }
        let log = OperationLog(supportDirectory: support.url.appendingPathComponent("never"))
        let undoer = OperationUndoer(log: log, grantedRoots: { [d.url] })
        let unknown = OperationRun(id: UUID(), date: Date(), ruleSetName: "x", entries: [], isUndone: false, completion: .completed)
        await #expect(throws: SquaredAwayError.self) { try await undoer.undoPreview(for: unknown) }
        #expect(!FileManager.default.fileExists(atPath: support.p("never")))
    }

    @Test func aPreviewLeavesADamagedJournalWhereItIs() async throws {
        let d = try TempDir(); defer { d.remove() }
        let support = try TempDir("support"); defer { support.remove() }
        try FileManager.default.createDirectory(atPath: support.p("Journal"), withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let journal = support.p("Journal/operations.sqlite")
        let fd = open(journal, O_CREAT | O_WRONLY, 0o600); _ = "not a database at all, just bytes".withCString { write(fd, $0, 33) }; close(fd)
        let undoer = OperationUndoer(log: OperationLog(supportDirectory: support.url), grantedRoots: { [d.url] })
        let unknown = OperationRun(id: UUID(), date: Date(), ruleSetName: "x", entries: [], isUndone: false, completion: .completed)
        await #expect(throws: SquaredAwayError.self) { try await undoer.undoPreview(for: unknown) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: support.p("Journal")) == ["operations.sqlite"])
    }

    /// A journal entry that says "cross-volume, the original is still here, the copy is <a file outside every
    /// added folder>" (forged, or the copy's folder removed since): preview and undo block it, the file stays.
    @Test func aCopyOutsideTheAddedFoldersIsNeverSentToTheTrash() async throws {
        let d = try TempDir(); defer { d.remove() }
        let outside = try TempDir("outside"); defer { outside.remove() }
        let r = try Rig(d); defer { r.support.remove() }
        try d.file("original.txt", "mine")
        try outside.file("victim.txt", "never added")
        let original = try #require(FileIdentity.of(d.p("original.txt")))
        let run = UUID(), step = UUID()
        try await r.log.beginRun(id: run, date: Date(), ruleSetName: "forged", entries: [
            OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: d.p("original.txt"), toPath: outside.p("victim.txt"),
                               tag: nil, state: .pending, message: nil, device: nil, inode: nil, resultIdentity: nil,
                               tempPath: nil, copyInode: nil, sourceTrashPath: nil, crossVolume: false, tagWasPresent: nil)])
        try await r.log.markStarted(step, original: original, crossVolume: true)
        try await r.log.finish(step, .done, toPath: outside.p("victim.txt"), result: FileSnapshot.of(outside.p("victim.txt")))
        try await r.log.finishRun(run, completion: .completed)
        let stored = try #require(try await r.undoer.lastRun())

        let preview = try await r.undoer.undoPreview(for: stored)
        #expect(preview.entries.count == 1 && preview.blocked[step]?.contains("no longer added") == true)
        let report = try await r.undoer.undo(stored)
        #expect(report.restored == 0 && report.skipped.map(\.id) == [step])
        #expect(report.skipped.first?.message == preview.blocked[step])
        #expect(outside.read("victim.txt") == "never added" && d.read("original.txt") == "mine")
    }
}
