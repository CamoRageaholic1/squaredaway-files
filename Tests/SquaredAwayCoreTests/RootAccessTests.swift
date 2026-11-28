import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

@Suite("RootAccess", .serialized)
struct RootAccessTests {
    private func support(_ t: TempDir) -> URL { t.at("support") }
    private func mode(_ path: String) -> mode_t {
        var st = stat(); _ = stat(path, &st); return st.st_mode & 0o777
    }
    private func roots(_ t: TempDir) -> String { Paths.join(Paths.standardized(support(t)), "roots.plist") }

    @Test func addedRootComesBackFromANewInstance() async throws {
        let t = try TempDir("roots-restore"); defer { t.remove() }
        let folder = try t.folder("Downloads")
        let first = RootAccess(supportDirectory: support(t))
        try await first.addRoot(folder)
        await first.stopAccessingAll()

        let second = RootAccess(supportDirectory: support(t))
        let restored = try await second.restoreRoots()
        #expect(restored.map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Downloads"))])
        #expect(await second.currentRoots().count == 1)
        await second.stopAccessingAll()
        #expect(await second.currentRoots().isEmpty)
    }

    @Test func storageIsPrivate() async throws {
        let t = try TempDir("roots-modes"); defer { t.remove() }
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(try t.folder("A"))
        #expect(mode(Paths.standardized(support(t))) == 0o700)
        #expect(mode(roots(t)) == 0o600)
        // Only an id, a path for display, and the bookmark: nothing about the folder's contents.
        let plist = try PropertyListSerialization.propertyList(from: Data(contentsOf: URL(fileURLWithPath: roots(t))), format: nil) as? [String: Any]
        let entry = (plist?["roots"] as? [[String: Any]])?.first
        #expect(Set(entry?.keys.map { $0 } ?? []) == ["id", "path", "bookmark", "scoped"])
        // No temp files left behind by the atomic write.
        let left = try FileManager.default.contentsOfDirectory(atPath: Paths.standardized(support(t)))
        #expect(left == ["roots.plist"])
    }

    @Test func addingTheSameFolderTwiceKeepsOneRoot() async throws {
        let t = try TempDir("roots-dupe"); defer { t.remove() }
        let folder = try t.folder("A")
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(folder)
        try await access.addRoot(folder)
        try await access.addRoot(URL(fileURLWithPath: folder.path.uppercased() == folder.path ? folder.path : folder.path))
        #expect(try await RootAccess(supportDirectory: support(t)).restoreRoots().count == 1)
    }

    @Test func restoringTwiceDoesNotDoubleStartOrDuplicate() async throws {
        let t = try TempDir("roots-twice"); defer { t.remove() }
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(try t.folder("A"))
        let a = try await access.restoreRoots()
        let b = try await access.restoreRoots()
        #expect(a == b)
        #expect(await access.currentRoots().count == 1)
        await access.stopAccessingAll()
        await access.stopAccessingAll()          // idempotent
        #expect(await access.currentRoots().isEmpty)
    }

    @Test func movedFolderIsFoundAgainAndItsPathRefreshed() async throws {
        let t = try TempDir("roots-moved"); defer { t.remove() }
        let old = try t.folder("Old")
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(old)
        await access.stopAccessingAll()
        try FileManager.default.moveItem(at: old, to: t.at("New"))

        let second = RootAccess(supportDirectory: support(t))
        let restored = try await second.restoreRoots()
        #expect(restored.map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("New"))])
        await second.stopAccessingAll()
        // The refreshed entry is what a third launch sees, and it still resolves.
        let third = try await RootAccess(supportDirectory: support(t)).restoreRoots()
        #expect(third.map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("New"))])
    }

    @Test func missingFolderIsSkippedButItsEntryIsKept() async throws {
        let t = try TempDir("roots-gone"); defer { t.remove() }
        let folder = try t.folder("Gone")
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(folder)
        await access.stopAccessingAll()
        try FileManager.default.removeItem(at: folder)
        let again = RootAccess(supportDirectory: support(t))
        #expect(try await again.restoreRoots().isEmpty)
        #expect(FileManager.default.fileExists(atPath: roots(t)), "the entry must survive an offline volume or a deleted folder")
    }

    @Test func restoreIssuesNameTheFoldersThatCameBackNot() async throws {
        let t = try TempDir("roots-issues"); defer { t.remove() }
        let keep = try t.folder("Keep"), gone = try t.folder("Gone")
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(keep); try await access.addRoot(gone)
        await access.stopAccessingAll()
        try FileManager.default.removeItem(at: gone)

        let again = RootAccess(supportDirectory: support(t))
        #expect(await again.lastRestoreIssues().isEmpty, "nothing to report before a restore")
        let restored = try await again.restoreRoots()
        #expect(restored.map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Keep"))])
        let issues = await again.lastRestoreIssues()
        #expect(issues.count == 1)
        #expect(issues.first?.path == Paths.canonicalFolder(t.p("Gone")))
        #expect(issues.first?.reason.isEmpty == false)
        await again.stopAccessingAll()
        // The next restore starts from a clean slate.
        try await again.removeRoot(URL(fileURLWithPath: Paths.canonicalFolder(t.p("Gone"))))
        _ = try await again.restoreRoots()
        #expect(await again.lastRestoreIssues().isEmpty)
    }

