import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Plan authority, field by field. Written BEFORE the SEC-049 fix. Today the engine keeps a full copy of every
// preview and applies its own copy. Once it keeps something smaller (a digest), that digest is the only thing
// between an edited plan and the disk, so these tests pin down what must keep holding. They pass on the engine
// that compares the full copy and must keep passing on any engine that replaces it.
//   R1  leaving items out is allowed, and what remains is applied in the order the engine issued it;
//   R2  an added, repeated or edited item rejects the whole plan before anything changes: every field, and a path
//       that differs in one character anywhere along its length (string hashes need not cover the whole string);
//   R3  the run takes its name from the engine's own record of the preview.

@Suite("Plan authority, field by field", .enabled(if: SecurityRuntime.engineAvailable))
struct PlanAuthorityFieldTests {

    /// A long folder name, and copies of it that differ in exactly one character at the given positions.
    static let longName = "d-" + String(repeating: "x", count: 100) + "-M-" + String(repeating: "y", count: 100)
    static let variantPositions = [3, 30, 60, 90, 103, 120, 150, 180, 203]
    static func variant(_ position: Int) -> String {
        var bytes = Array(longName.utf8)
        bytes[position] = UInt8(ascii: "Z")
        return String(decoding: bytes, as: UTF8.self)
    }

    private func fixture() async throws -> (SecFixture, SquaredAwayEngine) {
        let f = try SecFixture("authority")
        for i in 1...5 { try f.file("a\(i).txt", "content \(i)") }
        try f.dir(Self.longName)
        for position in Self.variantPositions { try f.dir(Self.variant(position)) }
        return (f, try await f.live())
    }

    /// Three items: a move into the long-named folder, a rename, and a tag.
    private func preview(_ f: SecFixture, _ e: SquaredAwayEngine) async throws -> Plan {
        let plan = try await e.planner.plan(manual: [
            .move(from: f.root.appendingPathComponent("a1.txt"), to: f.root.appendingPathComponent(Self.longName).appendingPathComponent("a1.txt")),
            .rename(from: f.root.appendingPathComponent("a2.txt"), to: f.root.appendingPathComponent("b2.txt")),
            .addTag(url: f.root.appendingPathComponent("a3.txt"), tag: "Red"),
        ], roots: [f.root])
        try #require(plan.items.count == 3 && plan.items.allSatisfy { !$0.isBlocked }, "fixture preview is not three clean items: \(plan.items)")
        return plan
    }

    private func expectRefused(_ label: String, _ e: SquaredAwayEngine, _ plan: Plan, _ f: SecFixture) async throws {
        let before = try f.snapshot(f.root)
        do {
            let run = try await e.applier.apply(plan, progress: { _ in })
            Issue.record("\(label): a changed plan was ACCEPTED: \(run.entries.map { "\($0.kind) \($0.outcome) \($0.toPath ?? "")" })")
        } catch SquaredAwayError.invalidPlan {
            // the required refusal
        } catch {
            Issue.record("\(label): expected invalidPlan, got \(error)")
        }
        let diff = snapshotDiff(before, try f.snapshot(f.root))
        #expect(diff.isEmpty, "\(label): the tree changed although the plan was refused: \(diff.prefix(5))")
    }

