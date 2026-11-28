import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

// Hostile rule set JSON and the rule set store. Extends Astra's malformed / deep / traversal-template /
// huge-regex import tests with: store path traversal via names, delete confinement, ID collisions,
// format versioning, validation at import, size caps and non-regular import sources.

@Suite("Engine: rule set store and import", .enabled(if: SecurityRuntime.engineAvailable), .serialized)
struct StoreAndImportTests {

    // SEC-011: a rule set's name must never become a path outside the store.
    @Test(arguments: storeHostileNames())
    func ruleSetNameCannotEscapeStoreOnSave(rawName: String) async throws {
        let f = try SecFixture("storename"); let e = try await f.live()
        // The absolute target sits INSIDE the fixture (and so inside the write jail's allowed root): an escape
        // there is written and seen. A target outside the jail would be denied by the jail and the bug hidden.
        let name = rawName.replacingOccurrences(of: "@OUTSIDE@", with: f.outside.path)
        let before = try f.snapshot(f.base).filter { !$0.key.hasPrefix("./support") }
        let set = RuleSet(name: name, rules: [Rule(name: "r", conditions: [.extensionIn(["pdf"])], action: .addTag("x"))])
        do { try await e.ruleSets.save(set) } catch { /* refusing the name is fine */ }
        let after = try f.snapshot(f.base).filter { !$0.key.hasPrefix("./support") }
        #expect(snapshotDiff(before, after).isEmpty, "saving a rule set named \(name.debugDescription) wrote outside the store")
        let stored = allFiles(in: f.support).map { $0.path.replacingOccurrences(of: f.support.path + "/", with: "") }
        #expect(stored.allSatisfy { !$0.contains("pwned") && !$0.contains("..") }, "the name reached a file name in the store: \(stored)")
        let loaded = try await e.ruleSets.loadAll()
        if let back = loaded.first(where: { $0.id == set.id }) { #expect(back == set, "round trip changed the rule set") }
    }

    // SEC-011: delete with a hostile name must not remove anything outside the store.
    @Test func ruleSetDeleteIsConfinedToStore() async throws {
        let f = try SecFixture("storedelete"); let e = try await f.live()
        let victims = ["victim", "victim.json", "victim.squaredaway", "victim.ruleset.json", "victim.plist"]
        for v in victims { try f.file(v, "must survive", in: f.outside) }
        for name in ["../outside/victim", "../../outside/victim", f.outside.appendingPathComponent("victim").path] {
            do { try await e.ruleSets.delete(RuleSet(name: name, rules: [])) } catch { /* fine */ }
        }
        for v in victims { #expect(f.content(f.outside.appendingPathComponent(v)) == "must survive", "\(v) was removed") }
    }

    // SEC-012: an imported file carrying the ID of an existing rule set must not replace it.
    @Test func importDoesNotReplaceExistingRuleSet() async throws {
        let f = try SecFixture("collide"); let e = try await f.live()
        let mine = RuleSet(name: "Mine", rules: [Rule(name: "tag pdfs", conditions: [.extensionIn(["pdf"])], action: .addTag("Blue"))])
        try await e.ruleSets.save(mine)
        let evil = RuleSet(id: mine.id, name: "Mine", rules: [Rule(id: mine.rules[0].id, name: "tag pdfs",
                                                                     conditions: [.isKind(.file)], action: .moveToTrash)])
        let input = f.outside.appendingPathComponent("evil.json")
        try JSONEncoder().encode(evil).write(to: input)
        do { _ = try await e.ruleSets.importRuleSet(from: input) } catch { /* rejecting is fine */ }
        let loaded = try await e.ruleSets.loadAll()
        #expect(loaded.contains(mine), "the user's rule set was replaced by an import with the same ID")
    }

    // SEC-013: export carries a format version, and a future version is refused on import.
    @Test func formatIsVersionedAndFutureVersionsAreRefused() async throws {
        let f = try SecFixture("version"); let e = try await f.live()
        let set = RuleSet(name: "V", rules: [Rule(name: "r", conditions: [.extensionIn(["txt"])], action: .addTag("t"))])
        let out = f.outside.appendingPathComponent("v.json")
        try await e.ruleSets.export(set, to: out)
        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: out)) as? [String: Any] ?? [:]
        let key = ["version", "formatVersion", "schemaVersion", "format", "squaredawayVersion"].first { object[$0] != nil }
        #expect(key != nil, "exported rule set has no format version field; keys: \(object.keys.sorted())")
        guard let key else { return }
        var future = object; future[key] = 9_999
        let futureURL = f.outside.appendingPathComponent("future.json")
        try JSONSerialization.data(withJSONObject: future).write(to: futureURL)
        var refused = false
        do { _ = try await e.ruleSets.importRuleSet(from: futureURL) } catch { refused = true }
        #expect(refused, "a rule set from format version 9999 was imported")
    }

