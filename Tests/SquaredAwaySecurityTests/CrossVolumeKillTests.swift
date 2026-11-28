import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// "Cross-volume copy interrupted": a child process moves a large file from the test-owned volume to a second disk
// image and is SIGKILLed at a random moment (during the copy, the flush, the verify, the rename, or the Trash step).
// After every kill:
//   - the original's bytes exist intact, at its place or in the test-owned Trash at the recorded location;
//   - the destination NAME is absent or complete, never partial;
//   - a fresh engine's log knows about anything that changed, and undo leaves the original at its place;
//   - no hidden partial files are left lying in the destination folder.
// Knobs: SQUAREDAWAY_SEC_XKILL_ITERATIONS (default 6), SQUAREDAWAY_SEC_XKILL_MB (default 192).

@Suite("Child entry points (cross-volume)", .enabled(if: Env.isChild))
struct CrossVolumeChildEntryPoints {
    @Test(.enabled(if: Env.child("childCrossVolumeMove")))
    func childCrossVolumeMove() async throws {
        let f = SecFixture(existingBase: Env.childArg)
        let dest = URL(fileURLWithPath: try #require(Env.string("SQUAREDAWAY_SEC_DEST")), isDirectory: true)
        let e = try await f.relaunch()
        let source = f.root.appendingPathComponent("big.bin")
        let plan = try await e.planner.plan(manual: [.move(from: source, to: dest.appendingPathComponent("big.bin"))],
                                            roots: [f.root, dest])
        childMark("apply-start")
        _ = try await e.applier.apply(plan, progress: { _ in })
        childMark("apply-end")
    }
}

@Suite("Durability: SIGKILL mid cross-volume copy", .enabled(if: SecurityRuntime.engineAvailable && TrashVolume.available), .serialized)
struct CrossVolumeKillTests {

    @Test(.timeLimit(.minutes(20)))
    func killMidCrossVolumeCopyKeepsTheOriginalAndNoPartialName() async throws {
        let iterations = Env.int("SQUAREDAWAY_SEC_XKILL_ITERATIONS", 6)
        let bytes = Data(repeating: 0xC3, count: Env.int("SQUAREDAWAY_SEC_XKILL_MB", 192) << 20)
        func holds(_ url: URL) -> Bool { FileManager.default.contents(atPath: url.path) == bytes }
        var duration = 1.0
        var outcomes: [String: Int] = [:]

        for i in -1..<iterations {
            let (f, _, dest, e) = try await twoVolumeFixture("xkill", megabytes: 400)
            await e.roots.stopAccessingAll()                       // the child is the only writer
            let source = f.root.appendingPathComponent("big.bin"), target = dest.appendingPathComponent("big.bin")
            try bytes.write(to: source)

            if i < 0 {   // calibration: an uninterrupted move, to learn how long the window is
                let full = try Child.run("childCrossVolumeMove", arg: f.base.path, timeout: 300, marker: "apply-start",
                                         env: ["SQUAREDAWAY_SEC_DEST": dest.path])
                #expect(full.cleanExit, "uninterrupted cross-volume move failed in the child: \(full)")
                #expect(holds(target), "uninterrupted move did not produce a complete copy")
                duration = max(full.elapsedAfterMarker, 0.05)
                print("note: uninterrupted cross-volume move of \(bytes.count >> 20) MB took \(String(format: "%.2f", duration))s")
                continue
            }

            let delay = Double.random(in: 0...duration)
            let label = "kill \(i) at +\(String(format: "%.3f", delay))s"
            let outcome = try Child.run("childCrossVolumeMove", arg: f.base.path, timeout: 300, marker: "apply-start",
                                        killAfter: delay, env: ["SQUAREDAWAY_SEC_DEST": dest.path])
            #expect(!outcome.timedOut, "\(label): child hung")

            let sourceIntact = holds(source)
            let destination = f.exists(target) ? (holds(target) ? "complete" : "PARTIAL") : "absent"
            #expect(destination != "PARTIAL", "\(label): a partial copy carries the final name")
            #expect(sourceIntact || destination == "complete", "\(label): the original is gone and there is no complete copy")
            outcomes["source \(sourceIntact ? "in place" : "moved"), destination \(destination)", default: 0] += 1

            let fresh = try await f.relaunch()
            let run = try await fresh.undoer.lastRun()
            if !sourceIntact || destination == "complete" {
                #expect(run != nil, "\(label): the disk changed but the log has no run (intent not written first)")
            }
            if let run {
                if !sourceIntact {
                    let entry = try #require(run.entries.first)
                    let trashed = try #require(entry.sourceTrashPath, "\(label): the original left its place and the log does not say where it is (\(entry.outcome), \(entry.message ?? ""))")
                    #expect(TrashVolume.owns(trashed), "\(label): the original went to a Trash the test does not own: \(trashed)")
                    #expect(holds(URL(fileURLWithPath: trashed)), "\(label): the original in the Trash is not intact")
                }
                _ = try await fresh.undoer.undo(run)
                #expect(holds(source), "\(label): after undo the original is not back at its place (run \(run.completion), entry \(run.entries.first.map { "\($0.outcome) \($0.message ?? "")" } ?? "none"))")
            }
            // Any hidden leftover counts, whatever prefix the engine uses for its partial copies (it was .squaredaway-,
            // it is .squaredaway- since 086c402).
            let hidden = ((try? f.fm.contentsOfDirectory(atPath: dest.path)) ?? [])
                .filter { $0.utf8.first == UInt8(ascii: ".") && $0 != ".DS_Store" }
            #expect(hidden.isEmpty, "\(label): the interrupted copy left hidden partial files in the destination: \(hidden)")
            await fresh.roots.stopAccessingAll()
        }
        print("note: cross-volume kill outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.value)x \($0.key)" }.joined(separator: "; "))")
    }
}