    @Test func aDamagedBookmarkIsReportedNotFatal() async throws {
        let t = try TempDir("roots-garbage"); defer { t.remove() }
        let good = try t.folder("Good")
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(good)
        await access.stopAccessingAll()
        // Replace the bookmark bytes with garbage but keep the file well-formed.
        let url = URL(fileURLWithPath: roots(t))
        var stored = try PropertyListDecoder().decode(RootAccess.Stored.self, from: Data(contentsOf: url))
        stored.roots.append(RootAccess.StoredRoot(id: UUID(), path: "/nowhere/garbage", bookmark: Data(repeating: 7, count: 64), scoped: true))
        try PropertyListEncoder().encode(stored).write(to: url)

        let again = RootAccess(supportDirectory: support(t))
        #expect(try await again.restoreRoots().count == 1)
        #expect(await again.lastRestoreIssues().map(\.path) == ["/nowhere/garbage"])
    }

    @Test func restoreDropsGrantsAnotherInstanceRemoved() async throws {               // AS-013
        let t = try TempDir("roots-reconcile"); defer { t.remove() }
        let keep = try t.folder("Keep"), drop = try t.folder("Drop")
        let a = RootAccess(supportDirectory: support(t)), b = RootAccess(supportDirectory: support(t))
        try await a.addRoot(keep); try await a.addRoot(drop)
        #expect(await a.currentRoots().count == 2)
        try await b.removeRoot(drop)                                     // another instance removes one
        let restored = try await a.restoreRoots()
        #expect(restored.map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Keep"))])
        #expect(await a.currentRoots().map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Keep"))],
                "after a restore, what is granted equals what was returned")
        try await b.removeRoot(keep)
        #expect(try await a.restoreRoots().isEmpty)
        #expect(await a.currentRoots().isEmpty)
    }

    @Test func restoreDropsGrantsThatNoLongerResolve() async throws {                   // AS-013
        let t = try TempDir("roots-unresolved"); defer { t.remove() }
        let folder = try t.folder("Gone")
        let a = RootAccess(supportDirectory: support(t))
        try await a.addRoot(folder)
        try FileManager.default.removeItem(at: folder)
        #expect(try await a.restoreRoots().isEmpty)
        #expect(await a.currentRoots().isEmpty, "a root that cannot be found must not stay granted")
    }

    @Test func aFolderThatCannotBeOpenedIsNotGrantedAndLeavesNothingBehind() async throws {   // found by the sandbox test
        let t = try TempDir("roots-noaccess"); defer { chmod(t.p("Closed"), 0o700); t.remove() }
        let closed = try t.folder("Closed")
        try #require(chmod(closed.path, 0) == 0)
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(closed) }
        #expect(await access.currentRoots().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: roots(t)), "a refused root is not saved")
    }

    @Test func restoreReportsAndDropsAGrantThatLostItsAccess() async throws {
        let t = try TempDir("roots-lostaccess"); defer { chmod(t.p("Shut"), 0o700); t.remove() }
        let shut = try t.folder("Shut"), fine = try t.folder("Fine")
        let a = RootAccess(supportDirectory: support(t))
        try await a.addRoot(shut); try await a.addRoot(fine)
        await a.stopAccessingAll()
        try #require(chmod(shut.path, 0) == 0)
        let b = RootAccess(supportDirectory: support(t))
        #expect(try await b.restoreRoots().map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Fine"))])
        #expect(await b.lastRestoreIssues().map(\.path) == [Paths.canonicalFolder(t.p("Shut"))])
        #expect(await b.currentRoots().map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Fine"))])
        try #require(chmod(shut.path, 0o700) == 0)
        #expect(try await b.restoreRoots().count == 2, "the entry was kept, so it comes back when access does")
    }

    @Test func aSupportFolderOthersCanWriteToIsRefused() async throws {                     // RA-2
        let t = try TempDir("roots-policy"); defer { chmod(Paths.standardized(support(t)), 0o700); t.remove() }
        let dir = Paths.standardized(support(t))
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        try #require(chmod(dir, 0o777) == 0)
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(try t.folder("A")) }
        #expect(!FileManager.default.fileExists(atPath: roots(t)))
        #expect(await access.currentRoots().isEmpty, "a root whose bookmark could not be saved is not granted")
    }

    @Test func removingARootForgetsItCompletely() async throws {
        let t = try TempDir("roots-remove"); defer { t.remove() }
        let a = try t.folder("A"), b = try t.folder("B")
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(a); try await access.addRoot(b)
        try await access.removeRoot(a)
        #expect(await access.currentRoots().map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("B"))])
        #expect(try await RootAccess(supportDirectory: support(t)).restoreRoots().map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("B"))])
        try await access.removeRoot(b)
        #expect(!FileManager.default.fileExists(atPath: roots(t)), "nothing is kept after the last root is removed")
        try await access.removeRoot(b)           // removing again is harmless
    }

    @Test(arguments: ["/", "/System", "/Library", "/Applications", "/usr", "/private", "/private/etc", "/Users", "/Volumes"])
    func protectedFoldersCannotBeRoots(path: String) async throws {
        let t = try TempDir("roots-protected"); defer { t.remove() }
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(URL(fileURLWithPath: path)) }
        #expect(!FileManager.default.fileExists(atPath: roots(t)))
    }

    @Test func foldersOnOtherVolumesAndCommonFoldersAreAllowed() async throws {
        let t = try TempDir("roots-allowed"); defer { t.remove() }
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(try t.folder("Downloads"))              // an ordinary folder deep in /private/var/folders
        #expect(await access.currentRoots().count == 1)
    }

    @Test func homeFolderItselfAndItsLibraryCannotBeRoots() async throws {
        let t = try TempDir("roots-home"); defer { t.remove() }
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(URL(fileURLWithPath: Paths.realHome)) }
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(URL(fileURLWithPath: Paths.realHome + "/Library")) }
    }

    @Test func aFileOrMissingPathCannotBeARoot() async throws {
        let t = try TempDir("roots-notfolder"); defer { t.remove() }
        let file = try t.file("plain.txt")
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.notAFolder(path: Paths.canonicalFolder(file.path))) { try await access.addRoot(file) }
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(t.at("nope")) }
    }

    @Test func aLinkIsStoredAsItsTarget() async throws {
        let t = try TempDir("roots-link"); defer { t.remove() }
        _ = try t.folder("Real")
        _ = try t.link("alias", to: t.p("Real"))
        let access = RootAccess(supportDirectory: support(t))
        try await access.addRoot(t.at("alias"))
        #expect(await access.currentRoots().map { Paths.standardized($0) } == [Paths.canonicalFolder(t.p("Real"))])
    }

    @Test func aLinkInsideAProtectedTreeIsRefused() async throws {
        let t = try TempDir("roots-link-sys"); defer { t.remove() }
        _ = try t.link("sneaky", to: "/System/Library")
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(t.at("sneaky")) }
    }

    @Test func damagedOrOversizedOrLinkedStoreFailsClosed() async throws {
        let t = try TempDir("roots-damaged"); defer { t.remove() }
        let dir = Paths.standardized(support(t))
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let file = roots(t)

        try Data("not json".utf8).write(to: URL(fileURLWithPath: file))
        await #expect(throws: SquaredAwayError.self) { _ = try await RootAccess(supportDirectory: support(t)).restoreRoots() }
        // A failed load must not be "repaired" by overwriting the file.
        #expect(try String(contentsOfFile: file, encoding: .utf8) == "not json")
        await #expect(throws: SquaredAwayError.self) { try await RootAccess(supportDirectory: support(t)).addRoot(try t.folder("A")) }
        #expect(try String(contentsOfFile: file, encoding: .utf8) == "not json")

        try FileManager.default.removeItem(atPath: file)
        try Data(repeating: 0x20, count: RootAccess.maximumFileBytes + 1).write(to: URL(fileURLWithPath: file))
        await #expect(throws: SquaredAwayError.self) { _ = try await RootAccess(supportDirectory: support(t)).restoreRoots() }

        try FileManager.default.removeItem(atPath: file)
        let decoy = try t.file("decoy.plist", "x")
        try FileManager.default.createSymbolicLink(atPath: file, withDestinationPath: decoy.path)
        await #expect(throws: SquaredAwayError.self) { _ = try await RootAccess(supportDirectory: support(t)).restoreRoots() }
    }

    @Test func unknownFormatVersionIsRefused() async throws {
        let t = try TempDir("roots-version"); defer { t.remove() }
        try FileManager.default.createDirectory(atPath: Paths.standardized(support(t)), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["version": 99, "roots": [Any]()] as [String: Any], format: .binary, options: 0)
            .write(to: URL(fileURLWithPath: roots(t)))
        await #expect(throws: SquaredAwayError.unsupportedFormatVersion(99)) { _ = try await RootAccess(supportDirectory: support(t)).restoreRoots() }
    }

    @Test func supportFolderThatIsALinkIsRefused() async throws {
        let t = try TempDir("roots-supportlink"); defer { t.remove() }
        let elsewhere = try t.folder("elsewhere")
        _ = try t.link("support", to: elsewhere.path)
        let access = RootAccess(supportDirectory: support(t))
        await #expect(throws: SquaredAwayError.self) { try await access.addRoot(try t.folder("A")) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
    }

    @Test func tooLooseSupportFolderIsTightened() async throws {
        let t = try TempDir("roots-loose"); defer { t.remove() }
        let dir = Paths.standardized(support(t))
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o755])
        try await RootAccess(supportDirectory: support(t)).addRoot(try t.folder("A"))
        #expect(mode(dir) == 0o700)
    }
}