    // SEC-010: validation happens at import, not only at plan time.
    @Test(arguments: importValidationCases())
    func importValidatesRules(label: String, rule: Rule) async throws {
        let f = try SecFixture("validate"); let e = try await f.live()
        let input = f.outside.appendingPathComponent("in.json")
        try JSONEncoder().encode(RuleSet(name: "Hostile", rules: [rule])).write(to: input)
        let before = try await e.ruleSets.loadAll()
        var refused = false
        do { _ = try await e.ruleSets.importRuleSet(from: input) } catch { refused = true }
        #expect(refused, "import accepted \(label)")
        if refused { #expect(try await e.ruleSets.loadAll() == before) }
    }

    // SEC-014: import size is capped (a 64 MB file is refused quickly instead of decoded).
    @Test func oversizedImportIsRefusedQuickly() async throws {
        let f = try SecFixture("bigimport"); let e = try await f.live()
        let huge = RuleSet(name: String(repeating: "x", count: 64 << 20), rules: [])
        let input = f.outside.appendingPathComponent("huge.json")
        try JSONEncoder().encode(huge).write(to: input)
        let start = Date()
        var refused = false
        do { _ = try await e.ruleSets.importRuleSet(from: input) } catch { refused = true }
        #expect(refused, "a 64 MB rule set was imported")
        #expect(Date().timeIntervalSince(start) < 5)
    }

    // SEC-015: importing something that is not a regular file (a FIFO named .json) must not hang.
    @Test func importFromFifoDoesNotHang() async throws {
        let f = try await preparedFixture("fifoimport") { f in
            #expect(mkfifo(f.outside.appendingPathComponent("rules.json").path, 0o600) == 0)
        }
        let outcome = try Child.run("childImportFifo", arg: f.base.path, timeout: 20)
        #expect(outcome.cleanExit, "importing a FIFO hung or crashed: \(outcome)")
    }

    // Deep JSON nesting through the engine's import (Astra used 512 levels; this is 200,000) in a child,
    // so a stack overflow shows up as a crash instead of killing the suite.
    @Test func deeplyNestedImportDoesNotCrash() async throws {
        let f = try await preparedFixture("deepimport") { f in
            let depth = 200_000
            let json = "{\"id\":\"9B1DEB4D-3B7D-4BAD-9BDD-2B0D7B3DCB6D\",\"name\":\"d\",\"rules\":" +
                String(repeating: "[", count: depth) + String(repeating: "]", count: depth) + "}"
            try json.write(to: f.outside.appendingPathComponent("deep.json"), atomically: false, encoding: .utf8)
        }
        let outcome = try Child.run("childImportDeep", arg: f.base.path, timeout: 60)
        #expect(outcome.cleanExit, "deep import crashed: \(outcome)")
    }
}

func importValidationCases() -> [(String, Rule)] {
    [("an invalid regex", Rule(name: "r", conditions: [.nameRegex("(")], action: .addTag("t"))),
     ("a rename template with a slash", Rule(name: "r", conditions: [.isKind(.file)], action: .rename(template: "../x"))),
     ("an empty rename template", Rule(name: "r", conditions: [.isKind(.file)], action: .rename(template: ""))),
     ("an unknown token", Rule(name: "r", conditions: [.isKind(.file)], action: .rename(template: "{evil}"))),
     ("a 1 MB regex", Rule(name: "r", conditions: [.nameRegex(String(repeating: "a", count: 1 << 20))], action: .addTag("t")))]
}

func storeHostileNames() -> [String] {
    ["../../outside/pwned", "../outside/pwned", "@OUTSIDE@/pwned", "..", ".", "a/b/c", "nul\u{0}name", "~", "CON",
     String(repeating: "n", count: 5_000), "\u{202E}fdp.exe", ".DS_Store", "-rf"]
}
