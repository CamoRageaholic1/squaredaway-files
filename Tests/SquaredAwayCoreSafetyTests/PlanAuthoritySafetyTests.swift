import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct PlanAuthoritySafetyTests {
    @Test func removingRootDuringRunPreventsTheNextMutation() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let a = try f.file("first", "A"); let b = try f.file("second", "B")
        let preview = try await e.planner.plan(manual: [
            .rename(from: a, to: f.root.appendingPathComponent("first-moved")),
            .rename(from: b, to: f.root.appendingPathComponent("second-moved"))
        ], roots: [f.root])
        let held = SafetyProgressLatch()
        let task = Task.detached {
            try await e.applier.apply(preview) { progress in
                if progress.completed == 1 && progress.current != nil { held.holdOnce() }
            }
        }
        let deadline = Date().addingTimeInterval(3)
        while !held.started && Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        #expect(held.started, "must pause between the two mutations")
        do { try await e.roots.removeRoot(f.root) }
        catch { held.release(); _ = try? await task.value; throw error }
        held.release()
        let run = try await task.value
        #expect(run.entries.first?.outcome == .done)
        #expect(run.entries.last?.outcome == .skipped)
        #expect(f.exists(b), "revoked source must remain untouched")
        #expect(!f.exists(f.root.appendingPathComponent("second-moved")))
    }

    private func expectInvalid(_ engine: SquaredAwayEngine, _ plan: Plan) async {
        do {
            _ = try await engine.applier.apply(plan, progress: { _ in })
            Issue.record("Caller-owned, edited or consumed plan was accepted")
        } catch SquaredAwayError.invalidPlan { /* required typed refusal */ }
        catch { Issue.record("Expected invalidPlan, got \(error)") }
    }

    @Test func forgedPlanCannotAuthorizeMutation() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "original")
        let destination = f.root.appendingPathComponent("b")
        let forged = Plan(roots: [f.root], items: [f.item(.move(from: source, to: destination))])
        await expectInvalid(e, forged)
        #expect(try f.content(source) == "original"); #expect(!f.exists(destination))
    }

    @Test func editedOperationOrClearedBlockerIsInvalid() async throws {
        let f = try SafetyFixture(); let e = try await f.live()
        let source = try f.file("a", "original"); let occupied = try f.file("b", "occupant")
        var preview = try await e.planner.plan(manual: [.move(from: source, to: occupied)], roots: [f.root])
        try #require(preview.items.count == 1 && preview.items[0].isBlocked)
        preview.items[0].issues = []
        await expectInvalid(e, preview)
        #expect(try f.content(source) == "original"); #expect(try f.content(occupied) == "occupant")
        var second = try await e.planner.plan(manual: [.rename(from: source, to: f.root.appendingPathComponent("safe"))], roots: [f.root])
        try #require(second.items.count == 1)
        second.items[0].op = .trash(url: source)
        await expectInvalid(e, second)
        #expect(try f.content(source) == "original")
    }

    @Test func replayAfterSuccessfulApplyIsInvalid() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); let source = try f.file("a", "original")
        let preview = try await e.planner.plan(manual: [.rename(from: source, to: f.root.appendingPathComponent("b"))], roots: [f.root])
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.filter { $0.outcome == .done }.count == 1)
        _ = try await e.undoer.undo(run)
        await expectInvalid(e, preview)
        #expect(try f.content(source) == "original")
    }

    @Test func secondEngineCannotUseFirstEnginesPreview() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); let source = try f.file("a", "original")
        let preview = try await e.planner.plan(manual: [.rename(from: source, to: f.root.appendingPathComponent("b"))], roots: [f.root])
        let other = try SafetyRuntime.engine(supportDirectory: f.support)
        _ = try await other.roots.restoreRoots()
        await expectInvalid(other, preview)
        #expect(try f.content(source) == "original")
    }

    @Test func manualPlannerCarriesSnapshotAndReportsChangedSource() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); let source = try f.file("a", "original")
        let destination = f.root.appendingPathComponent("b")
        let preview = try await e.planner.plan(manual: [.rename(from: source, to: destination)], roots: [f.root])
        let item = try #require(preview.items.first)
        let expected = try #require(item.expectedSource)
        let identity = try #require(FileIdentity.of(source.path))
        #expect(expected.device == identity.device && expected.fileID == identity.inode)
        try f.fm.moveItem(at: source, to: f.root.appendingPathComponent("user-kept"))
        _ = try f.file("a", "replacement")
        let run = try await e.applier.apply(preview, progress: { _ in })
        #expect(run.entries.count == 1)
        #expect(run.entries.allSatisfy { $0.outcome == .skipped || $0.outcome == .failed })
        #expect(run.entries.allSatisfy { !($0.message ?? "").isEmpty })
        #expect(try f.content(source) == "replacement"); #expect(!f.exists(destination))
        // OperationEntry carries a message, not typed issues; direct SafetyGate regression below checks sourceChanged.
    }

    @Test func undoResolvesStoredEntriesInsteadOfEditedCallerEntries() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); let source = try f.file("a", "original")
        let destination = f.root.appendingPathComponent("b")
        var run = try await f.apply(e, [f.item(.rename(from: source, to: destination))])
        let victim = try f.file("victim", "unrelated")
        run.entries = [OperationEntry(kind: "rename", fromPath: f.root.appendingPathComponent("stolen").path,
            toPath: victim.path, outcome: .done)]
        let report = try await e.undoer.undo(run)
        #expect(report.restored == 1)
        #expect(try f.content(source) == "original"); #expect(try f.content(victim) == "unrelated")
        #expect(!f.exists(f.root.appendingPathComponent("stolen")))
    }

    @Test func preCancelledApplyReturnsDiscoverableCancelledRunAndConsumesPreview() async throws {
        let f = try SafetyFixture(); let e = try await f.live(); let source = try f.file("a", "original")
        let preview = try await e.planner.plan(manual: [.rename(from: source, to: f.root.appendingPathComponent("b"))], roots: [f.root])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await e.applier.apply(preview, progress: { _ in })
        }
        let run = try await task.value
        #expect(run.completion == .cancelled)
        #expect(run.entries.allSatisfy { $0.outcome != .done })
        #expect(try await e.undoer.recentRuns(limit: 20).contains { $0.id == run.id })
        await expectInvalid(e, preview)
        #expect(try f.content(source) == "original")
    }

    @Test func competingEngineGetsBusyInsteadOfQueuedMutation() async throws {
        let f = try SafetyFixture(); let first = try await f.live()
        let second = try SafetyRuntime.engine(supportDirectory: f.support)
        _ = try await second.roots.restoreRoots()
        let a = try f.file("a", "A"); let c = try f.file("c", "C")
        let p1 = try await first.planner.plan(manual: [.rename(from: a, to: f.root.appendingPathComponent("b"))], roots: [f.root])
        let p2 = try await second.planner.plan(manual: [.rename(from: c, to: f.root.appendingPathComponent("d"))], roots: [f.root])
        let held = SafetyProgressLatch()
        let firstTask = Task.detached { try await first.applier.apply(p1) { _ in held.holdOnce() } }
        let deadline = Date().addingTimeInterval(3)
        while !held.started && Date() < deadline { try await Task.sleep(nanoseconds: 1_000_000) }
        #expect(held.started, "apply must report progress while retaining mutation ownership")
        let completion = SafetyProgressLatch()
        let secondTask = Task.detached { () -> Result<OperationRun, Error> in
            let result: Result<OperationRun, Error>
            do { result = .success(try await second.applier.apply(p2, progress: { _ in })) }
            catch { result = .failure(error) }
            completion.markStarted()
            return result
        }
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(completion.started, "competing apply silently queued instead of promptly reporting busy")
        held.release()
        _ = try await firstTask.value
        switch await secondTask.value {
        case .failure(let error): #expect((error as? SquaredAwayError) == .busy)
        case .success: Issue.record("competing apply was accepted while another run owned the support directory")
        }
        #expect(try f.content(c) == "C")
    }
}

