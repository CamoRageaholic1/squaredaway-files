import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

/// fable-review's X5 (2026-11-28 16:32): a preview only plans. It must not OPEN the items it plans to move:
/// the contract says an iCloud placeholder is never read and a pipe, device or socket is never opened. No
/// test can hold a real placeholder, but a named pipe can tell whether anyone opened it: a writer that
/// opens a pipe waits until somebody opens it for reading. So the pipe is the witness. Nothing is moved.
@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct PreviewOpensNothingTests {
    /// A pipe in the fixture with a writer waiting on it. `wasOpened` turns true the moment anyone opens the
    /// pipe for reading. `release()` lets the writer go at the end, whatever happened.
    private final class Witness: @unchecked Sendable {
        let path: String
        private let opened = Mutex<Bool>(false), started = Mutex<Bool>(false)
        init(_ url: URL) throws {
            path = url.path
            guard mkfifo(path, 0o600) == 0 else { throw FixtureError.spawn(errno) }
            let path = path, opened = opened, started = started
            Thread.detachNewThread {
                started.set(true)
                let fd = open(path, O_WRONLY)          // returns only once someone opens the pipe for reading
                opened.set(true)
                if fd >= 0 { close(fd) }
            }
            while !started.get() { usleep(1_000) }
            usleep(200_000)                             // let the writer reach its open
        }
        var wasOpened: Bool { opened.get() }
        func release() {
            let reader = open(path, O_RDONLY | O_NONBLOCK)
            var waited = 0
            while !opened.get() && waited < 300 { usleep(10_000); waited += 1 }
            if reader >= 0 { close(reader) }
        }
    }

    @Test(arguments: ["move", "rename", "trash", "tag"])
    func aPreviewDoesNotOpenTheItemItPlans(_ step: String) async throws {
        let f = try SafetyFixture()
        let item = f.root.appendingPathComponent("witness-\(UUID().uuidString)")
        let into = f.root.appendingPathComponent("into", isDirectory: true)
        try f.fm.createDirectory(at: into, withIntermediateDirectories: false)
        let witness = try Witness(item)
        defer { witness.release() }
        try #require(!witness.wasOpened, "precondition: nobody has opened the pipe yet")
        let op: PlanItem.Op
        switch step {
        case "move": op = .move(from: item, to: into.appendingPathComponent(item.lastPathComponent))
        case "rename": op = .rename(from: item, to: f.root.appendingPathComponent("renamed-\(UUID().uuidString)"))
        case "trash": op = .trash(url: item)
        default: op = .addTag(url: item, tag: "Preview")
        }
        let root = f.root
        let plan = try await RulePlanner(grantedRoots: { [root] }, registry: PlanRegistry()).plan(manual: [op], roots: [root])
        usleep(200_000)
        let openedByPreview = witness.wasOpened
        var st = stat()
        let stillAPipe = lstat(item.path, &st) == 0 && st.st_mode & S_IFMT == S_IFIFO
        print("PREVIEW-NOTE X5 \(step): the preview opened the item: \(openedByPreview); the item is still a pipe at its place: \(stillAPipe); plan: \(plan.items.map { "blocked \($0.isBlocked) \($0.issues)" })")
        #expect(!openedByPreview, "the preview of a \(step) opened the item it only plans to act on")
        #expect(stillAPipe, "a preview changed the item")
    }
}
