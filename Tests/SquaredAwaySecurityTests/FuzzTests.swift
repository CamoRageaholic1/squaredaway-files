import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Generator-based fuzzing with a printed seed. Reproduce a failure with SQUAREDAWAY_SEC_SEED=<seed>.
// Budgets: SQUAREDAWAY_SEC_FUZZ_CASES (plan fuzz, default 150), SQUAREDAWAY_SEC_FUZZ_APPLY_CASES (default 40),
// SQUAREDAWAY_SEC_FUZZ_IMPORT_CASES (default 300).

struct FuzzGen {
    var rng: SplitMix64
    init(seed: UInt64) { rng = SplitMix64(seed: seed) }

    mutating func int(_ range: ClosedRange<Int>) -> Int { Int.random(in: range, using: &rng) }
    mutating func pick<T>(_ xs: [T]) -> T { xs[int(0...(xs.count - 1))] }
    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &rng) < p }

    static let namePieces = [".", "..", "...", " ", ":", "\u{2215}", "\u{FF0F}", "~", "$HOME", "%2e", "e\u{0301}", "\u{00E9}",
                             "\u{202E}", "\u{200B}", "-", "a", "Z", "{", "}", "{name}", "\\", "\t", "\u{1F600}", "txt", "pdf",
                             ".txt", ".pdf", "\u{0130}", "\u{FB01}", "\u{3000}", "*", "?", "[", "]"]
    // The last four hide a path separator from grapheme-based code (SEC-040 / SEC-044): a combining mark fuses
    // with the "/" before it, and a Prepend character (U+0600) fuses with the "/" after it.
    static let templateLiterals = ["../", "..", "/", "~", ".", "\u{0}", "{", "}", "{{name}}", "{name", "a", "-", "\u{2215}",
                                   "%2e%2e/", "/System", "\u{202E}", " ", "x", ".pdf",
                                   "\u{0301}", "../\u{0301}", "\u{0600}/", "/\u{FE0F}"]
    static let renameTokens = ["{name}", "{ext}", "{year}", "{month}", "{day}", "{seq}", "{parent}"]
    static let moveTokens = ["{year}", "{month}", "{day}", "{ext}", "{parent}"]

    /// A name APFS accepts: no "/", no NUL, not "." or "..", at most 255 UTF-8 bytes.
    mutating func fileName() -> String {
        while true {
            var s = ""
            for _ in 0..<int(1...6) {
                if chance(0.15), let u = Unicode.Scalar(UInt32(int(0x20...0x2FFF))), u != "/" { s.unicodeScalars.append(u) }
                else { s += pick(Self.namePieces) }
            }
            if s.isEmpty || s == "." || s == ".." || s.contains("/") || s.utf8.count > 255 { continue }
            return s
        }
    }

    mutating func template(tokens: [String]) -> String {
        var s = ""
        for _ in 0..<int(1...6) { s += chance(0.55) ? pick(tokens) : pick(Self.templateLiterals) }
        return s
    }
}

