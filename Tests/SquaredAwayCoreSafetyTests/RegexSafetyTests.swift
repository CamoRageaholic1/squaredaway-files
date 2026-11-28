import Darwin
import Foundation
import Testing
@testable import SquaredAwayCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct RegexSafetyTests {
    @Test func catastrophicRegexImportAndPlanningMustFinishPromptly() async throws {
        let f = try SafetyFixture()
        let child = try ChildProbe(filter: "RegexSafetyTests/regexChildProbe",
                                   environment: ["SQUAREDAWAY_SAFETY_REGEX_FIXTURE": f.base.path])
        let deadline = Date().addingTimeInterval(5)
        while child.isRunning && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        let timedOut = child.isRunning
        if timedOut { child.kill() }
        child.waitForExit()
        #expect(!timedOut, "Imported catastrophic regex exceeded 5 seconds; subprocess killed")
        #expect(child.exitCode == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SQUAREDAWAY_SAFETY_REGEX_FIXTURE"] != nil))
    func regexChildProbe() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["SQUAREDAWAY_SAFETY_REGEX_FIXTURE"])
        let base = URL(fileURLWithPath: path)
        try #require(base.lastPathComponent.hasPrefix("SquaredAwaySafety-"))
        let root = base.appendingPathComponent("root")
        let e = try SafetyRuntime.engine(supportDirectory: base.appendingPathComponent("support"))
        try await e.roots.addRoot(root)
        try Data("payload".utf8).write(to: root.appendingPathComponent(String(repeating: "a", count: 80) + "!"))
        let rules = RuleSet(name: "ReDoS", rules: [Rule(name: "Nested quantifier", conditions: [.nameRegex("^(a+)+$")], action: .moveToTrash)])
        let input = base.appendingPathComponent("outside/rules.json")
        try JSONEncoder().encode(rules).write(to: input)
        do {
            let imported = try await e.ruleSets.importRuleSet(from: input)
            let preview = try await e.planner.plan(ruleSet: imported, roots: [root])
            #expect(preview.items.isEmpty || preview.items.allSatisfy { $0.isBlocked })
        } catch { /* validation rejection is safe */ }
    }
}