private final class SafetyProgressLatch: @unchecked Sendable {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var began = false
    var started: Bool { lock.lock(); defer { lock.unlock() }; return began }
    func markStarted() { lock.lock(); began = true; lock.unlock() }
    func holdOnce() {
        lock.lock()
        if began { lock.unlock(); return }
        began = true; lock.unlock()
        _ = semaphore.wait(timeout: .now() + 5) // a broken implementation cannot strand this test forever
    }
    func release() { semaphore.signal() }
}

@Suite struct IssuedPlanPrimitiveTests {
    @Test func registryIsInstanceScopedAndSingleUse() {
        let registry = PlanRegistry(); let other = PlanRegistry()
        let plan = Plan(roots: [], items: [])
        registry.register(plan, name: "test")
        #expect(other.consume(plan.id) == nil)
        #expect(registry.consume(plan.id) != nil)
        #expect(registry.consume(plan.id) == nil)
    }

    @Test func sourceSwapProducesTypedSourceChangedBlocker() throws {
        let f = try SafetyFixture(); let source = try f.file("a", "original")
        let snapshot = try #require(FileSnapshot.of(source.path))
        try f.fm.moveItem(at: source, to: f.root.appendingPathComponent("old"))
        _ = try f.file("a", "replacement")
        let gate = SafetyGate(grantedRoots: [f.root])
        let verdict = gate.check(.rename(from: source, to: f.root.appendingPathComponent("b")), expectedSource: snapshot)
        #expect(verdict.issues.contains(.sourceChanged))
        #expect(verdict.isBlocked)
    }
}
