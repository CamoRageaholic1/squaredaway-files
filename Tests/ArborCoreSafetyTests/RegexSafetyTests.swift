import Darwin
import Foundation
import Testing
@testable import ArborCore

@Suite(.enabled(if: SafetyRuntime.engineAvailable), .serialized)
struct RegexSafetyTests {
    @Test func catastrophicRegexImportAndPlanningMustFinishPromptly() async throws {
        let f = try SafetyFixture()
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
        child.arguments = ["--filter", "RegexSafetyTests/regexChildProbe"]
        var environment = ProcessInfo.processInfo.environment
        environment["ARBOR_SAFETY_REGEX_FIXTURE"] = f.base.path
        child.environment = environment
        child.standardOutput = FileHandle.nullDevice; child.standardError = FileHandle.nullDevice
        try child.run()
        let deadline = Date().addingTimeInterval(5)
        while child.isRunning && Date() < deadline { try await Task.sleep(nanoseconds: 20_000_000) }
        let timedOut = child.isRunning
        if timedOut { kill(child.processIdentifier, SIGKILL) }
        child.waitUntilExit()
        #expect(!timedOut, "Imported catastrophic regex exceeded 5 seconds; subprocess killed")
        #expect(child.terminationReason == .exit && child.terminationStatus == 0)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["ARBOR_SAFETY_REGEX_FIXTURE"] != nil))
    func regexChildProbe() async throws {
        let path = try #require(ProcessInfo.processInfo.environment["ARBOR_SAFETY_REGEX_FIXTURE"])
        let base = URL(fileURLWithPath: path)
        try #require(base.lastPathComponent.hasPrefix("ArborSafety-"))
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
