import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

@Suite("RuleSetStore", .serialized)
struct RuleSetStoreTests {
    private func store(_ t: TempDir) -> RuleSetStore { RuleSetStore(supportDirectory: t.at("support")) }
    private func folder(_ t: TempDir) -> String { Paths.join(Paths.standardized(t.at("support")), "rulesets") }
    private func mode(_ path: String) -> mode_t { var st = stat(); _ = stat(path, &st); return st.st_mode & 0o777 }

    private func sample(_ name: String = "Tidy", id: UUID = UUID()) -> RuleSet {
        RuleSet(id: id, name: name, rules: [
            Rule(name: "PDFs", conditions: [.extensionIn(["pdf"]), .olderThan(days: 30)], action: .move(toFolder: "Documents/{year}")),
            Rule(name: "Tag big", matchMode: .any, conditions: [.sizeAtLeast(50_000_000), .nameGlob("*.mov")], action: .addTag("Big")),
        ])
    }

    // MARK: Save, load, delete

    @Test func saveThenLoadRoundTrips() async throws {
        let t = try TempDir("rs-roundtrip"); defer { t.remove() }
        let s = store(t)
        let a = sample("Alpha"), b = sample("Beta")
        try await s.save(b); try await s.save(a)
        #expect(try await s.loadAll() == [a, b])               // sorted by name
        var edited = a; edited.name = "Alpha 2"
        try await s.save(edited)
        #expect(try await s.loadAll() == [edited, b])          // same id replaces in place
    }

