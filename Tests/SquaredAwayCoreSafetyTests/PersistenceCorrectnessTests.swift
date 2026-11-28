import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.serialized)
struct PersistenceCorrectnessTests {
    private func rules(_ name: String = "Kept rules") -> RuleSet {
        RuleSet(name: name, rules: [Rule(name: "Text files", conditions: [.extensionIn(["txt"])],
            action: .rename(template: "{name}-sorted.{ext}"))])
    }

    @Test func leftoverTemporaryFilesDoNotHideSavedRules() async throws {
        let f = try SafetyFixture()
        let store = RuleSetStore(supportDirectory: f.support)
        let saved = rules()
        try await store.save(saved)
        let folder = f.support.appendingPathComponent("rulesets")
        // A stopped atomic write may leave a hidden sibling temp file. Such non-rule files
        // must not consume the cap on how many saved rule sets loadAll returns.
        for i in 0..<RuleSetStore.maximumStoredFiles {
            try Data().write(to: folder.appendingPathComponent(".orphan-tmp-\(i)"))
        }
        let loaded = try await store.loadAll()
        #expect(loaded.map(\.id).contains(saved.id), "Ignored files must not hide a successfully saved rule set")
    }

    @Test func unreadableRulesDirectoryReportsAnError() async throws {
        let f = try SafetyFixture()
        let store = RuleSetStore(supportDirectory: f.support)
        let saved = rules()
        try await store.save(saved)
        let folder = f.support.appendingPathComponent("rulesets")
        try #require(chmod(folder.path, 0) == 0)
        defer { _ = chmod(folder.path, 0o700) }
        do {
            let loaded = try await store.loadAll()
            Issue.record("Unreadable saved rules were reported as a successful load of \(loaded.count) sets")
        } catch { /* An explicit error lets the app distinguish unavailable storage from no saved rules. */ }
        try #require(chmod(folder.path, 0o700) == 0)
        #expect(try await store.loadAll().map(\.id).contains(saved.id))
    }

    @Test func reloadingRemovedRootClearsTheActiveRootCache() async throws {
        let f = try SafetyFixture()
        let first = RootAccess(supportDirectory: f.support)
        let second = RootAccess(supportDirectory: f.support)
        try await first.addRoot(f.root)
        try await second.removeRoot(f.root)
        #expect(try await first.restoreRoots().isEmpty)
        #expect(await first.currentRoots().isEmpty,
                "After an explicit reload, active roots must agree with the returned saved-root list")
        await first.stopAccessingAll()
        await second.stopAccessingAll()
    }

    @Test func failedRuleReplacementPreservesLastCompleteSave() async throws {
        let f = try SafetyFixture()
        let store = RuleSetStore(supportDirectory: f.support)
        let saved = rules()
        try await store.save(saved)
        let file = f.support.appendingPathComponent("rulesets/\(saved.id.uuidString.lowercased()).json")
        let before = try Data(contentsOf: file)
        try #require(chflags(file.path, UInt32(UF_IMMUTABLE)) == 0)
        defer { _ = chflags(file.path, 0) }
        var edited = saved; edited.name = "Replacement"
        do { try await store.save(edited); Issue.record("Replacing the locked settings file unexpectedly succeeded") }
        catch { /* old settings must remain complete */ }
        #expect(try Data(contentsOf: file) == before)
        let restored = try await store.loadAll()
        #expect(restored.count == 1 && restored.first?.name == saved.name)
        let siblings = try f.fm.contentsOfDirectory(atPath: file.deletingLastPathComponent().path)
        #expect(siblings == [file.lastPathComponent], "failed replacement must clean its own temporary file")
    }

    @Test func atomicRuleSavesExposeOnlyWholeVersions() async throws {
        let f = try SafetyFixture()
        let writer = RuleSetStore(supportDirectory: f.support)
        let reader = RuleSetStore(supportDirectory: f.support)
        let initial = rules("version-0")
        try await writer.save(initial)
        let writing = Task {
            for i in 1...30 {
                var next = initial; next.name = "version-\(i)"
                try await writer.save(next)
            }
        }
        for _ in 0..<60 {
            let snapshot = try await reader.loadAll()
            #expect(snapshot.count == 1)
            #expect(snapshot.first?.id == initial.id)
            #expect(snapshot.first?.rules == initial.rules)
            #expect(snapshot.first?.name.hasPrefix("version-") == true)
        }
        try await writing.value
        #expect(try await reader.loadAll().first?.name == "version-30")
    }
}

