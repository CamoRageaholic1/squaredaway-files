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
//   - no hidden partial files are left lying in the destination folder, with one exception accepted for v1 (chief
//     23:50): the engine's own copy folder, holding nothing or one EMPTY copy file, left by a kill that falls before
//     its identity reached the journal, and named in the step's message. Anything else hidden fails.
// Knobs: SQUAREDAWAY_SEC_XKILL_ITERATIONS (default 6), SQUAREDAWAY_SEC_XKILL_MB (default 192).

@Suite("Child entry points (cross-volume)", .enabled(if: Env.isChild))
struct CrossVolumeChildEntryPoints {
    @Test(.enabled(if: Env.child("childCrossVolumeMove")))
    func childCrossVolumeMove() async throws {
        let f = SecFixture(existingBase: Env.childArg)
        let dest = URL(fileURLWithPath: try #require(Env.string("SQUAREDAWAY_SEC_DEST")), isDirectory: true)
        let e = try await f.relaunch()
        let item = Env.string("SQUAREDAWAY_SEC_ITEM") ?? "big.bin"      // a file by default; the folder test names a folder
        let source = f.root.appendingPathComponent(item)
        let plan = try await e.planner.plan(manual: [.move(from: source, to: dest.appendingPathComponent(item))],
                                            roots: [f.root, dest])
        childMark("apply-start")
        _ = try await e.applier.apply(plan, progress: { _ in })
        childMark("apply-end")
    }
}

/// (b) for v1 (chief 23:50): what a hidden name left in the destination folder after a killed copy of the FILE `item`
/// must be to pass. The engine's own copy folder, holding nothing or the one EMPTY copy file under the destination
/// name, and named in the settled step's message. Returns what is wrong with it; empty means allowed.
func leftoverFaults(_ name: String, holding inside: [String: SecEntry], message: String, copyOf item: String) -> [String] {
    var faults: [String] = []
    if !name.hasPrefix(".squaredaway-partial-") { faults.append("\(name) is not the engine's copy folder") }
    if inside["."]?.type != "dir" { faults.append("\(name) is not a folder") }
    let more = inside.filter { key, entry in
        key != "." && !(key == "./" + item && entry.type == "file" && entry.bytes?.isEmpty == true)
    }
    if !more.isEmpty {
        faults.append("\(name) holds more than the one empty copy file: \(more.sorted { $0.key < $1.key }.map { "\($0.key) (\($0.value.type), \($0.value.bytes?.count ?? 0) bytes)" })")
    }
    if !message.contains(name) { faults.append("the step's message does not name \(name): \(message.isEmpty ? "no message" : message)") }
    return faults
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

            let fresh = try await f.relaunch()
            let run = try await fresh.undoer.lastRun()             // the launch that settles the interrupted step
            let entry = run?.entries.first
            if !sourceIntact || destination == "complete" {
                #expect(run != nil, "\(label): the disk changed but the log has no run (intent not written first)")
            }

            // What the settled step left in the destination folder, and what it says about it. Any hidden name counts,
            // whatever prefix it has. ONE leftover is allowed, the same as in the folder test below (chief 23:50: a Low
            // limit accepted for v1): killed after the engine made its copy folder, or the empty copy file inside it, and
            // before that identity reached the journal, recovery cannot prove the folder is its own, so it leaves it and
            // names it in the step's message. fable's two stop tests in RefusalHonestyTests show both stops without any
            // timing. So: the engine's copy folder, holding nothing or the one EMPTY copy file under the destination name,
            // named in the settled step's message. Anything else fails: another hidden name, another item inside, a single
            // copied byte, a leftover the message does not name.
            let message = entry?.message ?? ""
            func hiddenNames() -> [String] {
                ((try? f.fm.contentsOfDirectory(atPath: dest.path)) ?? []).filter { $0.utf8.first == UInt8(ascii: ".") && $0 != ".DS_Store" }
            }
            let hidden = hiddenNames()
            for name in hidden {
                let inside = (try? f.snapshot(dest.appendingPathComponent(name))) ?? [:]
                let bytesLeft = inside.values.reduce(0) { $0 + ($1.bytes?.count ?? 0) }
                print("note: \(label): LEFT \(name) holding \(inside.count) item(s) \(inside.keys.sorted()), \(bytesLeft) bytes; step \(entry.map { "\($0.outcome)" } ?? "none") says: \(message.isEmpty ? "no message" : message)")
                let faults = leftoverFaults(name, holding: inside, message: message, copyOf: "big.bin")
                #expect(faults.isEmpty, "\(label): a hidden leftover in \(dest.path) that is not the one allowed: \(faults)")
            }
            outcomes["source \(sourceIntact ? "in place" : "moved"), destination \(destination)\(hidden.isEmpty ? "" : ", copy folder LEFT")", default: 0] += 1

            if let run {
                if !sourceIntact {
                    let settled = try #require(entry)
                    let trashed = try #require(settled.sourceTrashPath, "\(label): the original left its place and the log does not say where it is (\(settled.outcome), \(settled.message ?? ""))")
                    #expect(TrashVolume.owns(trashed), "\(label): the original went to a Trash the test does not own: \(trashed)")
                    #expect(holds(URL(fileURLWithPath: trashed)), "\(label): the original in the Trash is not intact")
                }
                _ = try await fresh.undoer.undo(run)
                #expect(holds(source), "\(label): after undo the original is not back at its place (run \(run.completion), entry \(entry.map { "\($0.outcome) \($0.message ?? "")" } ?? "none"))")
            }
            // Undo may take the allowed leftover away, but it must not leave anything new.
            let afterUndo = hiddenNames().filter { !hidden.contains($0) }
            #expect(afterUndo.isEmpty, "\(label): undo left hidden items that were not there before it: \(afterUndo)")
            await fresh.roots.stopAccessingAll()
        }
        let left = outcomes.filter { $0.key.hasSuffix("copy folder LEFT") }.values.reduce(0, +)
        print("note: cross-volume kill outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.value)x \($0.key)" }.joined(separator: "; ")); copy folder left (empty, named) in \(left) of \(iterations)")
    }

    // The allowed leftover WITHOUT any timing. On an idle machine the kills above never fell in these instants (0 of 104
    // killed file copies on 85fd7ee), so the kill test alone cannot show that its rule fits what the engine really
    // leaves, nor that the rule refuses anything else. Here the journal is written with the engine's own calls up to
    // each of the two stops (as the data-integrity lead's two stop tests do in the safety suite), across two volumes:
    //   false: the copy folder is made, its identity never reached the journal;
    //   true:  the copy folder's identity is journaled, the empty copy file is made inside it, the file's is not.
    // Required: the next launch leaves exactly that folder, the kill test's rule passes it as it is, and the same rule
    // fails it with one byte in the copy file, one more item inside, another name, or a message that does not name it.
    // The premise is required too: if a later engine removes the folder at these stops (BACKLOG P1), this test fails
    // and says so, and the allowance in the kill test above can go.
    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func aStopBeforeAnIdentityIsJournaledLeavesOnlyWhatTheKillTestAllows(_ copyFileMade: Bool) async throws {
        let (f, _, mounted, e) = try await twoVolumeFixture("xstop")
        await e.roots.stopAccessingAll()
        let dest = URL(fileURLWithPath: try #require(realPath(mounted.path)), isDirectory: true)
        let source = try f.file("big.bin", "original"), target = dest.appendingPathComponent("big.bin")
        let runID = UUID(), step = UUID()
        let box = dest.appendingPathComponent(".squaredaway-partial-\(runID.uuidString.prefix(8))-\(step.uuidString.prefix(8))", isDirectory: true)
        do {
            let log = OperationLog(supportDirectory: f.support)
            try await log.beginRun(id: runID, date: Date(), ruleSetName: "Stopped before an identity was journaled", entries: [
                OperationLog.Entry(id: step, position: 0, kind: "move", fromPath: source.path, toPath: target.path, state: .pending, crossVolume: false)])
            let original = try #require(FileIdentity.of(source.path))
            try await log.markStarted(step, original: original, tempPath: box.path, crossVolume: true)
            try f.fm.createDirectory(at: box, withIntermediateDirectories: false)
            if copyFileMade {
                let boxIdentity = try #require(FileIdentity.of(box.path))
                try await log.recordTempIdentity(step, boxIdentity)
                #expect(f.fm.createFile(atPath: box.appendingPathComponent("big.bin").path, contents: Data()), "the empty copy file could not be made")
            }
        }
        func hiddenNames() -> [String] {
            ((try? f.fm.contentsOfDirectory(atPath: dest.path)) ?? []).filter { $0.utf8.first == UInt8(ascii: ".") && $0 != ".DS_Store" }
        }

        let fresh = try await f.relaunch()                         // the launch that settles the stopped step
        let run = try #require(try await fresh.undoer.lastRun(), "the journaled run is not in the log")
        #expect(run.id == runID, "the last run in the log is not the one journaled here")
        let entry = try #require(run.entries.first)
        let message = entry.message ?? ""
        let hidden = hiddenNames()
        let stop = copyFileMade ? "copy file made, its identity not journaled" : "copy folder made, its identity not journaled"
        print("note: stop (\(stop)): step \(entry.outcome); left in the destination: \(hidden); message: \(message.isEmpty ? "no message" : message)")
        #expect(entry.outcome != .done, "a copy that stopped before anything was copied is recorded as done")
        #expect(f.content(source) == "original", "the original is not intact at its place")
        #expect(!f.exists(target), "something carries the destination name")
        #expect(hidden == [box.lastPathComponent], "the premise does not hold: at this stop the engine no longer leaves exactly its copy folder (left: \(hidden)); the allowance in the kill test can go")

        for name in hidden {
            let inside = try f.snapshot(dest.appendingPathComponent(name))
            #expect(inside.count == (copyFileMade ? 2 : 1), "the leftover does not hold what this stop made: \(inside.keys.sorted())")
            let faults = leftoverFaults(name, holding: inside, message: message, copyOf: "big.bin")
            #expect(faults.isEmpty, "what the engine leaves at this stop is not what the kill test allows: \(faults)")
            // The rule must refuse everything else.
            func item(_ type: String, _ bytes: Data?) -> SecEntry { SecEntry(type: type, bytes: bytes, link: nil, xattrs: [:], mtime: nil, mode: 0o600) }
            var withAByte = inside; withAByte["./big.bin"] = item("file", Data([0xC3]))
            var withMore = inside; withMore["./other.txt"] = item("file", Data())
            var withAFolder = inside; withAFolder["./big.bin"] = item("dir", nil)
            let refused: [(String, [String])] = [
                ("one copied byte", leftoverFaults(name, holding: withAByte, message: message, copyOf: "big.bin")),
                ("one more item inside", leftoverFaults(name, holding: withMore, message: message, copyOf: "big.bin")),
                ("a folder under the copy's name", leftoverFaults(name, holding: withAFolder, message: message, copyOf: "big.bin")),
                ("a file, not a folder", leftoverFaults(name, holding: [".": item("file", Data())], message: message, copyOf: "big.bin")),
                ("another hidden name", leftoverFaults(".other-" + name, holding: inside, message: message + " .other-" + name, copyOf: "big.bin")),
                ("a message that does not name it", leftoverFaults(name, holding: inside, message: "Interrupted while copying; the original was not moved.", copyOf: "big.bin")),
                ("no message", leftoverFaults(name, holding: inside, message: "", copyOf: "big.bin")),
            ]
            for (what, found) in refused { #expect(!found.isEmpty, "the kill test's rule would pass a leftover with \(what)") }
        }

        _ = try await fresh.undoer.undo(run)
        #expect(f.content(source) == "original", "after undo the original is not intact at its place")
        let afterUndo = hiddenNames().filter { !hidden.contains($0) }
        #expect(afterUndo.isEmpty, "undo left hidden items that were not there before it: \(afterUndo)")
        await fresh.roots.stopAccessingAll()
    }

    // A pipe inside a folder that is moved to another volume. A copy that opens the pipe for reading waits for a writer
    // that never comes, with the run lock held: the app would hang on that folder until it is force quit. Whatever the
    // engine decides (refuse the folder, or carry the pipe over as a pipe), it must come back, the regular file beside
    // the pipe must still exist intact at one of the two places, and nothing may be lost. Run in a child process, so
    // a hang costs a 30 second timeout here and not the suite.
    @Test(.timeLimit(.minutes(5)))
    func folderHoldingAPipeMovedToAnotherVolumeComesBack() async throws {
        let (f, _, dest, e) = try await twoVolumeFixture("xpipe")
        await e.roots.stopAccessingAll()                           // the child is the only writer
        let source = f.root.appendingPathComponent("album"), target = dest.appendingPathComponent("album")
        try f.file("album/a.txt", "kept")
        #expect(mkfifo(source.appendingPathComponent("pipe").path, 0o600) == 0, "could not make the pipe: errno \(errno)")
        let outcome = try Child.run("childCrossVolumeMove", arg: f.base.path, timeout: 30, marker: "apply-start",
                                    env: ["SQUAREDAWAY_SEC_DEST": dest.path, "SQUAREDAWAY_SEC_ITEM": "album"])
        let atSource = f.content(source.appendingPathComponent("a.txt")), atTarget = f.content(target.appendingPathComponent("a.txt"))
        print("note: folder holding a pipe, moved to another volume: the child \(outcome.timedOut ? "HUNG and was killed after 30 s" : "came back (exit \(outcome.status))"); a.txt at the source: \(atSource ?? "absent"), at the destination: \(atTarget ?? "absent")")
        #expect(!outcome.timedOut, "moving a folder that holds a pipe to another volume never came back")
        #expect(atSource == "kept" || atTarget == "kept", "the file beside the pipe is at neither place")
        // SEC-054 without a kill: a folder copy that FAILS part-way must not leave its copy folder behind either.
        let hidden = ((try? f.fm.contentsOfDirectory(atPath: dest.path)) ?? []).filter { $0.utf8.first == UInt8(ascii: ".") && $0 != ".DS_Store" }
        #expect(hidden.isEmpty, "the failed copy left a hidden copy folder in the destination: \(hidden)")
        let fresh = try await f.relaunch()
        if let run = try await fresh.undoer.lastRun(), let entry = run.entries.first {
            print("note: folder holding a pipe: the step is \(entry.outcome) (\(entry.message ?? "no message"))")
        }
        await fresh.roots.stopAccessingAll()
    }

    // The same kill, on a FOLDER (fable-review's remark (c) on 5f75484; chief 10:53). A regular file is copied into an
    // empty file whose inode is journaled before any byte is written, so recovery can prove a half-written copy is the
    // engine's own and sends it to the Trash with its folder (the test above). A folder is copied whole and journaled
    // only once verified. Killed during the copy, the flush or the compare, it leaves the engine's copy folder holding a
    // tree the journal has no record of, and recovery leaves that alone: it cannot prove whose it is.
    // That was SEC-054 (Low, found on 5f75484: 44 to 96 MB left for good in 5 of 8 kills), fixed in 6b0791a.
    // Required here: the original intact, no partial under the final name, no copy folder left holding copied data,
    // and whatever is left NAMED in the step's message. This test prints what is left each time.
    // Knobs: SQUAREDAWAY_SEC_XKILL_FOLDER_ITERATIONS (default 4), SQUAREDAWAY_SEC_XKILL_FOLDER_FILE_MB (default 8, twelve files).
    @Test(.timeLimit(.minutes(20)))
    func killMidFolderCopyKeepsTheOriginalAndTheStepNamesWhatIsLeft() async throws {
        let iterations = Env.int("SQUAREDAWAY_SEC_XKILL_FOLDER_ITERATIONS", 4)
        let fileBytes = Env.int("SQUAREDAWAY_SEC_XKILL_FOLDER_FILE_MB", 8) << 20
        func build(_ folder: URL) throws {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("inner"), withIntermediateDirectories: true)
            for i in 0..<12 {
                let home = i % 3 == 0 ? folder.appendingPathComponent("inner") : folder
                try Data(repeating: UInt8(0x30 + i), count: fileBytes).write(to: home.appendingPathComponent(String(format: "f%02d.bin", i)))
            }
        }
        /// Same names, same kinds, same bytes (times and modes are not the point here).
        func sameTree(_ a: [String: SecEntry], _ b: [String: SecEntry]?) -> Bool {
            guard let b, a.count == b.count else { return false }
            return a.allSatisfy { name, entry in b[name].map { $0.type == entry.type && $0.bytes == entry.bytes } ?? false }
        }
        var duration = 1.0
        var outcomes: [String: Int] = [:]
        var leftBehind = 0, sentToTrash = 0

        for i in -1..<iterations {
            let (f, img, dest, e) = try await twoVolumeFixture("xkillf", megabytes: 400)
            await e.roots.stopAccessingAll()                       // the child is the only writer
            let source = f.root.appendingPathComponent("album"), target = dest.appendingPathComponent("album")
            try build(source)
            let before = try f.snapshot(source)
            let env = ["SQUAREDAWAY_SEC_DEST": dest.path, "SQUAREDAWAY_SEC_ITEM": "album"]
            func intact(_ url: URL) -> Bool { f.exists(url) && sameTree(before, try? f.snapshot(url)) }

            if i < 0 {   // calibration: an uninterrupted move, to learn how long the window is
                let full = try Child.run("childCrossVolumeMove", arg: f.base.path, timeout: 300, marker: "apply-start", env: env)
                #expect(full.cleanExit, "uninterrupted cross-volume move of a folder failed in the child: \(full)")
                #expect(intact(target), "uninterrupted move did not produce a complete copy of the folder")
                duration = max(full.elapsedAfterMarker, 0.05)
                print("note: uninterrupted cross-volume move of a folder (12 files, \(12 * fileBytes >> 20) MB) took \(String(format: "%.2f", duration))s")
                continue
            }

            // The first 70% of the window: the copy, the flush and the compare, before the copy is journaled.
            let delay = Double.random(in: 0...(duration * 0.7))
            let label = "folder kill \(i) at +\(String(format: "%.3f", delay))s"
            let outcome = try Child.run("childCrossVolumeMove", arg: f.base.path, timeout: 300, marker: "apply-start",
                                        killAfter: delay, env: env)
            #expect(!outcome.timedOut, "\(label): child hung")

            let sourceIntact = intact(source)
            let destination = f.exists(target) ? (intact(target) ? "complete" : "PARTIAL") : "absent"
            #expect(destination != "PARTIAL", "\(label): a partial copy carries the final name")
            #expect(sourceIntact || destination == "complete", "\(label): the original is gone and there is no complete copy")

            let fresh = try await f.relaunch()
            let run = try await fresh.undoer.lastRun()             // the launch that settles the interrupted step
            let entry = run?.entries.first
            if !sourceIntact || destination == "complete" {
                #expect(run != nil, "\(label): the disk changed but the log has no run (intent not written first)")
            }
            if !sourceIntact, let entry {
                let trashed = try #require(entry.sourceTrashPath, "\(label): the original left its place and the log does not say where it is (\(entry.outcome), \(entry.message ?? ""))")
                #expect(TrashVolume.owns(trashed), "\(label): the original went to a Trash the test does not own: \(trashed)")
                #expect(intact(URL(fileURLWithPath: trashed)), "\(label): the original in the Trash is not intact")
            }

            // What the settled step left in the destination folder, and what it says about it.
            let hidden = ((try? f.fm.contentsOfDirectory(atPath: dest.path)) ?? [])
                .filter { $0.utf8.first == UInt8(ascii: ".") && $0 != ".DS_Store" }
            let message = entry?.message ?? ""
            for name in hidden {
                let inside = (try? f.snapshot(dest.appendingPathComponent(name))) ?? [:]
                let fileCount = inside.values.filter { $0.type == "file" }.count
                let byteCount = inside.values.reduce(0) { $0 + ($1.bytes?.count ?? 0) }
                print("note: \(label): LEFT \(name) holding \(fileCount) of 12 files, \(byteCount >> 20) MB; step \(entry.map { "\($0.outcome)" } ?? "none") says: \(message)")
                #expect(name.hasPrefix(".squaredaway-partial-"), "\(label): a hidden leftover that is not the engine's copy folder: \(name)")
                #expect(message.contains(name), "\(label): \(name) is left in \(dest.path) and the step's message does not name it: \(message)")
            }
            if !hidden.isEmpty { leftBehind += 1 }
            // A copy folder that recovery removed is not gone: it is in the destination volume's own Trash, with what
            // it held. Looking there tells a kill that fell before the copy folder existed from one that fell after.
            let trash = img.mount.appendingPathComponent(".Trashes/\(getuid())")
            let inTrash = ((try? f.fm.contentsOfDirectory(atPath: trash.path)) ?? []).filter { $0.hasPrefix(".squaredaway-partial-") }
            for name in inTrash {
                let inside = (try? f.snapshot(trash.appendingPathComponent(name))) ?? [:]
                let fileCount = inside.values.filter { $0.type == "file" }.count
                let byteCount = inside.values.reduce(0) { $0 + ($1.bytes?.count ?? 0) }
                print("note: \(label): the copy folder is in the destination volume's Trash, holding \(fileCount) of 12 files, \(byteCount >> 20) MB; step \(entry.map { "\($0.outcome)" } ?? "none") says: \(message)")
            }
            if !inTrash.isEmpty { sentToTrash += 1 }
            let copyFolder = !hidden.isEmpty ? "copy folder LEFT" : (inTrash.isEmpty ? "no copy folder yet" : "copy folder sent to the Trash")
            outcomes["source \(sourceIntact ? "in place" : "moved"), destination \(destination), \(copyFolder)", default: 0] += 1
            // SEC-054, fixed in 6b0791a: the top of a folder copy is made and journaled before anything is copied into
            // it, so recovery can prove a half-copied tree is its own and sends it to the Trash with its folder. One
            // instant stays, for files and folders alike: killed after the top was made and before its identity reached
            // the journal, the copy folder is left holding that one EMPTY item. Anything holding copied data fails here.
            let holdingData = hidden.filter { name in
                let inside = (try? f.snapshot(dest.appendingPathComponent(name))) ?? [:]
                return inside.count > 2 || inside.values.contains { ($0.bytes?.count ?? 0) > 0 }
            }
            #expect(holdingData.isEmpty, "\(label): the interrupted copy left a hidden copy folder with copied data in the destination: \(holdingData)")

            if let run {
                _ = try await fresh.undoer.undo(run)
                #expect(intact(source), "\(label): after undo the original is not back at its place (run \(run.completion), entry \(entry.map { "\($0.outcome) \($0.message ?? "")" } ?? "none"))")
            }
            await fresh.roots.stopAccessingAll()
            if !hidden.isEmpty {   // does a later launch come back for it?
                let again = try await f.relaunch()
                _ = try await again.undoer.lastRun()
                let still = hidden.filter { f.exists(dest.appendingPathComponent($0)) }
                print("note: \(label): after undo and one more launch, still there: \(still.isEmpty ? "nothing" : still.joined(separator: ", "))")
                await again.roots.stopAccessingAll()
            }
        }
        print("note: folder kill outcomes: \(outcomes.sorted { $0.key < $1.key }.map { "\($0.value)x \($0.key)" }.joined(separator: "; ")); copy folder left in \(leftBehind) of \(iterations), sent to the Trash in \(sentToTrash) of \(iterations)")
    }
}
