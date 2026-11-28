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
                    modifiedNanoseconds: s.modifiedNanoseconds, changedNanoseconds: s.changedNanoseconds, kind: s.kind)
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