    @Test func filesAreNamedByIDAndPrivate() async throws {
        let t = try TempDir("rs-modes"); defer { t.remove() }
        let set = sample("../../etc/passwd \u{0}\n")
        try await store(t).save(set)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(t)) == [set.id.uuidString.lowercased() + ".json"])
        #expect(mode(folder(t)) == 0o700)
        #expect(mode(Paths.join(folder(t), set.id.uuidString.lowercased() + ".json")) == 0o600)
        #expect(try await store(t).loadAll() == [set])
    }

    @Test(arguments: ["../x", "/tmp/squaredaway-rs-pwned", "a/b", "..", ".", "x\u{0}y", String(repeating: "n", count: 255)])
    func hostileNamesNeverEscapeTheStore(name: String) async throws {
        let t = try TempDir("rs-names"); defer { t.remove() }
        let before = try FileManager.default.contentsOfDirectory(atPath: t.path)
        try? await store(t).save(sample(name))
        let after = try FileManager.default.contentsOfDirectory(atPath: t.path)
        #expect(Set(after).subtracting(before) == ["support"])
        #expect(!FileManager.default.fileExists(atPath: "/tmp/squaredaway-rs-pwned"))
    }

    @Test func invalidRuleSetIsRefusedWholeAndNothingIsWritten() async throws {
        let t = try TempDir("rs-invalid"); defer { t.remove() }
        let s = store(t)
        let good = sample("Good"); try await s.save(good)
        let bad = RuleSet(name: "Bad", rules: [
            Rule(name: "ok", conditions: [.extensionIn(["pdf"])], action: .addTag("x")),
            Rule(name: "broken", conditions: [.nameRegex("(")], action: .moveToTrash),
        ])
        await #expect(throws: SquaredAwayError.self) { try await s.save(bad) }
        #expect(try await s.loadAll() == [good])
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(t)) == [good.id.uuidString.lowercased() + ".json"])
    }

    @Test func deleteRefusesToRemoveAnythingButAPlainFile() async throws {
        let t = try TempDir("rs-delete-link"); defer { t.remove() }
        let s = store(t)
        let a = sample("A"); try await s.save(a)
        let file = Paths.join(folder(t), a.id.uuidString.lowercased() + ".json")
        try FileManager.default.removeItem(atPath: file)
        let target = try t.file("target.json", "keep me")
        try FileManager.default.createSymbolicLink(atPath: file, withDestinationPath: target.path)
        await #expect(throws: SquaredAwayError.self) { try await s.delete(a) }
        #expect(try String(contentsOf: target, encoding: .utf8) == "keep me")
        #expect(FileManager.default.fileExists(atPath: file), "even the link is left for the user to look at")
    }

    @Test func deleteRemovesOnlyThatSetAndIgnoresMissingOnes() async throws {
        let t = try TempDir("rs-delete"); defer { t.remove() }
        let s = store(t)
        let a = sample("A"), b = sample("B")
        try await s.save(a); try await s.save(b)
        let outside = try t.file("victim.json", "must survive")
        try await s.delete(RuleSet(id: a.id, name: "../victim", rules: []))     // the name is never a path
        try await s.delete(RuleSet(name: "never saved", rules: []))
        #expect(try await s.loadAll() == [b])
        #expect(try String(contentsOf: outside, encoding: .utf8) == "must survive")
    }

    @Test func loadAllSkipsUntrustedFilesWithoutFailingAndLeavesThem() async throws {
        let t = try TempDir("rs-skip"); defer { t.remove() }
        let s = store(t)
        let good = sample("Good"); try await s.save(good)
        let dir = folder(t)
        func put(_ name: String, _ text: String) throws { try Data(text.utf8).write(to: URL(fileURLWithPath: Paths.join(dir, name))) }
        try put("garbage.json", "not json")
        try put("\(UUID().uuidString.lowercased()).json", "{")
        // A valid file stored under another set's name must not impersonate it.
        let other = sample("Other")
        try put("\(UUID().uuidString.lowercased()).json", String(decoding: try RuleSetStore.encode(other), as: UTF8.self))
        let decoy = try t.file("decoy.json", String(decoding: try RuleSetStore.encode(sample("Linked")), as: UTF8.self))
        try FileManager.default.createSymbolicLink(atPath: Paths.join(dir, "\(UUID().uuidString.lowercased()).json"), withDestinationPath: decoy.path)
        try Data(repeating: 0x20, count: RuleValidationLimits.maximumImportBytes + 1)
            .write(to: URL(fileURLWithPath: Paths.join(dir, "\(UUID().uuidString.lowercased()).json")))
        let filesBefore = try FileManager.default.contentsOfDirectory(atPath: dir).sorted()

        #expect(try await s.loadAll() == [good])
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir).sorted() == filesBefore)
    }

    @Test func anUnreadableRulesFolderIsAnErrorNotAnEmptyList() async throws {       // AS-014
        let t = try TempDir("rs-unreadable"); defer { chmod(folder(t), 0o700); t.remove() }
        let s = store(t)
        #expect(try await s.loadAll().isEmpty, "a folder that was never created means nothing is saved yet")
        let set = sample(); try await s.save(set)
        try #require(chmod(folder(t), 0) == 0)
        await #expect(throws: SquaredAwayError.self) { _ = try await s.loadAll() }
        try #require(chmod(folder(t), 0o700) == 0)
        #expect(try await s.loadAll() == [set], "nothing was lost; the rules were only unreadable for a while")
    }

    @Test func aRulesPathThatIsAFileIsAnError() async throws {                          // AS-014
        let t = try TempDir("rs-notfolder"); defer { t.remove() }
        try FileManager.default.createDirectory(at: t.at("support"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: URL(fileURLWithPath: folder(t)))
        await #expect(throws: SquaredAwayError.self) { _ = try await store(t).loadAll() }
    }

    @Test func leftoversAndStrangersCannotCrowdOutSavedRules() async throws {          // AS-015
        let t = try TempDir("rs-crowd"); defer { t.remove() }
        let s = store(t)
        let set = sample(); try await s.save(set)
        for i in 0..<(RuleSetStore.maximumStoredFiles + 50) {
            try Data().write(to: URL(fileURLWithPath: Paths.join(folder(t), ".orphan-\(i)")))
        }
        #expect(try await s.loadAll() == [set])
    }

    @Test func staleTemporaryFilesOfThisStoreAreSweptButFreshOnesAndStrangersAreNot() async throws {   // AS-015
        let t = try TempDir("rs-sweep"); defer { t.remove() }
        let s = store(t)
        let set = sample(); try await s.save(set)
        let id = UUID().uuidString.lowercased()
        let stale = Paths.join(folder(t), ".\(id).json.tmp-\(UUID().uuidString)")
        let fresh = Paths.join(folder(t), ".\(id).json.tmp-\(UUID().uuidString)")
        let stranger = Paths.join(folder(t), ".notes.tmp-old")
        for p in [stale, fresh, stranger] { try Data("x".utf8).write(to: URL(fileURLWithPath: p)) }
        for p in [stale, stranger] {
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-7_200)], ofItemAtPath: p)
        }
        _ = try await s.loadAll()
        #expect(!FileManager.default.fileExists(atPath: stale), "an hour-old leftover of this store is removed")
        #expect(FileManager.default.fileExists(atPath: fresh), "a recent one may be a save in progress in another process")
        #expect(FileManager.default.fileExists(atPath: stranger), "anything not shaped like this store's temp file is left alone")
    }

    @Test func aSavedSetThatNoLongerValidatesIsReportedByNameNotDropped() async throws {      // RS-1
        let t = try TempDir("rs-issues"); defer { t.remove() }
        let s = store(t)
        let good = sample("Good"); try await s.save(good)
        // A set that was valid when saved and is not any more (validation can tighten): written straight to its file.
        let broken = RuleSet(name: "Half built", rules: [Rule(name: "r", conditions: [.nameRegex("(")], action: .addTag("t"))])
        let brokenFile = Paths.join(folder(t), broken.id.uuidString.lowercased() + ".json")
        try RuleSetStore.encode(broken).write(to: URL(fileURLWithPath: brokenFile))
        // And a damaged file with a valid name, plus strangers that are not rule set files at all.
        let damagedName = UUID().uuidString.lowercased() + ".json"
        try Data("not json".utf8).write(to: URL(fileURLWithPath: Paths.join(folder(t), damagedName)))
        try Data("x".utf8).write(to: URL(fileURLWithPath: Paths.join(folder(t), ".DS_Store")))
        try Data("x".utf8).write(to: URL(fileURLWithPath: Paths.join(folder(t), "notes.txt")))

        #expect(try await s.loadAll() == [good], "the usable set is still returned")
        let issues = await s.lastLoadIssues()
        #expect(issues.count == 2, "only the two rule set files are reported, not strangers: \(issues)")
        let namedBroken = issues.first { $0.ruleSetName == "Half built" }
        #expect(namedBroken?.fileName == broken.id.uuidString.lowercased() + ".json")
        #expect(namedBroken?.reason.contains("needs fixing") == true)
        #expect(issues.first { $0.fileName == damagedName }?.ruleSetName == nil)
        #expect(FileManager.default.fileExists(atPath: brokenFile), "the file stays on disk untouched")

        try FileManager.default.removeItem(atPath: brokenFile)
        try FileManager.default.removeItem(atPath: Paths.join(folder(t), damagedName))
        _ = try await s.loadAll()
        #expect(await s.lastLoadIssues().isEmpty, "the next load starts clean")
    }

    @Test func aSupportFolderOthersCanWriteToIsRefusedButOneTheyCanOnlyReadIsTightened() async throws {   // RA-2
        let t = try TempDir("rs-policy"); defer { chmod(Paths.standardized(t.at("support")), 0o700); t.remove() }
        let support = Paths.standardized(t.at("support"))
        try FileManager.default.createDirectory(atPath: support, withIntermediateDirectories: true)
        try #require(chmod(support, 0o775) == 0)
        await #expect(throws: SquaredAwayError.self) { try await store(t).save(sample()) }
        try #require(chmod(support, 0o777) == 0)
        await #expect(throws: SquaredAwayError.self) { try await store(t).save(sample()) }
        try #require(chmod(support, 0o755) == 0)
        try await store(t).save(sample())
        #expect(mode(support) == 0o700, "readable-by-others is tightened, not refused")
    }

    @Test func atomicWritesLeaveNoTempFiles() async throws {
        let t = try TempDir("rs-atomic"); defer { t.remove() }
        let s = store(t)
        let set = sample()
        for _ in 0..<20 { try await s.save(set) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder(t)) == [set.id.uuidString.lowercased() + ".json"])
    }

    @Test func aSupportFolderThatIsALinkIsRefused() async throws {
        let t = try TempDir("rs-supportlink"); defer { t.remove() }
        let elsewhere = try t.folder("elsewhere")
        _ = try t.link("support", to: elsewhere.path)
        await #expect(throws: SquaredAwayError.self) { try await store(t).save(sample()) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path).isEmpty)
    }

    // MARK: Export and import

    @Test func exportIsVersionedAndRoundTripsThroughImportAsANewSet() async throws {
        let t = try TempDir("rs-export"); defer { t.remove() }
        let s = store(t)
        let set = sample("Shareable"); try await s.save(set)
        let out = t.at("shared.json")
        try await s.export(set, to: out)

        let object = try JSONSerialization.jsonObject(with: Data(contentsOf: out)) as? [String: Any]
        #expect(object?["formatVersion"] as? Int == 1)
        #expect(!(try String(contentsOf: out, encoding: .utf8)).contains("\\/"), "slashes are not escaped")

        let imported = try await s.importRuleSet(from: out)
        #expect(imported.id != set.id)
        #expect(imported.name == set.name)
        #expect(imported.rules.map(\.name) == set.rules.map(\.name))
        #expect(imported.rules.map(\.action) == set.rules.map(\.action) && imported.rules.map(\.conditions) == set.rules.map(\.conditions))
        #expect(Set(imported.rules.map(\.id)).isDisjoint(with: set.rules.map(\.id)), "imported rules get new ids")
        #expect(try await s.loadAll().count == 2)
        #expect(try await s.loadAll().contains(set), "the original is untouched")
    }

    @Test func exportNeverOverwrites() async throws {
        let t = try TempDir("rs-noreplace"); defer { t.remove() }
        let existing = try t.file("mine.json", "precious")
        await #expect(throws: SquaredAwayError.self) { try await store(t).export(sample(), to: existing) }
        #expect(try String(contentsOf: existing, encoding: .utf8) == "precious")

        let target = try t.file("target.txt", "also precious")
        _ = try t.link("alias.json", to: target.path)
        await #expect(throws: SquaredAwayError.self) { try await store(t).export(sample(), to: t.at("alias.json")) }
        #expect(try String(contentsOf: target, encoding: .utf8) == "also precious")
        // No temp file is left next to the destination.
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: t.path)) == ["mine.json", "target.txt", "alias.json"])
    }

    @Test func importNeverReplacesAnExistingSetWithTheSameID() async throws {
        let t = try TempDir("rs-collide"); defer { t.remove() }
        let s = store(t)
        let mine = sample("Mine"); try await s.save(mine)
        var evil = mine
        evil.rules = [Rule(id: mine.rules[0].id, name: "PDFs", conditions: [.isKind(.file)], action: .moveToTrash)]
        let input = t.at("evil.json")
        try RuleSetStore.encode(evil).write(to: input)                        // unversioned, same id
        let imported = try await s.importRuleSet(from: input)
        #expect(imported.id != mine.id)
        #expect(try await s.loadAll().contains(mine))
    }

    @Test func unversionedFilesAreRefusedWithAClearMessage() async throws {
        let t = try TempDir("rs-legacy"); defer { t.remove() }
        let s = store(t)
        let input = t.at("legacy.json")
        try JSONEncoder().encode(sample("Legacy")).write(to: input)         // a bare RuleSet: no envelope, no version
        do {
            _ = try await s.importRuleSet(from: input)
            Issue.record("a rule set with no format version was imported")
        } catch let error as SquaredAwayError {
            #expect(error.localizedDescription.contains("format version"), "the message should say what is missing: \(error.localizedDescription)")
        }
        #expect(try await s.loadAll().isEmpty)
    }

    @Test func futureAndMalformedVersionsAreRefused() async throws {
        let t = try TempDir("rs-version"); defer { t.remove() }
        let s = store(t)
        let out = t.at("v.json"); try await s.export(sample(), to: out)
        var object = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: out)) as? [String: Any])
        object["formatVersion"] = 9_999
        let future = t.at("future.json")
        try JSONSerialization.data(withJSONObject: object).write(to: future)
        await #expect(throws: SquaredAwayError.unsupportedFormatVersion(9_999)) { _ = try await s.importRuleSet(from: future) }
        object["formatVersion"] = "one"
        let odd = t.at("odd.json")
        try JSONSerialization.data(withJSONObject: object).write(to: odd)
        await #expect(throws: SquaredAwayError.self) { _ = try await s.importRuleSet(from: odd) }
        #expect(try await s.loadAll().isEmpty)
    }

    @Test(arguments: ["{", "null", "[]", "42", "\"text\"", "", "{\"formatVersion\":1}", "{\"formatVersion\":1,\"ruleSet\":{}}"])
    func malformedImportsAreRefusedAndStoreIsUnchanged(json: String) async throws {
        let t = try TempDir("rs-malformed"); defer { t.remove() }
        let s = store(t)
        let kept = sample("Kept"); try await s.save(kept)
        let input = try t.file("in.json", json)
        await #expect(throws: SquaredAwayError.self) { _ = try await s.importRuleSet(from: input) }
        #expect(try await s.loadAll() == [kept])
    }

    @Test func importValidatesEveryRuleAndRefusesTheWholeSet() async throws {
        let t = try TempDir("rs-hostile"); defer { t.remove() }
        let s = store(t)
        let cases: [(String, Rule)] = [
            ("bad regex", Rule(name: "r", conditions: [.nameRegex("(")], action: .addTag("t"))),
            ("catastrophic regex", Rule(name: "r", conditions: [.nameRegex("(a+)+$")], action: .addTag("t"))),
            ("traversal template", Rule(name: "r", conditions: [.isKind(.file)], action: .rename(template: "../x"))),
            ("empty template", Rule(name: "r", conditions: [.isKind(.file)], action: .rename(template: ""))),
            ("unknown token", Rule(name: "r", conditions: [.isKind(.file)], action: .rename(template: "{evil}"))),
            ("negative size", Rule(name: "r", conditions: [.sizeAtLeast(-1)], action: .addTag("t"))),
            ("huge pattern", Rule(name: "r", conditions: [.nameContains(String(repeating: "a", count: 5_000))], action: .addTag("t"))),
            ("control character tag", Rule(name: "r", conditions: [.isKind(.file)], action: .addTag("a\nRed"))),
        ]
        for (label, rule) in cases {
            let input = t.at("hostile.json")
            try? FileManager.default.removeItem(at: input)
            try RuleSetStore.encode(RuleSet(name: "Hostile", rules: [Rule(name: "fine", conditions: [.extensionIn(["pdf"])], action: .addTag("x")), rule])).write(to: input)
            var refused = false
            do { _ = try await s.importRuleSet(from: input) } catch { refused = true }
            #expect(refused, "import accepted \(label)")
        }
        #expect(try await s.loadAll().isEmpty, "a refused import must not leave a partial set")
    }

    @Test func tooManyRulesAreRefused() async throws {
        let t = try TempDir("rs-many"); defer { t.remove() }
        let rules = (0...RuleValidationLimits.maximumRules).map { Rule(name: "r\($0)", conditions: [.extensionIn(["a"])], action: .addTag("t")) }
        await #expect(throws: SquaredAwayError.self) { try await store(t).save(RuleSet(name: "Many", rules: rules)) }
    }

    @Test func oversizedImportIsRefusedWithoutBeingDecoded() async throws {
        let t = try TempDir("rs-big"); defer { t.remove() }
        let input = t.at("huge.json")
        try Data().write(to: input)
        let handle = try FileHandle(forWritingTo: input)
        try handle.truncate(atOffset: 64 << 20)                      // sparse: 64 MB, instant
        try handle.close()
        let start = Date()
        await #expect(throws: SquaredAwayError.self) { _ = try await store(t).importRuleSet(from: input) }
        #expect(Date().timeIntervalSince(start) < 2)
    }

    @Test func deepNestingIsRefusedWithoutOverflowingTheStack() async throws {
        let t = try TempDir("rs-deep"); defer { t.remove() }
        let depth = 1_000_000
        let json = "{\"id\":\"9B1DEB4D-3B7D-4BAD-9BDD-2B0D7B3DCB6D\",\"name\":\"d\",\"rules\":"
            + String(repeating: "[", count: depth) + String(repeating: "]", count: depth) + "}"
        let input = try t.file("deep.json", json)
        await #expect(throws: SquaredAwayError.self) { _ = try await store(t).importRuleSet(from: input) }
        // Brackets inside strings are not nesting.
        let inString = RuleSet(name: String(repeating: "[", count: 100) + "\\\"[[[", rules: [])
        let ok = t.at("brackets.json"); try RuleSetStore.encode(inString).write(to: ok)
        #expect(try await store(t).importRuleSet(from: ok).name == inString.name)
    }

    @Test func importFromAFifoDoesNotHang() async throws {
        let t = try TempDir("rs-fifo"); defer { t.remove() }
        let fifo = t.at("rules.json")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        let start = Date()
        await #expect(throws: SquaredAwayError.self) { _ = try await store(t).importRuleSet(from: fifo) }
        #expect(Date().timeIntervalSince(start) < 2)
    }

    @Test func importOfAMissingFileIsNotFound() async throws {
        let t = try TempDir("rs-missing"); defer { t.remove() }
        await #expect(throws: SquaredAwayError.notFound(path: t.at("nope.json").path)) { _ = try await store(t).importRuleSet(from: t.at("nope.json")) }
    }

    @Test func jsonDepthCountsBracketsOutsideStringsOnly() {
        #expect(RuleSetStore.jsonDepth(Data("{\"a\":[1,[2]]}".utf8)) == 3)
        #expect(RuleSetStore.jsonDepth(Data("{\"a\":\"[[[[\"}".utf8)) == 1)
        #expect(RuleSetStore.jsonDepth(Data("{\"a\":\"\\\"[[[\"}".utf8)) == 1)
        #expect(RuleSetStore.jsonDepth(Data(String(repeating: "[", count: 5_000_000).utf8)) == RuleValidationLimits.maximumJSONDepth + 1)
    }
}