@Suite(.serialized)
struct EngineChangeCorrectnessTests {
    @Test func exhaustedRegexBudgetReportsTheRuleInsteadOfReturningNoMatch() throws {
        let f = try SafetyFixture()
        let source = try f.file("sample.txt", "contents")
        let item = try ItemReader.read(source)
        let rule = Rule(name: "Named budget rule", conditions: [.nameRegex("^sample")], action: .moveToTrash)
        let compiled = try CompiledRule(rule)
        let budget = RegexBudget()
        budget.spent = RuleValidationLimits.regexPlanBudget + 1
        do {
            _ = try compiled.matches(item, now: Date(), budget: budget)
            Issue.record("Exhausted regex budget returned a match result instead of an error")
        } catch SquaredAwayError.invalidRule(let name, let reason) {
            #expect(name == rule.name)
            #expect(reason.contains("preview") && reason.contains("simplify"))
        }
        #expect(try f.content(source) == "contents")
    }

    @Test func ordinaryRegexPreviewIncludesEveryMatchingFile() async throws {
        let f = try SafetyFixture(); let engine = try await f.live()
        for i in 0..<50 { _ = try f.file("sample-\(i).txt", "contents") }
        let preview = try await f.plan(engine, .rename(template: "{name}-sorted.{ext}"),
            conditions: [.nameRegex("^sample-[0-9]+\\.txt$")])
        #expect(preview.items.count == 50)
        #expect(preview.items.allSatisfy { !$0.isBlocked })
    }

    @Test func copiedFolderRetainsFilesLinksAndMetadata() throws {
        let f = try SafetyFixture()
        let source = try f.folder("package.bundle")
        let file = try f.file("nested/payload", "contents", under: source)
        try f.fm.createSymbolicLink(atPath: source.appendingPathComponent("relative-link").path,
                                   withDestinationPath: "nested/payload")
        let data = Data("finder-comment-fixture".utf8)
        let attribute = "com.squaredaway.correctness-copy"
        try #require(data.withUnsafeBytes { setxattr(file.path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) } == 0)
        let copy = f.outside.appendingPathComponent("copied.bundle")
        // This directly tests the copy/flush/verify primitive; it does not pretend the two
        // fixture directories are different volumes or invoke source removal.
        try FileOps.copyVerified(from: source.path, to: copy.path)
        #expect(try f.content(copy.appendingPathComponent("nested/payload")) == "contents")
        #expect(try f.fm.destinationOfSymbolicLink(atPath: copy.appendingPathComponent("relative-link").path) == "nested/payload")
        var copiedAttribute = Data(count: data.count)
        let length = copiedAttribute.withUnsafeMutableBytes {
            getxattr(copy.appendingPathComponent("nested/payload").path, attribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW)
        }
        #expect(length == data.count && copiedAttribute == data)
        #expect(try f.content(file) == "contents")
    }

    @Test func noMaterializePolicyAllowsLocalFileWorkAndExplainsPlaceholderSkip() async throws {
        let f = try SafetyFixture(); let engine = try await f.live()
        #expect(ProcessPolicy.placeholdersStayInTheCloud)
        try ProcessPolicy.requireSafeProcess()
        let local = try f.file("local", "contents")
        let run = try await f.apply(engine, [f.item(.rename(from: local, to: f.root.appendingPathComponent("renamed")))])
        #expect(run.entries.first?.outcome == .done)
        _ = try await engine.undoer.undo(run)
        #expect(try f.content(local) == "contents")
        let stub = try f.file(".remote.txt.icloud", "stub")
        let preview = try await engine.planner.plan(manual: [.rename(from: stub, to: f.root.appendingPathComponent("remote-renamed"))], roots: [f.root])
        #expect(preview.items.first?.issues.contains(.iCloudNotDownloaded) == true)
        let skipped = try await engine.applier.apply(preview, progress: { _ in })
        #expect(skipped.entries.first?.outcome == .skipped)
        #expect(skipped.entries.first?.message?.isEmpty == false)
        #expect(try f.content(stub) == "stub")
        // Stub metadata plus a real process policy/local-file run, not a real cloud hydration test.
    }
}
