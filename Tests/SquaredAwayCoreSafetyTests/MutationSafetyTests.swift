import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct MutationSafetyTests {
    @Test func destinationExistsNeverOverwritten() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source.txt", "source")
        let target = try f.file("target.txt", "target")
        let preview = try await f.plan(e, .rename(template: "target.txt"), conditions: [.nameContains("source")])
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { $0.isBlocked })
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.allSatisfy { $0.outcome != .done })
        #expect(try f.content(source) == "source")
        #expect(try f.content(target) == "target")
    }

    @Test func stalePreviewDoesNotOverwriteNewDestination() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source", "original")
        let preview = try await f.plan(e, .rename(template: "target"))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { !$0.isBlocked })
        let target = try f.file("target", "new occupant")
        _ = try await e.applier.apply(preview, progress: { _ in })
        #expect(try f.content(source) == "original")
        #expect(try f.content(target) == "new occupant")
    }

    @Test func stalePreviewMustNotMoveReplacementSource() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source", "previewed file")
        let preview = try await f.plan(e, .rename(template: "target"))
        let movedByUser = f.root.appendingPathComponent("user-moved")
        try f.fm.moveItem(at: source, to: movedByUser)
        _ = try f.file("source", "unpreviewed replacement")
        _ = try await e.applier.apply(preview, progress: { _ in })
        #expect(try f.content(source) == "unpreviewed replacement")
        #expect(try f.content(movedByUser) == "previewed file")
        #expect(!f.exists(f.root.appendingPathComponent("target")))
    }

    @Test func twoSourcesOneDestinationLoseNeither() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("a", "A"); let b = try f.file("b", "B")
        let preview = try await f.plan(e, .rename(template: "same"))
        #expect(preview.items.count == 2)
        #expect(preview.items.filter { !$0.isBlocked }.count <= 1)
        _ = try await e.applier.apply(preview, progress: { _ in })
        let candidates = [a, b, f.root.appendingPathComponent("same")]
        let contents = try candidates.filter { f.exists($0) }.map { try f.content($0) }
        #expect(contents.sorted() == ["A", "B"])
    }

    @Test func caseOnlyRenamePreservesContentAndUndo() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("Report.txt", "case-sensitive payload")
        let target = f.root.appendingPathComponent("report.txt")
        let preview = try await f.plan(e, .rename(template: "report.txt"))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { !$0.isBlocked })
        #expect(preview.items.contains { $0.issues.contains(.caseOnlyRename) })
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        #expect(try f.content(target) == "case-sensitive payload")
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path) == ["report.txt"])
        let undo = try await e.undoer.undo(run)
        #expect(undo.restored == 1)
        #expect(try f.content(source) == "case-sensitive payload")
        #expect(try f.fm.contentsOfDirectory(atPath: f.root.path) == ["Report.txt"])
    }

    @Test(arguments: ["folder", "folder/child/moved"])
    func directoryCannotMoveIntoItself(destination: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.folder("folder")
        _ = try f.file("folder/child/data", "must survive")
        let before = try f.snapshot(f.root)
        let run = try await f.apply(e, [f.item(.move(from: source, to: f.root.appendingPathComponent(destination)))])
        #expect(run.entries.allSatisfy { $0.outcome != .done })
        #expect(try f.snapshot(f.root) == before)
    }

    @Test func explicitBlockingIssueIsHonored() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a")
        let target = try f.file("b", "occupied")
        let preview = try await e.planner.plan(manual: [.move(from: source, to: target)], roots: [f.root])
        #expect(preview.items.first?.isBlocked == true)
        // Even if the obstacle disappears, a preview the user saw as blocked cannot become executable.
        try f.fm.moveItem(at: target, to: f.root.appendingPathComponent("occupant-moved-away"))
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.count == 1)
        #expect(run.entries.first?.outcome == .skipped)
        #expect(f.exists(source)); #expect(!f.exists(target))
    }

    @Test func danglingDestinationSymlinkIsNotOverwritten() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "A")
        let target = f.root.appendingPathComponent("b")
        try f.fm.createSymbolicLink(atPath: target.path, withDestinationPath: "absent-target")
        _ = try await f.apply(e, [f.item(.move(from: source, to: target))])
        #expect(try f.content(source) == "A")
        #expect(try f.fm.destinationOfSymbolicLink(atPath: target.path) == "absent-target")
    }

    @Test func stalePreviewCannotEscapeThroughReplacedParent() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "A")
        let destination = try f.folder("destination")
        let preview = try await f.plan(e, .move(toFolder: "destination"))
        // Swap an empty, test-created directory for a link after preview.
        try f.fm.moveItem(at: destination, to: f.root.appendingPathComponent("old-destination"))
        try f.fm.createSymbolicLink(at: destination, withDestinationURL: f.outside)
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.allSatisfy { $0.outcome != .done })
        #expect(try f.content(source) == "A")
        #expect(!f.exists(f.outside.appendingPathComponent("a")))
    }

    @Test func manualPlanCannotInventGrantedRoot() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("ungranted", "outside", under: f.outside)
        let destination = f.outside.appendingPathComponent("moved")
        let forged = Plan(roots: [f.outside], items: [f.item(.move(from: source, to: destination))])
        do { _ = try await e.applier.apply(forged, progress: { _ in }) } catch { /* rejection is safe */ }
        #expect(try f.content(source) == "outside")
        #expect(!f.exists(destination))
    }

    @Test(arguments: ["../outside/escaped", "../../escaped", "/tmp/squaredaway-should-not-be-created", ".", "..", "a/b"])
    func hostileRenameCannotEscape(template: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source", "original")
        let before = try f.snapshot(f.root)
        // Preview only: a broken validator must never cause this test to write outside the fixture.
        do {
            let preview = try await f.plan(e, .rename(template: template))
            #expect(!preview.items.isEmpty)
            #expect(preview.items.allSatisfy { $0.isBlocked })
        } catch { /* rejected before constructing a plan */ }
        #expect(try f.content(source) == "original")
        #expect(try f.snapshot(f.root) == before)
    }

    @Test(arguments: ["/", "/System", "/Library", "/Applications", "/usr", "/bin", "/private",
                       FileManager.default.homeDirectoryForCurrentUser.path,
                       FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path])
    func protectedDestinationsAreBlocked(path: String) async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        _ = try f.file("unique-\(UUID().uuidString)")
        let preview = try await f.plan(e, .move(toFolder: path))
        #expect(preview.items.count == 1)
        #expect(preview.items.allSatisfy { $0.isBlocked && $0.issues.contains(.protectedPath) })
        // Never apply to a real protected path, even when testing an untrusted implementation.
    }

    @Test func outsideRootMoveIsRejectedEvenWithoutPreviewIssues() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("source", "intact")
        let target = f.outside.appendingPathComponent("escaped")
        _ = try await f.apply(e, [f.item(.move(from: source, to: target))])
        #expect(try f.content(source) == "intact"); #expect(!f.exists(target))
    }

    @Test(arguments: ["/", "/System", "/Library", "/Applications", "/usr", "/bin", "/private",
                       FileManager.default.homeDirectoryForCurrentUser.path,
                       FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library").path])
    func protectedPathsCannotBecomeSourceRoots(path: String) async throws {
        let f = try SafetyFixture()
        let e = try SafetyRuntime.engine(supportDirectory: f.support)
        var rejected = false
        do { try await e.roots.addRoot(URL(fileURLWithPath: path)) } catch { rejected = true }
        #expect(rejected)
        let roots = try await e.roots.restoreRoots()
        #expect(!roots.contains { $0.standardizedFileURL.path == path })
        await e.roots.stopAccessingAll()
        // Bookmark validation only: never scan, move, tag, or trash these real paths.
    }
}
