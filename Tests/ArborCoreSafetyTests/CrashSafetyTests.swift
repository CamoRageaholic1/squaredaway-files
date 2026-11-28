import Darwin
import Foundation
import Testing
@testable import ArborCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct CrashSafetyTests {
    @Test func killedRunCanBeRecoveredAfterRelaunch() async throws {
        let f = try SafetyFixture()
        let a = try f.file("first", "A"); let b = try f.file("second", "B")
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["--filter", "CrashSafetyTests/crashChildProbe"]
        var environment = ProcessInfo.processInfo.environment
        environment["ARBOR_SAFETY_CRASH_FIXTURE"] = f.base.path
        child.environment = environment
        child.standardOutput = FileHandle.nullDevice; child.standardError = FileHandle.nullDevice
        try child.run()
        let deadline = Date().addingTimeInterval(15)
        while child.isRunning && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        child.waitUntilExit()
        #expect(child.terminationReason == .exit && child.terminationStatus == 86)
        #expect(!f.exists(a)); #expect(try f.content(b) == "B")
        let e = try SafetyRuntime.engine(supportDirectory: f.support)
        _ = try await e.roots.restoreRoots()
        let run = try #require(try await e.undoer.lastRun())
        #expect(run.entries.count == 2) // All intents, including the unexecuted second item.
        #expect(run.entries.contains { $0.fromPath == a.path })
        #expect(run.entries.contains { $0.fromPath == b.path })
        _ = try await e.undoer.undo(run)
        #expect(try f.content(a) == "A"); #expect(try f.content(b) == "B")
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ARBOR_SAFETY_CRASH_FIXTURE"] != nil))
    func crashChildProbe() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["ARBOR_SAFETY_CRASH_FIXTURE"])
        let base = URL(fileURLWithPath: path)
        // Only the parent-created, uniquely named fixture may be touched by this subprocess.
        try #require(base.lastPathComponent.hasPrefix("ArborSafety-"))
        let root = base.appendingPathComponent("root")
        let e = try SafetyRuntime.engine(supportDirectory: base.appendingPathComponent("support"))
        try await e.roots.addRoot(root)
        let items = ["first", "second"].map {
            PlanItem(ruleID: UUID(), ruleName: "Crash probe",
                op: .move(from: root.appendingPathComponent($0), to: root.appendingPathComponent($0 + "-moved")))
        }
        let preview = try await e.planner.plan(manual: items.map(\.op), roots: [root])
        _ = try await e.applier.apply(preview) { progress in
            if progress.completed == 1 { _exit(86) } // No defers, shutdown, or final-log write.
        }
        Issue.record("Crash probe did not receive a completed-item progress callback")
    }

    @Test func operationLogDoesNotContainFileContents() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let canary = "PRIVATE-FILE-BYTES-\(UUID().uuidString)"
        let source = try f.file("source", canary)
        _ = try await f.apply(e, [f.item(.move(from: source, to: f.root.appendingPathComponent("dest")))])
        let snapshot = try f.snapshot(f.support)
        #expect(!snapshot.isEmpty)
        for entry in snapshot.values {
            if let bytes = entry.bytes { #expect(bytes.range(of: Data(canary.utf8)) == nil) }
        }
    }
}