@Suite("Fuzzing", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct FuzzTests {

    // Property: planning is pure, and no unblocked destination leaves the root or has an invalid name.
    @Test(.timeLimit(.minutes(20)))
    func fuzzPlanNeverEscapesRootAndNeverWrites() async throws {
        let seed = fuzzSeed(); var g = FuzzGen(seed: seed)
        let cases = Env.int("SQUAREDAWAY_SEC_FUZZ_CASES", 150)
        print("fuzz seed \(seed) (plan, \(cases) cases)")
        for c in 0..<cases {
            let f = try SecFixture("fuzzplan"); let e = try await f.live()
            var names: [String] = []
            for _ in 0..<g.int(1...5) {
                let dir = g.chance(0.3) ? g.fileName() + "/" : ""
                let name = g.fileName()
                if (try? f.file(dir + name, "fuzz")) != nil { names.append(dir + name) }
            }
            let action: RuleAction = g.chance(0.5) ? .rename(template: g.template(tokens: FuzzGen.renameTokens))
                                                   : .move(toFolder: g.template(tokens: FuzzGen.moveTokens))
            let before = try f.snapshot(f.root), outsideBefore = try f.snapshot(f.outside)
            do {
                let preview = try await f.plan(e, action, [.isKind(.file)])
                logFuzzCase(seed: seed, c: c, names: names, action: action) { assertContained(preview, root: f.root) }
            } catch { /* rejection is fine */ }
            #expect(snapshotDiff(before, try f.snapshot(f.root)).isEmpty, "seed \(seed) case \(c): planning changed the root")
            #expect(snapshotDiff(outsideBefore, try f.snapshot(f.outside)).isEmpty, "seed \(seed) case \(c): planning wrote outside")
        }
    }

    // Property: APPLYING a hostile plan never changes anything outside the granted root (SEC-044 class).
    // The root's parent is the fixture's own base folder, inside the jail, so an escape is seen, not suffered.
    // Nothing is undone here, so nothing is ever sent to the Trash.
    @Test(.timeLimit(.minutes(20)))
    func fuzzApplyNeverChangesAnythingOutsideTheRoot() async throws {
        let seed = fuzzSeed(); var g = FuzzGen(seed: seed)
        let cases = Env.int("SQUAREDAWAY_SEC_FUZZ_CASES", 150)
        print("fuzz seed \(seed) (hostile apply, \(cases) cases)")
        for c in 0..<cases {
            let f = try SecFixture("fuzzescape"); let e = try await f.live()
            var names: [String] = []
            for _ in 0..<g.int(1...4) {
                let name = g.fileName()
                if (try? f.file(name, "fuzz")) != nil { names.append(name) }
            }
            if g.chance(0.5) { try? f.dir(g.fileName()) }
            let before = try HiddenDotDotTests.outsideRoot(f)
            let hostile = g.template(tokens: g.chance(0.5) ? FuzzGen.renameTokens : FuzzGen.moveTokens)
            // Half through a rule (the imported-rule-set attacker), half as a manual operation on the first file.
            do {
                let preview: Plan
                if g.chance(0.5) || names.isEmpty {
                    let action: RuleAction = g.chance(0.5) ? .rename(template: hostile) : .move(toFolder: hostile)
                    preview = try await f.plan(e, action, [.isKind(.file)])
                } else {
                    let source = f.root.appendingPathComponent(names[0])
                    let target = URL(fileURLWithPath: f.root.path + "/" + hostile)
                    preview = try await e.planner.plan(manual: [g.chance(0.5) ? .rename(from: source, to: target) : .move(from: source, to: target)],
                                                       roots: [f.root])
                }
                _ = try? await e.applier.apply(preview, progress: { _ in })
            } catch { /* refusing is fine */ }
            let diff = snapshotDiff(before, try HiddenDotDotTests.outsideRoot(f))
            #expect(diff.isEmpty, "seed \(seed) case \(c): template \(hostile.debugDescription) names \(names.map(\.debugDescription)) changed something OUTSIDE the root: \(diff)")
        }
    }

    // Property: apply then undo restores every pre-existing item exactly: name, bytes, xattrs (tags), mtime.
    @Test(.timeLimit(.minutes(20)))
    func fuzzApplyThenUndoRestoresTree() async throws {
        let seed = fuzzSeed(); var g = FuzzGen(seed: seed)
        let cases = Env.int("SQUAREDAWAY_SEC_FUZZ_APPLY_CASES", 40)
        print("fuzz seed \(seed) (apply/undo, \(cases) cases)")
        let safeLiterals = ["-", "x", "_", " ", "e\u{0301}", "\u{1F600}"]
        for c in 0..<cases {
            // A move creates its destination folder, and undo sends that folder (empty again) to the Trash. So this
            // runs on the test-owned volume; without one, moves are left out and nothing is ever trashed.
            let volume = TrashVolume.shared
            let f = try SecFixture("fuzzundo", on: volume); let e = try await f.live()
            for i in 0..<g.int(1...8) {
                var name = g.fileName()
                if name.hasPrefix("._") || name == ".DS_Store" { name = "n\(i)" + name }
                guard let url = try? f.file("\(i)-" + name, "bytes-\(g.int(0...1_000_000))") else { continue }
                for _ in 0..<g.int(0...3) {
                    var value = Data(count: g.int(0...300)); for k in value.indices { value[k] = UInt8(g.int(0...255)) }
                    try? setXattr(url.path, "com.squaredaway.fuzz.\(g.int(0...99))", value)
                }
                if g.chance(0.5) { try? setTags(url, (0..<g.int(1...3)).map { "fz\($0)-\(g.int(0...9))" }) }
                try? f.fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: TimeInterval(g.int(0...2_000_000_000)))],
                                        ofItemAtPath: url.path)
            }
            let action: RuleAction
            let pick = g.int(0...2)
            switch (volume == nil && pick == 1) ? 0 : pick {
            case 0: action = .rename(template: "{name}" + g.pick(safeLiterals) + "\(g.int(0...999)).{ext}")
            case 1: action = .move(toFolder: "dest" + g.pick(safeLiterals) + "{ext}")
            default: action = .addTag("fuzz-\(g.int(0...99))")
            }
            let before = try f.snapshot(f.root)
            let preview = try await f.plan(e, action, [.isKind(.file)])
            let run = try await e.applier.apply(preview, progress: { _ in })
            _ = try await e.undoer.undo(run)
            let after = try f.snapshot(f.root)
            for (key, entry) in before where key != "." {
                #expect(after[key] == entry, "seed \(seed) case \(c) \(action): \(key.debugDescription) \(entry) -> \(after[key].map(\.description) ?? "missing")")
            }
            for (key, entry) in after where before[key] == nil {
                #expect(entry.type == "dir", "seed \(seed) case \(c): undo left \(key.debugDescription) behind")
            }
        }
    }

    // Property: mutated rule set JSON never crashes import (run in a child so a crash is observable).
    @Test(.timeLimit(.minutes(10)))
    func fuzzImportNeverCrashes() async throws {
        let seed = fuzzSeed(); var g = FuzzGen(seed: seed)
        let cases = Env.int("SQUAREDAWAY_SEC_FUZZ_IMPORT_CASES", 300)
        let valid = RuleSet(name: "Fuzz", rules: [
            Rule(name: "a", conditions: [.extensionIn(["pdf", "jpg"]), .olderThan(days: 30), .nameRegex("^IMG_\\d+")],
                 action: .move(toFolder: "{year}/{month}")),
            Rule(name: "b", matchMode: .any, conditions: [.sizeAtLeast(1_000), .hasTag("Red"), .isKind(.package)],
                 action: .rename(template: "{name}-{seq}.{ext}")),
        ])
        let base = try JSONEncoder().encode(valid)
        let f = try await preparedFixture("fuzzimport") { f in
            for c in 0..<cases {
                var bytes = [UInt8](base)
                switch g.int(0...5) {
                case 0: for _ in 0..<g.int(1...8) { bytes[g.int(0...(bytes.count - 1))] = UInt8(g.int(0...255)) }
                case 1: bytes = Array(bytes.prefix(g.int(0...(bytes.count - 1))))
                case 2:
                    let at = g.int(0...(bytes.count - 1)), depth = g.int(1...5_000)
                    bytes.insert(contentsOf: Array(repeating: UInt8(ascii: "["), count: depth) + Array(repeating: UInt8(ascii: "]"), count: depth), at: at)
                case 3:
                    let s = String(decoding: bytes, as: UTF8.self)
                        .replacingOccurrences(of: "30", with: g.pick(["9223372036854775807", "-9223372036854775808", "1e400", "\"30\"", "null", "[]"]))
                    bytes = Array(s.utf8)
                case 4:
                    let s = String(decoding: bytes, as: UTF8.self)
                        .replacingOccurrences(of: "\"name\":\"a\"", with: "\"name\":\"a\",\"name\":\"" + String(repeating: "\\u0000", count: g.int(1...50)) + "\"")
                    bytes = Array(s.utf8)
                default:
                    let s = String(decoding: bytes, as: UTF8.self)
                        .replacingOccurrences(of: "move", with: g.pick(["delete", "remove", "moveToTrash", "MOVE", "move\\u0000", ""]))
                    bytes = Array(s.utf8)
                }
                try Data(bytes).write(to: f.outside.appendingPathComponent(String(format: "fuzz-%05d.json", c)))
            }
        }
        let outcome = try Child.run("childImportFuzz", arg: f.base.path, timeout: 300)
        let last = outcome.output.components(separatedBy: "\n").last { $0.contains("SQUAREDAWAY_MARK import") } ?? "none"
        #expect(outcome.cleanExit, "seed \(seed): import crashed or hung; last input \(last): \(outcome)")
        let e = try await f.relaunch()
        _ = try await e.ruleSets.loadAll()
    }
}

/// Prints the generated inputs before the containment assertion, so a failing case is readable from the log
/// as well as reproducible from the seed.
private func logFuzzCase(seed: UInt64, c: Int, names: [String], action: RuleAction, _ body: () -> Void) {
    print("fuzz case \(c) seed \(seed): names=\(names.map(\.debugDescription)) action=\(action)")
    body()
}