    // R1
    @Test func leavingItemsOutIsAllowedAndIssuedOrderIsKept() async throws {
        let f = try SecFixture("authority-subset")
        for i in 1...5 { try f.file("a\(i).txt", "content \(i)") }
        let e = try await f.live()
        let issued = try await e.planner.plan(manual: (1...5).map {
            .rename(from: f.root.appendingPathComponent("a\($0).txt"), to: f.root.appendingPathComponent("b\($0).txt"))
        }, roots: [f.root])
        try #require(issued.items.count == 5)

        var handed = issued
        handed.items = [issued.items[3], issued.items[1]]            // two of five, and in the other order
        let run = try await e.applier.apply(handed, progress: { _ in })
        #expect(run.entries.count == 2, "a subset of a preview should be applied as a subset: \(run.entries.count) entries")
        #expect(run.entries.map(\.outcome) == [.done, .done])
        #expect(run.entries.map { URL(fileURLWithPath: $0.fromPath).lastPathComponent } == ["a2.txt", "a4.txt"],
                "what remains must be applied in the order the engine issued it")
        for i in [2, 4] { #expect(f.exists(f.root.appendingPathComponent("b\(i).txt")) && !f.exists(f.root.appendingPathComponent("a\(i).txt"))) }
        for i in [1, 3, 5] { #expect(f.exists(f.root.appendingPathComponent("a\(i).txt")) && !f.exists(f.root.appendingPathComponent("b\(i).txt"))) }

        // Used once: the items that were left out cannot be applied later from the same preview.
        var rest = issued
        rest.items = [issued.items[0]]
        try await expectRefused("left-out item from a used preview", e, rest, f)
    }

    // R2
    @Test func anyAddedRepeatedOrEditedItemRejectsTheWholePlan() async throws {
        let (f, e) = try await fixture()
        let a2 = f.root.appendingPathComponent("a2.txt"), a3 = f.root.appendingPathComponent("a3.txt")
        let a4 = f.root.appendingPathComponent("a4.txt"), b2 = f.root.appendingPathComponent("b2.txt")

        var edits: [(String, (inout Plan) async throws -> Void)] = [
            ("rename: new name changed", { $0.items[1].op = .rename(from: a2, to: f.root.appendingPathComponent("c2.txt")) }),
            ("rename: source changed", { $0.items[1].op = .rename(from: a4, to: b2) }),
            ("rename turned into a move", { $0.items[1].op = .move(from: a2, to: b2) }),
            ("tag: name changed", { $0.items[2].op = .addTag(url: a3, tag: "Blue") }),
            ("tag: file changed", { $0.items[2].op = .addTag(url: a4, tag: "Red") }),
            ("rule id changed", { $0.items[1].ruleID = UUID() }),
            ("a warning added", { $0.items[1].issues.append(.noChange) }),
            ("source snapshot removed", { $0.items[1].expectedSource = nil }),
            ("source snapshot of another file", { $0.items[1].expectedSource = $0.items[0].expectedSource }),
            ("source snapshot size changed", { plan in
                let s = try #require(plan.items[1].expectedSource)
                plan.items[1].expectedSource = FileSnapshot(device: s.device, fileID: s.fileID, size: s.size + 1,
                    modifiedNanoseconds: s.modifiedNanoseconds, changedNanoseconds: s.changedNanoseconds, kind: s.kind, volume: s.volume)
            }),
            ("item id changed", { $0.items[1].id = UUID() }),
            ("an item repeated", { $0.items.append($0.items[1]) }),
            ("an item added from another preview of this engine", { plan in
                let other = try await e.planner.plan(manual: [.rename(from: a4, to: f.root.appendingPathComponent("b4.txt"))], roots: [f.root])
                plan.items.append(try #require(other.items.first))
            }),
            ("these items under another preview's id", { plan in
                let other = try await e.planner.plan(manual: [.rename(from: a4, to: f.root.appendingPathComponent("b4.txt"))], roots: [f.root])
                plan.id = other.id
            }),
        ]
        // The same move, into a folder whose name differs in ONE character, at positions along the whole path.
        for position in Self.variantPositions {
            edits.append(("move: destination folder differs at character \(position) of \(Self.longName.utf8.count)", { plan in
                plan.items[0].op = .move(from: f.root.appendingPathComponent("a1.txt"),
                                         to: f.root.appendingPathComponent(Self.variant(position)).appendingPathComponent("a1.txt"))
            }))
        }

        for (label, edit) in edits {
            var plan = try await preview(f, e)        // a fresh preview each time: a refused apply uses it up
            let untouched = plan
            try await edit(&plan)
            #expect(plan.items != untouched.items || plan.id != untouched.id, "\(label): the edit changed nothing; the case is not testing anything")
            try await expectRefused(label, e, plan, f)
        }
        // After 23 refusals nothing has moved, been renamed or been tagged.
        for i in 1...5 { #expect(try f.content(f.root.appendingPathComponent("a\(i).txt")) == "content \(i)") }
        #expect(tags(a3).isEmpty)
    }

    // R2, for the field that decides whether an item is skipped: a blocker cannot be removed, weakened or re-aimed.
    @Test func aBlockerCannotBeWeakened() async throws {
        let (f, e) = try await fixture()
        let a4 = f.root.appendingPathComponent("a4.txt"), a5 = f.root.appendingPathComponent("a5.txt")
        func blocked() async throws -> Plan {
            let plan = try await e.planner.plan(manual: [.move(from: a4, to: a5)], roots: [f.root])   // a5 exists
            try #require(plan.items.count == 1 && plan.items[0].issues.contains(.destinationExists(a5)),
                         "fixture preview should be blocked by an existing destination: \(plan.items)")
            return plan
        }
        let edits: [(String, (inout Plan) -> Void)] = [
            ("blocker removed", { $0.items[0].issues.removeAll { $0.isBlocking } }),
            ("blocker swapped for a warning", { $0.items[0].issues = $0.items[0].issues.map { $0.isBlocking ? .noChange : $0 } }),
            ("blocker aimed at another file", { $0.items[0].issues = $0.items[0].issues.map {
                if case .destinationExists = $0 { return .destinationExists(f.root.appendingPathComponent("a1.txt")) } else { return $0 }
            } }),
            ("blocker turned into another blocker's text", { $0.items[0].issues = [.cannotApply(reason: "destinationExists")] }),
            ("issues reordered with a warning in front", { $0.items[0].issues.insert(.noChange, at: 0) }),
        ]
        for (label, edit) in edits {
            var plan = try await blocked()
            let untouched = plan
            edit(&plan)
            #expect(plan.items != untouched.items, "\(label): the edit changed nothing; the case is not testing anything")
            try await expectRefused(label, e, plan, f)
        }
        // And unedited, the blocked item is accepted as a plan but skipped: nothing is overwritten.
        let run = try await e.applier.apply(try await blocked(), progress: { _ in })
        #expect(run.entries.count == 1 && run.entries[0].outcome != .done, "a blocked item ran: \(run.entries.map(\.outcome))")
        #expect(try f.content(a4) == "content 4"); #expect(try f.content(a5) == "content 5")
    }

    // R3
    @Test func theRunIsNamedFromTheEnginesRecord() async throws {
        let f = try SecFixture("authority-name")
        try f.dir("moved")
        for i in 1...3 { try f.file("n\(i).txt", "n") }
        let e = try await f.live()
        let plan = try await e.planner.plan(ruleSet: crashRuleSet, roots: [f.root])
        let run = try await e.applier.apply(plan, progress: { _ in })
        #expect(run.ruleSetName == crashRuleSet.name, "run named \(run.ruleSetName), preview was issued for \(crashRuleSet.name)")
        #expect(run.entries.count == 3 && run.entries.allSatisfy { $0.outcome == .done })
    }
}

// Adversarial review of the SEC-049 fix (ebf62ef): the registry keeps a fingerprint per item, and apply acts on the
// item it is handed. Two questions the fix has to survive:
//   1. Can a handed item carry the SAME fingerprint as an issued one and still point at ANOTHER file? The
//      fingerprint covers `URL.absoluteString`; the engine acts on `URL.path`. A URL has more state than its
//      absolute string (a base URL and a relative part), so those two must never disagree.
//   2. Is the registry's bookkeeping right under any order of issuing and applying? A slip there either breaks the
//      memory bound or refuses a preview that should still be valid.
@Suite("SEC-049 fix, adversarial", .enabled(if: SecurityRuntime.engineAvailable))
struct PlanSealAdversarialTests {

    /// The same absolute address built in other ways: split into base + relative at every "/" boundary, with a
    /// base that carries extra path, and through a string instead of a file path.
    private func sameAddressVariants(_ url: URL) -> [(String, URL)] {
        var variants: [(String, URL)] = []
        let absolute = url.absoluteString
        if let viaString = URL(string: absolute) { variants.append(("from its string", viaString)) }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        for cut in 1..<parts.count {
            let basePath = "/" + parts[..<cut].joined(separator: "/") + "/"
            let rest = parts[cut...].joined(separator: "/")
            let base = URL(fileURLWithPath: basePath, isDirectory: true)
            variants.append(("file path relative to \(cut) folders", URL(fileURLWithPath: rest, relativeTo: base)))
            if let encoded = rest.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed), let u = URL(string: encoded, relativeTo: base) {
                variants.append(("string relative to \(cut) folders", u))
            }
            // A base with a file name on the end: relative resolution drops that last component.
            if let u = URL(string: rest.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? rest,
                           relativeTo: URL(fileURLWithPath: basePath + "ignored-last-component")) {
                variants.append(("string relative to a base with a file name, \(cut) folders", u))
            }
        }
        return variants.filter { $0.1.absoluteString == absolute }
    }

    // 1a. Platform fact the fix depends on: equal absolute strings mean equal paths.
    @Test func equalAbsoluteStringMeansEqualPath() throws {
        let f = try SecFixture("seal-urls")
        for name in ["plain.txt", "with space.txt", "e\u{0301}.txt", "\u{00E9}.txt", "100%.txt", "a#b?c.txt", "semi;colon.txt"] {
            let url = try f.file(name, "x")
            let variants = sameAddressVariants(url)
            #expect(variants.count >= 3, "\(name): too few same-address variants to mean anything (\(variants.count))")
            for (label, variant) in variants {
                #expect(variant.path == url.path, "\(name), \(label): same absolute string \(variant.absoluteString) but path \(variant.path) instead of \(url.path)")
                #expect(Paths.standardized(variant) == Paths.standardized(url), "\(name), \(label): the engine would act on \(Paths.standardized(variant))")
            }
        }
    }

    // 1b. Through the engine: an item rebuilt with a same-address URL either is refused or does exactly what was issued.
    @Test func sameAddressBuiltAnotherWayCannotRedirectAnApply() async throws {
        let f = try SecFixture("seal-redirect")
        let source = try f.file("from.txt", "payload")
        try f.file("decoy.txt", "decoy")
        let destination = f.root.appendingPathComponent("to.txt")
        let e = try await f.live()
        let probe = try await e.planner.plan(manual: [.rename(from: source, to: destination)], roots: [f.root])
        let issuedOp = try #require(probe.items.first?.op)
        guard case .rename(let issuedFrom, let issuedTo) = issuedOp else { Issue.record("unexpected op \(issuedOp)"); return }
        var tried = 0
        for (fromLabel, from) in [("as issued", issuedFrom)] + sameAddressVariants(issuedFrom) {
            for (toLabel, to) in [("as issued", issuedTo)] + sameAddressVariants(issuedTo) where !(fromLabel == "as issued" && toLabel == "as issued") {
                var plan = try await e.planner.plan(manual: [.rename(from: source, to: destination)], roots: [f.root])
                plan.items[0].op = .rename(from: from, to: to)
                tried += 1
                do {
                    let run = try await e.applier.apply(plan, progress: { _ in })
                    // Accepted: then it must have done the issued rename and nothing else.
                    #expect(run.entries.count == 1 && run.entries[0].outcome == .done, "source \(fromLabel), destination \(toLabel): \(run.entries.map(\.outcome))")
                    #expect(try f.content(destination) == "payload" && !f.exists(source), "source \(fromLabel), destination \(toLabel): the rename went somewhere else")
                    #expect(try f.content(f.root.appendingPathComponent("decoy.txt")) == "decoy")
                    let report = try await e.undoer.undo(run)
                    #expect(report.restored == 1 && f.exists(source) && !f.exists(destination))
                } catch SquaredAwayError.invalidPlan {
                    #expect(try f.content(source) == "payload" && !f.exists(destination), "source \(fromLabel), destination \(toLabel): refused but the tree changed")
                }
            }
        }
        #expect(tried >= 8, "only \(tried) same-address combinations were tried")
    }

    // 2. Model-based: random issuing and applying against a small registry, checked against the documented rules after
    //    every step (count cap, item cap, oldest first, the newest always kept, used once).
    @Test func registryBookkeepingMatchesItsRulesUnderRandomUse() {
        let seed = fuzzSeed(); var g = SplitMix64(seed: seed)
        let capacity = 6, maximumItems = 1_000
        let registry = PlanRegistry(capacity: capacity, maximumItems: maximumItems)
        var model: [(id: UUID, count: Int)] = []          // waiting previews, oldest first
        var retired: [UUID] = []                          // used or evicted: must stay refused
        func plan(_ n: Int) -> Plan {
            Plan(roots: [], items: (0..<n).map { PlanItem(ruleID: UUID(), ruleName: "r", op: .trash(url: URL(fileURLWithPath: "/nonexistent/x\($0)"))) })
        }
        for step in 0..<3_000 {
            switch Int(g.next() % 10) {
            case 0..<6:                                    // issue a preview: mostly small, sometimes over the whole budget
                let n = g.next() % 20 == 0 ? Int(g.next() % 2_500) : Int(g.next() % 300)
                let p = plan(n)
                registry.register(p, name: "p")
                model.append((p.id, n))
                while model.count > 1, model.count > capacity || model.reduce(0, { $0 + $1.count }) > maximumItems { retired.append(model.removeFirst().id) }
            case 6..<9:                                    // apply (consume) one that is waiting
                guard !model.isEmpty else { continue }
                let entry = model.remove(at: Int(g.next() % UInt64(model.count)))
                let got = registry.consume(entry.id)
                #expect(got?.seals.count == entry.count, "seed \(seed) step \(step): a waiting preview of \(entry.count) items came back as \(String(describing: got?.seals.count))")
                retired.append(entry.id)
            default:                                       // try one that was used or evicted, or was never issued
                let id = retired.isEmpty || g.next() % 4 == 0 ? UUID() : retired[Int(g.next() % UInt64(retired.count))]
                #expect(registry.consume(id) == nil, "seed \(seed) step \(step): a used, evicted or unknown preview was accepted")
            }
            let expected = model.reduce(0) { $0 + $1.count }
            #expect(registry.storedItemCount == expected, "seed \(seed) step \(step): registry holds \(registry.storedItemCount) fingerprints, the rules say \(expected)")
            if registry.storedItemCount != expected { return }
        }
        // Whatever is still waiting is still valid, newest included, and the bound held throughout.
        if let newest = model.last { #expect(registry.consume(newest.id)?.seals.count == newest.count, "seed \(seed): the newest preview was lost") }
    }
}

